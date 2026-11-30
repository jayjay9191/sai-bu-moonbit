///|
fn main {
  let agenda : Array[@detect.Slot] = [
    { target: "城市赛", starts_at: 540, ends_at: 660, deadline: Some(720), },
    { target: "开放赛", starts_at: 600, ends_at: 690, deadline: Some(900), },
  ]
  let overlaps = @detect.overlaps(agenda) catch {
    _ => abort("invalid demo schedule")
  }
  for match_ in overlaps {
    println(
      "时间重叠 | \{match_.first} / \{match_.second} | \{match_.ends_at - match_.starts_at} 分钟",
    )
  }
  let loads = @detect.daily_overloads(agenda, Deadline, 1) catch {
    _ => abort("invalid demo capacity")
  }
  for load in loads {
    println("同日超额 | 第 \{load.day} 天 | \{load.targets.length()} 项")
  }
  let clashes = @detect.material_conflicts([
    { material: "原始演示视频", target: "城市赛", exclusive: true, },
    { material: "原始演示视频", target: "开放赛", exclusive: false, },
  ]) catch {
    _ => abort("invalid demo material")
  }
  for clash in clashes {
    println(
      "材料冲突 | \{clash.material} | \{clash.first} / \{clash.second}",
    )
  }
}
