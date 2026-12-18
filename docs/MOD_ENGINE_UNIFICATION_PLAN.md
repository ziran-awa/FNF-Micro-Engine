# 统一模组层：同时支持 Psych Engine / V-Slice / Codename

> 结论先说：这不是一次能改完的补丁，而是一条 5 个阶段的重构路线。
> 本文给出**现状盘点、目标架构、每阶段的交付物与验收标准**，按阶段做，每一步都能单独跑起来、单独回滚。
> 一次性推倒重写的结果通常是一个既跑不了 PE 也跑不了 V-Slice 的中间态。

## 1. 现状盘点（实测）

| 部分 | 位置 | 规模 |
|---|---|---|
| Polymod 引导 / 模组目录扫描 | `source/funkin/modding/PolymodHandler.hx` | 928 行 |
| Psych 内容适配（周、曲、角色、图标、血条色） | `source/funkin/modding/PsychModHandler.hx` | 3141 行 |
| Psych Lua API | `source/funkin/modding/psych/PsychLuaApi.hx` | 3622 行 |
| Psych Lua 运行时 | `psych/PsychLuaManager.hx` / `PsychLuaScript.hx` | 2416 / 617 行 |
| 模组注册与元数据生成 | `source/funkin/modding/ModRegistry.hx` | 1106 行 |
| Psych 事件桥 | `psych/PsychEventBridge.hx` | 681 行 |

即：**Psych(PE) 与 V-Slice 两条线已经能跑，Codename 完全是空白**（全仓库没有任何
codename 相关识别代码）。

三个引擎的差异，按「一个 mod 文件夹长什么样」归纳：

| 维度 | V-Slice（Polymod 原生） | Psych Engine (PE) | Codename Engine |
|---|---|---|---|
| 识别文件 | `_polymod_meta.json` | `pack.json` | 无（`mods/` 下每个文件夹都是 mod，按内容判定） |
| 关卡 | `data/levels/*.json` | `weeks/*.json` | `data/weeks/weeks/*.xml` |
| 谱面 | `data/songs/<id>/<id>-chart.json` | `data/<song>/<song>-<diff>.json` | `songs/<id>/charts/<diff>.json`（原生格式另存） |
| 图片 | `shared/images/...` | `images/...` | `images/...` |
| 角色 | `data/characters/*.json`（V-Slice 格式） | `characters/*.json`（PE 格式） | `data/characters/*.xml` |
| 脚本 | `.hxc`（HScript） | `.lua`（LuaJIT） | `.hxc` + `.lua` **并存**，另有 `.hx` 热重载 |
| 舞台 | `data/stages/*.json` | `stages/*.json` + `stages/<name>.lua` | `data/stages/*.xml` |
| 音频 | `songs/<id>/Inst.ogg` | `songs/<id>/Inst.ogg`（同） | `songs/<id>/song/Inst.ogg`（深一层） |

**关键结论**：三者的文件布局差异其实只在「前缀目录」和「元数据文件名」上，真正的分叉在
**脚本运行时**（Lua vs HScript vs 两者并存）。所以统一层应该把「发现/翻译」和「执行」拆开，
而不是给每个引擎写一套平行的巨型 handler。

> 第五种格式：本引擎自有的 **BaseGame**（基础内容包，`basegame.json`）—— 整个游戏的内容层
> （所有周 / 曲目 / 角色 / 舞台 / 贴图 / 视频）收在一个包里，引擎与 UI 内置，
> 缺包时游戏仍能启动到主菜单。详见 [`BASE_GAME_PACK.md`](./BASE_GAME_PACK.md)。
>
> 第四种格式：本引擎自有的 **AssetsMod**（资源扩展包，`assetsmod.json`），只提供角色数据 + 角色图集，
> 用来把「只有某一周用得到」的角色按周拆包。它不走 Psych / V-Slice 的任何翻译逻辑，
> 详见 [`ASSETS_MOD.md`](./ASSETS_MOD.md)。判据必须排在 `_polymod_meta.json` **之前**
> （包在第二次启动时也会有引擎生成的 `_polymod_meta.json`）。

