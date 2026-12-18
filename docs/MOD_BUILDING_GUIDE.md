# 模组构建指南

> 面向**做模组的人**：讲清楚放什么文件、放哪里、名字怎么起。
> 所有判定都以本仓库源码为准（`ModRegistry.hx` / `PsychModHandler.hx` / `PsychMods.hx` / `Paths.hx`）。
>
> 相关文档：
> - 玩家视角的安装说明：[`INSTALLING_MODS.md`](./INSTALLING_MODS.md)
> - 轻量脚本模组（第三种格式）：[`MICROMOD_GUIDE.md`](../MICROMOD_GUIDE.md)
> - 按周拆分的角色资源包：[`ASSETS_MOD.md`](./ASSETS_MOD.md)
> - 基础内容包：[`BASE_GAME_PACK.md`](./BASE_GAME_PACK.md)
> - FNFC 谱面文件格式：[`FNFC-SPEC.md`](./FNFC-SPEC.md)
> - 编译问题：[`TROUBLESHOOTING.md`](./TROUBLESHOOTING.md)
> - Psych Lua API 全表：[`lua_api_table.md`](../lua_api_table.md)、[`LUA_API_REFERENCE.md`](../LUA_API_REFERENCE.md)

---

## 1. 引擎认哪几种模组

`mods/` 下每个文件夹都会被 `ModRegistry.readMod()` 分类，判定顺序写死在源码里，**不能改**：

| # | 格式 | 判定文件 | 谁加载 / 谁读它 |
|---|---|---|---|
| 1 | MicroMod | `project.json` | `MicroModHandler` |
| 2 | BaseGame（基础内容包） | `basegame.json` | `BaseGameHandler` |
| 3 | AssetsMod（资源扩展包） | `assetsmod.json` | `AssetsModHandler` |
| 4 | Psych Engine | `pack.json` | `PsychModHandler` + `PsychLuaManager` |
| 5 | V-Slice | `_polymod_meta.json` | Polymod（资产） + 各 `*Registry` |
| 6 | Codename | 无元数据，按内容探测（`data/weeks/weeks/*.xml` 等） | `CodenameModHandler` |
| 7 | 兜底 | 什么元数据都没有 | 按 **Psych 资源包**处理 |

两个容易踩的点：

- **第 3、2 步必须排在 `pack.json` / `_polymod_meta.json` 之前**。因为引擎会给 Psych / AssetsMod 目录自动生成一份 `_polymod_meta.json`（带 `"funkin_generated": true` 与 `"funkin_generated_for": "<格式>"`），排在后面就会被下次启动读成 V-Slice。
- **一个目录只能是一种格式**。`pack.json` 与 `_polymod_meta.json` 同时存在时判为 Psych；放了 `project.json` 就归 MicroMod，即使里面还有 `lua/`。

本文只讲最常用的两种：**V-Slice（Polymod）** 与 **Psych**。

---

## 2. 两种形态，怎么选

| 维度 | V-Slice（Polymod） | Psych Engine |
|---|---|---|
| 识别文件 | `_polymod_meta.json` | `pack.json` |
| 资产布局 | 内容收在 `data/` + `shared/` | 资产直接放模组**根目录**（`images/` `characters/` `stages/`） |
| 周目 | `data/levels/*.json` | `weeks/*.json` |
| 谱面 | `data/songs/<id>/<id>-chart.json` | `data/<song>/<song>-<难度>.json` |
| 歌曲元数据 | `data/songs/<id>/<id>-metadata.json` | 没有独立文件，字段在谱面 JSON 的 `song` 对象里 |
| 角色 / 舞台 | `data/characters/*.json`、`data/stages/*.json`（V-Slice 字段） | `characters/*.json`、`stages/*.json`（Psych 字段） |
| 脚本 | HScript（`.hx` / `.hscript` / `.hsc` / `.hxs` / `.hxc`） | Lua（`.lua`，Psych 兼容层） |
| 适合做什么 | 从官版 V-Slice 移植的整套周目 / TC；想用 HScript 写逻辑 | 现成的 Psych 生态模组；想用 Lua + Psych API 快速做歌 |

