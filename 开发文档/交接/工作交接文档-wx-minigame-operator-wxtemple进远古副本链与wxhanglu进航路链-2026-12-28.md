# 工作交接文档 · wxtemple进远古副本链与wxhanglu进航路链 · 2026-12-28

> 会话：开发体
> 上一份：`工作交接文档-wx-minigame-operator-统一画面判定收束与弹窗处置单出口及选角链1至8号-2026-12-28.md`
> 活跃待办唯一入口：`开发文档/待办/待办清单.md`（本文件不另起待办表）

## 一、版本状态

- 本会话改动已提交、打 tag **v1.7.0** 并 push 到 GitHub（上一 tag v1.6.0，按用户指示「中间一位数字+1」）。`plugin.json` 从 1.6.0 升到 **1.7.0**，`README.md` 当前主包、主档 §1.3、`开发文档/历史/版本详录.md` 同步。
- 版本口径：新增两个进本脚本（`wxtemple.ps1`、`wxhanglu.ps1`）与两个 OCR 任务（`dungeontitle`、`squadtitle`），用法是新增、不改既有调用 → **MINOR**（1.6.0 → 1.7.0）。
- **未执行 `deploy.ps1 -Apply`**：货架与已安装副本仍是旧部署，操作员新会话仍加载旧副本；需要发版时另跑发布脚本。

## 二、本次完成

### 1. `wxtemple.ps1` 进远古副本链（堕落圣殿 / 帝国试验场 / 暗精灵遗迹）

- 主流程（仿 `wxabyss.ps1`，坐标全部出自 `coords.md`，零新增标定）：主城 → 冒险(936,664) → 副本(843,563) → 远古副本 tab(70,231) → `-Dungeon` 选卡 → OCR 轮询 `dungeontitle` → 开始战斗(948,592) → 链尾 `auto` 委托 `wxautoensure` 开自动并复验 `AUTO_ENSURED`。
- 参数：`-Pid2 n`（默认 0）、`-Dungeon temple|empire|ruins`（默认 `temple`）、`-PopupWaitSec`（默认 10）、`-GapSec`（默认 1.5）。卡片表：`temple`=堕落圣殿 (419,348)、`empire`=帝国试验场 (421,208)、`ruins`=暗精灵遗迹 (880,208)。
- OCR 任务 `dungeontitle`（`_wxcore.ps1`，`kind='raw'`，区域 (470,126)-(660,176)，F=8）：只读弹窗中上方标题行原文，不判 HIT；脚本按 `-Dungeon` 期望副本名比对（`Contains` 或 `Test-WxKwHit`）。
- 容错（用户 2026-12-28 定「容错都改成容 2」）：4 字容 2 → `MinHit=2`（堕落圣殿），5 字容 2 → `MinHit=3`（帝国试验场 / 暗精灵遗迹）。
- 输出与退出码：`DUNGEON_POPUP=HIT dungeon=<key> name=<名> raw=[...]` → `DUNGEON_ENTER=DONE dungeon=... target=(x,y)`，exit 0；`DUNGEON_ENTER=FAIL reason=POPUP_TIMEOUT` 截 `%TEMP%\wx-verify\dungeon_popup_timeout.png` 并 exit 2（未点开始战斗、未消耗体力）；auto 失败透传 exit 3；尺寸/前台/OCR 环境错 exit 7。
- 已知边界：导航三击按固定 `GapSec` 等待，不另作页面 OCR；防呆依赖点卡后的 `dungeontitle` 确认。开始战斗消耗 7 体力或当日远古免费首把，属本链任务目的。

### 2. `wxhanglu.ps1` 进航路链（邦庄航路 · 小队突击）

