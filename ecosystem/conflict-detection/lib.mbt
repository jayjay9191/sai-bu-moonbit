///|
/// A shared calendar's local minute index, measured from midnight on day zero.
pub(all) struct Slot {
  target : String
  starts_at : Int32
  ends_at : Int32
  deadline : Int32?
}

///|
pub(all) struct Overlap {
  first : String
  second : String
  starts_at : Int32
  ends_at : Int32
}

///|
pub(all) enum Timing {
  Start
  Deadline
}

///|
pub(all) struct DayLoad {
  day : Int32
  targets : Array[String]
}

///|
pub(all) struct Claim {
  material : String
  target : String
  exclusive : Bool
}

///|
pub(all) struct MaterialConflict {
  material : String
  first : String
  second : String
}

///|
#derive(Debug)
pub suberror InputError {
  InvalidSlot(String)
  DuplicateTarget(String)
  InvalidCapacity(Int32)
  InvalidClaim(String, String)
  DuplicateClaim(String, String)
}

///|
fn validate_slots(slots : Array[Slot]) -> Unit raise InputError {
  let seen : Set[String] = Set([])
  for slot in slots {
    if slot.target.trim().is_empty() ||
      slot.starts_at < 0 ||
      slot.ends_at <= slot.starts_at ||
      (slot.deadline is Some(deadline) && deadline < 0) {
      raise InvalidSlot(slot.target)
    }
    if seen.contains(slot.target) {
      raise DuplicateTarget(slot.target)
    }
    seen.insert(slot.target)
  }
}

///|
/// Emit intersections of half-open windows in start order, breaking ties by target.
pub fn overlaps(slots : Array[Slot]) -> Array[Overlap] raise InputError {
  validate_slots(slots)
  let sorted = slots.copy()
  sorted.sort_by((a, b) => {
    let start_order = a.starts_at.compare(b.starts_at)
    if start_order == 0 {
      a.target.compare(b.target)
    } else {
      start_order
    }
  })
  let result : Array[Overlap] = []
  for i in 0..<sorted.length() {
    let first = sorted[i]
    for j in (i + 1)..<sorted.length() {
      let second = sorted[j]
      if first.ends_at <= second.starts_at {
        break
      }
      result.push({
        first: first.target,
        second: second.target,
        starts_at: second.starts_at,
        ends_at: if first.ends_at < second.ends_at {
          first.ends_at
        } else {
          second.ends_at
        },
      })
    }
  }
  result
}

///|
/// Return only days strictly above capacity, with missing deadlines omitted.
pub fn daily_overloads(
  slots : Array[Slot],
  timing : Timing,
  capacity : Int32,
) -> Array[DayLoad] raise InputError {
  if capacity < 1 {
    raise InvalidCapacity(capacity)
  }
  validate_slots(slots)
  let groups : Map[Int32, Array[String]] = Map([])
  for slot in slots {
    let minute = match timing {
      Start => Some(slot.starts_at)
      Deadline => slot.deadline
    }
    if minute is Some(value) {
      let day = value / 1440
      match groups.get(day) {
        Some(targets) => targets.push(slot.target)
        None => groups[day] = [slot.target]
      }
    }
  }
  let result : Array[DayLoad] = []
  for day, targets in groups {
    if targets.length() > capacity {
      targets.sort()
      result.push({ day, targets, })
    }
  }
  result.sort_by((a, b) => a.day.compare(b.day))
  result
}

///|
priv struct MaterialOwners {
  all : Array[String]
  exclusive : Array[String]
}

///|
/// For one material and two distinct targets, either exclusive claim blocks sharing.
pub fn material_conflicts(
  claims : Array[Claim],
) -> Array[MaterialConflict] raise InputError {
  let groups : Map[String, MaterialOwners] = Map([])
  let seen : Set[(String, String)] = Set([])
  let result : Array[MaterialConflict] = []
  for claim in claims {
    if claim.material.trim().is_empty() || claim.target.trim().is_empty() {
      raise InvalidClaim(claim.material, claim.target)
    }
    let key = (claim.material, claim.target)
    if seen.contains(key) {
      raise DuplicateClaim(claim.material, claim.target)
    }
    seen.insert(key)
    let prior = match groups.get(claim.material) {
      Some(owners) => owners
      None => {
        let owners : MaterialOwners = { all: [], exclusive: [], }
        groups[claim.material] = owners
        owners
      }
    }
    let conflicts = if claim.exclusive { prior.all } else { prior.exclusive }
    for target in conflicts {
      result.push({
        material: claim.material,
        first: target,
        second: claim.target,
      })
    }
    prior.all.push(claim.target)
    if claim.exclusive {
      prior.exclusive.push(claim.target)
    }
  }
  result
}
