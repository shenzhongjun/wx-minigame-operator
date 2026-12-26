---
name: wechat-minigame-automation
description: 勇士之心自动化作业手册（操作方法与排错知识源）。由专家 wx-minigame-operator 在开局协议下读取调用；涵盖脚本用法、坐标体系、状态判定、停止条件与故障排查。不直接作为任务入口——入口是专家 wx-minigame-operator。
---

# 微信小游戏桌面自动化 · 作业手册

腾讯系小游戏跑在 `WeChatAppEx.exe` 宿主里，画面全是 canvas（网页画布），UI 自动化树里**没有任何可读按钮**。所以一切交互只能靠两步：先点击，再用探针（脚本读像素/文字判断画面）确认状态。

> **🚨 铁律：任何 .ps1（含一次性脚本）落盘后必须 BOM + Parser 0 错误双校验，过了才准执行，无例外。**

## 档案路由

| 要找什么 | 去哪 |
|---|---|
| 本文件 | 机制、脚本清单与用法、执行规则、停止条件、排错 |
| `references/coords.md` | **点哪里**：设计坐标表、缩放换算、各页面点击点 |
| `references/judges.md` | **怎么认**：主城/页面/弹窗/自动战斗的判定结论与用法（OCR 区域/阈值参数在 `_wxcore.ps1`） |
| `references/ui-map.md` | 界面按钮语义与红线地图（零坐标） |
| `references/game-mechanics.md` | 游戏数值、机制与术语（体力/邀请函/钻石/免费首把） |
| `references/features/dungeon-runs.md` | 副本刷取流程（冥渊/圣殿/航路） |
| `references/daily-tasks.md` | 默认每日任务清单（哪些角色做什么；口头指令优先） |
| `references/run-environment-pitfalls.md` | 运行环境坑全集（拉子进程必带 `-WindowStyle Hidden`） |
| `scripts/` `assets/` | 全部脚本；自动战斗模板图 |
| 专家包 `wx-minigame-operator` | 角色纪律：开局协议/致命三坑/熔断/红线 |

> 本包独立封闭：包内文档、代码不引用包外任何文件或路径；开发/标定类事务不属操作员职责，发现即上报用户裁决。

## 标准作业顺序

1. 明确当次任务：刷哪些图、哪些角色、领哪些奖；用户没说清 → 停手问。
2. 开局自检：跑 `wxpreflight.ps1`、读档案、输出自检报告（纪律见专家包）。
3. 定位窗口拿 pid：`Get-Process WeChatAppEx | Select Id,MainWindowTitle`。
4. 到主城：未登录走 `wxrelogin`；换角色走 `wxcharsel`。
5. 按任务类型走流程：刷图 → `references/features/dungeon-runs.md` + `wxgrind`；领奖 → `wxclaim`（商城每日免费羽毛+体力）/ `wxguildsign`（公会签到）；宝库扫荡 → `wxbaoku`（金银宝库每日每角色 1 次）。
6. 每张图、每个角色按「停止条件」收工，再换下一个。
7. 全部做完：回报 + 写实机留痕（规格见专家包收尾节）。

## 执行规则

1. **坐标一律是设计坐标（基准 1138×708）**，数值全在 `coords.md`，换算一律调函数、严禁手算。
2. **自动战斗唯一入口是 `wxautoensure.ps1`**：读左上角按钮文字，`自动战斗`=还没开（点开并重读验证），`取消自动`=已开（别碰），读不出多半是转场黑屏（继续轮询）。**ON 优先：已开的绝不点关。** 超时或点击超 3 次 → FAIL，截图人工核对；`wxclick auto/autonow` 内部委托它，FAIL 时整体 `exit 3`。
3. 「开启冥渊」点击后必须确认按钮文字已变「冥渊模式」。
4. **重登/重开后选中的角色重置为第 1 个**；同会话再进选角页则停在上次角色所在屏。**角色名和槽位的对应关系会变，选角前必须人工看截图确认目标卡在哪一屏，不确认不许点。**选中态 OCR 判不了——选卡一律走 `wxcharsel` 幂等双击。
5. 角色死亡弹「是否使用不死鸟羽毛」→ 点「立即复活」（已授权）。

## 运行环境

- 屏幕/DPI：2560×1440 @125%，坐标体系 DPI-aware（按物理像素算）。
- 客户区 = 微信内嵌标题栏（固定 55px，不随窗口缩放）+ 游戏画布（等比缩放、居中）。常量 `$WX_CHROME_H=55` 由 preflight 自动审计，不符即停机。结构细节与抓图语义见 `coords.md`。
- 换算一律 `ConvertTo-ScreenPoint` / `ConvertFrom-ScreenPoint`；`wxshot -Raw` 截图 ≠ 设计坐标。
- 只按设计尺寸 1138×708 运行（2026-12-08 定版）：任务入口自动检测并对齐客户区（不符自动调回，调不回来 exit 7）；换算函数保留仅为兼容，不作多尺寸承诺。

