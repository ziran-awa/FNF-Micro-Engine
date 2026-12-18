# AssetsMod（资源扩展包）格式

> **现状（2026-11-20 起）**：资源扩展已经**并入**基础内容包 —— 现在只装一个 `mods/basegame/`，
> 所有周 / 曲目 / 角色 / 舞台 / 贴图 / 视频都在里面，判据是 `basegame.json`。
> 见 [`BASE_GAME_PACK.md`](./BASE_GAME_PACK.md)。
>
> 原先按周拆分的 8 个 `assetsmod-week*` 已合并进去，内置索引 `assets/preload/data/assetsmods.json`
> 已删除，`mods/` 下不再有 `assetsmod-*` 目录。
>
> **本文档保留的原因**：`assetsmod.json` 这套格式仍然完全可用，用于将来单独发布的扩展包
> （例如某个周的高清角色重制版）。下面关于「当前 8 个包 / 46 个角色 / 35.6 MB」的段落属于历史记录。

本引擎支持的**第四种**模组格式，和 Psych（`pack.json`）、Codename（无元数据）、V-Slice（`_polymod_meta.json`）
并列，纪律也跟它们一样：目录叠进 Polymod 资源池，不写代码、不跑脚本，只提供**角色数据 + 角色图集**。

用途：把 `assets/` 里「只有某一周用得到」的角色拆成按周的资源包，让玩家按需安装。
没装的周不可玩（缺角色数据），**其余周完全不受影响**，而且游戏照常启动、主菜单照常进。

---

## 1. 一条铁律：必备资源不许进包

跑游戏**必须有**的东西永远留在内置 `assets/`，任何一个包都不许提供、也不许覆盖：

| 类别 | 具体 |
| --- | --- |
| UI | 所有界面图集、字体（`Atlas.ttf` / MiSans）、HaxeUI 皮肤 |
| 角色选择 / Freeplay | 角色图标（health icons）、胶囊、歌曲数据、`data/players/*.json` |
| 舞台 / 背景 | `shared/images/stages`、`shared/data/stages`、周列表 `weeks/*.json` |
| 引擎数据 | `data/assetsmods.json`（本格式的内置索引）、设置、存档 |
| 核心角色 | `bf` / `dad` / `gf` 及其全部变体（`bf-christmas`、`gf-dark`、`dad` …，共 13 个） |

包只允许出现两类内容：

```
assetsmod-week3/
├── assetsmod.json          # 清单（本格式的判据）
├── _polymod_meta.json      # Polymod 加载门槛，引擎自动生成
├── _polymod_icon.png       # 可选
├── README.md               # 可选
├── data/
│   └── characters/         # 只能有角色 JSON
└── shared/
    └── images/
        └── characters/     # 只能有角色图集
```

`AssetsModHandler.validatePack()` 会按这个白名单检查（多一个目录就报一条日志），
`validateInstalledPacks()` 在启动的「加载模组…」步骤末尾跑一遍。违规**不拦截加载**，只写日志给做包的人看。

---

## 2. `assetsmod.json`

```json
{
  "format": "assetsmod",
  "formatVersion": 1,
  "id": "week3",
  "week": "week3",
  "name": "第 3 周 · 扩展角色",
  "author": "Micro Engine",
  "version": "1.0.0",
  "description": "按周拆分的角色资源包，提供：pico、pico-christmas…。不含 UI / 角色选择 / 舞台等必需资源。",
  "essential": false,
  "characters": ["pico", "pico-christmas", "pico-dark", "pico-holding-nene", "pico-pixel"],
  "requires": []
}
```

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| `format` | ✅ | 必须是 `assetsmod`。**这就是唯一判据** —— 文件存在即判为本格式，写错则整个包被忽略 |
| `formatVersion` | | 目前 1 |
| `id` | ✅ | 包 id，索引里的 `id` 要和它一致 |
| `week` | ✅ | 归属周（`week2` … `week7`、`weekend1`、`sserafim`）。一个包只能属于一周 |
| `name` | | 显示名；缺省用 `id` |
| `author` / `version` / `description` | | 显示用 |
| `essential` | | 恒为 `false`。写成 `true` 也会被忽略：必需资源不许进包，这条不让配置推翻 |
| `characters` | ✅ | 本包提供的角色 id（`data/characters/<id>.json`）。引擎用 `ownerPack()` 反查、用 `explainMissingCharacter()` 报缺口 |
| `requires` | | 依赖的**其它包**（同图集归属，见第 4 节） |

### 引擎怎么认它

`ModRegistry.readMod()` **第一件事**就是找 `assetsmod.json`：

```haxe
var assetsModPath:Null<String> = fileIn(dirName, ASSETS_MOD_METADATA);
if (assetsModPath != null) return readAssetsMod(dirName, assetsModPath);
```

