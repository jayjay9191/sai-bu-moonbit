///|
fn rfc_row(name : String, date~ : String = "2026-12-01") -> Competition {
  {
    ..order_fixture(name),
    deadline_date: date,
    deadline: date + "（提交）",
  }
}

///|
fn rfc_lines(calendar : String, prefix : String) -> Array[String] {
  calendar
  .replace_all(old="\r\n ", new="")
  .split("\r\n")
  .map(line => line.to_owned())
  .to_array()
  .filter(line => line.has_prefix(prefix))
}

///|
fn rfc_fold(value : String) -> String {
  let out = StringBuilder()
  calendar_line(out, value)
  out.to_string()
}

///|
test "RFC 5545 empty projection emits no calendar object" {
  assert_eq(deadline_calendar([], "2026-11-20"), "")
}

///|
test "RFC 5545 a title cannot emit an embedded NUL byte" {
  let rejected = try {
    ignore(deadline_calendar([rfc_row("A\u{0}B")], "2026-11-20"))
    false
  } catch {
    err => err.to_string().contains("control")
  }
  assert_true(rejected)
}

///|
test "RFC 5545 a source deadline cannot emit a DEL byte" {
  let row = { ..rfc_row("Deadline"), deadline: "2026-12-01 标签\u{7F}", }
  let rejected = try {
    ignore(deadline_calendar([row], "2026-11-20"))
    false
  } catch {
    err => err.to_string().contains("control")
  }
  assert_true(rejected)
}

///|
test "RFC 5545 content lines are always CRLF terminated" {
  let out = deadline_calendar([rfc_row("CRLF")], "2026-11-20", alarm_days=[3, 0])
  let rest = out.replace_all(old="\r\n", new="")
  assert_false(rest.contains("\r"))
  assert_false(rest.contains("\n"))
  assert_true(out.has_suffix("END:VCALENDAR\r\n"))
}

///|
test "RFC 5545 line fitting exactly 75 octets is not folded" {
  let line = "X:" + "a".repeat(73)
  assert_eq(rfc_fold(line), line + "\r\n")
}

///|
test "RFC 5545 ASCII line folds before the 76th octet" {
  let first = "X:" + "a".repeat(73)
  assert_eq(rfc_fold(first + "b"), first + "\r\n b\r\n")
}

///|
test "RFC 5545 the continuation space consumes one of the 75 octets" {
  let first = "X:" + "a".repeat(73)
  let second = "b".repeat(74)
  assert_eq(
    rfc_fold(first + second + "c"),
    first + "\r\n " + second + "\r\n c\r\n",
  )
}

///|
test "RFC 5545 a two-byte scalar moves intact when one byte remains" {
  let prefix = "X:" + "a".repeat(72)
  assert_eq(rfc_fold(prefix + "é"), prefix + "\r\n é\r\n")
}

///|
test "RFC 5545 a three-byte CJK scalar can exactly occupy the last three bytes" {
  let prefix = "X:" + "a".repeat(70)
  assert_eq(rfc_fold(prefix + "中!"), prefix + "中\r\n !\r\n")
}

///|
test "RFC 5545 four-byte scalar stays intact at a two-byte boundary" {
  let prefix = "X:" + "a".repeat(71)
  assert_eq(rfc_fold(prefix + "🚀x"), prefix + "\r\n 🚀x\r\n")
}

///|
test "RFC 5545 fold preserves an original content space at line start" {
  let prefix = "X:" + "x".repeat(73)
  let folded = rfc_fold(prefix + " tail")
  assert_eq(folded, prefix + "\r\n  tail\r\n")
  assert_eq(folded.replace_all(old="\r\n ", new=""), prefix + " tail\r\n")
}

///|
test "RFC 5545 unfolded TEXT keeps literal colons and quotes" {
  let out = deadline_calendar([rfc_row("会场:\"A\"")], "2026-11-20")
  assert_eq(rfc_lines(out, "SUMMARY:"), ["SUMMARY:会场:\"A\""])
}

