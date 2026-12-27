# 工作交接文档 · 统一画面判定收束与弹窗处置单出口及选角链1至8号 · 2026-12-28

> 会话：开发体
> 上一份：`工作交接文档-wx-minigame-operator-wxclaim领奖链重做与wxbaoku宝库扫荡链验收-2026-12-26.md`
> 活跃待办唯一入口：`开发文档/待办/待办清单.md`（本文件不另起待办表）

## 一、版本状态

- 2026-12-28 上半场只做了 **git commit**（用户指示「提交一下」）；下半场按用户指示：原地更新本交接、把全部未提交改动提交、打 tag **v1.6.0**（上一 tag v1.5.2，中间位 +1）、push 到 GitHub。**不发版**：未跑 `deploy.ps1 -Apply`，货架与已安装副本仍是旧部署，操作员新会话仍加载旧副本。`plugin.json` 已随之从 1.5.0 升到 **1.6.0**（README 当前主包、主档 §1.3、版本详录同步）。
- 上半场 commit `701254d` 含**两块来源不同的改动**（同一工作区、同一 commit；`_wxcore.ps1`/`_wxflow.ps1` 同文件内含两块 hunk，无法文件级拆提交）：
  1. 本会话产出：统一画面判定收束（见第二节）。
  2. 开工前工作区已存在的另一 AI 改动：待办 #27 的 `VERIFY_ERR`（`_wxflow.Invoke-WxBlankClose`、`wxblankclose.ps1`、`wxclaim.ps1`、`wxbaoku.ps1`）；删除礼包/扩展券弹窗判据（`_wxcore.ps1` Invoke-WxPopup 的 `$WX_PACK_PROBES`/`POPUP_PACK`/`POPUP_EXTEND` 等、`_wxcommon.ps1` 常量、回归脚本「型号」列）。这批改动本会话未实机验证；用户明确「扩展券和礼包弹窗都让 AI 删了，这俩别管」，回归里礼包弹窗图按 `UNKNOWN:UNKNOWN` 登记。
- 下半场 commit（选角链 1~8 号改造 + 文档同步 + 待办清理 + 12-27 留痕）与 `701254d` 一起随 tag `v1.6.0` 推出；`开发文档/实机留痕/留痕-全角色圣殿循环深渊开局与中途接手-2026-12-27.md` 已纳入该 commit。

## 二、本次完成

### 1. 起因与根因（2026-12-27 C7 圣殿）

- 现象：C7（斗神）刷堕落圣殿，结算页叠金色「138 连击」+ 金色火焰。`wxgrind` 先 90s 超时 `exit 2 (last=GOLD_DIALOG)`；手动点再来一次后重挂又 `exit 6 persistent gold dialog cls=POPUP_UNKNOWN（wxpopup goldbtn=550）`；改手动循环 13 轮完成。
- 根因两层：
  1. **金色像素直接判弹窗**（金框 ≥450 → `GOLD_DIALOG`）：斗神火焰、连击金字、金翅膀、金框、结算叠金框都会顶过阈值。历史截图可复现：`%TEMP%\wrx\d25-c7-temple-gold.png`（新判定 `PAGE:SETTLE gold=633 goldbtn=588`）。
  2. **判定逻辑散落五处**：`_wxcore` 的 `Invoke-WxProbe`（Quick/全量两套）、`Invoke-WxSettleProbe`、`Invoke-WxGoldReview`，`_wxflow` 的 `Invoke-WxGoldGuard`，以及 `wxgrind` 进图等待里自写的 `$goldTries` 三连循环。2026-12-27 早先只打了两处补丁（settlebtn 文字排到 Quick 金之前、GoldReview 页面白名单补 SETTLE），用户要求「简化、优雅、不重不漏」后改为收束重构。

### 2. 收束架构（唯一只读判定 / 唯一动作出口 / 唯一去抖等待）

