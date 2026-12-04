///|
fn publication_rule(name : String) -> Competition {
  order_fixture(name, first=true)
}

///|
fn prior_rule(name : String) -> Competition {
  {
    ..rfc_row(name),
    allows_existing_works: false,
    requires_no_prior_entry: true,
  }
}

///|
test "first-publication window accepts the inclusive opening date" {
  let work = { ..order_work(), first_public_date: "2026-11-01", }
  assert_eq(first_publish_decision(work, publication_rule("A")).0, "通过")
}

///|
test "first-publication window accepts the inclusive last day" {
  let work = { ..order_work(), first_public_date: "2026-12-01", }
  assert_eq(first_publish_decision(work, publication_rule("A")).0, "通过")
}

///|
test "first-publication date immediately before a window is a hard conflict" {
  let work = { ..order_work(), first_public_date: "2026-10-31", }
  let (level, reason) = first_publish_decision(work, publication_rule("A"))
  assert_eq(level, "P0")
  assert_true(reason.contains("活动开始前已公开（2026-10-31）"))
}

///|
test "first-publication date immediately beyond a window is a distinct hard conflict" {
  let work = { ..order_work(), first_public_date: "2026-12-02", }
  let (level, reason) = first_publish_decision(work, publication_rule("A"))
  assert_eq(level, "P0")
  assert_true(reason.contains("晚于活动截止日（2026-12-02）"))
}

///|
test "first-publication upper bound on opening day is evidence of a prior release" {
  let work = { ..order_work(), first_public_date: "2026-11-01 之前", }
  assert_eq(first_publish_decision(work, publication_rule("A")).0, "P0")
}

///|
test "first-publication upper bound after opening leaves a possible in-window date" {
  let work = { ..order_work(), first_public_date: "2026-11-02 之前", }
  let (level, reason) = first_publish_decision(work, publication_rule("A"))
  assert_eq(level, "P1")
  assert_true(reason.contains("日期不足以确定"))
}

///|
test "first-publication does not make a day up for a month-only date" {
  let work = { ..order_work(), first_public_date: "2026-11", }
  assert_eq(first_publish_decision(work, publication_rule("A")).0, "P1")
}

///|
test "first-publication distinguishes an unrecorded date from an invalid window" {
  let work = { ..order_work(), first_public_date: "", }
  let good = publication_rule("A")
  let broken = { ..good, publish_start: "2026-12-02", }
  assert_true(
    first_publish_decision(work, good).1.contains("未登记首次公开日期"),
  )
  assert_true(
    first_publish_decision(work, broken).1.contains("窗口未收录或无效"),
  )
}

///|
test "first-publication reports pending for a one-sided window instead of extrapolating" {
  let rule = { ..publication_rule("A"), publish_end: "", }
  assert_eq(first_publish_decision(order_work(), rule).0, "P1")
}

///|
test "first-publication holds a confirmed outside submission above an unknown date" {
  let work = { ..order_work(), first_public_date: "", submitted_to: ["Alpha"], }
  let (level, reason) = first_publish_decision(work, publication_rule("Beta"))
  assert_eq(level, "P0")
  assert_true(reason.contains("已投 Alpha"))
  assert_false(reason.contains("尚未登记"))
}

///|
test "first-publication reports both independently confirmed failure reasons" {
  let work = {
    ..order_work(),
    first_public_date: "2026-10-12",
    submitted_to: ["另一场", "第二场"],
  }
  let (level, reason) = first_publish_decision(work, publication_rule("A"))
  assert_eq(level, "P0")
  assert_true(
    reason.contains(
      "活动开始前已公开（2026-10-12），已投 另一场、第二场",
    ),
  )
}

///|
test "first-publication ignores platform listings and preserves real other contests" {
  let work = {
    ..order_work(),
    submitted_to: ["itch.io 游戏上架", "独立赛", "TapTap 游戏上架"],
  }
  let (_, reason) = first_publish_decision(work, publication_rule("目标"))
  assert_true(reason.contains("已投 独立赛"))
  assert_false(reason.contains("itch.io"))
  assert_false(reason.contains("TapTap"))
}

///|
test "first-publication considers known abbreviated target entries current submissions" {
  let work = { ..order_work(), submitted_to: ["Qoder"], }
  assert_eq(
    first_publish_decision(
      work,
      publication_rule("Qoder 高校创造力大赛"),
    ).0,
    "通过",
  )
}

///|
test "first-publication recognizes a full name when the target uses the known short label" {
  let work = { ..order_work(), submitted_to: ["AI PLAY 72H 创作黑客松"], }
  assert_eq(
    first_publish_decision(work, publication_rule("AI PLAY")).0,
    "通过",
  )
}

///|
test "first-publication does not merge a lookalike prefix into a registered alias" {
  let work = { ..order_work(), submitted_to: ["Qoder 海报评选"], }
  assert_eq(first_publish_decision(work, publication_rule("Qoder")).0, "P0")
}

