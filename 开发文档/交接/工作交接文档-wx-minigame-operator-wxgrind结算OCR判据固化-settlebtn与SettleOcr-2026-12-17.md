# 工作交接文档 · wxgrind结算OCR判据固化-settlebtn与SettleOcr · 2026-12-17

> 会话：开发体
> 上一份：`工作交接文档-wx-minigame-operator-包内去角色信息与选角去判屏-2026-12-16.md`
> 活跃待办唯一入口：`开发文档/待办/待办清单.md`（本文件不另起待办表）

## 一、版本状态

- 源码改了 4 个脚本 + 3 处包内文档，**未改版本号、未 tag、未发版、未同步货架运行副本**，停在「待发版」。
- 三道闸：离线回归全绿（19/19 状态列零变化）、`wxdoclint` PASS、`doccheck` 0 违规；`devbom.ps1` 对 5 个改动脚本单件复核 PASS。
- 代码审查：本会话自审（见 §三.5 风险），未经 `wx-review` 会话复核。
- 实机：开关路径 4 场全过（§五）；旧路径在紫色场景不可用属探针老问题，已立待办 #35。
- 遗留待办：`待办清单.md` #35（探针紫场景误判根治 + 两张暗之魔域基准图）。

## 二、本次完成

起因：2026-12-16 实机刷暗之魔域时，`wxprobe` 在该紫场景对**战斗帧和结算页都稳定误报 `TOWER_PAGE`**，`wxgrind` 的进图判据（只认 `AUTO_ON/AUTO_OFF`）永不成立，连刷两回合各 `exit 2`；当日靠人肉「读结算按钮文字」循环刷完 12 把。本次把这条临时做法固化。

| 文件 | 改动 |
|---|---|
| `scripts/_wxcore.ps1` | ① `$script:WxOcrTasks` 新增 `settlebtn`（区域 (800,236)-(1016,410)，关键字「再来一次/返回城镇」，`minhit=3`，`boxes` 三档倍数，**不配 retry**）；② 新增 `Invoke-WxSettleProbe`，输出 `GOLD_DIALOG/STAMINA_POP/SETTLE_PAGE/AUTO_ON/AUTO_OFF/UNKNOWN/ERR` |
| `scripts/_wxflow.ps1` | `Wait-WxState` 新增 `-OcrJudge`，只替换状态来源，GOLD/STAMINA/UNKNOWN/深探分支与状态词表未动 |
| `scripts/wxgrind.ps1` | 新增 `-SettleOcr` 开关与 `Get-JudgeState`；等结算（`Wait-WxState`）、进图轮询（3 处）、收尾 `final state` 统一走它 |
| `scripts/wxocr.ps1` | 头注补第 4 种用法（`-Task settlebtn`），代码零改动 |
| `references/judges.md` | 判据表补「结算页 OCR 兜底」一条 |
| `references/features/dungeon-runs.md` | 冥渊注意事项补「紫场景探针不可信 → 用 `-SettleOcr`」 |
| `SKILL.md` | 脚本清单 `wxgrind` 行加 `-SettleOcr` |
| `冒烟测试/脚本/regress-baseline-audit-20261103.ps1` | `$tasks` 加 `settlebtn`，表B 加「结算钮」列，标题改七任务 |
| `测试图片集/回归清单.md` | §二 写 `settlebtn` 期望（三张结算 HIT、其余 MISS）、§三 补判据行、§五 记「暗之魔域基准图待人工定标」 |
| `开发文档/对照表-英文状态与术语中文说明-2026-11-01.md` | 补 `OCR=settlebtn`、`-SettleOcr`、`Invoke-WxSettleProbe` 三行 |
| `开发文档/待办/待办清单.md` | 新增 #35（P1，待实测） |

离线验收数据（`Invoke-WxSettleProbe -Img`）：结算-三栏 / 结算-练习模式 → `SETTLE_PAGE`；战斗-自动开 → `AUTO_ON`；战斗-自动关 → `AUTO_OFF`；结算-三栏叠金框 → `GOLD_DIALOG`（优先级正确）；主城-酒馆 / 世界地图 → `UNKNOWN`。

计划外补的一处防御：命中结算文字后再跑一次 `Invoke-WxStaminaKind`，判定为 `TOOLTIP` 就报 `STAMINA_POP`。原因：12-16 那个「体力 数量:0」弹窗压在结算页上时「再来一次」仍在右侧可见，只看文字会当成结算页、点空转到超时，丢掉 `reason=TICKET/STAMINA` 分流。该检查只在 `settlebtn` 命中时执行（战斗帧 MISS 不付成本）。

## 三、认知沉淀（给下一轮的人）

