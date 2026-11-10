# 发版详单（wx-dev 第④步展开）

> 前提：三道闸全过、操作员空闲、用户点头。发版规则唯一真相在 `skills/wx-dev/`（本文件 + `coding-rules.md` + `SKILL.md` ④），项目根 README 只做导航。

## 1. 发版前最后确认

- `git status` 干净——该提交的都提交了，别带着半截改动发版。
- `devbom.ps1` 全仓 0 违规（BOM + 语法，wx-dev 技能自带）。
- 发版清单逐项标注覆盖类型：`离线` / `实机`（条款见 `verify.md` §5）；「未实机验证」项须用户知情裁决，不得自行放行。
- 操作员没在跑任务：发布会替换脚本文件，正在跑的流程会读到半个文件。

## 2. 版本与提交

1. bump `packages/wx-minigame-operator/.codebuddy-plugin/plugin.json` 的 `version`（下一版号 = 当前 git tag +1）。
2. commit：信息里写「对应专家包版本 vX.Y.Z」+ 本次改了什么（沿仓里既有提交风格）。
3. `git tag vX.Y.Z`，与 plugin.json 同号。发版提交、bump、tag 一次做完，不留「回头补」的口子。

## 3. 发布

以下命令均从项目根目录执行。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File skills\wx-dev\scripts\deploy.ps1 -Apply
```

- 期望输出：货架与已安装副本两行 `[OK]` + 逐文件哈希自检通过。
- 只发指定包：命令加 `-Package <名字>`，专家包与技能两类都生效。
- `-Apply` 会同时写「货架」（marketplace）和「已安装副本」（cache 的 installPath，台账只读不改），发布即生效。
- `-Apply` 镜像前有路径守卫：目标必须在插件缓存根下、不能是链接、不能与源码或货架重合；版本不齐只记 `[INFO]`。被 `[BLOCK]` 拦下别硬推，先报用户。

## 4. 发布后复查

- 再跑一遍 `skills\wx-dev\scripts\deploy.ps1`（不带参数），应显示 `[PASS] 全部一致`。
- 出现 `[WARN]`/`[BLOCK]` → 重跑 `-Apply`；还不行就停下报用户，不要派任务。
- 提醒用户：**当前会话已加载的组件不会变**，要新会话（重启客户端最稳）才读到新版。

## 5. 技能类发布（skills/ 目录）

- 技能没有版本号，同样走 `deploy.ps1 -Apply`，溯源看部署目录的 `.deployed.json`（记 commit 与内容哈希）。
- 改完 `skills/<名>/` 必须整目录发布才生效——只改源码不发布，下次会话加载的还是旧的。

## 口径备注（防误读）

- 版本号**没有安装语义**：客户端日常不因版本变化重装，只看目录里实际是什么文件。真实版本看 `plugin.json` 与 `.deployed.json`。
- 远端推送（`git push` + tag）是否执行，听用户指令，不自行推。
