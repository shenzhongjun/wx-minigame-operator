---
name: wx-dev
description: wx-minigame-operator 项目的开发执行技能。修 bug、改包内脚本或技能源码、实现待办、发版时使用。触发词：改代码、修一下、开发、发版、发布新版本、实现待办。
---

# 开发执行速查

> v0.2（2026-11-07）：轻量版。规则唯一真相在项目根 `README.md` 与包外主档；详细发版步骤、验证策略、写码坑分别看 `references/`。

## 0. 开局自检

1. 项目根存在：`C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator`。
2. 三个入口存在：`开发文档/待办/待办清单.md`、`packages/wx-minigame-operator/`、`tools/deploy.ps1`。
3. 疑似操作员正在跑任务 → 发版前停下问用户；改码不受影响。
4. 要写或动任何 .md 文档 → 先过一遍根 README 的「省钱五条」：一个事实一个家、只有入口能放链接、一篇一个答案、迁移即删除、删前确认 git 已提交。

## 1. 四步流水线

### ① 领任务

从 `开发文档/待办/待办清单.md` 领条目，先向用户复述“做什么、怎么验收”。查背景只读相关节：主档相关段落、`测试图片集/回归清单.md`、必要时 `开发文档/接口规范/`。

### ② 改码

- 只改 `packages/<包名>/` 和 `skills/<技能名>/` 源码；部署目录只写不改。
- 公共库改动按影响面回归；`_wxcore` 函数改动同步核对薄壳。
- 写码坑看 `references/coding-pitfalls.md`；固化规范看 `references/coding-rules.md`。
- `.ps1` 落盘即跑 `scripts/devbom.ps1 -Path <文件>`；一批改完跑全仓。
- 涉钱/账号安全逻辑，先问用户再动。

### ③ 三道闸

| 闸 | 工具 | 标准 |
|---|---|---|
| 离线回归 | 回归图片集 + 回归清单.md（复现：`冒烟测试\脚本\regress-baseline-audit-20261103.ps1`） | 全绿 |
| 文档体检 | `doc-governance` 的 `doccheck.ps1` | 0 违规 |
| 代码审查 | 新会话加载 `wx-review` | 无 P0；风险须用户接受 |

用户明确接受“本会话自审”时，必须写明风险；否则审查要在干净会话做。

### ④ 发版收尾

详单看 `references/release.md`。核心顺序：操作员空闲 → 版本/commit/tag（仅主包）→ `tools/deploy.ps1 -Apply` → 复查 `[PASS]` → 更新待办和版本详录。

- 待办状态改「已办/待实测」；实机未验的明确标「待实测」。
- 开发计划若读自「未落地」方案，完成后按 README §四/§五 改名「已落地」，同步引用，`doccheck` 0 违规后才算收尾。

## 2. 验证红线

详见 `references/verify.md`。只跑改动影响范围内的最小样本；`-Debug` 只在标定时用；没实测就写「未实测」，不猜数。

## 3. 红线

1. 动手前算 token 账；有疑惑立即停问用户。
2. 未实测数值禁止倒推填数。
3. 发布前确认操作员空闲；发布后 `[WARN]/[BLOCK]` 不许派任务。
4. 不手改 `installed_plugins.json`。
5. 结果与已知事实矛盾 → 停手报用户，禁止叠机制自救。

## 4. 脚本

| 脚本 | 用途 |
|---|---|
| `scripts/devbom.ps1` | `.ps1` BOM + Parser 双校验；支持单件、目录、全仓和 `-FixBom` |
