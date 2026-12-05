///|
fn calendar_text(s : String) -> String raise {
  let escaped = s
    .replace_all(old="\\", new="\\\\")
    .replace_all(old="\r\n", new="\n")
    .replace_all(old="\r", new="\n")
    .replace_all(old="\n", new="\\n")
    .replace_all(old=";", new="\\;")
    .replace_all(old=",", new="\\,")
  if escaped
    .iter()
    .any(ch => {
      let code = ch.to_int()
      (code < 32 && code != 9) || code == 127
    }) {
    fail("calendar text contains an RFC 5545 control character")
  }
  escaped
}

///|
/// RFC 5545 folds on UTF-8 character boundaries, counting octets.
fn calendar_line(out : StringBuilder, text : String) -> Unit {
  let mut width = 0
  for ch in text {
    let codepoint = ch.to_int()
    let bytes = if codepoint <= 0x7f {
      1
    } else if codepoint <= 0x7ff {
      2
    } else if codepoint <= 0xffff {
      3
    } else {
      4
    }
    if width + bytes > 75 {
      out.write_string("\r\n ")
      width = 1
    }
    out.write_char(ch)
    width += bytes
  }
  out.write_string("\r\n")
}

///|
fn deadline_date_and_suffix(segment : String) -> (String, String)? {
  let mut value = segment.trim_start().to_owned()
  for
    prefix in [
      "截止日期", "截止时间", "报名截止", "投稿截止", "提交截止",
      "截止",
    ] {
    if value.strip_prefix(prefix) is Some(rest) {
      let rest = rest.to_owned()
      if rest.has_prefix(":") ||
        rest.has_prefix("：") ||
        (rest.iter().next() is Some(c) && c.is_whitespace()) {
        value = rest.trim_start(chars=":： \t\n\r\u{00a0}\u{3000}").to_owned()
        break
      }
    }
  }
  let date = value.clamped_view(end=10).to_owned()
  let suffix = value.clamped_view(start=10).to_owned()
  if is_valid_date(date) &&
    (
      suffix.is_empty() ||
      (suffix.iter().next() is Some(c) && c.is_whitespace()) ||
      suffix.has_prefix("T") ||
      suffix.has_prefix("t") ||
      suffix.has_prefix("（") ||
      suffix.has_prefix("(")
    ) {
    Some((date, suffix))
  } else {
    None
  }
}

///|
fn leading_deadline_date(segment : String) -> String? {
  deadline_date_and_suffix(segment).map(parsed => parsed.0)
}

///|
fn deadline_segments(text : String) -> Iter[String] {
  text
  .replace_all(old="／", new="/")
  .split("/")
  .map(part => part.trim(chars="\t\n\r \u{00a0}\u{3000}").to_owned())
}

///|
fn primary_deadline_text(comp : Competition) -> String {
  deadline_segments(comp.deadline).next().unwrap_or("")
}

///|
// Times without a full date stay in the source description.
fn recorded_deadline_stages(comp : Competition) -> Array[(String, String)] {
  let first = comp.deadline_date
  if !is_valid_date(first) {
    return []
  }
  let parts = deadline_segments(comp.deadline).to_array()
  let primary = parts.get(0).unwrap_or("")
  let stages = [(first, primary)]
  if leading_deadline_date(primary) != Some(first) {
    return stages
  }
  for i in 1..<parts.length() {
    if leading_deadline_date(parts[i]) is Some(date) &&
      date > first &&
      !tentative_deadline(parts[i]) &&
      !text_has_unverified_marker(parts[i]) &&
      !stages.any(stage => stage.0 == date) {
      stages.push((date, parts[i]))
    }
  }
  stages
}

