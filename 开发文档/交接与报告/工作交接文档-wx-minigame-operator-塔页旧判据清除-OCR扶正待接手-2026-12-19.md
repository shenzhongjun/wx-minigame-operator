# 工作交接文档 · 塔页与旧判据清除、OCR 扶正待接手 · 2026-12-19

> 会话：开发体
> 上一份：`工作交接文档-wx-minigame-operator-wxgrind结算OCR判据固化-settlebtn与SettleOcr-2026-12-17.md`
> 活跃待办唯一入口：`开发文档/待办/待办清单.md`（本文件不另起待办表，主线对应 **#35**）

## 一、版本状态

- 本次只做**删除/清理与文档同步**，**未改版本号、未 tag、未发版、未 deploy、未 push**；截至 2026-12-19 晚主体共三个本地 commit：`7b41422`（塔页/旧 OCR 判据第一轮清理）、`784053f`（本文档初版）、`69a4137`（第二轮冒烟脚本清理 + 本文档同步）；本节之后若还有文档订正，以 `git --no-pager log --oneline -5` 最新一条为准。push 与发版仍需用户明确批准。
- 清理规模：第一轮 21 个已跟踪文件，+47 / −613（净删约 566 行），删脚本 6 个（塔链 1 + 失效冒烟 5）；第二轮 17 个文件，+19 / −708，删过期/一次性冒烟脚本 12 个、修改留存脚本 4 个（补状态标注/修死路径）。冒烟脚本目录最终只剩 **6 个常驻件**，名单、删留理由与恢复方式见 §四.1。
- 三道闸：
  - `skills/wx-dev/scripts/devbom.ps1` 对包内 25 个脚本 + 2 个改动冒烟脚本双校验：**PASS 零违规**。
  - `冒烟测试/脚本/regress-baseline-audit-20261103.ps1` 离线回归重跑三次（删 TOWER 后、删 town 后、删 scr 两列后），**19 张图状态列三次逐行一致、退出码 0**；最终表 B 为四任务（charsel/server/autobtn/settlebtn），**零 ERR**。
  - 包内文档 `wxdoclint` PASS（包内文档自那以后未再改；包外清单/对照表改动不属 doclint 范围）。
- 实机：本次清理后**未做实机验证**（游戏窗口未开）。清理本身是删误报分支与死判据，离线回归护得住像素探针；OCR 扶正的实机验收仍挂在 #35。
- 工作区：每轮提交后均 `git status -s` 干净；无 untracked 残留（临时实机循环在系统 Temp，不在仓库，见 §四.4）。

## 二、本次完成（清理线，已提交）

起因承接 12-17 交接：紫场景探针误报 `TOWER_PAGE`，OCR 旁路（`-SettleOcr`）已固化但默认关。用户 12-19 定版：**毁灭之塔以后不刷，塔页状态与塔链全部干掉；`TOWN_PAGE`（主城）不动；顺手清掉已退役的旧 OCR 判据。**