顺序不能改。包在第二次启动时会有一份引擎生成的 `_polymod_meta.json`（带 `funkin_generated_for: "AssetsMod"`），
如果先判 V-Slice，同一个包下次就会被读成 V-Slice。

---

## 3. 内置索引 `assets/preload/data/assetsmods.json`

角色本体已经不在内置资源里了，所以「**本该有谁**」必须单独记一份，否则引擎没有任何依据告诉玩家缺了什么。

```json
{
  "version": 1,
  "packs": [
    { "id": "week3", "dir": "assetsmod-week3", "week": "week3", "name": "第 3 周 · 扩展角色",
      "essential": false, "characters": ["pico", "…"], "requires": [] }
  ]
}
```

这份文件**必须内置**（`Paths.json('assetsmods')` 读它）。它和包清单的关系：

- 索引 = 世界的真相（哪些周本该有谁）
- 包清单 = 实际装了谁
- `AssetsModHandler.packs()` 把两者叉乘，得出 `installed` / `enabled` 状态

### 缺包时的表现

- `CharacterData.fetchCharacterData()` 解析失败 → 调 `explainMissingCharacter(charId)`，日志里分三种情况：
  - 「需要安装资源包 `<dir>`（第 N 周）」—— 没装
  - 「资源包 `<dir>` 已安装但被禁用」—— 装了就关掉了
  - 「资源包 `<dir>` 里没有 `<id>.json`」—— 包装了但缺文件
- 启动的「解析角色与模块…」阶段调 `reportMissingPacks()`：**只弹一条** WARNING toast（8 个包全缺也只弹一条），逐包明细走 `trace`

---

## 4. `requires` 的语义

`A.requires = ["B"]` 读作：**A 里某些角色用到的图集，实际文件在 B 里**。
它是「同图集归属」，不是加载顺序（Polymod 本来就全部平铺叠加，没有先后）。

当前实测依赖：

| 包 | 依赖 | 原因 |
| --- | --- | --- |
| `week5` | `week2` | `monster-christmas` 复用 `shared:characters/monster` |
| `weekend1` | `week3` | `pico-playable` 复用 `shared:characters/pico/basic-animations` |

**反向依赖是 bug**：主周（week3）依赖扩展包（weekend1）意味着「不装扩展包，第 3 周就废了」。
这个坑真实发生过 —— 断点续跑时角色 JSON 已经在包里，`apply` 会跳过它的资源解析，`requires` 方向就算反了。
修法是 `deps` / `rebalance` 两个命令**按实际文件位置**重算，而不是沿用上次的推算结果。

---

## 5. 工具：`tools/assetsmod_build.py`

```bash
python tools/assetsmod_build.py plan        # 只算不写：哪一周拿到哪些角色、要搬多少 MB
python tools/assetsmod_build.py apply       # 拆包（先写备份清单，再搬文件）
python tools/assetsmod_build.py verify      # 四项一致性校验
python tools/assetsmod_build.py deps        # 按实际文件位置重算 requires（写回清单 + 索引）
python tools/assetsmod_build.py rebalance   # 把仍在内置资源/别的包里的图集归位（--dry 看计划）
python tools/assetsmod_build.py deploy      # 复制到运行时 mods 目录
python tools/assetsmod_build.py restore <备份目录>
```

`rebalance` 是**幂等**的：干净状态下再跑就是「归位 0 个条目」。
`--with-scripts` 会让它连「角色脚本里硬编码的图集」一起归位，默认关闭 —— 那些素材经常被两周共用
（`pico-dark.hxc` 与 `pico-playable.hxc` 都引用 `NeneKnifeToss`），硬搬会把同一个目录拆到两个包里，
在大小写敏感的 Android 上直接解析不到。要动先 `--dry --with-scripts` 看清单。

### 归属算法（`plan`）

1. 扫 `assets/shared/data/weeks/*.json` 得到每首歌，读**基础谱面** `data/songs/<song>/<song>-metadata.json`
   里的 `player1` / `player2` / `gfVersion`，**第一次登场**的那一周就是它的家。
2. `bf` / `dad` / `gf` 及其 `bf-` `dad-` `gf-` 前缀变体直接跳过（核心角色，不进包）。
3. 没在基础谱面出现的变体：先看**变体谱面**（`<song>-metadata-<variant>.json`，如 `stress-metadata-pico.json`）
   点了名没有 → 归到那一周；再兜底用**家族前缀**（`pico-pixel` → `pico` 的周）。
   变体谱面优先级更高：`pico-holding-nene` 长得像 `pico`，但只有周末曲的 `stress` 用得到，归 `weekend1`。
4. 角色 JSON 里的 `assetPath` 解析出实际文件，**每个文件只归第一个用到它的包**，后来者记 `requires`。

### `verify` 查什么