判断标准很简单：

- 你手上有的是**Psych 模组**（有 `pack.json`、谱面在 `data/<歌>/`、脚本是 Lua）→ 保持 Psych 目录结构，直接丢进 `mods/`。
- 你要**从零做一套新周目**、希望资产与谱面结构跟着原版走 → 用 V-Slice。
- 只想**加一个脚本 / 改一点 UI** → 看 [`MICROMOD_GUIDE.md`](../MICROMOD_GUIDE.md)，那是本引擎专用的第三种格式，比这两种都轻。

---

## 3. 目录结构模板

### 3.1 V-Slice（Polymod）

```
mods/我的模组/
├── _polymod_meta.json              ← 必需，识别标志
├── _polymod_icon.png               ← 可选，模组菜单图标
├── data/
│   ├── levels/
│   │   └── myweek.json             ← 周目（故事模式一章）
│   ├── songs/
│   │   └── mysong/
│   │       ├── mysong-metadata.json
│   │       └── mysong-chart.json
│   ├── characters/
│   │   └── mychar.json
│   ├── stages/
│   │   └── mystage.json
│   └── global/
│       └── mystuff.hx              ← 全局 HScript（进歌时加载）
├── songs/
│   └── mysong/
│       ├── Inst.ogg
│       └── Voices-bf.ogg
└── shared/
    └── images/
        ├── characters/mychar.png + .xml
        └── stages/mystage.png
```

> 图片放 `shared/images/...` 或直接放模组根的 `images/...` 都能被找到：前者命中合并池 id `assets/shared/<file>`，后者命中 `assets/<file>`（见第 5 节）。

### 3.2 Psych Engine

```
mods/我的模组/
├── pack.json                       ← 必需（也可以没有，见下方说明）
├── pack.png                        ← 可选，模组菜单图标（150×150 一帧，可做成长条动画）
├── weeks/
│   └── 1MyWeek.json                ← 周目，文件名即关卡 id
├── data/
│   ├── mysong/
│   │   ├── mysong.json             ← Normal 难度（无后缀）
│   │   ├── mysong-hard.json        ← Hard 难度
│   │   └── dialogue.json           ← 可选，对话
│   └── script.lua                  ← 可选，所有歌共用
├── songs/
│   └── mysong/
│       ├── Inst.ogg
│       └── Voices.ogg
├── characters/
│   ├── mychar.json
│   └── mychar.lua                  ← 可选，角色脚本
├── stages/
│   ├── mystage.json
│   └── mystage.lua                 ← 可选，舞台脚本
├── scripts/
│   └── global.lua                  ← 全局脚本（每首歌都跑）
├── custom_events/
│   └── MyEvent.lua
├── custom_notetypes/
│   └── MyNote.lua
└── images/
    ├── characters/mychar.png + .xml
    ├── stages/mystage.png
    └── icons/icon-mychar.png
```

`pack.json` 的字段（`PsychModHandler.readPack()` 实际读这些）：

```json
{
  "name": "我的模组",
  "description": "一句话简介",
  "author": "你的名字",
  "version": "1.0.0",
  "runsGlobally": false,
  "restart": false,
  "color": [80, 160, 255]
}
```

| 字段 | 说明 |
|---|---|
| `name` | 显示名，缺省用目录名 |
| `description` / `author` / `version` | 模组菜单显示用 |
| `runsGlobally` | `true` 时它的 `scripts/` 会在**所有**歌里运行。默认 `false`：只在自己模组的歌里生效 |
| `restart` | 开关该模组后是否需要重启游戏（仅记录，供菜单提示） |
| `color` | 模组菜单里的标签色，`[r, g, b]`（0–255；三个分量都 ≤1 时按 0–1 浮点处理） |

> `pack.json` **不是必需的**：不带任何元数据、根目录也探测不到 Psych 特征的文件夹，最后会被兜底当成 Psych 资源包。但强烈建议写上，否则模组菜单里只能看到目录名。

---

## 4. 最小可运行示例：一首歌

### 4.1 V-Slice：一份元数据 + 一份歌曲数据 + 一份周目

