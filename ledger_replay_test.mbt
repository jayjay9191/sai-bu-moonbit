///|
test "ledger replay admits late discoveries, scheduled rules and corrections by date" {
  let initial = @sai-bu-moonbit.recorded_ledger_at("2026-11-20")
  let anchor = initial.checkpoint
  let work = "验价尺"
  let target = "MoonBit 黑客松"
  let rule = initial.competitions[0]
  let modified = {
    ..rule,
    requires_no_prior_entry: !rule.requires_no_prior_entry,
  }
  let observations : Array[@sai-bu-moonbit.LedgerObservation] = [
    {
      known_on: "2026-11-25",
      effective_on: None,
      source: "test correction",
      change: CorrectSubmission(work, target),
    },
    {
      known_on: "2026-11-23",
      effective_on: Some("2026-11-19"),
      source: "test late discovery",
      change: RecordSubmission(work, target),
    },
    {
      known_on: "2026-11-21",
      effective_on: Some("2026-11-24"),
      source: "test scheduled rule",
      change: UpdateRule(modified),
    },
  ]
  let before = @sai-bu-moonbit.replay_ledger(
    [anchor],
    observations,
    "2026-11-22",
  )
  let known = @sai-bu-moonbit.replay_ledger(
    [anchor],
    observations,
    "2026-11-23",
  )
  let effective = @sai-bu-moonbit.replay_ledger(
    [anchor],
    observations,
    "2026-11-24",
  )
  let corrected = @sai-bu-moonbit.replay_ledger(
    [anchor],
    observations,
    "2026-11-25",
  )
  let i = initial.works.search_by(row => row.name == work).unwrap()
  assert_true(before.works[i].submitted_to.is_empty())
  assert_eq(known.works[i].submitted_to, [target])
  assert_eq(
    known.competitions[0].requires_no_prior_entry,
    rule.requires_no_prior_entry,
  )
  assert_eq(
    effective.competitions[0].requires_no_prior_entry,
    modified.requires_no_prior_entry,
  )
  assert_true(corrected.works[i].submitted_to.is_empty())
  assert_eq(corrected.applied.map(entry => entry.known_on), [
    "2026-11-21", "2026-11-23", "2026-11-25",
  ])
  assert_true(anchor.works[i].submitted_to.is_empty())
}

///|
test "same-day evidence preserves record and correction order at the exact cutoff" {
  let anchor = @sai-bu-moonbit.recorded_ledger_at("2026-11-20").checkpoint
  let work = "验价尺"
  let target = "MoonBit 黑客松"
  let row = anchor.works.search_by(item => item.name == work).unwrap()
  let record : @sai-bu-moonbit.LedgerObservation = {
    known_on: "2026-11-23",
    effective_on: Some("2026-11-20"),
    source: "test record",
    change: RecordSubmission(work, target),
  }
  let correction : @sai-bu-moonbit.LedgerObservation = {
    ..record,
    source: "test correction",
    change: CorrectSubmission(work, target),
  }
  let early = @sai-bu-moonbit.replay_ledger_as_of(
    [anchor],
    [record, correction],
    "2026-11-20",
    "2026-11-22",
  )
  let repaired = @sai-bu-moonbit.replay_ledger_as_of(
    [anchor],
    [record, correction],
    "2026-11-20",
    "2026-11-23",
  )
  let reintroduced = @sai-bu-moonbit.replay_ledger_as_of(
    [anchor],
    [correction, record],
    "2026-11-20",
    "2026-11-23",
  )
  assert_true(early.applied.is_empty())
  assert_eq(early.works[row].submitted_to, anchor.works[row].submitted_to)
  assert_eq(repaired.works[row].submitted_to, anchor.works[row].submitted_to)
  assert_eq(reintroduced.works[row].submitted_to, [target])
  assert_eq(repaired.applied.map(event => event.source), [
    "test record", "test correction",
  ])
  assert_eq(reintroduced.applied.map(event => event.source), [
    "test correction", "test record",
  ])
}

