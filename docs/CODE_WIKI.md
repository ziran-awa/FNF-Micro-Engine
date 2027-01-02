# FNF:Micro Engine — Code Wiki

> 基于 Friday Night Funkin'（HaxeFlixel）官方引擎的中文化扩展版。
> 本文档描述仓库的整体架构、模块职责、关键类与函数、依赖关系以及构建运行方式。

---

## 1. 项目概览

| 项 | 值 | 定义位置 |
|---|---|---|
| 项目名称 | `FNF:Micro Engine` | [project.hxp](../project.hxp) `TITLE` |
| 游戏版本 | `0.8.5`（对齐 FNF 官方 V-Slice 分支） | `project.hxp` `VERSION` |
| 中文化版本 | `1.1.0` | `project.hxp` `CN_VERSION` |
| 引擎版本 | `0.1.0` | `project.hxp` `ENGINE_VERSION` |
| 包名 / 可执行文件 | `micro.engine.fnf` / `Funkin.exe` | `project.hxp` |
| 语言 / 框架 | Haxe 4.3.x + HaxeFlixel（Lime/OpenFL 后端） | — |
| 主源码目录 | `source/`；另编译 Codename 与 Psych 兼容源码 | `project.hxp` |
| 主要魔改方向 | ① 中文本地化与中文字体 ② Psych Engine 模组兼容层（Lua） ③ HaxeUI 设置/模组管理界面 ④ 界面精简 | — |

**重要约定**：`source-p/` 是 Psych Engine 源码，并由 `project.hxp` 加入编译路径以提供模组兼容功能。`source-p073/`、`source-nf/` 和 `source-originFunkin/` 是被 `.gitignore` 排除的本地参考副本，不参与编译。

---

## 2. 技术栈与依赖

依赖声明在 [hmm.json](../hmm.json)（hmm = Haxe Module Manager），由 [project.hxp](../project.hxp) 在构建时启用。

### 2.1 引擎层

| 库 | 用途 |
|---|---|
| `lime` / `openfl` | 底层窗口/渲染/音频后端（定制 fork） |
| `flixel` / `flixel-addons` | 游戏引擎（FlxState / FlxSprite / 补间 / 输入） |
| `hxcpp`（定制 fork） | C++ 目标编译与 GC（Main 中针对 Psych Lua 调优了 GC 参数） |
| `hxp` | `.hxp` 项目构建脚本支持 |

### 2.2 功能库

| 库 | 用途 |
|---|---|
| `polymod` | 模组加载框架（HScript/Lua 脚本类、资源覆盖） |
| `linc_luajit` + `hscript` | Psych Engine Lua 谱面脚本 + Lua 中内嵌的 HScript |
| `haxeui-core` / `haxeui-flixel` | HaxeUI（中文版的设置、模组管理、模组下载页面） |
| `json2object` / `hxjsonast` / `jsonpatch` / `jsonpath` | JSON 数据类生成与查询（存档/谱面/注册表） |
| `thx.core` / `thx.semver` | 通用工具 / 版本号比较 |
| `flixel-animate` | 沿用 Flash Atlas 动画（角色/Sprite Atlas 渲染） |
| `funkin.vis` / `grig.audio` / `FlxPartialSound` | 音频可视化 / 音频数据 / 部分音频播放 |
| `hxvlc` | 视频播放（开场视频、过场） |
| `hxdiscord_rpc` | Discord Rich Presence |
| `extension-androidtools` / `extension-haptics` / `extension-iapcore` / `extension-iarcore` / `extension-webviewcore` | 移动端扩展（Android 工具、震动、内购、评价、WebView） |
| `hxgamemode` | Linux Feral GameMode |
| `astc-compressor` | 移动端 ASTC 纹理压缩 |

### 2.3 编译宏开关（FEATURE_*）

`project.hxp` 定义了约 40 个 `FEATURE_*` / `NO_FEATURE_*` 开关，控制功能裁剪，例如：
`FEATURE_CHART_EDITOR`（谱面编辑器）、`FEATURE_DEBUG_FUNCTIONS`、`FEATURE_DISCORD_RPC`、`FEATURE_POLYMOD_MODS`、`FEATURE_HAXEUI`、`FEATURE_TOUCH_CONTROLS`（移动端触控）等。源码中大量 `#if FEATURE_X` 条件编译以此为基础。

---

## 3. 目录结构