///|
test "RFC 5545 preserves literal backslash-n separately from a real newline" {
  assert_eq(calendar_text("back\\nword\nnext"), "back\\\\nword\\nnext")
}

///|
test "RFC 5545 all three accepted editor line endings escape to one logical newline" {
  assert_eq(calendar_text("A\r\nB\rC\nD"), "A\\nB\\nC\\nD")
}

///|
test "RFC 5545 one embedded CRLF never creates a physical property" {
  let out = deadline_calendar([rfc_row("A\r\nX-META:note")], "2026-11-20")
  assert_eq(rfc_lines(out, "X-META:"), [])
  assert_eq(rfc_lines(out, "SUMMARY:"), ["SUMMARY:A\\nX-META:note"])
}

///|
test "RFC 5545 horizontal tab is preserved in TEXT" {
  let out = deadline_calendar([rfc_row("表格\t会场")], "2026-11-20")
  assert_eq(rfc_lines(out, "SUMMARY:"), ["SUMMARY:表格\t会场"])
}

///|
test "RFC 5545 separates consecutive escaped slash comma and semicolon" {
  assert_eq(calendar_text("\\,;"), "\\\\\\,\\;")
}

///|
test "RFC 5545 each emitted object has exactly one version and product ID" {
  let out = deadline_calendar([rfc_row("A"), rfc_row("B")], "2026-11-20")
  assert_eq(rfc_lines(out, "VERSION:"), ["VERSION:2.0"])
  assert_eq(rfc_lines(out, "PRODID:"), [
    "PRODID:-//Sai Bu//Deadline reminders//ZH",
  ])
}

///|
test "RFC 5545 all-day event declares date value and omits time-zone decoration" {
  let out = deadline_calendar([rfc_row("全日")], "2026-11-20")
  assert_eq(rfc_lines(out, "DTSTART"), ["DTSTART;VALUE=DATE:20261201"])
  assert_eq(rfc_lines(out, "TZID:"), [])
  assert_eq(rfc_lines(out, "DTEND"), [])
  assert_eq(rfc_lines(out, "DURATION"), [])
}

///|
test "RFC 5545 each event timestamp is encoded as the audit date in UTC" {
  let out = deadline_calendar([rfc_row("A"), rfc_row("B")], "2026-11-22")
  assert_eq(rfc_lines(out, "DTSTAMP:"), [
    "DTSTAMP:20261122T000000Z", "DTSTAMP:20261122T000000Z",
  ])
}

///|
test "RFC 5545 event is transparent to calendar availability" {
  let out = deadline_calendar([rfc_row("Reminder")], "2026-11-20")
  assert_eq(rfc_lines(out, "TRANSP:"), ["TRANSP:TRANSPARENT"])
}

///|
test "RFC 5545 stable event key matches independent SHA-256 vector" {
  let out = deadline_calendar([rfc_row("Calendar reference")], "2026-11-20")
  assert_eq(rfc_lines(out, "UID:"), [
    "UID:6937d7a2eba8d73275b17a9006f97f597f6753d98d3eb9cdd0a7fa43b63a04a7@sai-bu.invalid",
  ])
}

///|
test "RFC 5545 moving primary deadline retains the event identity" {
  let before = deadline_calendar([rfc_row("Revision")], "2026-11-20")
  let after = deadline_calendar(
    [rfc_row("Revision", date="2026-12-03")],
    "2026-11-20",
  )
  assert_eq(rfc_lines(before, "UID:"), rfc_lines(after, "UID:"))
  assert_false(rfc_lines(before, "DTSTART") == rfc_lines(after, "DTSTART"))
}

///|
test "RFC 5545 staged key salts only the additional deadline with its date" {
  let row = {
    ..rfc_row("Calendar reference"),
    deadline: "2026-12-01（报名）/2026-12-04（提交）",
  }
  let out = deadline_calendar([row], "2026-11-20")
  assert_eq(rfc_lines(out, "UID:"), [
    "UID:6937d7a2eba8d73275b17a9006f97f597f6753d98d3eb9cdd0a7fa43b63a04a7@sai-bu.invalid",
    "UID:7639b5271b86b3f5523b37b3b2cf82cf832df4f904d905cdc289f5792fef599b@sai-bu.invalid",
  ])
}