## 定位游戏窗口

一个游戏一个 `WeChatAppEx.exe` 进程，按标题匹配，pid 传 `-Pid2`。游戏标识（appid/区服/版本）见 `coords.md` 头部。

## 坐标使用

- 坐标表数字直接传给脚本，`_wxcommon` 按实时客户区等比换算（含居中留边），误差 ≤1px。
- `wxshot` 截图已归一化到设计尺寸，图内像素可直接对照坐标表。
- 点了没反应、光标不在预期位置或怀疑坐标失效 → 停手截图报用户，处置见「故障排查」。不自行测坐标、不偏移补点。

## 点击规范

- 点击一律精确落在设计坐标，等待以 features 档案实测时长为准；`wxgrind` 用探针轮询等结算（上限 90s）。
- 点击落空的常见元凶：过渡未就绪 / 坐标偏差（小热区偏 1px 即失）/ 布局不符 / 前台丢失 / 弹窗遮挡。

## 状态判定

**优先探针枚举，只在 UNKNOWN 时人工截图**——省 token 的关键。

| 画面特征 | 状态 |
|---|---|
| 按钮文字「取消自动」 | `AUTO_ON`，已开启，别碰 |
| 按钮文字「自动战斗」 | `AUTO_OFF`，用 `wxautoensure` 开启 |
| 「再来一次」+「返回城镇」 | `SETTLE_PAGE`，点再来一次 |
| 点完仍在结算页 / 退回副本列表 | 次数或体力耗尽，停 |

标准循环：开自动一次 → 等一场时长 → 探针确认结算 → 点「再来一次」→ 确认进图 → 未进图即停。

**探针状态处置**：

| 状态 | 动作 |
|---|---|
| `GOLD_DIALOG` | 先看 `wxprobe` 全量输出的 `GOLD_REVIEW=` 行再动：`FALSE_GOLD`=金色光效/卡片/金框误报，按页面继续；`POPUP`=真弹窗，按 `wxpopup` 分类处置（红线见专家包）；`UNKNOWN`=保守停手截图。`wxcharsel` 起点守卫已自动做这套复核：主城/选角假金直接放行、挂机弹窗自动点确定，其余真弹窗/未知仍停机 |
| `STAMINA_POP` | 看输出里的 `reason=` 再动（含义见 `features/dungeon-runs.md`「exit 5 三种」）；`UNKNOWN` 保守停 |
| `SETTLE_PAGE` | 点「再来一次」 |
| `AUTO_ON` | 勿点 |
| `AUTO_OFF` | 用 `wxautoensure` 点开 |
| `TOWN_PAGE` | 主城，正常流程 |
| `UNKNOWN` | 人工截图。登录页/选角页/公会页 UNKNOWN 属预期——页面身份以 OCR 为准 |

**弹窗一律归 `wxpopup` 判**（`wxprobe` 不出弹窗态），每类的处置与红线见 `judges.md`「弹窗分类」表，按表执行。

## 脚本清单

全部在 `scripts/`，参数详见各脚本头注。

