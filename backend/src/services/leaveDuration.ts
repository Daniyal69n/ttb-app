const millisecondsPerDay = 24 * 60 * 60 * 1000;

type LeaveDayEntry = { date: string; part?: string | null };
type LeaveApplicationRange = {
  fromDate: string;
  toDate?: string | null;
  dayBreakdown?: LeaveDayEntry[];
};

const utcDate = (value: string) => {
  const [year, month, day] = value.split("-").map(Number);
  return Date.UTC(year, month - 1, day);
};

export const calendarDaysBetween = (fromDate: string, toDate: string) =>
  Math.floor((utcDate(toDate) - utcDate(fromDate)) / millisecondsPerDay) + 1;

export const leaveDaysForYear = (application: LeaveApplicationRange, year: number) => {
  const start = `${year}-01-01`;
  const end = `${year}-12-31`;
  const breakdown = Array.isArray(application.dayBreakdown)
    ? application.dayBreakdown
    : [];
  if (breakdown.length) {
    return breakdown.reduce((days, day) => {
      if (day.date < start || day.date > end) return days;
      return days + (day.part === "firstHalf" || day.part === "secondHalf" ? 0.5 : 1);
    }, 0);
  }

  const from = application.fromDate > start ? application.fromDate : start;
  const to = application.toDate && application.toDate < end
    ? application.toDate
    : end;
  return from > to ? 0 : calendarDaysBetween(from, to);
};

export const leaveDaysForApplications = (
  applications: LeaveApplicationRange[],
  year: number,
) => applications.reduce((days, application) =>
  days + leaveDaysForYear(application, year), 0);