///|
test "first-publication ignores a rule when the competition allows earlier releases" {
  let work = { ..order_work(), first_public_date: "2026-08-08", }
  assert_eq(detect_conflicts(work, [rfc_row("存量工具赛")]).length(), 0)
}

///|
test "prior-entry matches a known national competition with published provenance" {
  let (scope, url) = prior_entry_scope(
    "第十九届全国大学生软件创新大赛",
  )
  assert_eq(scope, "范围内")
  assert_eq(url, "https://aisoft.lnpu.edu.cn/info/1028/12632.htm")
}

///|
test "prior-entry keeps the other edition linked to its own university evidence" {
  let (scope, url) = prior_entry_scope(
    "第二十届全国大学生软件创新大赛",
  )
  assert_eq(scope, "范围内")
  assert_eq(url, "https://ss.dlut.edu.cn/info/1371/35562.htm")
}

///|
test "prior-entry requires evidence instead of inferring scope from a national-sounding title" {
  let work = { ..order_work(), submitted_to: ["全国创意邀请赛"], }
  let (level, reason) = no_prior_entry_decision(work, prior_rule("目标"))
  assert_eq(level, "P1")
  assert_true(reason.contains("补充赛事级别"))
}

///|
test "prior-entry lets a documented conflict take precedence over unknown scope" {
  let work = {
    ..order_work(),
    submitted_to: [
      "未登记赛", "第十九届全国大学生软件创新大赛",
    ],
  }
  let (level, reason) = no_prior_entry_decision(work, prior_rule("目标"))
  assert_eq(level, "P0")
  assert_true(reason.contains("第十九届"))
  assert_false(reason.contains("未登记赛"))
}

///|
test "prior-entry treats the same edition as one target and another edition as a separate contest" {
  let first = "第十九届全国大学生软件创新大赛"
  let second = "第二十届全国大学生软件创新大赛"
  let work = { ..order_work(), submitted_to: [first], }
  assert_eq(no_prior_entry_decision(work, prior_rule(first)).0, "通过")
  assert_eq(no_prior_entry_decision(work, prior_rule(second)).0, "P0")
}

///|
test "prior-entry allows a pair of known platforms without assuming a competition entry" {
  let work = {
    ..order_work(),
    submitted_to: ["itch.io 游戏上架", "TapTap 游戏上架"],
  }
  assert_eq(no_prior_entry_decision(work, prior_rule("目标")).0, "通过")
}

///|
test "prior-entry does not use a first-publication date as submission evidence" {
  let work = { ..order_work(), first_public_date: "2026-01-01", }
  assert_eq(no_prior_entry_decision(work, prior_rule("目标")).0, "通过")
}

///|
test "prior-entry preserves separate unknown competitions in the diagnostic" {
  let work = { ..order_work(), submitted_to: ["区域赛", "学院赛"], }
  let (level, reason) = no_prior_entry_decision(work, prior_rule("目标"))
  assert_eq(level, "P1")
  assert_true(reason.contains("区域赛、学院赛"))
}

///|
test "new-work rule records an approximate publication date as a public version" {
  let rule = { ..rfc_row("新作赛事"), requires_new_work: true, }
  let work = { ..order_work(), first_public_date: "2026-09（约）", }
  assert_true(new_work_issue(work, rule).contains("2026-09（约）"))
}

///|
test "new-work rule treats blank full-width publication metadata as unknown" {
  let rule = { ..rfc_row("新作赛事"), requires_new_work: true, }
  let work = { ..order_work(), first_public_date: "　", }
  assert_true(new_work_issue(work, rule).contains("开发时段待核实"))
}

///|
test "new-work does not infer a ban on simultaneous entries without a cited clause" {
  let rule = { ..rfc_row("没有并投条款"), requires_new_work: true, }
  let work = {
    ..order_work(),
    first_public_date: "",
    submitted_to: ["其他比赛"],
  }
  let reason = new_work_issue(work, rule)
  assert_true(reason.contains("开发时段待核实"))
  assert_false(reason.contains("其他投稿记录"))
}

///|
test "rule engine emits independent first-publication and new-work limitations together" {
  let rule = { ..publication_rule("严格规则"), requires_new_work: true, }
  let work = { ..order_work(), first_public_date: "2026-08-31", }
  let records = detect_conflicts(work, [rule])
  assert_eq(records.map(row => row.level), ["P0", "P1"])
  assert_true(records[0].message.contains("首次发布冲突"))
  assert_true(records[1].message.contains("须新做"))
}

///|
test "rule engine keeps work and competition identifiers in every diagnostic" {
  let work = {
    ..order_work(),
    name: "被核查作品",
    submitted_to: ["其他目标"],
  }
  let records = detect_conflicts(work, [
    publication_rule("提交甲"),
    prior_rule("提交乙"),
  ])
  assert_eq(records.map(row => (row.work, row.competition)), [
    ("被核查作品", "提交甲"),
    ("被核查作品", "提交乙"),
  ])
}

