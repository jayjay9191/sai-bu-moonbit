///|
test "acceptance rejects a structured deadline that disagrees with the leading source date" {
  let target = {
    ..rfc_row("日期冲突"),
    deadline: "　2026-11-25（提交）",
  }
  let today = date_to_days("2026-11-26")
  let work = order_work()
  assert_true(
    validate_data([target], [work]).any(issue => {
      issue.contains("截止日期不一致")
    }),
  )
  assert_false(row_verdict(target, today).verified)
  assert_false(certify_pack(work, target, [], checked_rule(target)).certifiable)
  assert_false(submission_options(work, [target], today)[0].can_submit)
  assert_eq(deadline_calendar([target], "2026-11-26"), "")
}

///|
test "acceptance excludes a tentative primary date and isolates later stage uncertainty" {
  let tentative = {
    ..rfc_row("日期未定"),
    deadline: "2026-12-01（暂定）",
  }
  let today = date_to_days("2026-11-20")
  assert_false(row_verdict(tentative, today).verified)
  assert_false(
    certify_pack(order_work(), tentative, [], checked_rule(tentative)).certifiable,
  )
  assert_eq(deadline_calendar([tentative], "2026-11-20"), "")
  let stages = {
    ..rfc_row("多阶段"),
    deadline: "2026-12-01 12:00（报名）／2026-12-09 23:59（投稿待确认）",
  }
  let exported = deadline_calendar([stages], "2026-11-20")
  assert_true(exported.contains("DTSTART;VALUE=DATE:20261201"))
  assert_false(exported.contains("DTSTART;VALUE=DATE:20261209"))
}

///|
test "acceptance rejects invalid material lists even with verified row results" {
  let work = order_work()
  let today = date_to_days("2026-11-20")
  for materials in [[], ["　"]] {
    let target = {
      ..rfc_row("平台"),
      target_kind: "平台上架",
      materials,
    }
    assert_true(
      validate_data([target], [work]).any(issue => {
        issue.contains("材料清单")
      }),
    )
    assert_false(
      certify_pack(work, target, [], checked_rule(target)).certifiable,
    )
    assert_false(submission_options(work, [target], today)[0].can_submit)
    let report = preflight([target], [work], today.to_uint64() * 86400000UL)
    assert_eq(report.certifiable_count, 0)
  }
}

///|
test "acceptance explicitly closed targets do not create eligible plans or reminders" {
  let work = order_work()
  let today = date_to_days("2026-11-20")
  let closed = {
    ..rfc_row("提前关闭"),
    status: "组委会已经提前关闭投稿；原定截止不再适用",
  }
  assert_false(row_verdict(closed, today).verified)
  assert_false(certify_pack(work, closed, [], checked_rule(closed)).certifiable)
  assert_false(submission_options(work, [closed], today)[0].can_submit)
  assert_eq(deadline_calendar([closed], "2026-11-20"), "")
  let progress = {
    ..closed,
    status: "作品已提交（用户确认），待赛事结果",
  }
  assert_true(row_verdict(progress, today).verified)
  assert_true(
    certify_pack(work, progress, [], checked_rule(progress)).certifiable,
  )
}

///|
test "acceptance historical trace cannot quote tomorrow's user confirmation" {
  let snapshot = recorded_ledger_at("2026-11-15")
  let work = snapshot.works
    .iter()
    .find_first(work => work.name == "第零次黎明")
    .unwrap()
  let target = snapshot.competitions
    .iter()
    .find_first(target => target.requires_first_publish)
    .unwrap()
  let trace = trace_all_rules_at(work, target, date_to_days("2026-11-15"))[0]
  assert_false(
    trace.steps.any(step => step.contains("用户 2026-11-16 确认")),
  )
  assert_true(
    trace.steps.any(step => {
      step.contains("AI PLAY") && step.contains("未收录单独来源")
    }),
  )
}

