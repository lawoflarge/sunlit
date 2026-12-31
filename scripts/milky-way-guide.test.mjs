import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const page = readFileSync(new URL("../web/milky-way-photography-planner.html", import.meta.url), "utf8");
const plain = html => html.replace(/<[^>]+>/g, "").replace(/\s+/g, " ");
const guide = plain(page.slice(page.indexOf("<main")));

test("the first store link follows a free twilight check and the Pro disclosure", () => {
  const beforeBadge = plain(page.slice(page.indexOf("<h1>"), page.indexOf('class="aso-badge"')));
  assert.match(beforeBadge, /Data → Twilight/);
  assert.match(beforeBadge, /Astronomical dusk/);
  assert.match(beforeBadge, /free/i);
  assert.match(beforeBadge, /today at your current location/i);
  assert.match(beforeBadge, /Milky Way window.*Sunlit Pro.*one-time purchase/i);
  assert.doesNotMatch(guide, /free forever in all four views/i);
  for (const name of ["description", "og:description", "twitter:description"]) {
    const tag = page.split("\n").find(line => line.includes('="' + name + '"'));
    assert.match(tag, /free.*Sunlit Pro/i);
  }
});

test("the guide distinguishes excluded minutes from a lower grade", () => {
  assert.match(guide, /more than 10° above the horizon/);
  assert.match(guide, /more than 18° below the horizon/);
  assert.match(guide, /excludes[^.]*above the horizon and at least 30% illuminated/i);
  assert.match(guide, /below 30%[^.]*one grade[^.]*Poor/);
  assert.match(guide, /longest continuous/i);
  assert.match(guide, /Best moment[^.]*highest/i);
  assert.doesNotMatch(guide, /bright moon during the dark window drops|shoot it at midnight/i);
});

test("two Sydney nights match the Pro planner in local time", () => {
  // DayReport.milkyWayVisibility() at 9e54326 and cae4d3d, Sydney city center
  // (-33.86785, 151.20732, 58 m), Australia/Sydney. Times as displayed to the minute.
  const nights = [...page.matchAll(/<li>([\s\S]*?)<\/li>/g)].map(m => plain(m[1]));
  assert.match(guide, /Sydney[^.]*July 2027/);
  assert.ok(nights.some(night => /July 18.*moonlight.*no window/i.test(night)));
  assert.ok(nights.some(night => /July 24.*6:37 PM.*10:22 PM.*9:35 PM/.test(night)));
  assert.match(guide, /light pollution/i);
});