///|
test "platform checklist lists only missing exact names in checklist order" {
  let target = {
    ..rfc_row("上架"),
    target_kind: "平台上架",
    materials: [".zip 源码", "使用说明", "AI 披露"],
  }
  let work = {
    ..order_work(),
    materials_ready: ["使用说明", "ZIP 源码"],
  }
  let rows = detect_conflicts(work, [target])
  assert_eq(rows.map(row => row.level), ["P1"])
  assert_true(rows[0].message.contains(".zip 源码、AI 披露"))
  assert_false(rows[0].message.contains("使用说明"))
}

///|
test "platform checklist accepts all required materials in any order" {
  let target = {
    ..rfc_row("到货"),
    target_kind: "平台上架",
    materials: ["条款", "素材表"],
  }
  let work = {
    ..order_work(),
    materials_ready: ["素材表", "多余文档", "条款"],
  }
  assert_eq(detect_conflicts(work, [target]).length(), 0)
}

///|
test "a competition checklist is handled by certification rather than platform warnings" {
  let work = { ..order_work(), materials_ready: [], }
  assert_eq(detect_conflicts(work, [rfc_row("比赛")]).length(), 0)
}

///|
test "find conflicts supports the registered target alias at public entry point" {
  let entries = detect_conflicts(
    { ..order_work(), first_public_date: "2026-10-31", },
    [publication_rule("Qoder 高校创造力大赛")],
  )
  assert_eq(conflicts_for_competition(entries, "Qoder").length(), 1)
  assert_true(has_p0_conflict(entries, "Qoder"))
}

///|
test "find conflicts does not match an unrelated prefix" {
  let entries = detect_conflicts(
    { ..order_work(), first_public_date: "2026-10-31", },
    [publication_rule("Qoder 高校创造力大赛")],
  )
  assert_eq(conflicts_for_competition(entries, "Q").length(), 0)
}

///|
test "find conflicts preserves advisory-only status for unknown competition scope" {
  let entries = detect_conflicts(
    { ..order_work(), submitted_to: ["未查到级别的比赛"], },
    [prior_rule("新活动")],
  )
  assert_eq(conflicts_for_competition(entries, "新活动").length(), 1)
  assert_false(has_p0_conflict(entries, "新活动"))
}

///|
test "collision groups ignore duplicate rows for the same target on the same date" {
  let comp = rfc_row("某赛事")
  assert_eq(collision_dates([comp, { ..comp, prize: "更正奖项", }]), [])
}

///|
test "collision groups count aliases once while retaining other targets" {
  let collisions = collision_conflicts([
    rfc_row("Qoder"),
    rfc_row("另一场"),
    rfc_row("Qoder 高校创造力大赛"),
  ])
  assert_eq(collisions.length(), 1)
  assert_true(collisions[0].message.contains("共 2 个比赛"))
  assert_true(collisions[0].message.contains("Qoder、另一场"))
}

///|
test "collision groups include two independent groups in first-seen date order" {
  let later = "2026-12-08"
  let earlier = "2026-12-01"
  let rows = [
    rfc_row("A", date=later),
    rfc_row("B", date=earlier),
    rfc_row("C", date=earlier),
    rfc_row("D", date=later),
  ]
  assert_eq(collision_dates(rows), [later, earlier])
}

///|
test "collision does not conflate different valid dates sharing a day-of-month" {
  let rows = [rfc_row("A", date="2026-11-30"), rfc_row("B", date="2026-12-30")]
  assert_eq(collision_dates(rows), [])
}

///|
test "collision skips an invalid leap day even if two rows use it" {
  let rows = [rfc_row("A", date="2100-02-29"), rfc_row("B", date="2100-02-29")]
  assert_eq(collision_dates(rows), [])
}

///|
test "collision recognizes a leap-century date as valid" {
  let rows = [rfc_row("A", date="2400-02-29"), rfc_row("B", date="2400-02-29")]
  assert_eq(collision_dates(rows), ["2400-02-29"])
}

///|
test "collision diagnostics report the full count rather than number of pairs" {
  let rows = [rfc_row("甲"), rfc_row("乙"), rfc_row("丙"), rfc_row("丁")]
  let report = collision_conflicts(rows)
  assert_eq(report.map(row => (row.level, row.competition, row.work)), [
    ("P1", "多比赛", ""),
  ])
  assert_true(
    report[0].message.contains(
      "共 4 个比赛撞期——甲、乙、丙、丁",
    ),
  )
}

///|
test "collision requires an exact date and ignores human-readable approximation" {
  let a = rfc_row("合法目标")
  let b = { ..a, name: "日期待确认", deadline_date: "2026-12 上旬", }
  assert_eq(collision_dates([a, b]), [])
}
