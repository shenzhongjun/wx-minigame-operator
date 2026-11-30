# 工作交接文档 · 洗宠物界面改版与本次轮数统计 · 2026-11-25

> 会话：开发体
> 上一份：工作交接文档-wx-minigame-operator-洗宠物四属性与自检修复-2026-11-25.md
> 活跃待办唯一入口：`开发文档/待办/待办清单.md`（本文件不另起待办表）

## 一、版本状态

- `pet-reroll/` 独立工具已更新并重编译：`build/PetReroll.exe` 约 462 KB。
- 包内旧洗宠物脚本下线：删除 `packages/wx-minigame-operator/skills/wechat-minigame-automation/scripts/wxpet.ps1`，`SKILL.md` 脚本表同步删行。
- **包版本仍是 1.3.0，未 tag、未 deploy、未 push；`pet-reroll` 也未提交 git。** 是否提交/发版由用户决定。
- 改动文件：
  - `pet-reroll/src/PetReroll.cs`
  - `pet-reroll/runtime/petworker.ps1`
  - `pet-reroll/build/build.ps1`
  - `pet-reroll/README.md`
  - 新增 `pet-reroll/src/PetReroll.ico`、`pet-reroll/runtime/assets/qr_guild.png`、`pet-reroll/runtime/assets/qr_author.jpg`
  - 删除包内 `wxpet.ps1`，改包内 `SKILL.md`
- 校验：`build.ps1` 编译 OK；`devbom.ps1` 对 `petworker.ps1`、`build.ps1` 均 PASS；`wxdoclint.ps1` PASS（SKILL.md 181 行，触发既有的 180 行警戒 WARN）；单实例双开实测通过。

## 二、本次完成

### 1. 单实例锁
`Program.Main` 增加命名 Mutex `PetReroll.SingleInstance`。第二个实例只弹「已在运行」提示后退出，不会创建窗体、热键或 worker。实测启动两次均为 1 个主窗口 + 1 个提示窗。

### 2. 包内旧线清空
删除旧 `wxpet.ps1`（只洗光属性、50 轮报警线），`SKILL.md` 脚本表移除对应行。`wxpreflight.ps1` 只做 scripts 目录动态列举，不依赖该文件。正式洗宠物统一用 `PetReroll.exe`。

### 3. 界面改版
- **图标**：桌面宠物截图转多尺寸 `src/PetReroll.ico`，`build.ps1` 用 `/win32icon` 写入；窗口图标用 `Icon.ExtractAssociatedIcon` 读 exe 自带图标。
- **顶行**：开始、属性、未开始（x=252）、累积成功率（x=462，14F）、成绩单文字（x=682，9F，洗成后才显示）。
- **统计区**：连击 26F（x=16）；轮数 / 目标命中率 x=330；预期轮数 / 最高连击 x=500，且两者左对齐。
- **中间**：左侧「使用说明」面板（约 4/5 宽，含标题 + 四段操作说明）；右侧截图框，未洗成显示「洗炼中...」，洗成后显示 final 截图缩略图，点击用默认看图程序打开原图。
- **日志**：高度 268 → 134；日志下方是版本/公会信息、免责声明、两个二维码按钮（内嵌 `qr_guild.png` / `qr_author.jpg`，点开弹窗显示）。
- **开始前确认弹窗**：最后一句改为「如需强行中断，按下Ctrl+Shift+F12即可，也可迅速点击停止键或关闭小游戏。」；热键注册失败时提示改用停止键。
- 因顶行空间原因，移除「自检通过/未通过」小标签；自检结果仍在日志与顶部状态中。

### 4. 本次轮数 / 预期轮数 / 累积成功率
- `state.json` 的 `stats.<属性>` 新增 `attempt`（本次洗炼轮数），与历史 `rounds`/`hits` 分开。
- 语义：
  - 没洗成：关程序再开继续累计（持久化在 state.json）；
  - 洗成：下一次 worker 启动时识别 `keep >= Target`，把**完成属性**的 `keep` 和 `attempt` 清零（不要求用户手动重置）。