**① `_polymod_meta.json`**（Polymod 解析失败会导致整个模组不被加载）

```json
{
  "title": "我的模组",
  "description": "一句话简介",
  "contributors": [{ "name": "你的名字" }],
  "api_version": "0.8.0",
  "mod_version": "1.0.0",
  "license": "CC-BY-4.0"
}
```

- `api_version` 必须满足 `>=0.8.0 <0.9.0`（`PolymodHandler.API_VERSION_RULE`），写错这条模组的资产一个都不会进资源池。
- `mod_version` 必须是合法语义化版本号，缺了同样会被 Polymod 拒绝。
- 作者也可以写成老字段 `"author": "名字"`，`ModRegistry` 两种都认。

**② `data/songs/mysong/mysong-metadata.json`**

必填：`version`、`songName`、`artist`、`playData`、`generatedBy`、`timeChanges`（至少一条，时间戳为 `0` 的那条给 BPM）。

```json
{
  "version": "2.2.2",
  "songName": "My Song",
  "artist": "你的名字",
  "charter": "你的名字",
  "timeFormat": "ms",
  "timeChanges": [{ "t": 0, "bpm": 150 }],
  "playData": {
    "difficulties": ["easy", "normal", "hard"],
    "characters": { "player": "bf", "girlfriend": "gf", "opponent": "dad" },
    "stage": "mainStage",
    "noteStyle": "funkin",
    "ratings": { "easy": 2, "normal": 4, "hard": 6 },
    "previewStart": 0,
    "previewEnd": 15000
  },
  "generatedBy": "本模组"
}
```

**③ `data/songs/mysong/mysong-chart.json`**

包含 `notes`（每个难度一份）与 `events`：

```json
{
  "version": "2.0.0",
  "scrollSpeed": { "easy": 1.0, "normal": 1.2, "hard": 1.4 },
  "events": [],
  "notes": {
    "easy":   [{ "t": 1000, "d": 0, "l": 0 }],
    "normal": [{ "t": 1000, "d": 0, "l": 0 }],
    "hard":   [{ "t": 1000, "d": 0, "l": 0 }]
  },
  "generatedBy": "本模组"
}
```

- `t`：时间，毫秒；`d`：轨道 0–3（`+4` 表示对手侧）；`l`：长条时长，毫秒；`k`：音符类型（可选，自定义音符种类名）。
- `version` 必须是 `2.0.x`（`SongRegistry.SONG_CHART_DATA_VERSION_RULE`）；metadata 的 `version` 必须是 `2.2.x`。
- 完整字段见 [`FNFC-SPEC.md`](./FNFC-SPEC.md)。

**④ 周目 `data/levels/myweek.json`** —— 没有它，歌不会出现在故事模式，也不会出现在 Freeplay。

```json
{
  "name": "My Week",
  "titleAsset": "myweekTitle",
  "songs": ["mysong"],
  "background": "#F9CF51",
  "visible": true,
  "props": []
}
```

- 文件名（去掉 `.json`）就是关卡 id。
- `songs` 里写的是**歌曲 id**，要能和 `data/songs/<id>/` 对上。
- `titleAsset` 指周目标题图（找不到就只显示背景色）。

**⑤ 音频**：`songs/mysong/Inst.ogg`（必需）、`songs/mysong/Voices-bf.ogg`（可选）。

**难度与变体命名规则（V-Slice）**

| 项 | 规则 |
|---|---|
| 难度 | 由 metadata 的 `playData.difficulties` 决定，且每个难度都要在 `-chart.json` 的 `notes` 里有同名键 |
| 变体 | 由 `playData.songVariations` 列出；每个变体要有同目录下的 `<id>-metadata-<变体>.json` 与 `<id>-chart-<变体>.json` |
| 变体音频 | 伴奏 `Inst-<instid>.ogg`，人声 `Voices-<charid>-<变体>.ogg` |
| 必备 | 至少一个 `timeChanges` 条目，且第一条的 `t` 为 `0` |

### 4.2 Psych：周目 + 谱面

**① 周目 `weeks/1MyWeek.json`** —— 没有 `weeks/` 的歌不会出现在菜单里。

