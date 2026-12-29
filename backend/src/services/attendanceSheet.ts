import ExcelJS from "exceljs";
import { AttendanceDay, LeaveApplication, LeavePolicy, User } from "../models/core.js";

export const attendanceCodes = ["WS", "LWP", "CL", "SL", "H", "SB", "STL", "EOL"] as const;
export type AttendanceCode = (typeof attendanceCodes)[number];

/** Same fills as the in-app attendance legend. */
export const attendanceFill: Record<AttendanceCode, string> = {
  WS: "FF31C982",
  LWP: "FFBD83F2",
  CL: "FFF2C14E",
  SL: "FFE8943A",
  H: "FF8A8A92",
  SB: "FFFFB454",
  STL: "FF64B5F6",
  EOL: "FFE56B8A",
};

const attendanceLabel: Record<AttendanceCode, string> = {
  WS: "Work Shift",
  LWP: "Leave Without Pay",
  CL: "Casual Leave",
  SL: "Sick Leave",
  H: "Holiday",
  SB: "Standby",
  STL: "Short Time Leave",
  EOL: "Extraordinary Leave",
};

const adminRoles = ["GM Admin", "Tentative Sheet Admin", "Store Keeper", "CEO Super Admin"];

function displayRole(role: string) {
  return role === "CEO Super Admin" ? "Director" : role;
}

export async function attendanceRoster() {
  return User.find({ status: "Approved" })
    .select("fullName employeeId role")
    .sort({ fullName: 1 })
    .lean();
}

function monthBounds(year: number, month: number) {
  const start = `${year}-${String(month).padStart(2, "0")}-01`;
  const last = new Date(Date.UTC(year, month, 0)).getUTCDate();
  const end = `${year}-${String(month).padStart(2, "0")}-${String(last).padStart(2, "0")}`;
  return { start, end, last };
}

function dateKey(year: number, month: number, day: number) {
  return `${year}-${String(month).padStart(2, "0")}-${String(day).padStart(2, "0")}`;
}

function weekdayIndex(year: number, month: number, day: number) {
  return new Date(Date.UTC(year, month - 1, day)).getUTCDay();
}

const weekdayNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

function leaveCode(category: string, part: string | null | undefined): AttendanceCode | null {
  if (category === "CL") return "CL";
  if (category === "SL") return "SL";
  if (category === "EOL") return "EOL";
  if (category === "STL") return "STL";
  if (part === "firstHalf" || part === "secondHalf") return category === "CL" ? "CL" : null;
  return null;
}