## 2. 目标架构（三层）

```
┌─ Layer 1: Discover ──────────────────────────────────────────┐
│ ModScanner   扫描 mods/ 下每个文件夹，产出 ModDescriptor      │
│               {id, folder, format, title, apiVersion, ...}    │
│ ModFormat    枚举：VSLICE | PSYCH | CODENAME | AUTO           │
└──────────────────────────────────────────────────────────────┘
┌─ Layer 2: Materialize ───────────────────────────────────────┐
│ ModFormatAdapter   interface，每个引擎一个实现：              │
│   cares(descriptor) : Bool                                   │
│   listWeeks() / listSongs() / listCharacters()               │
│   resolveImage(key) / resolveFont(key) / resolveAudio(key)    │
│   buildPolymodOverlay()   ← 把该 mod 映射成 Polymod 能吃的树  │
│                                                              │
│ PsychAdapter / VSliceAdapter / CodenameAdapter               │
└──────────────────────────────────────────────────────────────┘
┌─ Layer 3: Runtime ───────────────────────────────────────────┐
│ ScriptRuntime   interface：LuaRuntime(LuaJIT) / HScriptRuntime│
│   ScriptRuntime.pickFor(descriptor, scriptPath)              │
│ → 现有 PsychLuaApi / PsychHScript 作为这两者的实现            │
└──────────────────────────────────────────────────────────────┘
```

### 2.1 为什么是这个切法

- `PsychModHandler` 现在**同时**干三件事：识别 mod、翻译路径、生成 Polymod 元数据。
  3141 行里有大量 `resolveModFileCase` / `resolveModIconFile` 这类「猜文件在哪」的代码。
  把它们收进 `ModFormatAdapter.resolve*` 之后，猜路径的逻辑只剩一份。
- 运行时不能按引擎切。Codename 的 mod 里 `.lua` 和 `.hxc` 混着放，一个 mod 可能两种都有；
  按「脚本文件后缀」选运行时（`ScriptRuntime.pickFor`）比按「mod 属于哪个引擎」更稳。
- 现有 `PsychLuaApi`（3622 行）**不要动结构**，只把它注册成 `LuaRuntime` 的实现。
  它是这个项目最大的资产，重写等于自杀。

### 2.2 接口草案

```haxe
enum abstract ModFormat(String) from String to String {
  var VSLICE    = 'vslice';
  var PSYCH     = 'psych';
  var CODENAME  = 'codename';
}

typedef ModDescriptor = {
  var id:String;          // 文件夹名
  var folder:String;      // 绝对路径
  var format:ModFormat;
  var title:String;
  var apiVersion:String;  // 引擎自己声明的版本，可能为空
}

interface ModFormatAdapter {
  function cares(descriptor:ModDescriptor):Bool;
  /** 该 mod 提供的周（V-Slice: data/levels，PE: weeks，Codename: data/weeks） */
  function listWeeks():Array<String>;
  function listSongs():Array<String>;
  function listCharacters():Array<String>;
  /** 把 key 映射成该 mod 内的真实文件路径；找不到返回 null。 */
  function resolveImage(key:String):Null<String>;
  function resolveAudio(key:String):Null<String>;
  /** 生成 Polymod 期望的目录树（虚拟 overlay），使 Polymod 能直接加载这个 mod。 */
  function buildPolymodOverlay():Void;
}
```

`ModRegistry` 从此只负责「拿到 descriptor 列表 + 分发 adapter」，不再关心具体路径。

## 3. 分阶段计划

### P0 · 止血与可观测（约 1 天）
- 新增 `ModFormat`、`ModDescriptor`、`ModFormatAdapter` 三个类型骨架，**不接入任何现有逻辑**。
- `ModScanner` 只做扫描与分类，输出到日志（当前有哪些 mod、被判成什么格式、理由）。
- 验收：启动日志能列出全部 mod 及其判定结果；现有 PE / V-Slice mod 行为零变化。

