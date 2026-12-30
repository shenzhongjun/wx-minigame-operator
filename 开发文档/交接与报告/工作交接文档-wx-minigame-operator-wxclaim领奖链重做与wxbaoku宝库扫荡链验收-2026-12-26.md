# 工作交接文档 · 领奖链 / 宝库扫荡链 / 公会签到链与关窗收敛 · 2026-12-26

> 活跃待办唯一入口：`开发文档/待办/待办清单.md`（本文件不另起待办表）。
> 同日 wxabyss 进深渊链另有交接：`开发文档/交接与报告/工作交接文档-wx-minigame-operator-wxabyss进深渊链与chaostime判据-2026-12-26.md`。

## 一、当前代码形态（包 `packages/wx-minigame-operator/skills/wechat-minigame-automation/`）

### 关窗唯一实现：`scripts/_wxflow.ps1 → Invoke-WxBlankClose`

- 三条链共用的「OCR 认提示 → 点关闭点 → 复验」状态机，2026-12-26 由 wxclaim / wxbaoku / wxblankclose 三份重复实现收敛而成；只返回结果对象不打印，输出行由各薄壳自己格式化。
- 关闭点运行时从 `$script:WxOcrTasks['blankclose']` 区域中心取值（当前 (575,633)），调用方禁止另写固定坐标。
- 参数：`-Pid2 -Img -WaitSec（0=单次识别，>0=时限内 800ms 轮询）-NoClick -Tag -Debug`；结果 `Status = CLOSED / DRYRUN / MISS / STILL / VERIFY_ERR / UNAVAILABLE / ERR`，对应退出码 0 / 0 / 2 / 9 / 7 / 7 / 底层码。`VERIFY_ERR`＝点后复验 OCR 失败、无法确认关闭（2026-12-27 修待办 #27，三个输出入口均打印 `BLANKCLOSE=VERIFY_ERR`）。
- `scripts/wxblankclose.ps1` 现在只是薄壳（保留 `-Pid2 -Img -NoClick -Debug` 与原有全部输出 token），离线 `-Img` 路径走同一函数。

### `scripts/wxclaim.ps1`（商城每日免费羽毛 + 体力）

- 链路：尺寸对齐（不符 exit 7）→ 商城 (876,103) → 礼包分类 (80,278) → 第 1 点 (324,305) 领不死鸟羽毛 → `Invoke-WxBlankClose -WaitSec 5 -Tag stage1` → 间隔 `-GapSec`（默认 1.5s）在**同一坐标**再点一次领每日体力（羽毛领走后卡片重排、体力免费卡补到同卡位）→ `-Tag stage2` 关窗 → 返回键 (39,86) 点 **1 次** → `Test-WxTownPage` 末态复验。
- 末态：首次未中只等 1200ms 原样重读一次，不追加点击；通过打 `CLAIM_FEATHER=DONE` exit 0；仍非主城截 `%TEMP%\wx-verify\claim_town_fail.png`，打 `CLAIM_FEATHER=FAIL reason=NOT_TOWN` exit 9；关窗段非 CLOSED 带 stage 段号 exit 2/7/9。
- 参数：`-Pid2 -PopupWaitSec 5 -GapSec 1.5`。

### `scripts/wxbaoku.ps1`（金银宝库每日扫荡，每角色 1 次、不耗体力）

- 链路：尺寸对齐 → 冒险 (936,664) → 冒险菜单「副本」(843,563) → 日常副本页金银宝库卡 (417,211) → 「扫荡最高通关」(768,592) 点 1 次 → `Invoke-WxBlankClose -Tag reward` 关奖励窗 → 返回键 (39,86) 点 **2 次** → `Test-WxTownPage` 末态复验。
- 两次返回的语义：**第 1 击是关闭宝库详情界面（不是返回动作），第 2 击才是真正离开副本日常页回主城**；主城复验只在第 2 击后做，未中 1200ms 重读一次，不追加点击。
- 末态通过打 `BAOKU_SWEEP=DONE`；失败截 `%TEMP%\wx-verify\baoku_town_fail.png`，打 `BAOKU_SWEEP=FAIL reason=NOT_TOWN` exit 9；关窗读不到提示 exit 2 不盲点。
- 参数：`-Pid2 -PopupWaitSec 5 -GapSec 1.5`。

