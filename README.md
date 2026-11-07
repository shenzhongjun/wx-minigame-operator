# wx-minigame-operator 项目启动卡

> 本文件是项目根唯一入口，也是普通会话唯一必读文档。这里只放当前有效规则和指针；历史过程看 `开发文档/历史/开发历史-wx-minigame-operator.md`、版本详录与归档。
> 项目根：`C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator`；项目内路径一律相对项目根书写。
> 当前主包：**v1.1.31**；最新当前状态以主档 §1.3/§3、版本事实以 `开发文档/历史/版本详录.md` 为准。

## 0. 一页入口

| 要做什么 | 去哪 |
|---|---|
| 了解项目、查当前状态 | `开发文档/开发文档-wx-minigame-operator.md` §1、§8 |
| 查历史、里程碑、ADR、事故史 | `开发文档/历史/开发历史-wx-minigame-operator.md` |
| 领开发任务 | `开发文档/待办/待办清单.md`（唯一活跃入口） |
| 新建/改名/归档文档 | 加载 `doc-governance` 技能 |
| 改代码、发版 | 加载 `wx-dev` 技能 |
| 发版前审查 | 新会话加载 `wx-review` 技能 |
| 看这次改动的图片回归 | `测试图片集/回归清单.md` |
| 看发版步骤 | `skills/wx-dev/references/release.md` |
| 发布到本机运行目录 | `tools/deploy.ps1` |

> `开发文档/交接/`、`开发文档/实机留痕/`、`开发文档/代码审查/` 是事件记录，**默认不读**。要某一天的记录，先按关键词检索或派子代理去读，只把结论拿回来。

## 1. 目录速查

```text
开发文档/        包外开发档案（当前主档、历史、方案、规范、审查、留痕、交接）
packages/        专家包源码（唯一真相）
skills/          默认 AI 技能源码（doc-governance / wx-dev / wx-review）
tools/deploy.ps1 发布脚本
归档/            已完成、不再修改的一次性产物
冒烟测试/        一次性测试与标定脚本
测试图片集/      运行截图（5天）+ 回归图片（永久）+ 回归清单
backup/          历史备份
```

## 2. 归属速查

| 内容 | 归属 |
|---|---|
| 当前架构结论、质量红线、项目状态 | 主档 |
| 历史、里程碑、ADR、事故史 | `开发文档/历史/开发历史-wx-minigame-operator.md` |
| 动手前的方案与取舍 | `开发文档/方案设计/` |
| 模块契约与固化规范 | `开发文档/接口规范/` |
| 发版事实与验证记录 | `开发文档/历史/版本详录.md` |
| 真机实测流水 | `开发文档/实机留痕/` |
| 会话结束状态快照 | `开发文档/交接/` |
| 活跃开发待办 | `开发文档/待办/待办清单.md` |
| 机器实际执行规则 | 包内 `SKILL.md` / references / 脚本头注 |
| 已完成的一次性文档 | `归档/` |

判据只有一句：**这份文件里还有没有一句话，现在还在指导行为？** 有 → 不进归档；没有 → 归档，只迁位置，不改内容。

## 3. 权威顺序

1. 包内档案——机器现在怎么跑。
2. 主档——为什么这么设计、当前结论是什么。
3. 接口规范/方案——当时的设计意图；实现以代码为准。
4. 留痕/交接——历史快照，只作史料。
5. 归档——只读历史。

## 4. 命名规则

- 活文档不带日期，固定名字、就地更新；事件记录带 `YYYY-MM-DD`，写完冻结。
- 事件记录：`<类型>-<主题>-<YYYY-MM-DD>.md`；前缀白名单：`工作交接文档-`、`留痕-`、`代码审查-`、`方案-`、`接口契约-`。
- 新建方案： `方案-<主题>-未落地-<YYYY-MM-DD>.md`；落地后原地改为 `方案-<主题>-已落地-<YYYY-MM-DD>.md`，保留原日期、正文不动。
- 存量文档不改名；移动/改名必须先扫引用，改完同步全部引用。
- “已落地”不等于归档；方案落地后在原目录冻结。

## 5. 文档操作

先加载 `doc-governance` 技能，再按场景执行：

```powershell
# 新建（默认预览，确认后加 -Create）
powershell -NoProfile -ExecutionPolicy Bypass -File skills/doc-governance/scripts/docnew.ps1 -Type 留痕 -Topic "主题" -Source 操作员

# 改名/移动前先扫引用
powershell -NoProfile -ExecutionPolicy Bypass -File skills/doc-governance/scripts/docrefs.ps1 -Pattern "旧文件名"

# 全仓体检；0 违规才算完成
powershell -NoProfile -ExecutionPolicy Bypass -File skills/doc-governance/scripts/doccheck.ps1
```

## 6. 源码与发布

- 唯一源码：`packages/`（专家包）和 `skills/`（默认技能）；运行目录只是发布产物，**只写不改**。
- 看差异：`tools/deploy.ps1`；发布：`tools/deploy.ps1 -Apply`；只发指定包：加 `-Package <名字>`。
- 发布后立刻复查，应显示 `[PASS] 全部一致`；`[WARN]/[BLOCK]` 不许派任务。
- 不手改 `installed_plugins.json`；运行时数据一律写包外。
- 改主包发版时，版本号、commit、tag、版本详录同步；技能无版本号，按发布记录溯源。

## 7. 图片规则

1. 测试图片一律中文命名：`场景-内容-日期.png`。
2. `运行截图/` 只保留最近 5 天。
3. `回归图片/` 只增不改，永久保留；改代码后按 `回归清单.md` 离线回归。

## 8. 执行红线

- 写文档、改名、归档前必须加载 `doc-governance`；改代码、发版前必须加载 `wx-dev`。
- 包内不引用包外，包外只单向指针包内。
- `.md` 用 UTF-8 无 BOM；`.ps1` 修改后跑 `wx-dev/scripts/devbom.ps1`。
- 会话默认禁止脚本，统一用 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File <绝对路径>`。
- 拿不准归属、规则冲突、结果与已知事实矛盾时，停下问用户，不猜。