### P1 · 把 Psych 的「猜路径」收进 adapter（约 3–4 天）
- 抽 `PsychAdapter`，把 `PsychModHandler` 里所有 `resolveModFileCase` / `resolveModIconFile`
  / `psychSongModFolder` 调用点改成 `adapter.resolve*`。
- `PsychModHandler` 保留公开 API（Freeplay、HealthIcon、SetHealthIcon 事件都在用），
  内部改成转发到 adapter。
- 验收：双端 `haxe --no-output` EXIT=0；PlayState 头像、Freeplay 图标、血条色三处不回归。

### P2 · 接入 Codename（约 1 周）
- 新增 `CodenameModHandler`（带文件系统）＋ 三个无引擎依赖的转换器
  （`modformat.ChartFormats` / `CodenameCharacterXml` / `CodenameStageXml`）。
- 识别：Codename **没有任何元数据文件**，一律按内容判（`data/weeks/weeks/*.xml`、
  `songs/<id>/charts`、`data/characters/*.xml`、`data/stages/*.xml`）。
- 周／曲／谱面／音频／角色／舞台全部翻译成**现有中间结构**（`PsychWeek` / legacy `SwagSong` /
  `CharacterData` / `StageData`），下游 Story、Freeplay、PlayState、CharacterData、Stage 零改动。
- 脚本：先只接 `.hxc`（走现有 `PsychHScript`），`.lua` 在 P3 再开。
- 验收：放一个真实的 Codename mod 进 `mods/`，能进 Freeplay、能进歌、能显示角色与舞台。
  静态验收：双端 `haxe --no-output` EXIT=0 + `haxe -cp source -cp tools -main VerifyFormats --interp`。

### P3 · 统一脚本运行时（约 1 周）
- 定义 `ScriptRuntime`，把 `PsychLuaManager`（Lua）与 HScript 各自包成一个实现。
- 按**文件后缀**选运行时；同一个 mod 里 `.lua` 与 `.hx` 可以同时存在，事件总线共享
  （现有 `PsychEventBridge` 已经是中央分发点，直接复用）。
- 验收：一个同时含 `.lua` 和 `.hx` 的 mod，两个脚本的 `create` / `update` 都能收到回调。

**实际做法（2026-11-02 落地）**：没有新建 `ScriptRuntime` 接口，因为那要把 3622 行的
`PsychLuaApi` 和每个回调调用点都改一遍，收益全是形式上的。改用的是一条窄缝：
`PsychLuaManager.call()` 是**所有** gameplay 钩子的唯一入口，于是在它前后各加一层转发，
`.hx` 脚本就自动拿到和 Lua 完全相同的回调集合，`PlayState` 一行没动。

- `source/modformat/HScriptPreprocess.hx`（无引擎依赖，可 `--interp` 单测）
  - 剥 `import` / `using` / `package`：标准 hscript 的语法里根本没有 `import`，
    原样喂进去直接 `EUnexpected(flixel)`。
  - **提升顶层 `var`**：`var hp = 100;` → `hp = 100;`。hscript 把顶层 `var` 放进 `locals`，
    而 `Interp.execute()` 一进来就 `locals = new Map()`，所以脚本的"全局状态"每次回调都是
    null。去掉 `var` 后走 `assign` → 无本地绑定 → 落到 `Interp.variables`，那才是跨回调
    存活的那张表。函数体内的 `var` 不动（用花括号深度判断）。
  - `var a = 1, b = 2;` 不提升：去掉 `var` 会变成逗号表达式，宁可留在闭包里。
