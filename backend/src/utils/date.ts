export const pakistanDateKey = (date: Date) => new Intl.DateTimeFormat("en-CA", {
  timeZone: "Asia/Karachi",
  year: "numeric",
  month: "2-digit",
  day: "2-digit",
}).format(date);

export const pakistanMinutesOfDay = (date: Date) => {
  const parts = new Intl.DateTimeFormat("en-GB", {
    timeZone: "Asia/Karachi",
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  }).formatToParts(date);
  const hour = Number(parts.find((part) => part.type === "hour")?.value ?? "0");
  const minute = Number(parts.find((part) => part.type === "minute")?.value ?? "0");
  return hour * 60 + minute;
};

/** Job check-in after 11:00 needs approval. Standby is allowed from 9:00 through 18:00. */
export const attendanceNeedsExecutiveApproval = (date: Date, sessionType = "WS") => {
  const minutes = pakistanMinutesOfDay(date);
  if (sessionType === "SB") return minutes < 9 * 60 || minutes > 18 * 60;
  return minutes > 11 * 60;
};
