# Doc Governor（已退役归档）

> **已被取代**：2026-11-06 用户裁决，agent 定义并入技能 `doc-governance`（源码 `skills/doc-governance/`，安装于 `~\.workbuddy\skills\doc-governance\`），本专家包退役归档，marketplace 部署已撤下。理由：agent md 与 SKILL.md 内容九成重复，纯技能形态足够，默认 AI 加载即可。

# Doc Governor

[TODO: 一句话描述]

## 类型

Agent 型（单个 AI 专家）

## 功能

[TODO: 详细功能说明]

## 使用示例

- [TODO: 示例提示词1]
- [TODO: 示例提示词2]
- [TODO: 示例提示词3]

## 头像

头像已自动生成在 `avatars/` 目录下。如需替换为自定义头像，要求：
- 格式：PNG（推荐）或 JPG
- 尺寸：512×512 px
- 大小：单张不超过 500KB

## 安装

将专家包目录放到专家目录下：

```
C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins/doc-governor/
```

然后运行注册命令使其可见：

```bash
python3 scripts/register_expert.py <expert-dir>
```

## 打包分享

```bash
zip -r doc-governor.zip doc-governor/
```