///|
test "acceptance records collisions on verified later deadline stages" {
  let staged = {
    ..rfc_row("两阶段赛"),
    deadline: "2026-12-01（报名）／2026-12-09（作品）／2026-12-11（暂定）",
  }
  let other = rfc_row("同日作品赛", date="2026-12-09")
  let no_match = rfc_row("另日比赛", date="2026-12-11")
  assert_eq(collision_dates([staged, other, no_match]), ["2026-12-09"])
  assert_true(
    collision_conflicts([staged, other])[0].message.contains(
      "两阶段赛、同日作品赛",
    ),
  )
}

///|
test "acceptance rejects impossible ZIP measurements as well as limits" {
  assert_eq(itch_zip_issues(1L, 100L, 50L, 10L, true), ["ZIP 清单无效"])
  assert_eq(itch_zip_issues(20L, 100L, 0L, 10L, true), ["ZIP 清单无效"])
  assert_eq(itch_zip_issues(1L, 10L, 10L, 1L, true), ["ZIP 清单无效"])
  assert_eq(itch_zip_issues(2L, 101L, 50L, 10L, true), ["ZIP 清单无效"])
  assert_eq(itch_zip_issues(2L, 100L, 50L, 10L, true), [])
  assert_true(
    itch_zip_issues(
      9223372036854775807L, 9223372036854775807L, 9223372036854775807L, 10L, true,
    ).length() ==
    3,
  )
}

///|
test "acceptance new work with complete materials still requires development-period evidence" {
  let today = date_to_days("2026-11-20")
  for name in ["知乎黑客松 S3", "造化首届体素游戏创作大赛"] {
    let target = competition_by_name(name).unwrap()
    let work = {
      ..order_work(),
      first_public_date: "",
      materials_ready: target.materials.copy(),
    }
    let row = row_verdict(target, today)
    assert_true(row.verified)
    let result = certify_pack(work, target, [], row)
    assert_false(result.certifiable)
    assert_false(result.blocked)
    assert_true(
      result.reasons.any(reason => reason.contains("开发时段待核实")),
    )
    assert_eq(
      submission_options(work, [target], today)[0].reasons,
      result.reasons,
    )
    assert_eq(plan_exact_shortlist(work, [target], today).steps, [])
    assert_eq(
      material_eligibility(work, [target], today)[0].blockers,
      result.reasons,
    )
  }
}

///|
test "acceptance unknown publication metadata does not assert an existing public version" {
  let target = competition_by_name("知乎黑客松 S3").unwrap()
  for date in ["未收录", "　未核实　", "日期不明", "2026-02-31"] {
    let work = {
      ..order_work(),
      first_public_date: date,
      materials_ready: target.materials.copy(),
    }
    let issue = new_work_issue(work, target)
    let trace = trace_new_work(work, target)
    assert_true(issue.contains("开发时段待核实"))
    assert_false(issue.contains("已有公开版本"))
    assert_eq(trace.level, "P1")
    assert_false(trace.steps.any(step => step.contains("已有公开版本")))
  }
  for date in ["2026-11-16", "2026-11-02 之前", "2026-09（约）"] {
    let work = { ..order_work(), first_public_date: date, }
    assert_true(new_work_issue(work, target).contains("已有公开版本"))
    assert_true(
      trace_new_work(work, target).steps.any(step => {
        step.contains("已有公开版本")
      }),
    )
  }
}

///|
test "release acceptance 05 honors explicit Beijing deadline spellings" {
  let midnight = date_to_days("2026-12-01").to_uint64() * 86400000UL -
    28800000UL
  let noon = midnight + 43200000UL
  let work = order_work()
  let targets = [
    { ..rfc_row("标准注明"), deadline: "2026-12-01 12:00", },
    {
      ..rfc_row("明确北京时间"),
      deadline: "2026-12-01 北京时间 12:00",
    },
    { ..rfc_row("全角冒号"), deadline: "2026-12-01 12：00", },
    { ..rfc_row("括号内时刻"), deadline: "2026-12-01（12:00）", },
  ]
  assert_eq(preflight(targets, [work], noon - 60000UL).certifiable_count, 4)
  let after = noon + 60000UL
  let rows = targets.map(target => row_verdict_at(target, after).verified)
  let report = preflight(targets, [work], after)
  assert_eq((rows, report.certifiable_count), ([false, false, false, false], 0))
  assert_eq(
    preflight(targets, [work], after, date_only=true).certifiable_count,
    4,
  )
}