1. 内置 + 包内每一份角色 JSON 的 `assetPath` 都能解析到文件或目录（带库前缀的 `week7:` 只认内置）。
2. 包清单、内置索引、包内实际文件三方对齐（不能声明了没有、也不能有文件没声明、同一个角色不能进两个包）。
3. 所有谱面引用的角色都能在内置或某个包里找到。
4. 内置 `data/characters/` 里不能残留已经拆出去的角色。

### 备份与回滚

`apply` / `rebalance` 都往 `_assetsmod_backup/<时间戳>/` 写 `manifest.json` **和文件副本**，
并且**先写清单再动文件**（早期版本清单最后才写，中途断掉就再也还原不了）。

```bash
python tools/assetsmod_build.py restore _assetsmod_backup/20261120-201824
```

`restore` 只补缺失文件，不覆盖已存在的。

### 两个运行时 mods 目录

`deploy` 一次写两处，因为 release 和 debug 读的不是同一个目录：

| 构建 | 运行时 mods 目录 | 原因 |
| --- | --- | --- |
| release | `export/release/windows/bin/mods/` | 跟 exe 同目录 |
| debug | `example_mods/` | `REDIRECT_ASSETS_FOLDER` 指仓库根 |

仓库根的 `mods/` 只是**源**，`deploy` 负责分发。

---

## 6. 现状（2026-11-20）

内置只剩 13 个角色（`bf` 家族 8 + `dad` + `gf` 家族 4），其余 46 个角色分在 8 个包里，合计 35.6 MB：

| 包 | 角色数 | 体积 | requires |
| --- | --- | --- | --- |
| `assetsmod-week2` | 3 | 1.5 MB | — |
| `assetsmod-week3` | 5 | 5.7 MB | — |
| `assetsmod-week4` | 1 | 2.3 MB | — |
| `assetsmod-week5` | 2 | 0.4 MB | `week2` |
| `assetsmod-week6` | 3 | 0.1 MB | — |
| `assetsmod-week7` | 4 | 1.3 MB | — |
| `assetsmod-weekend1` | 9 | 14.8 MB | `week3` |
| `assetsmod-sserafim` | 6 | 9.4 MB | — |

改完资源后必须 `lime update windows` / `lime update windows -debug` / `lime update android`
刷新 `ManifestResources.hx`，否则拆走的资源还会被打进 exe。

### 还留在内置的「角色相关」散图

`assets/shared/images/characters/` 里还有一批不属于任何角色 `assetPath` 的散装图集
（`Pico_Death`、`BFCheer`、`mom_dad_christmas_assets`、`tankmanCaptain`、`abot` / `abotPixel` …）。
它们是被**代码或脚本硬编码**加载的，分三类，**故意不搬**：

| 类别 | 例子 | 为什么留着 |
| --- | --- | --- |
| 内置功能在用 | `abot` / `abotPixel` | `source/funkin/audio/visualize/ABotVis.hx` 的音频可视化器素材，跟角色无关 |
| 舞台脚本在用 | `tankmanCaptain` / `monsterChristmas` | 由 `stages/*.hxc` 加载，舞台本身是必备资源 |
| 多周共用 | `NeneKnifeToss`（`pico-dark.hxc` + `pico-playable.hxc`） | 搬进任一包都会让另一周多一个强依赖，且会把一个目录拆到两个包里 |

它们体积很小，且「不装包 → 该周不可玩」这条不变量已经成立，所以优先保证不出现
「装了这个包反而让别的周报错」。

---

## 7. 做一个新包

1. 在 `mods/assetsmod-<id>/` 建目录，写 `assetsmod.json`（`format` 必须是 `assetsmod`）。
2. 角色 JSON 放 `data/characters/<id>.json`，图集放 `shared/images/characters/...`。
   **路径与内置资源同构** —— 角色 JSON 里的 `assetPath` 一个字都不用改，`Paths.getPath()` 先查 `shared` 库再查 `preload`。
3. 在 `assets/preload/data/assetsmods.json` 的 `packs` 里登记（否则缺包提示是空的）。
4. `python tools/assetsmod_build.py verify`，再 `deploy`。

### 常见坑

- **`_polymod_meta.json` 不用自己写**：引擎在 `ModRegistry.ensureVSliceMetadata()` 里生成，手写反而容易被
  `funkin_generated` 标记覆盖。
- **包里放 `pack.json`** → 会先被判成 Psych 模组，整个包按 Psych 的规则解释（脚本、`characterList` 全生效），
  AssetsMod 的字段就白写了。
- **`week7:erect/cutscene/tankmanEnding` 这种带库前缀的 `assetPath`** 用的是整周独立资源库（`addAssetLibrary`），
  拆包时**不能搬**，搬了 GameOver 过场就黑屏。
- **同一个图集被两周共用**（`pico/basic-animations`、`monster`）：文件只放一个包，另一个包记 `requires`。
  两边各拷一份会让 Polymod 的覆盖顺序变成不确定行为。
