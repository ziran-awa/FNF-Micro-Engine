# MicroMod 模组制作指南

> MicroMod 是与 **V-Slice**、**Psych Engine** 并列的**第三种独立模组格式**。
> 它有自己的识别文件、自己的目录结构，不依赖也不需要兼容前两者。

---

## 一、什么是 MicroMod

| 格式 | 识别文件 | 由谁加载 |
|---|---|---|
| V-Slice | `_polymod_meta.json` | Polymod |
| Psych Engine | `pack.json` | `PsychModHandler` |
| **MicroMod** | **`project.json`** | `MicroModHandler` |

判定**互斥**：一个目录里放哪个识别文件，就被当成哪种格式。三者可以共存于同一个 `mods/` 文件夹。

---

## 二、最小可用的 MicroMod

只要一个文件：

```
mods/我的模组/
└── project.json
```

```json
{
  "name": "我的模组"
}
```

放进 `mods/` 后启动游戏，日志会出现：

```
[MicroMod] 识别到 "我的模组"（目录 我的模组）：lua=0 hxc=0 shaders=0 api=0
[MicroMod] 共 1 个。
```

---

## 三、目录结构

```
mods/<模组目录>/
├── project.json      ← 必需，识别标志
├── lua/              ← Lua 脚本
├── hxc/              ← Haxe 脚本
├── shaders/          ← 着色器（.frag / .glsl）
├── api/              ← 导出给其他模组调用的 Lua API（.hx）
├── characters/       ← 角色 JSON
├── images/           ← 图片资源（角色图集、菜单图等）
├── songs/            ← 歌曲音频
├── weeks/            ← 周目定义
└── stages/           ← 舞台定义
```

所有目录都是**可选**的，用不到就不建。

---

## 四、`project.json` 字段

| 字段 | 类型 | 默认 | 说明 |
|---|---|---|---|
| `name` | String | 目录名 | 显示名 |
| `description` | String | `""` | 简介 |
| `author` | String | `""` | 作者 |
| `version` | String | `"0.0.0"` | 版本号 |
| `runsGlobally` | Bool | `false` | 仅作记录（与 Psych 的 mod 同名字段对齐）：MicroMod 的 `lua/` `hxc/` **始终**在所有歌曲里运行，改这个值不改变加载行为 |
| `content` | Bool | `true` | 是否参与可玩内容（`weeks/` `songs/` `stages/` `characters/`）。`false` = **纯脚本模组**：脚本与 `images/` 照常，但不进歌曲/舞台/角色列表 |
| `luaName` | String | `"lua"` | 自定义 Lua 目录名 |
| `hxcName` | String | `"hxc"` | 自定义 Haxe 目录名 |
| `shaderName` | String | `"shaders"` | 自定义着色器目录名 |

完整示例：

```json
{
  "name": "我的模组",
  "description": "一个示例 MicroMod",
  "author": "你的名字",
  "version": "1.0.0",
  "runsGlobally": false,
  "content": true
}
```

> **注意**：JSON 文件开头带 **UTF-8 BOM** 也能正常读取（解析器会自动剥离）。
> 用记事本、PowerShell 保存的文件常见这种情况。

---

## 五、Lua 脚本（`lua/`）

平台自动加载 `lua/` 下的 `.lua` 文件，回调名与 Psych 一致：

```lua
-- lua/hello.lua
function onCreate()
    print("模组已加载")
end

function onUpdate(elapsed)
    -- 每帧
end

function onBeatHit()
    -- 每拍
end
```

可用的回调名与 Psych 相同：`onCreate` `onCreatePost` `onUpdate` `onUpdatePost`
`onStepHit` `onBeatHit` `onSectionHit` `goodNoteHit` `opponentNoteHit` `noteMiss`
`onEvent` `onGameOver` `onEndSong` 等。

可用的 API 见项目根目录的 [`lua_api_table.md`](lua_api_table.md)（262 个函数，含参数与作用）。

---

## 六、Haxe 脚本（`hxc/`）

放 `.hx` 文件，适合需要访问引擎内部对象的逻辑（Lua 做不到的部分）。

- 扩展名认 `.hx` `.hscript` `.hsc` `.hxs` `.hxc`（与引擎的 HScript 运行时同一套）。
- 回调名与 Lua 完全一致：`function onCreate() {}`、`function onUpdate(elapsed) {}`、`onBeatHit`……
  两者共用同一个派发入口，所以一个模组同时有 `lua/` 和 `hxc/` 时顺序稳定（先 Lua 后 Haxe）。
