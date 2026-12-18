# BaseGame（基础内容包）

> 一句话：**引擎内置，内容整包**。可执行文件里只有引擎与 UI；所有周、曲目、角色、舞台、贴图、
> 过场视频都在 `mods/basegame/` 里。缺这个包，游戏照样启动到主菜单，只是没有歌可玩。

这是本引擎自有的**第五种**目录格式（前四种：Psych `pack.json`、V-Slice `_polymod_meta.json`、
Codename 无元数据、AssetsMod `assetsmod.json`），判据是 `basegame.json`。

---

## 1. 分层：谁能缺，谁不能缺

| 层 | 内容 | 在哪 | 缺失后果 |
| --- | --- | --- | --- |
| 引擎 | 可执行文件、State 机、音频/渲染/输入、模组加载 | 二进制 | —— |
| UI / 引擎资源 | 界面图集、字体（MiSans）、HaxeUI 皮肤、音符皮肤、原版图标（`vanillaicons`）、shader、主菜单素材、游戏脚本 `preload/scripts` | `assets/` 内置 | 游戏打不开，**绝对不许进包** |
| **内容层** | 周、曲目、谱面、音频、角色、舞台、贴图、视频 | `mods/basegame/` | 能启动、能进设置/模组菜单，Freeplay 空并提示 |
| 可选扩展 | 按周拆分的角色包（AssetsMod）、Psych / V-Slice / Codename 模组 | `mods/*` | 对应内容缺失，其余不受影响 |

判据只有一条：**卸载内容包之后，游戏还能不能启动到主菜单**。能 → 它属于内容层；不能 → 必须内置。

---

## 2. `basegame.json`

```json
{
  "format": "basegame",
  "formatVersion": 1,
  "id": "basegame",
  "name": "Friday Night Funkin' · 基础内容",
  "author": "Micro Engine",
  "version": "1.0.0",
  "contentVersion": "1.0.0",
  "contentDescription": "整个游戏的内容层：所有周、曲目、角色、舞台、贴图与过场视频。",
  "essential": false
}
```

| 字段 | 说明 |
| --- | --- |
| `format` | 必须是 `basegame`。**这是唯一判据** —— 文件存在即判为本格式 |
| `id` / `name` / `author` / `version` | 模组菜单显示用 |
| `contentVersion` | 内容版本（与引擎版本解耦，方便单独更新内容） |
| `contentDescription` | 模组菜单里的描述；缺省用内置文案 |
| `essential` | 恒为 `false`。内容包不是必需品 —— 「缺了不能玩」正是它要避免的状态 |

`ModRegistry.readMod()` 里**第一个**判 `basegame.json`，第二个判 `assetsmod.json`，然后才是 `pack.json`
与 `_polymod_meta.json`。顺序不能改：包在第二次启动时会带一份引擎生成的 `_polymod_meta.json`
（`funkin_generated_for: "BaseGame"`），排在后面就会被读成 V-Slice。

---

## 3. 目录布局

**包内相对路径 = 资源 id 去掉 `assets/` 前缀**，与内置资源同构，所以谱面与角色 JSON 里的
`assetPath` 一个字都不用改。

| 包内 | 资源 id | 内容 |
| --- | --- | --- |
| `data/songs/<id>/` | `assets/data/songs/<id>/` | 谱面、metadata、events、dialogue |
| `data/levels/*.json` | `assets/data/levels/*.json` | 周（story 菜单的一章） |
| `data/characters/*.json` | `assets/data/characters/*.json` | 角色定义 |
| `data/stages/`、`data/players/`、`data/notestyles/`、`data/dialogue/`、`data/stickerpacks/` | 同名 | 舞台、可玩角色列表、音符皮肤定义、对话、贴纸包 |
| `shared/images/characters/**` | `assets/shared/images/characters/**` | 角色图集（sparrow / animateatlas / packer） |
| `songs/<id>/Inst.ogg`、`Voices-*.ogg` | 磁盘直读 | 歌曲音频 |
| `videos/**` | `assets/videos/**` | 过场视频 |
| `week1..week7`、`weekend1`、`sserafim`、`tutorial` | `assets/<库>/**` | 整周独立资源库（`week7:erect/cutscene/...` 这类 `assetPath`） |

