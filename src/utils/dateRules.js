const istanbulClock = new Intl.DateTimeFormat("en-CA", {
  timeZone: "Europe/Istanbul",
  year: "numeric",
  month: "2-digit",
  day: "2-digit",
  hour: "2-digit",
  minute: "2-digit",
  hourCycle: "h23",
});

export function getIstanbulBookingTime(date = new Date()) {
  const parts = istanbulClock.formatToParts(date);
  const values = Object.fromEntries(parts.map(({ type, value }) => [type, value]));
  return `${values.year}-${values.month}-${values.day}T${values.hour}:${values.minute}`;
}

export function hasBookingTimeStarted(date, time, bookingTime = getIstanbulBookingTime()) {
  return Boolean(date && time) && `${date}T${time}` <= bookingTime;
}

export function isSalonBookingPaused(bookingTime = getIstanbulBookingTime()) {
  const [date, time = ""] = bookingTime.split("T");
  const day = new Date(`${date}T00:00:00Z`).getUTCDay();
  return day === 1 && time < "09:00";
}

function addDays(dateText, dayCount) {
  const date = new Date(`${dateText}T00:00:00Z`);
  date.setUTCDate(date.getUTCDate() + dayCount);
  return date.toISOString().slice(0, 10);
}

export function getToday() {
  return getIstanbulBookingTime().slice(0, 10);
}

export function getWeekRange(date = new Date()) {
  const currentDate = typeof date === "string" && /^\d{4}-\d{2}-\d{2}$/.test(date)
    ? date
    : getIstanbulBookingTime(date).slice(0, 10);
  const current = new Date(`${currentDate}T00:00:00Z`);
  const day = current.getUTCDay();
  const diffToMonday = day === 0 ? -6 : 1 - day;
  const start = addDays(currentDate, diffToMonday);

  return {
    start,
    end: addDays(start, 6),
  };
}

export function getMaxTenisDate(today = getToday()) {
  return addDays(today, 1);
}

export function isDateAllowed(courtId, dateText, today = getToday()) {
  if (courtId === "tenis") {
    return dateText >= today && dateText <= getMaxTenisDate(today);
  }

  if (courtId === "salon") {
    return dateText >= today && dateText <= getWeekRange(today).end;
  }

  return true;
}

export function getTenisDayType(date, time) {
  if (!date || !time) return "";

  const monthDay = date.slice(5);
  const hour = Number(time.slice(0, 2));
  const summer = monthDay >= "06-01" && monthDay <= "10-01";

  if (summer) {
    return hour >= 7 && hour <= 19 ? "gunduz" : "gece";
  }

  return hour >= 8 && hour <= 17 ? "gunduz" : "gece";
}
