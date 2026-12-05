///|
/// preflight / SHA-256 的测试。
/// SHA-256 向量用 Python hashlib 算出（2026-11-15），不是手写的；
/// 日期向量用 Python datetime 对过（2026-11-15 = 自 1970-01-01 起 20772 天）。

///|
/// 测试用比赛夹具：除指定字段外均为合法值。
fn fixture_competition(
  name : String,
  deadline : String,
  deadline_date : String,
  verified_at : String,
  prize : String,
  note : String,
) -> @sai-bu-moonbit.Competition {
  {
    name,
    deadline,
    deadline_date,
    verified_at,
    prize,
    track: "测试",
    status: "测试",
    plan_status: "在途",
    target_kind: "比赛",
    required_work_kind: "",
    publish_start: "",
    publish_end: "",
    requires_first_publish: false,
    requires_new_work: false,
    requires_no_prior_entry: false,
    allows_existing_works: false,
    materials: ["材料 A"],
    note,
  }
}

///|
/// 测试用作品夹具。WorkKind 构造子不对黑盒测试开放，从已有作品借 kind。
fn fixture_work(
  name : String,
  first_public_date : String,
  submitted_to : Array[String],
  materials_ready : Array[String],
) -> @sai-bu-moonbit.Work {
  let base = @sai-bu-moonbit.all_works()[0]
  {
    name,
    kind: base.kind,
    oneliner: "测试用作品",
    first_public_date,
    submitted_to,
    materials_ready,
    note: "",
  }
}

///|
test "sha256 of empty string" {
  assert_eq(
    @sai-bu-moonbit.sha256_hex(""),
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
  )
}

///|
test "sha256 of abc" {
  assert_eq(
    @sai-bu-moonbit.sha256_hex("abc"),
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  )
}

///|
/// 56 字节输入：填充恰好跨一个块边界（56 + 1 + 8 = 65 > 64）。
test "sha256 of 56-byte input" {
  assert_eq(
    @sai-bu-moonbit.sha256_hex(
      "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq",
    ),
    "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
  )
}

///|
test "sha256 of quick brown fox" {
  assert_eq(
    @sai-bu-moonbit.sha256_hex("The quick brown fox jumps over the lazy dog"),
    "d7a8fbb307d7809469ca9abcb0082e4f8d5651e46d3cdb762d02d0bf37c9e592",
  )
}

///|
test "sha256 of 64-byte input" {
  assert_eq(
    @sai-bu-moonbit.sha256_hex("a".repeat(64)),
    "ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb",
  )
}

///|
/// 55 字节：填充后恰好一个块。
test "sha256 of 55-byte input" {
  assert_eq(
    @sai-bu-moonbit.sha256_hex("a".repeat(55)),
    "9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318",
  )
}

///|
test "sha256 of 56-byte a input" {
  assert_eq(
    @sai-bu-moonbit.sha256_hex("a".repeat(56)),
    "b35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a",
  )
}

///|
/// 119 字节：跨两个块。
test "sha256 of 119-byte input" {
  assert_eq(
    @sai-bu-moonbit.sha256_hex("a".repeat(119)),
    "31eba51c313a5c08226adf18d4a359cfdfd8d2e816b13f4af952f7ea6584dcfb",
  )
}

///|
test "sha256 output is 64 hex chars and deterministic" {
  let h1 = @sai-bu-moonbit.sha256_hex("赛簿")
  let h2 = @sai-bu-moonbit.sha256_hex("赛簿")
  assert_eq(h1.length(), 64)
  assert_eq(h1, h2)
}

///|
test "sha256 differs for different inputs" {
  assert_true(
    @sai-bu-moonbit.sha256_hex("a") != @sai-bu-moonbit.sha256_hex("b"),
  )
}

///|
test "date_to_days vectors" {
  assert_eq(@sai-bu-moonbit.date_to_days("1970-01-01"), 0)
  assert_eq(@sai-bu-moonbit.date_to_days("2000-01-01"), 10957)
  assert_eq(@sai-bu-moonbit.date_to_days("2026-11-13"), 20770)
  assert_eq(@sai-bu-moonbit.date_to_days("2026-11-15"), 20772)
}

