import { describe, expect, it } from "vitest";
import { pairedHalfLeaveDays } from "./leaveDuration.js";
import { attendanceNeedsExecutiveApproval, automaticCheckoutAt } from "../utils/date.js";

describe("company attendance rules", () => {
  it("counts two half leaves as one complete leave", () => {
    expect(pairedHalfLeaveDays(["firstHalf", "secondHalf"])).toBe(1);
    expect(pairedHalfLeaveDays(["firstHalf"])).toBe(0.5);
    expect(pairedHalfLeaveDays(["fullDay", "firstHalf", "secondHalf"])).toBe(2);
  });

  it("requires approval after 11:00 AM Pakistan time", () => {
    expect(attendanceNeedsExecutiveApproval(new Date("2026-12-08T06:00:00.000Z"))).toBe(false);
    expect(attendanceNeedsExecutiveApproval(new Date("2026-12-08T06:30:00.000Z"))).toBe(true);
  });

  it("lets standby check in from 9:00 AM through 6:00 PM without approval", () => {
    expect(attendanceNeedsExecutiveApproval(new Date("2026-12-08T06:30:00.000Z"), "SB")).toBe(false);
    expect(attendanceNeedsExecutiveApproval(new Date("2026-12-08T13:00:00.000Z"), "SB")).toBe(false);
    expect(attendanceNeedsExecutiveApproval(new Date("2026-12-08T03:30:00.000Z"), "SB")).toBe(true);
    expect(attendanceNeedsExecutiveApproval(new Date("2026-12-08T13:30:00.000Z"), "SB")).toBe(true);
  });

  it("checks an open session out at 6:01 PM Pakistan time", () => {
    const checkIn = new Date("2026-12-08T05:00:00.000Z");
    expect(automaticCheckoutAt(checkIn, new Date("2026-12-08T13:00:00.000Z"))).toBeNull();
    expect(automaticCheckoutAt(checkIn, new Date("2026-12-08T13:01:00.000Z"))?.toISOString())
      .toBe("2026-12-08T13:01:00.000Z");
    const lateCheckIn = new Date("2026-12-08T13:30:00.000Z");
    expect(automaticCheckoutAt(lateCheckIn, new Date("2026-12-08T15:00:00.000Z"))).toBeNull();
    expect(automaticCheckoutAt(lateCheckIn, new Date("2026-12-09T13:01:00.000Z"))?.toISOString())
      .toBe("2026-12-09T13:01:00.000Z");
  });
});