```
funkin/
├── project.hxp              # Lime 构建脚本：元数据、资源库、宏开关、平台配置
├── hmm.json                 # Haxe 依赖锁定
├── source/                  # ★ 主源码
│   ├── Main.hx              # 入口：CrashHandler → FlxGame → InitState
│   ├── Prebuild.hx          # 构建前钩子（生成资源清单等）
│   ├── Postbuild.hx         # 构建后钩子（打包复制等）
│   └── funkin/              # 游戏主包
│       ├── InitState.hx     # 启动状态机（ Preferences/输入/脚本初始化 ）
│       ├── Constants.hx     # 全局常量（默认难度/角色/BPM 等）
│       ├── Paths.hx         # 资源路径解析（含 mod 覆盖优先级）
│       ├── Assets.hx        # 资源缓存
│       ├── Conductor.hx     # 音乐节拍指挥器（BPM/step/beat 计算）
│       ├── Preferences.hx   # 用户偏好（读写 Save）
│       ├── PlayerSettings.hx# 玩家输入方案（键盘/手柄/触控绑定）
│       ├── Highscore.hx     # 分数读写
│       ├── api/             # Discord、Mobile 等 API 封装
│       ├── audio/           # FunkinSound、FunkinSoundTray 等
│       ├── data/            # ★ 数据驱动层（各类 Registry + 数据结构）
│       ├── effects/         # IntervalShake 等特效
│       ├── graphics/        # FunkinSprite、FunkinCamera、shader 集合
│       ├── group/           # 扩展 Group
│       ├── input/           # Controls、Cursor、TouchUtil 等输入抽象
│       ├── mobile/          # 移动端触控 IMGUI 等
│       ├── modding/         # ★ Polymod + 脚本事件 + Psych 兼容层
│       ├── play/            # ★ 玩法层（PlayState、音符、舞台、角色、评分）
│       ├── save/            # ★ 存档系统（Save + 迁移）
│       ├── ui/              # ★ 界面层（全部菜单状态与基础框架类）
│       └── util/            # 工具（Log、MathUtil、SortUtil、HapticUtil 等）
├── source-p/                # Psych Engine 源码（参与编译，提供兼容功能）
├── source-codename-engine/  # NovaFlare 的 Codename 运行时源码（参与编译，本项目改版）
├── source-cne-libs/         # Codename 编译依赖（参与编译）
├── assets/                  # 游戏资源（preload/shared/week1..weekend1/songs…）
├── mods/                    # 运行时模组目录（Polymod 扫描根）
├── example_mods/            # 示例模组（introMod / luaApiTest / testing123）
├── docs/                    # 官方文档（COMPILING.md 等）
├── export/                  # 构建产物（debug/release）
├── art/                     # 自制图标（icons/）与本地化字幕（subtitles/）
└── tools/ scripts/          # 构建脚本与打包工具
```

---

## 4. 启动流程

```mermaid
flowchart TD
    A[Main.main<br/>source/Main.hx] --> B[CrashHandler 初始化<br/>Android/iOS setCwd]
    B --> C[FunkinPreloader<br/>分块启动序列]
    C --> C1[加载存档 Save.load]
    C1 --> C2[PolymodHandler 扫描/加载模组<br/>+ PsychModHandler 扫描 Psych mod]
    C2 --> C3[初始化脚本类<br/>Registry 缓存 / ModuleHandler]
    C3 --> D[Main.setupGame<br/>FlxGame + FunkinCamera + FullScreenScaleMode]
    D --> E[InitState.create]
    E --> F[Preferences / PlayerSettings<br/>Psych Lua 全局脚本 / Module 回调]
    F --> G{startGame 宏开关}
    G -->|-DSONG| H[直接进入 PlayState]
    G -->|-DFREEPLAY| I[直接进入 FreeplayState]
    G -->|默认| J[TitleState → MainMenuState]
```

要点：

- **Main.hx**（[source/Main.hx](../source/Main.hx)）
  - `main()`：最先初始化 `CrashHandler`（保证任何崩溃都被捕获）；移动端切换工作目录到外部存储。
  - `new()`：cpp 目标下调优 hxcpp GC（`setMinimumFreeSpace(192MB)`、`setTargetFreeSpacePercentage(400)`），避免 Psych Lua 高分配导致游戏中卡顿；替换 `haxe.Log.trace` 为 ANSI 彩色输出。
  - `setupGame()`：初始化 HaxeUI（注册 `VcrCnFont` 中文字体、`FlatUI.initStyles()` 全局中文样式）、创建 `FunkinCamera` 作为默认相机、构造 `FlxGame`（initialState = `funkin.InitState`）、设置 `FullScreenScaleMode`。