///|
test "date_to_days rejects invalid dates" {
  assert_eq(@sai-bu-moonbit.date_to_days("2026-13-01"), -1)
  assert_eq(@sai-bu-moonbit.date_to_days(""), -1)
  assert_eq(@sai-bu-moonbit.date_to_days("2026/12/01"), -1)
}

///|
test "civil_from_days vectors" {
  assert_eq(@sai-bu-moonbit.civil_from_days(0), (1970, 1, 1))
  assert_eq(@sai-bu-moonbit.civil_from_days(10957), (2000, 1, 1))
  assert_eq(@sai-bu-moonbit.civil_from_days(20772), (2026, 11, 15))
}

///|
test "date round-trip" {
  let days = @sai-bu-moonbit.date_to_days("2027-01-28")
  assert_eq(@sai-bu-moonbit.civil_from_days(days), (2027, 1, 28))
  let days2 = @sai-bu-moonbit.date_to_days("2026-02-28")
  assert_eq(@sai-bu-moonbit.civil_from_days(days2), (2026, 2, 28))
}

///|
test "row verdict flags bad verified_at" {
  let today = @sai-bu-moonbit.date_to_days("2026-11-15")
  let c = fixture_competition(
    "测试比赛", "2026-12-01", "2026-12-01", "不是日期", "¥0", "",
  )
  let v = @sai-bu-moonbit.row_verdict(c, today)
  assert_true(!v.verified)
  assert_true(v.reason.contains("核验日期格式不对"))
}

///|
/// 核验过期边界：距今 30 天不算过期（STALE_DAYS = 30，超过才过期）。
test "row verdict fresh at exactly 30 days" {
  let today = @sai-bu-moonbit.date_to_days("2026-11-15")
  let c = fixture_competition(
    "测试比赛", "2026-12-01", "2026-12-01", "2026-10-16", "¥0", "",
  )
  let v = @sai-bu-moonbit.row_verdict(c, today)
  assert_true(v.verified)
}

///|
test "row verdict stale at 31 days" {
  let today = @sai-bu-moonbit.date_to_days("2026-11-15")
  let c = fixture_competition(
    "测试比赛", "2026-12-01", "2026-12-01", "2026-10-15", "¥0", "",
  )
  let v = @sai-bu-moonbit.row_verdict(c, today)
  assert_true(!v.verified)
  assert_true(v.reason.contains("核验过期"))
}

///|
test "row verdict flags unverified marker in note" {
  let today = @sai-bu-moonbit.date_to_days("2026-11-15")
  let c = fixture_competition(
    "测试比赛", "2026-12-01", "2026-12-01", "2026-11-13", "¥0", "奖金未核实",
  )
  let v = @sai-bu-moonbit.row_verdict(c, today)
  assert_true(!v.verified)
  assert_true(v.reason.contains("未核实"))
}

///|
test "row verdict flags unverified marker in deadline display" {
  let today = @sai-bu-moonbit.date_to_days("2026-11-15")
  let c = fixture_competition(
    "测试比赛", "2026-12-01（待核对）", "2026-12-01", "2026-11-13", "¥0",
    "",
  )
  let v = @sai-bu-moonbit.row_verdict(c, today)
  assert_true(!v.verified)
}

///|
test "row verdict flags past deadline" {
  let today = @sai-bu-moonbit.date_to_days("2026-11-15")
  let c = fixture_competition(
    "测试比赛", "2026-11-01", "2026-11-01", "2026-11-13", "¥0", "",
  )
  let v = @sai-bu-moonbit.row_verdict(c, today)
  assert_true(!v.verified)
  assert_true(v.reason.contains("已过截止"))
}

///|
test "manifest hash is deterministic and 64 chars" {
  let comps = @sai-bu-moonbit.all_competitions()
  let works = @sai-bu-moonbit.all_works()
  let h1 = @sai-bu-moonbit.sha256_hex(
    @sai-bu-moonbit.manifest_canonical(comps, works),
  )
  let h2 = @sai-bu-moonbit.sha256_hex(
    @sai-bu-moonbit.manifest_canonical(comps, works),
  )
  assert_eq(h1.length(), 64)
  assert_eq(h1, h2)
}

