import test from "node:test";
import assert from "node:assert/strict";

import {
  getIstanbulBookingTime,
  getMaxTenisDate,
  getWeekRange,
  hasBookingTimeStarted,
  isDateAllowed,
  isSalonBookingPaused,
} from "./dateRules.js";

test("İstanbul saati UTC+3 olarak hesaplanır", () => {
  assert.equal(
    getIstanbulBookingTime(new Date("2026-12-20T20:30:00Z")),
    "2026-12-20T23:30"
  );
});

test("salon yalnızca bugünden içinde bulunulan haftanın pazarına kadar açılır", () => {
  assert.equal(getWeekRange("2026-12-20").end, "2026-12-20");
  assert.equal(getWeekRange("2026-12-21").end, "2026-12-27");
  assert.equal(isDateAllowed("salon", "2026-12-19", "2026-12-20"), false);
  assert.equal(isDateAllowed("salon", "2026-12-20", "2026-12-20"), true);
});

test("tenis için bugün ve yarın seçilebilir", () => {
  assert.equal(getMaxTenisDate("2026-12-20"), "2026-12-21");
  assert.equal(isDateAllowed("tenis", "2026-12-21", "2026-12-20"), true);
  assert.equal(isDateAllowed("tenis", "2026-12-22", "2026-12-20"), false);
});

test("başlamış veya geçmiş saat seçilemez", () => {
  assert.equal(hasBookingTimeStarted("2026-12-20", "23:30", "2026-12-20T23:30"), true);
  assert.equal(hasBookingTimeStarted("2026-12-20", "23:31", "2026-12-20T23:30"), false);
});

test("salon rezervasyonu pazartesi 09.00'a kadar duraklatılır", () => {
  assert.equal(isSalonBookingPaused("2026-12-21T00:00"), true);
  assert.equal(isSalonBookingPaused("2026-12-21T08:59"), true);
  assert.equal(isSalonBookingPaused("2026-12-21T09:00"), false);
  assert.equal(isSalonBookingPaused("2026-12-22T08:00"), false);
});