### 运行时怎么找到它们

| 链 | 机制 |
| --- | --- |
| 数据枚举（周 / 曲 / 角色 / 舞台） | `DataAssets.listDataFilesInPath()` 合并 `Assets.list()` 与 `BaseGameHandler.listDataIds()`（磁盘扫描）。**少了后者，装了包也会是空歌单** |
| 图片（`shared/images`） | `Paths.getPath()` 在 `shared:` 真库查不到时退回合并池 id `assets/shared/<file>` |
| 整周库（`week7:`）/ 视频（`videos:`） | `Paths.getLibraryPath()` 在真库查不到时退回 `assets/<lib>/<file>` |
| 音频 | `Paths.inst/voices` → `songAudioId()` 退回 `assets/songs/<file>`；桌面端还有更靠前的磁盘直读（`PsychModHandler.findSongAudioPath`，会扫所有 mod 的 `songs/<id>/`） |
| 编译期条目表 | `RegistryMacro.listBaseGameEntryIds()` 同时扫 `assets/preload/data/...` 与 `mods/basegame/data/...`，否则内容包里的曲目会被当成「模组内容」 |

---

## 4. 缺包时的行为

| 场景 | 表现 |
| --- | --- |
| 没装 `mods/basegame/` | 启动正常；主菜单 / 设置 / 模组菜单照常可用；点 Freeplay 或 Story 弹一条提示**并停住**，不切界面 |
| 装了但在模组菜单被关掉 | 同上，提示改为「被关掉了，请启用 basegame」 |
| 包在但没曲目数据 | 提示「里面没有找到曲目数据」 |
| 包在、角色在、但一首歌都没有 | 能进 Freeplay，列表为空并画一句提示（`createEmptyHint()`） |
| 包里混进字体 / UI / shader | 只写日志（`validateInstalled()`），不拦加载 —— 卸载包之后才会缺东西，属于「做包的人要修」 |

实现分三层，缺一不可：

1. **启动提示** —— `BaseGameHandler.explainMissing()` 出文案，`reportMissing()` 在 `FunkinPreloader` 的
   「解析角色与模块…」之后只弹**一条** toast（装好了就一句都不弹）。
2. **入口拦截** —— `FreeplayState.hasContent()` 判断「能不能解析出默认可玩角色」，
   `MainMenuState` 的 Freeplay / Story 回调在切界面前先过这一关。**这一步是必需的**：
   `FreeplayState` 的整套 UI 都长在角色上（配色、详情面板、难度列表），构造函数里拿不到角色只能抛异常，
   而异常会一路冒到 `FlxGame` —— 玩家看到的是「点一下 Freeplay，游戏直接消失」，不是提示。
3. **屏内兜底** —— `FreeplayState.createEmptyHint()` 处理「有角色但没歌」。

> 历史坑：早期只做了第 1 层和第 3 层，`throw 'WTH your default character is null?????'` 留在构造函数里，
> 禁用 basegame 后点 Freeplay 必崩。现在这行 throw 还在（作为「有入口漏了守卫」的断言），
> 但抛之前会先把 `explainMissing()` 的原因写进日志。

### 模组菜单里的图标

`mods/basegame/_polymod_icon.png`，120×120，来源 `art/icons/bf-iOS-Default-60x60@2x.png`，
`apply` 时由 `ensure_icon()` 自动复制。

`ModRegistry.iconBytesOf()` 对**非 Psych** 格式只认这一个文件名（Psych 用 `pack.png`），
所以别再加第二个名字。图标放在包根，不进 `data/` 或 `shared/` —— 它不参与 Polymod 的资源合并。

---

## 5. 工具

```bash
python tools/basegame_pack.py plan             # 搬哪些、多少体积、留下什么
python tools/basegame_pack.py apply --dry      # 按真实搬运顺序列一遍
python tools/basegame_pack.py apply            # 迁移（先写清单，再 rename 搬文件）
python tools/basegame_pack.py verify           # 一致性检查
python tools/basegame_pack.py restore <备份目录>
python tools/basegame_pack.py deploy --link    # junction 到运行时 mods 目录（不复制 1GB）
```