- **FunkinPreloader**（[source/funkin/ui/transition/preload/FunkinPreloader.hx](source/funkin/ui/transition/preload/FunkinPreloader.hx)）：把重量级启动工作（存档、模组、数据解析、脚本初始化）放入预加载器分块执行，VFD 加载屏显示真实进度。
- **InitState**（[source/funkin/InitState.hx](source/funkin/InitState.hx)）
  - `create()`：加载 `Preferences`、`PlayerSettings`，执行 Psych Lua 全局脚本与 Module 回调，然后 `startGame()`。
  - `startGame()`：根据编译宏 `-DSONG` / `-DLEVEL` / `-DFREEPLAY` 决定跳过菜单直接进入对应状态，否则进入标题流程（`TitleState` → `MainMenuState`）。

---

## 5. 核心架构

### 5.1 状态基类体系

| 类 | 职责 |
|---|---|
| `MusicBeatState`（[source/funkin/ui/MusicBeatState.hx](source/funkin/ui/MusicBeatState.hx)） | 所有主状态的基类。实现 `IEventHandler`；每帧派发 `UPDATE` 脚本事件；把 `Conductor` 的 beat/step 回调接到 `beatHit()`/`stepHit()`；支持 `ModuleHandler.callEvent()`。 |
| `MusicBeatSubState`（[source/funkin/ui/MusicBeatSubState.hx](source/funkin/ui/MusicBeatSubState.hx) | SubState 版本，同样接 Conductor 节拍与模块事件（PlayState 以 substate 打开时仍能驱动菜单 bump 等）。 |
| `ScriptedMusicBeatState/SubState` | 供模组脚本继承的开放基类。 |
| `UIStateMachine`（[source/funkin/ui/UIStateMachine.hx](source/funkin/ui/UIStateMachine.hx) | 轻量 UI 状态机（Idle/Entering/Interacting/Exiting…），Freeplay 等界面用它做输入门控。 |
| `MenuBump` | 菜单按 BPM 跳动（`menuBumpEnabled`/`updateMenuBump`/`menuBumpBeat`）。 |

### 5.2 Conductor（节拍指挥器）

`funkin.Conductor`（[source/funkin/Conductor.hx](source/funkin/Conductor.hx)）：全局单例，`update(songPosMs)` 根据时间变化与 SongData 的时间变化表（time changes）推进 `currentStep` / `currentBeat` / `currentMeasure`，并广播 `STEP_HIT` / `SONG_BEAT_HIT` 脚本事件。所有玩法判定、菜单 bump、歌曲预览对齐都依赖它。

### 5.3 数据驱动架构（Registry 模式）

所有“内容”都以 JSON 定义 + 可选 `.hxc` 脚本类的形式存放在 `assets/` 与模组目录中，由 Registry 统一装载：

```mermaid
flowchart LR
    A[BaseRegistry&lt;T,J,P&gt;<br/>data/BaseRegistry.hx] --> B[SongRegistry<br/>data/song]
    A --> C[LevelRegistry<br/>data/story/level]
    A --> D[PlayerRegistry<br/>data/freeplay/player]
    A --> E[FreeplayStyleRegistry<br/>data/freeplay/style]
    A --> F[StageRegistry / CharacterRegistry<br/>/ EventRegistry / NoteStyleRegistry ...]
    B --> G[(assets/ + mods/<br/>JSON 数据文件 + .hxc 脚本)]
```

- **BaseRegistry**（[source/funkin/data/BaseRegistry.hx](source/funkin/data/BaseRegistry.hx)）：
  - 泛型 `<EntryType : IRegistryEntry, JsonType, EntryParams>`；
  - 加载顺序：先解析 scripted entries（`.hxc` 定义的 `ScriptedXxx`），再扫描 `assets/<dataPath>/` 下的 JSON；
  - 提供 `fetchEntry(id, params)`、`listEntryIds()`、`countAvailableEntries()` 等查询。
- **SongRegistry**（[source/funkin/data/song/SongRegistry.hx](source/funkin/data/song/SongRegistry.hx)）：
  - 管理 song metadata / chart / music 的版本迁移；
  - **`loadPsychSongs()`**（本 fork 关键改动）：把 Psych mod 的 `data/<song>/<diff>.json` 谱面构造成标准 `Song` 注册进来，使 Freeplay 列表能把 V-Slice 官方歌与 Psych 模组歌混排显示。
- **Song / SongDifficulty / SongChart**（[source/funkin/play/song/Song.hx](source/funkin/play/song/Song.hx)）：`Song` 聚合多个 variation（default/erect/pico…）的 `SongDifficulty`，每个 difficulty 持有 chart（`SongChart`：notes、events、time changes）、`getAlbumId()`、BPM、角色等元数据。

### 5.4 脚本事件系统

