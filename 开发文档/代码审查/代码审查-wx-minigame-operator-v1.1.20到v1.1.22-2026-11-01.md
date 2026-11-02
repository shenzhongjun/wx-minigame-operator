# 代码审查 — wx-minigame-operator v1.1.20..HEAD（v1.1.22 / fb2ccd8）

**结论：没有找到"必崩"的 bug，但有一个会让整条链白等 90 秒的死分支，还有四个"该点的没点、该判的判不出"的算错项。**

审查范围：`git log v1.1.20..HEAD` 共 23 个提交（wxgrind 模块化 P1~P5、探针/OCR/点击同进程、wxrelogin 守卫单源化、wxlogin 退役、STAMINA_POP 三连确认、poke 废止）。只读了这些提交改到的文件和它们的直接上下文。

已做的机器验证（都无副作用）：

- 31 个 `.ps1` 全部带 UTF-8 BOM，没有裸落盘的非 ASCII 文件。
- 全部 31 个脚本过 `[Parser]::ParseFile`，0 语法错误。
- 在一个干净进程里 dot-source `_wxcommon / _wxcore / _wxflow` 三件套，加载无报错；用 `-Pid2 999999`（不存在的进程）实跑 `Invoke-WxProbe / Invoke-WxPopup / Invoke-WxGoldGuard / Invoke-WxProbeHeal`，错误路径返回值正确。
- 用注入探针（不碰游戏窗口）实跑 `Wait-WxState` 六个序列，状态机行为与注释一致（下面第 3 条就是在这里露出来的）。
- `wxdoclint.ps1` = PASS。

顺带确认了一件最关键的事：**"裸输出污染返回值"这个同进程迁移的头号雷没有踩到**。`Init-PxBuf`、`Get-DesignBitmap`、`Import-WxBtnTemplates` 这些被直接调用（没写 `$null =`）的函数都实测只产出 0 个管道对象，`$r.Err` / `$r.State` 拿得到，返回值没有被拼成数组。

> 说明：审查基于 HEAD=`fb2ccd8`。工作区里 `references/tasks.md` 有一处未提交修改（不是我改的，也没碰）。

---

## 一档：会崩（都是"条件触发"，代码读出来的，没有实测崩过）

### 1. 进程内 `exit` 会把整条链带走（迁移带来的失败模式升级）

- 位置：`_wxcommon.ps1:130` 与 `_wxcommon.ps1:134`（`Get-ClientGeometry` 里的 `exit 8`）
- 触发条件：客户区缩放系数 S 超出 0.40~2.0（窗口被极端缩小/拉大、长宽比异常），或 `-Exact` 下尺寸不等于设计尺寸。
- 后果：旧版 `Get-ClientGeometry` 跑在探针**子进程**里，`exit 8` 只死子进程，wxrelogin 会把它解析成 `ERR` 再 `exit 9`。现在 wxrelogin / wxcharsel / wxgrind / `_wxflow` 都在**同一个进程**里调它，一个 `exit 8` 直接终止整条链路，中间一行 `STOP:` 文案都不会打印。
- 一句话改法：`Get-ClientGeometry` 别 `exit`，改成抛异常或返回带错误码的对象，退出码由最外层薄壳决定。

### 2. 进程内异常现在会直接终止调用方，而部分调用点没有 try/catch

- 位置：`_wxcore.ps1:483`（`$x = [int]$parts[0]`）、`_wxcore.ps1:491-495`，调用侧 `_wxflow.ps1:51`（`$null = Invoke-WxClick ...`）
- 触发条件：Steps 字符串里有解析不动的片段（例如某个坐标变量为空，拼成 `":513:800"`）。现在所有调用方都传常量/整数，**正常路径触发不到**。
- 后果：旧版 wxclick 是子进程，参数烂了只影响那一次点击；新版在 `Invoke-WxGoldGuard` 里裸调，异常会掀掉 wxgrind/wxrelogin 整个进程。wxrelogin / wxcharsel 自己的 `Invoke-Click` 包了 try/catch，反而是**单源守卫这条最关键的路径没包**。
- 一句话改法：`_wxflow.ps1:51` 改成 `try { $null = Invoke-WxClick ... } catch { ... }`，或在 `Invoke-WxClick` 里先 `-match '^\d{1,4}:\d{1,4}(:\d+)?$'` 校验再转 int。

---

## 二档：会算错

### 3. `Wait-WxState` 的"被踢登录页"兜底是死分支 —— 影响最大

