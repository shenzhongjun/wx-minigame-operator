# 工作交接文档 · wxabyss进深渊链与chaostime判据 · 2026-12-26

> 会话：开发体（Trae 开发会话）
> 上一份：`工作交接文档-wx-minigame-operator-wxclaim领奖链重做与wxbaoku宝库扫荡链验收-2026-12-26.md`
> 活跃待办唯一入口：`开发文档/待办/待办清单.md`（本文件不另起待办表）

## 一、版本状态

- 本次提交后打附注 tag **v1.5.2** 并 `git push origin main --follow-tags`。
- **沿 v1.5.1（2026-12-26 13:48）先例：只做 git 快照标记，`plugin.json` 保持 `1.5.0` 不 bump，不跑 `deploy.ps1 -Apply`（用户明确「不发版」）**。即：源码与 git 已更新，但货架/已安装副本未同步，操作员新会话仍加载旧部署；要真正生效需另行走发版 deploy。
- 本提交实际含**两块来源不同的改动**（同一工作区、同一 commit；`_wxcore.ps1` 同文件内含两块 hunk，无法文件级拆提交）：
  1. 本会话产出：`chaostime` OCR 任务 + `wxabyss.ps1` 进深渊链 + 四处文档/待办同步（详见下）。
  2. 工作区在本会话开工前已存在的未提交「金色复核」改造（注释日期均为 2026-12-26，疑为当日另一开发会话产出）：`_wxcore.ps1` 新增 `Invoke-WxGoldReview`（定义在 :495）、`wxprobe.ps1` 增 `GOLD_REVIEW=` 复核行、`wxcharsel.ps1` 起点守卫改「probe 首判 GOLD → OCR 二次复核（FALSE_GOLD/POPUP_IDLE/真弹窗分流，最多 2 轮）」并 dot-source `_wxflow.ps1`、`wxgrind.ps1` 进图等待段补 GOLD 三连后交 `Invoke-WxGoldGuard`。提交前已对 5 个相关 ps1 跑 `devbom.ps1` 全部 PASS，并确认 `Invoke-WxGoldReview`/`Invoke-WxGoldGuard`（`_wxflow.ps1:30`）定义存在；**该批改造本会话未做实机验证**，其验收对应待办 #30 方向（金色像素误报 exit 6），后续实机若异常优先回查这一批。

## 二、本次完成

### 1. 新增 OCR 任务 `chaostime`（`_wxcore.ps1` `$script:WxOcrTasks.chaostime`）

- 用途：深渊链「世界地图 → 冥渊」后的到达确认，读左下角描述区金色标题「超时空」（不取左上「剧情关卡」，因为那是整个剧情模块大标题、专属性弱）。
- 参数（唯一真相在代码）：区域 `(238,584)-(321,614)`、`kind='kw'`、`kw='超时空'`、`minhit=2`（3 字容忍丢 1 字，沿 ticketpop 先例）、`f=8` 单框。
- 标定：2026-12-26 截图 `测试图片集/标定图片/深渊-超时空选图页-20261226.png`（`.gitignore` 忽略标定图片目录，**不入库**）；wxwhitebox white(thresh=170) 亮核 bbox `(245,589)-(314,609)` count=693；紧框离线 + 实时各跑均干净读出 `超时空`。
- 离线反样本 7 张全 MISS（主城雪地/顶栏体力/公会主页/战斗自动开/暗之魔域战斗/暗之魔域结算/登录选服）；旧标定图 `深渊页-冥渊模式选图-六卡-20261108.png` HIT。
- **关键边界（实测修正过一次错误判断）**：点「开启冥渊」**前**（右下蓝钮「开启冥渊」+ 冥渊入口-1~6 卡）与点完**后**（右下红「冥渊模式」+ 冥渊入口/炎/森/冰/暗六张魔域卡）是**同一个页壳**，左下「超时空」标题与描述两态像素相同，`chaostime` **两态都 HIT，不能判断冥渊是否已开启**。开启状态确认需另建右下角按钮文字判据（未做）。

### 2. 新增 `scripts/wxabyss.ps1`（进深渊一键导航链，已单次实机走通）

- 链路（设计坐标全部出自 `coords.md`，脚本零新坐标）：
  1. `(82,109)` 主城世界地图入口 → 等 `-GapSec`（默认 1.5s）
  2. `(276,342)` 世界地图冥渊 → delay 0，进入 OCR 轮询
  3. `Invoke-WxOcr -Task chaostime` 立即首读、未中每 1s 重读，上限 `-ChaosWaitSec`（默认 15s）；超时截 `%TEMP%\wx-verify\abyss_chaos_timeout.png` 并 `exit 2`（此时只点过地图/冥渊，未动开启及之后步骤，可重试）；OCR 出错透传其 ExitCode，`unavailable` → exit 7
  4. HIT 后 `(1092,652)` 开启冥渊 → 等 GapSec
  5. `-Card` 六选一卡片（ValidateSet 解析期拦截非法值，零点击）→ 等 GapSec
  6. `(928,595)` 关卡详情弹窗开始战斗 → **Steps 末尾 `auto`**
