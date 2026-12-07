export type PayrollLeaveDay = {
  date: string;
  category: "CL" | "SL" | "EOL";
  part: "fullDay" | "firstHalf" | "secondHalf" | null;
};

export type PayrollAttendanceDay = {
  date: string;
  status: "Present" | "LWP" | "H" | "Missing Check-out";
  halfDayAuthorizedAt?: string | Date | null;
};

export type PayrollLeaveApplication = {
  status: string;
  category: string;
  fromDate: string;
  toDate?: string;
  user?: { toString(): string };
  dayBreakdown?: { date: string; part: string | null }[];
};

export type EligiblePayrollLeaveApplication = PayrollLeaveApplication & {
  status: "Approved";
  category: "CL" | "SL" | "EOL";
};

export function eligiblePayrollLeaveApplications(
  applications: PayrollLeaveApplication[],
) : EligiblePayrollLeaveApplication[] {
  return applications.filter((application): application is EligiblePayrollLeaveApplication =>
      application.status === "Approved" &&
      ["CL", "SL", "EOL"].includes(application.category),
  );
}

export function collectPayrollAbsences(
  leaveDays: PayrollLeaveDay[],
  attendanceDays: PayrollAttendanceDay[],
) {
  const paidLeaveDates = new Set<string>();
  const lwpDates = new Set<string>();
  const halfDayDates = new Set<string>();

  for (const leaveDay of leaveDays) {
    if (leaveDay.category === "CL" || leaveDay.category === "SL") {
      paidLeaveDates.add(leaveDay.date);
    } else if (leaveDay.part === "fullDay" || leaveDay.part === null) {
      lwpDates.add(leaveDay.date);
    } else {
      halfDayDates.add(leaveDay.date);
    }
  }

  for (const attendanceDay of attendanceDays) {
    if (attendanceDay.status === "LWP") lwpDates.add(attendanceDay.date);
    if (attendanceDay.status === "H" && attendanceDay.halfDayAuthorizedAt) {
      halfDayDates.add(attendanceDay.date);
    }
  }

  for (const date of paidLeaveDates) {
    lwpDates.delete(date);
    halfDayDates.delete(date);
  }
  for (const date of lwpDates) halfDayDates.delete(date);

  return {
    lwpDays: lwpDates.size,
    halfDays: halfDayDates.size,
    lwpDates: [...lwpDates].sort(),
    halfDayDates: [...halfDayDates].sort(),
  };
}

export function calculatePayrollAmounts(
  monthlySalary: number,
  lwpDays: number,
  halfDays: number,
) {
  if (
    !Number.isFinite(monthlySalary) ||
    monthlySalary <= 0 ||
    !Number.isFinite(lwpDays) ||
    lwpDays < 0 ||
    !Number.isInteger(halfDays) ||
    halfDays < 0
  ) {
    throw new Error("Payroll inputs must be valid non-negative amounts.");
  }
  const perDaySalary = roundCurrency(monthlySalary / 30);
  const halfDayLwpEquivalents = Math.floor(halfDays / 2);
  const lwpEquivalentDays = lwpDays + halfDayLwpEquivalents;
  const deduction = roundCurrency(
    (monthlySalary / 30) * lwpEquivalentDays,
  );
  return {
    perDaySalary,
    lwpEquivalentDays,
    deduction,
    netPayable: roundCurrency(monthlySalary - deduction),
  };
}

export function roundCurrency(value: number) {
  return Math.round((value + Number.EPSILON) * 100) / 100;
}

export function isScheduledWorkDay(date: string, holidays: ReadonlySet<string>) {
  const day = new Date(`${date}T00:00:00Z`).getUTCDay();
  return day !== 0 && !holidays.has(date);
}

export function shouldGenerateAutomaticLwp(
  date: string,
  holidays: ReadonlySet<string>,
  hasAttendance: boolean,
  hasApprovedLeave: boolean,
) {
  return (
    isScheduledWorkDay(date, holidays) &&
    !hasAttendance &&
    !hasApprovedLeave
  );
}

export function payrollCalendarSummary(year: number, holidays: string[]) {
  const holidaySet = new Set(holidays.filter((date) => date.startsWith(`${year}-`)));
  let sundays = 0;
  let scheduledWorkingDays = 0;
  const totalCalendarDays = new Date(Date.UTC(year + 1, 0, 1)).getTime() -
    new Date(Date.UTC(year, 0, 1)).getTime();
  const daysInYear = totalCalendarDays / (24 * 60 * 60 * 1000);
  for (let day = 1; day <= daysInYear; day++) {
    const current = new Date(Date.UTC(year, 0, day));
    const dateKey = current.toISOString().slice(0, 10);
    if (current.getUTCDay() === 0) sundays += 1;
    if (isScheduledWorkDay(dateKey, holidaySet)) scheduledWorkingDays += 1;
  }
  return {
    totalCalendarDays: daysInYear,
    sundays,
    scheduledWorkingDays,
    holidayDates: [...holidaySet].sort(),
  };
}