- `source/funkin/modding/script/HScriptScript.hx`：一个脚本一个 `Interp`。种入 Codename
  的那套全局名（`game` / `state` / `PlayState` / `FlxG` / `Paths` / `Conductor` / 标准库），
  外加 `Function_Stop*` 哨兵（复用 `PsychLuaScript` 的字符串常量，所以 `.hx` 返回
  `Function_Stop` 取消音符的效果和 `.lua` 完全一致）。
  - `new Character(x, y, name)` 会被重写成 `makeCharacter(...)`：hscript 的 `ENew` 走
    `Type.createInstance`，只认类；而我们的角色是数据驱动的，构造签名对不上，
    `new <function>` 会抛异常**把整个 onCreate 带崩**。重写后角色名不存在只返回 `null`。
- `source/funkin/modding/script/HScriptScriptManager.hx`：两种布局**都扫**。Psych mod 没有
  `.hx`、Codename mod 没有 `.lua`，布局不冲突，所以不需要按引擎分支：

  | | Psych | Codename |
  |---|---|---|
  | 全局 | `scripts/*.lua` | `data/global/LIB_<mod>.hx` |
  | 歌曲 | `data/<song>/*.lua` | `songs/<song>/scripts/**`（含 `<difficulty>/`） |
  | 舞台 | `stages/<id>.lua` | `data/stages/<id>.hx` |
  | 音符类型 | `custom_notetypes/<kind>.lua` | `data/notes/<kind>.hx` |
  | 事件 | `custom_events/<kind>.lua` | `data/events/<kind>.hx` |
  | 角色 | `characters/<id>.lua` | `characters/<id>.hx` |

  - 歌曲脚本**不递归**：Codename 把非当前难度放在子目录，递归会把三个难度一起启动。
  - 按名字查（舞台/音符/事件/角色）先试精确路径，miss 之后列目录做**大小写不敏感**的
    basename 匹配——mod 在 Windows 上做、在安卓上跑，大小写必须兜。
- 分发：`call()` / `dispatchStop()` 里把 `PsychLuaRegistry.anyHas` 的快速返回改成
  "Lua 或 hx 任一有"，末尾转发给 `HScriptScriptManager`。**这一步是必须的**：原来只问 Lua，
  纯 `.hx` 的 mod 所有回调在进循环之前就被 return 掉了。
- 生命周期：`beginForSong()` 里 `HScriptScriptManager.dispose()`（换歌不串状态），
  `destroy()` 里同样 dispose。

### P4 · 清理（约 3–4 天）
- 删除被 adapter 取代的重复路径猜测代码、失效的兼容分支。
- 把三条引擎差异写成 `docs/` 下的一张表，代码里只留引用。

## 4. 风险清单

| 风险 | 说明 | 缓解 |
|---|---|---|
| `PsychLuaApi` 3622 行 | 一改就伤一大片 | P0–P3 期间**一行不改**，只在外层包 interface |
| 存档兼容 | 改 mod id 归一化规则会让老存档的进度对不上 | adapter 只做只读翻译，不改 id |
| 双引擎同名资源 | Polymod 合并池只问「有没有」，不问「谁的」 | 一律走 `adapter.resolve*` 直接读文件，**绝不**用 `Assets.exists` 判归属 |
| 手机端构建慢 | 每阶段都要双端静态检查 | 每阶段结束固定跑 windows + android 两条 `--no-output` |

## 5. 本轮已落地 / 未落地

**已落地**
- 触屏自定义按键的编辑界面重做为独立 `FlxState`（`source/funkin/mobile/ui/CustomControlsState.hx`），
  入口改成延后一帧切场景。