- **`_wxcore.ps1`**：
  - 新增 `New-WxJudgeResult`（Kind/Value/Gold/GoldBtn/Stam/Raw/Err/ExitCode）与共享常量：`WxGoldProbeBox=(440,470,800,560)`（仅诊断 Gold 字段，不参与判定）、`WxGoldBtnBox=(600,488,780,532)`、`WxPopupBodyBox=(350,348,800,408)`、`WxStamBox=(420,380,760,540)`、`WxGoldBtnThr=400`、`WxStamThr=60`。
  - 新增 `Invoke-WxScreenJudge -Pid2 -Img`（唯一只读判定）：取图（`-Img` 归一化 1138x708 / 实时前台+最小宽+遮挡纯色→`UNKNOWN:OCCLUDED`）→ 判序：
    ① 绿字区≥60 → `RESOURCE:STAMINA_POP`；
    ② `settlebtn` OCR 命中 → 先 `Invoke-WxStaminaKind`（TOOLTIP→`RESOURCE:STAMINA_POP`）否则 `PAGE:SETTLE`；
    ③ 金钮带≥400 → 读正文带 OCR → `Get-WxPopupClass`：`POPUP_RELOGIN/IDLE/REVIVE`；读不出已知词记 suspect 不马上下结论；
    ④ `autobtn`→`PAGE:BATTLE_ON/OFF`；`charsel`→`PAGE:CHARSEL`；`Test-WxTownPage`→`PAGE:TOWN`；
    ⑤ 都没中：suspect→`POPUP:UNKNOWN`，否则 `UNKNOWN:UNKNOWN`；错误→`ERR`（ExitCode 1/4/7/9）。
  - `Get-WxPopupClass -GoldBtn -Raw` 纯函数（金钮<400→POPUP_NONE；其他设备→RELOGIN；未操作/重新登录→IDLE；复活→REVIVE；否则 UNKNOWN，不再识别礼包/扩展券）。
  - `Invoke-WxPopup` 重写：同旧接口（Popup/GoldBtn/OcrRaw/Err/ExitCode），`wxpopup.ps1` 与回归表 A2 零改动可用。
  - 删除：`Invoke-WxProbe`、`New-WxProbeResult`、`Invoke-WxProbeHeal`、`Invoke-WxSettleProbe`、`Invoke-WxGoldReview`、`Get-WxPxCountX2`（已无调用者）。`Resolve-WxStaminaStop` 关提示后的复探从 `Invoke-WxProbeHeal -Quick` 改为 `Invoke-WxScreenJudge`（Err→Reason=ERR；仍 RESOURCE→TOOLTIP_UNCLOSED；否则 CONTINUE）。
  - 未动：`Invoke-WxStaminaKind`、`Invoke-WxTicketPopup`、OCR、Click、`Find-WxRetryY`、`Resolve-WxRetryCoords`；`_wxcommon.ps1` 模板函数保留（开发侧 `wxautostate`/`wxrecrop` 依赖，勿删）。
- **`_wxflow.ps1`**：
  - `Invoke-WxGoldGuard` → `Invoke-WxPopupGuard -Judge <判定对象> -Pid2 -AssumeGold -VerifyLogin -AllowRevive -SettleMs`：不重分类只按 `Judge.Value`；REVIVE 仅授权才点 (700,513)；IDLE 或 AssumeGold 点 (700,513)，VerifyLogin 时睡 2s 后 server OCR 复验→OK/LOGIN；点击失败→NONE（可原地重试，不当红线）；其余 STOP；返回 Verdict=OK/NONE/REVIVE/LOGIN/STOP。常量 `$WX_POPUP_CONFIRM_X/Y=700/513`。
  - `Wait-WxState -Pid2 -TargetPage SETTLE|BATTLE -TimeoutSec -PopupConfirmN 3 -StaminaConfirmN 3 -UnknownDeepN 10 -VerifyLogin -AllowRevive`：轮询 judge；PAGE 命中目标→OK(State="*:*")；POPUP 连续 3 次→Guard（OK→清计数+t+=3；NONE→清+t+=1；LOGIN→LOGIN；REVIVE→REVIVED；否则→POPUP_STOP Detail "cls=... err=..."）；RESOURCE 连续 3 次→STAMINA；UNKNOWN:UNKNOWN 连续 10 次 server OCR→LOGIN；每秒 sleep+t++；t≥Timeout→TIMEOUT；Err→ERR。已删 `-Probe`/`-NoSleep`/`-GoldGuard` 参数。后半 `Invoke-WxBlankClose` 未动。