///|
test "two-date replay includes only retroactive evidence with a known effective date" {
  let anchor = @sai-bu-moonbit.recorded_ledger_at("2026-11-20").checkpoint
  let later = @sai-bu-moonbit.recorded_ledger_at("2026-11-23").checkpoint
  let work = "验价尺"
  let known : @sai-bu-moonbit.LedgerObservation = {
    known_on: "2026-11-23",
    effective_on: Some("2026-11-19"),
    source: "synthetic dated evidence",
    change: RecordSubmission(work, "MoonBit 黑客松"),
  }
  let unknown = {
    ..known,
    effective_on: None,
    change: RecordSubmission(work, "Qoder 高校创造力大赛"),
  }
  let future = {
    ..known,
    effective_on: Some("2026-11-22"),
    change: RecordSubmission(work, "Qoder 高校创造力大赛"),
  }
  let i = anchor.works.search_by(row => row.name == work).unwrap()
  let old = @sai-bu-moonbit.replay_ledger(
    [anchor, later],
    [known, unknown, future],
    "2026-11-20",
  )
  let revised = @sai-bu-moonbit.replay_ledger_as_of(
    [anchor, later],
    [known, unknown, future],
    "2026-11-20",
    "2026-11-23",
  )
  assert_eq(revised.checkpoint.known_on, "2026-11-20")
  assert_true(old.works[i].submitted_to.is_empty())
  assert_eq(revised.works[i].submitted_to, ["MoonBit 黑客松"])
  assert_eq(revised.applied.length(), 1)
  let bad_cutoff = try {
    ignore(
      @sai-bu-moonbit.replay_ledger_as_of(
        [anchor],
        [],
        "2026-11-20",
        "2026-11-19",
      ),
    )
    false
  } catch {
    @sai-bu-moonbit.InvalidLedgerEvidence(_) => true
    _ => false
  }
  assert_true(bad_cutoff)
}

///|
test "late historical amendments cannot override a newer effective rule" {
  let anchor = @sai-bu-moonbit.recorded_ledger_at("2026-11-20").checkpoint
  let rule = anchor.competitions[0]
  let scheduled : @sai-bu-moonbit.LedgerObservation = {
    known_on: "2026-11-21",
    effective_on: Some("2026-11-24"),
    source: "synthetic scheduled amendment",
    change: UpdateRule({ ..rule, requires_no_prior_entry: true, }),
  }
  let historical : @sai-bu-moonbit.LedgerObservation = {
    known_on: "2026-11-25",
    effective_on: Some("2026-11-22"),
    source: "synthetic late record of historical amendment",
    change: UpdateRule({ ..rule, requires_no_prior_entry: false, }),
  }
  let correction = {
    ..historical,
    known_on: "2026-11-26",
    effective_on: scheduled.effective_on,
    source: "synthetic correction for the same effective date",
  }
  let events = [historical, correction, scheduled]
  let work = {
    ..anchor.works[0],
    submitted_to: ["第十九届全国大学生软件创新大赛"],
  }
  for
    scenario in [
      ("2026-11-23", "2026-11-25", false),
      ("2026-11-24", "2026-11-25", true),
      ("2026-11-24", "2026-11-26", false),
    ] {
    let (audit_day, cutoff, expected) = scenario
    let actual = @sai-bu-moonbit.replay_ledger_as_of(
      [anchor],
      events,
      audit_day,
      cutoff,
    )
    assert_eq(actual.competitions[0].requires_no_prior_entry, expected)
    let conflicts = @sai-bu-moonbit.detect_conflicts(work, [
      actual.competitions[0],
    ])
    let blocks = conflicts
      .iter()
      .any(item => item.level == "P0" && item.message.contains("原创条款"))
    assert_eq(blocks, expected)
    if expected {
      assert_eq(actual.applied.map(entry => entry.source), [scheduled.source])
    }
  }

  let competitions = anchor.competitions.copy()
  competitions[0] = { ..rule, requires_no_prior_entry: true, }
  let saved = { ..anchor, known_on: "2026-11-25", competitions, }
  let retro = { ..historical, known_on: "2026-11-26", }
  let replayed = @sai-bu-moonbit.replay_ledger_as_of(
    [anchor, saved],
    [scheduled, retro],
    "2026-11-25",
    "2026-11-26",
  )
  assert_eq(replayed.checkpoint.known_on, "2026-11-25")
  assert_true(replayed.competitions[0].requires_no_prior_entry)
  assert_true(replayed.applied.is_empty())
}

