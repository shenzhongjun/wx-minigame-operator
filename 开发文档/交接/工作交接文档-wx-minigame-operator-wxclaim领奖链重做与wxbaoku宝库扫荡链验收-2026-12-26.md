# 工作交接文档 · wxclaim 领奖链重做与 wxbaoku 宝库扫荡链 · 2026-12-26

> 会话：开发体（TRAE 会话，承接 2026-12-21 全角色留痕后的领奖/扫荡脚本固化）
> 上一份：`开发文档/交接/工作交接文档-wx-minigame-operator-塔页旧判据清除-OCR扶正待接手-2026-12-19.md`
> 活跃待办唯一入口：`开发文档/待办/待办清单.md`（本文件不另起待办表）

## 一、版本状态

- 本轮只改工作区源码与开发文档，**未 commit、未改版本号、未 tag、未 deploy、未 push**；发版动作需用户明确批准。
- 接手先 `git status` + `git diff` 分辨改动来源，禁止 `git add -A`。截至本文档整理时工作区条目：
  - 已改（M）：`packages/wx-minigame-operator/skills/wechat-minigame-automation/` 下 `SKILL.md`、`references/coords.md`、`references/ui-map.md`、`scripts/wxclaim.ps1`、`scripts/wxpreflight.ps1`；`开发文档/对照表-英文状态与术语中文说明-2026-11-01.md`。
  - 已删（D）：`packages/wx-minigame-operator/skills/wechat-minigame-automation/references/features/daily-claim.md`（**非本轮任务会话操作，是否有意删除待用户确认**；误删用 git 恢复并补回 SKILL.md 路由）。
  - 新增未跟踪（??）：`packages/wx-minigame-operator/skills/wechat-minigame-automation/scripts/wxbaoku.ps1`、本文档、`开发文档/实机留痕/` 下 2026-12-22 / 12-23 / 12-24 三篇留痕。
- 校验基线：改动的 ps1 均过 `skills/wx-dev/scripts/devbom.ps1`（BOM + Parser 零违规）；包内文档过 `skills/wx-dev/scripts/wxdoclint.ps1`（PASS）。`skills/doc-governance/scripts/doccheck.ps1` 另有 28 条历史存量违规（旧交接引用已删冒烟脚本的断链、d20 截图超 5 天保留期），与本次整理无关。

## 二、本次完成

### 1. 商城领奖链 `wxclaim.ps1` 重做为 OCR 自证链（替代 2026-10-24 七连盲链）

- 现行流程：尺寸对齐 → 商城入口 (876,103) → 左侧「礼包」分类 (80,278) → 点第一卡位 (324,305) 领不死鸟羽毛 → `blankclose` OCR 关窗并复验 → 间隔 1.5s 在**同一坐标**再点一次领每日体力（用户实机确认的机制：羽毛领走后卡片重排，体力免费卡补到同一卡位）→ 第二段关窗 → 通用返回键一次。
- 关窗统一走 `blankclose` 判据：时限内轮询 OCR，读到「点击空白处关闭」才点 OCR 区域中心（当前 (575,633)，运行时从 `WxOcrTasks` 动态取值，禁止另写固定坐标），点后复读确认提示消失。
- 退出码：0＝两段弹窗均关闭且返回已点；2＝时限内读不到关闭提示（未盲点）；7＝尺寸/前台/OCR 环境问题；9＝点后提示仍在。
- 验证情况：2 秒间隔版本凌晨实机三遍均 `WXCLAIM_EXIT=0`（每遍两段 HIT→CLOSED）；**当前入库的 1.5 秒间隔版只过了静态校验，尚未实机复跑**。遗留疑点：第三遍（期间可能换过角色）仍出现两段关窗，而 `blankclose` 只认弹窗提示文字、不认窗内道具身份，日志不能证明两次都是领奖窗。

### 2. 金银宝库扫荡链 `wxbaoku.ps1` 新建并通过三轮实机

- 现行流程：尺寸对齐 → 冒险 (936,664) → 冒险菜单「副本」(843,563) → 日常副本页金银宝库卡 (417,211) → 「扫荡最高通关」(768,592) 点一次 → `blankclose` 关闭奖励窗并复验 → 返回键 (39,86) 两次 → `Test-WxTownPage` 复验主城，通过才打印 `BAOKU_SWEEP=DONE`。
- 退出码：0＝奖励窗关闭 + 两次返回已点 + 主城身份确认；2＝时限内读不到关闭提示；7＝尺寸/OCR 出错或引擎不可用；9＝关窗后提示仍在，或两次返回后仍未确认主城（自动截 `%TEMP%\wx-verify\baoku_town_fail.png`）。
- 实机验收（2026-12-26 中午，游戏 pid=28880，用户现场盯屏、中途手动换角色两次，角色号未登记）：**连续三轮全部 exit 0 / `BAOKU_SWEEP=DONE`**，零补点、零误点相邻的「开始战斗」(948,592)，两次返回后首次主城 OCR 即通过，未触发失败截图。
- 离线验证：`blankclose` 对 `测试图片集/运行截图/` 的 d20 系列 10 张图批量识别，5 张宝库/商城奖励窗正样本全部 HIT、raw 逐字为「点击空白处关闭」，5 张页面负样本全部 MISS。

### 3. 档案与登记