- 用户拍板用**单独脚本**（不塞进 `wxtemple.ps1` 加参数）：两条链从第 3 步分叉，圣殿走「远古副本 tab → 三张卡 → 开始战斗(948,592)」，航路走「邦庄航路(70,506) → 小队突击(986,637) → 开始游戏(572,586)」，弹窗标题也不是同一类；单独一个与 `wxabyss` / `wxbaoku` / `wxtemple` 粒度一致。
- 主流程：主城 → 冒险(936,664) → 副本(843,563) → 邦庄航路(70,506) → 小队突击(986,637) → OCR 轮询 `squadtitle` → 开始游戏(572,586) → 链尾 `auto` 开自动并复验 `AUTO_ENSURED`。参数 `-Pid2`、`-PopupWaitSec`（默认 10）、`-GapSec`（默认 1.5）；弹窗空位（+号）不加队友。
- OCR 任务 `squadtitle`（`_wxcore.ps1`，`kind='raw'`，区域 (470,126)-(660,176)，F=8）：只读弹窗中上方标题行原文「小队突击」，脚本按「小队突击」比对（容 2 字 → `MinHit=2`）。
- 标定（用户「游戏开着，缩放设计尺寸，截图去量」）：实机设计尺寸 1138×708 截图量得标题文字亮像素 bbox x=521..619、y=145..167（宽 98 高 22）；沿用与 `dungeontitle` 同一标题带 (470,126)-(660,176)，F6/F8/F10 均原样读出「小队突击」，取 F8。⚠ 框不能收太紧：试过 (510,135)-(630,175) 读成乱码（贴边丢字）。
- 输出与退出码：`HANGLU_POPUP=HIT raw=[...]` → `HANGLU_ENTER=DONE target=(572,586)`，exit 0；`HANGLU_ENTER=FAIL reason=POPUP_TIMEOUT` 截 `hanglu_popup_timeout.png` 并 exit 2（未点开始游戏、未消耗体力）；auto 失败 exit 3；环境错 exit 7。
- 已知边界：开始游戏消耗 10 体力/场；航路体力不足表现为结算后退回主城并弹体力弹窗（`wxgrind` 会 exit 5 `reason=STAMINA`），与圣殿退回副本列表（exit 2）不同。

### 3. 验证结果

- 离线 OCR：
  - `dungeontitle`：堕落圣殿 18/18 读「堕落圣殿」；帝国试验场 11/11 读「帝国试验场」；暗精灵遗迹 1/1 老样本 `c1_anjingling.png` 读「暗精灵迹」（少 1 字，靠容错命中）；负样本（远古副本列表页 / 结算 / 战斗 / 主城 / 福利页）读空或读不到任何副本名，三个名字互不串。
  - `squadtitle`：实机截图 `hanglu_live_01.png` 读「小队突击」；负样本（副本页 / 列表 / 远古三副本弹窗）读空或读成别的标题，与「小队突击」不共享 ≥2 字。
- 实机（2026-12-28，WeChatAppEx pid=28880，客户区 1138×708）：

| 次序 | 命令 | 关键输出 | 结果 |
|---|---|---|---|
| 1 | `wxtemple.ps1 -Pid2 28880`（默认 temple） | 客户区 FIX 1009×652→1138×708；导航四击 → `DUNGEON_POPUP=HIT dungeon=temple name=堕落圣殿 raw=[堕落圣殿]`；`AUTO_ENSURED elapsed=1.9s clicks=0` | exit 0；随后 `wxprobe` 见 `SCREEN=PAGE:BATTLE_ON`，战斗结束进结算 |
| 2 | `wxtemple.ps1 -Pid2 28880 -Dungeon ruins` | 导航四击 → `DUNGEON_POPUP=HIT dungeon=ruins name=暗精灵遗迹 raw=[暗精灵遗迹]`（完整读对）；`AUTO_ENSURED elapsed=2.7s clicks=0` | exit 0 |
| 3 | `wxtemple.ps1 -Pid2 28880 -Dungeon empire` | 导航四击 → `DUNGEON_POPUP=HIT dungeon=empire name=帝国试验场 raw=[帝国试验场]`；`AUTO_ENSURED elapsed=1.7s clicks=0` | exit 0 |
| 4 | `wxhanglu.ps1 -Pid2 28880` | 窗口先由 739×492 自动调回 1138×708（`Assert-WxDesignSize`）；导航四击 → `HANGLU_POPUP=HIT raw=[小队突击]`；autobtn 首次 OFF → 点一次自动战斗 → ON；`AUTO_ENSURED elapsed=3.1s clicks=1` | exit 0 |