- **回调参数完整可用**：`onUpdate(elapsed)` 拿得到本帧时长、`onNoteHit(note)` 拿得到音符对象。
  hscript 的函数对象是单参数闭包（`function(args:Array<Dynamic>)`），打包实参是引擎在调用侧做的 ——
  写脚本时按普通 Haxe 函数写就行。
- 脚本在**进歌时**加载并执行顶层代码（`PlayState.create` 之前），所以顶层可以直接读 `game`。
  想改全局状态请写进回调，别依赖「开机时就跑」。
- 目录名可用 `project.json` 的 `hxcName` 改（默认 `hxc`）。

```haxe
// hxc/counter.hx
var hits = 0;                     // 模块级状态，跨回调保留

function goodNoteHit(note) {
    hits++;
    if (hits % 50 == 0) game.camGame.zoom += 0.05;
}
```

引擎自带 `game` / `FlxG` / `FlxCamera` / `FlxSprite` / `Paths` / `Conductor` / `ClientPrefs` /
`setVar` / `getVar` 等标识符，与 `runHaxeCode` 里能用的完全一致。类的全限定名
（`funkin.play.PlayState.instance`）也可以直接写 —— 引擎会自动换成短名并补 import。

---

## 七、着色器（`shaders/`）

放 `.frag` / `.vert` 文件，通过 Lua 的 `initLuaShader` / `setSpriteShader` 使用：

```lua
initLuaShader('tint')
setSpriteShader('mySprite', 'tint')
```

对应文件：`shaders/tint.frag`（顶点着色器可选，`shaders/tint.vert`）。

目录名可用 `project.json` 的 `shaderName` 改（默认 `shaders`）。

---

## 八、角色（`characters/`）

标准 Psych 角色 JSON 格式：

```json
{
  "image": "characters/myChar",
  "position": [0, 0],
  "scale": 1,
  "camera_position": [0, 0],
  "healthicon": "myIcon",
  "flip_x": false,
  "animations": [
    { "anim": "idle", "name": "idle", "fps": 24, "loop": true },
    { "anim": "singLEFT", "name": "singLEFT", "fps": 24, "loop": false }
  ]
}
```

图集放在 `images/characters/myChar.png` + `.xml`。

---

## 九、图片（`images/`）

放进 `images/` 后，Lua 里直接按相对路径引用：

```lua
makeLuaSprite('bg', 'bg/myBackground', 0, 0)
addLuaSprite('bg')
```

对应文件：`images/bg/myBackground.png`。

---

## 十、导出给其他模组调用的 API（`api/`）

这是 MicroMod 的特色：`api/*.hx` 里定义的函数会变成 **Lua 全局函数**，
任何模组的 Lua 脚本（Psych 的 `scripts/`、MicroMod 的 `lua/`、歌曲脚本）都能直接调用。

### 写法 A：显式导出表（推荐）

```haxe
// api/camera.hx
function api() {
    return {
        lockCamToBF: function(?offsetX:Float = 0) {
            var ps = funkin.play.PlayState.instance;   // 全限定名可以直写
            if (ps == null) return false;
            var bf = ps.currentStage.getBoyfriend();
            if (bf == null) return false;
            ps.cameraFollowPoint.setPosition(bf.getMidpoint().x + offsetX, bf.getMidpoint().y);
            return true;
        }
    };
}

// 内部辅助函数，不导出
function helper() {}
```

### 写法 B：顶层函数全部导出

```haxe
// api/shake.hx
function shakeCam(power:Float = 0.05) {
    if (game == null) return;
    game.camGame.zoom += power;
}

function _internal() {}   // 以下划线开头 = 私有，不导出
```

任何模组的 Lua 脚本里：

```lua
lockCamToBF(80)
shakeCam(0.1)
```

### 规则

- **内置 API 优先**。导出函数与内置同名时**拒绝注册并告警**，绝不覆盖内置（否则一个模组
  就能劫持 `setProperty`）。
- **每个文件一份独立解释器**：文件里的 `var counter = 0` 是模块级状态，跨调用保留，
  且不会和别的模组的同名变量打架。
- **顶层只放定义**。文件在启动阶段（还没有 `PlayState`）就会被解析执行；`game` 的读取放在
  函数体里 —— 每次调用前引擎都会把当前 `PlayState` 写回去。
- 目录固定叫 `api/`（不可改名，避免和 `hxc/` 的覆盖字段语义混淆）。
- 调试：Lua 里 `getCustomLuaApis()` 返回所有已导出的函数名。

---

## 十一、调试

启动日志里搜索 `[MicroMod]` 可确认是否被识别：