- `ScriptEventType`（[source/funkin/modding/events/ScriptEventType.hx](source/funkin/modding/events/ScriptEventType.hx)）：`CREATE / UPDATE / DESTROY / SONG_START / SONG_END / SONG_RETRY / SONG_BEAT_HIT / SONG_STEP_HIT / NOTE_HIT / NOTE_MISS / COUNTDOWN_START / GAME_START / GAME_END / FREEPLAY_PLAY_SONG / FREEPLAY_INTRO …`
- `ScriptEventDispatcher.callEvent(target, event)`（[source/funkin/modding/events/ScriptEventDispatcher.hx](source/funkin/modding/events/ScriptEventDispatcher.hx)）：统一入口，按目标实现的接口（`IPlayStateScriptedClass`、`IBeatScriptedClass` 等）分发；返回值/`event.cancelEvent()` 控制传播。
- `ModuleHandler`（[source/funkin/modding/module/ModuleHandler.hx](source/funkin/modding/module/ModuleHandler.hx)）：管理全局 `Module`（`data/modules/` 下 `.hxc` 定义），任何状态都会收到模块事件。

---

## 6. 主要模块职责

### 6.1 `funkin.play` — 玩法层

| 文件/目录 | 职责 |
|---|---|
| [PlayState.hx](source/funkin/play/PlayState.hx) | 节奏游戏主状态（以 SubState 运行）。持有当前 `Song`/difficulty/variation、`currentStage`、health/score/combo、`isBotPlayMode`、playbackRate 等；负责倒计时、生成/回收音符、判定、血量与胜负、暂停、脚本事件分发、切换 ResultState。 |
| [PlayStatePlaylist.hx](source/funkin/play/PlayStatePlaylist.hx) | 故事模式的关卡队列（连打多首歌）。 |
| [PauseSubState.hx](source/funkin/play/PauseSubState.hx) / [GameOverSubState.hx](source/funkin/play/GameOverSubState.hx) | 暂停菜单 / 死亡重试。 |
| [Countdown.hx](source/funkin/play/Countdown.hx) | 开场 3-2-1-GO 倒计时（可被脚本取消）。 |
| [ResultState.hx](source/funkin/play/ResultState.hx) / [ResultScore.hx](source/funkin/play/ResultScore.hx) | 结算界面与评分展示。 |
| `play/notes/` | `Note`（音符）、`HoldNoteSprite`（长条）、`Strumnote`（接收器）、`notestyle/`（NoteStyle 数据驱动箭头皮肤）、`notekind/`。 |
| `play/stage/` | 舞台数据驱动（`Stage`、`StageData`、Boppers 等），由 StageRegistry 装载。 |
| `play/character/` | `CharacterData`/`BaseCharacter` 及 Sparrow/MultiSparrow/Packer/AnimateAtlas 四种渲染实现。 |
| `play/scoring/` | `Scoring`（分数与 Rank 计算：sick/good/bad/shit、PERFECT…）。 |
| `play/event/` | 谱面事件（`SongEvent`、`SongEventData`）。 |
| `play/cutscene/` | 过场（含 `dialogue/` 对话框）。 |

### 6.2 `funkin.ui` — 界面层

| 文件/目录 | 职责 |
|---|---|
| `ui/mainmenu/MainMenuState.hx` | 主菜单（Story Mode / Freeplay / Credits / Options…）。 |
| `ui/title/TitleState.hx` | 标题画面（Enter 引导、片头）。 |
| `ui/story/` | 故事模式选关（`Level`、`StoryMenuState`、`LevelDifficulty`）。 |
| `ui/freeplay/` | ★ 自由游玩（见 §7.2）。 |
| `ui/charSelect/` | 角色选择（`CharSelectSubState`、`CharSelectPlayer`、GF 演出、解锁 `CharacterUnlockState`）。 |
| `ui/options/` | 选项菜单（HaxeUI 页面 + 传统菜单项）。 |
| `ui/flat/` | ★ 本 fork 新增：HaxeUI 风格界面（设置/模组管理/模组下载，`FlatUI.initStyles()` 提供中文字体全局样式）。 |
| `ui/debug/charting/ChartEditorState.hx` | ★ 谱面编辑器（宏 `FEATURE_CHART_EDITOR`），配套 `commands/`（撤销/重做命令模式）、`components/`、`dialogs/`、`handlers/`。 |
| `ui/debug/stageeditor/` | 舞台编辑器（宏 `FEATURE_STAGE_EDITOR`）。 |
| `ui/debug/` | `DebugMenuSubState`（~ 键调试菜单）、`FunkinDebugDisplay`（FPS/内存显示）、`DebugBoundingState`（动画帧调试）。 |
| `ui/transition/` | `LoadingState`（进歌加载）、贴纸转场 `StickerSubState`、`FunkinPreloader`。 |
| `ui/credits/` + `ui/cncredits/` | 制作人员（数据宏编译期嵌入 credits.json）+ 中文鸣谢页。 |
| `ui/AtlasText.hx` / `AtlasMenuList.hx` / `TextMenuList.hx` / `MenuList.hx` / `MenuItem.hx` | 菜单基础组件。 |
| `ui/FullScreenScaleMode.hx` | 宽屏/刘海适配缩放（`gameCutoutSize`/`gameNotchSize` 被 Freeplay 等大量引用）。 |
| `ui/VcrCnFont.hx` | ★ 内嵌中文字体类（`@:font` 元数据），供 HaxeUI/Lua 按字体名引用。 |