### `scripts/wxguildsign.ps1`（公会签到，2026-12-26 减法定稿）

- 链路：尺寸对齐 → 公会 (1012,664) → pagetitle 含「公会」硬判定（读空等 1200ms 重读一次，仍不是公会页 → `Stop-GsFail 'B 公会页'` 截图 exit 9，未碰档位）→ 公会签到 (993,193) → 档位（Diamond (585,582) 默认 / Normal (363,582) / Super (807,582)，后两档未实测）→ 面板 X (131,152) → 返回键 (39,86) **固定 1 次** → `Test-WxTownPage` 复验（同款 1200ms 重读），失败截 `%TEMP%\wx-verify\guildsign_fail.png` exit 9。
- 已删除：起点主城守卫（主城身份由上游调用方保证）、档位灰化像素软断言与 `SIGN_STATE` 输出（点了即完成，当天已签时点击幂等不重复扣钻）、`-Img` 离线诊断模式、返回循环（原上限 3 次）、私有 mouse_event 点击函数；全部点击统一走 `Invoke-WxClick`。
- 保留纪律：**公会坐标 (1012,664) 在公会页内绝不重点**——该点在公会页落在右下「发布招募」。
- 参数：`-Kind Diamond/Normal/Super -Pid2 -SkipSign`。

## 二、档案与校验的当前状态

- `SKILL.md` 脚本表已登记 wxclaim / wxbaoku / wxguildsign / `_wxflow.Invoke-WxBlankClose` 的现行口径；标准作业顺序含宝库扫荡。
- `开发文档/对照表-英文状态与术语中文说明-2026-11-01.md` 已登记 `[stage1]/[stage2]`、`[reward]`、`CLAIM_FEATHER=DONE/FAIL reason=NOT_TOWN`、`BAOKU_SWEEP=DONE/FAIL reason=NOT_TOWN`、`Invoke-WxBlankClose`；退役/删除行已全表清掉（含 `SIGN_STATE`、`IMGREPORT`、`PANEL_OPEN/CLOSED` 等），不留退役标注。
- 包内宠物（洗宠 / 升星 / 天赋）内容已从文档彻底删除：`ui-map.md` 宠物培养节、`judges.md` 升星成功弹窗节与公会灰化按钮态节、`coords.md` 宠物·培养-升星页节及宠物专用关闭点 (200,580)。通用关闭点 (575,633) 保留在 `coords.md` 新「通用弹窗」节。`coords.md` / `ui-map.md` 商城道具页子分类枚举里的「宠物」是游戏实时页签名与坐标 (455,152)，属商城地图，保留。
- `references/features/daily-claim.md` 是**用户有意删除**，不恢复；每日领体力/羽毛的流程知识以 `wxclaim.ps1` 头注 + `SKILL.md` 脚本行为家，SKILL 路由已同步移除。
- 静态校验：2026-12-26 改动的 5 个 ps1（`_wxflow` / `wxblankclose` / `wxclaim` / `wxbaoku` / `wxguildsign`）`devbom.ps1` 全部 PASS；2026-12-27 再改 `_wxcore`（删宠物 OCR 三任务）、`_wxflow` + 三个入口（VERIFY_ERR）后相关 ps1 复跑 devbom 仍 PASS；`wxdoclint.ps1` PASS；`doccheck.ps1` 0 违规。
- 离线验证：d20 十图经 `wxblankclose -Img`（即共享函数）矩阵全对——5 张奖励/领奖窗 HIT exit 0（raw 逐字「点击空白处关闭」），5 张页面负样本 MISS exit 2；`regress-baseline-audit` exit 0；三个链脚本传不存在 pid 均在首次点击前被窗口守卫以 exit 1 拦下（接线冒烟，未碰游戏）。