- **调用方**：
  - `wxgrind.ps1`：段1 `Wait-WxState -TargetPage "SETTLE"`，switch 的 `GOLD` 改 `POPUP_STOP`（exit 6 保留）；段2 删自写 `$goldTries`/Guard 循环，改 `Wait-WxState -TargetPage "BATTLE" -TimeoutSec $EnterWaitSec -VerifyLogin`（STAMINA 仍走 `Resolve-WxStaminaStop` 裁定循环，抽成局部 `Invoke-StaminaVerdict`；POPUP_STOP→exit 6、LOGIN→exit 7、ERR→exit 9、TIMEOUT→重试/exit 2）；删 `Get-JudgeState`；最终屏幕行改 `final screen=<Kind>:<Value>`。
  - `wxcharsel.ps1`：起点守卫循环 2 轮调 judge：Err→exit 9；`PAGE:TOWN/CHARSEL` 接受；`PAGE:SETTLE/BATTLE_*`→已在游戏内 exit 9；`POPUP:IDLE`→Guard(`-VerifyLogin`)，OK 重判一轮、LOGIN→exit 7、其余 exit 9；其它真弹窗/UNKNOWN/RESOURCE→exit 9。`-SkipGuard` 原样保留。
  - `wxrelogin.ps1`：删 `Get-State`/`Get-PopupInfo`；阶段1 judge（TOWN→ALREADY_TOWN exit 0；SETTLE/BATTLE→exit 9；POPUP→Guard `-AssumeGold`，OK/NONE 继续，否则 STOP exit 9）；阶段4 judge 轮询（PAGE:TOWN 成功 exit 0；POPUP→Guard，点击封顶 2 次，NONE 继续等待不计数）。阶段2 server OCR、阶段3 调 `wxcharsel -SkipGuard` 委托不变。
  - `wxprobe.ps1`：改统一判定薄壳，参数 `-Pid2 -Img -Debug`（删 `-Quick`）；输出 `SCREEN=<Kind>:<Value>`；`-Debug` 打 `debug: gold=... goldbtn=... stam=... raw=[...]`；Err→`ERR:` + exit ExitCode。
  - `wxpopup.ps1`：代码未改（Invoke-WxPopup 同 API）。
  - **wxrelogin 与 wxcharsel 的选角关系（用户 12-28 追问确认）**：选角色逻辑只有 `wxcharsel.ps1` 一份；wxrelogin 阶段3 是子进程委托 `wxcharsel -Char N -StartGame -SkipGuard`，不重复实现。wxrelogin 阶段3 自己等 charsel OCR 是重登职责，`-SkipGuard` 跳过 wxcharsel 的起点守卫省时间；`wxcharsel -StartGame` 点开始游戏后每 500ms 轮询 `Test-WxTownPage`（上限 15s，只打印 START ok/WARN），wxrelogin 阶段4 用 judge 轮询 `PAGE:TOWN`（上限 TownTimeoutSec）才是权威终态并兜底挂机弹窗。