///|
test "manifest hash changes when data changes" {
  let c1 = fixture_competition(
    "比赛 A", "2026-12-01", "2026-12-01", "2026-11-13", "¥0", "",
  )
  let c2 = fixture_competition(
    "比赛 B", "2026-12-02", "2026-12-02", "2026-11-13", "¥0", "",
  )
  let c2_changed = fixture_competition(
    "比赛 B", "2026-12-02", "2026-12-02", "2026-11-13", "¥999", "",
  )
  let w = fixture_work("作品 A", "2026-11-01", [], [])
  let h1 = @sai-bu-moonbit.sha256_hex(
    @sai-bu-moonbit.manifest_canonical([c1, c2], [w]),
  )
  let h2 = @sai-bu-moonbit.sha256_hex(
    @sai-bu-moonbit.manifest_canonical([c1, c2_changed], [w]),
  )
  assert_true(h1 != h2)
}

///|
/// 2026-11-15 00:00 UTC = 20772 天 × 86400000 毫秒。
/// 真实数据在这一天的预期：validate 0 个问题；19 行中 11 行已核实；
/// 当前台账有 84 个投稿包、2 个可提交、4 个 P0。
test "preflight on real data at 2026-11-23" {
  let report = @sai-bu-moonbit.preflight(
    @sai-bu-moonbit.all_competitions(),
    @sai-bu-moonbit.all_works(),
    1795392000000UL,
  )
  assert_eq(report.today, "2026-11-23")
  assert_eq(report.validate_issues.length(), 0)
  assert_eq(report.rows.length(), 21)
  let mut verified_rows = 0
  for i in 0..<report.rows.length() {
    if report.rows[i].verified {
      verified_rows = verified_rows + 1
    }
  }
  assert_eq(verified_rows, 13)
  assert_eq(report.packs.length(), 84)
  assert_eq(report.certifiable_count, 0)
  assert_eq(report.blocked_count, 4)
  assert_eq(report.collisions.length(), 3)
  assert_eq(report.manifest_hash.length(), 64)
}

///|
test "preflight reports validate issues" {
  let bad = fixture_competition(
    "测试比赛", "2026-12-01", "2026-13-40", "2026-11-13", "¥0", "",
  )
  let report = @sai-bu-moonbit.preflight(
    [bad],
    @sai-bu-moonbit.all_works(),
    1794700800000UL,
  )
  assert_eq(report.validate_issues.length(), 1)
}

///|
test "certify dawn to moda is blocked with P0 and gaps" {
  match @sai-bu-moonbit.work_by_name("第零次黎明") {
    Some(dawn) =>
      match
        @sai-bu-moonbit.competition_by_name(
          "魔搭 AI+∞ 第三期「AI 造游戏」",
        ) {
        Some(moda) => {
          let conflicts = @sai-bu-moonbit.detect_conflicts(
            dawn,
            @sai-bu-moonbit.all_competitions(),
          )
          let row = @sai-bu-moonbit.row_verdict(
            moda,
            @sai-bu-moonbit.date_to_days("2026-11-15"),
          )
          let v = @sai-bu-moonbit.certify_pack(dawn, moda, conflicts, row)
          assert_true(!v.certifiable)
          assert_true(v.blocked)
          assert_eq(v.reasons.length(), 2)
          assert_true(v.reasons[0].contains("P0 冲突"))
          assert_true(v.reasons[1].contains("材料缺口 3 项"))
        }
        None => assert_true(false)
      }
    None => assert_true(false)
  }
}

