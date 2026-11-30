///|
let max_exact_targets : Int32 = 10

///|
#derive(ToJson)
pub(all) struct ExactFirstChoice {
  name : String
  completed : Int32
  lost_steps : Int32?
  blockers : Array[String]
}

///|
#derive(ToJson)
pub(all) struct ExactDropImpact {
  name : String
  completed : Int32
  lost_steps : Int32
}

///|
#derive(ToJson)
pub(all) struct ExactWaiverRoute {
  waived : Array[String]
  steps : Array[String]
}

///|
priv struct ReachedRoute {
  steps : Array[String]
  priority : Int64
}

///|
fn ReachedRoute::better_than(self : ReachedRoute, other : ReachedRoute) -> Bool {
  self.steps.length() > other.steps.length() ||
  (
    self.steps.length() == other.steps.length() &&
    self.priority < other.priority
  )
}

///|
priv struct ShortlistState {
  route : ReachedRoute
  work : Work
  orders : Int32
  first_choices : Int32
}

///|
#derive(ToJson)
pub(all) struct ExactRequiredOrder {
  requested : Array[String]
  conflict_cores : Array[Array[String]]
  minimal_waivers : Array[Array[String]]
  waiver_routes : Array[ExactWaiverRoute]
  steps : Array[String]
  optimal_order_count : Int32
}

///|
#derive(ToJson)
pub(all) struct ExactSubmissionOrder {
  steps : Array[String]
  remaining : Array[BlockedTarget]
  optimal_order_count : Int32
  required_targets : Array[String]
  possible_targets : Array[String]
  first_choices : Array[ExactFirstChoice]
  drop_impacts : Array[ExactDropImpact]
  with_required : ExactRequiredOrder?
}

///|
/// Count all longest valid sequences on one audit date, including one empty sequence
/// if no target can be completed. The example prefers earlier deadlines then names.
/// Count by subset and keep the deadline/name-ordered witness for each reachable set.
pub fn plan_exact_shortlist(
  work : Work,
  comps : Array[Competition],
  today : Int32,
  must_include~ : Array[String] = [],
) -> ExactSubmissionOrder raise SequenceError {
  if comps.length() > max_exact_targets {
    raise InvalidSequence("精确顺序规划最多接受 10 个目标")
  }
  validate_planning_targets(comps)
  let pending = comps.copy()
  pending.sort_by((a, b) => {
    let a_date = if a.deadline_date == "" {
      "9999-12-31"
    } else {
      a.deadline_date
    }
    let b_date = if b.deadline_date == "" {
      "9999-12-31"
    } else {
      b.deadline_date
    }
    let date_order = a_date.compare(b_date)
    if date_order == 0 {
      a.name.compare(b.name)
    } else {
      date_order
    }
  })
  let mut must_mask = 0
  for name in must_include {
    let mut index = -1
    for i, comp in pending {
      if same_entry(name, comp.name) {
        index = i
        break
      }
    }
    if index < 0 {
      raise InvalidSequence("必选目标不在短名单中：" + name)
    }
    let bit = 1 << index
    if (must_mask & bit) != 0 {
      raise InvalidSequence("必选目标重复：" + name)
    }
    must_mask = must_mask | bit
  }
  let count = 1 << pending.length()
  // Route digits are 1-based. At ten targets the key is below 11^10.
  let radix = (pending.length() + 1).to_int64()
  let routes : Array[ReachedRoute?] = Array::make(count, None)
  let states : Array[ShortlistState?] = Array::make(count, None)
  let initial : ReachedRoute = { steps: [], priority: 0L, }
  states[0] = Some({ route: initial, work, orders: 1, first_choices: 0, })
  let mut best_required = initial
  let mut required_count = 0
  let mut best = initial
  let mut best_state = work
  let mut optimal_order_count = 0
  let mut required_mask = 0
  let mut possible_mask = 0
  let best_by_first = Array::make(pending.length(), 0)
  let best_without = Array::make(pending.length(), 0)
  let first_blockers = pending.map(comp => sequence_reasons(work, comp, today))
  // On a fixed day, membership determines eligibility. Use one witness to
  // preserve the original posting order in displayed reasons. Every edge
  // adds one bit, so all predecessors contribute before the mask is visited.
  for used in 0..<count {
    guard states[used] is Some(state) else { continue }
    let route = state.route
    let length = route.steps.length()
    if must_mask != 0 {
      let projection = used & must_mask
      if routes[projection]
        .map(current => route.better_than(current))
        .unwrap_or(true) {
        routes[projection] = Some(route)
      }
      if projection == must_mask {
        if length > best_required.steps.length() {
          required_count = 0
        }
        if route.better_than(best_required) {
          best_required = route
        }
        if length == best_required.steps.length() {
          required_count += state.orders
        }
      }
    }
    if length > best.steps.length() {
      optimal_order_count = 0
      required_mask = used
      possible_mask = 0
    }
    if route.better_than(best) {
      best = route
      best_state = state.work
    }
    if length == best.steps.length() {
      optimal_order_count += state.orders
      required_mask = required_mask & used
      possible_mask = possible_mask | used
    }
    for i, comp in pending {
      let bit = 1 << i
      if (state.first_choices & bit) != 0 {
        best_by_first[i] = best_by_first[i].max(length)
      }
      if (used & bit) != 0 {
        continue
      }
      // The current prefix remains valid in any shortlist excluding an unused target.
      best_without[i] = best_without[i].max(length)
      let eligible = if used == 0 {
        first_blockers[i].is_empty()
      } else {
        sequence_reasons(state.work, comp, today).is_empty()
      }
      if !eligible {
        continue
      }
      let next = used | bit
      let prior = states[next]
      let orders = state.orders + prior.map(s => s.orders).unwrap_or(0)
      let first_choices = (if used == 0 { bit } else { state.first_choices }) |
        prior.map(s => s.first_choices).unwrap_or(0)
      // Equal-length witnesses compare in deadline/name order.
      let priority = route.priority * radix + (i + 1).to_int64()
      states[next] = Some(
        if prior is Some(previous) && previous.route.priority < priority {
          { ..previous, orders, first_choices, }
        } else {
          {
            route: { steps: route.steps + [comp.name], priority, },
            work: simulate_submission(state.work, comp, today),
            orders,
            first_choices,
          }
        },
      )
    }
  }
  let first_choices = Array::makei(pending.length(), i => {
    let completed = best_by_first[i]
    {
      name: pending[i].name,
      completed,
      lost_steps: if completed == 0 {
        None
      } else {
        Some(best.steps.length() - completed)
      },
      blockers: first_blockers[i],
    }
  })
  let drop_impacts = Array::makei(pending.length(), i => {
    let completed = best_without[i]
    {
      name: pending[i].name,
      completed,
      lost_steps: best.steps.length() - completed,
    }
  })
  let remaining = pending
    .filter(comp => !best.steps.contains(comp.name))
    .map(comp => {
      name: comp.name,
      reasons: sequence_reasons(best_state, comp, today),
    })
  let conflict_cores : Array[Array[String]] = []
  let waiver_routes : Array[ExactWaiverRoute] = []
  if must_mask != 0 && required_count == 0 {
    // A set of required targets is feasible if any reached mask contains it.
    for i in 0..<pending.length() {
      let bit = 1 << i
      for mask in 0..<routes.length() {
        if (mask & bit) != 0 {
          continue
        }
        if routes[mask | bit] is Some(candidate) {
          let better = routes[mask]
            .map(current => candidate.better_than(current))
            .unwrap_or(true)
          if better {
            routes[mask] = Some(candidate)
          }
        }
      }
    }
    for mask in 1..<routes.length() {
      if (mask & must_mask) != mask || routes[mask] is Some(_) {
        continue
      }
      let core = []
      let mut minimal = true
      for i, comp in pending {
        let bit = 1 << i
        if (mask & bit) != 0 {
          if routes[mask ^ bit] is None {
            minimal = false
            break
          }
          core.push(comp.name)
        }
      }
      if minimal {
        conflict_cores.push(core)
      }
    }
    for removed in 1..<routes.length() {
      if (removed & must_mask) != removed {
        continue
      }
      let retained = must_mask ^ removed
      guard routes[retained] is Some(route) else { continue }
      let waiver = []
      let mut minimal = true
      for i, comp in pending {
        let bit = 1 << i
        if (removed & bit) != 0 {
          // Restoring any one waived requirement must make this set infeasible.
          if routes[retained | bit] is Some(_) {
            minimal = false
            break
          }
          waiver.push(comp.name)
        }
      }
      if minimal {
        waiver_routes.push({ waived: waiver, steps: route.steps.copy(), })
      }
    }
  }
  let required_targets = []
  let possible_targets = []
  let requested = []
  for i, comp in pending {
    let bit = 1 << i
    if (required_mask & bit) != 0 {
      required_targets.push(comp.name)
    }
    if (must_mask & bit) != 0 {
      requested.push(comp.name)
    }
    if (possible_mask & bit) != 0 {
      possible_targets.push(comp.name)
    }
  }
  {
    steps: best.steps,
    remaining,
    optimal_order_count,
    required_targets,
    possible_targets,
    first_choices,
    drop_impacts,
    with_required: if requested.is_empty() {
      None
    } else {
      Some({
        requested,
        conflict_cores,
        minimal_waivers: waiver_routes.map(route => route.waived.copy()),
        waiver_routes,
        steps: best_required.steps,
        optimal_order_count: required_count,
      })
    },
  }
}