- 界面「轮数」读 `attempt`；「目标命中率」仍用历史 `rounds/hits`。
- 预期轮数固定 11110（p=10%、4 连的期望值）。
- 累积成功率 = `CDF(attempt)`，即本次已跑轮数内至少出现一次 4 连的概率，会随轮数上升。
- 老 state 迁移：桶里没有 `attempt` 时用该属性 `rounds` 兜底；当前界面仍显示 48 轮（尚未真实启动新 worker 落盘）。

### 5. 最高连击 bug（已修）
- 旧版洗光脚本输出 `ROUND=... RESULT=LIGHT ...`，界面只在 `RESULT=HIT` 分支更新 `best`，导致大「连击」到 3 而「最高连击」还是 0；四属性版又新增 `attr=fire` 字段，旧正则整行匹配不上。
- 现正则改为 `ROUND=(\d+) RESULT=(\w+)(?: attr=\w+)? raw=\[(.*?)\] keep=(\d+)`，并改成「解析出 keep 就更新 best」，两种行格式都能用。
- `best` 仍是本次运行内最高值，重启归零（未持久化）。

### 6. 洗成成绩单
- 成功时从 `PET_DONE ... attempt=N` 取本次轮数，`超越% = 1 - CDF(N)`，同时写日志和顶部右侧文字。
- 称号阈值（用户 2026-11-25 定稿）：
  - >90%：恭喜成功，夯爆了！
  - >80%：顶级！
  - >70%：人上人~
  - >30%：NPC~
  - >10%：非洲人，
  - >3%：非酋，
  - ≤3%：拉完了！
- 示例：4 轮→100%，1000 轮→91%，11110 轮→37%，20000 轮→17%，50000 轮→1%。

## 三、认知沉淀（给下一轮的人）

- 数学：4 连期望轮数 `E=(1-p^4)/((1-p)p^4)`，p=0.1 时为 11110；中位数约 7690；11110 轮时 CDF≈63.2%。「超过预期轮数还没出」是长尾，不是隐藏成功率在上涨。
- `rounds/hits` 与 `attempt` 不要混用：前者是历史统计（命中率），后者是本次洗炼（轮数 / 累积成功率）。
- `attempt` 在成功后**不清零**，让界面保留本次成绩；清零发生在下一次 `Read-PetState`，靠 `keep >= Target` 判定。这同时修掉了「上次 keep=4 被新一次继承、第一条命中就误判成功」的隐患。
- GUI 的 `Exited` 回调里加了 `p.WaitForExit()`，保证 `PET_DONE`/`PET_END` 异步输出先被 `OnLine` 处理，再判退出码。
- `state.json` 读取加了「必须以 `}` 结尾」的半截文件保护；worker 仍是 `Set-Content` 直写，GUI 靠此避免轮数瞬间掉 0。
- 125% DPI 下标签宽度易截断数值：轮数 140、预期轮数 190、目标命中率 165、成绩单 202 为实测可用宽度，改字号时同步复查。
- 本次开工前 `doccheck` 已有 5 条违规（2026-11-12 留痕 4 条断链 + 1 条缺头注），与本次改动无关，未处理。

## 四、待验证与待裁决

- **实机验证（未做）**：本次未开游戏跑洗炼。下一次真实运行需确认：① `state.json` 各属性出现 `attempt`；② 洗成后顶部右侧文字与日志同时出现；③ 下一次开始时 `attempt` 归零。
- **最高连击持久化**：当前重启归零；需要跨运行累计可再加存储，未做。
- **发版**：包内 `wxpet.ps1` 已删但版本/部署未动；`pet-reroll` 与包内改动都在工作区未提交。请用户决定是否提交、是否升级插件版本并发布。
- 包内 `references/ui-map.md`、`judges.md`、`coords.md` 仍保留宠物页的「判光」旧描述；本次只清脚本线，未改这些知识档案，是否同步四属性口径待定。