| 类别 | 文件 | 改动 |
|---|---|---|
| 误报源拆除 | `scripts/_wxcore.ps1` | 删除 `Invoke-WxProbe` 里「暗红块够多 + 金像素少 → `TOWER_PAGE`」兜底分支与页面映射的 `TOWER`；原处留注释说明删除原因与新分工（紫场景现在如实落 `UNKNOWN`，进图/结算归 OCR 判据）。**主城判定 `Test-WxTownPage` 与 `TOWN_PAGE` 状态原样保留** |
| 塔链删除 | `scripts/wxnav-tower.ps1` | 整个文件删除（94 行）；`SKILL.md` 脚本清单对应行删除 |
| 塔状态引用 | `scripts/wxcharsel.ps1`、`scripts/wxrelogin.ps1` | 「已在游戏内」拦截集合去掉 `TOWER_PAGE`（`wxrelogin` 现剩 `SETTLE_PAGE/AUTO_ON/AUTO_OFF`，`wxcharsel` 守卫见下） |
| 旧 town 判据删除 | `scripts/_wxcore.ps1` | 删除 OCR 任务表里的 `town`（读左上角「选角」小字，区 (140,150)-(270,205)，窄区域反复读空） |
| 同上·调用点 | `scripts/wxcharsel.ps1` | ① 起点守卫从「`-Task town` 必须 HIT」改为只认探针 `$st -eq "TOWN_PAGE"`（底层即 `Test-WxTownPage`，肯定式判据）；② `-StartGame` 终态确认从 `Test-OcrTask "town"` 改为轮询 `Test-WxTownPage`；③ 头注释同步 |
| 失效屏号判据 | `冒烟测试/脚本/regress-baseline-audit-20261103.ps1` | 表 B 任务列表删 `town`、`scr1w`、`scr2w` 三项（七任务→四任务），删「主城/第一屏/第二屏」三列，标题改四任务 |
| 失效冒烟脚本 | `冒烟测试/脚本/` | 删除 5 个：`wxdrive-tower-run.ps1`、`wxsmoke-backtown3.ps1`、`wxsmoke-autoensure10.ps1`（塔链入口）、`wxsmoke-charsel10.ps1`、`wxsmoke-charswitch10.ps1`（调已删的 `scr1w/scr2w`） |
| 文档同步 | `SKILL.md`、`references/judges.md`、`references/features/dungeon-runs.md`、`references/run-environment-pitfalls.md`、`测试图片集/回归清单.md`、`开发文档/对照表-英文状态与术语中文说明-2026-11-01.md`、`开发文档/待办/待办清单.md` | 删塔链/塔页描述；修正「判结算以 `-Quick` 为准」的危险旧记录（紫场景 `-Quick` 自己会误报 `SETTLE_PAGE`，改为以 `settlebtn` 文字为准）；`town`、`scr1w/scr2w` 词条标「已删除」并写明替代；#35 更新为「TOWER_PAGE 已删、剩余 OCR 扶正」 |
| 顺带 | `scripts/wxautoensure.ps1`、`scripts/wxocr.ps1`、`scripts/_wxflow.ps1` | 仅注释/文案里的 TOWER_PAGE、塔链措辞更新，**零逻辑改动** |

**明确保留**：`coords.md` 的塔页坐标、`game-mechanics.md` 的塔回城规则、`ui-map.md` 的塔卡——用户定版「知识留，只是不刷了」。历史留痕、交接文档、版本详录里的旧词是历史事实，一律未改。`pet-reroll/runtime/_wxcore.ps1` 是洗宠物工具的独立副本，里面仍有一份 town 死定义但全目录零调用，按约定未动。

## 三、OCR 扶正接手说明（本次主线，未做，等下一个 AI + 用户确认方案）

### 1. 问题现状（一句话）

误报分支已拆，紫场景不再错报塔页；但**默认路径仍只信像素探针**，探针在暗之魔域/堕落圣殿的紫画面里认不出战斗帧和结算页，如实返回 `UNKNOWN`，`wxgrind` 不带 `-SettleOcr` 时仍会在进图轮询判失败 → `exit 2`。OCR 旁路 12-17 已上线且实机验证过，现在要把它「扶正」为默认。

### 2. 现成代码地图（行号以当前提交为准，漂移时以函数名为准）

