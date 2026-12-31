import { altitude } from "./solar-position.js";

// GeoNames, CC BY 4.0. Same locations and elevations as Sunlit's cities.bin.
export const cities = [
  ["Tokyo", "東京", 35.6895, 139.69171, 44, "Asia/Tokyo"],
  ["Sapporo", "札幌", 43.06667, 141.35, 26, "Asia/Tokyo"],
  ["Yokohama", "横浜", 35.43333, 139.65, 21, "Asia/Tokyo"],
  ["Kyoto", "京都", 35.02107, 135.75385, 50, "Asia/Tokyo"],
  ["Osaka", "大阪", 34.69379, 135.50107, 4, "Asia/Tokyo"],
  ["Naha", "那覇", 26.213, 127.67851, 1, "Asia/Tokyo"],
  ["Auckland", "オークランド", -36.84853, 174.76349, 43, "Pacific/Auckland"],
  ["Berlin", "ベルリン", 52.52437, 13.41053, 74, "Europe/Berlin"],
  ["Cape Town", "ケープタウン", -33.92584, 18.42322, 25, "Africa/Johannesburg"],
  ["Chicago", "シカゴ", 41.85003, -87.65005, 179, "America/Chicago"],
  ["Honolulu", "ホノルル", 21.30694, -157.85833, 5, "Pacific/Honolulu"],
  ["London", "ロンドン", 51.50853, -0.12574, 25, "Europe/London"],
  ["Los Angeles", "ロサンゼルス", 34.05223, -118.24368, 89, "America/Los_Angeles"],
  ["New Delhi", "ニューデリー", 28.62137, 77.2148, 211, "Asia/Kolkata"],
  ["New York City", "ニューヨーク", 40.71427, -74.00597, 10, "America/New_York"],
  ["Paris", "パリ", 48.85341, 2.3488, 42, "Europe/Paris"],
  ["San Francisco", "サンフランシスコ", 37.77493, -122.41942, 16, "America/Los_Angeles"],
  ["Singapore", "シンガポール", 1.28967, 103.85007, 23, "Asia/Singapore"],
  ["Sydney", "シドニー", -33.86785, 151.20732, 58, "Australia/Sydney"],
  ["Toronto", "トロント", 43.70643, -79.39864, 161, "America/Toronto"],
  ["Tromsø", "トロムソ", 69.6489, 18.95508, 0, "Europe/Oslo"],
].map(([en, ja, latitude, longitude, elevation, timeZone]) =>
  ({ en, ja, latitude, longitude, elevation, timeZone }));

const minute = 60000;
const day = 1440 * minute;
const step = 5 * minute;
const iso = time => new Date(time).toISOString().slice(0, 10);

function dateFormatter(timeZone) {
  const format = new Intl.DateTimeFormat("en-US", { timeZone, year: "numeric", month: "2-digit", day: "2-digit" });
  return time => {
    const parts = Object.fromEntries(format.formatToParts(time).map(({ type, value }) => [type, value]));
    return parts.year + "-" + parts.month + "-" + parts.day;
  };
}

// Find each midnight independently in the city's clock, including short and long days.
// Every listed zone has whole-minute offsets throughout the supported period.
function midnight(utcDate, localDate) {
  const target = iso(utcDate);
  let lo = -900, hi = 900;
  while (hi - lo > 1) {
    const mid = Math.floor((lo + hi) / 2);
    if (localDate(utcDate + mid * minute) < target) lo = mid;
    else hi = mid;
  }
  return utcDate + hi * minute;
}

export function lightWindows(city, date) {
  if (!cities.includes(city) || !/^\d{4}-\d{2}-\d{2}$/.test(date) ||
      date < "2006-01-01" || date > "2048-12-31") return null;
  const utc = Date.parse(date + "T00:00:00Z");
  if (!Number.isFinite(utc) || iso(utc) !== date) return null;
  const localDate = dateFormatter(city.timeZone);
  const start = midnight(utc, localDate);
  const end = midnight(utc + day, localDate);
  const track = [];
  for (let t = start; t <= end; t += step) track.push(altitude(t, city));

  // SolarDay.swift refines the highest sample with a parabola through its neighbors.
  const peak = track.indexOf(Math.max(...track));
  const left = track[peak - 1], right = track[peak + 1];
  const offset = .5 * (left - right) / (left - 2 * track[peak] + right);
  const noon = start + (peak + offset) * step;

  // GoldenHour.swift brackets the signed depth of a band, then bisects to one second.
  function intervals(lower, upper = Infinity) {
    const inside = angle => angle >= lower && angle < upper;
    const spans = [];
    let open = inside(track[0]) ? start : null;
    for (let i = 1; i < track.length; i++) {
      const nowInside = inside(track[i]);
      if (nowInside === (open !== null)) continue;
      let hi = start + i * step, lo = hi - step;
      while (hi - lo > 1000) {
        const mid = (lo + hi) / 2;
        if (inside(altitude(mid, city)) === nowInside) hi = mid;
        else lo = mid;
      }
      const crossing = (lo + hi) / 2;
      if (nowInside) open = crossing;
      else {
        spans.push([open, crossing]);
        open = null;
      }
    }
    if (open !== null) spans.push([open, end]);
    return spans;
  }

  // At high latitudes a band can straddle solar noon or continue through midnight.
  function split(lower, upper) {
    const spans = intervals(lower, upper);
    return {
      morning: spans.filter(([from]) => from < noon).map(([from, to]) => [from, Math.min(to, noon)]),
      evening: spans.filter(([, to]) => to > noon).map(([from, to]) => [Math.max(from, noon), to]),
    };
  }
  // Near the Arctic Circle even sunrise or sunset can occur twice on a local date.
  const daylight = intervals(-.83337);
  const sunrise = daylight.map(([from]) => from).filter(t => t > start);
  const sunset = daylight.map(([, to]) => to).filter(t => t < end);
  return { start, end, track, sunrise, noon, sunset, golden: split(-4, 6), blue: split(-6, -4) };
}

