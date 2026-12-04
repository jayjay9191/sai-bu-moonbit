///|
fn only_rule_issues(rule : Competition) -> Array[String] {
  validate_data([rule], [])
}

///|
test "validation accepts an empty ledger without inventing required rows" {
  assert_eq(validate_data([], []), [])
}

///|
test "validation accepts a known good competition and an unpublished work" {
  assert_eq(
    validate_data([rfc_row("新赛事")], [
      { ..order_work(), first_public_date: "", },
    ]),
    [],
  )
}

///|
test "validation labels the ordinal of a blank target name" {
  assert_eq(validate_data([rfc_row("A"), rfc_row("")], []), [
    "第 2 个比赛没有名字",
  ])
}

///|
test "validation rejects an all-whitespace target name like replay does" {
  assert_eq(only_rule_issues(rfc_row(" \t　")), ["第 1 个比赛没有名字"])
}

///|
test "validation rejects an all-whitespace work name like replay does" {
  assert_eq(validate_data([], [{ ..order_work(), name: "\t　", }]), [
    "第 1 件作品没有名字",
  ])
}

///|
test "validation treats Qoder short and full names as the same target" {
  let issues = validate_data(
    [rfc_row("Qoder"), rfc_row("Qoder 高校创造力大赛")],
    [],
  )
  assert_eq(issues, ["比赛名字重复：Qoder 高校创造力大赛"])
}

///|
test "validation detects an AI PLAY duplicate in the reverse alias order" {
  let issues = validate_data(
    [rfc_row("AI PLAY 72H 创作黑客松"), rfc_row("AI PLAY")],
    [],
  )
  assert_eq(issues, ["比赛名字重复：AI PLAY"])
}

///|
test "validation leaves different unofficial labels distinct" {
  assert_eq(
    validate_data([rfc_row("Qoder 海报评选"), rfc_row("Qoder")], []),
    [],
  )
}

///|
test "validation keeps competition and work names in separate namespaces" {
  let name = "同名作品"
  assert_eq(validate_data([rfc_row(name)], [{ ..order_work(), name, }]), [])
}

///|
test "validation detects a repeated work after an intervening different work" {
  let a = { ..order_work(), name: "A", }
  let b = { ..a, name: "B", }
  assert_eq(validate_data([], [a, b, a]), ["作品名字重复：A"])
}

///|
test "validation accepts same-day boundaries in the first-publication window" {
  let rule = {
    ..rfc_row("只开放一天"),
    publish_start: "2026-11-24",
    publish_end: "2026-11-24",
  }
  assert_eq(only_rule_issues(rule), [])
}

///|
test "validation permits both publication window endpoints to remain unknown" {
  let rule = { ..rfc_row("待补窗口"), publish_start: "", publish_end: "", }
  assert_eq(only_rule_issues(rule), [])
}

///|
test "validation diagnoses a known opening day with no closing day" {
  let rule = { ..rfc_row("缺结束"), publish_end: "", }
  assert_eq(only_rule_issues(rule), [
    "比赛《缺结束》首次公开窗口无效",
  ])
}

///|
test "validation diagnoses a known closing day with no opening day" {
  let rule = { ..rfc_row("缺开始"), publish_start: "", }
  assert_eq(only_rule_issues(rule), [
    "比赛《缺开始》首次公开窗口无效",
  ])
}

///|
test "validation diagnoses a reversed publication window across a month" {
  let rule = {
    ..rfc_row("窗口倒序"),
    publish_start: "2026-12-01",
    publish_end: "2026-11-30",
  }
  assert_eq(only_rule_issues(rule), [
    "比赛《窗口倒序》首次公开窗口无效",
  ])
}

///|
test "validation disallows a non-leap publication start day" {
  let rule = {
    ..rfc_row("日期异常"),
    publish_start: "2100-02-29",
    publish_end: "2100-03-02",
  }
  assert_eq(only_rule_issues(rule), [
    "比赛《日期异常》首次公开窗口无效",
  ])
}