```json
{
  "songs": [["My Song", "dad", [255, 255, 255]]],
  "weekName": "My Week",
  "storyName": "My Week",
  "difficulties": "normal,hard",
  "weekCharacters": ["dad", "bf", "gf"],
  "weekBackground": "stage",
  "weekBefore": "",
  "startUnlocked": true,
  "hideStoryMode": false,
  "hideFreeplay": false
}
```

| 字段 | 说明 |
|---|---|
| `songs` | 每项是 `[歌名, 对手图标名, [r, g, b]]`；只写 `["My Song"]` 也行，图标缺省为小写、空格换横线的歌名 |
| `weekName` / `storyName` | 周名 / 故事名，缺省用文件名 |
| `difficulties` | 逗号分隔的难度列表；**留空则默认 `normal,hard,easy`** |
| `weekBackground` | 缺省 `"stage"`，指 `images/menubackgrounds/menu_<名字>.png` |
| `weekBefore` | 前置周 id（文件名去掉扩展名） |
| `startUnlocked` | 缺省 `true` |
| `hideFreeplay` / `hideStoryMode` | 只出现在其中一个菜单时用 |

**② 谱面 `data/my-song/my-song.json`**

Psych 谱面是 `{"song": {...}}` 包一层：

```json
{
  "song": {
    "song": "My Song",
    "bpm": 150,
    "speed": 1.2,
    "player1": "bf",
    "player2": "dad",
    "gfVersion": "gf",
    "stage": "stage",
    "needsVoices": true,
    "validScore": true,
    "notes": [
      {
        "lengthInSteps": 16,
        "mustHitSection": true,
        "sectionNotes": [[1000, 0, 0]],
        "bpm": 150,
        "changeBPM": false
      }
    ],
    "events": []
  }
}
```

- `sectionNotes` 每项是 `[时间ms, 轨道0–7, 长条时长ms, 音符类型(可选)]`。
- `mustHitSection` 决定这 8 条轨道归谁：`true` 时 0–3 是玩家、4–7 是对手，`false` 时相反。
- `stage` 指 `stages/<id>.json`；`player1/2/3` 指 `characters/<id>.json`；只写角色名（`"dad"`）时优先读**当前歌曲所属模组**里的 `characters/dad.json`。

**难度与文件命名规则（Psych，重要）**

难度列表来自周目的 `difficulties`（留空 = `normal,hard,easy`）。对每个难度，`findChartInFolder()` 按这个顺序找文件，**第一个命中的胜出**：

| 优先级 | 文件名 | 例子 |
|---|---|---|
| 1 | `<目录名>-<难度>.json` | `my-song-hard.json` |
| 2 | 任何以 `-<难度>.json` 结尾的文件 | `whatever-hard.json` |
| 3 | 难度为 `normal` 时：`<目录名>.json`（Psych 的 Normal 谱面**不带后缀**） | `my-song.json` |
| 4 | 文件名本身就是难度 | `hard.json` / `easy.json` |
| 5 | `<目录名>-*.json` / `<目录名>_*.json` | `my-song-v2.json` |
| 6 | 目录里任意一份 JSON | — |

第 4 步之后有一条**反向拦截**：如果目录里存在别的已知难度文件（`easy` / `normal` / `hard` / `erect` / `nightmare`，或带 `-<难度>` / `_<难度>` 后缀），就不再兜底，直接返回「没有这个难度」。这是为了避免「切难度谱面没变」。

`data/<目录>/` 里的 `*-metadata.json`、`*-events.json`、`credits.json`、`dialogue.json`、`meta.json` 会被排除，不会当成谱面误读。

**③ 音频**：`songs/my-song/Inst.ogg`（必需）、`songs/my-song/Voices.ogg`（可选）。

> 目录名和歌名对不上没关系：查找时会依次尝试 `formatToSongPath(歌名)`（小写、空格换横线）、`slugify(歌名)`（去掉标点）、小写换横线、全小写四种写法，还会扫描 `data/` 下「去掉难度后缀后同名」的子目录。所以 `Show Time!` 的歌可以放在 `data/show-time/`。

