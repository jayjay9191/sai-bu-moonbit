///|
fn checked_rule(row : Competition) -> RowVerdict {
  {
    competition: row.name,
    verified: true,
    reason: "",
    provenance: Some((Json(row).stringify(), date_to_days("2026-11-25"))),
  }
}

///|
fn fixture_blocker(work : Work, target : String, message : String) -> Conflict {
  { level: "P0", competition: target, work: work.name, message, }
}

///|
test "submission pack copies its advertised checklist from the input rule" {
  let row = { ..rfc_row("投稿"), materials: ["申报书", "演示"], }
  let first = generate_pack(order_work(), row, [])
  first.materials[0] = "changed output"
  assert_eq(row.materials, ["申报书", "演示"])
  assert_eq(generate_pack(order_work(), row, []).materials, [
    "申报书", "演示",
  ])
}

///|
test "submission pack preserves title and one-line content independently" {
  let work = { ..order_work(), name: "示例 [A]", oneliner: "离线复算", }
  let result = generate_pack(work, rfc_row("投稿"), [])
  assert_eq(result.title, "[示例 [A]] 离线复算")
  assert_eq(result.oneliner, "离线复算")
}

///|
test "submission pack partitions the target checklist in its given order" {
  let work = {
    ..order_work(),
    materials_ready: ["第三", "第一", "额外"],
  }
  let row = {
    ..rfc_row("投稿"),
    materials: ["第一", "第二", "第三", "第四"],
  }
  let result = generate_pack(work, row, [])
  assert_eq(result.ready, ["第一", "第三"])
  assert_eq(result.gaps, ["第二", "第四"])
}

///|
test "submission pack deducts exact ready material names without Unicode rewriting" {
  let row = { ..rfc_row("投稿"), materials: ["A", "Ａ"], }
  let work = { ..order_work(), materials_ready: ["A"], }
  let result = generate_pack(work, row, [])
  assert_eq(result.ready, ["A"])
  assert_eq(result.gaps, ["Ａ"])
}

///|
test "submission pack ignores a blocker belonging to another work" {
  let target = rfc_row("投稿")
  let work = order_work()
  let other = { ..work, name: "别的项目", }
  assert_false(
    generate_pack(work, target, [
      fixture_blocker(other, "投稿", "另一作品失败"),
    ]).blocked,
  )
}

///|
test "submission pack ignores a blocker belonging to another target" {
  let target = rfc_row("真实投稿")
  let work = order_work()
  assert_false(
    generate_pack(work, target, [
      fixture_blocker(work, "别的比赛", "不可用"),
    ]).blocked,
  )
}

///|
test "submission pack recognizes a supplied blocker under an official target alias" {
  let target = rfc_row("Qoder 高校创造力大赛")
  let work = order_work()
  let result = generate_pack(work, target, [
    fixture_blocker(work, "Qoder", "补充的不可提交证据"),
  ])
  assert_true(result.blocked)
}

///|
test "submission pack leaves a supplied advisory finding out of P0" {
  let target = rfc_row("投稿")
  let work = order_work()
  let advice = {
    ..fixture_blocker(work, target.name, "复核材料"),
    level: "P1",
  }
  assert_false(generate_pack(work, target, [advice]).blocked)
}

///|
test "submission certification recalculates rule conflicts with no supplied list" {
  let target = publication_rule("投稿")
  let work = { ..order_work(), first_public_date: "2026-10-01", }
  let verdict = certify_pack(work, target, [], checked_rule(target))
  assert_true(verdict.blocked)
  assert_false(verdict.certifiable)
  assert_true(verdict.reasons[0].contains("活动开始前"))
}

///|
test "submission certification deduplicates supplied and freshly detected reasons" {
  let target = publication_rule("投稿")
  let work = { ..order_work(), first_public_date: "2026-10-01", }
  let found = detect_conflicts(work, [target])
  let verdict = certify_pack(
    work,
    target,
    [found[0], found[0]],
    checked_rule(target),
  )
  assert_eq(verdict.reasons.length(), 1)
  assert_true(verdict.reasons[0].contains("P0"))
}

///|
test "submission certification combines unique supplied reasons in input order" {
  let target = rfc_row("投稿")
  let work = order_work()
  let first = fixture_blocker(work, target.name, "独立证据 A")
  let second = fixture_blocker(work, target.name, "独立证据 B")
  let verdict = certify_pack(
    work,
    target,
    [first, second],
    checked_rule(target),
  )
  assert_eq(verdict.reasons, [
    "P0 冲突：独立证据 A", "P0 冲突：独立证据 B",
  ])
}

///|
test "submission certification accepts verified evidence under the registered alias" {
  let target = rfc_row("AI PLAY 72H 创作黑客松")
  let verified = { ..checked_rule(target), competition: "AI PLAY", }
  assert_true(certify_pack(order_work(), target, [], verified).certifiable)
}

///|
test "submission certification cannot borrow a verified verdict from an unrelated target" {
  let target = rfc_row("准确目标")
  let wrong = { ..checked_rule(target), competition: "相似目标", }
  let verdict = certify_pack(order_work(), target, [], wrong)
  assert_false(verdict.certifiable)
  assert_true(verdict.reasons[0].contains("相似目标 / 准确目标"))
}