### 6.3 `funkin.data` — 数据层

- `BaseRegistry` 及全部 Registry（见 §5.3）。
- `data/song/`：`SongMetadata`/`SongChartData`/`SongChart` 等结构 + `SongRegistry`。
- `data/story/level/`：关卡（Week）`Level` + `LevelRegistry`。
- `data/freeplay/player/`：可选角色 `PlayableCharacter`（`PlayerRegistry`），决定 Freeplay 的 DJ/风格/可玩 variation。
- `data/freeplay/style/`：Freeplay 视觉风格（`FreeplayStyle`：背景图、字体颜色）。
- `data/notestyle/`、`data/stage/`、`data/character/`、`data/event/`：对应玩法的可脚本化数据。
- `data/album/`：专辑（Freeplay 左侧 AlbumRoll 用）。

### 6.4 `funkin.save` — 存档层

- `Save`（[source/funkin/save/Save.hx](source/funkin/save/Save.hx)）：单例存档（当前 schema `2.1.1`），内含
  - `SaveScoreData`（每歌/每难度最高分、准确率、Rank）、
  - `SaveFileData`（选项、解锁进度、收藏歌曲 `favoriteSongs`、角色数据）；
  - 构造时执行 **版本迁移链**（旧档自动升级）。
- `SaveSystem`：flush 写盘、slot 管理、清档备份。
- 本 fork 扩展： Psych 谱面成绩、中文化选项等也挂接在此。

### 6.5 `funkin.modding` — 模组层（本 fork 的核心改动区）

```mermaid
flowchart TD
    subgraph Polymod 标准链路
    P1[PolymodHandler<br/>loadAllMods / loadEnabledMods] --> P2[PolymodFramework OPENFL<br/>资源合并 + 脚本类注入]
    P2 --> P3[ScriptedClass 宏<br/>HScriptedClasses 注册]
    end
    subgraph Psych 兼容层（本 fork 新增）
    A1[PsychModHandler<br/>扫描 pack.json/weeks/data] --> A2[SongRegistry.loadPsychSongs<br/>谱面映射为标准 Song]
    A3[PsychLuaManager<br/>全局/stage/character/note/event/song 脚本] --> A4[PsychLuaHost / PsychLuaPlayHost<br/>Lua 运行环境与 API 注入]
    A4 --> A5[PsychLuaApi / PsychLuaObjects /<br/>PsychEventBridge / PsychGroupCompat /<br/>PsychNoteSkins / PsychCustomSubstate]
    end
    P3 -.混合加载.- A3
```

| 类 | 职责 |
|---|---|
| [PolymodHandler.hx](source/funkin/modding/PolymodHandler.hx) | Polymod 入口：`ModRegistry` 决定可用/已启用模组 → `loadModsByDir()` 配置 modRoot、API version rule、错误回调、脚本类支持。 |
| [ModRegistry.hx](source/funkin/modding/ModRegistry.hx) | 模组枚举与启停（含 Psych mod 目录 `psychDirs()`）。 |
| [PsychModHandler.hx](source/funkin/modding/PsychModHandler.hx) | 读取 Psych mod 的 `pack.json`、`weeks/`、`data/<song>/<diff>.json`，把 Psych 谱面/周目映射为 V-Slice 可加载内容；负责谱面路径与音频（`Inst.ogg`/`Voices-*.ogg`）查找。 |
| [PsychLuaManager.hx](source/funkin/modding/psych/PsychLuaManager.hx) | 按 Psych 兼容顺序加载 Lua：全局脚本 → stage/character → custom_notetypes/custom_events → shared `data/script.lua` → song 文件夹脚本。 |
| [PsychLuaHost.hx](source/funkin/modding/psych/PsychLuaHost.hx) / [PsychLuaPlayHost.hx](source/funkin/modding/psych/PsychLuaPlayHost.hx) | LuaJIT 宿主：注入 Psych API 函数表（菜单态 / 游玩态两套）。 |
| [PsychLuaApi.hx](source/funkin/modding/psych/PsychLuaApi.hx) / [PsychLuaObjects.hx](source/funkin/modding/psych/PsychLuaObjects.hx) | `makeLuaSprite`、`addHaxeLibrary`、对象代理等 Lua↔Haxe 桥。 |
| [PsychHScript.hx](source/funkin/modding/psych/PsychHScript.hx) | 执行 Lua 中 `runHaxeCode` 的 hscript 片段。 |
| [PsychEventBridge.hx](source/funkin/modding/psych/PsychEventBridge.hx) | 把 ScriptEvent 翻译成 Psych Lua 回调（onCreate/onUpdate/onBeatHit/onSongStart…）。 |
| `modding/base/ScriptedFlx*.hx` | 把 FlxSprite/FlxState 等暴露给脚本继承。 |
| `modding/module/` | `Module` 全局脚本模块体系。 |

