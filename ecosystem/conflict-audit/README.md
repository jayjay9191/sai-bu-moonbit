# 赛簿冲突审计

把赛簿的规则结果归集为每个目标一条判断，按调用方给定顺序返回，并保留理由。存在 P0 时为 `Blocked`，只存在其他冲突时为 `Review`，无冲突时为 `Clear`。重复或空白目标会在审计开始前报错。

模块依赖赛簿 0.3.6。调用方传入作品事实和目标规则。这个接口负责已有的冲突规则，截止、材料与资格仍可由赛簿本体的完整预检检查。

```sh
moon test --target native
moon test --target js
moon test --target wasm-gc
moon run example
```

示例复用赛簿规则，核对一个已登记其他全国比赛投稿的作品，分别输出阻断、待复核和无冲突。