| 脚本 | 用途 | 关键参数 |
|---|---|---|
| `wxpreflight.ps1` | 开局预检（档案齐全 + 要点） | 无 |
| `wxstamnum.ps1` | 主城顶栏体力数字 OCR：单行输出 `STAMINA=当前/上限`（溢出值如 160/100 原样保留，不做上限校验），读不出 `STAMINA=UNKNOWN` 退出 2；仅主城无遮挡，支持 `-Img` 离线；区域固定走 `WxOcrTasks.topbarstam` | `-Pid2 -Img -RetryMax` |
| `wxgrind.ps1` | **固化刷本循环（主力）**：状态判据统一走结算按钮/自动按钮 OCR（`settlebtn`，2026-12-19 扶正为唯一判据）+ GOLD 连续 3 次确认；像素判据与 `-SettleOcr` 开关已从本链删除 | `-Rounds -AutoRetry -SettleWaitSec` |
| `wxabyss.ps1` | **进深渊（冥渊）导航链（2026-12-26 新增，已单次实机走通）**：主城 → 世界地图 → 冥渊 → OCR 轮询 `chaostime` 确认超时空页 → 开启冥渊 → `-Card` 选六卡之一（默认 `dark` 暗之魔域-3）→ 关卡详情弹窗开始战斗 → **链尾 `auto` 立即委托 wxautoensure 开自动并复验 `AUTO_ENSURED`**（失败 exit 3）；DONE 时首场自动已开，刷本循环再接 `wxgrind`（第二场起归它保自动） | `-Pid2 -Card entrance3/flame/forest/entrance6/ice/dark -ChaosWaitSec -GapSec` |
| `wxprobe.ps1` | 状态探针；全量模式遇 `GOLD_DIALOG` 自动附 `GOLD_REVIEW=` 复核行（只读 OCR 分类，`-Img` 离线可用；`-Quick` 不附） | `-Pid2 -Img -Debug -Quick` |
| `wxclick.ps1` | 点击连招；`auto`/`autonow` 委托 `wxautoensure` | `-Steps "x:y:延迟;w:ms;auto"` |
| `wxrelogin.ps1` | **重登链（登录唯一入口）**：礼包先清场 → 金弹窗分类处置 → server OCR 轮询登录页 → 进游戏 → 委托 `wxcharsel` → 确认主城 | `-Char -TownTimeoutSec -AssumeGold` |
| `wxcharsel.ps1` | **选角专职**：起点守卫内置金色复核（假金按主城/选角自动放行、挂机弹窗自动点确定，真弹窗/未知仍 exit 9/7）→ 自适应进选角页 → 幂等双击目标卡（不判屏；重登场景按机制自动翻页，其余场景人工确认屏幕后加 `-NoFlip`）；`-StartGame` 进游戏并确认主城 | `-Char 1..7 [-NoFlip] -StartGame -SkipGuard` |
| `wxclaim.ps1` | 商城每日免费领取链（先羽毛、后补位体力，同卡位两次点击）：每段 OCR 认「恭喜获得」领奖窗，关窗走 `_wxflow.Invoke-WxBlankClose` 并复验；任一段失败带 stage 段号停手，不盲点；末尾返回键点 1 次 + `Test-WxTownPage` 复验主城，未确认截 `claim_town_fail.png` 并 exit 9 | `-Pid2 -PopupWaitSec -GapSec` |
| `wxguildsign.ps1` | **公会签到链**：公会 → 公会签到 → 档位 → 面板 X → 返回（X 与返回各固定 1 次，不循环）；B 段 pagetitle 确认公会页、末尾 `Test-WxTownPage` 复验主城，失败截图 exit 9；不做起点守卫、不做档位灰化断言、无 `-Img`。**公会坐标在公会页内绝不重点**（该点是「发布招募」） | `-Kind Diamond/Normal/Super -SkipSign` |
| `wxbaoku.ps1` | **金银宝库每日扫荡链**：主城 → 冒险 → 副本 → 金银宝库卡 → 扫荡最高通关；OCR 认扫荡奖励「恭喜获得」窗，关窗走共享 `Invoke-WxBlankClose` 并复验，再点返回键 ×2（**第 1 击关宝库详情界面、第 2 击才是真正返回主城**）；第 2 击后用 `Test-WxTownPage` 复验主城，确认后才 DONE，未确认截 `baoku_town_fail.png` 并 exit 9；关窗读不到提示即 exit 2 不盲点。2026-12-26 离线十图 + 三轮实机通过 | `-Pid2 -PopupWaitSec -GapSec` |
| `wxpopup.ps1` | 弹窗分类器（OCR 关键字分类，主体在 `_wxcore.Invoke-WxPopup`） | `-Pid2 -Img` |
| `wxblankclose.ps1` | **空白关闭弹窗**：读「点击空白处关闭」，读到就点提示中心并复验消失，读不到不点 | `-Pid2 -Img -NoClick` |
| `wxautoensure.ps1` | **自动战斗确保（全链唯一入口）**：轮询 OCR → 点锚点 → 重读验证 | `-Pid2 -TimeoutSec` |
| `_wxcommon.ps1` | 公共库：设计坐标常量、窗口查找、等比换算、截图归一化、模板匹配；全部脚本 dot-source | — |
| `_wxcore.ps1` | 同进程模块库：`Invoke-WxProbe` / `Invoke-WxPopup` / `Invoke-WxOcr` / `Invoke-WxClick` 函数本体，只返回对象不打印。**OCR 引擎在进程内缓存，勿改为每次重建** | — |
| `_wxflow.ps1` | 策略层：`Invoke-WxGoldGuard` 金弹窗处置、`Wait-WxState` 状态机（含 GOLD/体力三连确认、UNKNOWN 十连深探）、`Invoke-WxBlankClose` 关窗状态机（wxblankclose/wxclaim/wxbaoku 唯一关窗实现，OCR→点中心→复验） | 需先 dot-source `_wxcommon` + `_wxcore` |
| `wxshot` `wxcrop` `wxbtnsig` `wxrgbcol` `wxwhere` `wxrestore` `wxscroll` `wxenumwin` | 截图/裁剪/签名计数/RGB 采样/窗口位置/恢复前台/滚轮/枚举窗口 | 见各脚本头注 |

