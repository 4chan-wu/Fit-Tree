import { fetchAirQuality } from "./air-quality.mjs";
import { SignJWT, importPKCS8 } from "npm:jose@6";
import { json } from "../_shared/http.ts";
import { clients } from "../_shared/supabase.ts";

const apple = "https://weatherkit.apple.com";
const hour = 3600000;
const numeric = (v: unknown): v is number => typeof v === "number" && Number.isFinite(v);
type AppleWeather = {
  currentWeather?: {
    temperature?: number; temperatureApparent?: number; conditionCode?: string;
    metadata?: { expireTime?: string; attributionURL?: string };
  };
  forecastHourly?: { hours?: { forecastStart: string; precipitationChance?: number }[] };
  forecastDaily?: {
    days?: { forecastStart: string; forecastEnd: string; temperatureMin?: number; temperatureMax?: number }[];
  };
};
type Weather = {
  airQualityIndex: number | null;
  temperature: number; feelsLike: number; rainChance: number | null; dayRange: number | null; condition: string;
  tip: "rain" | "cold" | "cool" | "hot" | "mild"; attributionUrl: string; logoUrl: string;
};
const cache = new Map<string, { expires: number; value: Weather }>();
const pending = new Map<string, Promise<Weather>>();
const userLimits = new Map<string, { expires: number; count: number }>();
let token: { expires: number; value: string } | undefined;
let attribution: { expires: number; logoUrl: string } | undefined;

async function readLocation(req: Request): Promise<unknown> {
  const reader = req.body?.getReader();
  if (!reader) return null;
  const decoder = new TextDecoder("utf-8", { fatal: true });
  let size = 0;
  let raw = "";
  try {
    while (true) {
      const part = await reader.read();
      if (part.done) break;
      size += part.value.byteLength;
      if (size > 256) {
        void reader.cancel().catch(() => {});
        return null;
      }
      raw += decoder.decode(part.value, { stream: true });
    }
    return JSON.parse(raw + decoder.decode());
  } catch {
    return null;
  } finally {
    reader.releaseLock();
  }
}

function allowUncachedLookup(userId: string) {
  const now = Date.now();
  const current = userLimits.get(userId);
  if (current && current.expires > now) {
    if (current.count >= 8) return false;
    current.count++;
    return true;
  }
  if (userLimits.size >= 1024) {
    for (const [id, entry] of userLimits) if (entry.expires <= now) userLimits.delete(id);
    if (userLimits.size >= 1024) return false;
  }
  userLimits.set(userId, { count: 1, expires: now + 60000 });
  return true;
}

async function appleToken() {
  const now = Math.floor(Date.now() / 1000);
  if (token && token.expires > now + 60) return token.value;
  const team = Deno.env.get("WEATHERKIT_TEAM_ID");
  const service = Deno.env.get("WEATHERKIT_SERVICE_ID");
  const keyID = Deno.env.get("WEATHERKIT_KEY_ID");
  const pem = Deno.env.get("WEATHERKIT_PRIVATE_KEY")?.replace(/\\n/g, "\n");
  if (!team || !service || !keyID || !pem) throw new Error("WeatherKit is not configured");
  const key = await importPKCS8(pem, "ES256");
  const expires = now + 900;
  const value = await new SignJWT({}).setProtectedHeader({ alg: "ES256", kid: keyID, id: team + "." + service })
    .setIssuer(team).setSubject(service).setIssuedAt(now).setExpirationTime(expires).sign(key);
  token = { expires, value };
  return value;
}

async function weatherMark(bearer: string) {
  if (attribution && attribution.expires > Date.now()) return attribution.logoUrl;
  const response = await fetch(apple + "/attribution/ko", {
    headers: { Authorization: "Bearer " + bearer }, signal: AbortSignal.timeout(6000),
  });
  if (!response.ok) throw new Error("WeatherKit attribution unavailable");
  const data = await response.json();
  const path = data["logoDark@2x"] ?? data["logoDark@1x"];
  if (typeof path !== "string" || !path.startsWith("/") || path.startsWith("//")) {
    throw new Error("Missing WeatherKit attribution");
  }
  const logo = new URL(path, apple);
  if (logo.origin !== apple) throw new Error("Invalid attribution origin");
  attribution = { expires: Date.now() + 6 * hour, logoUrl: logo.href };
  return logo.href;
}

function forecastTimeZone(value: unknown): string | undefined {
  if (typeof value !== "string" || value.length > 64 || !/^[A-Za-z][A-Za-z0-9_+/-]*$/.test(value)) return;
  try {
    return new Intl.DateTimeFormat("en", { timeZone: value }).resolvedOptions().timeZone;
  } catch {
    // The hourly forecast is still available for clients without a supported zone.
  }
}