///|
test "release acceptance 06 compares deadline seconds without premature refusal" {
  let midnight = date_to_days("2026-12-01").to_uint64() * 86400000UL -
    28800000UL
  let cutoff = midnight + 3630000UL
  let target = { ..rfc_row("精确到秒"), deadline: "2026-12-01 01:00:30", }
  let work = order_work()
  let samples = [cutoff - 1000UL, cutoff - 1UL, cutoff, cutoff + 1UL]
  let rows = samples.map(at => row_verdict_at(target, at).verified)
  let counts = samples.map(at => {
    preflight([target], [work], at).certifiable_count
  })
  assert_eq((rows, counts), ([true, true, false, false], [1, 1, 0, 0]))
}

///|
test "release acceptance 07 rejects a source deadline after a text label that conflicts with the ledger" {
  let target = {
    ..rfc_row("原文日期冲突"),
    deadline: "截止日期：2026-11-30 18:00",
  }
  let work = order_work()
  let now = date_to_days("2026-12-01").to_uint64() * 86400000UL
  let valid = { ..target, deadline: "截止日期：2026-12-01 18:00", }
  assert_eq(preflight([valid], [work], now).certifiable_count, 1)
  let report = preflight([target], [work], now)
  let mismatch = report.validate_issues.any(issue => {
    issue.contains("截止日期不一致")
  })
  let calendar = deadline_calendar([target], "2026-12-01")
  assert_eq(
    (mismatch, report.certifiable_count, calendar.is_empty()),
    (true, 0, true),
  )
}

///|
test "release acceptance 08 excludes explicit organizer closure from certification and calendar" {
  let target = {
    ..rfc_row("正式投稿"),
    status: "主办方已关闭投稿，不再接收作品",
  }
  let work = order_work()
  let now = date_to_days("2026-11-20").to_uint64() * 86400000UL
  let open = {
    ..target,
    status: "主办方尚未关闭投稿，仍接收作品",
  }
  assert_eq(preflight([open], [work], now).certifiable_count, 1)
  assert_false(deadline_calendar([open], "2026-11-20").is_empty())
  let row = row_verdict_at(target, now)
  let report = preflight([target], [work], now)
  let options = submission_options(work, [target], date_to_days("2026-11-20"))
  let calendar = deadline_calendar([target], "2026-11-20")
  assert_eq(
    (
      row.verified,
      report.certifiable_count,
      options[0].can_submit,
      calendar.is_empty(),
    ),
    (false, 0, false, true),
  )
}

///|
test "ledger regression L01 honors a deadline written in Chinese hours and minutes" {
  let utc_day = date_to_days("2026-12-01").to_uint64() * 86400000UL
  let work = order_work()
  let targets = [
    { ..rfc_row("普通时刻"), deadline: "2026-12-01 12:00", },
    { ..rfc_row("中文时刻"), deadline: "2026-12-01 12时00分", },
  ]
  let before = preflight(targets, [work], utc_day + 14340000UL)
  assert_eq(before.certifiable_count, 2)
  let cutoff = preflight(targets, [work], utc_day + 14400000UL)
  let after = preflight(targets, [work], utc_day + 14460000UL)
  assert_eq((cutoff.certifiable_count, after.certifiable_count), (0, 0))
}

