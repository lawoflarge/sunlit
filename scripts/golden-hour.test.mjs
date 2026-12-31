import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { cities, lightWindows } from "../web/golden-hour.js";

const city = name => cities.find(place => place.en === name);

// DayReport.compute with CityIndex(cities.bin) from SunlitCore at cae4d3d.
// Elapsed seconds from each local midnight, rounded only for these fixtures.
// End, sunrise, solar noon, sunset, morning and evening golden, then both blue.
const examples = [
  ["Tokyo", "2026-06-21", "2026-06-20T15:00Z",
    [86400, 15937, 42178, 68419, 14841, 18211, 66146, 69515, 14131, 14841, 69515, 70225]],
  ["Tokyo", "2026-12-22", "2026-12-21T15:00Z",
    [86400, 24444, 41976, 59509, 23389, 26816, 57136, 60563, 22735, 23389, 60563, 61217]],
  ["New York City", "2026-03-08", "2026-03-08T05:00Z",
    [82800, 22733, 43616, 64510, 21729, 24920, 62321, 65516, 21095, 21729, 65516, 66150]],
  ["New York City", "2026-11-01", "2026-11-01T04:00Z",
    [90000, 26787, 45562, 64333, 25737, 29120, 62001, 65383, 25081, 25737, 65383, 66038]],
  ["Sydney", "2026-04-05", "2026-04-04T13:00Z",
    [90000, 25799, 46666, 67525, 24879, 27800, 65526, 68444, 24300, 24879, 68444, 69023]],
  ["Sydney", "2026-10-04", "2026-10-03T14:00Z",
    [82800, 19727, 42250, 64787, 18806, 21704, 62807, 65710, 18222, 18806, 65710, 66295]],
  ["Tromsø", "2026-06-21", "2026-06-20T22:00Z",
    [86400, null, 45959, null, 0, 10614, 81303, 86400, null, null, null, null]],
  ["Tromsø", "2026-12-22", "2026-12-21T23:00Z",
    [86400, null, 42163, null, 37803, 42163, 42163, 46524, 34305, 37803, 46524, 50022]],
  ["New Delhi", "2028-02-29", "2028-02-28T18:30Z",
    [86400, 24420, 45225, 66034, 23547, 26318, 64134, 66907, 22997, 23547, 66907, 67457]],
  ["Auckland", "2006-01-01", "2005-12-31T11:00Z",
    [86400, 21897, 48255, 74604, 20783, 24203, 72301, 75717, 20060, 20783, 75717, 76439]],
  ["Honolulu", "2048-12-31", "2048-12-31T10:00Z",
    [86400, 25737, 45295, 64851, 24846, 27696, 62892, 65742, 24287, 24846, 65742, 66301]],
];

for (const [name, date, midnight, expected] of examples) {
  test("SunlitCore timing for " + name + " on " + date, () => {
    const { start, end, sunrise, noon, sunset, golden, blue } = lightWindows(city(name), date);
    assert.equal(start, Date.parse(midnight));
    const values = [end, sunrise[0] ?? null, noon, sunset.at(-1) ?? null,
      ...[golden, blue].flatMap(band => [
        ...(band.morning.at(-1) ?? [null, null]), ...(band.evening[0] ?? [null, null]),
      ])];
    assert.deepEqual(values.map(t => t === null ? null : Math.round((t - start) / 1000)), expected);
  });
}

test("every city has a local day with both light transitions at the equinox", () => {
  assert.equal(new Set(cities.map(place => place.en)).size, 21);
  assert.equal(new Set(cities.map(place => place.ja)).size, 21);
  for (const place of cities) {
    const { track, start, end, sunrise, noon, sunset, golden, blue } = lightWindows(place, "2026-03-20");
    assert(track.every(Number.isFinite));
    for (const events of [sunrise, sunset, blue.morning, blue.evening, golden.morning, golden.evening]) {
      assert.equal(events.length, 1);
    }
    assert(start < blue.morning[0][0] && blue.morning[0][1] === golden.morning[0][0]);
    assert(golden.morning[0][0] < sunrise[0] && sunrise[0] < golden.morning[0][1]);
    assert(golden.morning[0][1] < noon && noon < golden.evening[0][0]);
    assert(golden.evening[0][0] < sunset[0] && sunset[0] < golden.evening[0][1]);
    assert(golden.evening[0][1] === blue.evening[0][0] && blue.evening[0][1] < end);
  }
});

test("Tromsø keeps both windows on the morning after an evening crosses midnight", () => {
  for (const [date, band, minutes] of [
    ["2026-04-28", "blue", 2], ["2026-05-05", "golden", 9],
    ["2026-08-08", "golden", 22], ["2026-08-09", "golden", 2], ["2026-08-15", "blue", 14],
  ]) {
    const report = lightWindows(city("Tromsø"), date);
    const [early, later] = report[band].morning;
    assert.equal(early[0], report.start);
    assert.equal(Math.round((early[1] - report.start) / 60000), minutes);
    assert(early[1] < later[0] && later[0] < later[1] && later[1] < report.noon);
  }
});

test("Tromsø keeps two sunsets on one local date", () => {
  const { start, sunrise, sunset, end } = lightWindows(city("Tromsø"), "2026-07-27");
  assert.deepEqual(sunset.map(t => Math.floor((t - start) / 60000)), [13, 1439]);
  assert(sunset[0] < sunrise[0] && sunrise[0] < sunset[1] && sunset[1] < end);
});

test("rejects unknown places, invalid dates and rollovers", () => {
  assert.equal(lightWindows({}, "2026-01-01"), null);
  for (const date of ["", "2026-02-29", "2024-02-30", "2028-1-2", "2026-01-32", "2005-12-31",
    "2049-01-01", "2026-01-01T12:00Z", "2026-13-01"]) {
    assert.equal(lightWindows(city("Tokyo"), date), null);
  }
});

const web = path => readFileSync(new URL("../web/" + path, import.meta.url), "utf8");
const paths = { en: "golden-hour-calculator", ja: "ja/golden-hour-calculator" };

test("localized calculators link to one another and preserve their own Apple campaigns", () => {
  for (const [language, path] of Object.entries(paths)) {
    const html = web(path + ".html");
    const canonical = "https://sunlit-app.vercel.app/" + path;
    assert(html.includes('<html lang="' + language + '">'));
    assert(html.includes('rel="canonical" href="' + canonical + '"'));
    assert(web("sitemap.xml").includes("<loc>" + canonical + "</loc>"));
    assert(web("index.html").includes('href="/' + path + '"'));
    for (const [lang, peer] of Object.entries({ ...paths, "x-default": paths.en })) {
      assert(html.includes('hreflang="' + lang + '" href="https://sunlit-app.vercel.app/' + peer + '"'));
    }
    const campaigns = language === "ja" ? ["golden_hour_ja", "golden_hour_ja"] : ["hero-golden-hour-calculator", "mid-golden-hour"];
    const links = [...html.matchAll(/href="(https:\/\/apps\.apple\.com[^"]+)" data-aso-cta="([^"]+)"/g)];
    assert.equal(links.length, campaigns.length);
    assert.equal(new Set(links.map(match => match[2])).size, links.length);
    for (const [i, [, href]] of links.entries()) {
      const url = new URL(href.replaceAll("&amp;", "&"));
      assert.equal(url.pathname, (language === "ja" ? "/jp" : "") + "/app/id6804486604");
      assert.deepEqual(Object.fromEntries(url.searchParams), { ct: campaigns[i], mt: "8", pt: "128877661" });
    }
  }
});
