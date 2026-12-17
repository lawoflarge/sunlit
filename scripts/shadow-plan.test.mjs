import assert from "node:assert/strict";
import test from "node:test";
import { shadow } from "../web/shadow-plan.js";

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