///|
#derive(ToJson)
pub(all) struct ExactPrefixStep {
  name : String
  published_on : String
  records_entry : Bool
}

///|
#derive(ToJson)
pub(all) struct ExactPrefixReplay {
  applied : Array[ExactPrefixStep]
  blocked : BlockedTarget?
  continuation : ExactSubmissionOrder?
}

///|
/// Replay a fixed prefix and solve only the remaining shortlist. No external submissions are made.
pub fn replay_submission_prefix(
  work : Work,
  targets : Array[Competition],
  today : Int32,
  prefix : Array[String],
) -> ExactPrefixReplay raise SequenceError {
  if targets.length() > max_exact_targets || prefix.length() > max_exact_targets {
    raise InvalidSequence(
      "精确重放最多接受 10 个目标和 10 个前缀步骤",
    )
  }
  validate_planning_targets(targets)
  let applied : Array[ExactPrefixStep] = []
  let mut remaining = targets.copy()
  let mut current = work
  for name in prefix {
    guard targets.iter().find_first(comp => same_entry(name, comp.name))
      is Some(comp) else {
      raise InvalidSequence("前缀目标不在短名单中：" + name)
    }
    let reasons = if remaining.any(item => item.name == comp.name) {
      sequence_reasons(current, comp, today)
    } else {
      ["前缀已执行该目标"]
    }
    if !reasons.is_empty() {
      return {
        applied,
        blocked: Some({ name: comp.name, reasons, }),
        continuation: None,
      }
    }
    let next = simulate_submission(current, comp, today)
    applied.push({
      name: comp.name,
      published_on: next.first_public_date,
      records_entry: next.submitted_to.length() > current.submitted_to.length(),
    })
    current = next
    remaining = remaining.filter(item => item.name != comp.name)
  }
  {
    applied,
    blocked: None,
    continuation: Some(plan_exact_shortlist(current, remaining, today)),
  }
}