```
[MicroMod] 识别到 "我的模组"（目录 我的模组）：lua=3 hxc=1 shaders=2 api=1
[MicroMod] 共 1 个。
```

计数与实际文件数不符时，检查目录名是否被 `project.json` 里的 `luaName` 等字段改过。

### 编码：UTF-8，**不要带 BOM**

这是最容易把人坑到怀疑人生的一条。Windows 记事本、VS Code 的「UTF-8 with BOM」、各种在线
编辑器都会在文件开头写一个看不见的 `U+FEFF`，而 hscript 与 Lua 5.1 的词法器都不认它：

```
[HScript] parse error in api/microTest/micro.hx: api/microTest/micro.hx:1: Invalid character: '﻿' (65279)
[HScript] hello.hx: failed to load - hello.hx:1: Invalid character: '﻿' (65279)
```

表现是**整份脚本一行都不执行**，但文件明明在正确的目录里、名字也对。引擎现在会在
`PsychHScript.prepare()`（`runHaxeCode` / `hxc/` / `api/`）、`HScriptPreprocess.prepare()`
（Codename 式 `.hx`）、`PsychLuaManager.loadScript()`（`lua/`）与 `PsychMods.readText()`
（`shaders/`、角色 JSON 等）各剥一次 BOM，所以即使写进去了也能跑。

存盘时选「UTF-8」而不是「UTF-8 with BOM」。已经在文件里的，用 `Format → Convert to UTF-8`
（VS Code 右下角点编码 → Save with Encoding → UTF-8）去掉。

### 自带的自检模组

`mods/microTest/` 是一份把五条链路都走一遍的示例（不是正式模组，可以直接删）：`images/`
一张图、`lua/hello.lua`、`hxc/hello.hx`、`api/micro.hx`、`shaders/tint.frag`。进任意一首歌，
日志里应该按顺序出现：

```
[microTest] onCreate
[microTest] images/ ok = true
[microTest] api/microHello = hello 孜然 (第 1 次调用)
[microTest] api/microScreen = 1280x720
[microTest] shaders/ ok
[microTest] onCreatePost
[microTest] 已注册的自定义 API = microHello,microScreen,microInGame
[hello.hx] MicroMod hxc/ 已加载，game=true
[hello.hx] hxc/ onUpdate 60 帧，累计 1000ms     ← 带参数的回调（验证 hscript 调用约定）
[microTest] onUpdate 60 帧 ok
[hello.hx] hxc/ 收到 4 次 onBeatHit
```

`hxc/ onUpdate 60 帧` 那行值得单独看一眼：它是**带参数**的回调。这条路径曾经把实参数组展开传，
`elapsed` 会被塞进 hscript 的数组形参而当场崩 —— 无参的 `onCreate` 却能跑，症状是「回调一半能用」。
那一行出现了，就说明所有带参数的回调（`onStepHit` / `onNoteHit` / `goodNoteHit`）都是通的。

哪一行缺了，就按上一节的接线表查对应的读取方；`api/` 那几行还缺的话，先在 Lua 里
`for _, n in ipairs(getCustomLuaApis()) do print(n) end` 看函数表是不是空的。

---

## 十二、当前实现状态

> 诚实标注：以下是写这份指南时的真实进度，不是规划。

| 能力 | 状态 |
|---|---|
| `project.json` 识别（`ModFormat.MicroMod` 正式枚举） | ✅ |
| `project.json` 字段解析（含 BOM 容错） | ✅ |
| 脚本编码容错（`hxc/` `api/` `lua/` `shaders/` 都会剥掉 UTF-8 BOM） | ✅ |
| 启动日志摘要（`[MicroMod]` + `[ModRegistry] Formats: … MicroMod N`） | ✅ |
| 出现在模组菜单（格式标签 `MICROMOD`、可启用/禁用） | ✅ |
| `images/` 进入资源池（引擎生成 `_polymod_meta.json` 给 Polymod） | ✅ |
| 目录并入通用文件查找（`lua/` `characters/` `images/` `stages/` `shaders/`） | ✅ |
| `lua/` 作为全局 Lua 脚本被扫描（`luaName` 可改名） | ✅ |
| `hxc/` 执行（进歌时加载，回调与 Lua 同一套；`hxcName` 可改名） | ✅ |
| `shaders/` 加载（`initLuaShader`；`shaderName` 可改名） | ✅ |
| `api/*.hx` 导出为 Lua 全局函数 + 跨模组调用 | ✅ |
| `characters/` 角色（Psych JSON 格式） | ✅ |
| `stages/` 舞台（Psych JSON 格式） | ✅ |
| `weeks/` 周目 → 故事模式 / Freeplay（Psych JSON 格式） | ✅ |
| `songs/<id>/` 谱面（`<diff>.json` / `<song>-<diff>.json` / `charts/<diff>.json`）与音频 | ✅ |

