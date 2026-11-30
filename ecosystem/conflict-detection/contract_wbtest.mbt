///|
fn slot(target : String, starts_at : Int32, ends_at : Int32) -> Slot {
  { target, starts_at, ends_at, deadline: None, }
}

///|
fn claim(material : String, target : String, exclusive : Bool) -> Claim {
  { material, target, exclusive, }
}

///|
test "empty schedule has no intervals" {
  assert_true(overlaps([]).is_empty())
}

///|
test "adjacent windows share no minute" {
  assert_true(overlaps([slot("a", 60, 120), slot("b", 120, 180)]).is_empty())
}

///|
test "one minute at the boundary is counted" {
  let row = overlaps([slot("a", 60, 120), slot("b", 119, 180)])[0]
  assert_eq((row.starts_at, row.ends_at), (119, 120))
}

///|
test "interval spans midnight in the same calendar" {
  let row = overlaps([slot("a", 1435, 1450), slot("b", 1440, 1500)])[0]
  assert_eq((row.starts_at, row.ends_at), (1440, 1450))
}

///|
test "contained interval determines the intersection end" {
  let row = overlaps([slot("outer", 0, 120), slot("inner", 10, 20)])[0]
  assert_eq(
    (row.first, row.second, row.starts_at, row.ends_at),
    ("outer", "inner", 10, 20),
  )
}

///|
test "ties are sorted by target without mutating input" {
  let source = [slot("z", 0, 60), slot("a", 0, 30)]
  let row = overlaps(source)[0]
  assert_eq((row.first, row.second, source[0].target), ("a", "z", "z"))
}

///|
test "long window overlaps both disjoint short windows" {
  let rows = overlaps([
    slot("wide", 0, 100),
    slot("one", 2, 6),
    slot("two", 7, 10),
  ])
  assert_eq(rows.map(row => row.second), ["one", "two"])
}

///|
test "invalid and reversed intervals are rejected" {
  assert_true(
    (Ok(overlaps([slot("a", 50, 50)])) catch { e => Err(e) })
    is Err(InvalidSlot("a")),
  )
  assert_true(
    (Ok(overlaps([slot("b", 50, 20)])) catch { e => Err(e) })
    is Err(InvalidSlot("b")),
  )
}

///|
test "negative start and deadline are rejected" {
  assert_true(
    (Ok(overlaps([slot("a", -1, 30)])) catch { e => Err(e) })
    is Err(InvalidSlot("a")),
  )
  let invalid = { ..slot("b", 1, 30), deadline: Some(-1), }
  assert_true(
    (Ok(daily_overloads([invalid], Deadline, 1)) catch { e => Err(e) })
    is Err(InvalidSlot("b")),
  )
}

///|
test "duplicate schedule identities are rejected" {
  assert_true(
    (Ok(overlaps([slot("a", 1, 4), slot("a", 5, 6)])) catch { e => Err(e) })
    is Err(DuplicateTarget("a")),
  )
}

///|
test "empty day index is a valid no conflict case" {
  assert_true(daily_overloads([], Start, 1).is_empty())
}

///|
test "exactly at capacity remains clear" {
  assert_true(
    daily_overloads([slot("a", 1, 2), slot("b", 3, 4)], Start, 2).is_empty(),
  )
}

///|
test "starts on different sides of midnight stay separate" {
  assert_true(
    daily_overloads([slot("a", 1439, 1450), slot("b", 1440, 1455)], Start, 1).is_empty(),
  )
}

///|
test "deadline mode ignores missing dates and uses deadline day" {
  let items = [
    { ..slot("z", 0, 1), deadline: Some(1450), },
    { ..slot("a", 1, 2), deadline: Some(1460), },
    slot("unstated", 1, 10),
  ]
  let rows = daily_overloads(items, Deadline, 1)
  assert_eq(rows.map(row => (row.day, row.targets)), [(1, ["a", "z"])])
}