---

## 5. 素材路径规则

### 5.1 图片（`Paths.getPath`）

`Paths.image('characters/mychar')` 之类调用最终走 `Paths.getPath()`，顺序**严格如下**（表里 `file` 是相对库根的完整路径，例如 `images/characters/mychar.png`）：

| 顺序 | 查找目标 | 说明 |
|---|---|---|
| 1 | 带库前缀的显式请求 | 调用方写了 `library` 参数时只用那个库 |
| 2 | `mods/<当前歌曲所属模组>/<file>` | **磁盘直读**，命中后返回资源 id `assets/<file>`。Psych / MicroMod 的根布局靠这条 |
| 3 | `<当前关卡库>:assets/<关卡>/<file>` | 整周独立库（如 `week7:`） |
| 4 | `assets/<关卡>/<file>` | 整周库的合并池兜底（基础内容包用这条） |
| 5 | `shared:assets/shared/<file>` | `shared` 真库 |
| 6 | `assets/shared/<file>` | 合并池里的 shared（V-Slice 模组的 `shared/` 靠这条） |
| 7 | `assets/<file>` | `preload` 合并池，所有已启用模组平铺叠加的最后一站 |

实践建议：

- **Psych 模组**：图片放 `images/xxx.png`，Lua 里写 `'xxx'` 或 `'characters/mychar'`（不带 `images/` 前缀 —— 引擎会自己加）。
- **V-Slice 模组**：图片放 `shared/images/xxx.png`，引用时同样写 `'xxx'`。
- 角色图集放 `images/characters/<name>.png` + `.xml`（Sparrow）或 `.txt`（packer）；`packer` 图集是 `inferPsychCharacterRenderType()` 按磁盘上实际存在的文件推断的。
- **大小写**：Polymod 的资产池是**精确大小写**索引的。`PsychMods.correctCase()` 会按磁盘真实大小写兜底查找一次，但别依赖它 —— 文件名和 JSON 里写的保持一致最稳。

### 5.2 音频

1. `Paths.inst(song, suffix)` → 资源 id `songs:assets/songs/<song>/Inst<suffix>.ogg`，真库没有就退回合并池 `assets/songs/<song>/Inst<suffix>.ogg`。
2. 桌面端还有一个**更靠前**的磁盘直读：`PsychModHandler.findSongAudioPath(songId, fileName)`。
   - 先看这首歌在 Psych 索引里的条目，用它的模组目录 + 谱面所在子目录找；
   - 没命中就**扫所有已安装模组**的 `songs/<songId>/`；
   - 全程大小写不敏感，`Inst` 与 `Inst.ogg` 两种写法都接受。
3. 都找不到时日志会打一行：`[PsychModHandler] 音轨未找到：歌=<id> 文件=<name> 候选=<试过的文件名>` —— 按这行的候选名改文件名即可。

所以：**伴奏文件名必须是 `Inst.ogg`，人声文件名必须是 `Voices.ogg`**，放在 `songs/<歌曲目录>/` 下，不需要在 JSON 里写路径。

### 5.3 角色 / 舞台 JSON

搜索目录来自 `PsychMods.searchDirs()`，顺序是：

| 顺序 | 目录 | 什么时候用 |
|---|---|---|
| 1 | `mods/<当前歌曲所属模组>/` | 永远第一个，保证歌自己的脚本与资源能解析 |
| 2 | `mods/<runsGlobally 的模组>/` | `pack.json` 里 `runsGlobally: true` 的模组 |
| 3 | `mods/`（根目录，共享） | 所有模组共用一份资源时的位置 |
| 4 | `mods/<其余启用中的模组>/` | 只有显式要求「枚举所有启用模组」的调用才会带上 |
| 5 | `mods/<MicroMod 目录>/` | 排在最后，同名资源让 Psych 与 `mods/` 根优先 |