///|
/// Export an all-day reminder for each verified upcoming stage with a recorded date.
/// Keep the source deadline wording in DESCRIPTION, including staged times.
/// Registered aliases share the official target's event identifiers.
/// An empty projection returns an empty string because VCALENDAR needs a component.
pub fn deadline_calendar(
  comps : Array[Competition],
  as_of : String,
  days~ : Int32? = None,
  alarm_days~ : Array[Int32] = [],
) -> String raise {
  if !is_valid_date(as_of) || date_to_days(as_of) < 0 {
    fail("calendar date must be YYYY-MM-DD on or after 1970-01-01")
  }
  if days is Some(limit) && limit < 1 {
    fail("calendar days must be positive")
  }
  let alarms = alarm_days.copy()
  alarms.sort_by((a, b) => b.compare(a))
  for i, offset in alarms {
    if offset < 0 || offset > 365 || (i > 0 && alarms[i - 1] == offset) {
      fail("calendar alarms require distinct offsets from 0 to 365 days")
    }
  }
  let today = date_to_days(as_of)
  let stamp = as_of.replace_all(old="-", new="") + "T000000Z"
  let stages : Array[(Int32, String, DeadlineClock?, Competition)] = []
  for comp in comps {
    for (date, deadline) in recorded_deadline_stages(comp) {
      guard stage_deadline_clock(date, deadline) is Ok(clock) else { continue }
      let local_day = local_deadline_day(date, clock)
      if days is Some(limit) && local_day - today >= limit {
        continue
      }
      if row_verdict_for_stage(comp, today, date, deadline).verified {
        stages.push((local_day, date, clock, comp))
      }
    }
  }
  stages.sort_by((a, b) => {
    let (day_a, _, _, comp_a) = a
    let (day_b, _, _, comp_b) = b
    if day_a == day_b {
      comp_a.name.compare(comp_b.name)
    } else {
      day_a.compare(day_b)
    }
  })
  if stages.is_empty() {
    return ""
  }
  let out = StringBuilder()
  for
    line in [
      "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Sai Bu//Deadline reminders//ZH",
    ] {
    calendar_line(out, line)
  }
  let uids : Map[String, Bool] = Map([])
  for (local_day, stage_date, cutoff, comp) in stages {
    let later = stage_date != comp.deadline_date
    let date = today_string(local_day.to_uint64() * 86400000UL).replace_all(
      old="-",
      new="",
    )
    let name = canonical_entry(comp.name)
    let key = if later { name + "\n" + stage_date } else { name }
    let uid = sha256_hex(key) + "@sai-bu.invalid"
    if uids.contains(uid) {
      fail("calendar has duplicate event identifiers for " + comp.name)
    }
    uids[uid] = true
    let summary = calendar_text(
      if later {
        comp.name + "（后续截止）"
      } else {
        comp.name
      },
    )
    let details = calendar_text("台账截止原文：" + comp.deadline)
    for
      line in [
        "BEGIN:VEVENT",
        "UID:" + uid,
        "DTSTAMP:" + stamp,
        "DTSTART;VALUE=DATE:" + date,
        "TRANSP:TRANSPARENT",
        "SUMMARY:" + summary,
        "DESCRIPTION:" + details,
      ] {
      calendar_line(out, line)
    }
    for offset in alarms {
      let alarm_day = local_day - offset
      let alarm_offset = (alarm_day - date_to_days(stage_date)).to_int64() *
        86400000L +
        32400000L
      if alarm_day < today ||
        (cutoff is Some(limit) && deadline_reached(limit, alarm_offset)) {
        continue
      }
      let (year, month, day) = civil_from_days(alarm_day)
      // 09:00 Asia/Shanghai is 01:00 UTC, independent of the viewer's time zone.
      let utc = year.to_string().pad_start(4, '0') +
        month.to_string().pad_start(2, '0') +
        day.to_string().pad_start(2, '0') +
        "T010000Z"
      calendar_line(out, "BEGIN:VALARM")
      calendar_line(out, "ACTION:DISPLAY")
      calendar_line(out, "TRIGGER;VALUE=DATE-TIME:" + utc)
      calendar_line(out, "DESCRIPTION:" + summary)
      calendar_line(out, "END:VALARM")
    }
    calendar_line(out, "END:VEVENT")
  }
  calendar_line(out, "END:VCALENDAR")
  out.to_string()
}
