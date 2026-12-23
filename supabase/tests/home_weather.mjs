import test from "node:test";
import assert from "node:assert/strict";
import { fetchAirQuality } from "../functions/home-weather/air-quality.mjs";

test("no provider call without a key", async () => {
  let called = false;
  assert.equal(await fetchAirQuality("37", "127", undefined, () => { called = true; }), null);
  assert.equal(called, false);
});

test("accept only OpenWeather levels 1 through 5", async () => {
  for (const aqi of [1, 2, 3, 4, 5, 0, 6, 2.1, null, "1"]) {
    const value = await fetchAirQuality("37", "127", "test", async () =>
      Response.json({ list: [{ main: { aqi } }] }));
    assert.equal(value, [1, 2, 3, 4, 5].includes(aqi) ? aqi : null);
  }
});

test("air quality failures are optional", async () => {
  for (const request of [
    async () => new Response(null, { status: 429 }),
    async () => new Response("invalid"),
    async () => Response.json({ list: [] }),
    async () => { throw new Error("timeout"); },
  ]) assert.equal(await fetchAirQuality("37", "127", "test", request), null);
});
