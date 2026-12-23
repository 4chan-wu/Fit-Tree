// OpenWeather uses a 1–5 scale, independent of the WeatherKit forecast.
/** @param {string} lat @param {string} lon @param {string | undefined} key */
export async function fetchAirQuality(lat, lon, key, request = fetch) {
  if (!key) return null;
  try {
    const url = new URL("https://api.openweathermap.org/data/2.5/air_pollution");
    url.search = new URLSearchParams({ lat, lon, appid: key }).toString();
    const response = await request(url, { signal: AbortSignal.timeout(2000) });
    if (!response.ok) {
      await response.body?.cancel();
      return null;
    }
    const index = (await response.json())?.list?.[0]?.main?.aqi;
    return Number.isInteger(index) && index >= 1 && index <= 5 ? index : null;
  } catch {
    return null;
  }
}