### 6.6 其他模块（简要）

- `funkin.audio`：`FunkinSound`（统一音乐/音效入口，支持 partial sound、缓存）、`FunkinSoundTray`。
- `funkin.graphics`：`FunkinSprite`（内存优化的精灵）、`FunkinCamera/FunkinCameraFrontEnd`、`graphics/shaders/`（AngleMask、BlueFade、HSVShader、StrokeShader、PureColor 等 GLSL 封装）。
- `funkin.input`：`Controls`（动作抽象：ACCEPT/BACK/FREEPLAY_CHAR_SELECT…，支持键盘/手柄/触控重绑定）、`Cursor`、`TouchUtil`/`SwipeUtil`。
- `funkin.api`：`DiscordClient`、`MobileApi` 等，全部走 `#if FEATURE_*` 宏。
- `funkin.util`：`MathUtil`（smoothLerpPrecision 等）、`SortUtil`、`HapticUtil`、`WindowUtil`、`util/logging/`（CrashHandler、AnsiTrace）。

---

## 7. 关键类与函数说明

### 7.1 通用

| 类/函数 | 说明 |
|---|---|
| `Paths`（[source/funkin/Paths.hx](source/funkin/Paths.hx)） | 资源路径门面：`image()`/`sound()`/`music()`/`getSparrowAtlas()`/`json()` 等；自动按 Polymod 合并后的虚拟文件系统解析，模组可覆盖官方资源。`Paths.UI_FONT_FAMILY` 指向中文 UI 字体（Atlas.ttf / MiSans Bold）。 |
| `Conductor.update(songPos)` | 推进节拍；`Conductor.instance.stepHit/beatHit` 信号驱动 `MusicBeatState`。 |
| `FunkinSound.playMusic()/playOnce()` | 播放封装：自动淡入淡出、持久音乐跨状态不中断。 |
| `MusicBeatState.switchState(target)` | 安全切状态（处理 substate、转场锁）。 |
| `Save.instance` / `Save.load()` | 存档单例；`Save.instance.options.*`、`Save.instance.songScores.*`。 |
| `Preferences` | 偏好读写（framerate、unlockedFramerate、vsyncMode、naughtyness…）。 |
| `PlayerSettings.player1/2` | 输入方案单例；`controls.check(action)` / `controls.XXX_P`（just pressed）。 |
| `Highscore` | 分数/完成度读写入口（结合 Save 与 ranking）。 |

### 7.2 FreeplayState（本次修改对象）

文件：[source/funkin/ui/freeplay/FreeplayState.hx](source/funkin/ui/freeplay/FreeplayState.hx)（`MusicBeatSubState`，以覆盖层形式运行在 `MainMenuState` 之上）。

**职责**：列出当前角色可玩的全部歌曲（官方 V-Slice + Psych mod 混排），支持难度切换、字母排序、搜索、收藏、随机、歌曲试听、Rank 动画、进入角色选择。

**关键成员/函数**：