- `SKILL.md` 脚本清单新增 `wxbaoku.ps1` 行、更新 `wxclaim.ps1` 行为 OCR 新链简介，标准作业顺序补入宝库扫荡。
- `开发文档/对照表-英文状态与术语中文说明-2026-11-01.md` 登记新输出值：`[stage1]/[stage2]`、`[reward]`、`CLAIM_FEATHER=DONE`、`BAOKU_SWEEP=DONE`、`BAOKU_SWEEP=FAIL reason=NOT_TOWN`。
- 本交接文档按用户要求整理为「最终状态 + 待办」的平直版本，过程性时间线与逐帧技术细节已删。
- `references/coords.md` 商城弹窗行的老固定空白点 (200,500) 已删除，统一为通用 `blankclose` 关闭点 (575,633)（OCR 读到提示后才点）；宠物弹窗 (200,580)、宝库详情弹窗外空白 (1060,680) 两个特殊点不动。改后全包 grep 无 `200,500` 残留，`wxdoclint` PASS。

## 三、认知沉淀（给下一轮的人）

### 跑这两条链的操作口径

- 游戏进程每次重新按标题取：`Get-Process WeChatAppEx | Where-Object MainWindowTitle -eq '勇士之心'`（本次实机 pid=28880，旧 pid 56120 已失效）。两个脚本开头都会自动把客户区修回设计尺寸 1138×708，调不回 exit 7。
- 宝库每日每角色 1 次、**不耗体力**；脚本不自动切号，多角色由操作员走 `wxcharsel.ps1` 并按纪律人工看截图确认目标卡。
- 全链最大风险：「扫荡最高通关」(768,592) 与「开始战斗」(948,592) 相邻约 180px，点错会真开一把战斗；链中唯一消耗动作就是扫荡，没有任何付费坐标。
- 默认链不含左侧「日常副本」tab（约 (71,172)）：若游戏记住上次停在远古/航路 tab 导致 (417,211) 点空，在 `(843,563)` 与 `(417,211)` 两段之间插一段 `71:172:1500` 即可。
- 宝库回城次数历史上有 2~4 次差异；当前脚本固定返回 2 次 + 等待 1.2s 后 OCR 重读一次，**不自动追加第三次返回**，仍非主城则截图 exit 9。本次三个角色 2 次都够；若后续实机确认需要更多次，按 `wxguildsign.ps1` E 段改成「循环返回（上限 3）直到 `Test-WxTownPage=true`」，并同步改 SKILL、对照表与本文档。
- 关「恭喜获得 / 奖励」窗统一用 `blankclose` → (575,633) 口径。两个特殊点不动：宠物升星成功弹窗用左上空白 (200,580)（实测点通用点关不掉）；金银宝库详情面板本身用弹窗外空白 (1060,680) 或 X (131,148) 关闭。

### 仍挂着的债

1. **`daily-claim.md` 被删待确认**：git 状态为 D，SKILL.md 的档案路由行也已同步移除；若不是用户有意删除，从 git 恢复文件与路由。
2. **领奖/扫荡缺业务结果强自证**：`blankclose` 只证明「有可空白关闭的窗」，不认证窗内道具。宝库次数行绿字「角色1/1」→红字「角色0/1」的 OCR/颜色任务尚未建（样本：`测试图片集/运行截图/金银宝库详情-扫荡前次数1-1绿字-角色1-20261220-d20-056.png`、`金银宝库详情-扫荡后次数0-1红字-角色1-20261220-d20-058.png`；旧区域值约 (796,356) 已随 coords 并行改动失效，**禁止照抄**，按 `skills/wx-dev/references/calibration.md` 第 5 节重新标定）。三档奖励邀请函数量 50/40/25 随角色通关阶段不同，**禁止写死成成功判据**。
3. **wxclaim 1.5s 间隔版待实机复跑**：重点确认卡片重排补位稳定，并查清凌晨第三遍双弹窗实际领了什么（必要时截图核对道具名）。
4. **d20 截图去留待用户拍板**：宝库 OCR 标定还要用这批图，**不要跑 wxshotclean 清理**；三选一：留在 `测试图片集/运行截图/`、移到 `测试图片集/标定图片/`、或经用户批准升级进 `测试图片集/回归图片/` 并登记回归清单。
5. **失败截图口径待用户裁决**：是否统一机器可读字段 `FAIL_SHOT=<path>` 并约定调用方直接读图、不重复截图。`wxbaoku.ps1` 的关窗 STILL_VISIBLE 分支目前只打印不截图；`wxguildsign.ps1` 的 `Stop-GsFail`（自动截 `%TEMP%\wx-verify\guildsign_fail.png`）是现成模板。
6. **三个脚本框架可收敛（非紧急）**：`wxclaim.ps1` 的 `Close-WxClaimPopup`、`wxbaoku.ps1` 的 `Close-WxBkReward`、`wxblankclose.ps1` 的内联关窗逻辑三处重复，可收进 `_wxflow.ps1` 成同一个函数；claim/baoku 可补上 `wxguildsign.ps1` 已有的起点 `Test-WxTownPage` 守卫；收尾循环回城与失败截图也可向 guildsign 对齐。动公共库后必须跑离线回归（d20 十图 + 回归清单）。
7. **发版收尾**：用户批准后按 wx-dev 流程 commit → 改版本号、tag（仅主包）→ `skills/wx-dev/scripts/deploy.ps1 -Apply` → `git push origin main --follow-tags` → 复查 `[PASS]` → 更新待办与版本详录；发布前确认操作员空闲，发布后有 `[WARN]/[BLOCK]` 不派任务。