///|
test "validation accepts a dated platform listing without rewriting its kind" {
  assert_eq(
    only_rule_issues({ ..rfc_row("限时上架"), target_kind: "平台上架", }),
    [],
  )
}

///|
test "validation permits an undated platform and excludes it from date collisions" {
  let row = {
    ..rfc_row("常年开放"),
    target_kind: "平台上架",
    deadline: "常年开放，无截止",
    deadline_date: "",
  }
  assert_eq(only_rule_issues(row), [])
  assert_eq(collision_dates([row, { ..row, name: "另一平台", }]), [])
}

///|
test "validation reports an empty contest deadline as a field error" {
  let issues = only_rule_issues({ ..rfc_row("没截止"), deadline_date: "", })
  assert_eq(issues.length(), 1)
  assert_true(issues[0].contains("deadline_date"))
}

///|
test "validation still rejects a malformed date on an otherwise open platform" {
  let issues = only_rule_issues({
    ..rfc_row("日期坏的上架"),
    target_kind: "平台上架",
    deadline_date: "2026-11-31",
  })
  assert_eq(issues.length(), 1)
  assert_true(issues[0].contains("deadline_date"))
}

///|
test "validation reports a missing verification day separately from the deadline" {
  let issues = only_rule_issues({ ..rfc_row("无核实日"), verified_at: "", })
  assert_eq(issues.length(), 1)
  assert_true(issues[0].contains("verified_at"))
}

///|
test "validation treats a future verification date as structurally valid" {
  let row = {
    ..rfc_row("提前登记未来核实"),
    verified_at: "2026-11-21",
  }
  assert_eq(only_rule_issues(row), [])
  assert_false(row_verdict(row, date_to_days("2026-11-20")).verified)
}

///|
test "validation accepts the tool and game kinds with explicit lower-case tags" {
  let tool = { ..rfc_row("工具比赛"), required_work_kind: "tool", }
  let game = { ..rfc_row("游戏比赛"), required_work_kind: "game", }
  assert_eq(validate_data([tool, game], []), [])
}

///|
test "validation refuses an unknown work-kind tag instead of widening eligibility" {
  let rule = { ..rfc_row("未知游戏类型"), required_work_kind: "Game", }
  assert_eq(only_rule_issues(rule), [
    "目标《未知游戏类型》作品类型限制无效",
  ])
}

///|
test "validation accepts an unset work-kind restriction" {
  assert_eq(
    only_rule_issues({ ..rfc_row("不限制类型"), required_work_kind: "", }),
    [],
  )
}

///|
test "validation accepts both declared planning states" {
  let active = { ..rfc_row("进行中"), plan_status: "在途", }
  let watching = { ..rfc_row("只关注"), plan_status: "关注", }
  assert_eq(validate_data([active, watching], []), [])
}

///|
test "validation refuses a whitespace-padded planning status" {
  let issues = only_rule_issues({
    ..rfc_row("状态异常"),
    plan_status: "关注 ",
  })
  assert_eq(issues.length(), 1)
  assert_true(issues[0].contains("plan_status"))
}

///|
test "validation reports a completely missing material list" {
  assert_eq(only_rule_issues({ ..rfc_row("没清单"), materials: [], }), [
    "比赛《没清单》材料清单为空",
  ])
}

///|
test "validation refuses blank material within an otherwise usable list" {
  let rule = { ..rfc_row("空白材料"), materials: ["申报书", "　 "], }
  assert_eq(only_rule_issues(rule), [
    "比赛《空白材料》材料清单有空白项",
  ])
}

///|
test "validation preserves names that intentionally contain internal spaces" {
  assert_eq(
    only_rule_issues({
      ..rfc_row("跨 组 提 交"),
      materials: ["演示 视频"],
    }),
    [],
  )
}

