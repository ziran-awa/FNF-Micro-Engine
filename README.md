# FNF: Micro Engine

基于 [Friday Night Funkin'（V-Slice 架构）](https://github.com/FunkinCrew/Funkin) 的中文强化版引擎。

在保留 V-Slice 原版游玩逻辑的前提下，补齐了完整中文本地化、Psych Engine / Codename Engine 模组兼容、可拆分的内容包、内置谱面编辑器、在线模组浏览器、自定义触屏按键与局域网联机等能力。

- **当前版本**：`0.2.1+`（基线 V-Slice `0.8.5`，中文版 `1.1.0`）
- **仓库**：<https://github.com/ziran-awa/FNF-Micro-Engine>
- **发布页**：<https://github.com/ziran-awa/FNF-Micro-Engine/releases>

> ⚠️ 官方美术、音频等素材不允许公开再分发，详见[许可与声明](#许可与声明)。

## 特性

| 模块 | 说明 |
| --- | --- |
| 中文界面 | 菜单、设置、提示、报错全量中文化（`data/lang/{zh,en}.json`），内嵌中文字体 |
| 多模组格式 | 一个模组管理器同时支持五种格式：Psych（`pack.json`）、Codename、V-Slice（`_polymod_meta.json`）、AssetsMod（`assetsmod.json`）、BaseGame（`basegame.json`） |
| Psych 兼容 | 内置 Psych Engine 源码运行时，支持 Psych Lua API、自定义事件、模组资源路径规则等 |
| Codename 兼容 | 内置 Codename Engine 源码与配套库，支持 Codename 模组的 HScript 脚本 |
| 内容包分层 | 周、曲目、角色、舞台、过场视频全部收进 `mods/basegame/`，引擎与内容解耦 |
| 谱面编辑器 | 调试菜单内置 Chart Editor，可读写 Psych 格式谱面与事件 |
| 模组浏览器 | 游戏内浏览、筛选、下载在线模组 |
| 局域网联机 | 房主权威的 LAN 联机：选曲、同步暂停、计时与比分 |
| 个性化 | 自定义标题页 logo、主菜单背景 |
| 触屏与移动端 | 可自定义布局的触屏按键，键帽字体使用 MiSans |
| 界面动效 | 标题页 ↔ 主菜单 logo 飞行转场；FlatUI 页面统一背景、滑入与飞出动画 |
| 性能 | 歌曲 JSON 异步读取、音符池按皮肤复用、资源缓存 |

## 快速开始

### 直接游玩

1. 前往 [Releases](https://github.com/ziran-awa/FNF-Micro-Engine/releases) 下载已发布的文件并解压。
2. 若有 `basegame.zip`，解压到游戏目录的 `mods/` 下（得到 `mods/basegame/`）。

缺少 `basegame` 内容包时，游戏仍能启动到主菜单，只是没有可玩的歌曲。内容包仅限个人使用，请勿再分发。

### 从源码构建

环境要求与详细步骤见 [`docs/COMPILING.md`](docs/COMPILING.md)。最短路径：

```bash
git clone https://github.com/ziran-awa/FNF-Micro-Engine.git
cd FNF-Micro-Engine
git submodule update --init --recursive
haxelib --global install hmm
haxelib --global run hmm setup
hmm install
haxelib run lime setup
lime test windows
```

只做类型检查（不产出可执行文件）：

```bash
haxe --no-output export/release/windows/haxe/release.hxml
```

> 不要用 GitHub 的「Download ZIP」下载源码，子模块与依赖不会一起下载。

## 目录结构

| 路径 | 内容 |
| --- | --- |
| `source/` | 引擎本体，V-Slice 分支的主要改动都在这里 |
| `source/funkin/` | 游戏核心：State、模组系统、UI、输入、音频、存档 |
| `source-p/` | 内置的 Psych Engine 运行时源码 |
| `source-codename/`、`source-codename-engine/` | 内置的 Codename Engine 源码 |
| `source-cne-compat/`、`source-cne-libs/` | Codename 兼容层与配套库 |
| `Psych/`、`CodeName/` | 上述运行时的随附资源 |
| `assets/` | 官方 V-Slice 子模块（内容资源，禁止再分发） |
| `art/` | 自制图标（`icons/`）与本地化字幕（`subtitles/`）；原版 Funkin 美术已移除 |
| `docs/` | 开发与使用文档 |
| `example_mods/` | 各种模组格式的示例 |

## 文档

- [编译指南](docs/COMPILING.md)（Windows）· [macOS](docs/COMPILING_MAC.md) · [移动端](docs/COMPILING_MOBILE.md)
- [安装模组](docs/INSTALLING_MODS.md) · [模组制作](docs/MOD_BUILDING_GUIDE.md) · [MicroMod 指南](MICROMOD_GUIDE.md)
- [BaseGame 内容包](docs/BASE_GAME_PACK.md) · [AssetsMod 格式](docs/ASSETS_MOD.md)
- [Psych Lua 兼容接口](docs/PSYCH_LUA_API.md) · [Lua API 参考](LUA_API_REFERENCE.md)
- [界面转场与 FlatUI](docs/UI_TRANSITION.md)
- [常见问题 / 疑难排查](docs/TROUBLESHOOTING.md)
- [代码结构说明](docs/CODE_WIKI.md)
- [第三方代码与素材来源](CREDITS.md)

## 许可与声明

- **代码**：本项目代码遵循 [Apache License 2.0](LICENSE.md)。原版 `Friday Night Funkin'` 的版权与商标声明在 `LICENSE.md` 中一并保留，使用或分发时请保留这些声明。
- **官方素材（禁止再分发）**：`assets/` 子模块来自 FunkinCrew 官方仓库，[Funkin.assets 的 LICENSE](https://github.com/FunkinCrew/Funkin.assets/blob/main/LICENSE.md) 明确写明其内容为专有版权素材（art, visual assets, audio assets, sound effects, music 等），**除版权方外任何人不得公开分发（无论免费或收费）**。
  - 本仓库通过 git submodule 引用，而不是把资源复制进本仓库；
  - 不要把包含这些资源的文件打包上传或放进公开 Release（包括 `basegame.zip` 这类内容包）；
  - `art/` 原本也是官方美术子模块，原版美术已全部移除，只保留自制图标与中文本地化字幕。
- **内置兼容资源**：`Psych/`、`CodeName/` 随仓库附带，其中也包含部分原版素材（角色图集、字体等），公开分发前请自行确认或替换。
- **第三方代码**：Psych Engine、Codename Engine、haxelib 依赖等各自遵循其原许可，完整清单与链接见 [`CREDITS.md`](CREDITS.md)。
- 「Friday Night Funkin'」及其 logo 是 The Funkin' Crew Inc. 的商标。本项目为非官方分支，与 The Funkin' Crew Inc. 无关联。

## 致谢

感谢 Funkin' Crew 的 [Friday Night Funkin'](https://github.com/FunkinCrew/Funkin)、[Shadow Mario](https://github.com/ShadowMario) 的 [Psych Engine](https://github.com/ShadowMario/FNF-PsychEngine)、[Codename Engine](https://github.com/FNF-CNE-Devs/CodenameEngine) 社区，以及所有 haxelib 与开源库作者。完整清单见 [`CREDITS.md`](CREDITS.md)。
