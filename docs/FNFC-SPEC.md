# .fnfc 文件规范

*更新于 2024-04-29*

- 清单（manifest）版本：`1.0.0`
- 元数据版本：`2.2.2`
- 谱面数据版本：`2.0.0`

## 简介

本文档描述 Friday Night Funkin' 谱面编辑器中用于保存与读取谱面的 FNFC 文件格式结构。它的目的是重构游戏存储关卡的方式 —— 原本的格式既笨重又很难扩展。

FNFC 文件保存了为谱面署名与编辑所需的全部文件，其中也包括相关音频文件，非常适合谱师之间协作。

## 概览

Friday Night Funkin' 的谱面使用了「变体（variation）」这一概念：变体是一组共享同一套玩法数据的难度。这样做是为了避免大量冗余；

如果一首歌的某个难度应当与另一个难度拥有相同的事件，这两个难度就该放在同一个变体里（例如 Normal 与 Hard）。如果一首歌的某个难度需要与基础变体不同的事件、角色、舞台或音乐（包括伴奏与人声），就应当使用另一个变体。歌曲的难度默认从 `default` 变体开始。

一个例子是 Erect 与 Nightmare 难度。它们定义在另一个变体里，因此可以使用与基础变体不同的事件和音乐。

谱面编辑器通过查询 `default` 变体元数据文件里的 `playData.songVariations` 键，得知当前谱面文件里有哪些变体可用。

谱面数据本身拆成两个文件。`<songid>-metadata.json` 应当包含游戏在 Freeplay 等菜单里显示一首歌所需的全部信息，包括但不限于歌名、曲师与 BPM。`<songid>-chart.json` 只应包含该变体下每个难度的音符数据，以及该变体的事件数据。这样游戏启动时可以先解析并缓存所有可用歌曲的元数据供菜单使用，而把体积较大的谱面数据留到真正游玩那份谱面时再加载。

注意：游戏本身并不以 FNFC 文件的形式存储自己的歌曲，而是把 `metadata.json`、`chart.json` 与 `.ogg` 文件分开存放。

另请注意：这些文件里可能包含一些功能尚未在游戏内完整实现的值。

## 文件内容

FNFC 文件就是标准 ZIP 文件，包含以下内容：

- `manifest.json`：该文件只含最少的信息，以减少解析谱面文件时的工作量。
- `Inst.ogg`：`default` 变体的歌曲伴奏。
- `Inst-<instid>.ogg`：*（可选）* 可使用的替代伴奏。
- `Voices-<charid>.ogg`：*（可选）* 指定角色在 `default` 变体下的人声轨。
- `Voices-<charid>-<variation>.ogg`：*（可选）* 指定角色在替代变体下的人声轨。
- `<songid>-metadata.json`：`default` 变体的歌曲元数据。
- `<songid>-metadata-<variation>.json`：*（可选）* 替代变体的歌曲元数据。
- `<songid>-chart.json`：`default` 变体的歌曲谱面数据。
- `<songid>-chart-<variation>.json`：*（可选）* 替代变体的歌曲谱面数据。

## 各类文件