- 三道闸：`devbom.ps1` 全仓 PASS；`wxdoclint.ps1` PASS；`doccheck.ps1` 0 违规；回归脚本 `regress-baseline-audit-20261103.ps1` exit 0。

### 4. 文档同步

- 包内：`SKILL.md`（脚本清单新增 `wxtemple.ps1`、`wxhanglu.ps1`）、`judges.md`（各页面身份表 + 新增 `dungeontitle` / `squadtitle` 两节）、`references/features/dungeon-runs.md`（堕落圣殿节与邦庄航路节各加固化入口段）。
- 包外：`开发文档/对照表-*`（`OCR=dungeontitle`、`OCR=squadtitle`、两个脚本行、`DUNGEON_*`/`HANGLU_*` 输出、`-Dungeon` 词条）、`开发文档/待办/待办清单.md`（#36 标「部分完成：三张卡进图实机各 exit 0，wxgrind 连刷未验」；新增 #37 `wxhanglu` 进航路链，标「部分完成：实机进图 exit 0，wxgrind 连刷未验」）。

## 三、认知沉淀（给下一轮的人）

1. **进本脚本按「链路」分家，不按「都在副本页」硬并**。圣殿与航路只共享前两击（冒险→副本），后面入口页、确认弹窗、开始按钮坐标全不同；合并成一个脚本只会多出一堆分支。以后再有新图入口，按同样粒度新起 `wx<图>.ps1`，复用 `_wxcore.Invoke-WxClick` + `Invoke-WxOcr` + 链尾 `auto` 即可。
2. **弹窗标题类判据统一口径**：只框弹窗中上方标题行原文（`kind='raw'`，只读不判，同 `pagetitle`/`dungeontitle`），容错比对放调用方（`Contains` 或 `Test-WxKwHit` 显式传 MinHit）；区域保持四边留白（(470,126)-(660,176) 同一标题带 F8 两任务通用），**不要贴字边收紧**——实测 (510,135)-(630,175) 会读成乱码。
3. **容错不是越宽越好**：当前远古三副本容 2 字（4 字 2 / 5 字 3）、小队突击容 2 字（MinHit=2）。名字间不共享字符，离线负样本无误命中；若将来新增名字相近的副本/弹窗，需重验互不串。
4. **实机小观察**：`wxhanglu` 那次进图时 autobtn 第一次读到 `OFF`（`自动战斗` 识别为「自动斗一」），`wxautoensure` 点了一次后复读 `ON`（「取消自动．．·」），属正常 OCR 噪声；`wxtemple` 三次进图时 autobtn 已 ON，`clicks=0`。`wxprobe` 遇到客户区 <1000 宽会拒读（window too small）；脚本入口的 `Assert-WxDesignSize` 都能自动调回 1138×708。
5. **样本缺口**：`squadtitle` 只有 1 张实机弹窗样本（2026-12-28）；暗精灵遗迹离线只有 1 张老样本，但同日实机已完整读出「暗精灵遗迹」。后续有截图可顺手补进离线验证集。
6. **待实机验收（下一步）**：`wxgrind.ps1 -AutoRetry` 连刷 3 场——圣殿（任选一张卡或默认 temple）与航路各 3 场，确认 `exit 2/6` 为零、航路体力耗尽走 exit 5 `reason=STAMINA` 属正常。当前 #36/#37 均只完成「进图实机」，连刷未验。

## 四、下一步

- 想升级回归基准图：本次未把实机截图纳入 `测试图片集/回归图片/`，如需要按 `skills/wx-dev` 标定流程由用户确认后移动并登记 `回归清单.md`。
- 发版：本轮只到 commit + tag + push；要生效请用户明确批准后跑 `skills/wx-dev/scripts/deploy.ps1 -Apply`，再复查 `[PASS]`。