async function fetchWeather(lat: string, lon: string, cacheKey: string, timeZone?: string): Promise<Weather> {
  const bearer = await appleToken();
  const url = new URL(`/api/v1/weather/ko/${lat}/${lon}`, apple);
  const fetchForecast = () => fetch(url, {
    headers: { Authorization: "Bearer " + bearer }, signal: AbortSignal.timeout(6000),
  });
  const hourlyDataSets = "currentWeather,forecastHourly";
  url.searchParams.set("dataSets", hourlyDataSets);
  if (timeZone) {
    url.searchParams.set("dataSets", hourlyDataSets + ",forecastDaily");
    url.searchParams.set("timezone", timeZone);
    url.searchParams.set("hourlyEnd", new Date(Date.now() + 7 * hour).toISOString());
    url.searchParams.set("dailyEnd", new Date(Date.now() + 48 * hour).toISOString());
  }
  const [initialResponse, logoUrl, airQualityIndex] = await Promise.all([
    fetchForecast(), weatherMark(bearer),
    fetchAirQuality(lat, lon, Deno.env.get("OPENWEATHER_API_KEY")),
  ]);
  let response = initialResponse;
  if (timeZone && response.status === 400) {
    await response.body?.cancel().catch(() => {});
    url.search = "";
    url.searchParams.set("dataSets", hourlyDataSets);
    response = await fetchForecast();
  }
  if (!response.ok) throw new Error("WeatherKit forecast unavailable");
  const data: AppleWeather = await response.json();
  const current = data.currentWeather;
  if (!numeric(current?.temperature) || !numeric(current.temperatureApparent)) throw new Error("Incomplete forecast");
  const now = Date.now();
  const probabilities = (data.forecastHourly?.hours ?? []).filter((entry) => {
    const start = Date.parse(entry.forecastStart);
    return start + hour > now && start < now + 6 * hour;
  }).map((entry) => entry.precipitationChance).filter(numeric);
  const rainChance = probabilities.length ? Math.round(100 * Math.max(0, Math.min(1, Math.max(...probabilities)))) : null;
  const feelsLike = Math.round(current.temperatureApparent);
  const today = data.forecastDaily?.days?.find((day) =>
    Date.parse(day.forecastStart) <= now && now < Date.parse(day.forecastEnd)
  );
  const dayRange = numeric(today?.temperatureMax) && numeric(today.temperatureMin) &&
      today.temperatureMax >= today.temperatureMin
    ? Math.round(today.temperatureMax - today.temperatureMin) : null;
  const value: Weather = {
    airQualityIndex,
    temperature: Math.round(current.temperature),
    feelsLike,
    rainChance,
    dayRange,
    condition: current.conditionCode ?? "",
    tip: (rainChance ?? 0) >= 50 ? "rain" : feelsLike <= 5 ? "cold" : feelsLike <= 17 ? "cool" : feelsLike >= 27 ? "hot" : "mild",
    attributionUrl: current.metadata?.attributionURL?.startsWith("https://weatherkit.apple.com/")
      ? current.metadata.attributionURL : apple + "/legal-attribution.html",
    logoUrl,
  };
  const expiry = Date.parse(current.metadata?.expireTime ?? "");
  if (cache.size >= 128) cache.delete(cache.keys().next().value!);
  const dayEnd = today ? Date.parse(today.forecastEnd) : Infinity;
  cache.set(cacheKey, { value, expires: Math.min(now + 5 * 60000, Number.isFinite(expiry) ? expiry : now, dayEnd) });
  return value;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  try {
    const { userClient } = clients(req);
    if (!req.headers.get("Authorization")) return json({ error: "unauthorized" }, 401);
    const { data, error } = await userClient.auth.getUser();
    if (error || !data.user) return json({ error: "unauthorized" }, 401);
    const body = await readLocation(req);
    if (!body || typeof body !== "object" || !("latitude" in body) || !("longitude" in body) ||
        !numeric(body.latitude) || !numeric(body.longitude) ||
        Math.abs(body.latitude) > 90 || Math.abs(body.longitude) > 180) {
      return json({ error: "invalid_location" }, 400);
    }
    // Both clients also round before sending; never store a device's precise coordinates.
    const lat = body.latitude.toFixed(2);
    const lon = body.longitude.toFixed(2);
    const timeZone = forecastTimeZone("timeZone" in body ? body.timeZone : undefined);
    const key = lat + "," + lon + ":" + (timeZone ?? "");
    const entry = cache.get(key);
    if (entry && entry.expires > Date.now()) return json(entry.value);
    const existing = pending.get(key);
    if (existing) return json(await existing);
    if (pending.size >= 12 || !allowUncachedLookup(data.user.id)) {
      return json({ error: "weather_busy" }, 429);
    }
    const request = fetchWeather(lat, lon, key, timeZone);
    pending.set(key, request);
    try { return json(await request); } finally { pending.delete(key); }
  } catch {
    return json({ error: "weather_unavailable" }, 503);
  }
});
