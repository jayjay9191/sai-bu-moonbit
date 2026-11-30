///|
fn replay_anchor() -> LedgerCheckpoint {
  {
    known_on: "2026-11-20",
    source: "synthetic archived original",
    competitions: [rfc_row("Alpha"), rfc_row("Beta")],
    works: [{ ..order_work(), name: "Example", }],
  }
}

///|
fn rule_event(
  change : LedgerChange,
  recorded~ : String = "2026-11-22",
  effective~ : String? = None,
) -> LedgerObservation {
  {
    known_on: recorded,
    effective_on: effective,
    source: "synthetic recorded bulletin",
    change,
  }
}

///|
fn replay_issue(
  anchors : Array[LedgerCheckpoint],
  events : Array[LedgerObservation],
  audit : String,
  cutoff : String,
) -> String {
  try {
    ignore(replay_ledger_as_of(anchors, events, audit, cutoff))
    ""
  } catch {
    InvalidLedgerEvidence(reason) => reason
    NoLedgerCheckpoint(day) => "no checkpoint for " + day
  }
}

///|
test "ledger replay reports absence of all checkpoints without inventing a snapshot" {
  assert_eq(
    replay_issue([], [], "2026-11-20", "2026-11-20"),
    "no checkpoint for 2026-11-20",
  )
}

///|
test "ledger replay distinguishes a future checkpoint from absent source evidence" {
  let future = { ..replay_anchor(), known_on: "2026-11-21", }
  assert_eq(
    replay_issue([future], [], "2026-11-20", "2026-11-23"),
    "no checkpoint for 2026-11-20",
  )
}

///|
test "ledger replay rejects an invalid audit day before evaluating checkpoint selection" {
  assert_eq(
    replay_issue([replay_anchor()], [], "2026-11-31", "2026-12-01"),
    "invalid ledger date: 2026-11-31",
  )
}

///|
test "ledger replay validates the independent evidence cutoff date" {
  let error = replay_issue([replay_anchor()], [], "2026-11-20", "2026-11-00")
  assert_eq(error, "invalid ledger date: 2026-11-00")
}

///|
test "ledger replay rejects a cutoff before the day being reconstructed" {
  let error = replay_issue([replay_anchor()], [], "2026-11-22", "2026-11-21")
  assert_eq(error, "evidence cutoff precedes audit day")
}

///|
test "ledger replay rejects a malformed checkpoint date even beside a selectable anchor" {
  let anchor = replay_anchor()
  let wrong = { ..anchor, known_on: "2026-13-01", }
  assert_eq(
    replay_issue([anchor, wrong], [], "2026-11-22", "2026-11-22"),
    "invalid ledger date: 2026-13-01",
  )
}

///|
test "ledger replay selects the latest checkpoint not later than the audit" {
  let anchor = replay_anchor()
  let middle = { ..anchor, known_on: "2026-11-22", source: "mid snapshot", }
  let after = { ..anchor, known_on: "2026-11-26", source: "future snapshot", }
  let result = replay_ledger_as_of(
    [after, middle, anchor],
    [],
    "2026-11-23",
    "2026-11-26",
  )
  assert_eq(result.checkpoint.source, "mid snapshot")
}

///|
test "ledger replay uses the checkpoint on the requested day" {
  let anchor = replay_anchor()
  let later = {
    ..anchor,
    known_on: "2026-11-23",
    works: [{ ..anchor.works[0], name: "Latest", }],
  }
  assert_eq(
    replay_ledger([anchor, later], [], "2026-11-23").works[0].name,
    "Latest",
  )
}

///|
test "ledger replay rejects two checkpoint versions for one date" {
  let anchor = replay_anchor()
  let duplicate = { ..anchor, source: "other snapshot on the same day", }
  assert_true(
    replay_issue([anchor, duplicate], [], "2026-11-22", "2026-11-22").contains(
      "unique date",
    ),
  )
}

///|
test "ledger replay rejects a full-width blank checkpoint source" {
  let anchor = { ..replay_anchor(), source: "　\t", }
  assert_true(
    replay_issue([anchor], [], "2026-11-22", "2026-11-22").contains(
      "and a source",
    ),
  )
}

///|
test "ledger replay rejects a checkpoint containing a blank target" {
  let anchor = { ..replay_anchor(), competitions: [rfc_row("　")], }
  assert_true(
    replay_issue([anchor], [], "2026-11-22", "2026-11-22").contains(
      "nonempty unique target",
    ),
  )
}

