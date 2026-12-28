# 功能模块 · 副本刷取流程（冥渊 / 堕落圣殿 / 邦庄航路）

> **目的**：用户说「刷深渊/冥渊」「刷圣殿」「刷航路」时的执行流程。
> **触发**：任务指令含对应副本关键词。
> **脚本**：wxclick / wxgrind / wxprobe（用法见 SKILL.md「任务→脚本速查」）。
> **坐标**：**本文件零坐标**——所有按钮/入口坐标一律查 `coords.md` 通用坐标表（唯一坐标入口），此处只写流程步骤与语义。
> **机制数值**（体力/邀请函/免费首把/刷新时间）：见 `game-mechanics.md`，本文件不重复。

## 通用流程骨架

进图 → **立即调 wxautoensure**（OCR 轮询，转场黑屏 UNKNOWN 自动继续，无需等加载；实测 2.0s 开启）→ wxgrind「再来一次」循环 → 结算。

## 冥渊模式（用户说「刷深渊/冥渊」）

```
选角 → 开始游戏 → 地图 → 冥渊（单次点击）
→ 确认「开启冥渊」变「冥渊模式」 → 选目标图（各魔域-3 坐标见 coords.md「冥渊模式选图」行）→ 开始战斗
→ 立即 wxautoensure → wxgrind 探针「再来一次」循环
```

**固化入口 `wxabyss.ps1`（2026-12-26 新增，暗之魔域单次实机走通：CHAOS HIT、链尾 auto 3.6s `AUTO_ENSURED`）**：从主城一条命令走到开自动——世界地图 → 冥渊 → 轮询 `chaostime`（`-ChaosWaitSec` 默认 15s）确认超时空页 → 开启冥渊 → `-Card` 选卡（`entrance3` / `flame` / `forest` / `entrance6` / `ice` / `dark`，默认 `dark`＝暗之魔域-3）→ 开始战斗 → 链尾 `auto` 在同一进程链立即调 `wxautoensure` 开自动并复验，读到 `AUTO_ENSURED` 才 exit 0（开不起来 exit 3）。**第一场的自动由 wxabyss 负责**；随后接 `wxgrind.ps1 -AutoRetry` 跑「再来一次」循环，第二场起的自动归 wxgrind 每轮 ensure。已知边界：`chaostime` 在开启冥渊前后都 HIT（同一页壳，区分不了开启与否）；「开启 → 六卡网格切换」「卡片 → 关卡详情弹窗」两段目前是固定 `-GapSec`（默认 1.5s）等待，慢转场若点空/点错，按熔断纪律停手截图，不自行加延时硬试；exit 0 代表点击与开自动都成功，但若体力/门票弹窗在点开始战斗后拦住入场，仍由 wxgrind 的资源分流 exit 5/2 裁定。

流程特有注意事项：

- 体力不足 7 仍可进最后一把（机制例外）；邀请函不足 20 进不去 → 按 `reason=TICKET` 换有票的图，不是收工（机制见 game-mechanics.md）。

## 堕落圣殿（远古副本）

```
开始游戏 → 冒险 → 副本 → 远古副本 → 堕落圣殿 → 开始战斗 → 立即 wxautoensure
→ wxgrind「再来一次」循环
```

（各步坐标见 coords.md：开始游戏/冒险/副本/远古副本/堕落圣殿/开始战斗各行。）

**固化入口 `wxtemple.ps1`（2026-12-28 新增，仿 wxabyss，待实机验收）**：从主城一条命令走到开自动——冒险 → 副本 → 远古副本 → `-Dungeon` 选卡（`temple` 堕落圣殿·默认 / `empire` 帝国试验场 / `ruins` 暗精灵遗迹）→ 轮询 `dungeontitle`（弹窗中上方标题行原文，`-PopupWaitSec` 默认 10s）比对目标副本名命中才继续 → 开始战斗 → 链尾 `auto` 同进程立即调 `wxautoensure` 开自动并复验，读到 `AUTO_ENSURED` 才 exit 0（开不起来 exit 3）。弹窗标题对不上或没读到时截 `dungeon_popup_timeout.png`、打 `DUNGEON_ENTER=FAIL reason=POPUP_TIMEOUT` 并 exit 2（未点开始战斗、未消耗体力）。点击间隔统一 `-GapSec`（默认 1.5s），每个坐标只点一次；**第一场的自动由 wxtemple 负责**，随后接 `wxgrind.ps1 -AutoRetry` 连刷（三张远古图都是冒险图，两栏结算）。