///|
test "historical preflight comparison includes added pairs and the late P0" {
  let baseline = @sai-bu-moonbit.recorded_ledger_at("2026-11-20")
  let next = @sai-bu-moonbit.recorded_ledger_at("2026-11-23")
  let before = @sai-bu-moonbit.preflight(
    baseline.competitions,
    baseline.works,
    @sai-bu-moonbit.date_to_days("2026-11-20").to_uint64() * 86400000UL,
  )
  let after = @sai-bu-moonbit.preflight(
    next.competitions,
    next.works,
    @sai-bu-moonbit.date_to_days("2026-11-23").to_uint64() * 86400000UL,
  )
  let result = @sai-bu-moonbit.compare_preflight_reports(before, after)
  let i = result.changes
    .search_by(row => {
      row.work == "验价尺" && row.competition.contains("魔搭")
    })
    .unwrap()
  let entry = result.changes[i]
  assert_true(!entry.before.unwrap().blocked)
  assert_true(entry.after.unwrap().blocked)
  assert_eq(result.after_manifest, after.manifest_hash)
  assert_true(
    @sai-bu-moonbit.compare_preflight_reports(before, before).changes.is_empty(),
  )
  let early = @sai-bu-moonbit.recorded_ledger_at("2026-11-15")
  let early_report = @sai-bu-moonbit.preflight(
    early.competitions,
    early.works,
    @sai-bu-moonbit.date_to_days("2026-11-15").to_uint64() * 86400000UL,
  )
  let additions = @sai-bu-moonbit.compare_preflight_reports(
    early_report, before,
  )
  let removals = @sai-bu-moonbit.compare_preflight_reports(before, early_report)
  assert_true(
    additions.changes
    .iter()
    .any(row => row.before is None && row.after is Some(_)),
  )
  assert_true(
    removals.changes
    .iter()
    .any(row => row.after is None && row.before is Some(_)),
  )
  let prior_count = entry.before.unwrap().reasons.length()
  let next_count = entry.after.unwrap().reasons.length()
  for row in before.packs {
    if row.work == entry.work && row.competition == entry.competition {
      row.reasons.push("external edit to before")
    }
  }
  for row in after.packs {
    if row.work == entry.work && row.competition == entry.competition {
      row.reasons.push("external edit to after")
    }
  }
  assert_eq(entry.before.unwrap().reasons.length(), prior_count)
  assert_eq(entry.after.unwrap().reasons.length(), next_count)
}

///|
test "preflight comparison refuses to certify invalid source data" {
  let ledger = @sai-bu-moonbit.recorded_ledger_at("2026-11-20")
  let now = @sai-bu-moonbit.date_to_days("2026-11-20").to_uint64() * 86400000UL
  let valid = @sai-bu-moonbit.preflight(ledger.competitions, ledger.works, now)
  let duplicate = ledger.works.copy()
  duplicate.push(duplicate[0])
  let invalid = @sai-bu-moonbit.preflight(ledger.competitions, duplicate, now)
  assert_true(!invalid.validate_issues.is_empty())
  assert_true(
    try {
      ignore(@sai-bu-moonbit.compare_preflight_reports(valid, invalid))
      false
    } catch {
      @sai-bu-moonbit.InvalidReport(message) => message.contains("2026-11-20")
    },
  )
}