各能力的接线位置（排查「为什么没生效」时按这里找）：

| 能力 | 读取方 |
|---|---|
| 识别 / 元数据 / 启用 | `ModRegistry`、`PolymodHandler` |
| 文件查找 | `PsychMods.searchDirs()`（MicroMod 根目录排在最后） |
| `lua/` | `PsychLuaManager.loadGlobalScripts()`（只扫启用中的模组） |
| `hxc/` | `HScriptScriptManager.loadSongScripts()`（进歌时加载，`game` 才是当前 PlayState；只扫启用中的模组。`loadGlobalScripts()` 里挂了同样的入口，但这一层目前没有调用方） |
| `api/` | `PsychLuaCustomApi` → `PsychLuaApi.registerCustomApis()`（跳过未启用的模组） |
| `shaders/` | `PsychShader.resolve()` |
| `weeks/` `songs/` | `PsychModHandler.scan()` / `findChartPath()` |
| `characters/` `stages/` | `PsychModHandler.listJsonKeys()` |
| `videos/` | `VideoBackground.resolvePath()` → `PsychMods.findFile()`（走 `searchDirs`） |
| 编辑器里的脚本列表 | `PsychLuaScriptIndex`（MicroMod 的 `lua/` 归在「Lua」分组） |

`content: false` 只在两处生效：`PsychModHandler.scan()`（不产周目/歌曲）与 `listJsonKeys()`
（不出舞台/角色）。所以「只加一个 HUD 的模组」写 `"content": false` 最稳。

**启用 / 禁用**：在模组菜单里关掉一个 MicroMod 后，它的 `lua/` `hxc/` `api/` 都不再加载
（`luaName` / `hxcName` 的自定义目录名同样按启用列表过滤）。图片、音频这类资源本来就由
Polymod 按「启用的模组集合」供货，关掉即取不到。

---

## 十三、与 Psych 模组的差异

| 项 | Psych 模组 | MicroMod |
|---|---|---|
| 识别文件 | `pack.json` | `project.json` |
| 脚本目录 | `scripts/` | `lua/` |
| Haxe | `custom_events/` 等 | `hxc/` |
| 着色器 | 无固定目录 | `shaders/` |
| 对外 API | 无 | `api/` |
| 周目 | `weeks/` | `weeks/`（兼容同一格式） |

MicroMod 的设计目标是**更小、更聚焦**：一个模组只做一件事（一个脚本、一个着色器、一个 API），
而不是像 Psych 模组那样打包整套歌曲与舞台。

---

## 十四、歌曲 / 周目 / 舞台 / 角色

这四类内容**直接沿用 Psych 的 JSON 格式**，不用学新东西；区别只在目录位置——MicroMod 的谱面
既能放 `data/<歌>/`（Psych 习惯），也能放 `songs/<歌>/`（MicroMod 习惯），两处都会找。

### 谱面文件名（`songs/<歌>/` 下）

按这个优先级找，第一个命中的胜出：

| 写法 | 例子 | 说明 |
|---|---|---|
| `<歌>-<难度>.json` | `bopeebo-hard.json` | Psych 的经典写法 |
| `*<难度>.json` 后缀 | `whatever-hard.json` | 目录名和歌名不一致时的兜底 |
| **文件名就是难度** | `hard.json` / `easy.json` | MicroMod 推荐写法，一个难度一个文件 |
| `charts/<难度>.json` | `charts/hard.json` | V-Slice / Codename 的层级 |
| 任意 JSON | — | 只放了一份谱面的最简单情况 |

> 只写一份谱面时随便叫什么都能进游戏；**要多种难度就必须让文件名能被难度认出来**，
> 否则切难度时看到的是同一份谱面。

音频放同一层：`Inst.ogg`（伴奏）与 `Voices.ogg`（人声，可省）。文件名必须是这两个，
引擎会按「歌 → 目录」自己找，不需要在 JSON 里写路径。

### 周目（`weeks/<id>.json`）

**没有 `weeks/` 的歌不会出现在 Freeplay** —— Freeplay 是「按周目列曲目」的。最小可用周目：

```json
{
  "songs": [["我的第一首歌", "dad", [255, 255, 255]]],
  "weekName": "我的周目",
  "storyName": "我的周目",
  "difficulties": "",
  "weekCharacters": ["dad", "bf", "gf"],
  "weekBackground": "stage",
  "startUnlocked": true,
  "hideStoryMode": false,
  "hideFreeplay": false
}
```