- **测试脚本**：`冒烟测试\脚本\regress-baseline-audit-20261103.ps1` 表 A1 改调 judge（列：判定/金/金钮/体/正文），A2 不变；`probe-dump-fields-20261101.ps1` 改调 judge 输出 Screen/Gold/GoldBtn/Stam/Raw。
- **文档同步**：包内 `judges.md`（自动战斗、统一判定表+判序+金色为什么只当门、弹窗分类与 Guard/去抖）、`SKILL.md`（状态判定表改 SCREEN 词表、脚本清单、判定架构段，全文 165 行）、`references/run-environment-pitfalls.md`（第 39/41 条）、`coords.md`（塔行）、`features/dungeon-runs.md`（紫场景段、探针注意）、`agents/wx-minigame-operator.md`（挂机弹窗红线条）；包外 `测试图片集/回归清单.md`（全表按新判定重跑登记）、`开发文档/对照表-*`（§一 SCREEN 表、§二 弹窗与 Guard 结果表、脚本/参数/函数条目）、`开发文档/待办/待办清单.md`（#30 状态改收束后待实测；#35 进展补 12-27 收束）、`开发文档/开发文档-wx-minigame-operator.md`（判定体系行）、`开发文档/接口规范/接口契约-*`（模块层函数名）。

### 3. 验证结果（均离线，未实机）

- `devbom.ps1`：包内 scripts 27 份 + 冒烟脚本 2 份全部 PASS（BOM+Parser）。
- `wxdoclint.ps1` PASS；`doccheck.ps1` 0 违规；回归脚本 `regress-baseline-audit-20261103.ps1` exit 0（25 图）。
- 关键判定实测（`-Img`）：
  - `暗之魔域-结算-20261219` → `PAGE:SETTLE`（raw 再来一次其它关卡返回城镇）
  - `暗之魔域-战斗-20261219` → `PAGE:BATTLE_ON`（raw 取消自动）
  - `%TEMP%\wrx\d25-c7-temple-gold.png` → `PAGE:SETTLE`（gold=633 goldbtn=588 raw 再来一次返回城镇）
  - `复活弹窗-20261026` → `POPUP:REVIVE`（gold=1691 goldbtn=1317 raw 确定复活吗？）
  - `主城-雪地-20261110` → `PAGE:TOWN`
  - `结算-三栏叠金框-20261028` → `PAGE:SETTLE`（gold=556 goldbtn=5，金不再抢判）
  - `设置页-20261101` → `POPUP:UNKNOWN`（goldbtn=510 正文「震动0关闭队友特效」）
  - `主城-金色提示框-20261029` → `POPUP:UNKNOWN`（gold=555 goldbtn=424 正文空，实为福利-体力补给站页）
  - `主城-顶栏体力漏读帧-20261220` → `PAGE:TOWN`（gold=1655 goldbtn=641；`wxpopup` 单跑 POPUP_UNKNOWN raw=[自拈花笑]）
  - `礼包弹窗-新手礼包-20261031.jpg` → `UNKNOWN:UNKNOWN`（gold=447 goldbtn=70；按用户要求不恢复礼包判据）
  - 选角两屏 → `PAGE:CHARSEL`；旧 UI/自动关战斗 → `PAGE:BATTLE_OFF`；自动开 → `PAGE:BATTLE_ON`；公会页/世界地图/登录页 → `UNKNOWN:UNKNOWN`
- wxprobe 冒烟：`SCREEN=POPUP:REVIVE` / `SCREEN=PAGE:SETTLE` + `-Debug` 证据行正确；Guard 入参校验：非 POPUP 判定→STOP；POPUP:RELOGIN 默认→STOP；POPUP:REVIVE 未授权→STOP。

## 三、认知沉淀（给下一轮的人）

