# 第三方代码与素材来源

本文件列出 FNF: Micro Engine 使用、内置或引用的全部第三方项目与许可信息，便于审计与致谢。

> 维护方式：改动依赖（`hmm.json`、`source-*` 目录）或新增素材时同步更新本文件。

## 1. 上游基础

| 项目 | 链接 | 许可 | 用途 |
| --- | --- | --- | --- |
| Friday Night Funkin'（V-Slice） | <https://github.com/FunkinCrew/Funkin> | Apache-2.0（代码） | 本项目基线（`0.8.5`），`source/` 由其派生，`LICENSE.md` 保留原声明 |
| Funkin.assets | <https://github.com/FunkinCrew/Funkin.assets> | 专有，禁止再分发 | `assets/` 子模块，游戏内容资源 |
| Funkin.art | <https://github.com/FunkinCrew/Funkin.art> | 专有，禁止再分发 | 原为 `art/` 子模块；原版美术已全部移除，`art/` 下只保留自制图标与本地化字幕 |

## 2. 内置的引擎源码（参与编译，已纳入本仓库）

| 目录 | 来源项目 | 许可 | 用途 |
| --- | --- | --- | --- |
| `source-p/` | [Psych Engine](https://github.com/ShadowMario/FNF-PsychEngine) | Apache-2.0（见 `source-p/LICENSE`） | Psych 模组运行时：Lua API、事件、选项菜单、过场等 |
| `source-codename/`、`source-codename-engine/` | [NovaFlare Engine](https://github.com/NovaFlare-Engine-Concentration/FNF-NovaFlare-Engine) 的 Codename 兼容源码（`source-codename/` 原样，`source-codename-engine/` 为本项目改版）。NovaFlare 的这部分又基于 [Codename Engine](https://github.com/CodenameCrew/CodenameEngine) 上游提交 `2289c833aa4d9a6a7f9f98a49fe994101ab75c16` | Apache-2.0（见 `source-codename/LICENSE`，NovaFlare 的 `novaflare/LICENSE`） | Codename 模组运行时与引擎本体（含 `originfunkin` 配置） |
| `source-cne-libs/` | Codename 兼容层所需的第三方库源码（随 NovaFlare / Codename 生态带入，如 [NovaFlare-Engine-haxelib/hscript-improved](https://github.com/NovaFlare-Engine-haxelib/hscript-improved)） | 各库各自许可 | 见下方「`source-cne-libs/` 各库」 |
| `source-cne-compat/` | 本项目自写 | Apache-2.0 | 覆盖层：让 Codename 源码在 Flixel 6.1.1 上编译运行 |

### `source-cne-libs/` 各库

随 Codename 兼容层一起带入（多数与 Codename Engine / NovaFlare 的 libs 一致），遵循各自原许可（已附带的许可文件如下，其余见各自上游仓库）：

| 目录 | 许可文件 |
| --- | --- |
| `flixel-ui/` | `flixel-ui/LICENSE.md` |
| `hscript-improved/` | `hscript-improved/LICENSE` |
| `spinehaxe/` | `spinehaxe/LICENSE` |
| `crowplexus-lib/`、`crypto/`、`flxanimate-lib/`、`flxsoundfilters/`、`foxlite/`、`funkinvis-lib/`、`haxe-concurrent/`、`hxWebSockets/`、`markdown/`、`modcharts/`、`tink_core/`、`tjson/`、`trandom/` | 见各自上游仓库 |

## 3. 随附资源（不参与编译）

| 目录 | 来源 | 说明 |
| --- | --- | --- |
| `Psych/` | Psych Engine 的游戏资源 | 内含部分原版素材（角色图集、字体等） |
| `CodeName/` | Codename 运行时的随附资源（经 NovaFlare 的 Codename 兼容层带入） | 同上 |

这两个目录随仓库附带，其中的素材版权归原各自作者 / The Funkin' Crew Inc. 所有，公开分发前请自行确认或替换。

## 4. 构建与运行依赖（`hmm.json`）

通过 [hmm](https://github.com/semachines/hmm) 安装，版本与提交以 `hmm.json` 为准：

| 名称 | 类型 | 版本 / 提交 | 仓库 |
| --- | --- | --- | --- |
| away3d | haxelib | 5.0.9 | haxelib 仓库 |
| extension-androidtools | haxelib | 2.2.2 | haxelib 仓库 |
| extension-haptics | haxelib | 1.0.4 | haxelib 仓库 |
| extension-iarcore | haxelib | 1.0.3 | haxelib 仓库 |
| format | haxelib | 3.5.0 | haxelib 仓库 |
| hamcrest | haxelib | 3.0.0 | haxelib 仓库 |
| hxdiscord_rpc | haxelib | 1.3.0 | haxelib 仓库 |
| hxgamemode | haxelib | 1.0.1 | haxelib 仓库 |
| hxp | haxelib | 1.3.0 | haxelib 仓库 |
| hxvlc | haxelib | 2.2.6 | haxelib 仓库 |
| jsonpatch | haxelib | 1.1.0 | haxelib 仓库 |
| jsonpath | haxelib | 1.1.0 | haxelib 仓库 |
| astc-compressor | git | `b7a91b3072` | <https://github.com/KarimAkra/astc-compressor> |
| extension-webviewcore | git | `d13109450d` | <https://github.com/LimeExtensions/extension-webviewcore> |
| FlxPartialSound | git | `2f984e244f` | <https://github.com/FunkinCrew/FlxPartialSound> |
| flixel | git | `f7b94eebf7` | <https://github.com/FunkinCrew/flixel> |
| flixel-addons | git | `187f93b34f` | <https://github.com/FunkinCrew/flixel-addons> |
| flixel-animate | git | `c5e3393c70` | <https://github.com/MaybeMaru/flixel-animate> |
| funkin.vis | git | `02bada154b` | <https://github.com/FunkinCrew/funkVis> |
| grig.audio | git | `6409f3c6d1` | <https://github.com/FunkinCrew/grig.audio> |
| haxeui-core | git | `09f2512564` | <https://github.com/FunkinCrew/haxeui-core> |
| haxeui-flixel | git | `100f2c96be` | <https://github.com/haxeui/haxeui-flixel> |
| hxcpp | git | `450d112e50` | <https://github.com/FunkinCrew/hxcpp> |
| hxcpp-debug-server | git | `7459934666` | <https://github.com/FunkinCrew/hxcpp-debugger> |
| hxjsonast | git | `20e72cc68c` | <https://github.com/nadako/hxjsonast> |
| json2object | git | `59e0467c95` | <https://github.com/FunkinCrew/json2object> |
| lime | git | `826d25199c` | <https://github.com/FunkinCrew/lime> |
| openfl | git | `8853450659` | <https://github.com/FunkinCrew/openfl> |
| polymod | git | `fb123758b9` | <https://github.com/FunkinCrew/polymod> |
| thx.core | git | `2bf2b992e0` | <https://github.com/fponticelli/thx.core> |
| thx.semver | git | `bdb191fe7c` | <https://github.com/fponticelli/thx.semver> |

## 5. 字体与其它素材

- `assets/fonts/` 下各字体遵循各自原许可：`OFL.txt` 为 Quantico 字体的 SIL Open Font License 文本；`Atlas.ttf` 为小米 MiSans（Bold）。
- 其余 `assets/` 内容归 The Funkin' Crew Inc. 所有（见 [Funkin.assets LICENSE](https://github.com/FunkinCrew/Funkin.assets/blob/main/LICENSE.md)）。
- `art/` 下仅保留自制内容：`icons/`（自制图标，由 `iconOG.png` 派生 `ios/`、`android/` 各尺寸）、`subtitles/`（中文本地化字幕）；`touchHereToPlay.png` 为自制文字占位图（原版图已移除，HTML5 构建的 `@:bitmap` 引用仍指向该路径）。

## 6. 本地参考副本（未纳入仓库）

以下目录仅本地对照用，已被 `.gitignore` 排除，不在仓库中：

- `novaflare/`（NovaFlare Engine 的本地副本，Apache-2.0）——`source-codename/` 取自它，`source-codename-engine/` 是它的改版
- `source-nf/`、`source-p073/`（参考引擎源码副本）
- `source-codename/_engine_overrides/`（NovaFlare `source-codename` 里 flixel / hscript / openfl 等覆盖层的本地副本，不参与编译）
