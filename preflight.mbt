///|
/// preflight：全链路预检（学 Auto-Lexmount 的 preflight 纪律，自己重写）。
/// Auto-Lexmount 的做法（读过它的 submission.py / workflow.py / release.py，
/// 代码没抄——它是 Python，这里是 MoonBit）：
/// - 分阶段推进，每阶段产物带 SHA-256，改过就拒绝（"Saved artifact changed"）
/// - 提交前逐项检查：演示产物拒绝、清单哈希重算、测试必须通过、
///   真实证据、截止未过期、视觉验收绑定最终页面哈希
/// - 结果未知（超时）标 unknown，禁止自动重试，必须人工去官网核对
/// 这里的对应做法：
/// - 一次跑完 validate → 逐行核验状态 → 冲突检测 → 投稿包 → 撞期提醒 → 截止检查
/// - 单个投稿包只有同时满足：无 P0 冲突、材料无缺口、该比赛行已核实且未过期，
///   才算“可提交”；否则逐项写清拒绝原因
/// - 不自动重试：preflight 是纯本地单次运行，没有任何重试；失败原因直接打印
/// - 清单哈希 = 全部台账数据的规范序列化再算 SHA-256；数据一变哈希就变
/// - 退出码：只有 validate 有问题才返回 1；单个包的拒绝是结论，不是进程失败

///|
/// "YYYY-MM-DD" → 自 1970-01-01 起的天数；格式不对返回 -1。
/// 算法：Howard Hinnant days_from_civil。
pub fn date_to_days(s : String) -> Int32 {
  if !is_valid_date(s) {
    return -1
  }
  let chars = s.to_array()
  let y = digit_value(chars[0]) * 1000 +
    digit_value(chars[1]) * 100 +
    digit_value(chars[2]) * 10 +
    digit_value(chars[3])
  let m = digit_value(chars[5]) * 10 + digit_value(chars[6])
  let d = digit_value(chars[8]) * 10 + digit_value(chars[9])
  days_from_civil(y, m, d)
}

///|
fn digit_value(c : Char) -> Int32 {
  match c {
    '0' => 0
    '1' => 1
    '2' => 2
    '3' => 3
    '4' => 4
    '5' => 5
    '6' => 6
    '7' => 7
    '8' => 8
    '9' => 9
    _ => -1
  }
}

///|
fn days_from_civil(y0 : Int32, m : Int32, d : Int32) -> Int32 {
  let y = if m <= 2 { y0 - 1 } else { y0 }
  let era_num = if y >= 0 { y } else { y - 399 }
  let era = era_num / 400
  let yoe = y - era * 400
  let mp = if m > 2 { m - 3 } else { m + 9 }
  let doy = (153 * mp + 2) / 5 + d - 1
  let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
  era * 146097 + doe - 719468
}

///|
/// 天数 → (年, 月, 日)。算法：Howard Hinnant civil_from_days。
pub fn civil_from_days(z0 : Int32) -> (Int32, Int32, Int32) {
  let z = z0 + 719468
  let era_num = if z >= 0 { z } else { z - 146096 }
  let era = era_num / 146097
  let doe = z - era * 146097
  let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
  let y = yoe + era * 400
  let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
  let mp = (5 * doy + 2) / 153
  let d = doy - (153 * mp + 2) / 5 + 1
  let m = if mp < 10 { mp + 3 } else { mp - 9 }
  if m <= 2 {
    (y + 1, m, d)
  } else {
    (y, m, d)
  }
}

///|
/// 毫秒时间戳（@env.now()）→ "YYYY-MM-DD"。
pub fn today_string(now_ms : UInt64) -> String {
  let days = (now_ms / 86400000UL).to_int()
  let (y, m, d) = civil_from_days(days)
  y.to_string().pad_start(4, '0') +
  "-" +
  m.to_string().pad_start(2, '0') +
  "-" +
  d.to_string().pad_start(2, '0')
}

///|
/// 毫秒时间戳 → 自 1970-01-01 起的天数。
pub fn today_days(now_ms : UInt64) -> Int32 {
  (now_ms / 86400000UL).to_int()
}

///|
/// 核验过期阈值：verified_at 距今超过 30 天算过期。
/// 30 天是本工具的政策，不是官方规定；写在这里，别藏着。
pub const STALE_DAYS : Int32 = 30