///|
test "daily output is independent of day insertion order" {
  let rows = daily_overloads(
    [
      slot("a", 2880, 2920),
      slot("b", 2890, 2950),
      slot("c", 3, 8),
      slot("d", 6, 12),
    ],
    Start,
    1,
  )
  assert_eq(rows.map(row => row.day), [0, 2])
}

///|
test "nonpositive capacity and blank target are explicit errors" {
  assert_true(
    (Ok(daily_overloads([], Start, 0)) catch { e => Err(e) })
    is Err(InvalidCapacity(0)),
  )
  assert_true(
    (Ok(daily_overloads([slot(" ", 0, 1)], Start, 1)) catch { e => Err(e) })
    is Err(InvalidSlot(" ")),
  )
}

///|
test "independent material IDs do not conflict" {
  assert_true(
    material_conflicts([claim("file-a", "a", true), claim("file-b", "b", true)]).is_empty(),
  )
}

///|
test "empty or purely shared claims are allowed" {
  assert_true(material_conflicts([]).is_empty())
  assert_true(
    material_conflicts([claim("video", "a", false), claim("video", "b", false)]).is_empty(),
  )
}

///|
test "earlier exclusive claim blocks later shares" {
  let row = material_conflicts([
      claim("video", "a", true),
      claim("video", "b", false),
    ])[0]
  assert_eq((row.material, row.first, row.second), ("video", "a", "b"))
}

///|
test "later exclusive claim blocks earlier shares" {
  let rows = material_conflicts([
    claim("video", "a", false),
    claim("video", "b", false),
    claim("video", "c", true),
  ])
  assert_eq(rows.map(row => (row.first, row.second)), [("a", "c"), ("b", "c")])
}

///|
test "exclusive claims report each unordered conflict once" {
  let rows = material_conflicts([
    claim("video", "a", true),
    claim("video", "b", true),
    claim("video", "c", true),
  ])
  assert_eq(rows.map(row => (row.first, row.second)), [
    ("a", "b"),
    ("a", "c"),
    ("b", "c"),
  ])
}

///|
test "different materials held by the same target are allowed" {
  assert_true(
    material_conflicts([claim("slide", "a", true), claim("video", "a", true)]).is_empty(),
  )
}

///|
test "duplicate pair and blank material claims are rejected" {
  assert_true(
    (Ok(
      material_conflicts([claim("video", "a", false), claim("video", "a", true)]),
    ) catch {
      e => Err(e)
    })
    is Err(DuplicateClaim("video", "a")),
  )
  assert_true(
    (Ok(material_conflicts([claim(" ", "a", true)])) catch { e => Err(e) })
    is Err(InvalidClaim(" ", "a")),
  )
}

///|
test "sorted overlap scan agrees with independent minute occupancy counts" {
  let slots : Array[Slot] = []
  for i in 0..<40 {
    let starts_at = i * 13 % 31
    slots.push(slot(i.to_string(), starts_at, starts_at + 1 + i % 9))
  }
  let rows = overlaps(slots)
  let mut expected = 0
  // Count pairs by probing individual minutes, without the production sort or interval bounds formula.
  for i in 0..<slots.length() {
    for j in (i + 1)..<slots.length() {
      let a = slots[i]
      let b = slots[j]
      let mut shared = 0
      for minute in 0..<40 {
        if a.starts_at <= minute &&
          minute < a.ends_at &&
          b.starts_at <= minute &&
          minute < b.ends_at {
          shared += 1
        }
      }
      if shared > 0 {
        expected += 1
        let hits = rows.filter(row => {
          (row.first == a.target && row.second == b.target) ||
          (row.first == b.target && row.second == a.target)
        })
        assert_eq(hits.length(), 1)
        assert_eq(hits[0].ends_at - hits[0].starts_at, shared)
      }
    }
  }
  assert_eq(rows.length(), expected)
}
