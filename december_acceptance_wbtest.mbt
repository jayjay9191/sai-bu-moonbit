///|
test "eligibility keeps exact ISO and explicit offsets at the cutoff" {
  let cutoff = date_to_days("2026-12-01").to_uint64() * 86400000UL + 36000000UL
  for
    raw in [
      "2026-12-01T12:00:00+02:00", "2026-12-01 12:00 UTC+02:00", "2026-12-01T10:00:00Z",
      "2026-12-01 10:00 GMT", "2026-12-01 18:00 北京时间",
    ] {
    let row = { ..rfc_row("截止"), deadline: raw, }
    assert_true(row_verdict_at(row, cutoff - 1000UL).verified, msg=raw)
    assert_false(row_verdict_at(row, cutoff).verified, msg=raw)
  }
}

///|
test "invalid clocks and explicit early closure refuse certification" {
  let t = date_to_days("2026-12-01").to_uint64() * 86400000UL + 3600000UL
  for
    raw in [
      "2026-12-01 12:90 北京时间", "2026-12-01 24:00:01", "2026-12-01 12:00 UTC+99:00",
    ] {
    let row = { ..rfc_row("截止"), deadline: raw, }
    assert_false(row_verdict_at(row, t).verified, msg=raw)
  }
  let closed = {
    ..rfc_row("截止"),
    status: "主办方：已截止（征集提前结束）",
  }
  assert_false(row_verdict_at(closed, t).verified)
}

///|
test "an already registered submission fails both pack preflight and route planning" {
  let row = rfc_row("支付宝智能体涌现奖")
  let work = { ..order_work(), submitted_to: ["涌现奖"], }
  let t = date_to_days("2026-11-25").to_uint64() * 86400000UL
  assert_eq(preflight([row], [work], t).certifiable_count, 0)
  assert_false(
    submission_options(work, [row], date_to_days("2026-11-25"))[0].can_submit,
  )
}

///|
test "a planned publication cannot satisfy first-publish rules before it occurs" {
  let target = order_fixture("首发目标", first=true)
  let work = { ..order_work(), first_public_date: "2026-11-26", }
  let day = date_to_days("2026-11-25")
  let at = day.to_uint64() * 86400000UL
  assert_eq(preflight([target], [work], at).certifiable_count, 0)
  assert_false(submission_options(work, [target], day)[0].can_submit)
  assert_true(submission_options(work, [target], day + 1)[0].can_submit)
}

///|
test "a verified verdict cannot certify a revised rule with the same name" {
  let old = { ..rfc_row("时点目标"), deadline: "2026-12-01 18:00", }
  let revised = { ..old, deadline: "2026-12-01 08:00", }
  let time = date_to_days("2026-12-01").to_uint64() * 86400000UL + 18000000UL
  let stale = row_verdict_at(old, time)
  assert_true(stale.verified)
  assert_false(row_verdict_at(revised, time).verified)
  assert_false(certify_pack(order_work(), revised, [], stale).certifiable)
  assert_true(certify_pack(order_work(), old, [], stale).certifiable)
}

///|
test "direct closure notices override an otherwise open deadline" {
  let cutoff = date_to_days("2026-12-01").to_uint64() * 86400000UL
  let target = {
    ..rfc_row("显式停收"),
    deadline: "2026-12-01 20:00 北京时间",
  }
  for
    status in [
      "组委会通知：投稿通道已关闭", "组委会公告：暂停接收新稿",
      "作品提交入口已关闭", "通知：作品征集已结束", "已停止收件",
      "赛事取消，停止提交", "报名与作品提交均已结束", "作品提交已经截止",
    ] {
    let report = preflight([{ ..target, status, }], [order_work()], cutoff)
    assert_eq(report.certifiable_count, 0, msg=status)
    assert_true(report.rows[0].reason.contains("投稿已关闭"), msg=status)
  }
  let open = { ..target, status: "报名阶段已截止，仍可提交作品", }
  assert_eq(preflight([open], [order_work()], cutoff).certifiable_count, 1)
}

///|
test "deadlines reject contradictory timezone annotations and accept matching ones" {
  let cutoff = date_to_days("2026-12-01").to_uint64() * 86400000UL + 36000000UL
  for
    words in [
      "18:00 UTC+02:00 北京时间", "18:00 UTC+01:00 UTC+02:00", "18:00 UTC+02:00（北京时间）",
      "18:00 北京时间（UTC+01:00）",
    ] {
    let target = { ..rfc_row("时区"), deadline: "2026-12-01 " + words, }
    let report = preflight([target], [order_work()], cutoff - 1UL)
    assert_eq(report.certifiable_count, 0, msg=words)
    assert_true(report.rows[0].reason.contains("时区无效"), msg=words)
  }
  let same = {
    ..rfc_row("时区"),
    deadline: "2026-12-01 18:00 UTC+08:00（北京时间）",
  }
  assert_true(row_verdict_at(same, cutoff - 1UL).verified)
  assert_false(row_verdict_at(same, cutoff).verified)
}

///|
test "fractional ISO deadline applies at the stated instant" {
  let midnight = date_to_days("2026-12-01").to_uint64() * 86400000UL
  let target = { ..rfc_row("毫秒"), deadline: "2026-12-01T12:00:00.250Z", }
  let cutoff = midnight + 43200250UL
  assert_true(row_verdict_at(target, cutoff - 1UL).verified)
  assert_false(row_verdict_at(target, cutoff).verified)
  let precision = { ..target, deadline: "2026-12-01T12:00:00.250001Z", }
  assert_true(row_verdict_at(precision, cutoff).verified)
  assert_false(row_verdict_at(precision, cutoff + 1UL).verified)
}
