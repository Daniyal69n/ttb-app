import { describe, expect, it } from "vitest";
import { Payroll, SalaryRecord } from "../src/models/payroll.js";
import {
  calculatePayrollAmounts,
  collectPayrollAbsences,
  eligiblePayrollLeaveApplications,
  isScheduledWorkDay,
  payrollCalendarSummary,
  shouldGenerateAutomaticLwp,
} from "../src/services/payrollCalculations.js";

describe("payroll calculations", () => {
  it("uses a fixed 30-day divisor and deducts approved LWP", () => {
    expect(calculatePayrollAmounts(30000, 1, 0)).toEqual({
      perDaySalary: 1000,
      lwpEquivalentDays: 1,
      deduction: 1000,
      netPayable: 29000,
    });
    expect(calculatePayrollAmounts(30000, 5, 0).deduction).toBe(5000);
  });

  it("prevents duplicate payroll periods and salary effective dates", () => {
    expect(Payroll.schema.indexes()).toContainEqual([
      { employee: 1, period: 1 },
      { unique: true },
    ]);
    expect(SalaryRecord.schema.indexes()).toContainEqual([
      { employee: 1, effectiveDate: 1 },
      { unique: true },
    ]);
  });

  it.each([
    [0, 0],
    [1, 0],
    [2, 1],
    [3, 1],
    [4, 2],
    [5, 2],
  ])("converts %i half-days into %i complete LWP equivalents", (halfDays, expected) => {
    expect(calculatePayrollAmounts(30000, 0, halfDays).lwpEquivalentDays).toBe(expected);
    if (halfDays === 1) {
      expect(calculatePayrollAmounts(30000, 0, halfDays).deduction).toBe(0);
    }
  });

  it("excludes paid leave and de-duplicates overlapping LWP and half-day sources", () => {
    const result = collectPayrollAbsences(
      [
        { date: "2026-01-01", category: "CL", part: "fullDay" },
        { date: "2026-01-02", category: "SL", part: "firstHalf" },
        { date: "2026-01-03", category: "EOL", part: "fullDay" },
        { date: "2026-01-04", category: "EOL", part: "firstHalf" },
      ],
      [
        { date: "2026-01-01", status: "LWP" },
        { date: "2026-01-03", status: "H", halfDayAuthorizedAt: "2026-02-01" },
        { date: "2026-01-04", status: "H", halfDayAuthorizedAt: "2026-02-01" },
        { date: "2026-01-05", status: "H", halfDayAuthorizedAt: "2026-02-01" },
        { date: "2026-01-06", status: "H" },
      ],
    );

    expect(result.lwpDays).toBe(1);
    expect(result.halfDays).toBe(2);
    expect(result.lwpDates).toEqual(["2026-01-03"]);
    expect(result.halfDayDates).toEqual(["2026-01-04", "2026-01-05"]);
  });

  it("uses only approved leave and excludes STL from salary deductions", () => {
    const approved = eligiblePayrollLeaveApplications([
      { status: "Approved", category: "EOL", fromDate: "2026-01-01" },
      { status: "Approved", category: "CL", fromDate: "2026-01-02" },
      { status: "Approved", category: "SL", fromDate: "2026-01-03" },
      { status: "Pending", category: "EOL", fromDate: "2026-01-04" },
      { status: "Rejected", category: "EOL", fromDate: "2026-01-05" },
      { status: "Approved", category: "STL", fromDate: "2026-01-06" },
    ]);

    expect(approved.map((application) => application.fromDate)).toEqual([
      "2026-01-01",
      "2026-01-02",
      "2026-01-03",
    ]);
  });

  it("does not schedule LWP on Sundays or configured holidays", () => {
    const holidays = new Set(["2026-01-05"]);
    expect(isScheduledWorkDay("2026-01-04", holidays)).toBe(false);
    expect(isScheduledWorkDay("2026-01-05", holidays)).toBe(false);
    expect(isScheduledWorkDay("2026-01-03", holidays)).toBe(true);
  });

  it("does not create automatic LWP for attendance, standby, or approved leave", () => {
    const holidays = new Set<string>();
    expect(shouldGenerateAutomaticLwp("2026-01-05", holidays, false, false)).toBe(true);
    expect(shouldGenerateAutomaticLwp("2026-01-05", holidays, true, false)).toBe(false);
    expect(shouldGenerateAutomaticLwp("2026-01-05", holidays, false, true)).toBe(false);
    expect(shouldGenerateAutomaticLwp("2026-01-04", holidays, false, false)).toBe(false);
  });

  it("counts unique holidays once when calculating annual scheduled days", () => {
    const report = payrollCalendarSummary(2024, [
      "2024-01-01",
      "2024-01-01",
      "2025-01-01",
    ]);

    expect(report.totalCalendarDays).toBe(366);
    expect(report.holidayDates).toEqual(["2024-01-01"]);
    expect(report.scheduledWorkingDays).toBe(366 - report.sundays - 1);
  });
});
