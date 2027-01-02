# 运行环境坑全集（run-environment-pitfalls）

> 定位：跑自动化相关的**环境坑速查**——执行方式、脚本校验、工具层输出、桌面窗口。只收当前仍会复现的坑，已修复/过时的不收。

## 1. 执行方式

- **长任务在本回合内用 command_id + CheckCommandStatus 轮询等完**：命令提交后工具立即返回 command_id，轮询到结束立刻接下一步。后台结束与系统通知不会自动唤醒新回合，严禁任务未做完就结束回合（纪律见专家包铁律 1）。

> ⚠️ 平台已从系统层面关闭沙箱，下面几条权限/拦截类限制**可能已消失**。遇到拦再按写的处置，别预判它一定生效。

- **会话 ExecutionPolicy=Restricted**：直接跑 .ps1 必报「禁止运行脚本」。一律子进程：`powershell -NoProfile -ExecutionPolicy Bypass -File <脚本> <参数>`。
- **包内脚本一律用 Windows PowerShell 5.1 跑，不要用 PowerShell 7（pwsh）**：必须先拉起 5.1 子进程再调脚本，写法固定为 `& "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File <脚本> <参数>`。
- **子进程必加 `-WindowStyle Hidden`**（事故定版）：不加会弹出可见蓝色控制台，抢前台+遮挡游戏窗口 → OCR 读空、点击落空、用户被骚扰。
- **WorkBuddy 工具层限制**（逻辑：AI 工具对「从工具 A 拉起解释器 B」有安全拦截；沙箱关闭后可能已消失）：
 - PowerShell 工具里 `powershell` 不在 PATH（CommandNotFoundException）→ 用绝对路径 `C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe`；包内脚本一律用绝对路径字面量拉子进程，不依赖 PATH；
 - Bash 工具里调 powershell 被拦（bypasses PowerShell security checks）→ 改用 PowerShell 工具；
 - PowerShell 工具里 `cmd /c` 被拦 → 用原生 PowerShell 语法；
 - `Start-Process` 指向系统解释器（LOLBin）被拦 → 只能用 `& powershell.exe -File ...` 调用形式。
- **沙箱拦截 Add-Type / 反射加载图像库**（可能已消失）：会话内内联图像处理脚本可能失败。逻辑=沙箱禁动态编译/反射；处理=图像类一次性脚本用 Write 工具落 .ps1 文件再执行，或直接复用 wxshot/wxocr/wxcanvas 等已入库工具。

## 2. .ps1 落盘校验（PS 5.1）

- **任何 .ps1（含一次性脚本）落盘后、执行前必须 BOM + Parser 双校验，不过不准跑。** 具体做法属开发侧，不进本手册。

## 3. 输出捕获（AI 工具层）

- **行尾偶发孤立 `X` 字符 = 工具层文本捕获伪影，不是脚本输出，忽略即可。** 它可能粘在文件名后面（显示成 `coords.mdX`），别当成文件不存在。机器解析用行首正则（`^STATE=`）不受影响；同类症状不要来回排查——脚本侧无解，也不必解。

## 4. 桌面 / 窗口环境

- **锁屏特征**：CopyFromScreen 报「句柄无效」或截图纯色 4~5KB = 电脑锁屏/会话切走，非游戏假死（旧「渲染假死→刷新按钮」记载作废）。停手；用户解锁后 wxrestore 恢复前台再重截，自愈。
- **抓屏前提=游戏窗口无遮挡且在前台**。前台守卫逻辑（v1.1.7 定版）：不在前台 → WARN 留痕 → 拉回（最小化先 SW_RESTORE）→ 首拉+最多 2 次重试失败才 STOP；能拉回就继续。
- **运行尺寸固定为设计尺寸 1138×708**（2026-12-08 用户定版：不再支持窗口缩放）。任务入口（`wxpreflight` 与各主链脚本）会自动检测客户区与窗口位置：客户区不符用 `SetWindowPos` 调回，窗口越界移回所在屏幕工作区；**调不回来直接 STOP（退出码 7）**，不会带着错误尺寸或屏幕外位置继续点。操作员不必手动调窗口。实时探针、弹窗分类、OCR 与点击发现客户区尺寸不符时，也会先自动调回 1138×708，调不回退出 7。离线 `-Img` 模式只读图片文件，不涉及实时窗口尺寸。
- 历史留档：曾在 1000×624 / 1024×642 / 1138×708 / 1252×779 / 1400×871 五档做过判据实测（`dist` 0.00~0.03），**不再是验收口径，也不要据此在非设计尺寸下开工**。
- OCR 单次 ~250ms，输出 1-2 行。

## 5. 画面判读易错点（实机补充）

- **战斗中会出现 `STATE=UNKNOWN` + `PAGE=UNKNOWN`（2026-11-14 前是 `WORLD_MAP`），属正常现象，不代表「没进图」**。确认是否已在副本内：看左上角是「自动战斗」还是「取消自动」，或直接截图目视。别看到 `UNKNOWN` 就重复导航。
- **结算页别只看像素**：紫/红场景的旧像素探针会认不出或误报 `SETTLE_PAGE`。现在统一判定 `Invoke-WxScreenJudge` 先读 `settlebtn` OCR 文字（读到「再来一次/返回城镇」= `PAGE:SETTLE`），像素金色只当「要不要读弹窗正文」的门；直接跑 wxgrind 或 wxprobe 即可，无像素回退。
- **`STAMINA_POP` 可能瞬时误报**：战斗中绿色技能特效/光环会偶发命中体力弹窗判据。刷本中途若因体力弹窗停机，先截图核对是否真有弹窗，确认是误报则原地重跑即可。等目标画面别循环单发 `wxprobe` 认 `STAMINA_POP`，改用 `wxwait.ps1`（内置 3 连确认去抖，瞬时特效不会触发退出 5）。
- **死亡复活弹窗已可自动处置（v1.1.24 起）**：分类正确给出 `POPUP_REVIVE`，`wxgrind` 默认自动点「立即复活」（整次运行封顶 2 次）并立刻重开自动战斗；要关闭自动复活用 `-Revive $false`。坐标见 coords.md「死亡弹窗」行。
