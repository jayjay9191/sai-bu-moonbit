///|
#derive(Debug)
pub suberror TargetError {
  DuplicateOrBlank(String)
}

///|
pub enum Verdict {
  Clear
  Review
  Blocked
}

///|
pub(all) struct TargetAudit {
  target : String
  verdict : Verdict
  reasons : Array[@ledger.Conflict]
}

///|
/// Report one decision per target in input order, including clear targets.
pub fn audit(
  work : @ledger.Work,
  targets : Array[@ledger.Competition],
) -> Array[TargetAudit] raise TargetError {
  let by_name : Map[String, Array[@ledger.Conflict]] = Map([])
  for target in targets {
    if target.name.trim().is_empty() || by_name.contains(target.name) {
      raise DuplicateOrBlank(target.name)
    }
    by_name[target.name] = []
  }
  for conflict in @ledger.detect_conflicts(work, targets) {
    by_name[conflict.competition].push(conflict)
  }
  targets.map(target => {
    let reasons = by_name[target.name]
    let verdict = if reasons.any(reason => reason.level == "P0") {
      Blocked
    } else if !reasons.is_empty() {
      Review
    } else {
      Clear
    }
    { target: target.name, verdict, reasons, }
  })
}
