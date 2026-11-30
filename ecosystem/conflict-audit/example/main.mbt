///|
fn main {
  let model = @ledger.all_competitions()[0]
  let base = @ledger.all_works()[0]
  let work = {
    ..base,
    name: "演示作品",
    first_public_date: "",
    submitted_to: ["第十九届全国大学生软件创新大赛"],
  }
  let blocked = {
    ..model,
    name: "原创赛事",
    target_kind: "比赛",
    requires_first_publish: false,
    requires_new_work: false,
    requires_no_prior_entry: true,
  }
  let review = {
    ..blocked,
    name: "上架材料待补",
    requires_no_prior_entry: false,
    target_kind: "平台上架",
    materials: ["演示作品的授权说明"],
  }
  let clear = {
    ..blocked,
    name: "开放赛事",
    requires_no_prior_entry: false,
  }
  for result in (try! @audit.audit(work, [blocked, review, clear])) {
    let verdict = match result.verdict {
      Blocked => "BLOCKED"
      Review => "REVIEW"
      Clear => "CLEAR"
    }
    println(
      "\{result.target} | \{verdict} | \{result.reasons.length()} reasons",
    )
  }
}