///|
/// 一行台账的核验结论。
pub struct RowVerdict {
  competition : String
  verified : Bool // 已核实且未过期
  reason : String // "" 表示已核实；否则写清原因
  provenance : (String, Int32)? // 规则快照、北京时间审计日
}

///|
/// 一个投稿包的认证结论。
#derive(ToJson)
pub struct PackVerdict {
  work : String
  competition : String
  certifiable : Bool // 可提交
  blocked : Bool // 被 P0 挡住
  reasons : Array[String] // 拒绝原因；可提交时为空
}

///|
pub struct PreflightReport {
  today : String
  validate_issues : Array[String]
  rows : Array[RowVerdict]
  packs : Array[PackVerdict]
  collisions : Array[String] // 撞期日期
  certifiable_count : Int32
  blocked_count : Int32
  manifest_hash : String
}

///|
/// 未核实标记：deadline、奖金、note 里出现这些词，说明该行有字段没核实过。
/// 逐字匹配，不猜含义；标记本身是数据里的原话。
fn text_has_unverified_marker(text : String) -> Bool {
  let markers = [
    "未核实", "待核对", "未确认", "待确认", "未公布", "打不开",
  ]
  for i in 0..<markers.length() {
    if text.contains(markers[i]) {
      return true
    }
  }
  false
}

///|
fn tentative_deadline(text : String) -> Bool {
  text.contains("待定") || text.contains("暂定")
}

///|
fn closed_target(c : Competition) -> Bool {
  let raw = c.status.trim_start().to_owned()
  let mut status = raw
  for
    subject in [
      "组委会公告", "组委会通知", "主办方公告", "主办方通知",
      "组委会", "主办方", "通知",
    ] {
    if raw.strip_prefix(subject) is Some(rest) {
      status = rest.trim_start(chars=":： \t\r\n\u{00a0}\u{3000}").to_owned()
      break
    }
  }
  status == "已截止" ||
  [
    "已截止（", "已截止(", "已截止，", "已截止 ", "停止接收作品",
    "征集已结束", "报名与投稿通道已关闭", "投稿通道已关闭",
    "已经提前关闭投稿", "已提前关闭投稿", "投稿已关闭", "投稿已截止",
    "已关闭投稿", "已停止投稿", "赛事已取消", "比赛已取消", "该赛事已取消",
    "暂停接收新稿", "作品提交入口已关闭", "作品征集已结束",
    "已停止收件", "赛事取消，停止提交", "报名与作品提交均已结束",
    "作品提交已经截止",
  ].any(marker => status.has_prefix(marker))
}

///|
fn invalid_deadline_reason(comp : Competition) -> String {
  "截止日期缺失或格式无效：" + comp.deadline_date
}

///|
fn deadline_metadata_issue(c : Competition) -> String {
  if !valid_target_deadline(c) {
    invalid_deadline_reason(c)
  } else {
    deadline_conflict(c)
  }
}

///|
fn deadline_evidence_issue(c : Competition, stage : String) -> String {
  if closed_target(c) {
    "投稿已关闭：" + c.status
  } else if tentative_deadline(stage) ||
    text_has_unverified_marker(stage + "|" + c.prize + "|" + c.note) {
    "数据未核实：deadline/奖金/note 里有未核实标记"
  } else {
    ""
  }
}

///|
/// 单行核验：截止格式与有效期 → 未核实标记 → 核验过期。
/// 全过才算已核实。
pub fn row_verdict(c : Competition, today : Int32) -> RowVerdict {
  row_verdict_for_stage(c, today, c.deadline_date, primary_deadline_text(c))
}

///|
fn row_verdict_for_stage(
  c : Competition,
  today : Int32,
  date : String,
  stage : String,
) -> RowVerdict {
  let failed = {
    competition: c.name,
    verified: false,
    reason: "",
    provenance: None,
  }
  let metadata = deadline_metadata_issue(c)
  if metadata != "" {
    return { ..failed, reason: metadata, }
  }
  let clock = match stage_deadline_clock(date, stage) {
    Ok(value) => value
    Err(reason) => return { ..failed, reason, }
  }
  if date != "" && local_deadline_day(date, clock) < today {
    return { ..failed, reason: "已过截止：" + date, }
  }
  let evidence = deadline_evidence_issue(c, stage)
  if evidence != "" {
    return { ..failed, reason: evidence, }
  }
  let verified = date_to_days(c.verified_at)
  if !is_valid_date(c.verified_at) {
    return { ..failed, reason: "核验日期格式不对：" + c.verified_at, }
  }
  if verified > today {
    return {
      ..failed,
      reason: "核验日期晚于审计日：" + c.verified_at,
    }
  }
  if today - verified > STALE_DAYS {
    return {
      ..failed,
      reason: "核验过期：verified_at " +
      c.verified_at +
      " 距今 " +
      (today - verified).to_string() +
      " 天（超过 30 天）",
    }
  }
  { ..failed, verified: true, provenance: Some((Json(c).stringify(), today)), }
}