///|
test "real emerge submissions cannot be certified twice" {
  let comps = @sai-bu-moonbit.all_competitions()
  match @sai-bu-moonbit.competition_by_name("支付宝智能体涌现奖") {
    Some(emerge) => {
      let row = @sai-bu-moonbit.row_verdict(
        emerge,
        @sai-bu-moonbit.date_to_days("2026-11-20"),
      )
      assert_true(row.verified)
      for name in ["小店日结", "诉求整理台"] {
        match @sai-bu-moonbit.work_by_name(name) {
          Some(w) => {
            let conflicts = @sai-bu-moonbit.detect_conflicts(w, comps)
            let v = @sai-bu-moonbit.certify_pack(w, emerge, conflicts, row)
            assert_false(v.certifiable)
            assert_false(v.blocked)
            assert_eq(v.reasons, ["台账已登记投稿，不重复提交"])
            let fresh = { ..w, submitted_to: [], }
            assert_true(
              @sai-bu-moonbit.certify_pack(fresh, emerge, [], row).certifiable,
            )
          }
          None => assert_true(false)
        }
      }
    }
    None => assert_true(false)
  }
}

///|
test "certification refuses unknown release date even with all materials" {
  let base = @sai-bu-moonbit.all_competitions().filter(c => {
      c.requires_first_publish
    })[0]
  let comp = { ..base, name: "独立测试赛", note: "", }
  let work = fixture_work("新作品", "", [], comp.materials)
  let row = @sai-bu-moonbit.row_verdict(
    comp,
    @sai-bu-moonbit.date_to_days("2026-11-18"),
  )
  let conflicts = @sai-bu-moonbit.detect_conflicts(work, [comp])
  let pending = @sai-bu-moonbit.certify_pack(work, comp, conflicts, row)
  assert_false(pending.certifiable)
  assert_false(pending.blocked)
  assert_true(pending.reasons[0].contains("尚未登记首次公开日期"))
  let bad = { ..comp, publish_start: "2026-12-02", }
  let issues = @sai-bu-moonbit.validate_data([bad], [work])
  assert_eq(issues.length(), 1)
  assert_true(issues[0].contains("首次公开窗口无效"))
  let released = {
    ..work,
    first_public_date: "2026-11-18",
    submitted_to: [comp.name],
  }
  let checked = @sai-bu-moonbit.detect_conflicts(released, [comp])
  assert_eq(checked.length(), 0)
  assert_false(
    @sai-bu-moonbit.certify_pack(released, comp, checked, row).certifiable,
  )
  let first_attempt = { ..released, submitted_to: [], }
  assert_true(
    @sai-bu-moonbit.certify_pack(first_attempt, comp, checked, row).certifiable,
  )
}

///|
test "in-window tool with a complete pack cannot enter a game-only target" {
  let comp = @sai-bu-moonbit.all_competitions().filter(c => {
      c.requires_first_publish
    })[0]
  let verified = { ..comp, note: "", }
  let tool = @sai-bu-moonbit.all_works().filter(w => w.name == "验价尺")[0]
  let complete = { ..tool, materials_ready: comp.materials, submitted_to: [], }
  let row = @sai-bu-moonbit.row_verdict(
    verified,
    @sai-bu-moonbit.date_to_days("2026-11-18"),
  )
  let conflicts = @sai-bu-moonbit.detect_conflicts(complete, [verified])
  assert_eq(conflicts.length(), 0)
  let pack = @sai-bu-moonbit.generate_pack(complete, verified, conflicts)
  let verdict = @sai-bu-moonbit.certify_pack(complete, verified, conflicts, row)
  assert_false(verdict.certifiable)
  assert_true(pack.note.contains("仅接收游戏作品"))
  assert_true(verdict.reasons[0].contains("仅接收游戏作品"))
}

///|
test "prior entry requires scope evidence before certifying a complete pack" {
  let comp = {
    ..fixture_competition(
      "测试原创条款赛", "2099-12-01", "2099-12-01", "2026-11-15", "¥0", "",
    ),
    requires_no_prior_entry: true,
  }
  for
    (entry, expected) in [
      ("未知赛", "P1"),
      ("第十九届全国大学生软件创新大赛", "P0"),
      ("itch.io 游戏上架", "通过"),
      (comp.name, "通过"),
    ] {
    let work = fixture_work("测试作品", "", [entry], comp.materials)
    let conflicts = @sai-bu-moonbit.detect_conflicts(work, [comp])
    let trace = @sai-bu-moonbit.trace_no_prior_entry(work, comp)
    assert_eq(trace.level, expected)
    assert_eq(conflicts.length(), if expected == "通过" { 0 } else { 1 })
    let row = @sai-bu-moonbit.row_verdict(comp, 20772)
    let pack = @sai-bu-moonbit.certify_pack(work, comp, conflicts, row)
    assert_eq(pack.certifiable, expected == "通过" && entry != comp.name)
    assert_eq(pack.blocked, expected == "P0")
  }
}

