///|
fn cmd_calendar(args : Array[String]) -> Unit {
  try {
    let has_date = args.length() > 1 && !args[1].has_prefix("--")
    let date = if has_date {
      args[1]
    } else {
      @lib.today_string(@env.now() + 28800000UL)
    }
    let mut next = if has_date { 2 } else { 1 }
    let mut days = None
    let mut alarm_days = None
    while next + 1 < args.length() {
      let raw = args[next + 1]
      match (args[next], days, alarm_days) {
        ("--days", None, _) =>
          days = Some(
            parse_calendar_offset(
              raw, 1L, 2147483647L, "--days 须为正整数",
            ),
          )
        ("--alarm-days", _, None) => {
          let offsets = []
          for part in raw.split(",") {
            offsets.push(
              parse_calendar_offset(
                part.to_owned(),
                0L,
                365L,
                "--alarm-days 须为 0 至 365 天的逗号分隔整数",
              ),
            )
          }
          alarm_days = Some(offsets)
        }
        _ => break
      }
      next += 2
    }
    if next != args.length() {
      fail(
        "用法：calendar [YYYY-MM-DD] [--days 天数] [--alarm-days 7,3,1,0]",
      )
    }
    let (competitions, _) = ledger_visible_on(
      if has_date {
        Some(date)
      } else {
        None
      },
    )
    let calendar = @lib.deadline_calendar(
      competitions,
      date,
      days~,
      alarm_days=alarm_days.unwrap_or([]),
    )
    write_calendar(calendar)
  } catch {
    err => {
      eprintln("日历导出失败：" + err.to_string())
      @env.exit(2)
    }
  }
}

///|
#cfg(target="native")
fn write_calendar(calendar : String) -> Unit {
  @async.run_async_main(async fn() {
    @stdio.stdout.write(@utf8.encode(calendar)) catch {
      _ => report_calendar_write_failure()
    }
  })
}

///|
#cfg(target="js")
fn write_calendar(calendar : String) -> Unit {
  if !write_calendar_to_node_stdout(calendar) {
    report_calendar_write_failure()
  }
}

///|
#cfg(target="js")
extern "js" fn write_calendar_to_node_stdout(calendar : String) -> Bool =
  #|(calendar) => {
  #|  try {
  #|    require("node:fs").writeFileSync(process.stdout.fd, calendar, "utf8");
  #|    return true;
  #|  } catch (_) {
  #|    return false;
  #|  }
  #|}

///|
fn report_calendar_write_failure() -> Unit {
  eprintln("日历输出失败")
  @env.exit(2)
}

///|
fn parse_calendar_offset(
  raw : String,
  lower : Int64,
  upper : Int64,
  diagnostic : String,
) -> Int32 raise {
  if raw.is_empty() || !raw.iter().all(ch => ch.is_ascii_digit()) {
    fail(diagnostic)
  }
  let number = @string.parse_int64(raw) catch { _ => fail(diagnostic) }
  if number < lower || number > upper {
    fail(diagnostic)
  }
  number.to_int()
}