1. **金色像素只能当「门」，不能当判据**。斗神火焰、金色「N 连击」、金翅膀、金框、结算叠金框都能把金色像素顶到五六百甚至上千（回归样本最高 1691 是复活弹窗、主城漏读帧 1655 是主城火焰）。所以统一判定里：文字铁证（绿字区、结算按钮文字、弹窗正文 OCR）永远排在金色前面；金色只在「结算文字没命中、正常页面也没认出」时才用于决定读不读弹窗正文，且必须正文 OCR 命中关键词才算真弹窗。后续任何人想「看到金就点确定」都违反 #30 红线。
2. **新增旧词退场口径**：`STATE=…` / `GOLD_DIALOG` / `-Quick` / `GOLD_REVIEW` / `Invoke-WxSettleProbe` / `Invoke-WxGoldReview` / `Invoke-WxGoldGuard` 已在现行代码和现行文档中全部退场；历史留痕/交接/CHANGELOG 仍保留旧词，按历史快照理解即可。`wxprobe` 现行输出为 `SCREEN=类别:值`（旧脚本/提示词若 grep `STATE=` 要同步改）。
3. **保守停手的两个已知正常页面**：设置页、福利-体力补给站页有金钮带≥400 但正文无关键词、又无专属页面 OCR 任务，统一判定会落 `POPUP:UNKNOWN` 停手交人（与旧 GoldReview 的 UNKNOWN 行为一致）。若将来要自动放行，走标定流程给页面标题建 OCR 任务，不得放宽像素阈值或放宽弹窗关键词。
4. **同一张图两个入口结果可以不同**：主城-顶栏体力漏读帧，judge 给 `PAGE:TOWN`（金钮够门但正文无已知词不拦，主城 OCR 满票），`wxpopup` 单跑给 `POPUP_UNKNOWN`。judge 里「疑似弹窗」只作兜底、不覆盖页面身份；wxpopup 只回答弹窗分类。别把这种差异当 bug。
5. **wxrelogin / wxcharsel 分工**：选角只在 wxcharsel；wxrelogin 只负责登录阶段和最终主城确认。wxcharsel -StartGame 里的 15s 主城检查是 500ms 轮询、只打日志，不是死等、也不改退出码。若后续要收束，可让 wxcharsel -StartGame 不再自等、主城确认统一归调用方，但当前两处确认不重复维护逻辑。
6. **实机验收清单（下一步，需用户开窗在场）**：`wxresize.ps1` 复位 1138×708 → `wxprobe.ps1 -Pid2 <pid> -Debug` 看 `SCREEN=` 是否与肉眼一致（主城/战斗/结算各一次）→ `wxgrind.ps1 -Rounds 3`（角色6 或 C7 斗神，暗之魔域 / 堕落圣殿各 3 场）确认金色连击结算不再 exit 2/6，并观察 STAMINA / 复活 / POPUP_STOP 退出码无漂移 → `wxcharsel.ps1 -Pid2 <pid> -Char N -StartGame` 验证起点守卫（含挂机弹窗 POPUP:IDLE 自动点确定）与换角色 → `wxrelogin.ps1` 全链（ALREADY_TOWN / 阶段1 POPUP 处置 / 阶段4 到主城）。验收通过前不要改待办 #30/#35 为已办；发版走 wx-dev 的 release 流程，需用户明确批准（bump plugin.json、tag、push、deploy -Apply）。
7. **同工作区并行改动提醒**：多会话共用同一工作区时，改动会在同一文件里混合 hunk（如本次 `_wxcore.ps1`/`_wxflow.ps1` 同时含另一 AI 的 VERIFY_ERR 与礼包删除）。提交前必须看 `git status` 与 `git diff --stat`，并在交接里写清哪些不是本会话产物；不要 `git checkout` 恢复别人改动。

## 四、2026-12-28 下半场：选角链支持 1~8 号（已实机验证）

### 1. 改动