///|
const BEIJING_OFFSET_MS : UInt64 = 28800000UL

///|
// Pull a one- or two-digit clock component, leaving its unit or delimiter.
fn take_clock_number(text : String) -> (Int32, String)? {
  let digits = text.iter().take_while(c => c.is_ascii_digit()).to_array()
  if digits.is_empty() || digits.length() > 2 {
    return None
  }
  let value = digits.fold(init=0, (n, ch) => n * 10 + digit_value(ch))
  Some((value, text.clamped_view(start=digits.length()).to_owned()))
}

///|
fn parse_clock(time : String) -> (Int32, String)? {
  if time.strip_prefix("零点") is Some(rest) {
    return Some((0, rest.to_owned()))
  }
  guard take_clock_number(time) is Some((hour, separator)) else { return None }
  let chinese = separator.has_prefix("时") || separator.has_prefix("点")
  if !chinese && !separator.has_prefix(":") {
    return None
  }
  let minutes_text = separator.clamped_view(start=1).trim_start().to_owned()
  let (minute, tail) = match take_clock_number(minutes_text) {
    Some(parts) => parts
    None => if chinese { (0, minutes_text) } else { return None }
  }
  let (second, suffix) = if chinese {
    if tail.strip_prefix("分") is Some(after_minutes) {
      let remaining = after_minutes.trim_start().to_owned()
      match take_clock_number(remaining) {
        Some((n, seconds_unit)) if seconds_unit.has_prefix("秒") =>
          (n, seconds_unit.clamped_view(start=1).to_owned())
        _ => (0, remaining)
      }
    } else {
      (0, tail)
    }
  } else if tail.strip_prefix(":") is Some(after_minutes) {
    guard take_clock_number(after_minutes.to_owned()) is Some(parts) else {
      return None
    }
    parts
  } else {
    (0, tail)
  }
  if (hour < 24 && minute < 60 && second < 60) ||
    (hour == 24 && minute == 0 && second == 0) {
    Some((hour * 3600 + minute * 60 + second, suffix))
  } else {
    None
  }
}

///|
fn zero_zone_label(text : String) -> String? {
  for label in ["UTC", "GMT"] {
    if text.strip_prefix(label) is Some(rest) &&
      !rest.iter().next().map(c => c.is_ascii_alphabetic()).unwrap_or(false) {
      return Some(rest.to_owned())
    }
  }
  None
}

///|
// The offset is local source time minus UTC, in seconds.
fn numeric_zone_shift(text : String) -> (Int32, String)? {
  let sign = if text.has_prefix("+") { 1 } else { -1 }
  let digits = text.clamped_view(start=1).to_owned()
  guard digits.length() >= 4 &&
    take_clock_number(digits.clamped_view(end=2).to_owned()) is Some((hour, "")) else {
    return None
  }
  let tail = digits.clamped_view(start=2).to_owned()
  let tail = tail.strip_prefix(":").map(s => s.to_owned()).unwrap_or(tail)
  guard take_clock_number(tail.clamped_view(end=2).to_owned())
    is Some((minute, "")) &&
    tail.length() >= 2 &&
    hour <= 14 &&
    minute < 60 &&
    (hour != 14 || minute == 0) else {
    return None
  }
  let rest = tail.clamped_view(start=2).to_owned()
  if rest
    .iter()
    .next()
    .map(c => c.is_ascii_digit() || c == ':')
    .unwrap_or(false) {
    return None
  }
  Some((sign * (hour * 3600 + minute * 60), rest))
}

///|
const DEADLINE_ZONE_SEPARATORS = "（()） \t\r\n\u{00a0}\u{3000}，,"