///|
test "historical contest aliases are preserved on record and removed on correction" {
  let anchor = @sai-bu-moonbit.recorded_ledger_at("2026-11-20").checkpoint
  let work = "第零次黎明"
  let index = anchor.works.search_by(row => row.name == work).unwrap()
  assert_eq(anchor.works[index].submitted_to, ["Qoder", "AI PLAY"])
  let duplicate : @sai-bu-moonbit.LedgerObservation = {
    known_on: "2026-11-21",
    effective_on: None,
    source: "test matching long name with archived short name",
    change: RecordSubmission(work, "Qoder 高校创造力大赛"),
  }
  let correction = {
    ..duplicate,
    known_on: "2026-11-22",
    source: "test removing archived short name using its canonical target",
    change: CorrectSubmission(work, "Qoder 高校创造力大赛"),
  }
  let recorded = @sai-bu-moonbit.replay_ledger(
    [anchor],
    [duplicate],
    "2026-11-21",
  )
  let corrected = @sai-bu-moonbit.replay_ledger(
    [anchor],
    [duplicate, correction],
    "2026-11-22",
  )
  assert_eq(recorded.works[index].submitted_to, ["Qoder", "AI PLAY"])
  assert_eq(corrected.works[index].submitted_to, ["AI PLAY"])
  assert_eq(anchor.works[index].submitted_to, ["Qoder", "AI PLAY"])
}

///|
test "rule replay resolves a known alias without duplicating its official target" {
  let anchor = @sai-bu-moonbit.recorded_ledger_at("2026-11-20").checkpoint
  let index = anchor.competitions
    .search_by(row => row.name == "Qoder 高校创造力大赛")
    .unwrap()
  let target = anchor.competitions[index]
  let updated = { ..target, name: "Qoder", materials: ["alias update"], }
  let event : @sai-bu-moonbit.LedgerObservation = {
    known_on: "2026-11-21",
    effective_on: None,
    source: "Alias example using an archived target",
    change: UpdateRule(updated),
  }
  let old = {
    ..event,
    known_on: "2026-11-22",
    effective_on: Some("2026-11-20"),
    change: UpdateRule({ ..target, materials: ["superseded"], }),
  }
  let replayed = @sai-bu-moonbit.replay_ledger(
    [anchor],
    [old, event],
    "2026-11-22",
  )
  assert_eq(replayed.competitions.length(), anchor.competitions.length())
  assert_eq(replayed.competitions[index].name, target.name)
  assert_eq(replayed.competitions[index].materials, ["alias update"])
  assert_eq(replayed.applied.length(), 1)
  assert_true(
    replayed.applied[0].change is UpdateRule(rule) && rule.name == "Qoder",
  )
  let duplicate = { ..anchor, competitions: anchor.competitions + [updated], }
  assert_true(
    try {
      ignore(@sai-bu-moonbit.replay_ledger([duplicate], [], "2026-11-21"))
      false
    } catch {
      @sai-bu-moonbit.InvalidLedgerEvidence(message) =>
        message.contains("unique target")
      _ => false
    },
  )
}

///|
test "aliased rule versions agree with independent effective and receipt date selection" {
  let anchor = @sai-bu-moonbit.recorded_ledger_at("2026-11-20").checkpoint
  let index = anchor.competitions
    .search_by(row => row.name == "Qoder 高校创造力大赛")
    .unwrap()
  let target = anchor.competitions[index]
  let specs = [
    ("2026-11-24", Some("2026-11-22"), "Qoder"),
    ("2026-11-21", Some("2026-11-24"), target.name),
    ("2026-11-22", None, "Qoder"),
    ("2026-11-23", Some("2026-11-19"), target.name),
    ("2026-11-24", Some("2026-11-22"), target.name),
    ("2026-11-26", Some("2026-11-24"), "Qoder"),
  ]
  let records : Array[@sai-bu-moonbit.LedgerObservation] = Array::makei(
    specs.length(),
    i => {
      let (known_on, effective_on, name) = specs[i]
      let marker = "revision " + i.to_string()
      {
        known_on,
        effective_on,
        source: marker,
        change: UpdateRule({ ..target, name, note: marker, }),
      }
    },
  )
  let days = [
    "2026-11-20", "2026-11-21", "2026-11-22", "2026-11-23", "2026-11-24", "2026-11-25",
    "2026-11-26", "2026-11-27",
  ]
  for day in days {
    for cutoff in days {
      if cutoff < day {
        continue
      }
      let mut rank = ("", "", -1)
      for i, (known, effective, _) in specs {
        let effective = effective.unwrap_or(known)
        let candidate = (effective, known, i)
        if known <= cutoff && effective <= day && candidate > rank {
          rank = candidate
        }
      }
      let expected = if rank.2 < 0 {
        target.note
      } else {
        records[rank.2].source
      }
      let projected = @sai-bu-moonbit.replay_ledger_as_of(
        [anchor],
        records,
        day,
        cutoff,
      )
      assert_eq(projected.competitions.length(), anchor.competitions.length())
      assert_eq(
        (projected.competitions[index].name, projected.competitions[index].note),
        (target.name, expected),
      )
    }
  }
}