///|
test "submission certification independently checks an invalid target deadline" {
  let target = { ..rfc_row("无效目标"), deadline_date: "2026-11-31", }
  let verdict = certify_pack(order_work(), target, [], checked_rule(target))
  assert_false(verdict.certifiable)
  assert_eq(verdict.reasons, ["截止日期缺失或格式无效：2026-11-31"])
}

///|
test "submission certification permits an undated platform with current verification" {
  let target = {
    ..rfc_row("常驻发布"),
    target_kind: "平台上架",
    deadline: "常年开放，无截止",
    deadline_date: "",
  }
  assert_true(
    certify_pack(order_work(), target, [], checked_rule(target)).certifiable,
  )
}

///|
test "submission certification refuses a game sent to a tool-only target" {
  let game = order_work()
  let target = { ..rfc_row("工具赛"), required_work_kind: "tool", }
  let verdict = certify_pack(game, target, [], checked_rule(target))
  assert_eq(verdict.reasons, [
    "目标仅接收工具作品，当前作品为游戏",
  ])
  assert_false(verdict.blocked)
}

///|
test "submission certification refuses a tool sent to a game-only target" {
  let tool = { ..order_work(), kind: Tool, }
  let target = { ..rfc_row("游戏赛"), required_work_kind: "game", }
  let verdict = certify_pack(tool, target, [], checked_rule(target))
  assert_eq(verdict.reasons, [
    "目标仅接收游戏作品，当前作品为工具",
  ])
}

///|
test "submission certification keeps missing material distinct from a hard conflict" {
  let target = { ..rfc_row("投稿"), materials: ["A", "B", "C"], }
  let work = { ..order_work(), materials_ready: ["B"], }
  let verdict = certify_pack(work, target, [], checked_rule(target))
  assert_eq(verdict.reasons, ["材料缺口 2 项"])
  assert_false(verdict.blocked)
}

///|
test "submission certification keeps an unknown first-publication decision unresolved" {
  let target = publication_rule("投稿")
  let work = { ..order_work(), first_public_date: "", }
  let verdict = certify_pack(work, target, [], checked_rule(target))
  assert_false(verdict.certifiable)
  assert_false(verdict.blocked)
  assert_true(verdict.reasons[0].contains("尚未登记首次公开日期"))
}

///|
test "submission certification preserves the dated verification rejection reason" {
  let target = rfc_row("投稿")
  let stale = {
    ..checked_rule(target),
    verified: false,
    reason: "核验过期 31 天",
  }
  let verdict = certify_pack(order_work(), target, [], stale)
  assert_eq(verdict.reasons, [
    "数据未核实/已过期，拒绝认证：核验过期 31 天",
  ])
}

///|
test "submission certification can report an evidence issue and a material gap together" {
  let target = { ..rfc_row("投稿"), materials: ["demo"], }
  let stale = {
    ..checked_rule(target),
    verified: false,
    reason: "等待官方更新",
  }
  let verdict = certify_pack(order_work(), target, [], stale)
  assert_eq(verdict.reasons, [
    "材料缺口 1 项", "数据未核实/已过期，拒绝认证：等待官方更新",
  ])
}

///|
test "submission certification defaults to certifiable only with a verified-ready fixture" {
  let target = rfc_row("投稿")
  let verdict = certify_pack(order_work(), target, [], checked_rule(target))
  assert_eq(
    (verdict.certifiable, verdict.blocked, verdict.reasons.length()),
    (true, false, 0),
  )
}

///|
test "preflight empty canonical serialization matches an independent byte-level SHA-256 vector" {
  let report = preflight([], [], 0UL)
  assert_eq(manifest_canonical([], []), "[\"sai-bu-ledger-v2\",[],[]]")
  assert_eq(
    report.manifest_hash,
    "e44c09f20322cb2117f71297014b65809c2d42f4403d50da6d8c791d108fbc99",
  )
}

///|
test "preflight clock does not change a manifest hash if data bytes are unchanged" {
  let comps = [rfc_row("投稿")]
  let before = preflight(comps, [order_work()], 0UL)
  let after = preflight(comps, [order_work()], 86400000UL)
  assert_eq(before.manifest_hash, after.manifest_hash)
  assert_eq((before.today, after.today), ("1970-01-01", "1970-01-02"))
}

///|
test "preflight canonical serialization treats a delimiter inside a material as text" {
  let a = { ..rfc_row("投稿"), materials: ["A、B"], }
  let b = { ..a, materials: ["A", "B"], }
  assert_false(manifest_canonical([a], []) == manifest_canonical([b], []))
}

///|
test "preflight canonical serialization distinguishes each of the target deadline fields" {
  let a = rfc_row("投稿")
  let b = { ..a, deadline: "日期相同，描述更新", }
  let c = { ..a, deadline_date: "2026-12-02", }
  let hashes = [a, b, c].map(row => sha256_hex(manifest_canonical([row], [])))
  assert_true(
    hashes[0] != hashes[1] && hashes[1] != hashes[2] && hashes[0] != hashes[2],
  )
}