- **其他启用的模组默认不在搜索范围内** —— 这是刻意的：Psych 本身只认「当前模组 + `runsGlobally` 模组 + `mods/` 根」，否则 A 模组的 `stages/`、`scripts/` 会在 B 模组的歌里生效。
- 所以想让一个模组「对所有歌生效」，要么在 `pack.json` 写 `"runsGlobally": true`，要么把文件放进 `mods/` 根目录。
- 角色 JSON 里的 `image` 写图集相对路径（不含 `images/`），实际解析交给 `Paths`。
- `mods/` 根目录下直接放的 `scripts/x.lua` 不属于任何模组（`mods/` 根没有 mod 身份），别把全局脚本丢在那里。

**Psych 角色 JSON 常用字段**（`PsychModHandler` 读这些）：

| 字段 | 说明 |
|---|---|
| `image` | 图集路径，缺省 `characters/<角色名>` |
| `position` | 舞台坐标偏移 `[x, y]` |
| `camera_position` | 相机偏移 `[x, y]` |
| `scale` | 缩放，缺省 `1` |
| `flip_x` | 水平翻转 |
| `no_antialiasing` | 像素角色（等价于 V-Slice 的 `isPixel`） |
| `sing_duration` | 唱歌动画时长，缺省 `4` |
| `dance_every` | 待机频率；有 `danceLeft`/`danceRight` 动画时缺省 `1`，否则 `2` |
| `healthicon` | 血条图标名，缺省 = 角色名 |
| `healthicon_scale` | 图标缩放 |
| `healthbar_colors` | 血条颜色 `[r, g, b]`，写在玩家/对手各自的 JSON 里，两端独立取值 |
| `animations` | 动画列表，**必需**，一条都没有会报 `declares no animations` 并跳过该角色 |

**Psych 舞台 JSON 常用字段**：`directory`（图集目录）、`defaultZoom`、`isPixelStage`、角色位置与缩放、`objects`、`hide_girlfriend`。字段与 Psych 完全一致。

### 5.4 编码

- 所有文本文件用 **UTF-8**。
- **不要带 BOM**：hscript 与 Lua 5.1 的词法器不认 `U+FEFF`，整份脚本会一行都不执行（引擎现在会在多处剥一次 BOM 兜底，但别指望它）。JSON 带 BOM 可以（解析器会剥离），脚本不要带。

---

## 6. 脚本放哪里

### 6.1 Psych（Lua）

加载顺序（`PsychLuaManager.loadSongScripts()`）：

| 顺序 | 路径 | 说明 |
|---|---|---|
| 1 | `scripts/*.lua` | 全局脚本，来自 `runsGlobally` 模组与 `mods/` 根 |
| 2 | `stages/<舞台id>.lua` | 该歌所用舞台 |
| 3 | `characters/<角色id>.lua` | 该歌出场的每个角色 |
| 4 | `custom_notetypes/<音符类型>.lua` | 只在谱面真的用到该类型时加载 |
| 5 | `custom_events/<事件名>.lua` | 只在谱面真的用到该事件时加载 |
| 6 | `data/script.lua` | 所有歌共用的脚本 |
| 7 | `data/<歌曲目录>/*.lua` | 该歌自己的脚本，**最后加载** |

回调名与 Psych 一致：`onCreate` `onCreatePost` `onUpdate` `onUpdatePost` `onStepHit` `onBeatHit` `onSectionHit` `goodNoteHit` `opponentNoteHit` `noteHit` `noteMiss` `onEvent` `onGameOver` `onEndSong` 等。

### 6.2 V-Slice（HScript）

`HScriptScriptManager` 扫描的路径（扩展名认 `.hx` `.hscript` `.hsc` `.hxs` `.hxc`）：

| 类别 | 路径 |
|---|---|
| 全局 | `data/global/`、`scripts/` |
| 曲目 | `songs/<歌曲目录>/scripts/`、`songs/<歌曲目录>/scripts/<难度>/`、`data/<歌曲目录>/`、`scripts/songs/<歌曲id>.hx` |
| 舞台 | `data/stages/<id>`、`stages/<id>`、`scripts/stages/<id>` |
| 角色 | `characters/<角色id>` |
| 音符类型 | `data/notes/<类型>`、`custom_notetypes/<类型>` |
| 事件 | `data/events/<事件名>`、`custom_events/<事件名>` |

