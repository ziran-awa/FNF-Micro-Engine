# FNF: Micro Engine

一个基于 [Friday Night Funkin'（V-Slice）](https://github.com/FunkinCrew/Funkin) 的中文强化版引擎。

原版怎么玩，它还是怎么玩。我们在上面加了不少东西：全中文界面、能直接吃 Psych / Codename / V-Slice 模组的兼容层、可以单独拆出去的内容包、谱面编辑器、在线模组浏览器、能自己摆位置的触屏按键，还有局域网联机。

- 当前版本：**0.2.1+**（基于 V-Slice `0.8.5`，中文版 `1.1.0`）
- 代码仓库：<https://github.com/ziran-awa/FNF-Micro-Engine>
- 发布页：<https://github.com/ziran-awa/FNF-Micro-Engine/releases>

> 开始之前先提一句：**官方美术、音频这些素材是不让公开再分发的**，细节在下面的[许可与声明](#许可与声明)。

## 里面有什么

- **中文界面**：菜单、设置、提示、报错都做了汉化（`data/lang/{zh,en}.json`），中文字体也一并带了，不用自己折腾。
- **一个管理器，五种模组**：Psych 的 `pack.json`、Codename 模组、V-Slice 的 `_polymod_meta.json`、AssetsMod 的 `assetsmod.json`，还有我们自己的 BaseGame `basegame.json`——放进 `mods/` 就能被认出来。
- **Psych 兼容**：内置 Psych Engine 的源码运行时（`source-p/`），Lua API、自定义事件、模组资源路径规则这些都能用。
- **Codename 兼容**：运行时源码来自 [NovaFlare Engine](https://github.com/NovaFlare-Engine-Concentration/FNF-NovaFlare-Engine) 的 Codename 兼容层（再往上才是 [Codename Engine](https://github.com/CodenameCrew/CodenameEngine) 上游），Codename 模组的 HScript 脚本能跑。
- **内容包分层**：周、歌、角色、舞台、过场视频全收进 `mods/basegame/`，引擎和内容分开——把包拿掉，游戏照样开到主菜单，只是没歌玩。
- **谱面编辑器**：调试菜单里带着 Chart Editor，Psych 格式的谱面和事件读写都行。
- **模组浏览器**：在游戏里就能浏览、筛选、下载在线模组。
- **局域网联机**：房主说了算的 LAN 联机——选歌、一起暂停、计时、比分都同步。
- **个性化**：标题页的 logo、主菜单背景都能换。
- **触屏和移动端**：触屏按键布局可以自己调，键帽上的字用 MiSans。
- **界面动效**：标题页和主菜单之间 logo 会飞过去接着用；FlatUI 的页面统一背景，切换时有滑入、飞出。
- **性能**：歌曲 JSON 异步读、音符池按皮肤复用、资源有缓存。

## 上手

### 直接玩

去 [Releases](https://github.com/ziran-awa/FNF-Micro-Engine/releases) 下发布包，解压就能用。如果里面有 `basegame.zip`，把它解压到游戏目录的 `mods/` 下（会得到 `mods/basegame/`）。

没装 `basegame` 也能启动到主菜单，只是没有歌可玩。内容包自己留着用就好，别再发出去。

### 从源码自己构建

完整的准备工作和步骤在 [`docs/COMPILING.md`](docs/COMPILING.md)，最短路径大概是这样：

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

只想查一下类型、不产出文件的话：

```bash
haxe --no-output export/release/windows/haxe/release.hxml
```

> 别用 GitHub 的「Download ZIP」下源码——子模块和依赖不会跟着下来，基本必炸。

## 仓库里都有啥

- `source/` —— 引擎本体，V-Slice 分支的改动基本都在这儿；`source/funkin/` 是核心：State、模组系统、UI、输入、音频、存档。
- `source-p/` —— Psych Engine 运行时源码。
- `source-codename/`、`source-codename-engine/` —— NovaFlare 的 Codename 运行时源码（一份原样，一份是本项目的改版）。
- `source-cne-compat/`、`source-cne-libs/` —— 兼容覆盖层和配套库。
- `Psych/`、`CodeName/` —— 上面两个运行时附带的资源。
- `assets/` —— 官方 V-Slice 子模块，内容资源都在里面（记得别往外发）。
- `art/` —— 自己画的图标和中文字幕。
- `docs/` —— 各种文档；`example_mods/` —— 各格式的模组示例。

## 文档

- 编译：[Windows](docs/COMPILING.md) · [macOS](docs/COMPILING_MAC.md) · [移动端](docs/COMPILING_MOBILE.md)
- 模组：[安装模组](docs/INSTALLING_MODS.md) · [模组制作](docs/MOD_BUILDING_GUIDE.md) · [MicroMod 指南](MICROMOD_GUIDE.md)
- 格式：[BaseGame 内容包](docs/BASE_GAME_PACK.md) · [AssetsMod](docs/ASSETS_MOD.md)
- 脚本：[Psych Lua 兼容接口](docs/PSYCH_LUA_API.md) · [Lua API 参考](LUA_API_REFERENCE.md)
- 界面：[转场与 FlatUI](docs/UI_TRANSITION.md)
- 其它：[常见问题](docs/TROUBLESHOOTING.md) · [代码结构说明](docs/CODE_WIKI.md) · [第三方来源](CREDITS.md)

## 许可与声明

- **代码**：Apache License 2.0，见 [LICENSE.md](LICENSE.md)。原版 Funkin 的版权和商标声明也保留在里面，转发或改的时候请顺手留着。
- **官方素材不能公开再分发**：`assets/` 来自 FunkinCrew 的官方仓库，[它的 LICENSE](https://github.com/FunkinCrew/Funkin.assets/blob/main/LICENSE.md) 写得很清楚——美术、音频、音效、音乐这些都是专有内容，**只有版权方本人能公开分发，免费也不行**。
  - 所以这个仓库只通过 submodule 指过去，没有把东西拷进来；
  - 也别把这些资源打包上传或挂进公开的 Release（`basegame.zip` 这类内容包同样不行）；
  - `art/` 原来也是官方美术子模块，现在已经删干净，只留了自制的图标和字幕。
- **`Psych/`、`CodeName/`**：这两个资源目录跟着仓库一起放了，里面也有一部分原版素材（角色图集、字体等），要公开之前最好自己过一眼，该换的换掉。
- **第三方代码**：Psych Engine、NovaFlare、Codename Engine 和各个 haxelib 库都按各自的许可来，清单和链接都列在 [CREDITS.md](CREDITS.md)。
- 「Friday Night Funkin'」这个名字和 logo 是 The Funkin' Crew Inc. 的商标。本项目是非官方分支，和他们没有关系。

## 致谢

谢谢 Funkin' Crew 做的 [Friday Night Funkin'](https://github.com/FunkinCrew/Funkin)，谢谢 [Shadow Mario](https://github.com/ShadowMario) 的 [Psych Engine](https://github.com/ShadowMario/FNF-PsychEngine)，谢谢 [NovaFlare Engine](https://github.com/NovaFlare-Engine-Concentration/FNF-NovaFlare-Engine) 和 [Codename Engine](https://github.com/CodenameCrew/CodenameEngine) 社区，还有所有 haxelib 和开源库的作者。完整清单在 [CREDITS.md](CREDITS.md)。