///|
test "ledger replay rejects a checkpoint containing a blank work" {
  let anchor = { ..replay_anchor(), works: [{ ..order_work(), name: "　", }], }
  assert_true(
    replay_issue([anchor], [], "2026-11-22", "2026-11-22").contains(
      "nonempty unique work",
    ),
  )
}

///|
test "ledger replay rejects checkpoint aliases as duplicate canonical entries" {
  let anchor = {
    ..replay_anchor(),
    competitions: [rfc_row("Qoder"), rfc_row("Qoder 高校创造力大赛")],
  }
  assert_true(
    replay_issue([anchor], [], "2026-11-22", "2026-11-22").contains(
      "nonempty unique target",
    ),
  )
}

///|
test "ledger replay rejects duplicate works even if their source descriptions differ" {
  let anchor = replay_anchor()
  let work = anchor.works[0]
  let broken = { ..anchor, works: [work, { ..work, oneliner: "revised", }], }
  assert_true(
    replay_issue([broken], [], "2026-11-22", "2026-11-22").contains(
      "nonempty unique work",
    ),
  )
}

///|
test "ledger replay validates invalid observation recording dates" {
  let event = rule_event(
    RecordSubmission("Example", "A"),
    recorded="2026-02-29",
  )
  assert_eq(
    replay_issue([replay_anchor()], [event], "2026-11-22", "2026-11-22"),
    "invalid ledger date: 2026-02-29",
  )
}

///|
test "ledger replay validates invalid effective dates even before filtering by audit day" {
  let event = rule_event(
    RecordSubmission("Example", "A"),
    recorded="2026-12-20",
    effective=Some("2026-11-31"),
  )
  assert_eq(
    replay_issue([replay_anchor()], [event], "2026-11-22", "2026-11-22"),
    "invalid ledger date: 2026-11-31",
  )
}

///|
test "ledger replay refuses whitespace-only evidence provenance" {
  let event = { ..rule_event(RecordSubmission("Example", "A")), source: "　", }
  assert_eq(
    replay_issue([replay_anchor()], [event], "2026-11-22", "2026-11-22"),
    "ledger observations require a source",
  )
}

///|
test "ledger replay cannot append a rule under a blank canonical name" {
  let event = rule_event(UpdateRule(rfc_row("　")))
  assert_eq(
    replay_issue([replay_anchor()], [event], "2026-11-22", "2026-11-22"),
    "rule requires a target name",
  )
}

///|
test "ledger replay validates the referenced work before recording a submission" {
  let event = rule_event(RecordSubmission("Unknown work", "Outside"))
  assert_eq(
    replay_issue([replay_anchor()], [event], "2026-11-22", "2026-11-22"),
    "unrecognized work: Unknown work",
  )
}

///|
test "ledger replay does not apply a correction to an unrecognized work" {
  let event = rule_event(CorrectSubmission("Ghost", "Alpha"))
  assert_eq(
    replay_issue([replay_anchor()], [event], "2026-11-22", "2026-11-22"),
    "unrecognized work: Ghost",
  )
}

///|
test "ledger replay refuses a blank external competition in recorded provenance" {
  let event = rule_event(RecordSubmission("Example", "　"))
  assert_eq(
    replay_issue([replay_anchor()], [event], "2026-11-22", "2026-11-22"),
    "submission requires a competition",
  )
}

///|
test "ledger replay accepts an explicitly named prior event outside the current tracked targets" {
  let event = rule_event(RecordSubmission("Example", "External competition"))
  let out = replay_ledger([replay_anchor()], [event], "2026-11-22")
  assert_eq(out.works[0].submitted_to, ["External competition"])
  assert_eq(out.competitions.map(c => c.name), ["Alpha", "Beta"])
}

///|
test "ledger replay holds unknown-date evidence past an earlier audit day" {
  let event = rule_event(RecordSubmission("Example", "A"))
  let earlier = replay_ledger_as_of(
    [replay_anchor()],
    [event],
    "2026-11-21",
    "2026-11-22",
  )
  let exact = replay_ledger_as_of(
    [replay_anchor()],
    [event],
    "2026-11-22",
    "2026-11-22",
  )
  assert_eq(earlier.works[0].submitted_to, [])
  assert_eq(exact.works[0].submitted_to, ["A"])
}