- `songs` 的每一项是 `[歌名, 对手角色, 颜色]`；歌名要和 `songs/<目录>` 或 `data/<目录>` 对得上
  （引擎会做 slug 化，所以空格/大写有容错）。
- **难度列表由实际存在的谱面文件决定**：目录里有 `easy.json` / `hard.json` 就有这两个难度。
  周目里的 `difficulties` 字段本引擎不消费（Psych 用来限定），原样照抄不影响任何东西。
- `weekBackground` 指 `images/menubackgrounds/menu_<名字>.png`（Psych 的故事模式周目背景图），
  找不到就用 `freeplayColor` 的纯色。
- 想只出现在 Freeplay 就 `hideStoryMode: true`；`startUnlocked: false` 则要先打通前置周
  （`weekBefore` 指向前一个周 id）。

### 舞台（`stages/<id>.json`）与角色（`characters/<id>.json`）

字段与 Psych 完全一致（`directory` / `defaultZoom` / `isPixelStage` / 角色位置与缩放 /
`objects` / `hide_girlfriend` ……）。角色谱面里写 `stage` 与 `player1/2/3` 的 id 即可。

`"content": false` 的模组这两类内容会被忽略（见第四节），适合「只加 HUD」的纯脚本模组。

**血条颜色**沿用 Psych 的 `healthbar_colors: [r, g, b]`，写在**玩家 / 对手各自的角色 JSON**
里，两端独立取值：那侧没写就用默认（玩家绿 `0xFF66FF33`、对手红 `0xFFFF0000`）。裸角色名
（`"player2": "dad"`）会先读**这首歌曲所属模组**的 `characters/dad.json`，所以 mod 覆盖原版
角色时颜色也跟着走，不会退回默认红绿。

---

## 十五、实战示例：`microPolish`（箭头精确居中）

`mods/microPolish/` 是一份**只做一件事**的 MicroMod：把玩家 / 对手两条 strumline 当作一个整体，
居中到屏幕中线上。它只有 `project.json` + `hxc/polish.hx` 两个文件，是「纯脚本模组」最典型的形态
（`"content": false`，不进曲目列表）。

### 要解决的是什么

引擎的 Classic 布局是「平移半屏」：

```haxe
playerStrumline.x   = FlxG.width / 2 + STRUMLINE_X_OFFSET + cutoutSize / 2;
opponentStrumline.x = STRUMLINE_X_OFFSET + cutoutSize;
```

只有 `STRUMLINE_X_OFFSET` 恰好等于半组宽度时才对称。屏幕更宽、有刘海（`cutoutSize`）、或者
note skin 的间距不是 112 时，左右留白就对不上，整块也偏离中线 —— 1280×720 下典型是
「左边留 19px、右边留 180px」。

### 怎么算

1. 逐颗 receptor 读 `x` / `frameWidth` / `scale` / `offset`，得到两组**真实**的左右边界。
   **不要用 `strumline.width`**：那是「4 个 `NOTE_SPACING`」的步长，不含首尾 receptor 的
   `INITIAL_OFFSET` 与 noteStyle 偏移，直接当包围盒会整体偏几十像素。
2. 保持两组之间的间隙（`playerLeft - opponentRight`，那正是留给角色的空间）不变。
3. 整个包围盒居中：`targetLeft = (FlxG.width - total) / 2`，两条 strumline 各平移相应差值。

### 为什么改 `strumline.x` 而不是逐颗改 receptor

音符每帧按 `note.x = baseX + (strumNote.x - strumline.x - strumBaseLocal) + offsetX` 跟着 receptor
走。整组平移会天然带着音符、长条、判定区一起动；逐颗改还得自己补 `strumBaseLocal` 的差值，
一不留神音符就和判定区错开几十像素（lakeside 那个「音符不在判定区」就是这么来的）。

### 两个实现细节

- **重算时机**：`onCreatePost` 一次 + 每拍检查 `FlxG.width` 是否变化。不要每帧算。
- **不要用 `FlxG.signals.gameResized.add(...)`**：hscript 的函数是单参数闭包
  （`function(args:Array<Dynamic>)`），直接当双参数回调交给 flixel 的 signal，在 hxcpp 下实参
  个数不符会当场崩。用 `onBeatHit` 轮询尺寸更安全。

期望日志（进任意一首歌）：

```
[polish.hx] [polish] 箭头居中: 间隙 200px, 两侧留白 100px
```

`间隙` 是引擎原本留给角色的宽度（这里 200px），`留白` 两侧相等就说明居中了。
