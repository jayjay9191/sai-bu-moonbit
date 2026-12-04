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