///|
fn take_deadline_zone(text : String) -> Result[(Int32, String)?, Unit] {
  let labelled = zero_zone_label(text)
  let raw = labelled.unwrap_or(text).trim_start().to_owned()
  if raw.has_prefix("+") || raw.has_prefix("-") {
    guard numeric_zone_shift(raw) is Some(value) else { return Err(()) }
    return Ok(Some(value))
  }
  if labelled is Some(rest) {
    return Ok(Some((0, rest)))
  }
  if text.strip_prefix("北京时间") is Some(rest) {
    return Ok(Some((28800, rest.to_owned())))
  }
  if text.has_prefix("Z") || text.has_prefix("z") {
    let rest = text.clamped_view(start=1).to_owned()
    if rest.is_empty() ||
      rest
      .iter()
      .next()
      .map(c => DEADLINE_ZONE_SEPARATORS.contains_char(c))
      .unwrap_or(false) {
      return Ok(Some((0, rest)))
    }
  }
  Ok(None)
}

///|
priv struct DeadlineClock {
  milliseconds : Int32
  sub_millisecond : Bool
  end_of_source_day : Bool
}

///|
// Keep the fractional boundary exact for an integer-millisecond audit clock.
fn deadline_reached(clock : DeadlineClock, elapsed : Int64) -> Bool {
  let limit = clock.milliseconds.to_int64()
  elapsed > limit || (elapsed == limit && !clock.sub_millisecond)
}

///|
// A date with a malformed or unknown explicit clock is distinct from a date-only rule.
fn stage_deadline_clock(
  date : String,
  stage : String,
) -> Result[DeadlineClock?, String] {
  guard deadline_date_and_suffix(stage) is Some((stated, suffix)) &&
    stated == date else {
    return Ok(None)
  }
  let iso = suffix.has_prefix("T") || suffix.has_prefix("t")
  let error = "截止时刻或时区无效：" + stage
  let mut time = (if iso {
      suffix.clamped_view(start=1).to_owned()
    } else {
      suffix
    })
    .replace_all(old="：", new=":")
    .trim_start(chars="（( \t\n\r\u{00a0}\u{3000}")
    .to_owned()
  let mut prefix_zone : Int32? = None
  if zero_zone_label(time) is Some(rest) {
    prefix_zone = Some(0)
    time = rest.trim_start(chars=": \t").to_owned()
  } else if time.strip_prefix("北京时间") is Some(rest) {
    prefix_zone = Some(28800)
    time = rest.trim_start(chars=":（( \t\n\r\u{00a0}\u{3000}").to_owned()
  }
  let explicit = iso ||
    prefix_zone is Some(_) ||
    time.has_prefix("零点") ||
    time.iter().next().map(c => c.is_ascii_digit()).unwrap_or(false)
  if !explicit {
    return Ok(None)
  }
  guard parse_clock(time) is Some((seconds, suffix)) else { return Err(error) }
  let mut rest = suffix
  let mut milliseconds = 0
  let mut sub_millisecond = false
  if iso && rest.strip_prefix(".") is Some(fraction) {
    let clock_digits = time
      .iter()
      .take_while(c => c.is_ascii_digit() || c == ':')
    let digits = fraction.iter().take_while(c => c.is_ascii_digit()).to_array()
    if digits.is_empty() || clock_digits.filter(c => c == ':').count() != 2 {
      return Err(error)
    }
    for i in 0..<digits.length() {
      let value = digit_value(digits[i])
      if i < 3 {
        milliseconds += value * [100, 10, 1][i]
      } else if value != 0 {
        sub_millisecond = true
      }
    }
    if seconds == 86400 && (milliseconds != 0 || sub_millisecond) {
      return Err(error)
    }
    rest = fraction.clamped_view(start=digits.length()).to_owned()
  }
  let mut zone = prefix_zone
  let mut seen_suffix_zone = false
  while true {
    let tail = rest.trim_start(chars=DEADLINE_ZONE_SEPARATORS).to_owned()
    match take_deadline_zone(tail) {
      Err(_) => return Err(error)
      Ok(Some((shift, suffix))) => {
        if zone is Some(previous) && previous != shift {
          return Err(error)
        }
        zone = Some(shift)
        seen_suffix_zone = true
        rest = suffix
      }
      Ok(None) => {
        if !seen_suffix_zone &&
          (
            iso ||
            tail
            .iter()
            .next()
            .map(c => c.is_ascii_alphabetic() || c == ':')
            .unwrap_or(false)
          ) {
          return Err(error)
        }
        break
      }
    }
  }
  let shift = zone.unwrap_or(28800)
  Ok(
    Some({
      milliseconds: (seconds + 28800 - shift) * 1000 + milliseconds,
      sub_millisecond,
      end_of_source_day: !iso && shift == 28800 && seconds == 86400,
    }),
  )
}