注意：每个组成文件都带有各自独立的[语义化版本](https://semver.org/)号，游戏解析时遵循该版本号。新增功能（且向后兼容）应当用 `1.x.0` 的变化表示，破坏性改动应尽量少，并用 `x.0.0` 的变化表示。

### manifest.json

`manifest.json` 是 JSON 格式的文本文件，包含一个对象，键如下：

- `version`：清单文件的语义化版本字符串。
- `songId`：本谱面对应的歌曲 ID。用于让谱面编辑器方便地推断 `metadata` 与 `chart` 文件的正确文件名。

#### manifest.json 示例

```jsonc
{
  "version": "1.0.0", // 语义化版本字符串。
  "songId": "dadbattle" // 歌曲 ID。
}
```

### Inst.ogg

OGG 容器格式、Vorbis 音频编码的音频文件。

该文件是必需的。缺少伴奏轨的谱面文件会被视为无效。

该文件用作歌曲的默认伴奏。

### Inst-<instid>.ogg

OGG 容器格式、Vorbis 音频编码的音频文件。

如果任何变体都没有指定替代伴奏，则该文件是可选的。

该文件用作歌曲的替代伴奏。通过当前变体元数据文件里的 `playData.characters.instrumental` 键来指定。

### Voices-<charid>.ogg

OGG 容器格式、Vorbis 音频编码的音频文件。

该文件是可选的。游戏会去找指定文件，缺失时忽略。

该文件用作歌曲的角色人声轨。游戏会找并播放玩家的人声轨（使用当前变体元数据文件里 `playData.characters.player` 键指定的 ID）与对手的人声轨（使用 `playData.characters.opponent` 键指定的 ID）。

### Voices-<charid>-<variation>.ogg

OGG 容器格式、Vorbis 音频编码的音频文件。

该文件是可选的。游戏会去找指定文件，缺失时忽略。

该文件用作指定变体下歌曲的角色人声轨。游戏会用与默认变体的 `Voices-<charid>.ogg` 相同的 JSON 键去找并播放玩家与对手的人声轨，同时套用当前变体 ID。

### <songid>-metadata.json

`<songid>-metadata.json` 是 JSON 格式的文本文件，描述该歌曲 `default` 变体的元数据。键如下：

- `version`：元数据文件的语义化版本字符串。
- `songName`：歌曲的可读名称，字符串。
- `artist`：歌曲的可读曲师，字符串。
- `timeFormat`：时间格式。将来会允许谱面文件以分数的「拍」与「步」来定义 BPM 变化、音符数据或事件数据的时间戳，但目前唯一支持的值是字符串 `"ms"`。
- `timeChanges`：Song Time Change 对象数组。注意至少要有一个 Song Time Change 对象，且其时间戳为 `0`。
- `playData`：Song Play Data 对象。
- `offsets`：Song Offset Data 对象。
- `generatedBy`：创建谱面时写入的字符串。只应用于调试，游戏不应读取或使用它。若元数据或谱面数据出问题，自定义引擎应修改 `Constants.hx` 以保证该值唯一。

Song Time Change 对象的键如下：
- `t`：BPM 变化的时间戳，单位毫秒，浮点数。
- `bpm`：新的歌曲速度，单位 BPM（每分钟拍数），浮点数。
- `n`：*可选* 拍号分子，整数。默认 `4`。
- `d`：*可选* 拍号分母，整数。应当始终为 2 的幂。默认 `4`。
- `bt`：*可选* 每拍的细分（beat tuplets）。定义每拍被切成多少步。默认 `[4, 4, 4, 4]`

Song Play Data 对象的键如下：
- `album`：Freeplay 菜单里显示的专辑 ID，字符串 ID。
- `previewStart`：Freeplay 菜单里试听该曲目的起始时间戳，单位毫秒，浮点数。
- `previewEnd`：Freeplay 菜单里试听该曲目的结束时间戳，单位毫秒，浮点数。
- `ratings`：映射对象；每个键是一个难度 ID，每个值是一个供 Freeplay 显示的整数难度评级。
- `songVariations`：该歌曲拥有的变体 ID 字符串数组。对列表里的每个变体 ID，游戏都会去读 `<songid>-metadata-<variationid>.json` 与 `<songid>-chart-<variationid>.json`。
- `difficulties`：该歌曲可玩难度的字符串数组。列表里的难度会在游戏内提供给玩家，不在列表里的难度会被忽略。
- `characters`：Song Character Data 对象。
- `stage`：本谱面使用的舞台，字符串 ID。
- `noteStyle`：本谱面使用的音符皮肤，字符串 ID。

Song Character Data 对象的键如下：
- `player`：使用的玩家角色，字符串 ID。
- `girlfriend`：使用的女友角色，字符串 ID。
- `opponent`：使用的对手角色，字符串 ID。
- `instrumental`：使用的伴奏 ID。默认空字符串，即使用 `Inst.ogg`
- `altInstrumentals`：

Song Offset Data 对象的键如下：

#### <songid>-metadata.json 示例

```jsonc
{
  "version": "2.2.2", // 语义化版本字符串
  "songName": "DadBattle", // 可读的歌名
  "artist": "Kawai Sprite", // 曲师
  "timeFormat": "ms", // 使用的时间格式
  "timeChanges": [{ // BPM 变化列表。至少一条。
    "t": 0, // BPM 变化的时间戳，单位毫秒。
    "bpm": 180 // 目标 BPM。
  }],
  "playData": {
    "album": "volume1", // Freeplay 里显示的专辑。
    "previewStart": 0, // 试听起始时间（ms）
    "previewEnd": 15000, // 试听结束时间（ms）
    "ratings": { // 每个难度的评级数据
      "easy": 1, // Easy 难度评级
      "normal": 3, // Normal 难度评级
      "hard": 5 // Hard 难度评级
    },
    "songVariations": [ // 可用的变体文件。
      "erect" // 表示存在 dadbattle-metadata-erect.json。
    ],
    "difficulties": [ // 可用难度。
      "easy",
      "normal",
      "hard"
    ],
    "characters": { // 本变体使用的角色。
      "player": "bf", // Boyfriend
      "girlfriend": "gf", // Girlfriend
      "opponent": "dad" // Daddy Dearest
    },
    "stage": "mainStage", // 第 1 周的舞台。
    "noteStyle": "funkin" // 默认音符皮肤。
  },
  "generatedBy": "EliteMasterEric (by hand)" // 唯一字符串。
}

```

### <songid>-chart.json
`default` 变体的歌曲谱面数据。

### <songid>-metadata-<variation>.json
*（可选）* 替代变体的歌曲元数据。

### <songid>-chart-<variation>.json
*（可选）* 替代变体的歌曲谱面数据。