1. **紫场景误报的根是模板不匹配，不是阈值**：`Invoke-WxProbe` 的「战斗按钮可见」要齿轮+按钮两个模板同时命中，冥渊画面这两块都匹不上；于是 `nSettle≥10 且金<100` 一路把战斗帧和结算页都判成 `TOWER_PAGE`。要根治得重裁模板+重标阈值+全量回归，本次按用户选择走旁路 OCR 开关，风险面更小。
2. **`-Quick` 探针不能用来判结算**：`run-environment-pitfalls.md` 早记过红紫场景 `-Quick` 会误报 `SETTLE_PAGE`。因此 `Invoke-WxSettleProbe` 只采信 `-Quick` 的 `GOLD_DIALOG`/`STAMINA_POP` 两项，结算与自动战斗一律以 OCR 为准。
3. **`settlebtn` 区域是按按钮竖排 y 表选的**（再来一次 ≈270 / 其它关卡 ≈333 / 返回城镇 ≈392），两栏三栏都罩得住；关键字池用「再来一次 + 返回城镇」，`minhit=3` 允许掉 1 字。**战斗期这片区域有 DPS 数字**（实测读到「1输出输出」），所以不能靠"读到文字"当结算，必须命中关键字。
4. **不加 `-SettleOcr` 时行为与退出码零变化**：两条路都吐同一套状态词，`$enterOk`、`exit 2/3/5/6/7/9`、`reason=` 分流一行没改；只有状态来源不同。新增英文值只有任务名与开关名，已进对照表。
5. **风险（自审，未过 `wx-review`）**：
   - `Invoke-WxSettleProbe` 每轮多 2~3 次 OCR（约 0.25s/次），单场耗时增加可忽略；但若某张图 OCR 引擎首次初始化在轮询内，会出现一次 2s 级抖动。
   - 若某版结算页把「返回城镇」画在 (800,236)-(1016,410) 之外，且「再来一次」被 banner 盖住，会退化成 `AUTO_ON` 空转到 `SettleWaitSec` → `exit 2`（与改前同类失败，不是新错）。
   - 资源道具说明页的排除只在 `settlebtn` 命中后执行；若弹窗宽到把整条按钮带遮住，就会走 MISS 分支，退化成 `AUTO_ON`。
6. **实机没验**：游戏窗口未开，本次只做了离线与静态闸；`待办清单.md` #35 的 3 条验收未跑，**未实测前不算修好**（沿用项目口径）。验证时先用 `skills/wx-dev/scripts/wxresize.ps1` 复位到 1138×708。
7. 文档体检发现的 2 条历史违规（12-02、12-09 两篇留痕缺头注）本次一并补齐，属顺手清理，未改正文。

## 四、下一步

1. 抓「暗之魔域-战斗」「暗之魔域-结算」两张图 → 用户确认期望 → 入 `回归图片/` 并登记回归清单（并进待办 #35）。
2. 决定探针根修方向（重裁紫色场景模板 / 「有结算文字即结算」），或明确长期靠 `-SettleOcr`；见待办 #35。
3. 发版：改版本号、commit、tag、`deploy.ps1 -Apply`、push，全部需用户明确批准。

## 五、实机验证（2026-12-17 当日补跑）

用户开窗后在角色1 上跑完，结论：**开关路径 4 场全过，旧路径在紫色场景确实不可用（非本次改动引入）**。

| 场景 | 命令 | 结果 |
|---|---|---|
| 暗之魔域-3 首场 | 手动「开始战斗」+ 开关思路轮询 | 结算页 13s 认出，`settlebtn` raw=「再来一次其它关卡返回城镇」 |
| 暗之魔域-3 ×3 | `wxgrind -SettleOcr -Rounds 3` | 3 轮全部 `entered, state=AUTO_ON`，`exit 0`，零 `exit 2` |
| 堕落圣殿 ×2（两栏版式） | `wxgrind -SettleOcr -Rounds 1` | `exit 0`；结算 OCR raw=「再来一次返回城镇」 |
| 堕落圣殿 ×1 | `wxgrind`（不带开关） | `exit 2`，日志 `state=TOWER_PAGE`，25s 判「没进图」 |

关键发现（已升级为待办 #35）：**堕落圣殿结算页同屏三种判据结果不一致** —— `wxprobe` 全量 = `TOWER_PAGE`（错）、`wxprobe -Quick` = `SETTLE_PAGE`（对）、`wxocr -Task settlebtn` = HIT（对）。截图确认当时画面就是两栏结算页（HP 满、右侧「再来一次/返回城镇」）。说明「战斗按钮可见」的齿轮+按钮模板在紫色画面匹不上，`nSettle≥10 且金<100` 被判进塔页分支，属探针老问题；本次改动没有碰探针代码，默认路径逻辑与改前逐行相同。

体力账目（角色1）：起始 93 → 4 把深渊 −28 → 2 把圣殿 −14 → 收尾 51/100。附注：圣殿「每日奖励次数 1/1」只代表首通奖励，**不减免体力**，两把都扣了 7。

收尾状态：角色1 已回主城（雪地），`wxprobe` = `TOWN_PAGE`，无弹窗。