注意：`data/scripts/` 目录**只被模组菜单计数**，不会被 `HScriptScriptManager` 扫描执行。要放全局 HScript 就放 `data/global/`。

HScript 里的回调名与 Lua 完全一致，两者共用同一个派发入口。hscript 的函数是单参数闭包（`function(args:Array<Dynamic>)`），写脚本时按普通 Haxe 函数写即可，实参由引擎在调用侧展开。

---

## 7. 构建 / 打包 / 启用 / 排查

### 7.1 打包成 zip

模组就是**一个文件夹**。发布时把这个文件夹压成 zip：

```
我的模组-v1.0.0.zip
└── 我的模组/           ← 顶层就是模组文件夹本身
    ├── _polymod_meta.json   （或 pack.json）
    ├── data/
    └── ...
```

- **不要把文件夹里的内容直接压到 zip 根**，否则玩家解压后会在 `mods/` 下散落一堆 `data/`、`images/`。
- **不要压成「zip 里再套一层 zip」**。
- 引擎**只扫描文件夹，不读 `.zip`**。玩家下载后必须先解压，把解压出来的文件夹整个放进 `mods/`（见 [`INSTALLING_MODS.md`](./INSTALLING_MODS.md)）。
- 别把 `.git/`、PSD/FLP 工程文件、`backup/` 之类打进去，会显著拖慢启动扫描。

### 7.2 `mods/` 在哪

| 平台 | 位置 |
|---|---|
| Windows / Linux 桌面（release 与 debug 都是） | 可执行文件同级的 `mods/`，例如 `export/release/windows/bin/mods/` |
| macOS debug 构建 | 仓库根的 `example_mods/` |
| macOS 发布版 | `Funkin.app/Contents/Resources/mods` |
| Android（优先级 1） | `/storage/emulated/0/.Microengine/mods`，需要「所有文件访问」权限 |
| Android（优先级 2） | `Android/data/<包名>/files/mods` |
| Android（优先级 3） | `applicationStorageDirectory/mods`（私有目录，最后兜底） |
| iOS | 「文件」App → `On My iPhone` → `Friday Night Funkin` → `mods` |

桌面端启动时会打印 `[PolymodHandler] Using the mods folder "<路径>"`，模组菜单里也直接显示真实路径 —— 不确定就照那里看。

工程仓库里的 `example_mods/` 是一组示例模组，把其中某个文件夹**复制**到上面那个 `mods/` 目录即可。

### 7.3 启用 / 禁用：放 `mods/`，不是 `.disabled-mods/`

**引擎只扫描 `mods/`**。仓库根有个 `.disabled-mods/` 目录，那是人工「先挪出去、别让引擎看见」的存放处（本仓库用它放冒烟测试模组），**引擎不会读它**，也没有任何代码引用这个名字。

所以：

- 想让模组生效 → 放进 `mods/` 并启用。
- 想让它不生效 → 用下面的启用列表，**不要靠移动文件夹**（`mods/` 之外的内容游戏完全看不到）。

启用方式有两种：

- **游戏内**：模组菜单里逐个开关，改完可能需要重启。
- **文件方式**：`mods/modsList.txt`，每行 `目录名|1`（启用）或 `目录名|0`（禁用）：

```
我的模组|1
别人的模组|0
```

  - **行序就是加载顺序**：两个模组有同名文件时，**排在后面的覆盖前面的**（Polymod 按 `dirs` 顺序依次覆盖，最后一个命中的胜出）。想让自己的模组压过别的模组，就把它往下挪。
  - 新丢进 `mods/` 的模组会自动被启用，不需要手动加行。
  - 一个都没有启用时，存档里会记一个 `polymod:none` 哨兵，表示「全部禁用」。

### 7.4 排查：先看这三行日志

启动日志里依次会看到：

```
[ModRegistry] Scanned 3 mod(s) in 12ms.
[ModRegistry] Formats: Psych 1, V-Slice 1, MicroMod 1
[PolymodHandler] Loading 2 mod(s): 我的模组,别人的模组
```

