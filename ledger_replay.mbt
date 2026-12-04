///|
pub(all) struct LedgerCheckpoint {
  known_on : String
  source : String
  competitions : Array[Competition]
  works : Array[Work]
}

///|
pub(all) enum LedgerChange {
  UpdateRule(Competition)
  RecordSubmission(String, String)
  CorrectSubmission(String, String)
}

///|
/// A correction supersedes incorrect evidence. It does not model a withdrawal
/// from a competition that the work actually entered.
pub(all) struct LedgerObservation {
  known_on : String
  effective_on : String?
  source : String
  change : LedgerChange
}

///|
pub(all) struct LedgerReplay {
  checkpoint : LedgerCheckpoint
  competitions : Array[Competition]
  works : Array[Work]
  applied : Array[LedgerObservation]
}

///|
pub suberror LedgerReplayError {
  InvalidLedgerEvidence(String)
  NoLedgerCheckpoint(String)
}

///|
fn replay_date(date : String) -> Int32 raise LedgerReplayError {
  if !is_valid_date(date) {
    raise InvalidLedgerEvidence("invalid ledger date: " + date)
  }
  date_to_days(date)
}

///|
fn snapshot_rule(rule : Competition) -> Competition {
  { ..rule, materials: rule.materials.copy(), }
}

///|
fn snapshot_work(work : Work) -> Work {
  {
    ..work,
    submitted_to: work.submitted_to.copy(),
    materials_ready: work.materials_ready.copy(),
  }
}

///|
fn checkpoint_name_index(
  names : Array[String],
  kind : String,
) -> Map[String, Int32] raise LedgerReplayError {
  let indices : Map[String, Int32] = Map([])
  for i in 0..<names.length() {
    let name = names[i]
    if blank_ledger_value(name) || indices.contains(name) {
      raise InvalidLedgerEvidence(
        "checkpoint requires nonempty unique \{kind} names: " + name,
      )
    }
    indices[name] = i
  }
  indices
}

///|
/// Replay only evidence available by the supplied date. A late observation
/// enters the known state on its recording date, even if the fact is older.
/// When the effective date is unknown, use recording day as the visibility boundary.
pub fn replay_ledger(
  checkpoints : Array[LedgerCheckpoint],
  observations : Array[LedgerObservation],
  audit_on : String,
) -> LedgerReplay raise LedgerReplayError {
  replay_ledger_as_of(checkpoints, observations, audit_on, audit_on)
}