///|
fn local_deadline_day(date : String, clock : DeadlineClock?) -> Int32 {
  let day = date_to_days(date)
  guard clock is Some(value) && !value.end_of_source_day else { return day }
  let milliseconds = value.milliseconds
  day +
  milliseconds / 86400000 -
  (if milliseconds < 0 && milliseconds % 86400000 != 0 { 1 } else { 0 })
}

///|
/// Audit a row at a UTC timestamp using the recorded Asia/Shanghai deadline.
pub fn row_verdict_at(c : Competition, now_ms : UInt64) -> RowVerdict {
  let beijing_ms = now_ms + BEIJING_OFFSET_MS
  let today = today_days(beijing_ms)
  let row = row_verdict(c, today)
  let prior_days = today.to_int64() - date_to_days(c.deadline_date).to_int64()
  let elapsed = prior_days * 86400000L +
    (beijing_ms % 86400000UL).to_int().to_int64()
  if row.verified &&
    stage_deadline_clock(c.deadline_date, primary_deadline_text(c))
    is Ok(Some(cutoff)) &&
    deadline_reached(cutoff, elapsed) {
    { ..row, verified: false, reason: "已过截止：" + c.deadline, }
  } else {
    row
  }
}

///|
/// 单个投稿包认证：无 P0、首次发布资格已核实、材料无缺口、台账已核实且未过期，条件全满足
/// 才算可提交；否则逐项写清拒绝原因。
pub fn certify_pack(
  work : Work,
  comp : Competition,
  conflicts : Array[Conflict],
  row : RowVerdict,
) -> PackVerdict {
  let blockers = pack_blockers(work, comp, conflicts)
  let pack = assemble_pack(work, comp, !blockers.is_empty())
  let reasons : Array[String] = []
  if !same_entry(row.competition, comp.name) {
    reasons.push(
      "核验结果与投稿目标不匹配：" +
      row.competition +
      " / " +
      comp.name,
    )
  }
  if work.submitted_to.any(name => same_entry(name, comp.name)) {
    reasons.push("台账已登记投稿，不重复提交")
  }
  let scope = scope_issue(work, comp)
  if scope != "" {
    reasons.push(scope)
  }
  for message in blockers {
    reasons.push("P0 冲突：" + message)
  }
  if comp.requires_first_publish {
    if row.provenance is Some((_, audited_day)) &&
      is_valid_date(work.first_public_date) &&
      date_to_days(work.first_public_date) > audited_day {
      reasons.push(
        "首次发布待核实：首次公开日期晚于审计日 " +
        work.first_public_date,
      )
    }
    let (level, reason) = first_publish_decision(work, comp)
    if level == "P1" {
      reasons.push(reason)
    }
  }
  if comp.requires_no_prior_entry {
    let (level, reason) = no_prior_entry_decision(work, comp)
    if level == "P1" {
      reasons.push(reason)
    }
  }
  let new_work = new_work_issue(work, comp)
  if !new_work.is_empty() {
    reasons.push(new_work)
  }
  if pack.gaps.length() > 0 {
    reasons.push("材料缺口 " + pack.gaps.length().to_string() + " 项")
  }
  let materials_issue = material_list_issue(comp, check_duplicates=false)
  if materials_issue != "" {
    reasons.push(materials_issue)
  }
  if !row.verified {
    reasons.push("数据未核实/已过期，拒绝认证：" + row.reason)
  } else {
    if !(row.provenance is Some((rule, _)) && rule == Json(comp).stringify()) {
      reasons.push("核验记录与当前规则版本不符，须重新核验")
    }
    let metadata = deadline_metadata_issue(comp)
    if metadata != "" {
      reasons.push(metadata)
    }
    let primary = primary_deadline_text(comp)
    if stage_deadline_clock(comp.deadline_date, primary) is Err(reason) {
      reasons.push(reason)
    }
    let evidence = deadline_evidence_issue(comp, primary)
    if evidence != "" {
      reasons.push(evidence)
    }
  }
  {
    work: work.name,
    competition: comp.name,
    certifiable: reasons.length() == 0,
    blocked: pack.blocked,
    reasons,
  }
}