- **`wxcharsel.ps1`**：
  - `-Char` 范围 1~7 → **1~8**；卡表补 `8 = "987:370"`（第一屏 1~4 坐标未动，第二屏 5~8 行 y=370）。
  - 不判屏（`scr1w/scr2w` v1.4.0 已删，新布局也不适用）。每次选角先**滚轮往上滚 3 下**归位第一屏：新增 `Invoke-WheelUp -Notches`，鼠标移到设计点 (570,400)（同 wxscroll 默认点），每次 `mouse_event(0x0800, 120)` 向上滚一格、间隔 250ms；前台/最小窗守卫拒绝 → `exit 7`、不点任何卡。
  - 翻页不变：目标 5~8 号点 (139,536) 一次（与点下排名字条等效）；随后幂等双击目标卡。
  - 新增参数 `-ScrollNotches`（默认 3，允许 1~20）；`-NoFlip` 语义改为「调用方已人工把目标卡摆到当前屏」→ 跳过滚轮归位与翻页，只点卡。
  - 曾按用户口述先实现了「鼠标往上拖动 3 下」（默认 320 设计 px、`-DragDist`），用户随后改口径「用滚轮」——拖动实现与 `-DragDist` 已整段删除，包内无残留。
- **文档同步**：`SKILL.md` 执行规则 4 + 脚本表；`coords.md` 角色卡两行 + 新增「归位」行（删旧「第二屏→第一屏 (138,180)」行）；`开发文档/对照表-*` 更新 `wxcharsel.ps1` 描述、`-Char` 1~8、新增 `-ScrollNotches` 与 `-NoFlip` 词条；`待办清单.md` 按「做完直接删」删除已办条目 #24、#27 与本次完成的 #31。

### 2. 实机验证（2026-12-28，游戏进程 WeChatAppEx pid=28880，客户区 1138×708，由操作员发起）

| 次序 | 起点 | 命令 | 关键输出 | 结果 |
|---|---|---|---|---|
| 1 | 选角页 | `wxcharsel.ps1 -Char 8 -StartGame -Pid2 28880 -Perf` | 尺寸 FIX 1145×733→1138×708；`screen=PAGE:CHARSEL`；`wheel up x3 at design 570,400`；click 139,536 → 双击 987,370 → 1018,634；`START ok: TOWN_PAGE confirmed (char8 in town)`（t=14s） | `EXIT=0`，截图确认主城角色「耀石之达彼特」、体力 100/100 |
| 2 | 主城（C8） | `wxcharsel.ps1 -Char 1 -StartGame -Pid2 28880` | 窗口一度不在前台，守卫自动拉回；`screen=PAGE:TOWN` → 点 196,179 进选角（attempt=1 HIT）→ wheel x3 → 双击 138,342 → `START ok: TOWN_PAGE confirmed (char1 in town)` | `EXIT=0`，未截图 |
| 3 | 主城（C1） | `wxcharsel.ps1 -Char 7 -StartGame -Pid2 28880` | `PAGE:TOWN` → 选角 → wheel x3 → 139,536 → 双击 704,370 → `START ok: TOWN_PAGE confirmed (char7 in town)` | `EXIT=0` |
| 4 | 主城（C7） | `wxcharsel.ps1 -Char 4 -StartGame -Pid2 28880` | 短暂不在前台自动拉回；`PAGE:TOWN` → 选角 → wheel x3 → 双击 987,340 → `START ok: TOWN_PAGE confirmed (char4 in town)` | `EXIT=0` |

- 覆盖：第一屏（C1/C4）与第二屏（C7/C8）两条路径、从主城进选角页与起点就是选角页两种入口、滚轮归位 3 下、翻页 (139,536)、8 号新卡位 (987,370)；四次全部 `EXIT=0`、终态均由脚本 `Test-WxTownPage` 确认主城（仅第 1 次额外截图核实角色名）。
- 未逐个实机点过的槽位：2、3、5、6（与已验槽位同屏、同双击模式，坐标不同）。

### 3. 检查与发版状态

- `devbom.ps1 -Path wxcharsel.ps1` PASS；`wxdoclint.ps1` PASS（SKILL.md 165 行、路由完整、坐标泄漏 0）；`doccheck.ps1` 0 违规。
- tag **v1.6.0** 已打并 push（`git push origin main --follow-tags`）；**未执行 `deploy.ps1 -Apply`**，部署副本仍是旧版（操作员日常调用要等发版后才用上选角新逻辑）。