- 每天第一把免费（仅远古副本，机制见 game-mechanics.md）；体力不足点开始战斗只弹「体力 数量:N」。
- 结算按钮定位=通用法（coords.md「结算页两种版式」；按钮竖排，冒险图两栏 / 普通图三栏，见 game-mechanics.md「分类按入口二分」）；固化循环用 `wxgrind.ps1`（统一判定确认 + 可选自动扫描）。
- 体力不足时结算后直接退回副本列表（wxgrind 结算等待超时 = 正常结束）。

## 邦庄航路

```
冒险 → 副本 → 邦庄航路 → 小队突击 → 弹窗「开始游戏」→ 立即 wxautoensure
→ wxgrind「再来一次」循环
```

（坐标见 coords.md：冒险/副本/邦庄航路/小队突击/开始游戏各行。）

**固化入口 `wxhanglu.ps1`（2026-12-28 新增，仿 wxabyss / wxtemple，待实机验收）**：从主城一条命令走到开自动——冒险 → 副本 → 邦庄航路 → 小队突击 → 轮询 `squadtitle`（弹窗中上方标题行原文，`-PopupWaitSec` 默认 10s）比对「小队突击」（容 2 字）命中才继续 → 弹窗「开始游戏」→ 链尾 `auto` 同进程立即调 `wxautoensure` 开自动并复验，读到 `AUTO_ENSURED` 才 exit 0（开不起来 exit 3）。弹窗标题没读到或读错时截 `hanglu_popup_timeout.png`、打 `HANGLU_ENTER=FAIL reason=POPUP_TIMEOUT` 并 exit 2（未点开始游戏、未消耗体力）。点击间隔统一 `-GapSec`（默认 1.5s），每个坐标只点一次，弹窗空位（+号）不加队友；**第一场的自动由 wxhanglu 负责**，随后接 `wxgrind.ps1 -AutoRetry` 连刷（航路是冒险图，两栏结算）。

- 一场消耗 10 体力（见 game-mechanics.md），单房间 40~55s；小队突击弹窗空位（+号）可不加队友。
- **体力耗尽的表现与圣殿不同**（2026-11-01 实机，角色3）：点「再来一次」后**退回主城并弹「体力」详情弹窗**（显示剩余数量），`wxgrind` 判成 `STAMINA_POP` → `exit 5`。圣殿是退回副本列表、等结算超时 `exit 2`。两者都是正常结束，不是故障。
- **`exit 5` 有三种，看输出里的 `reason=` 分清**（务必分清：三种弹窗版式一模一样，只看颜色分不出，判错会把「门票不足」当「体力刷完」提前收工）：
  - `reason=TOOLTIP`：探针看到的绿色文字常常只是**资源道具说明页**（点到体力/邀请函数字就弹），脚本点空白关掉后继续刷，日志出现 `resource tooltip closed (#1)` 不必介入。
  - `reason=TICKET` ＝ 门票/邀请函不足（弹窗写「入场材料」）。**这是「该换图」，不是「今天刷完了」**，换成有票的图继续刷。
  - `reason=STAMINA` ＝ 真体力不足，收工。
  - `reason=UNKNOWN` ＝ OCR 没读出来（特效遮挡等），按体力不足保守停机，扫一眼弹窗标题再决定。
- **不要计算体力消耗**：要「刷完体力」就循环跑到停机为止，不要按算术预算提前收工。
- 「再来一次」两栏/三栏**均在第一栏（竖排最上）、位置相同不变**；扫描兜底在 `wxgrind` 内。

## 停止条件

- 圣殿/航路：体力不足弹窗；冥渊：邀请函不足或体力不足（判定见 game-mechanics.md）；
- 用户指令、熔断触发（见专家包 agent 定义）。