- 位置：`_wxflow.ps1:139` → `if ($full -eq "LOGIN_PAGE") { return ... LOGIN }`
- 触发条件：wxgrind 等结算时被踢回登录页（挂机弹窗/掉线）。
- 后果（读过代码确认）：`Invoke-WxProbe` 的状态枚举里**根本没有 `LOGIN_PAGE`**（`_wxcore.ps1:164-171`；登录页像素判据 2026-10-27 已退役，登录页固定报 `UNKNOWN`，run-environment-pitfalls 也写了这条）。所以这个 `if` 永远不成立：wxgrind 被踢后只会一路 `UNKNOWN`，耗满 `SettleWaitSec`（默认 90s）后 `exit 2`，编排层再重试 3 次 = 白等约 4.5 分钟。
- 一句话改法：把第 139 行换成 `$o = Invoke-WxOcr -Pid2 $Pid2 -Task server; if ($o.Hit) { return LOGIN }`（跟 `Invoke-WxGoldGuard` 复验登录页用的是同一个判据）。
- 备注：这行是从旧 wxgrind 原样搬过来的老 bug，但这次单源化把它固化进了"公共状态机"，且注释还写着"UNKNOWN 十连全量深探验踢线"，属于承诺没兑现。

### 4. 复活弹窗代码判"停手"，文档判"点确定" —— 口径打架

- 位置：`_wxflow.ps1:46-49`（`$cls -ne "POPUP_IDLE"` 且没 `-AssumeGold` 就 `Verdict=STOP`）
- 触发条件：角色死亡，弹「是否使用不死鸟羽毛」。
- 后果（读过代码确认）：`Invoke-WxPopup` 会把它分类成 `POPUP_REVIVE`（`_wxcore.ps1:257`），守卫随后判 STOP，wxgrind 段1/段3 一律 `exit 6`。但 `coords.md:91` 写"羽毛=复活可点确定"、`coords.md:99` 写"立即复活 (700,513) 已授权"、`SKILL.md:111` 写"`POPUP_REVIVE`→点确定"。也就是说文档说该点、代码从不点，死亡一律停机。
- 一句话判定/改法：先确认以哪边为准。若要按文档，把第 47 行的放行条件改成 `POPUP_IDLE` 或 `POPUP_REVIVE`；若以代码为准，把 coords/SKILL 那两行改成"红线停机"。

### 5. STAMINA 分支没有重置 `$goldStreak`，"三连确认"被隔帧污染

- 位置：`_wxflow.ps1:120-130`（新增的 STAMINA 三连确认分支只 `$staminaStreak++`，没清零 `$goldStreak`）
- 触发条件：画面在 `GOLD_DIALOG` 和 `STAMINA_POP` 之间来回闪（战斗中金色爆闪 + 绿色特效同时存在时就会）。
- 后果（已用注入探针实测复现）：序列 `GOLD, STAMINA, GOLD, STAMINA, GOLD` 直接返回 `Result=GOLD`，也就是**只连了 3 个"不连续"的金帧就触发了守卫**，会去点 (700,513)。"三连确认过滤战斗结束金闪"的设计目的被削弱。
- 一句话改法：STAMINA 分支第一行加 `$goldStreak = 0`（GOLD 分支已经在清 `$staminaStreak`，补齐对称即可）。

### 6. 守卫点完不复验点击是否真的落地，但照样返回 OK

- 位置：`_wxflow.ps1:51-53`
- 触发条件：点击被前台/最小窗守卫拒绝（`Invoke-WxClick` 返回 `ExitCode=7`），或鼠标事件没生效。
- 后果（读过代码确认）：`$null = Invoke-WxClick ...` 丢掉退出码，只要分类是 IDLE 就 `Verdict=OK`。wxrelogin 阶段4 会把它当"已消弹窗"→ `$idleReclicked++` → 连续两次后报"金弹窗反复在屏" `exit 9`，实际原因却是"点击根本没被允许"。这也违反 `管理新规.md:71` 的"动作类模块点完自己复验，没生效就返回 2 或 9"。
- 一句话改法：接住返回值，`if ($click.ExitCode -ne 0) { return New-WxGuardResult -Verdict "STOP" ... }`，或干脆点完补一次 popup 复探再决定 OK。

### 7. 退出码三档只有 wxgrind 落地了，其余链路"可重试"仍然报 9

- 位置：`wxcharsel.ps1:100`、`wxcharsel.ps1:111`、`wxcharsel.ps1:113`、`wxrelogin.ps1:124`、`wxrelogin.ps1:132`
- 触发条件：切屏 3 次复核未中、屏号判定失败、20s 未见选角页这类"画面干净、原地再跑一次多半能过"的情况。
- 后果（读过代码确认）：全部 `exit 9`。按 `管理新规.md:70` 的契约，9 属于"STOP 禁止重试"，编排层只能停手报人，重登链白跑。契约里的 2 只在 `wxgrind.ps1:77/106` 用了。
- 一句话改法：把上述几处超时/复核失败改成 `exit 2`（红线类仍 9）。

### 8. 【怀疑，需长跑实测】OCR 的 SoftwareBitmap 从不释放，进程内缓存放大了这个问题