///|
test "preflight retains row results for a structurally invalid ledger" {
  let row = { ..rfc_row("截止错误"), deadline_date: "2026-12-99", }
  let report = preflight([row], [order_work()], 0UL)
  assert_eq(report.validate_issues.length(), 1)
  assert_eq(report.rows.map(item => item.verified), [false])
  assert_eq(report.packs.map(item => item.certifiable), [false])
}

///|
test "preflight creates all work-target combinations in work-major order" {
  let a = { ..order_work(), name: "一", }
  let b = { ..a, name: "二", }
  let report = preflight([rfc_row("甲"), rfc_row("乙")], [a, b], 0UL)
  assert_eq(report.packs.map(item => (item.work, item.competition)), [
    ("一", "甲"),
    ("一", "乙"),
    ("二", "甲"),
    ("二", "乙"),
  ])
}

///|
test "preflight report counts are exact reductions over mixed decisions" {
  let a = { ..order_work(), first_public_date: "2026-10-22", }
  let report = preflight(
    [publication_rule("甲"), rfc_row("乙")],
    [a],
    1795132800000UL,
  )
  assert_eq(
    report.certifiable_count,
    report.packs.filter(row => row.certifiable).length(),
  )
  assert_eq(
    report.blocked_count,
    report.packs.filter(row => row.blocked).length(),
  )
  assert_true(report.packs.any(row => row.blocked))
}

///|
test "preflight comparison emits explicit additions and removals for different targets" {
  let work = order_work()
  let before = preflight([rfc_row("保留"), rfc_row("去掉")], [work], 0UL)
  let after = preflight([rfc_row("保留"), rfc_row("新增")], [work], 0UL)
  let result = compare_preflight_reports(before, after)
  assert_eq(
    result.changes.map(row => {
      (row.competition, row.before is Some(_), row.after is Some(_))
    }),
    [("去掉", true, false), ("新增", false, true)],
  )
}

///|
test "preflight comparison ignores order-only change in existing pack identities" {
  let work = order_work()
  let a = rfc_row("甲")
  let b = rfc_row("乙")
  let before = preflight([a, b], [work], 0UL)
  let after = preflight([b, a], [work], 0UL)
  let result = compare_preflight_reports(before, after)
  assert_eq(result.changes.length(), 0)
  assert_false(result.before_manifest == result.after_manifest)
}

///|
test "preflight comparison preserves a changed reason with unchanged decision flags" {
  let target = rfc_row("待联系")
  let work = order_work()
  let before = preflight([target], [work], 0UL)
  let revised = { ..before.packs[0], reasons: ["官方待更新"], }
  let after = { ..before, packs: [revised], }
  let changes = compare_preflight_reports(before, after).changes
  assert_eq(changes.length(), 1)
  assert_eq(changes[0].after.unwrap().reasons, ["官方待更新"])
}

///|
test "preflight comparison refuses a structurally invalid before-ledger" {
  let invalid = preflight([rfc_row("")], [order_work()], 0UL)
  let clean = preflight([], [], 0UL)
  let detected = try {
    ignore(compare_preflight_reports(invalid, clean))
    false
  } catch {
    InvalidReport(reason) => reason.contains("invalid ledger")
  }
  assert_true(detected)
}

///|
test "preflight comparison checks duplicate pack identities even if rule data is valid" {
  let valid = preflight([rfc_row("唯一")], [order_work()], 0UL)
  let broken = { ..valid, packs: [valid.packs[0], valid.packs[0]], }
  let detected = try {
    ignore(compare_preflight_reports(valid, broken))
    false
  } catch {
    InvalidReport(reason) =>
      reason.contains("duplicate pack") && reason.contains("唯一")
  }
  assert_true(detected)
}

///|
test "preflight comparison captures reason arrays without aliasing the input report" {
  let before = preflight([rfc_row("待查")], [order_work()], 0UL)
  let reasons = ["新原因"]
  let after = { ..before, packs: [{ ..before.packs[0], reasons, }], }
  let result = compare_preflight_reports(before, after)
  reasons[0] = "修改输入"
  assert_eq(result.changes[0].after.unwrap().reasons, ["新原因"])
}

///|
test "preflight comparison retains date and manifest headers for both inputs" {
  let before = preflight([rfc_row("原目标")], [], 0UL)
  let after = preflight([rfc_row("新目标")], [], 86400000UL)
  let result = compare_preflight_reports(before, after)
  assert_eq(
    (result.before_date, result.after_date),
    ("1970-01-01", "1970-01-02"),
  )
  assert_eq(
    (result.before_manifest, result.after_manifest),
    (before.manifest_hash, after.manifest_hash),
  )
}

///|
test "preflight date conversion round-trips a leap-century day against its neighbours" {
  let leap = date_to_days("2000-02-29")
  assert_eq(civil_from_days(leap - 1), (2000, 2, 28))
  assert_eq(civil_from_days(leap), (2000, 2, 29))
  assert_eq(civil_from_days(leap + 1), (2000, 3, 1))
}