///|
test "preflight comparison refuses duplicated work and contest decisions" {
  let ledger = @sai-bu-moonbit.recorded_ledger_at("2026-11-20")
  let today = @sai-bu-moonbit.date_to_days("2026-11-20").to_uint64() *
    86400000UL
  let honest = @sai-bu-moonbit.preflight(
    ledger.competitions,
    ledger.works,
    today,
  )
  let ambiguous = @sai-bu-moonbit.preflight(
    ledger.competitions,
    ledger.works,
    today,
  )
  ambiguous.packs.push(ambiguous.packs[0])
  for (before, after) in [(honest, ambiguous), (ambiguous, honest)] {
    assert_true(
      try {
        ignore(@sai-bu-moonbit.compare_preflight_reports(before, after))
        false
      } catch {
        @sai-bu-moonbit.InvalidReport(message) =>
          message.contains("duplicate pack")
      },
    )
  }
}

///|
test "live preflight closes the real Qoder row at its Beijing deadline" {
  let target = @sai-bu-moonbit.competition_by_name("Qoder").unwrap()
  assert_true(target.deadline.contains("18:00"))
  let work = {
    ..@sai-bu-moonbit.all_works()[0],
    submitted_to: [],
    materials_ready: target.materials.copy(),
  }
  let midnight_utc = @sai-bu-moonbit.date_to_days("2026-11-30").to_uint64() *
    86400000UL
  let cutoff = midnight_utc + 36000000UL
  let before = @sai-bu-moonbit.preflight([target], [work], cutoff - 60000UL)
  assert_true(before.packs[0].certifiable)
  for now in [cutoff, cutoff + 3600000UL] {
    let report = @sai-bu-moonbit.preflight([target], [work], now)
    assert_false(report.packs[0].certifiable)
    assert_eq(report.rows[0].reason, "已过截止：2026-11-30 18:00")
    assert_false(@sai-bu-moonbit.row_verdict_at(target, now).verified)
  }
  let history = @sai-bu-moonbit.preflight(
    [target],
    [work],
    cutoff,
    date_only=true,
  )
  assert_true(history.packs[0].certifiable)

  let midnight = midnight_utc - 28800000UL
  let starts_day = { ..target, deadline: "2026-11-30 零点", }
  assert_true(
    @sai-bu-moonbit.row_verdict_at(starts_day, midnight - 1UL).verified,
  )
  assert_false(@sai-bu-moonbit.row_verdict_at(starts_day, midnight).verified)
  let ends_day = { ..target, deadline: "2026-11-30 24:00（报名）", }
  let next_midnight = midnight + 86400000UL
  assert_true(
    @sai-bu-moonbit.row_verdict_at(ends_day, next_midnight - 1UL).verified,
  )
  assert_false(@sai-bu-moonbit.row_verdict_at(ends_day, next_midnight).verified)
}

///|
test "duplicate aliases block every conflicting copy while preserving independent targets" {
  let target = @sai-bu-moonbit.competition_by_name("Qoder").unwrap()
  let conflicting = { ..target, name: "Qoder", required_work_kind: "tool", }
  let unrelated = { ..target, name: "独立赛事", }
  let work = {
    ..@sai-bu-moonbit.all_works()[0],
    submitted_to: [],
    materials_ready: target.materials.copy(),
  }
  let day = @sai-bu-moonbit.date_to_days("2026-11-29").to_uint64() * 86400000UL
  for
    targets in [
      [target, conflicting, unrelated],
      [conflicting, target, unrelated],
    ] {
    let report = @sai-bu-moonbit.preflight(targets, [work], day)
    assert_eq(report.validate_issues.length(), 1)
    assert_true(report.validate_issues[0].contains("名字重复"))
    assert_eq(report.packs.map(pack => pack.certifiable), [false, false, true])
    assert_eq(report.certifiable_count, 1)
  }
}
