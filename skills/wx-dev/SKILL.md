---
name: wx-dev
description: wx-minigame-operator 项目的开发执行技能。修 bug、改包内脚本或技能源码、实现待办、发版时使用。触发词：改代码、修一下、开发、发版、发布新版本、实现待办。
---

# 开发执行速查

> v0.4（2026-11-10）：规则唯一真相在 `references/` 与包内档案；项目根 `README.md` 只做导航。详细发版步骤、验证策略、写码坑分别看 `references/`。

## 0. 开局自检

1. 项目根存在：`C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator`。
2. 三个入口存在：`开发文档/待办/待办清单.md`、`packages/wx-minigame-operator/`、`skills/wx-dev/scripts/deploy.ps1`。
3. 疑似操作员正在跑任务 → 发版前停下问用户；改码不受影响。
4. 文档操作按「写哪种文档」分流，不一刀切加载 `doc-governance`：
   - 动包内 .md → 守主档 §5：§5.1 文件分工（别弄坏结构）、§5.2 粒度红线（只写操作员必需的结果和结论），改完跑 `skills/wx-dev/scripts/wxdoclint.ps1`。
   - 写交接/留痕/方案/接口契约 → 一律用 `skills/doc-governance/scripts/docnew.ps1` 生成：命名、目录、头注都在模板里；默认预览，确认后加 `-Create` 才落盘。代码审查文档不由开发会话写（走 wx-review 专门会话）。
   - 更新包外活文档（待办清单、版本详录、对照表、主档）→ 就地最小改动，保持既有结构。
   - 其余文档操作（改名、移动、归档、删除、体检、归属拿不准）→ 加载 `doc-governance`；定期文档治理放专门会话做，开发会话不主动做。

## 1. 四步流水线

### ① 领任务

1. 从用户口述或 `开发文档/待办/待办清单.md` 领任务，先向用户复述“做什么、怎么验收”。背景只读相关部分：主档相关段落、`测试图片集/回归清单.md`，必要时再读 `开发文档/接口规范/`。
2. 会改变包内行为的功能开发，先把自己当成操作员加载 `packages/wx-minigame-operator/` 的操作员专家包和包内技能。只改开发文档、开发技能等不影响包内行为的任务，不必加载。

### ② 改码

- 只改 `packages/<包名>/` 和 `skills/<技能名>/` 源码；部署目录只由发布脚本写入，不手工修改。
- 公共库改动按影响面回归；`_wxcore` 函数改动同步核对薄壳。
- 写码坑看 `references/coding-pitfalls.md`；固化规范看 `references/coding-rules.md`；新量坐标/重标区域按 `references/calibration.md` 走（截图 → 脚本测量，多数用 wxwhitebox → 实点 → 入库）。
- 过程截图放 `测试图片集/运行截图/`，标定用图放 `测试图片集/标定图片/`，都按 `场景-内容-日期.png` 命名。场景标定和功能开发完成后，提醒用户是否升级为发版基准；用户批准后再移到 `回归图片/` 并登记回归清单。
- `.ps1` 落盘只验**改动的那个文件**：`scripts/devbom.ps1 -Path <文件>`。**全仓扫描只在发版前做一次**。
- **新引入的英文函数名、新输出的英文值**（如函数 `Invoke-WxStaminaKind`、输出 `reason=TICKET`），同一轮写进 `开发文档/对照表-英文状态与术语中文说明-2026-11-01.md`，避免后续看不懂日志。
- 涉钱/账号安全逻辑，先问用户再动。
- 新建或改 `冒烟测试/脚本/` 下 ps1，头注三字段按 `references/coding-rules.md`「冒烟脚本头注」写齐（doccheck 自动查）。

### ③ 三道闸

| 闸 | 工具 | 标准 |
|---|---|---|
| 离线回归 | 回归图片集 + 回归清单.md（复现：`冒烟测试\脚本\regress-baseline-audit-20261103.ps1`） | 全绿 |
| 文档体检 | `doc-governance` 的 `doccheck.ps1` | 0 违规 |
| 代码审查 | 新会话加载 `wx-review` | 无 P0；风险须用户接受 |

用户明确接受“本会话自审”时，必须写明风险；否则审查要在干净会话做。

### ④ 发版收尾

详单看 `references/release.md`。获批发版后的顺序：确认操作员空闲 → 改版本号、commit、tag（仅主包）→ `skills/wx-dev/scripts/deploy.ps1 -Apply` → `git push origin main --follow-tags` → 复查 `[PASS]` → 更新待办和版本详录。

- 待办状态改「已办/待实测」；实机未验的明确标「待实测」。
- 开发计划若读自「未落地」方案，完成后按 `doc-governance` 命名规则改名「已落地」，同步引用，`doccheck` 0 违规后才算收尾。

## 2. 验证红线

详见 `references/verify.md`。只跑改动影响范围内的最小样本；`-Debug` 只在标定时用；没实测就写「未实测」，不猜数。
OCR 判据的实机验收固定在客户区 **1138×708** 一档（2026-12-08 用户定版：只按设计尺寸运行，不再跑多档尺寸）。跑前用 `skills/wx-dev/scripts/wxresize.ps1` 复位到设计尺寸（不带参数即 1138×708）。

## 3. 红线

1. **Read 图只准看、不准量**：新量或重标坐标时，禁止目测、按比例换算或读 Grid 刻度；坐标只能采用脚本输出，脚本量不出就停问用户。
2. 动手前算 token 账；有疑惑立即停问用户。
3. 未实测数值禁止倒推填数。
4. 发布前确认操作员空闲；发布后 `[WARN]/[BLOCK]` 不许派任务。
5. 不手改 `installed_plugins.json`。
6. 结果与已知事实矛盾 → 停手报用户，禁止叠机制自救。
7. **发版必须经用户明确批准**：开发员可以 commit；改 `plugin.json` 版本号、`git tag`、`git push`、`deploy.ps1 -Apply` 都属于发版动作，必须先报计划再执行。未获批准就只改源码与文档，完成检查后停在「待发版」，列清待发内容。
8. **遇到问题要往根处挖**：尽可能从根源上解决问题，避免打补丁式修复——如果改法是「看到什么现象就加一条判据」，说明还没挖到根，先停下来问「这个数据本来该由谁准确提供」。

## 4. 脚本

以下路径均相对项目根；命令也从项目根执行。

| 脚本 | 用途 |
|---|---|
| `skills/wx-dev/scripts/devbom.ps1` | `.ps1` BOM + Parser 双校验；支持单件、目录、全仓和 `-FixBom` |
| `skills/wx-dev/scripts/deploy.ps1` | 对比或发布专家包、AI 技能；默认只对比，加 `-Apply` 才发布 |
| `skills/wx-dev/scripts/wxdoclint.ps1` | 包内文档结构校验（SKILL.md 行数/路由完整性/坐标泄漏） |
| `skills/wx-dev/scripts/` 下 `wxwhitebox` `wxrecrop` `wxresize` `wxautostate` | 标定与诊断工具（2026-11-19 自包内迁入；库引用指向包内源码，仅工作区可用，操作员不调用） |
