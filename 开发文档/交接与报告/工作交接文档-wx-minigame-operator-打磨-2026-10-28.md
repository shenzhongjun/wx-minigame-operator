# 工作交接文档 — wx-minigame-operator 流程打磨（2026-10-28 晨，v1.1.10）

---

## 〇、铁律（最高优先级）

1. **严禁耗费大量 token 自行探索；有疑惑立即停手问用户**，严禁臆测或带困惑继续跑，token 大的任务（截图/指位置）交用户随手做。
2. **一步步打磨严禁跳步**，每个改动手上验证后再走下一步；改完脚本必须跑 Parser + UTF-8 BOM 校验。
3. **结果与已知事实矛盾 = 停手报用户**，严禁继续跑或叠加机制自救。
4. **非幂等按键（返回键/菜单开关类）严禁循环重按**，每按一次必须验证状态变化，验证不过就停 + 截图。

---

> 仓库：`C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator`（git，查历史任务/事件全文用 `git log -p -- <文件>`）

## 一、版本状态

- **当前 v1.1.10**（tag `v1.1.10`，2026-10-28 晨）。新增 `wxautoensure.ps1`：自动战斗快速确保（OCR autobtn 轮询，OFF→点 (215,172)→重读验证，ON 不误关，实测 2.0s）；塔链 C 断言=练习说明框白字块≥400 (395,195)-(625,268)；事件20：暂态弹窗 OCR 乱码 UNKNOWN→等 3s 重扫自愈，连续 2 次才停。
- 版本链：v1.1.0 相对坐标 → v1.1.2 几何层重构（chrome=55px）→ v1.1.5 页面身份 OCR 化 → v1.1.6 挂机弹窗自动重登 → v1.1.7 守卫升级+最小窗口 800 线 → v1.1.8 登录/选角拆分 → v1.1.9 OCR N 字命中容错+55px 体系固化 → v1.1.10（见上）。
- **OCR 匹配铁律**：全面 N 字命中（2字=N=2 零容差、3-4字=N-1、5-7字=3、8字+=4，函数在 _wxcommon）。**任何形式的二次兜底严禁再加**；撞车防护靠区域隔离，不靠字符池。
- **55px 坐标体系**：坐标语言恒为 **1138×708**，换算严禁手算——正向 ConvertTo-ScreenPoint、反向 ConvertFrom-ScreenPoint，标定脚本也必须调函数。三种抓图语义：wxshot 无 -Raw=设计坐标可对照；wxshot **-Raw=无标题栏，图内坐标≠设计坐标**；wxocr -Task=零换算。权威表述见 coords.md 头部。
- **职责拆分**：`wxlogin` 只管登录链（到选角页即止）；`wxcharsel.ps1` 选角专职（判屏/切屏/幂等双击，-StartGame 可选）。
- 升级流程：改文件 → CHANGELOG → tasks.md 存档 → commit → `git tag -a vX.Y.Z`；查版本 `git tag -n`。

## 二、页面身份体系（一律 OCR，探针像素判据已退役）

| 页面 | 权威判据 | 要点 |
| --- | --- | --- |
| 主城 | `wxocr -Task town`：区 (140,158)-(270,192) 读「选角」 | 2 字零容差；模态弹窗压屏时 MISS 属正确 |
| 登录页 | `wxocr -Task server`：区 (488,455)-(638,492) 读「巨龙山脉」，minhit=3 | 唯一登录判据；「进入游戏」美术字读不动，已放弃勿再试 |
| 选角页 | `wxocr -Task charsel`；屏号用 scr1w/scr2w 宽判据 | kw+kw2 合并去重后任意 3 字命中=HIT |
| 弹窗 | wxpopup v2：金钮守卫 + 正文 OCR 分类 | 顶号=停 / 挂机=点确定(700,513) / 扩展券=点取消(471,502) / 羽毛=点确定 |
| 战斗/结算 | wxprobe 粗信号 | AUTO_ON/AUTO_OFF 模板、SETTLE/TOWER 像素统计有效 |

- wxprobe TOWN_PAGE / LOGIN_PAGE 已退役，主城/登录页报 UNKNOWN **属预期**，不是故障。

## 三、冒烟测试（非专家包组件，不打 tag）

- 脚本统一放 `C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\冒烟测试\脚本\`，引用包内 `_wxcommon.ps1`/`wxocr.ps1` 绝对路径；任务档案写包内 tasks.md。
- 现有件：`wxsmoke-charsel10.ps1`（scr1w/scr2w 判屏随机选卡）、`wxsmoke-charswitch10.ps1`（整链角色切换）、`test-foreground-guard-2026-10-27.ps1`（前台守卫定向件）、`test-minhit-semantics.ps1`（匹配语义单测，改匹配逻辑先跑它）。均已实机验收全过。
- 实证机制：**选角页进入时停在「上次选中角色所在屏」**，写新流程直接依赖此行为勿再猜。

## 四、待办

1. 副本-回城链，具体按用户描述进行。

## 五、环境备忘

- 沙箱拦截 Add-Type/反射加载图像库——图像类一次性脚本走「Write 落 .ps1 再执行」，或复用 wxshot/wxocr/wxcanvas。
- PowerShell Restricted：一律 `powershell -NoProfile -ExecutionPolicy Bypass -File` 子进程跑。
- Read 工具显示截图有缩放（≈0.40），图上像素数字严禁直接当坐标用。
- OCR 单次 ~250ms；抓屏需游戏窗口无遮挡且在前台。
- **前台守卫**：不在前台→WARN 留痕→拉回前台→首拉+最多 2 次重试失败才 STOP（`Confirm-WxForeground`，能拉回就继续）。
- **最小窗口守卫**：客户区宽 <800 直接 STOP（`Test-WxMinClientW`；wxocr -Img 离线不受限）。实测可用 888×574 / 1187×748；693×460 读空，敏感区间非单调。
- token 教训：上下文累积计费，图片吞金。**一个会话干一个阶段，干完即换新会话**；会话内少整读多 grep，截图只在必要时看。