## 三、跑链操作口径

- 游戏进程每次按标题重新取：`Get-Process WeChatAppEx | Where-Object MainWindowTitle -eq '勇士之心'`；脚本开头自动把客户区对齐 1138×708，调不回 exit 7。
- 三条链都**从主城调用**，起点主城由上游（操作员/编排）保证，脚本不做起点自证；多角色切换走 `wxcharsel.ps1`，选卡仍须人工看截图确认目标卡。
- 宝库唯一消耗动作是「扫荡最高通关」(768,592)，与相邻「开始战斗」(948,592) 相距约 180px，严禁误点；链内无任何付费坐标。
- 若游戏记住上次停在远古/航路 tab 导致宝库卡 (417,211) 点空，在 `(843,563)` 与 `(417,211)` 两步之间插一段 `71:172:1500`（左侧「日常副本」tab）。
- 宝库返回次数以固定 2 击 + 一次 OCR 重读为准，**不自动追加点击**；若以后实机证明 2 击不够，按标定流程改链并同步 SKILL/对照表/本文，不要自行加回无限循环。
- 宝库详情面板本身的关闭仍可用弹窗外空白 (1060,680) 或 X (131,148)；奖励/恭喜获得窗统一走 blankclose (575,633)。

## 四、仍挂着的事

1. **实机复跑欠账**：wxclaim 的 1.5s 间隔版 + 新增末态复验/失败截图、wxguildsign 换 `Invoke-WxClick` 通道后的完整链、收敛后的 wxbaoku、以及 2026-12-27 的 VERIFY_ERR 新分支都只过静态/离线/假 pid 冒烟，需用户盯屏各跑一遍（建议 claim → baoku → guild 顺序）。收敛前 baoku 曾三轮实机 exit 0、claim 2s 间隔版曾三遍 exit 0，仅供参考。
2. **领奖/宝库缺业务结果强自证**：blankclose 只证明「有可空白关闭的窗」，不认证窗内道具。宝库次数绿字「角色1/1」→ 红字「角色0/1」的 OCR/颜色任务未建（样本：`测试图片集/运行截图/金银宝库详情-扫荡前次数1-1绿字-角色1-20261220-d20-056.png`、`金银宝库详情-扫荡后次数0-1红字-角色1-20261220-d20-058.png`；旧区域值约 (796,356) 已失效，**禁止照抄**，按 `skills/wx-dev/references/calibration.md` 第 5 节重新标定）。三档奖励邀请函 50/40/25 随角色通关阶段不同，**禁止写死成成功判据**。
3. **d20 十图去留待用户拍板**：宝库 OCR 标定还要用，不要跑 wxshotclean 清理；三选一：留 `测试图片集/运行截图/`、移 `测试图片集/标定图片/`、经批准升级进 `测试图片集/回归图片/` 并登记回归清单。截图保留期已放宽到 15 天（提交 053337b）。
4. **失败截图机器字段未统一**：claim/baoku/guild 现都落 `%TEMP%\wx-verify\*_fail.png` 并打印 `fail screenshot=<path>`；是否统一为可解析的 `FAIL_SHOT=<path>` 字段待用户裁决，调用方目前按文本读图。
5. **发版**：本交接主题的代码/文档已随 2026-12-26 并行会话的提交进入 git（4c175e9 / 053337b / 16164cf，tag `v1.5.2` 由 wxabyss 会话操作）；2026-12-27 的宠物死任务删除、VERIFY_ERR 修复与文档清理在当前工作区未提交。deploy 到安装目录、push、tag 等发版动作以 `skills/wx-dev/references/release.md` 为准且必须经用户明确批准，发布前确认操作员空闲。