///|
/// 台账使用固定字段/行序的 JSON，保留字段、列表与条目的边界。
pub fn manifest_canonical(
  comps : Array[Competition],
  works : Array[Work],
) -> String {
  Json([Json("sai-bu-ledger-v2"), Json(comps), Json(works)]).stringify()
}

///|
/// 全链路预检：validate → 逐行核验 → 冲突检测 → 投稿包认证 → 撞期提醒。
/// 用 UTC 时间戳核对北京时间截止时刻。历史复盘可传 date_only=true 按日核验。
pub fn preflight(
  comps : Array[Competition],
  works : Array[Work],
  now_ms : UInt64,
  date_only~ : Bool = false,
) -> PreflightReport {
  let beijing_ms = now_ms + BEIJING_OFFSET_MS
  let today = today_days(beijing_ms)
  let issues = validate_data(comps, works)
  let names = competition_name_counts(comps)
  let rows = comps.map(comp => {
    if names.get(canonical_entry(comp.name)).unwrap_or(0) > 1 {
      {
        competition: comp.name,
        provenance: None,
        verified: false,
        reason: "同一赛事有多条台账规则，须先核对：" +
        comp.name,
      }
    } else if date_only {
      row_verdict(comp, today)
    } else {
      row_verdict_at(comp, now_ms)
    }
  })
  let packs : Array[PackVerdict] = []
  let mut certifiable = 0
  let mut blocked = 0
  for wi in 0..<works.length() {
    let w = works[wi]
    for ci in 0..<comps.length() {
      let v = certify_pack(w, comps[ci], [], rows[ci])
      if v.certifiable {
        certifiable = certifiable + 1
      }
      if v.blocked {
        blocked = blocked + 1
      }
      packs.push(v)
    }
  }
  {
    today: today_string(beijing_ms),
    validate_issues: issues,
    rows,
    packs,
    collisions: collision_dates(comps),
    certifiable_count: certifiable,
    blocked_count: blocked,
    manifest_hash: sha256_hex(manifest_canonical(comps, works)),
  }
}

///|
#derive(ToJson)
pub(all) struct PreflightPackChange {
  work : String
  competition : String
  before : PackVerdict?
  after : PackVerdict?
}

///|
#derive(ToJson)
pub(all) struct PreflightComparison {
  before_date : String
  after_date : String
  before_manifest : String
  after_manifest : String
  changes : Array[PreflightPackChange]
}

///|
pub suberror PreflightComparisonError {
  InvalidReport(String)
}

///|
fn snapshot_pack(row : PackVerdict) -> PackVerdict {
  { ..row, reasons: row.reasons.copy(), }
}

///|
fn index_report_packs(
  report : PreflightReport,
) -> Map[(String, String), PackVerdict] raise PreflightComparisonError {
  let index = Map([])
  for row in report.packs {
    let key = (row.work, row.competition)
    if index.contains(key) {
      raise InvalidReport(
        "duplicate pack on " +
        report.today +
        ": " +
        row.work +
        " / " +
        row.competition,
      )
    }
    index[key] = row
  }
  index
}

///|
/// Compare valid reports by work and competition, preserving removals and
/// additions. Changes include a new reason even if the status is unchanged.
/// Both manifest hashes are retained to identify the compared snapshots.
pub fn compare_preflight_reports(
  before : PreflightReport,
  after : PreflightReport,
) -> PreflightComparison raise PreflightComparisonError {
  for report in [before, after] {
    if !report.validate_issues.is_empty() {
      raise InvalidReport("invalid ledger on " + report.today)
    }
  }
  let previous = index_report_packs(before)
  let next = index_report_packs(after)
  let changes : Array[PreflightPackChange] = []
  for row in before.packs {
    let after_row = next.get((row.work, row.competition))
    if after_row is Some(current) &&
      current.blocked == row.blocked &&
      current.certifiable == row.certifiable &&
      current.reasons == row.reasons {
      continue
    }
    changes.push({
      work: row.work,
      competition: row.competition,
      before: Some(snapshot_pack(row)),
      after: after_row.map(snapshot_pack),
    })
  }
  for row in after.packs {
    if !previous.contains((row.work, row.competition)) {
      changes.push({
        work: row.work,
        competition: row.competition,
        before: None,
        after: Some(snapshot_pack(row)),
      })
    }
  }
  {
    before_date: before.today,
    after_date: after.today,
    before_manifest: before.manifest_hash,
    after_manifest: after.manifest_hash,
    changes,
  }
}