///|
/// Reconstruct a historical audit using evidence recorded by a later date.
/// A checkpoint cannot supply facts from after the audit day. Evidence with
/// no effective date is treated as effective when recorded. For explicit rule
/// versions, use the latest effective date and then the latest receipt date.
/// The projected rows, checkpoint and applied rule evidence own their arrays.
pub fn replay_ledger_as_of(
  checkpoints : Array[LedgerCheckpoint],
  observations : Array[LedgerObservation],
  audit_on : String,
  known_on : String,
) -> LedgerReplay raise LedgerReplayError {
  let day = replay_date(audit_on)
  let known_cutoff = replay_date(known_on)
  if known_cutoff < day {
    raise InvalidLedgerEvidence("evidence cutoff precedes audit day")
  }
  let mut selected : LedgerCheckpoint? = None
  let mut selected_day = -2147483648
  let checkpoint_days : Map[Int32, Bool] = Map([])
  for checkpoint in checkpoints {
    let date = replay_date(checkpoint.known_on)
    if blank_ledger_value(checkpoint.source) || checkpoint_days.contains(date) {
      raise InvalidLedgerEvidence(
        "checkpoint requires a unique date and a source",
      )
    }
    checkpoint_days[date] = true
    if date <= day && date > selected_day {
      selected = Some(checkpoint)
      selected_day = date
    }
  }
  guard selected is Some(checkpoint) else { raise NoLedgerCheckpoint(audit_on) }

  let comps = checkpoint.competitions.map(snapshot_rule)
  let works = checkpoint.works.map(snapshot_work)
  let comp_indices = checkpoint_name_index(
    comps.map(row => canonical_entry(row.name)),
    "target",
  )
  let work_indices = checkpoint_name_index(works.map(row => row.name), "work")
  let order : Array[(Int32, Int32, Int32)] = []
  let rule_effective_days : Map[String, Int32] = Map([])
  for i in 0..<observations.length() {
    let event = observations[i]
    let known = replay_date(event.known_on)
    let effective = match event.effective_on {
      Some(value) => replay_date(value)
      None => known
    }
    if blank_ledger_value(event.source) {
      raise InvalidLedgerEvidence("ledger observations require a source")
    }
    if known > known_cutoff || effective > day {
      continue
    }
    if known.max(effective) >= selected_day {
      order.push((known, i, effective))
    } else if event.change is UpdateRule(rule) {
      // The checkpoint already incorporates this explicit rule history.
      let identity = canonical_entry(rule.name)
      let previous = rule_effective_days.get(identity).unwrap_or(effective)
      rule_effective_days[identity] = previous.max(effective)
    }
  }
  order.sort_by((a, b) => {
    let by_date = a.0.compare(b.0)
    if by_date == 0 {
      a.1.compare(b.1)
    } else {
      by_date
    }
  })
  let applied : Array[LedgerObservation] = []
  for item in order {
    let (_, i, effective) = item
    let event = observations[i]
    match event.change {
      UpdateRule(rule) => {
        if blank_ledger_value(rule.name) {
          raise InvalidLedgerEvidence("rule requires a target name")
        }
        let identity = canonical_entry(rule.name)
        if rule_effective_days.get(identity) is Some(previous) &&
          effective < previous {
          continue
        }
        rule_effective_days[identity] = effective
        let updated = snapshot_rule(rule)
        match comp_indices.get(identity) {
          Some(index) => comps[index] = { ..updated, name: comps[index].name, }
          None => {
            comp_indices[identity] = comps.length()
            comps.push({ ..updated, name: identity, })
          }
        }
        applied.push({ ..event, change: UpdateRule(snapshot_rule(rule)), })
      }
      RecordSubmission(work, competition)
      | CorrectSubmission(work, competition) => {
        guard work_indices.get(work) is Some(index) else {
          raise InvalidLedgerEvidence("unrecognized work: " + work)
        }
        if blank_ledger_value(competition) {
          raise InvalidLedgerEvidence("submission requires a competition")
        }
        let row = works[index]
        let submitted_to = if event.change is RecordSubmission(_, _) {
          if row.submitted_to.any(item => same_entry(item, competition)) {
            row.submitted_to.copy()
          } else {
            let submissions = row.submitted_to.copy()
            submissions.push(competition)
            submissions
          }
        } else {
          row.submitted_to.filter(item => !same_entry(item, competition))
        }
        works[index] = { ..row, submitted_to, }
        applied.push(event)
      }
    }
  }
  {
    checkpoint: {
      ..checkpoint,
      competitions: checkpoint.competitions.map(snapshot_rule),
      works: checkpoint.works.map(snapshot_work),
    },
    competitions: comps,
    works,
    applied,
  }
}

///|
pub fn recorded_ledger_at(day : String) -> LedgerReplay raise LedgerReplayError {
  replay_ledger(ledger_checkpoints(), recorded_ledger_observations(), day)
}

///|
pub fn recorded_ledger_as_of(
  audit_on : String,
  known_on : String,
) -> LedgerReplay raise LedgerReplayError {
  replay_ledger_as_of(
    ledger_checkpoints(),
    recorded_ledger_observations(),
    audit_on,
    known_on,
  )
}

///|
/// Older checkpoints lacked a follow-up section. Project the earliest archived
/// follow-ups back by their recorded dates for those checkpoints.
pub fn recorded_pending_items_at(
  day : String,
) -> Array[PendingItem] raise LedgerReplayError {
  let checkpoint = recorded_ledger_at(day).checkpoint.known_on
  let today = date_to_days(day)
  let mut items : Array[PendingItem] = []
  for i, (known, archived) in pending_item_checkpoints() {
    if i > 0 && known > checkpoint {
      break
    }
    items = archived
  }
  items.filter_map(item => pending_item_on(item, today))
}
