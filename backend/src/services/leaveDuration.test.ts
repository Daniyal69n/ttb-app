import { describe, expect, it } from "vitest";
import { pairedHalfLeaveDays } from "./leaveDuration.js";
import { attendanceNeedsExecutiveApproval } from "../utils/date.js";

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
});