- `Formats:` 那行告诉你**每个模组被认成了什么**。自己的模组完全没出现 → 目录放错了（不在 `mods/` 下，或者套了一层多余文件夹）。
- `[PolymodHandler] No mods installed in "<路径>", nothing to load.` → `mods/` 是空的，或者你看的不是引擎真正在读的那个目录（见 7.2）。
- `[PolymodHandler] <N> mod(s) installed but none enabled, loading no mods.` → 全被关掉了。

常用日志关键字：

| 关键字 | 含义 |
|---|---|
| `[ModRegistry] Formats:` | 各格式计数 |
| `[PolymodHandler] Loading N mod(s)` | 本次真正加载了哪些 |
| `[PolymodHandler] Mod scan took Nms` | 扫描耗时（模组太多会明显变慢） |
| `[PsychModHandler] Skipping disabled Psych mod` | 被禁用的 Psych 模组 |
| `[PsychModHandler] 音轨未找到` | 伴奏/人声文件名不对，后面会列出候选名 |
| `[PsychLuaManager]` / `psychlua.log` | Lua 脚本加载与运行时错误（日志文件在 exe 旁边） |
| `[HScript] ... parse error` | HScript 语法错误，常见于文件带 BOM |

### 7.5 常见失败原因

| 现象 | 原因 |
|---|---|
| 模组菜单里根本看不到 | 文件夹套了一层（`mods/我的模组/我的模组/...`）；或放在 `mods/` 外面；或格式是 zip 没解压 |
| 模组显示「未安装」/ 认不出 | 缺 `_polymod_meta.json` / `pack.json`，且内容也探测不出 Psych 特征 |
| 模组的图全是空白 | V-Slice 模组的 `_polymod_meta.json` 里 `api_version` / `mod_version` 不合法，Polymod 整包拒绝加载 |
| 歌在菜单里但没有谱面 | 谱面文件名不符合第 4 节的优先级；或谱面被当成 `-metadata.json` 排除了 |
| 切难度谱面没变 | 多难度目录里文件名无法被难度识别（见第 4 节的反向拦截） |
| 歌能进但没声音 | `Inst.ogg` 名字/位置不对，看 `音轨未找到` 那行的候选列表 |
| 角色不可见 | 图集路径大小写不一致；或角色 JSON 没有 `animations` |
| 血条一直是红绿 | 角色 JSON 里没写 `healthbar_colors`，或写在了另一侧的角色 JSON 里 |
| 脚本一行都不执行 | 文件带 BOM，或目录不在第 6 节列出的路径里 |
| 改完文件没生效 | 热重载（`F5`）不重置谱面与歌曲脚本，重启游戏最稳 |

---

## 8. 发布前检查清单

- [ ] 目录结构符合所选格式，且 `mods/` 下的**第一层就是模组文件夹**
- [ ] `pack.json` / `_polymod_meta.json` 存在，`api_version` 在 `>=0.8.0 <0.9.0` 内，`mod_version` 是合法语义化版本
- [ ] 每个周目文件里的歌名都能找到对应的谱面目录与 `Inst.ogg`
- [ ] 有多难度时，每份谱面文件名都能被第 4 节的规则识别（`<歌>-hard.json` 或 `hard.json`）
- [ ] 所有角色 JSON 都有 `animations`，`image` 指向的图集（`.png` + `.xml`/`.txt`）真实存在且**大小写一致**
- [ ] 所有文本文件是 UTF-8 **无 BOM**，JSON 能正常解析（`python -m json.tool <文件>` 一跑便知）
- [ ] 脚本放在第 6 节列出的路径里，回调名拼写正确
- [ ] 在干净环境下（把 `mods/` 里其他模组先移走）启动一次：`Formats:` 那行能看到自己的模组，Freeplay / 故事模式能进歌，音符、音频、角色、背景都正常
- [ ] 关掉再打开一次游戏，确认第二次启动仍然正常（此时引擎已生成 `_polymod_meta.json`，格式判定不能变）
- [ ] zip 里没有 `.git/`、工程文件、临时备份；顶层只有模组文件夹
- [ ] 附一份 `README.md`（安装方法、需要的引擎版本、已知问题）