- **同盘 rename**：默认不复制备份，只写清单（`_basegame_backup/<时间戳>/manifest.json`）。
  1.1GB 内容照「先复制再删」做要几分钟 + 双倍空间；清单里有每个条目的 `src` / `dst` / `restoreTo`，
  可以逐个搬回。要真备份加 `--copy-backup`。
- `restore` 会把内容搬回内置路径（含被合并进来的 AssetsMod 角色），并把 `assetsmods.json` 还原。
- `deploy` 用 `mklink /J`，不占空间、不需要管理员权限；不加 `--link` 才复制。

### `verify` 检查什么

1. 结构：`data/levels`、`data/songs`、`data/characters`、`shared/images/characters`、`songs`、`videos` 都在。
2. 周 → 曲目 → 谱面 / 音频：每首歌都有默认难度谱面与音频目录（列在 `EMBED_SONGS_AUDIO` 的除外）。
3. 角色：每份角色 JSON 的 `assetPath` 能在包内或内置资源里解析到。
4. 引擎侧清单仍在（`assets/fonts`、`assets/preload/images`、`assets/preload/scripts`、`assets/shared/images/ui`…）。
5. 内置资源不再残留内容层（`data/songs`、`assets/songs`（除嵌入音频）、`weekN`…）。
6. `_polymod_icon.png` 在不在（缺了只是「提示」不是「问题」—— 图标不影响能不能玩）。

---

## 6. 构建注意

内容层搬走之后，`project.hxp` 里那些硬列的资源路径会指向不存在的目录，`lime update` 会直接失败：

- `configureAssets()` 用 `addContentAssetPath()` 包一层：目录不存在就跳过并打一行说明，
  库本身仍然 `addAssetLibrary()` 注册（运行时靠合并池与 `Paths` 兜底）。
- `EMBED_SONGS_AUDIO`（当前是 `spaghetti`）里的歌音频是**编进 exe** 的，所以这几首的音频留在
  `assets/songs/`；工具按这份名单跳过它们。要彻底搬走就得先清空该数组。

改完内容必须刷新三端清单，否则拆走的资源还会被打进 exe：

```bash
lime update windows && lime update windows -debug && lime update android
haxe export/release/windows/haxe/release.hxml --no-output
haxe export/debug/windows/haxe/debug.hxml --no-output
haxe export/release/android/haxe/release.hxml --no-output
```

---

## 7. 现状（2026-11-20 迁移后）

| 项 | 值 |
| --- | --- |
| 包体积 | 1137.8 MB |
| 周 | 10（tutorial / week1–7 / weekend1 / sserafim） |
| 曲目 | 28 |
| 角色 | 46 |
| 视频 | 11 |
| 内置剩余 | 字体 54 MB、`preload/images`（UI/音符/图标）、`preload/scripts`、`shared/{music,sounds}`、`shared/images` 的非角色部分、`assets/songs/spaghetti`（嵌入音频） |

上轮的 8 个 `assetsmod-week*` 角色包已经合并进内容包（`data/characters` + `shared/images/characters`），
内置索引 `assets/data/assetsmods.json` 已删除 —— AssetsMod 格式本身仍然支持，用于将来单独的扩展包。

---

## 8. 已知限制

- **整周库不是真库**：`week7:` 这类前缀解析到的是合并池 id，靠 `Paths.getLibraryPath()` 兜底。
  同一路径既在内置库又在包里时，**内置优先**（先查真库）。
- **`videos/` 是双层的**：`assets/videos/videos/*.mp4`，包里也是 `videos/videos/*.mp4`，
  所以兜底 id 是 `assets/videos/videos/x.mp4`，与 `Paths.videos()` 的拼法一致。
- **内容包只有一个**：装了两个时取第一个启用的，其余在模组菜单照常列出但不参与加载（日志会警告）。
- **无法运行期验证**：本仓库约定 AI 不启动游戏，所以「能编译 + 结构自洽」是这里的验收上限；
  音频/视频的实际播放需要在真机上点一遍。