| 位置 | 是什么 |
|---|---|
| `scripts/_wxcore.ps1` `Invoke-WxSettleProbe`（约 L360 起） | OCR 判据本体，返回 `{State,Quick,Raw,Class,Err}`，State ∈ `GOLD_DIALOG/STAMINA_POP/SETTLE_PAGE/AUTO_ON/AUTO_OFF/UNKNOWN/ERR`。**判据顺序即优先级，别调换**：① Quick 探针的 `GOLD_DIALOG` → ② Quick 的 `STAMINA_POP` → ③ `settlebtn` 关键字 HIT（命中后再跑 `Invoke-WxStaminaKind`，道具说明浮层压屏时改报 `STAMINA_POP`）→ ④ `autobtn` 文字判 `AUTO_ON/AUTO_OFF` → ⑤ `UNKNOWN`。**刻意不采信 Quick 的 SETTLE/AUTO 态**（紫场景 Quick 会误报 SETTLE） |
| `scripts/_wxcore.ps1` 任务表 `$script:WxOcrTasks` 里的 `settlebtn` | 区域 (800,236)-(1016,410)，关键字「再来一次/返回城镇」，`minhit=3`（允许掉 1 字），三档 boxes，无 retry |
| `scripts/_wxflow.ps1` `Wait-WxState` 的 `[switch]$OcrJudge`（约 L139、L154-157） | 只替换「状态来源」，GOLD 三连、STAMINA 分流、UNKNOWN 十连深探、复活、登录复验、退出码全部没动 |
| `scripts/wxgrind.ps1` L1 | 参数 `[switch]$SettleOcr`（**默认关**） |
| `scripts/wxgrind.ps1` `Get-JudgeState`（约 L71-77） | 开关开 → `Invoke-WxSettleProbe`；关 → 原像素 `Invoke-ProbeHeal`。段 2 进图轮询、段 3 等环节都走它 |
| `scripts/wxgrind.ps1` 约 L123 | 等结算的 `Wait-WxState ... -OcrJudge:$SettleOcr` |
| 临时参考实现（不在仓库） | `C:\Users\zhouyijie\AppData\Local\Temp\wrx\wxocrloop.ps1`，12-19 实机纯 OCR 循环，可能被系统清理；要点见 §四.4 |

### 3. 扶正的三个候选方案（**不要替用户拍板，先给方案和影响面，等确认**）

- **方案 A：反转 `wxgrind` 默认值（改动最小，12-17 交接倾向的收口方向）**
  让 `wxgrind` 默认就走 `Invoke-WxSettleProbe`，像素路径降级为 `-PixelJudge` 逃生开关（或观察一个版本后删开关）。`Wait-WxState -OcrJudge`、`Get-JudgeState` 都已就绪，主要改参数默认值与条件，并同步 SKILL.md/judges.md/dungeon-runs.md 里「要带 `-SettleOcr`」的说明。影响面基本限于 wxgrind 一条链。
- **方案 B：在探针层融合（影响面大，慎选）**
  让 `Invoke-WxProbe` 在最终 `UNKNOWN` 前用 `settlebtn`/`autobtn` OCR 复核。好处是所有消费方（wxrelogin/wxcharsel/wxguildsign/wxautoensure 等）一起受益；风险是起点守卫语义改变（例如 `wxrelogin` 用状态决定 exit 0/exit 9），需要全量回归 + 逐链实机，违背「最小改动治误报」的初衷。
- **方案 C：收编 `wxocrloop.ps1` 为正式模式**
  不推荐作为主方案：它是极简循环，**缺金弹窗三连守卫、缺复活、缺登录复验、缺完整退出码契约**，收编等于把 wxgrind 已有的安全分支重写一遍，且会形成两套并存的刷图入口。可只借鉴它的「离场复验」交互细节。

### 4. 12-19 临时循环的实机经验（用户当日实机 24 把：17 远古 + 7 深渊，全程稳定）

`wxocrloop.ps1` 的流程：`Assert-WxDesignSize` → 轮询 `Invoke-WxOcr -Task settlebtn`（3s 间隔，读 `Hit`，异常 catch 后继续）→ 命中后等 2s → 点重试坐标 → 14s 内轮询确认 settlebtn 变 MISS（=离场成功）→ 没离场就补点一次 → 仍在则 `Invoke-WxStaminaKind` 分流，`TOOLTIP/STAMINA` 点 `(1060,680)` 关浮层并 exit 5，否则 exit 2 → 离场后调 `wxautoensure.ps1 -TimeoutSec 40` 确保自动战斗。