///|
test "ledger replay admits late-recorded evidence with an explicit in-scope effective day" {
  let event = rule_event(
    RecordSubmission("Example", "A"),
    recorded="2026-11-23",
    effective=Some("2026-11-20"),
  )
  let earlier = replay_ledger_as_of(
    [replay_anchor()],
    [event],
    "2026-11-20",
    "2026-11-22",
  )
  let exact = replay_ledger_as_of(
    [replay_anchor()],
    [event],
    "2026-11-20",
    "2026-11-23",
  )
  assert_eq(earlier.works[0].submitted_to, [])
  assert_eq(exact.works[0].submitted_to, ["A"])
}

///|
test "ledger replay does not apply a known future effective date early" {
  let event = rule_event(
    RecordSubmission("Example", "Scheduled"),
    effective=Some("2026-11-25"),
  )
  let earlier = replay_ledger([replay_anchor()], [event], "2026-11-24")
  let later = replay_ledger([replay_anchor()], [event], "2026-11-25")
  assert_eq(earlier.applied.length(), 0)
  assert_eq(later.works[0].submitted_to, ["Scheduled"])
}

///|
test "ledger replay skips an observation already incorporated before the checkpoint" {
  let event = rule_event(
    RecordSubmission("Example", "Covered earlier"),
    recorded="2026-11-19",
  )
  let out = replay_ledger([replay_anchor()], [event], "2026-11-22")
  assert_eq(out.applied.length(), 0)
  assert_eq(out.works[0].submitted_to, [])
}

///|
test "ledger replay includes a declared observation on the checkpoint day itself" {
  let event = rule_event(
    RecordSubmission("Example", "Same day"),
    recorded="2026-11-20",
  )
  let out = replay_ledger([replay_anchor()], [event], "2026-11-20")
  assert_eq(out.applied.length(), 1)
  assert_eq(out.works[0].submitted_to, ["Same day"])
}

///|
test "ledger replay validates future evidence structure without applying its changes" {
  let future = rule_event(
    RecordSubmission("Unknown work", "Outside"),
    recorded="2026-11-28",
  )
  let out = replay_ledger([replay_anchor()], [future], "2026-11-25")
  assert_eq(out.applied.length(), 0)
  assert_eq(out.works[0].submitted_to, [])
}

///|
test "ledger replay uses registered identity to update rather than append a rule" {
  let row = rfc_row("Qoder 高校创造力大赛")
  let anchor = { ..replay_anchor(), competitions: [row], }
  let amended = { ..row, name: "Qoder", prize: "updated public amount", }
  let out = replay_ledger(
    [anchor],
    [rule_event(UpdateRule(amended))],
    "2026-11-22",
  )
  assert_eq(out.competitions.map(c => (c.name, c.prize)), [
    (row.name, amended.prize),
  ])
}

///|
test "ledger replay canonicalizes a newly introduced registered alias" {
  let event = rule_event(UpdateRule(rfc_row("AI PLAY")))
  let out = replay_ledger([replay_anchor()], [event], "2026-11-22")
  assert_eq(out.competitions.map(c => c.name), [
    "Alpha", "Beta", "AI PLAY 72H 创作黑客松",
  ])
}

///|
test "ledger replay preserves the first appearance of a newly added ordinary target" {
  let a = rule_event(UpdateRule(rfc_row("Gamma")), recorded="2026-11-22")
  let b = rule_event(UpdateRule(rfc_row("Delta")), recorded="2026-11-23")
  let out = replay_ledger([replay_anchor()], [b, a], "2026-11-23")
  assert_eq(out.competitions.map(c => c.name), [
    "Alpha", "Beta", "Gamma", "Delta",
  ])
}

///|
test "ledger replay tracks the latest effective rule independently per competition" {
  let a = rule_event(
    UpdateRule({ ..rfc_row("Alpha"), prize: "a-new", }),
    effective=Some("2026-11-21"),
  )
  let b = rule_event(
    UpdateRule({ ..rfc_row("Beta"), prize: "b-old", }),
    recorded="2026-11-23",
    effective=Some("2026-11-19"),
  )
  let out = replay_ledger([replay_anchor()], [b, a], "2026-11-23")
  assert_eq(out.competitions.map(c => c.prize), ["a-new", "b-old"])
}

///|
test "ledger replay uses later receipt to break an equal effective-date tie" {
  let first = rule_event(
    UpdateRule({ ..rfc_row("Alpha"), prize: "first", }),
    effective=Some("2026-11-21"),
  )
  let last = rule_event(
    UpdateRule({ ..rfc_row("Alpha"), prize: "last", }),
    recorded="2026-11-23",
    effective=Some("2026-11-21"),
  )
  let out = replay_ledger([replay_anchor()], [last, first], "2026-11-23")
  assert_eq(out.competitions[0].prize, "last")
  assert_eq(out.applied.map(e => e.known_on), ["2026-11-22", "2026-11-23"])
}