///|
test "validation reports every independent contradiction in one import" {
  let row = {
    ..rfc_row("互斥要求"),
    allows_existing_works: true,
    requires_first_publish: true,
    requires_new_work: true,
    requires_no_prior_entry: true,
  }
  let issues = only_rule_issues(row)
  assert_eq(issues.length(), 3)
  assert_true(issues[0].contains("首次发布"))
  assert_true(issues[1].contains("必须新做"))
  assert_true(issues[2].contains("未参加过其他比赛"))
}

///|
test "validation permits the combination of all strict clauses when existing works are barred" {
  let row = {
    ..rfc_row("严格目标"),
    allows_existing_works: false,
    requires_first_publish: true,
    requires_new_work: true,
    requires_no_prior_entry: true,
  }
  assert_eq(only_rule_issues(row), [])
}

///|
test "validation aggregates field errors before advancing to the next row" {
  let a = {
    ..rfc_row("甲"),
    target_kind: "讲座",
    deadline_date: "2026-13-01",
  }
  let b = {
    ..rfc_row("乙"),
    verified_at: "2026-11-00",
    required_work_kind: "other",
  }
  let issues = validate_data([a, b], [])
  assert_eq(issues.length(), 4)
  assert_true(issues[0].contains("《甲》target_kind"))
  assert_true(issues[1].contains("《甲》deadline_date"))
  assert_true(issues[2].contains("《乙》verified_at"))
  assert_true(issues[3].contains("《乙》作品类型"))
}

///|
test "date validation rejects Arabic-Indic digits in fixed-width dates" {
  assert_false(is_valid_date("2026-١١-30"))
}

///|
test "date validation rejects astral substitutions even at ten UTF-16 units" {
  assert_false(is_valid_date("202🚀11-30"))
}

///|
test "date validation rejects Unicode hyphens in machine keys" {
  assert_false(is_valid_date("2026‐11‐30"))
}

///|
test "date validation distinguishes months that have 30 versus 31 days" {
  assert_true(is_valid_date("2026-08-31"))
  assert_false(is_valid_date("2026-09-31"))
}

///|
test "date validation distinguishes a century leap rule from a common leap year" {
  assert_true(is_valid_date("2400-02-29"))
  assert_true(is_valid_date("2096-02-29"))
  assert_false(is_valid_date("2200-02-29"))
}

///|
test "date validation rejects an all-zero year without excluding year one" {
  assert_false(is_valid_date("0000-01-01"))
  assert_true(is_valid_date("0001-01-01"))
}

///|
test "date validation rejects prefix and suffix whitespace in machine keys" {
  assert_false(is_valid_date(" 2026-11-30"))
  assert_false(is_valid_date("2026-11-30 "))
}

///|
test "date validation rejects a date-time value in a date-only field" {
  assert_false(is_valid_date("2026-11-30T00:00:00Z"))
}

///|
test "row verification marks a past deadline even if the source is also stale" {
  let row = {
    ..rfc_row("已过期", date="2026-11-19"),
    verified_at: "2026-10-01",
  }
  let verdict = row_verdict(row, date_to_days("2026-11-20"))
  assert_false(verdict.verified)
  assert_true(verdict.reason.contains("已过截止"))
}

///|
test "row verification rejects unknown prize evidence despite valid dates" {
  let row = { ..rfc_row("奖金待补"), prize: "未核实", }
  let verdict = row_verdict(row, date_to_days("2026-11-20"))
  assert_false(verdict.verified)
  assert_true(verdict.reason.contains("数据未核实"))
}

///|
test "row verification accepts an open platform with recent evidence" {
  let row = {
    ..rfc_row("长期平台"),
    target_kind: "平台上架",
    deadline: "常年开放，无截止",
    deadline_date: "",
  }
  assert_true(row_verdict(row, date_to_days("2026-11-20")).verified)
}

///|
test "row verification catches a future source after passing the deadline check" {
  let row = { ..rfc_row("未来资料"), verified_at: "2026-11-21", }
  let verdict = row_verdict(row, date_to_days("2026-11-20"))
  assert_eq(verdict.competition, "未来资料")
  assert_true(verdict.reason.contains("晚于审计日"))
}