两个收编时必须注意的点：

1. **点击坐标不一致**：临时循环默认 `$Rx=909,$Ry=270`，而 `wxgrind` 的 `-RetryX/-RetryY` 默认是 **936,269**。扶正/收编前必须实机核对当前版本「再来一次」按钮中心到底是哪个，别盲目合并；12-17 留痕里 OCR raw 显示按钮竖排 y≈270/333/392，x 中心随版式（两栏/三栏）可能不同。
2. 它的「离场复验」（点完必须看到 settlebtn MISS，否则补点+分流）比 wxgrind 现有点击后逻辑更贴实机，可作为 wxgrind 增强参考，但金弹窗/复活等安全语义仍以 wxgrind 状态机为准。

### 5. 扶正时不许丢的安全语义（红线）

- 金弹窗：`Wait-WxState -GoldGuard` 的三连确认 + `Invoke-WxGoldGuard` 分类；挂机弹窗只点「确定」，顶号/扩展券/未知分类红线停机 exit 6。**不许改成「看到金就点确定」**（待办 #30 同款红线）。
- 体力/门票：`STAMINA_POP` 走 `Resolve-WxStaminaStop`，区分「资源道具说明浮层」（点空白关掉继续）与真耗尽（`reason=TICKET/STAMINA` 停机 exit 5）；`Invoke-WxSettleProbe` 内 settlebtn HIT 后的 `StaminaKind` 二次检查必须保留（浮层压在结算页上时按钮文字仍可见）。
- 复活：`-Revive`/`-ReviveMax 2` 全运行共享配额，复活后必须重新 `wxautoensure`，否则站桩烧羽毛。
- 退出码契约：2=进图/结算超时、3=自动战斗确保失败、5=体力/浮层分流停机、6=金弹窗红线、7=窗口尺寸/前台 OCR 硬失败、9=起点状态不对。改默认判据不得让这些码的含义漂移。
- `settlebtn` 不能退化成「区域有文字就算结算」：战斗期该带是 DPS 数字（实测读到「1输出输出」），必须命中关键字池。

### 6. 验收标准（即待办 #35 的完成定义，原文要点）