- 移动端关闭 `songs` / `videos` / `week*` 资源库的整库预加载（见 `MEMORY_BUDGET_1024MB.md`）。
- **P2 的 Codename 内容层**（2026-11-02）：
  - 分类：`ModFormat.Codename`；`ModRegistry.readMod()` 用 `CodenameModHandler.looksLikeCodename()`
    按内容判定，三引擎仍是一趟扫描。
  - 周：`data/weeks/weeks/*.xml` → `PsychWeek`；没有周声明的歌塞进 `hideStoryMode` 的合成周
    `__freeplay__`，只进 Freeplay。
  - 谱面：`songs/<id>/charts/<diff>.json`；Codename 原生格式 / V-Slice 格式都转成 legacy
    `SwagSong`（`ChartFormats`），交给现成 `FNFLegacyImporter`。
  - 音频：`songs/<id>/song/Inst.ogg`（比 Psych 深一层）。
  - 角色：`data/characters/*.xml` → Psych JSON → 复用 `PsychModHandler.buildPsychCharacterData()`。
    **角色名与图标**（2026-11-02 修）：Codename 的演员表只写在谱面的 `strumLines[].characters` 里，
    `meta.json` 根本没有 `playData.characters` —— 之前只按 V-Slice 的位置读，所以每首 Codename 歌
    都用原版 `bf`/`dad`/`gf`，血条图标自然也是原版的。现在 `ChartFormats.chartCharacters()` 按
    `position`（`dad`/`boyfriend`/`girlfriend`，`type` 只做兜底，因为 Codename 用 `type: 2` 同时表示
    GF 行和附加 CPU 行）取出三个槽位。另外两处一起补上：
    - 角色 id 的拼写归一化（`PsychModHandler.canonicalCharacterId`）：谱面写 `QT`、文件叫 `qt.xml`，
      缓存以文件名为键，不归一化就 miss（Windows 不敏感所以本地看不出来，安卓必炸）。
    - 菜单里按裸名字取角色（`CodenameModHandler.findCharacterKey`）：Freeplay 画图标时
      `currentMod()` 是空的，只有唯一一个 mod 提供该名字时才认领。
    - 谱面点到不存在的角色（`qt rewired cne` 的 `BF-QT`）不再整槽消失，`PlayState` 回退原版角色并
      warning。`PsychModHandler.resolveWeekCharacter()` 也补了 Codename XML 兜底。
  - 舞台：`data/stages/*.xml` → `StageData`（含 props、zIndex 按文档顺序、`type="beat"` 的
    律动摇摆）、`PsychModHandler.findPsychStageKey()` 兜底、`Stage.isCodenameStage` 跳过
    Psych 的 BF 相机取反。
  - 自检：`haxe -cp source -cp tools -main VerifyFormats --interp`，覆盖四种谱面格式 + 角色 XML
    + 舞台 XML。
- **P3 的 HScript 运行时**（2026-11-02）：`modformat.HScriptPreprocess` +
  `funkin.modding.script.HScriptScript` / `HScriptScriptManager`，分发改从
  `PsychLuaManager.call()` / `dispatchStop()` 转发。Psych 的 `.lua` 与 Codename 的
  `.hx/.hscript/.hsc/.hxs` 共存于同一首歌，共用同一套回调。详见上面 P3 的实际做法。
- **内容识别 + 扫描性能**（2026-11-02）：

  | 改动 | 文件 |
  |---|---|
  | 新增内容清单，三种布局统一统计（周目/曲目/谱面/角色/周目立绘/场景/脚本/事件/音符/着色器/对话/视频） | `source/funkin/modding/ModContent.hx`（新） |
  | 模组详情对**所有**格式显示内容清单，Codename 不再显示"未发现" | `ui/mods/ModsMenu.hx` |
  | 模组详情把 Codename 的周目也列出来（以前只有 Psych 有） | 同上 |
  | 详情面板的周目列表按 mod 缓存（原来每换一次选中项就重读一遍周目 JSON） | 同上 |
  | 生成元数据里的 `funkin_generated_for` 读回来，不再每次启动重新探测格式 | `ModRegistry.readMod()` |
  | 启动日志多一行格式汇总 + 每个 `Unknown` 文件夹各一条 warning | `ModRegistry.all()` |
  | `modsRoot()` 缓存（每次路径查找都会调用它） | `ModRegistry.modsRoot()` |
  | `searchDirs()` 缓存（`findFile`/`listFiles`/`correctCase`/`filesNamed` 的入口） | `PsychMods` |
  | `isContentFolder()` 从线性数组改成 Map | `PsychMods` |
  | Psych 角色/场景 key 列表、谱面路径（含未命中）缓存 | `PsychModHandler` |
  | Codename 角色/场景 key 列表缓存 | `CodenameModHandler` |
  | 统一失效入口：`ModRegistry.refresh()` → `PsychModHandler.clearCaches()` → `CodenameModHandler.clearCaches()` + `ModContent.refresh()` | 上述四个文件 |

  缓存只清"从磁盘推出来的东西"，不清已解码的图集（`psychCharacterAtlasCache` 等）：那部分
  由 `FunkinMemory` 在切场景时回收，为了一个无关的 mod 开关重新解码 sparrow 图集只会换来掉帧。