///|
test "ledger regression L02 compares explicit UTC deadlines including the next Beijing date" {
  let utc_day = date_to_days("2026-12-01").to_uint64() * 86400000UL
  let work = order_work()
  let utc = { ..rfc_row("UTC 中午"), deadline: "2026-12-01 12:00 UTC", }
  let beijing = {
    ..rfc_row("北京时间晚八点"),
    deadline: "2026-12-01 20:00 北京时间",
  }
  let same_day = preflight([utc, beijing], [work], utc_day + 14460000UL)
  let same_cutoff = preflight([utc, beijing], [work], utc_day + 43200000UL)
  let later = { ..rfc_row("UTC 晚八点"), deadline: "2026-12-01 20:00 UTC", }
  let utc_late_cutoff = utc_day + 72000000UL
  let next_day_before = preflight([later], [work], utc_late_cutoff - 1UL)
  let next_day_at = preflight([later], [work], utc_late_cutoff)
  assert_eq(
    (
      same_day.packs.map(pack => pack.certifiable),
      same_cutoff.packs.map(pack => pack.certifiable),
      next_day_before.today,
      next_day_before.certifiable_count,
      next_day_at.certifiable_count,
    ),
    ([true, true], [false, false], "2026-12-02", 1, 0),
  )
  let calendar = deadline_calendar([later], "2026-12-02", days=Some(1), alarm_days=[
    0,
  ])
  assert_eq(rfc_lines(calendar, "DTSTART"), ["DTSTART;VALUE=DATE:20261202"])
  assert_eq(rfc_lines(calendar, "TRIGGER"), [])
}

///|
test "ledger regression L03 never schedules a reminder after the archived midnight cutoff" {
  let snapshot = recorded_ledger_at("2026-11-20")
  let target = snapshot.competitions
    .iter()
    .find_first(target => target.name == "支付宝智能体涌现奖")
    .unwrap()
  let output = deadline_calendar([target], "2026-11-20", alarm_days=[1, 0])
  assert_eq(rfc_lines(output, "DTSTART"), ["DTSTART;VALUE=DATE:20261206"])
  let reminders = rfc_lines(output, "TRIGGER;VALUE=DATE-TIME:")
  assert_true(reminders.contains("TRIGGER;VALUE=DATE-TIME:20261205T010000Z"))
  assert_eq(
    reminders.filter(value => value > "TRIGGER;VALUE=DATE-TIME:20261205T160000Z"),
    [],
  )
}

///|
test "ledger regression L04 reports duplicated requirements but counts a material once" {
  let work = order_work()
  let today = date_to_days("2026-11-20")
  let target = { ..rfc_row("重复海报"), materials: ["海报", "海报"], }
  let plan = plan_materials(work, [target], today, 1)
  assert_eq(plan.materials, ["海报"])
  let issue = validate_data([target], [work]).any(reason => {
    reason.contains("重复") && reason.contains("海报")
  })
  let pack = generate_pack(work, target, [])
  let verdict = certify_pack(work, target, [], row_verdict(target, today))
  let reasons_use_one = verdict.reasons.any(reason => {
    reason.contains("材料缺口 1 项")
  })
  assert_eq((issue, pack.gaps, reasons_use_one), (true, ["海报"], true))
}

///|
test "ledger regression L05 trailing whitespace cannot bypass a recorded alias submission" {
  let work = { ..order_work(), submitted_to: ["Qoder"], }
  let official = rfc_row("Qoder 高校创造力大赛")
  let padded = { ..official, name: official.name + " ", }
  let today = date_to_days("2026-11-20")
  let official_plan = submission_options(work, [official], today)[0]
  let padded_plan = submission_options(work, [padded], today)[0]
  assert_false(official_plan.can_submit)
  let duplicate = validate_data([official, padded], [work]).any(issue => {
    issue.contains("名字重复")
  })
  assert_eq(
    (padded.matches_name("Qoder"), duplicate, padded_plan.can_submit),
    (true, true, false),
  )
  assert_true(
    padded_plan.reasons.any(reason => reason.contains("已登记投稿")),
  )
}