///|
test "ledger replay uses input position to break equal receipt and effective dates" {
  let a = rule_event(UpdateRule({ ..rfc_row("Alpha"), prize: "first", }))
  let b = rule_event(UpdateRule({ ..rfc_row("Alpha"), prize: "second", }))
  let out = replay_ledger([replay_anchor()], [a, b], "2026-11-22")
  assert_eq(out.competitions[0].prize, "second")
}

///|
test "ledger replay does not let an earlier effective rule displace a newer checkpoint rule" {
  let anchor = replay_anchor()
  let old = rule_event(
    UpdateRule({ ..rfc_row("Alpha"), prize: "superseded", }),
    recorded="2026-11-18",
    effective=Some("2026-11-18"),
  )
  let covered = rule_event(
    UpdateRule({ ..rfc_row("Alpha"), prize: "covered", }),
    recorded="2026-11-19",
    effective=Some("2026-11-19"),
  )
  let late = { ..old, known_on: "2026-11-23", }
  let out = replay_ledger([anchor], [old, late, covered], "2026-11-23")
  assert_eq(out.competitions[0].prize, anchor.competitions[0].prize)
  assert_eq(out.applied.length(), 0)
}

///|
test "ledger replay keeps duplicate submission evidence but only one canonical entry" {
  let a = rule_event(RecordSubmission("Example", "Qoder"))
  let b = rule_event(
    RecordSubmission("Example", "Qoder 高校创造力大赛"),
    recorded="2026-11-23",
  )
  let out = replay_ledger([replay_anchor()], [b, a], "2026-11-23")
  assert_eq(out.works[0].submitted_to, ["Qoder"])
  assert_eq(out.applied.length(), 2)
}

///|
test "ledger replay correction removes registered aliases and preserves all unrelated entries in order" {
  let anchor = replay_anchor()
  let work = {
    ..anchor.works[0],
    submitted_to: ["A", "Qoder", "Qoder 高校创造力大赛", "B"],
  }
  let event = rule_event(CorrectSubmission("Example", "Qoder"))
  let out = replay_ledger([{ ..anchor, works: [work], }], [event], "2026-11-22")
  assert_eq(out.works[0].submitted_to, ["A", "B"])
}

///|
test "ledger replay correction of an absent exact name remains auditable without adding a submission" {
  let anchor = replay_anchor()
  let event = rule_event(CorrectSubmission("Example", "Not entered"))
  let out = replay_ledger([anchor], [event], "2026-11-22")
  assert_eq(out.works[0].submitted_to, [])
  assert_eq(out.applied.length(), 1)
}

///|
test "ledger replay copy of competition materials is independent of both anchors and rule evidence" {
  let anchor = replay_anchor()
  let materials = ["data", "report"]
  let event = rule_event(UpdateRule({ ..rfc_row("Alpha"), materials, }))
  let out = replay_ledger([anchor], [event], "2026-11-22")
  out.competitions[0].materials[0] = "changed result"
  assert_eq(materials, ["data", "report"])
  assert_eq(anchor.competitions[0].materials, ["fixture"])
  guard out.applied[0].change is UpdateRule(effective) else {
    fail("missing applied evidence")
  }
  assert_eq(effective.materials, ["data", "report"])
}

///|
test "ledger replay copies work material lists independently of checkpoint and projection" {
  let anchor = replay_anchor()
  let out = replay_ledger([anchor], [], "2026-11-20")
  out.works[0].materials_ready[0] = "projection changed"
  out.checkpoint.works[0].materials_ready[0] = "checkpoint copy changed"
  assert_eq(anchor.works[0].materials_ready, ["fixture"])
  assert_eq(
    replay_ledger([anchor], [], "2026-11-20").works[0].materials_ready,
    ["fixture"],
  )
}

///|
test "ledger replay preserves recorded arrival order independently of effective date" {
  let late = rule_event(
    RecordSubmission("Example", "Late fact"),
    recorded="2026-11-23",
    effective=Some("2026-11-20"),
  )
  let early = rule_event(
    RecordSubmission("Example", "Known first"),
    recorded="2026-11-21",
  )
  let out = replay_ledger_as_of(
    [replay_anchor()],
    [late, early],
    "2026-11-21",
    "2026-11-23",
  )
  assert_eq(out.works[0].submitted_to, ["Known first", "Late fact"])
}