///|
test "RFC 5545 historical alias does not change its canonical event UID" {
  let named = deadline_calendar(
    [rfc_row("Qoder 高校创造力大赛")],
    "2026-11-20",
  )
  let abbreviated = deadline_calendar([rfc_row("Qoder")], "2026-11-20")
  assert_eq(rfc_lines(named, "UID:"), rfc_lines(abbreviated, "UID:"))
  assert_true(abbreviated.contains("SUMMARY:Qoder\r\n"))
}

///|
test "RFC 5545 alias and canonical spelling cannot emit duplicate UIDs" {
  let rejected = try {
    ignore(
      deadline_calendar(
        [rfc_row("Qoder"), rfc_row("Qoder 高校创造力大赛")],
        "2026-11-20",
      ),
    )
    false
  } catch {
    err => err.to_string().contains("duplicate event identifiers")
  }
  assert_true(rejected)
}

///|
test "RFC 5545 no alarms requested emits no alarm components" {
  let out = deadline_calendar([rfc_row("默认")], "2026-11-20")
  assert_eq(rfc_lines(out, "BEGIN:VALARM"), [])
  assert_eq(rfc_lines(out, "TRIGGER"), [])
}

///|
test "RFC 5545 display alarm has its required description and absolute UTC trigger" {
  let out = deadline_calendar([rfc_row("准备,材料")], "2026-11-20", alarm_days=[
    3,
  ])
  assert_eq(rfc_lines(out, "ACTION:"), ["ACTION:DISPLAY"])
  assert_eq(rfc_lines(out, "TRIGGER"), [
    "TRIGGER;VALUE=DATE-TIME:20261128T010000Z",
  ])
  assert_true(out.contains("DESCRIPTION:准备\\,材料\r\nEND:VALARM"))
}

///|
test "RFC 5545 audit-day alarm is retained and an earlier date is filtered" {
  let out = deadline_calendar(
    [rfc_row("处于截止"), rfc_row("昨日", date="2026-11-30")],
    "2026-12-01",
    alarm_days=[1, 0],
  )
  assert_eq(rfc_lines(out, "TRIGGER"), [
    "TRIGGER;VALUE=DATE-TIME:20261201T010000Z",
  ])
  assert_eq(rfc_lines(out, "SUMMARY:"), ["SUMMARY:处于截止"])
}

///|
test "RFC 5545 absolute reminder crosses a year boundary" {
  let row = {
    ..rfc_row("元旦", date="2027-01-01"),
    verified_at: "2026-12-15",
  }
  let out = deadline_calendar([row], "2026-12-25", alarm_days=[1])
  assert_eq(rfc_lines(out, "TRIGGER"), [
    "TRIGGER;VALUE=DATE-TIME:20261231T010000Z",
  ])
}

///|
test "RFC 5545 absolute reminder includes leap day in a leap century" {
  let row = {
    ..rfc_row("闰日", date="2000-03-01"),
    verified_at: "2000-02-25",
  }
  let out = deadline_calendar([row], "2000-02-26", alarm_days=[1])
  assert_eq(rfc_lines(out, "TRIGGER"), [
    "TRIGGER;VALUE=DATE-TIME:20000229T010000Z",
  ])
}

///|
test "RFC 5545 absolute reminder skips nonexistent leap day in a common century" {
  let row = {
    ..rfc_row("平年", date="2100-03-01"),
    verified_at: "2100-02-25",
  }
  let out = deadline_calendar([row], "2100-02-26", alarm_days=[1])
  assert_eq(rfc_lines(out, "TRIGGER"), [
    "TRIGGER;VALUE=DATE-TIME:21000228T010000Z",
  ])
}

///|
test "RFC 5545 maximum offset preserves a reminder exactly on the Unix epoch" {
  let row = {
    ..rfc_row("长周期", date="1971-01-01"),
    verified_at: "1970-01-01",
  }
  let out = deadline_calendar([row], "1970-01-01", alarm_days=[365])
  assert_eq(rfc_lines(out, "TRIGGER"), [
    "TRIGGER;VALUE=DATE-TIME:19700101T010000Z",
  ])
}