- `-Card` 映射（key=坐标）：`entrance3`=冥渊入口-3(285,269)、`flame`=炎之魔域-3(585,264)、`forest`=森之魔域-3(890,261)、`entrance6`=冥渊入口-6(398,458)、`ice`=冰之魔域-3(681,462)、`dark`=暗之魔域-3(1000,454，默认)。
- **链尾 `auto`（用户拍板的方案 A）**：`Invoke-WxClick` 解析到 `auto` 步骤时在同一进程链 `& wxautoensure.ps1`（`_wxcore.ps1:1046-1054`），日志并入点击输出，无 `AUTO_ENSURED` 即返回 exit 3。这样「点开始战斗 → 开自动」不拆工具往返（手册低延迟规矩），首场自动由 wxabyss 负责；wxgrind 的 ensure 只覆盖第二场「再来一次」之后。
- 退出码：0=六步点击 + `AUTO_ENSURED`；1=窗口未找到；2=CHAOS_TIMEOUT；3=auto 开自动失败；7=尺寸/前台/OCR 环境；其余透传点击库 STOP 码。
- 实机结果（2026-12-26 下午，pid 28880，暗之魔域-3）：首次运行六步点击完成、CHAOS 一次 HIT，但当版脚本链尾**未带 auto**，随后错误地把 wxgrind 挂后台且设 25s 等待，被用户中止（教训见第三节）；补方案 A 后第二次运行：开头 `FIX 客户区 179x24 -> 1138x708`（窗口最小化，Assert-WxDesignSize 自愈），CHAOS HIT，auto 段 `t=1.1s UNKNOWN → t=2.3s OFF[自动战斗] 点 1 次 → t=3.6s ON[取消自动] → AUTO_ENSURED elapsed=3.6s clicks=1`，`ABYSS_EXIT=0`。

### 3. 文档与待办同步

- 包内 `SKILL.md` 脚本清单加 `wxabyss.ps1` 行（方案 A 后改为「链尾 auto、DONE 时首场自动已开」口径），全文 169 行（上限 200）。
- `references/features/dungeon-runs.md` 冥渊小节加「固化入口 wxabyss」段（含用法、首场/第二场自动分工、两个固定 1.5s 薄弱段、chaostime 边界）。
- `references/judges.md` 加「冥渊超时空页 `chaostime`」小节并更新接入状态（wxabyss 用它做到达轮询）；页面身份表加一行。
- 包外 `开发文档/对照表-英文状态与术语中文说明-2026-11-01.md` 加：`OCR=chaostime=HIT/MISS`、`wxabyss.ps1` 脚本行、`ABYSS_ENTER=DONE/FAIL reason=CHAOS_TIMEOUT`、`-Card` 六取值行。
- `开发文档/待办/待办清单.md`：#5（刷深渊链固化）状态 `待办 → 待实测`，单元格追加 2026-12-26 进展与剩余验收；**删除 #6**（冥渊页 OCR 轮询替代固定 9s）——已由 chaostime 轮询 + wxabyss 落地且有当日实机 HIT 证据。
- 校验：5 个 ps1 `devbom` 全 PASS；`wxdoclint.ps1` PASS（坐标泄漏 0）。

## 三、认知沉淀（给下一轮的人）

1. **第一场战斗的自动战斗归进图链，不归 wxgrind**。wxgrind 的 `Invoke-EnsureAuto` 在「点再来一次 → 确认进图」之后才执行，第一轮启动时它先等首场结算。任何「导航脚本点完开始战斗」的链路，结尾必须像 wxabyss 一样带 `auto`（或立即前台单独跑 wxautoensure），否则首场站桩——这是本会话用一次被中止的事故换来的确认。
2. **严禁把长任务挂后台**（操作员 agent 铁律，开发会话代跑同样适用）：后台命令有时长上限、结束不唤醒智能体，也无法及时截图盯场。用户明确要求前台执行时，用 blocking 前台跑；超 9 分钟的任务在回合内分段前台等待、段间查状态/截图，不要用 `blocking=false` 一挂了之。
3. **`chaostime` 只认「超时空页壳」，不认开启状态**。下一步固化「开启冥渊 → 六卡切换」段时，需要新判据：右下按钮文字「开启冥渊（蓝）/ 冥渊模式（红）」OCR 任务（坐标带约 (1092,652) 附近，红态在右下角骷髅图标下，需重新按标定流程量框，禁止直接把点击坐标当 OCR 区域）。
4. **两个固定 1.5s 段是已知实机风险**：「开启冥渊→六卡网格」「卡片→关卡详情弹窗→开始战斗」目前死等 `-GapSec`，而档案有 2026-11-01 冥渊过渡 >2.5s、跟进点击误触已开页面卡片的教训。下次实机重点盯这两段落点；若点空/点错，按熔断停手截图，不临场加大延时硬试，改为状态轮询（开启判据 + 弹窗开始战斗按钮 OCR）。
5. **git/tag 口径**：本仓近期存在「tag 末位 +1 打快照但 plugin.json 不动、不 deploy」的做法（v1.5.1、本次 v1.5.2）。若用户说「发版」才走 `release.md` 全流程（建议版本号审批 → bump plugin.json 三处同步 → commit/tag 同号 → `deploy.ps1 -Apply` → push → deploy 复查）；说「commit+tag+push 不发版」就严格只做 git 动作。
6. **环境杂项**：本次多条 git 命令并行时出现过 `.git/index.lock` 被外部回收站清理的提示，后续 git 写操作已改为串行；若再遇 lock 报错，先确认无 git 进程再删锁。`测试图片集/标定图片/` 与 `.trae/` 均被 `.gitignore` 忽略，标定图和计划文档不入库，交接时以本文件记录的路径/数值为准。
7. **下一回合建议顺序**（用户在场配合实机）：游戏复位主城 → 前台跑 `wxabyss.ps1 -Pid2 <pid>`（已含自动）→ 看 DONE 与 `AUTO_ENSURED` → **前台** `wxgrind.ps1 -Pid2 <pid> -Rounds 18 -AutoRetry` 分段盯（每段 ≤9 分钟），前 3 场重点核对：第二场起 wxgrind 自己 ensure 正常、结算「再来一次」落点、无 exit 2/6；18 场跑完再按角色换 `-Card`/换角色补 #5 的连续 3 角色验收。
