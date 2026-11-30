# 赛簿冲突检测

在准备多场赛事时，检查日程是否重叠、同日任务是否超额，以及材料是否被互斥占用。输入由调用方映射为同一地方日历的分钟索引。索引 0 对应约定起点当天 00:00，范围须为非负数。

| API | 判断依据 |
| --- | --- |
| `overlaps(slots)` | 按开始时间排序后只检查潜在相交的区间，返回两项赛程的重叠区间。区间首闭尾开。 |
| `daily_overloads(slots, timing, capacity)` | 分开检查开始日与截止日。仅返回超过容量的日期，缺少截止时间的赛事不计入截止日。 |
| `material_conflicts(claims)` | 同一材料分给两个目标，且至少一方要求独占时返回冲突。允许纯共享。 |

空输入返回空结果。重复目标、空时间窗和重复材料登记都有结构化错误。

子包源码随 [赛簿仓库](https://github.com/jayjay9191/sai-bu-moonbit) 提供，子包无外部依赖。克隆仓库后从本目录运行：

```sh
moon test --target native
moon test --target js
moon test --target wasm-gc
moon run --target js example
```

示例展示两场比赛重叠 60 分钟、同日截止超过容量，以及独占演示视频引发的冲突。