1. `wxgrind` **不带 `-SettleOcr`**（或扶正后的新默认形态）连刷**暗之魔域、堕落圣殿各 3 场，零 `exit 2`**；实机前先用 `skills/wx-dev/scripts/wxresize.ps1` 把客户区复位到 1138×708。
2. 19 张离线回归图状态列**零变化**（跑 `冒烟测试/脚本/regress-baseline-audit-20261103.ps1`，退出码 0）；如改动探针本体，这条是硬闸。
3. 补两张基准图：**暗之魔域-战斗、暗之魔域-结算**，先由**人工定期望状态**，再放入 `测试图片集/回归图片/` 并在 `测试图片集/回归清单.md` §二登记（图实际在 `测试图片集\回归图片\` 子目录，#35 文字里的「回归图片/」即此目录）。
4. 完成后更新 `待办清单.md` #35 行为已办并写验收数据；涉及版本号/tag/deploy/push 时**必须用户逐项明确批准**，发版流程走 `skills/wx-dev/SKILL.md`。

## 四、其他遗留与陷阱

1. **冒烟脚本第二轮清理已完成（2026-12-19 晚，commit `69a4137`）**：用户裁决“过期的都删、一次性脚本用完就扔，至少要标注”。本轮共删 12 个脚本（删除进了 Git 历史与 Windows 回收站，均可恢复），脚本目录只剩 6 个常驻件：
   - **引用已删判据或硬编码死路径、现在一跑就测旧代码**：`wxsmoke-charsel.ps1`（调 v1.1.7 已删的 scr1/scr2 窄条任务，用户点名删除）、`test-kwhit-unit-2026-10-27.ps1`、`goldguard-click-revive-unit-20261101.ps1`、`guard-smoke-20261101.ps1`、`waitwxstate-unit-20261101.ps1`、`realprobe-waitwxstate-20261101.ps1`、`retry-scan-offline-20261101.ps1`、`grind-v2-全屏胜利结算页循环-2026-11-06.ps1`（后 7 个硬编码 `~/.workbuddy` 货架 marketplaces 旧副本或 `plugins/cache/.../1.1.4` 路径；grind-v2 还写死旧 pid 19420，应急循环能力已被 wxgrind 吸收）。
   - **作者自述一次性、标定/验收早已完成**：`test-minhit-semantics.ps1`（头注自述“临时单测，用完即删”，且函数是复制进脚本的副本，不测真包）、`pet-blankbox-20261118.ps1`、`pet-popup-latency-20261120.ps1`（洗宠标定件，坐标/提速均已固化）、`wxsmoke-ticketpop-20261115.ps1`（邀请函弹窗两路径各 10 轮的一次性实机验收；**ticketpop 判据本体仍在 `_wxcore.ps1` 任务表与专用函数里**，将来 #34 弹窗分流若需要实机冒烟，从 git 历史取回该脚本改造，不要照着旧结论重写判据）。
   - **保留的 6 个常驻件**（头注均有状态说明）：`regress-baseline-audit-20261103.ps1`（常驻回归闸；原头注误写“一次性”、“七个 OCR 任务”，已纠正为四任务）、`probe-dump-fields-20261101.ps1`（原硬编码货架路径已改为按 `$PSScriptRoot` 定位开发目录，清掉 TOWER 残留输出文案，实跑主城图 exit 0）、`btn-bbox-20261101.ps1`、`crop-zoom-20261101.ps1`（这两个本来就标了“常驻”）、`btn-offset-survey-20261108.ps1`、`wxshotclean.ps1`。
   - **日志目录处置**：`冒烟测试/日志/` 整个目录在 `.gitignore` 第 17 行被忽略，日志从不进 Git，删除只影响本地（进回收站可还原）。用户 2026-12-19 批准后已删除 7 份孤儿日志：`smoke-autoensure10-结果-2026-10-27.log`、`...-2026-10-28.log`、`...-2026-10-28-续.log`、`smoke-backtown3-结果-2026-10-28.log`、`...-v2.log`、`...-v3.log`、`log-ocr-town-20261028.log`（对应冒烟脚本与 town 判据均已删）。**目录里还剩 3 份未删，待用户裁决**：`log-doclint-20261028.log`（3 字节）、`log-doclint-20261028c.log`（394 字节，wxdoclint 早期运行输出，工具仍在役）、`probe-perf-baseline-20261031.txt`（2.8KB，10-31 探针零漂移基线，`开发文档/历史/版本详录.md` 有引用，删前需用户确认）。`开发文档/历史`、`开发文档/交接`、`开发文档/实机留痕`、`归档` 中对已删脚本/日志的文字引用属于历史记录，保持原样不改。
2. **待办 #31 建议关闭但用户未拍板**：#31 原要求修复 `scr1w/scr2w` 选角判屏；v1.4.0（commit `2eeab08`）已定版「选角去 OCR 判屏，按重登机制翻页 + `-NoFlip` 人工确认屏位」，方向已被取代。下一个 AI 可在用户确认后把 #31 标记为「已被 v1.4.0 关闭」，不要继续去重标屏号关键字。
3. **待办 #33 文案连带**：#33（窗口尺寸自动对齐，待实测）列举的 6 条主链入口里含已删除的 `wxnav-tower`；下次编辑待办时把该入口名摘掉，功能本身（`Confirm-WxDesignSize`/`Assert-WxDesignSize` 与其余主链）不受影响。
4. **临时脚本可能消失**：`Temp\wrx\wxocrloop.ps1` 在系统临时目录，随时可能被清理；它不是仓库资产，不要在文档或代码里依赖该路径。流程要点已摘进 §三.4。
5. **不要重新加回塔页兜底**：用户已定版毁灭之塔不刷；任何「暗红块+金少 → 某页面」的像素兜底都会让紫场景误报复活。紫场景问题的正解是 OCR 扶正，不是再裁一个像素状态。
6. **开发纪律**：只改 `packages/` 与 `skills/` 下源码和包内文档；`冒烟测试/`、`测试图片集/`、`开发文档/` 是包外开发资产；改完跑 devbom 单件/全量 + 19 图回归 + wxdoclint；提交信息沿用仓库中文 Conventional 风格（`feat：`/`refactor：`/`文档：`/`留痕：` 等，全角冒号）。

## 五、给下一个 AI 的接手提示词（可直接复制）

```
你是智能体开发员。先读这份交接：
开发文档/交接与报告/工作交接文档-wx-minigame-operator-塔页旧判据清除-OCR扶正待接手-2026-12-19.md
再按它指引用 Skill 加载 wx-dev 开发规范与操作员手册（packages/wx-minigame-operator/skills/wechat-minigame-automation/SKILL.md）。
背景：TOWER_PAGE 误报分支和塔链已删（commit 见 git log 2026-12-19），settlebtn OCR 判据 Invoke-WxSettleProbe 与 wxgrind -SettleOcr 已存在但默认关；今天主线是待办 #35——把 OCR 扶正为 wxgrind 默认判据，并补暗之魔域战斗/结算两张基准图。注意：冒烟脚本目录已完成两轮清理，只剩 regress-baseline-audit、probe-dump-fields、btn-bbox、crop-zoom、btn-offset-survey、wxshotclean 这 6 个常驻件，不要引用 wxsmoke-charsel/wxsmoke-ticketpop/各 *-unit-* 等已删脚本（名单与恢复方式见交接文档 §四.1）。
要求：先熟悉代码、给 2-3 个扶正方案与影响面，动手前等我确认；不许重新加像素兜底、不许丢金弹窗/体力/复活红线；改完跑 devbom + 19 图离线回归 + wxdoclint；实机验收需要我开窗并在场；commit 可以按语义拆分，push、版本号、tag、deploy 必须等我明确批准。
```

## 六、本次验证记录（可复核）

- `devbom.ps1` 包内脚本目录（25 份）与 `regress-baseline-audit-20261103.ps1`、`wxsmoke-charswitch10.ps1`（删除前最后一次校验）均 `[PASS] 零违规`。
- 离线回归三次输出存档（系统 Temp，可能已清）：`regress-20261219.txt`（删 TOWER 后，七任务含 town/scr 列）、`regress-20261219-v2.txt`（删 town 后，六任务）、`regress-20261219-v3.txt`（删 scr 后，四任务，零 ERR）。三次表 A1 状态逐行相同：3 张主城图均 `TOWN_PAGE`，两张自动战斗图 `AUTO_ON/AUTO_OFF`，三张结算图 `SETTLE_PAGE`（叠金框那张按金像素优先判 `GOLD_DIALOG`，与历史一致），其余 `UNKNOWN/GOLD_DIALOG`。
- 文档：`run-environment-pitfalls.md` 中「判结算以 -Quick 为准」的旧表述已纠正为 settlebtn 文字判据；`judges.md`、`dungeon-runs.md`、`SKILL.md` 清单与当前脚本目录一致（25 个 ps1，无 wxnav-tower）。
- 第二轮冒烟脚本清理（同日晚，commit `69a4137`）：删除 12 个过期/一次性脚本后，留存的 6 个 ps1 经 PowerShell Parser 语法扫描全部 `OK`；`probe-dump-fields-20261101.ps1 -Img 测试图片集\回归图片\主城-雪地-20261110.png` 实跑 exit 0，输出 `State=TOWN_PAGE`、`TownTop=3`，证明路径改指开发目录后 dot-source 与字段读取均正常。本轮只动包外资产，`packages/` 内零改动，无需重跑 19 图回归（当日 v3 结果仍有效）。