**未落地**
- P4 清理。
- Codename 舞台里 `<ratings>`/`<combo>`、第四个及以上的 `<character>`、`graphicSize*`、`skew*`
  无 V-Slice 对应字段，直接丢弃（`CodenameStageXml` 顶部有完整清单）。
- Codename 的 `data/weeks/characters/*.xml`（周目卡片立绘）：`ModContent` 已经**数出来并在模组
  菜单里显示**，但没有渲染 —— Codename 自己的 `Week.loadWeekCharacter()` 只把这批 XML 读进
  `WeekCharacter`，仓库里没有任何地方绘制它们，所以没有可对齐的行为基准。
- Codename 的 `data/states/<state>/LIB_<mod>.hx`（按 state 的脚本）尚未接入：它需要在每个
  `FlxState` 里挂钩，收益低、面大。
- `.hx` 脚本里 Codename 独有的类（`Note` / `Strum` / `StrumLine` / `Alphabet` / `CoolUtil`）
  没有对应物，脚本用到会得到一条 `Unknown variable` 日志并中止该回调，不会崩。
- 内存：见 `MEMORY_BUDGET_1024MB.md`（纹理交给 flixel 的 `clearCache`，音频已经在
  `postStateSwitch` 清；剩下的 `persist` 常驻未处理）。

### 脚本出错的玩家侧提示（2026-11-02）

脚本坏了以前只写 `logs/current.log`，窗口化 exe 和手机上等于看不见 —— 歌看起来"就是不对"，
没有任何解释。现在通过 `funkin.ui.notifications.NotificationCenter`（挂在 `FlxG.stage`，
跨 State 存活）弹一张卡。

`source/funkin/modding/script/ScriptErrorNotifier.hx` 的三条约束：

1. **只报"找到了但坏了"。** `MISSING` 不弹：音符类型、事件名是按名字**探测**脚本的，
   正常 mod 里十有八九没有，弹出来全是噪音。只有 `FAILED`（解析/加载挂了）和
   `RUNTIME`（回调抛异常）才提示。
2. **每首歌最多 3 张卡**，之后只累加计数，下一张卡里写"另有 N 个错误，详见 logs/current.log"。
   换歌时 `resetForSong()` 清零，所以上一首坏过的 mod 下一首还能再提示一次。
3. **延迟到下一帧才弹。** 见下。

**为什么必须延迟一帧**：

- Lua 的运行时错误是从 `Lua.pcall` 的错误分支上报的，也就是**在 C 函数里被 Lua 调用**。
  `PsychLuaScript` 那段注释写得很清楚：那里直接写 stdout 是因为"从 C 回调重新进入 Haxe 的
  trace 系统不安全"。而弹 toast 要 `new TextField()` + `Assets.getFont()` 解析嵌入字体，
  比 trace 走得更远。
- 另一处是 `onCreate` 执行到一半，HUD 还没建完。

所以上报只入队，由 `FlxG.signals.preUpdate` 统一 flush —— 那是 `FlxGame.update` 里很早的位置，
Lua 帧已经退栈、上一帧也已经画完。代价是晚一帧，但**不会丢**（脚本下一句就崩的时候，这很关键）。

**同一帧去重**：`NotificationLayer` 的可见上限是 3 张，一帧里两个脚本同时炸会叠满半个屏幕。
所以 flush 时**一帧只弹第一张**，其余折叠成"同一帧另有 N 个错误"。