| 成员 | 说明 |
|---|---|
| `songs:Array<Null<FreeplaySongData>>` | 歌曲列表；`null` 占位项表示“随机”胶囊。 |
| `generateSongList(filter, force, onlyIfChanged, noJumpIn)` | 按过滤器（正则/收藏）重建胶囊列表。 |
| `sortSongs(songsToFilter, songFilter)` | 过滤 + 排序实现。 |
| `changeSelection(change)` / `changeDiff(change, force, capsuleAnim)` | 光标与难度切换，驱动试听、AlbumRoll、难度点。 |
| `playCurSongPreview()` | 按 `previewStartTime/EndTime` 播放片段试听（`previewPosOffset` 保证 Conductor 节拍对齐）。 |
| `capsuleOnOpenDefault/onConfirmDefault` | 选中歌曲 → `LoadingState` 进入 PlayState（多人声轨时先弹伴奏选择 `openInstrumentalList`）。 |
| `capsuleOnOpenRandom/onConfirmRandom` | 随机选歌。 |
| `favoriteSong()` | 收藏当前歌（写入 `Save`）。 |
| `rankAnimStart/rankDisplayNew/rankAnimSlam` | 从结算页返回时的 Rank 撞击动画。 |
| `openSearch()/closeSearch()` + `FreeplaySearchBar` | `/` 键搜索（搜索条独占键盘，ESC 还原筛选，ENTER 保留结果）。 |
| `tryOpenCharSelect()` | 角色选择跳转（解锁数 >1 才允许）。 |
| `exitMovers` / `exitMoversCharSel` | 退场补间表（元素位移方向/速度），返回主菜单或去角色选择时复用。 |
| `SongMenuItem` | 歌曲胶囊（封面、隐藏/Erect 变体、星星、新歌点、收藏心）。 |
| `LetterSort` / `DifficultySelector` / `DifficultyDot` / `AlbumRoll` / `FreeplayScore` | 字母筛选页签、难度左右箭头、难度点、专辑展示、分数 HUD。 |
| `BackingCard` 系列（`backcards/`） | 角色专属背景卡（粉底 + 装饰），可被 `.hxc` 脚本替换。 |
| `BaseFreeplayDJ` 系列（`dj/`） | 角色 DJ（AnimateAtlas/Sparrow/MultiSparrow/Packer/自定义脚本五实现）。 |

**界面布局（2026-10-25 重排后的最终形态）**：

| 区域 | 位置 | 内容 |
|---|---|---|
| 左侧 | x≈20-500 | 歌曲胶囊列表（`SongMenuItem.intendedX()` 基准 30）、字母排序 `letterSort`（x=150）、触控列表热区 |
| 顶部中间 | y≈10 | 搜索按钮 `[ 搜索歌曲 ]`（鼠标/触控点击 → `openSearch()`；`/` 键快捷） |
| 中央 | x≈640 | DJ 角色立绘（不变） |
| 右上竖排 | y=60→90→105→150→209→220 | 分数 HUD → 难度图+左右选择器（`diffAreaX()` 基准 = `FlxG.width-300-notch`）→ 难度点（`DEFAULT_DOTS_GROUP_POS` = `FlxG.width-560-notch`）→ 星级 → 专辑（无专辑数据的歌曲——如随机胶囊——整组隐藏） |
| 专辑背后 | x=W-390, y=190, 350x380 | `AlbumVisualizer` 频谱可视化（`funkin.vis.dsp.SpectralAnalyzer`，自动绑定当前音乐，粉色 ADD 混合） |
| 按键 | — | `TAB` 打开角色选择（`tryOpenCharSelect()`） |

**本次精简（2026-10-25）**：按“最激进精简”方案移除了纯装饰与提示类 UI——
`<---` 箭头（`freeplayArrow`）、随机弹出 "highscore" 彩蛋图（`fnfHighscoreSpr`）、左上角“自由游玩”角标（`topLeftCornerText` + `freeplayTxtBg`）、右上角 OST 名（`ostName` + `updateOSTName()`）、底部按键提示（`charSelectHint`，含呼吸动画与搜索提示拼接）、顶部空黑条（`overhangStuff`）。
保留：歌曲胶囊列表、难度选择器/难度点、分数/完成度 HUD（`fpScoreDisplay`/`clearBoxSprite`/`txtCompletion`）、字母排序、搜索条、DJ、背景卡、AlbumRoll。

**新增组件**：[components/AlbumVisualizer.hx](source/funkin/ui/freeplay/components/AlbumVisualizer.hx) —— 专辑背后的频谱条组件：`checkSoundBinding()` 每帧检测 `FlxG.sound.music._channel.__audioSource` 变化自动重建分析器（切歌预览无需手动重绑）；`drawFFT()` 在 `draw()` 中更新柱条高度（与 `ABotVis` 相同的 draw 阶段更新模式）；音量静音时归零。

### 7.3 PlayState（游玩主状态）

| 函数 | 说明 |
|---|---|
| `create()` | 组装舞台、角色、HUD、音符流、判定器；触发 `GAME_START`；开始倒计时。 |
| `startSong()` | 播放 Inst/Voices，`Conductor` 对齐，触发 `SONG_START`。 |
| `update()` | 处理暂停/重试/Bot 模式、音符生成窗口、判定输入（`onNoteHit/onNoteMiss`）、血量结算。 |
| `endSong(nextSong)` | 单曲结束或进入播放列表下一首；写入成绩（`Highscore`/`Save`）。 |
| `pause()/resume()` | 打开 `PauseSubState`；触发 `PAUSE`/`RESUME` 事件（Psych Lua 可拦截）。 |

