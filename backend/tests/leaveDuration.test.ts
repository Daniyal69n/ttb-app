import { describe, expect, it } from "vitest";
import {
  calendarDaysBetween,
  leaveDaysForApplications,
  leaveDaysForYear,
} from "../src/services/leaveDuration.js";

describe("calendar leave duration", () => {
  it("counts Thursday through Monday as five inclusive calendar days", () => {
    expect(calendarDaysBetween("2026-12-10", "2026-12-14")).toBe(5);
  });

  it("counts Thursday through Tuesday as six inclusive calendar days", () => {
    expect(calendarDaysBetween("2026-12-10", "2026-12-15")).toBe(6);
  });

  it("includes weekends, holidays, and legacy null parts in annual usage", () => {
    expect(leaveDaysForYear({
      fromDate: "2026-12-10",
      toDate: "2026-12-14",
      dayBreakdown: [
        { date: "2026-12-10", part: "fullDay" },
        { date: "2026-12-11", part: "fullDay" },
        { date: "2026-12-12", part: null },
        { date: "2026-12-13", part: null },
        { date: "2026-12-14", part: "fullDay" },
      ],
    }, 2026)).toBe(5);
  });

  it("preserves half-day usage and limits usage to the requested year", () => {
    const application = {
      fromDate: "2026-12-31",
      toDate: "2027-01-01",
      dayBreakdown: [
        { date: "2026-12-31", part: "firstHalf" },
        { date: "2027-01-01", part: "fullDay" },
      ],
    };

    expect(leaveDaysForYear(application, 2026)).toBe(0.5);
    expect(leaveDaysForYear(application, 2027)).toBe(1);
  });

  it("sums calendar-day reservations across pending and approved applications", () => {
    const reservations = [
      {
        fromDate: "2026-12-10",
        toDate: "2026-12-11",
        dayBreakdown: [
          { date: "2026-12-10", part: "fullDay" },
          { date: "2026-12-11", part: "firstHalf" },
        ],
      },
      {
        fromDate: "2026-12-12",
        toDate: "2026-12-12",
        dayBreakdown: [{ date: "2026-12-12", part: "fullDay" }],
      },
    ];

    expect(leaveDaysForApplications(reservations, 2026)).toBe(2.5);
  });
});
