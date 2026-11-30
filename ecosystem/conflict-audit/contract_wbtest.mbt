///|
test "target audit exposes hard blocks and leaves clear targets visible" {
  let row = @ledger.all_competitions()[0]
  let work = @ledger.all_works()[0]
  let target = {
    ..row,
    name: "fixture",
    requires_first_publish: false,
    requires_no_prior_entry: true,
    requires_new_work: false,
    target_kind: "比赛",
  }
  let entered = {
    ..work,
    submitted_to: ["第十九届全国大学生软件创新大赛"],
  }
  let result = audit(entered, [
    target,
    { ..target, name: "clear target", requires_no_prior_entry: false, },
  ])
  assert_eq(result.length(), 2)
  assert_true(result[0].verdict is Blocked)
  assert_true(result[0].reasons.length() > 0)
  assert_true(result[1].verdict is Clear)
  assert_true(result[1].reasons.is_empty())
}

///|
test "reject ambiguous duplicate targets before generating audit rows" {
  let target = @ledger.all_competitions()[0]
  let work = @ledger.all_works()[0]
  assert_true(
    (Ok(audit(work, [target, target])) catch { e => Err(e) }) is Err(_),
  )
}
