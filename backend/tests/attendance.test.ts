import { describe, expect, it } from "vitest";
import { attendanceRestoreQuery } from "../src/services/attendance.js";

describe("attendance session restoration", () => {
  it("includes today's sessions and open sessions from prior dates", () => {
    const start = new Date("2026-03-02T00:00:00.000Z");
    const end = new Date("2026-03-03T00:00:00.000Z");

    expect(attendanceRestoreQuery("employee-id", start, end)).toEqual({
      user: "employee-id",
      $or: [
        { checkInAt: { $gte: start, $lt: end } },
        { checkOutAt: { $exists: false } },
      ],
    });
  });
});