const byId = id => document.getElementById(id);

function draw({ start, end, noon, track }) {
  // Elapsed time across this local day, including days when the clocks change.
  const high = Math.max(10, ...track);
  const low = Math.min(-10, ...track);
  const y = angle => 12 + 112 * (high - angle) / (high - low);
  const path = track.map((angle, i) => (600 * i / (track.length - 1)).toFixed(2) + "," + y(angle).toFixed(2));
  byId("sun-track").setAttribute("points", path.join(" "));
  byId("high-sun").setAttribute("transform", "translate(" + 600 * (noon - start) / (end - start) + " " + y(Math.max(...track)) + ")");
  byId("horizon").setAttribute("d", "M0 " + y(0) + "H600");
  for (const [id, top, bottom] of [["gold-band", 6, -4], ["blue-band", -4, -6]]) {
    byId(id).setAttribute("y", y(top));
    byId(id).setAttribute("height", y(bottom) - y(top));
  }
}

function connect() {
  const language = document.documentElement.lang;
  const ja = language === "ja";
  const city = byId("city"), date = byId("local-date");
  const results = byId("light-results");
  const ordered = ja ? cities : [...cities].sort((a, b) => a.en.localeCompare(b.en, "en"));
  for (const place of ordered) city.add(new Option(place[language], place.en));
  city.value = ja ? "Tokyo" : "New York City";
  let followToday = true;

  function update() {
    const place = ordered[city.selectedIndex];
    const { latitude, longitude, timeZone } = place;
    if (followToday) date.value = dateFormatter(timeZone)(Date.now());
    const report = lightWindows(place, date.value);
    byId("previous").disabled = !report || date.value === date.min;
    byId("next").disabled = !report || date.value === date.max;
    byId("date-error").hidden = !!report;
    date.setAttribute("aria-invalid", String(!report));
    results.hidden = !report;
    if (!report) return;

    const { start, end, sunrise, noon, sunset } = report;
    const clock = new Intl.DateTimeFormat("en-GB", { timeZone, hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
    const time = t => t === end ? "24:00" : clock.format(t);
    const local = new Intl.DateTimeFormat(language, { timeZone, dateStyle: "long" }).format(start);
    byId("local-day").textContent = place[language] + " · " + local;
    byId("location").textContent = timeZone + " · " + latitude + "°, " + longitude + "°";
    for (const [key, times] of Object.entries({ sunrise, noon: [noon], sunset })) {
      byId(key).textContent = times.length ? times.map(time).join(ja ? "、" : ", ") : (ja ? "なし" : "None");
    }
    for (const band of ["golden", "blue"]) {
      for (const half of ["morning", "evening"]) {
        const windows = report[band][half];
        const slot = byId(half + "-" + band);
        slot.textContent = windows.length ? "" : (ja ? "該当なし" : "No window");
        for (const [from, to] of windows) {
          const line = document.createElement("div");
          line.textContent = time(from) + (ja ? "〜" : " to ") + time(to);
          const duration = document.createElement("small");
          const mins = Math.round((to - from) / minute);
          duration.textContent = ja ? (mins ? "約" + mins + "分" : "1分未満") : (mins || "<1") + " min";
          line.append(" ", duration);
          slot.append(line);
        }
      }
    }
    const note = byId("day-note");
    note.textContent = "";
    if (!sunrise.length && !sunset.length) {
      note.textContent = report.track[0] > -.83337 ? note.dataset.day : note.dataset.night;
    } else if (end - start !== day) {
      note.textContent = note.dataset.change.replace("{hours}", (end - start) / 3600000);
    }
    draw(report);
  }

  city.addEventListener("change", update);
  date.addEventListener("input", () => { followToday = false; update(); });
  for (const [id, amount] of [["previous", -1], ["today", 0], ["next", 1]]) {
    byId(id).addEventListener("click", () => {
      followToday = amount === 0;
      if (amount) date.value = iso(date.valueAsNumber + amount * day);
      update();
    });
  }
  update();
  byId("light-plan").hidden = false;
  byId("light-example").hidden = true;
}

if (typeof document !== "undefined") connect();