- 位置：`_wxcore.ps1:381`（`$sb = Invoke-WxOcrAwait (...)`，之后只用不 `Dispose`；`$decoder` 同样没释放）
- 触发条件：长时间挂机（39 轮 × 每轮多次 OCR），整条链在同一个进程里跑。
- 后果（未实测，只是读代码推的）：旧版每次 OCR 一个子进程，退出即回收；现在同一进程里几十上百个 WinRT SoftwareBitmap（每张 ~1212×456 RGBA ≈ 2MB 未压缩）只能等 GC/终结器，极端情况下内存缓慢上涨。
- 一句话改法：`$sb.Dispose()`（OcrResult 用完即可，decoder 也 Dispose 掉）。

---

## 三档：只是难看

1. **`wxrelogin.ps1:158`**：`Verdict=NONE` 分支 `continue`，跳过了第 161 行的 1s 节流。假金弹窗持续时这一轮没有等待，纯空转（每轮仍有两次探针，不会死循环，但白烧 CPU/OCR）。改法：`continue` 前补 `Start-Sleep -Milliseconds 1000`。
2. **`wxcharsel.ps1:62-64` / `wxcharsel.ps1:75-78`**：轮询 `while` 里没有 `Start-Sleep`。OCR 正常时每轮 ~0.25s 还好；一旦 OCR 快速失败（丢窗、返回 `Err`），就变成 4s×3 / 6s×3 的满核空转。改法：循环里加 `Start-Sleep -Milliseconds 200`。
3. **`_wxcore.ps1:321-323`**：先 `$bmp.Dispose()` 再在错误信息里读 `$bmp.Width/$bmp.Height`。实测读完是空值，不崩，但报错变成 `image x 过小`，丢掉了尺寸信息。改法：先把 `$iw/$ih` 存到变量里再 Dispose。
4. **注释过期**：`_wxcore.ps1:5-6` 还写"未迁入：wxocr / wxclick / wxcharsel 仍走子进程"；`_wxcore.ps1:237` 还写"仍走 wxocr 子进程（本轮未函数化）"，而第 246 行已经是同进程；`wxgrind.ps1:23` 写扫描带"±38"，代码是 ±25。改法：顺手改字。
5. **`wxgrind.ps1:98`**：段2 的"再来一次"点击仍走 `Invoke-Click` 子进程（`wxgrind.ps1:58` 那个包装），其余探针都同进程了，每轮白付约 1.3s 进程启动，与"7 处子进程改同进程"的说法不符。改法：换成 `$null = Invoke-WxClick -Steps ... -Pid2 $Pid2`。
6. **`wxgrind.ps1:26-28`**：`$script:grindHwnd` 现在只用于预检，`Resolve-WxRetryCoords` 已自己重新 `Find-GameWindow`，后面没人读它。改法：直接 `$null = Find-GameWindow ...` 或删这段预检的变量。
7. **契约格式没落地**：全包 grep 不到任何 `RESULT=` 首行，也没有 `#` 前缀的自由文案；`wxrelogin` 的 `perf:` 行同样不以 `#` 开头。`管理新规.md:69` 写的是"首行固定 `RESULT=OK|RETRY|STOP`"，属于文档先走、代码没跟。改法：要么薄壳补 `RESULT=` 行，要么把 §七.2 改成"暂不实现，仅保留退出码三档"。
8. **`-Img` 离线验图在 wxgrind 用不上**：`_wxcore.ps1:545` 的 `Resolve-WxRetryCoords -Img` 是给离线验扫描用的，但 `wxgrind.ps1:1` 的 param 里没有 `-Img`，命令行没法用，只能自己 dot-source 手写脚本调（又违反"临时脚本不落盘"）。改法：给 wxgrind 加一个 `-Img` 参数透传到 `Resolve-WxRetryCoords`。
9. **SKILL.md 两处与代码不一致**：`SKILL.md:87` 还写 wxgrind 有"轮盘保活"（poke 已在本区间废止）；`SKILL.md:91` 写 `-Char 1..6` 且"7/8 锁槽红线禁点"，但 `wxcharsel.ps1:25-26` 已经允许 1..7、卡表里 7 号是真实角色，`coords.md:126` 也写明"7 号槽已于 2026-10-31 建号，(704,370) 恢复可点；8 号槽仍锁定"。后果是 agent 照 SKILL 会拒绝选 7 号。改法：SKILL 那两处按 coords 现状改。

---

## 一句话汇总

- 优先级最高的修：二档第 3 条（`_wxflow.ps1:139` 死分支）——它让"被踢到登录页"这个最高频场景每次都白等 90 秒。
- 次高：第 4 条（复活弹窗代码与文档口径打架，需要你拍一次板）、第 5 条（`$goldStreak` 漏清零，一行就能补）。
- 一档两条都只是"条件触发"，正常路径碰不到，但反映了同进程化的通病：**模块内部的 `exit` 和异常现在会掀掉整条链**，建议后续把 `Get-ClientGeometry` 的 `exit` 改成返回值，并在守卫那条路径补 try/catch。