export async function buildAttendanceWorkbook(options: {
  year: number;
  month: number;
  scope: "all" | "admins" | "selected";
  ids: string[];
  from?: string;
  to?: string;
}) {
  const { year, month, scope, ids } = options;
  const bounds = monthBounds(year, month);
  const start = options.from && options.from > bounds.start ? options.from : bounds.start;
  const end = options.to && options.to < bounds.end ? options.to : bounds.end;
  const firstDay = Number(start.slice(8, 10));
  const lastDay = Number(end.slice(8, 10));
  const userFilter: Record<string, unknown> = { status: "Approved" };
  if (scope === "admins") userFilter.role = { $in: adminRoles };
  if (scope === "selected") userFilter._id = { $in: ids };
  const people = await User.find(userFilter).select("fullName employeeId role").sort({ fullName: 1 }).lean();
  const peopleIds = people.map((person) => person._id);
  const [days, leaves, policy] = await Promise.all([
    AttendanceDay.find({ user: { $in: peopleIds }, date: { $gte: start, $lte: end } })
      .select("user date status sessions")
      .populate("sessions", "sessionType")
      .lean(),
    LeaveApplication.find({
      user: { $in: peopleIds },
      status: "Approved",
      fromDate: { $lte: end },
      toDate: { $gte: start },
    }).select("user category dayBreakdown fromDate toDate").lean(),
    LeavePolicy.findOne({ key: "company" }).select("holidays").lean(),
  ]);
  const holidays = new Set<string>(policy?.holidays || []);
  const byPerson = new Map<string, Map<string, AttendanceCode>>();
  for (const person of people) byPerson.set(String(person._id), new Map());

  for (const day of days) {
    const key = String(day.user);
    const codes = byPerson.get(key);
    if (!codes) continue;
    const sessions = Array.isArray(day.sessions) ? day.sessions : [];
    const types = new Set(sessions.map((session: { sessionType?: string }) => session.sessionType));
    let code: AttendanceCode | null = null;
    if (day.status === "LWP") code = "LWP";
    else if (day.status === "H" || holidays.has(day.date)) code = "H";
    else if (types.has("SB") && !types.has("WS") && !types.has("Normal")) code = "SB";
    else if (day.status === "Present" || day.status === "Missing Check-out" || types.has("WS") || types.has("Normal")) code = "WS";
    if (code) codes.set(day.date, code);
  }

  for (const leave of leaves) {
    const key = String(leave.user);
    const codes = byPerson.get(key);
    if (!codes) continue;
    const breakdown = Array.isArray(leave.dayBreakdown) ? leave.dayBreakdown : [];
    const dates = breakdown.length
      ? breakdown.map((day: { date: string; part?: string | null }) => ({ date: day.date, part: day.part }))
      : [{ date: leave.fromDate, part: "fullDay" as const }];
    for (const day of dates) {
      if (day.date < start || day.date > end) continue;
      const code = leaveCode(leave.category, day.part);
      if (code) codes.set(day.date, code);
    }
  }

  for (const codes of byPerson.values()) {
    for (let day = firstDay; day <= lastDay; day += 1) {
      const key = dateKey(year, month, day);
      if (!codes.has(key) && holidays.has(key)) codes.set(key, "H");
    }
  }

  const workbook = new ExcelJS.Workbook();
  const sheet = workbook.addWorksheet("Monthly Attendance");
  const monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
  const dayCount = lastDay - firstDay + 1;
  const summaryStart = 2 + dayCount;
  sheet.mergeCells(1, 1, 1, 2);
  sheet.getCell(1, 1).value = "Monthly Attendance";
  sheet.getCell(1, 1).font = { bold: true, size: 16, color: { argb: "FFFFFFFF" } };
  sheet.getCell(1, 1).fill = { type: "pattern", pattern: "solid", fgColor: { argb: "FF5B2C83" } };
  let legendColumn = 4;
  for (const code of attendanceCodes) {
    const cell = sheet.getCell(1, legendColumn);
    cell.value = `${code}  ${attendanceLabel[code]}`;
    paint(cell, code);
    sheet.mergeCells(1, legendColumn, 1, legendColumn + 1);
    legendColumn += 2;
  }
  sheet.getCell(2, 1).value = `${monthNames[month - 1]}-${String(year).slice(2)}  ${start} to ${end}`;
  sheet.getCell(2, 1).font = { bold: true, size: 14 };
  sheet.getRow(3).values = [
    "",
    ...Array.from({ length: dayCount }, (_, index) => weekdayNames[weekdayIndex(year, month, firstDay + index)]),
  ];
  sheet.getRow(4).values = [
    "EMPLOYEE NAME",
    ...Array.from({ length: dayCount }, (_, index) => firstDay + index),
    ...attendanceCodes,
  ];
  for (const rowNumber of [3, 4]) {
    const row = sheet.getRow(rowNumber);
    row.font = { bold: true, size: 9, color: { argb: "FFFFFFFF" } };
    row.alignment = { horizontal: "center" };
    row.eachCell((cell) => {
      cell.fill = { type: "pattern", pattern: "solid", fgColor: { argb: "FF2A2440" } };
    });
  }
  sheet.getColumn(1).width = 28;
  for (let day = 1; day <= dayCount; day += 1) sheet.getColumn(day + 1).width = 5;
  for (let index = 0; index < attendanceCodes.length; index += 1) {
    const cell = sheet.getCell(4, summaryStart + index);
    paint(cell, attendanceCodes[index]);
    sheet.getColumn(summaryStart + index).width = 6;
  }

  people.forEach((person, index) => {
    const row = sheet.getRow(5 + index);
    const label = person.employeeId ? `${person.fullName} (${person.employeeId})` : person.fullName;
    row.getCell(1).value = label;
    row.getCell(1).alignment = { vertical: "middle" };
    const codes = byPerson.get(String(person._id)) ?? new Map<string, AttendanceCode>();
    const totals = Object.fromEntries(attendanceCodes.map((code) => [code, 0])) as Record<AttendanceCode, number>;
    for (let day = firstDay; day <= lastDay; day += 1) {
      const key = dateKey(year, month, day);
      const code = codes.get(key);
      const cell = row.getCell(day - firstDay + 2);
      cell.alignment = { horizontal: "center", vertical: "middle" };
      cell.border = thinBorder();
      if (code) {
        cell.value = code;
        paint(cell, code);
        totals[code] += 1;
      } else if (weekdayIndex(year, month, day) === 0) {
        cell.fill = { type: "pattern", pattern: "solid", fgColor: { argb: "FF65656A" } };
      }
    }
    attendanceCodes.forEach((code, codeIndex) => {
      const cell = row.getCell(summaryStart + codeIndex);
      cell.value = totals[code];
      cell.alignment = { horizontal: "center" };
      paint(cell, code);
    });
    row.height = 18;
  });
  sheet.views = [{ state: "frozen", xSplit: 1, ySplit: 4 }];
  sheet.autoFilter = { from: { row: 4, column: 1 }, to: { row: 4, column: summaryStart + attendanceCodes.length - 1 } };

  const daily = workbook.addWorksheet("Daily records");
  daily.addRow(["Date", "Employee ID", "Name", "Role", "Code", "Status"]);
  daily.getRow(1).font = { bold: true };
  for (const person of people) {
    const codes = byPerson.get(String(person._id)) ?? new Map<string, AttendanceCode>();
    for (let day = firstDay; day <= lastDay; day += 1) {
      const key = dateKey(year, month, day);
      const code = codes.get(key) || "";
      daily.addRow([
        key,
        person.employeeId || "",
        person.fullName,
        displayRole(person.role),
        code,
        code ? attendanceLabel[code] : weekdayIndex(year, month, day) === 0 ? "Sunday" : "",
      ]);
    }
  }
  daily.getColumn(1).width = 14;
  daily.getColumn(2).width = 14;
  daily.getColumn(3).width = 28;
  daily.getColumn(4).width = 22;
  daily.getColumn(5).width = 10;
  daily.getColumn(6).width = 24;
  daily.autoFilter = { from: { row: 1, column: 1 }, to: { row: 1, column: 6 } };
  daily.views = [{ state: "frozen", ySplit: 1 }];
  return workbook;
}

function paint(cell: ExcelJS.Cell, code: AttendanceCode) {
  cell.fill = { type: "pattern", pattern: "solid", fgColor: { argb: attendanceFill[code] } };
  cell.font = {
    bold: true,
    size: 9,
    color: { argb: code === "H" || code === "LWP" || code === "EOL" ? "FFFFFFFF" : "FF1A1A1A" },
  };
  cell.alignment = { horizontal: "center", vertical: "middle" };
  cell.border = thinBorder();
}

function thinBorder(): Partial<ExcelJS.Borders> {
  const edge = { style: "thin" as const, color: { argb: "FF3A3A44" } };
  return { top: edge, left: edge, bottom: edge, right: edge };
}