### 7.4 ChartEditorState（谱面编辑器）

`FEATURE_CHART_EDITOR` 宏启用（~ 调试菜单或主菜单 DEBUG 入口）。采用 **命令模式**（`ui/debug/charting/commands/ChartEditorCommand.hx`）实现撤销/重做；支持 `.fnfc`（见 [docs/FNFC-SPEC.md](FNFC-SPEC.md)）与 V-Slice/Psych chart 导入导出。

---

## 8. 依赖关系总览

```mermaid
flowchart TD
    Main --> InitState --> TitleState --> MainMenuState
    MainMenuState -->|Story| StoryMenuState --> LoadingState --> PlayState
    MainMenuState -->|Freeplay| FreeplayState --> LoadingState
    FreeplayState -.->|char select| CharSelectSubState
    PlayState --> PauseSubState
    PlayState --> ResultState --> FreeplayState
    PlayState --> StickerSubState --> FreeplayState

    MusicBeatState --> Conductor
    MusicBeatSubState --> Conductor
    PlayState --> Conductor
    FreeplayState --> Conductor

    PlayState --> Song
    SongRegistry --> Song
    LevelRegistry --> Level
    FreeplayState --> SongRegistry & LevelRegistry & PlayerRegistry & FreeplayStyleRegistry

    PlayState --> Stage
    PlayState --> BaseCharacter
    PlayState --> Note & Strumnote
    PlayState --> Scoring

    PolymodHandler --> Polymod
    PsychModHandler --> SongRegistry
    PsychLuaManager --> PsychLuaHost --> LuaJIT
    ScriptEventDispatcher -.-> 全部 ScriptedClass/Module
    BaseRegistry --> Polymod

    Save --> SaveSystem
    Preferences --> Save
    Highscore --> Save
```

---

## 9. 构建与运行

详细步骤见 [docs/COMPILING.md](COMPILING.md)。Windows 快速流程：

```powershell
# 1) 安装 Haxe 4.3.x 与 HaxeToolkit；确认 haxe / haxelib 在 PATH
haxe --version

# 2) 安装依赖管理器与依赖（hmm.json）
haxelib install hmm
haxelib run hmm setup   # 挂接 hmm 到 haxelib
hmm install             # 按 hmm.json 拉取全部 git/haxelib 依赖

# 3) 编译（Windows cpp 示例）
lime build windows            # release
lime build windows -debug     # debug（可用 hxcpp-debug-server 调试）
lime test windows             # 编译并直接运行
lime test windows -debug

# 4) 常用宏开关（project.hxp / lime 命令行 -D）
#    FEATURE_CHART_EDITOR / FEATURE_DEBUG_FUNCTIONS / FEATURE_TOUCH_CONTROLS 等

# 5) 首次构建后，可执行文件在 export/<debug|release>/windows/bin/
```

- **跳转调试**：`lime test windows -DSONG=tutorial`、`-DLEVEL=week1`、`-DFREEPLAY` 可直接进入对应状态（由 `InitState.startGame()` 处理）。
- **模组**：把模组目录放入 `mods/`（Polymod 扫描根），模组内含 `_polymod_icon.png` + `pack.json`（Psych mod 亦按此识别）；示例见 `example_mods/`。
- **存档/日志**：桌面端存档与崩溃日志在工作目录（`logs/`，见 `crash-*.log`）；移动端在外部存储 app 目录。
- **调试热键**：见 [docs/Funkin' Debug Hotkeys.md](Funkin'%20Debug%20Hotkeys.md)（~ 调试菜单、7 冻结、Chart Editor 入口等）。

---

## 10. 附：约定与注意事项（来自本项目经验）

- 给 `MusicBeatState`/`FreeplayState` 新增字段时必须与相邻字段一起声明，否则 hxcpp 编译失败。
- HaxeUI 组件加入 `FlxState` 后需显式 `refresh()` 才会正确按 zIndex 排序，避免被背景层遮挡。
- HaxeUI 中文字体必须通过 `customStyle.fontName` 指定有效资源路径字体（Atlas.ttf → `MiSans Bold`；Lua/hscript 侧仍可用注册的 `VcrCnFont`），否则中文显示为方框；弹层层（下拉列表）需 `FlatUI.initStyles()` 全局样式兜底。
- `source-p/` 会参与编译；修改 Psych 兼容行为前，确认变更与上游许可及来源声明一致。
- 修改后快速类型检查：`haxe export/release/windows/haxe/debug.hxml`（在仓库根目录执行，复用上次 lime 生成的编译参数）。
