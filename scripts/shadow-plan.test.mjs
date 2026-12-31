import assert from "node:assert/strict";
import test from "node:test";
import { readFileSync } from "node:fs";
import { shadow, readAngleOrLength } from "../web/shadow-plan.js";

const example = { height: 2, distance: 3, altitude: 30, azimuth: 225 };

test("the worked example agrees with the ground marker and bearing", () => {
  const { length, bearing, edge } = shadow(example);
  assert.equal(length.toFixed(2), "3.46");
  assert.equal(bearing, 45);
  assert.equal(edge.toFixed(2), "33.69");
  assert.equal((length - example.distance).toFixed(2), "0.46");
  assert.equal(shadow({ ...example, altitude: 60 }).length.toFixed(2), "1.15");
});

test("the edge angle gives the marker distance for any common unit", () => {
  for (const height of [0.1, 1, 12.75, 120]) {
    for (const distance of [0.5, 17, 90]) {
      const values = { ...example, height, distance };
      const { edge } = shadow(values);
      assert(Math.abs(shadow({ ...values, altitude: edge }).length - distance) < 1e-9);
      assert(shadow({ ...values, altitude: edge - .01 }).length > distance);
      assert(shadow({ ...values, altitude: edge + .01 }).length < distance);
    }
  }
});

test("direction wraps through north, with no bearing at the horizon or zenith", () => {
  for (const [azimuth, expected] of [[0, 180], [90, 270], [180, 0], [359.9, 179.9], [360, 180]]) {
    assert(Math.abs(shadow({ ...example, azimuth }).bearing - expected) < 1e-9);
  }
  for (const [altitude, length] of [[0, null], [90, 0]]) {
    const result = shadow({ ...example, altitude });
    assert.equal(result.length, length);
    assert.equal(result.bearing, null);
  }
});

test("invalid or unbounded input never reaches the diagram", () => {
  for (const partial of [{ height: 0 }, { height: Infinity }, { height: 1001 }, { distance: -1 },
    { distance: NaN }, { altitude: -1 }, { altitude: 91 }, { azimuth: -4 }, { azimuth: 361 }]) {
    assert.equal(shadow({ ...example, ...partial }), null);
  }
});

test("Japanese numerals work without accepting signs, fractions, or pasted units", () => {
  for (const [raw, value] of [["３０．７４",30.74],["　１８５.４９　",185.49],["1,75",1.75],["５，２",5.2],["1０00",1000]]) {
    assert.equal(readAngleOrLength(raw), value);
  }
  for (const raw of ["", "　", "1.005", "2 m", "③", "２分の１", "-1", "1,002", "１２,３.４", "１２。３", "1e2", "1 00"]) {
    assert(Number.isNaN(readAngleOrLength(raw)), raw);
  }
});

const page = path => readFileSync(new URL("../web/" + path + ".html", import.meta.url), "utf8");
const tokyo = page("ja/kage-no-nagasa");

test("Tokyo examples match the SunlitCore output for a two-meter post", () => {
  // 35°39′ N, 139°44′ E, 0 m. SolarPositionSPA apparent altitude, JST, 2026.
  const examples = [
    ["6月21日", "9", 52.87, 97.83, "1.51", "277.83"],
    ["6月21日", "12", 77.24, 198.13, "0.45", "18.13"],
    ["6月21日", "15", 45.91, 267.90, "1.94", "87.90"],
    ["12月22日", "9", 19.96, 141.30, "5.51", "321.30"],
    ["12月22日", "12", 30.74, 185.49, "3.36", "5.49"],
    ["12月22日", "15", 14.31, 226.59, "7.84", "46.59"],
  ];
  const presets = [...tokyo.matchAll(/data-angle="([\d.]+)" data-azimuth="([\d.]+)"[^>]*>([^<]*)<\/button>/g)];
  assert.equal(presets.length, examples.length);
  const group = tokyo.indexOf('class="tokyo-examples"');
  assert(group >= 0 && group < tokyo.indexOf('name="units"'));
  for (const [index, [date, hour, altitude, azimuth, expected, direction]] of examples.entries()) {
    const [, alt, az, label] = presets[index];
    assert.equal(label, date + " " + hour + "時");
    assert.equal(Number(alt), altitude);
    assert.equal(Number(az), azimuth);
    const { length, bearing } = shadow({ ...example, altitude, azimuth });
    assert.equal(length.toFixed(2), expected);
    assert.equal(bearing.toFixed(2), direction);
  }
  assert.match(tokyo, /data-reach>3\.36 m</);
  assert.match(tokyo, /data-direction>5\.49°</);
  assert.match(tokyo, /name="altitude"[^>]*value="30\.74"/);
  assert.match(tokyo, /name="azimuth"[^>]*value="185\.49"/);
});

test("each language declares the same alternates and every Japanese CTA keeps its campaign", () => {
  const langs = { en: "shadow-length-calculator", de: "de/schattenlaenge-berechnen", ja: "ja/kage-no-nagasa" };
  for (const [locale, file] of Object.entries(langs)) {
    const html = page(file);
    assert(html.includes('<html lang="' + locale + '">'));
    assert(html.includes('rel="canonical" href="https://sunlit-app.vercel.app/' + file + '"'));
    for (const [lang, path] of Object.entries({ ...langs, "x-default": langs.en })) {
      assert(html.includes('hreflang="' + lang + '" href="https://sunlit-app.vercel.app/' + path + '"'));
    }
  }
  const urls = [...tokyo.matchAll(/href="(https:\/\/apps\.apple\.com[^"]+)"/g)];
  assert.equal(urls.length, 2);
  for (const [, href] of urls) {
    const u = new URL(href.replaceAll("&amp;", "&"));
    assert.equal(u.pathname, "/jp/app/id6804486604");
    assert.deepEqual(Object.fromEntries(u.searchParams), { ct: "shadow_tokyo_ja", mt: "8", pt: "128877661", ppid: "1e3ce224-d90c-424d-b3af-7fbe1ff91a34" });
    assert.equal(u.hash, "");
  }
});