**路径约束**：本 skill 随专家包安装，一律调用包内 `scripts\` 下的现成脚本。确需一次性诊断脚本先问用户放哪，落盘后按铁律做双校验才准执行。

## 像素判据

判定结论（主城身份、页面身份、自动战斗、弹窗分类）**全部在 `judges.md`**，本文件不重复；OCR 区域与探针阈值参数在 `_wxcore.ps1`。

模板匹配只剩一个现役用途：`wxprobe` 全量模式用模板是否可见做结算门控（结算页必须同时认得出战斗按钮），`wxrelogin`/`wxcharsel` 的起点判定在用。模板持续 UNKNOWN 且窗口同比例，才说明真重排了——**截图留证；能安全继续就继续，阻塞才停手并在任务结束后报告，重裁属开发侧**。

## 低延迟

「开始战斗 → 等加载 → 开自动」绝不拆成多次工具往返——进图后 5~10 秒最脆弱。用 `wxclick -Steps` 一次进程连点，聚焦只做一次。

| 场景 | 等待策略 |
|---|---|
| 进图后开自动 | 点完进图立即调 `wxautoensure`（转场黑屏自动继续轮询） |
| 循环「再来一次」 | 间隔 1~2s |
| 一场战斗时长 | 以 features 档案实测为准，首轮 +3~5s 兜底 |

## 单角色停止条件

| 信号 | 含义 |
|---|---|
| 点「再来一次」后仍在结算页 | 材料或体力不足，停 |
| 结算后退回副本列表页 | 体力不够下一场，停 |
| 弹「体力」说明弹窗 | 体力肯定不够，收工（不看数量） |
| 弹「冥渊邀请函」说明弹窗 | 门票不够，换有票的图，不是收工（不看数量） |
| 连点两次「再来一次」不进图 | 停，不要反复硬试 |

**弹窗即判定**（用户 2026-11-14 定版）：只要弹窗出现就说明这项资源不够，不用读「数量:N」、不用算账、不用关掉再试。资源机制与术语见 `references/game-mechanics.md`。今日刷什么、哪个角色做什么：用户当次指令优先；未特别说明时按 `references/daily-tasks.md` 的默认每日清单。

## 故障排查

| 症状 | 原因 | 处理 |
|---|---|---|
| **刷图中频繁死亡/被秒** | **自动战斗未开启** | 第一优先核对按钮文字；未开 → 用 `wxautoensure` 开启并验证，再查其它 |
| 「在此系统上禁止运行脚本」 | PowerShell 会话 Restricted | 见 `run-environment-pitfalls.md` §1（Bypass 子进程 + `-WindowStyle Hidden`） |
| `CopyFromScreen` 报「句柄无效」/ 截图纯色 4~5KB | 屏幕锁定、遮挡、最小化 | 见 `run-environment-pitfalls.md` §4；解锁 + `wxrestore` 后重截，仍异常停手 |
| **OCR 报 `ERR: game not foreground`** | 窗口被别的窗口盖住 | 脚本会自己拉回前台；连续失败 → 停手，别手改坐标 |
| 点击落进用户其它窗口 | `SetForegroundWindow` 被前台锁拦截 | `wxclick` 已带前台守卫（拒点）；复现 → 停手 |
| 按钮模板全 UNKNOWN（dist 双高） | 按钮被遮挡/特效扫过/真实布局重排 | 先等 3s 重扫自愈，连续 2 次才动；`wxshot` 人工核对；同比例下仍持续 → **停手报告** |
| OCR 任务区整区读空、页面目视正常 | 画布垂直居中漂移/区域边距过紧 | 截图留证；能安全继续就继续，阻塞才停手报告；**不得重标区域** |
| 点了没反应 / 光标不在预期位置 / 怀疑坐标失效 | 坐标偏差、窗口状态异常或布局变化，原因可能不明 | 立即停手，截图留证并报告；不下移补点、不自行测坐标或重标 |
| 窗口挪屏幕中间 + 跳重登 | 点了挂机弹窗「取消」 | 该弹窗必须点「确定」；重走登录流程 |
| `ERR: window not found` | 窗口被关/收回 | 重查 `Get-Process WeChatAppEx` 拿新 pid |

## 遇到手册没记录的图/入口

1. 先查 `coords.md` 与 `references/features/`：有记录直接照跑。
2. 不自行标定坐标、不盲点试错——标定和入库是开发侧的事。