///|
test "a ledger replay does not lend its historical evidence arrays" {
  let anchor = @sai-bu-moonbit.recorded_ledger_at("2026-11-20").checkpoint
  let rule = { ..anchor.competitions[0], materials: ["new rule materials"], }
  let event : @sai-bu-moonbit.LedgerObservation = {
    known_on: "2026-11-21",
    effective_on: None,
    source: "test rule snapshot",
    change: UpdateRule(rule),
  }
  let result = @sai-bu-moonbit.replay_ledger([anchor], [event], "2026-11-21")
  let canonical = @sai-bu-moonbit.manifest_canonical(
    result.competitions,
    result.works,
  )
  let original_work_materials = anchor.works[0].materials_ready.copy()
  let original_rule_materials = anchor.competitions[0].materials.copy()
  anchor.works[0].materials_ready.push("edited input work")
  anchor.works[0].submitted_to.push("edited input history")
  anchor.competitions[1].materials.push("edited input target")
  anchor.competitions[0].materials.push("edited input checkpoint")
  rule.materials.push("edited input update")
  assert_eq(result.checkpoint.works[0].materials_ready, original_work_materials)
  assert_eq(
    result.checkpoint.competitions[0].materials,
    original_rule_materials,
  )
  assert_eq(
    @sai-bu-moonbit.manifest_canonical(result.competitions, result.works),
    canonical,
  )
  result.checkpoint.works[0].materials_ready.push("edited snapshot work")
  result.checkpoint.competitions[1].materials.push("edited snapshot target")
  guard result.applied[0].change is UpdateRule(applied) else {
    fail("expected an incorporated rule")
  }
  assert_eq(applied.materials, ["new rule materials"])
  applied.materials.push("edited result evidence")
  assert_eq(rule.materials, ["new rule materials", "edited input update"])
  assert_eq(
    @sai-bu-moonbit.manifest_canonical(result.competitions, result.works),
    canonical,
  )
}

///|
test "ledger replay rejects ambiguous checkpoint identities" {
  let anchor = @sai-bu-moonbit.recorded_ledger_at("2026-11-20").checkpoint
  let work = anchor.works[0]
  let target = anchor.competitions[0]
  let invalid = [
    { ..anchor, works: [work, { ..work, materials_ready: [], }], },
    { ..anchor, competitions: [target, { ..target, materials: [], }], },
    { ..anchor, works: [{ ..work, name: " ", }], },
    { ..anchor, competitions: [{ ..target, name: "", }], },
  ]
  for checkpoint in invalid {
    let result = Ok(
      @sai-bu-moonbit.replay_ledger([checkpoint], [], "2026-11-20"),
    ) catch {
      e => Err(e)
    }
    assert_true(result is Err(InvalidLedgerEvidence(_)))
  }
}

///|
test "new target identity is reused by a later effective rule" {
  let anchor = @sai-bu-moonbit.recorded_ledger_at("2026-11-20").checkpoint
  let target = {
    ..anchor.competitions[0],
    name: "新目标",
    materials: ["草稿"],
  }
  let initial : @sai-bu-moonbit.LedgerObservation = {
    known_on: "2026-11-21",
    effective_on: None,
    source: "initial rule",
    change: UpdateRule(target),
  }
  let revision = {
    ..initial,
    known_on: "2026-11-22",
    source: "revised rule",
    change: UpdateRule({ ..target, materials: ["发布链接"], }),
  }
  let replayed = @sai-bu-moonbit.replay_ledger(
    [anchor],
    [revision, initial],
    "2026-11-22",
  )
  assert_eq(replayed.competitions.length(), anchor.competitions.length() + 1)
  assert_eq(replayed.competitions[anchor.competitions.length()].materials, [
    "发布链接",
  ])
}