///|
test "RFC 5545 long Unicode alarm summary unfolds to original escaped text" {
  let name = "遥感截止🚀".repeat(12) + ",复核"
  let out = deadline_calendar([rfc_row(name)], "2026-11-20", alarm_days=[0])
  let descriptions = rfc_lines(out, "DESCRIPTION:")
  assert_eq(
    descriptions[1],
    "DESCRIPTION:" + "遥感截止🚀".repeat(12) + "\\,复核",
  )
  assert_true(
    out.split("\r\n").all(line => @utf8.encode(line.to_owned()).length() <= 75),
  )
}

///|
test "RFC 5545 calendar excludes a stage exactly at the exclusive window limit" {
  let out = deadline_calendar(
    [rfc_row("在窗", date="2026-11-30"), rfc_row("到窗外")],
    "2026-11-20",
    days=Some(11),
  )
  assert_eq(rfc_lines(out, "SUMMARY:"), ["SUMMARY:在窗"])
}

///|
test "RFC 5545 next-day stage survives an unknown preliminary time" {
  let row = {
    ..rfc_row("复核"),
    deadline: "2026-12-01（报名）/晚上 20:00/2026-12-03（交稿）",
  }
  let out = deadline_calendar([row], "2026-12-02")
  assert_eq(rfc_lines(out, "DTSTART"), ["DTSTART;VALUE=DATE:20261203"])
}

///|
test "RFC 5545 stages never guess the year from a month-day fragment" {
  let row = {
    ..rfc_row("待补完整日期"),
    deadline: "2026-12-01（报名）/12-05（材料）",
  }
  let out = deadline_calendar([row], "2026-11-20")
  assert_eq(rfc_lines(out, "DTSTART"), ["DTSTART;VALUE=DATE:20261201"])
}

///|
test "RFC 5545 invalid 31 November cannot be promoted into a later stage" {
  let row = {
    ..rfc_row("待核"),
    deadline: "2026-11-25（报名）/2026-11-31（材料）",
    deadline_date: "2026-11-25",
  }
  let out = deadline_calendar([row], "2026-11-20")
  assert_eq(rfc_lines(out, "DTSTART"), ["DTSTART;VALUE=DATE:20261125"])
}

///|
test "RFC 5545 changing calendar input order preserves a stable output" {
  let a = {
    ..rfc_row("Zeta"),
    deadline: "2026-12-01（报名）/2026-12-05（材料）",
  }
  let b = rfc_row("Alpha")
  let c = rfc_row("before", date="2026-11-25")
  let expected = [
    "SUMMARY:before", "SUMMARY:Zeta", "SUMMARY:Alpha", "SUMMARY:Zeta（后续截止）",
  ]
  assert_eq(
    rfc_lines(deadline_calendar([a, c, b], "2026-11-20"), "SUMMARY:"),
    expected,
  )
  assert_eq(
    deadline_calendar([a, c, b], "2026-11-20"),
    deadline_calendar([b, c, a], "2026-11-20"),
  )
}

///|
test "RFC 5545 future provenance date excludes an otherwise valid deadline" {
  let row = { ..rfc_row("未来证据"), verified_at: "2026-11-21", }
  assert_eq(rfc_lines(deadline_calendar([row], "2026-11-20"), "BEGIN:VEVENT"), [])
}

///|
test "RFC 5545 submission reminder backs off when deadline evidence is stale" {
  let row = { ..rfc_row("待复核"), verified_at: "2026-10-20", }
  assert_eq(rfc_lines(deadline_calendar([row], "2026-11-20"), "BEGIN:VEVENT"), [])
}

///|
test "RFC 5545 exactly 30-day-old evidence is still usable" {
  let row = { ..rfc_row("边界证据"), verified_at: "2026-10-21", }
  assert_eq(rfc_lines(deadline_calendar([row], "2026-11-20"), "SUMMARY:"), [
    "SUMMARY:边界证据",
  ])
}
