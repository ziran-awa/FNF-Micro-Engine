# 内存预算：把移动端压到 1024MB 以下

本文只写**能测的数字**和**已经改过的部分**。没有真机的实测数据前，任何「已经降到 xxx MB」
的说法都是猜的，所以第 4 节给了你在设备上自己量一次的步骤。

## 1. 实测：资源体积构成

`assets/` 合计 **1.4GB**（2026-11-02 实测）：

| 目录 | 体积 | 说明 |
|---|---:|---|
| `assets/songs` | **858 MB** | 全部曲目 ogg（Inst / Voices 分轨） |
| `assets/shared` | 188 MB | 全局图片、字体、共享音频 |
| `assets/videos` | 89 MB | 过场 mp4 |
| `assets/preload` | 78 MB | 界面图 |
| `assets/fonts` | 62 MB | 其中 `Dianzhen-cn.ttf` 一个就 **42.7 MB** |
| `assets/weekend1` | 24 MB | |
| `assets/week7` | 19 MB | |
| `assets/sserafim` | 13 MB | |
| `week2` / `week6` / `week5` / `week4` / `week3` / `week1` | 11 / 9.9 / 7.6 / 7.0 / 5.4 / 1.6 MB | |

## 2. 根因：`-D PRELOAD_ALL` 在移动端把整库读进内存

`project.hxp` 里 `PRELOAD_ALL.apply(this, !isWeb())` —— 也就是说**安卓是开着的**。
而 `configureAssets()` 会把 `shouldPreload` 原样传给每一个资源库：

```haxe
addAssetLibrary("songs", shouldEmbed, shouldPreload);
addAssetLibrary("videos", shouldEmbedVideos, shouldPreload);
```

lime 的 `preload` 语义是「`Assets.loadLibrary` 时就把整库读进内存」。于是 `songs`(858MB)
+ `videos`(89MB) + 各周(≈80MB) 在开机时就进了 RAM —— **光这一项就超过 1024MB**，
后面的图片解码、音频缓冲、纹理上传都还没算。

### 已改（移动端）

`project.hxp` 新增：

```haxe
// 移动端内存预算只有 1GB，而 assets/songs 一项就有 858MB、videos 89MB。
// 移动端改成按需加载，桌面端保持原样。
var shouldPreloadHeavy = shouldPreload && !isMobile();
```

`songs` / `videos` / `tutorial` / `week1..week7` / `weekend1` / `sserafim` 全部改用
`shouldPreloadHeavy`。`shared`、`default` 保持预加载（界面图要随取随用，不然菜单会卡）。
桌面端行为零变化。

### 已改（全平台）：离开歌曲就丢掉那首歌的音频

`FunkinMemory.installStateSwitchPurge()`（`InitState.create()` 里挂一次）在每次状态切换后
执行 `Assets.cache.clear("songs")`。细节和踩到的两个坑见 §4.1。

## 3. 冗余资源（已清理）

用体积 + md5 全量比对，>200KB 的文件里有 **10 组完全重复，可省 26.7MB**。最干净的一组：

| 文件 | 体积 | 处理 |
|---|---:|---|
| `assets/fonts/ui.ttf` 与 `assets/fonts/Atlas.ttf` | 各 7.6 MB，**md5 完全相同** | 已移到 `_removed_assets/fonts/ui.ttf`（没删，随时可挪回来） |

`Paths.UI_FONT_FILE` 指向 `Atlas.ttf`，全仓库没有任何地方引用 `ui.ttf` / `fonts/ui`，
所以这是一份纯多余的拷贝。想恢复：`mv _removed_assets/fonts/ui.ttf assets/fonts/`。

### 剩下的重复是「故意的」，别删

```
assets/week6/music/breakfast-pixel.mp3
assets/week6/music/breakfast-pixel/breakfast-pixel.mp3      ← 同内容
assets/songs/south/Voices-pico-pico.ogg
assets/songs/south/Voices-pico-playable-pico.ogg            ← 同内容
```

这两种是 **PE / V-Slice 路径约定不同**导致的兼容副本（`music/<id>.mp3` vs
`music/<id>/<id>.mp3`）。删掉会让其中一个引擎找不到音频，属于第 1 节那套 adapter 建好之后
才能收掉的债。

### 待处理：`Dianzhen-cn.ttf`（42.7 MB）

全仓库 `grep` 没有任何引用（`Paths` 用的是 `Atlas.ttf` / `vcr-cn.ttf`）。
它不会被预加载（`fonts` 走 `addAssetPath` 且 `preload` 为默认 false），所以只在真有代码
按名字取它时才进内存。**没删**，因为外部 mod 有可能自己 `Paths.font('Dianzhen-cn')`。
建议：要么删，要么用 `fonttools subset` 按实际用到的字符集裁一遍（中文常用 3500 字通常能压到 3–5MB）。

## 4. 还没做的（按收益排序）

| # | 措施 | 预期收益 | 风险 |
|---|---|---|---|
| 1 | ~~状态切换时清缓存~~ **已做（2026-11-02）**，真正有效的是音频那半边，见下 | 每次换歌释放一首歌的 Inst/Voices | 低 |
| 2 | 字体子集化（`Dianzhen-cn.ttf`，以及 8MB 的 `Atlas.ttf`） | 最多 40MB+ | 低，但要做字符集统计 |
| 3 | 音频改流式（`FlxPartialSound` 已开，但要看 `Assets.getSound` 是否整段读） | 单曲几百 MB 级别 | 中，影响 seek |
| 4 | 安卓开 `FEATURE_COMPRESSED_TEXTURES`（已开）并确认 ASTC 数据真的打进包 | GPU 纹理减半 | 低 |
| 5 | Freeplay 贴图 `persist = true` 之后**再没人取消**，等于跨歌常驻 | 每首歌一张卡面，几十首就是几十 MB | 中 |

### 4.1 已经做了的那一项，以及做的时候发现的两件事

`FunkinMemory.installStateSwitchPurge()`（由 `InitState.create()` 挂一次）在
`FlxG.signals.postStateSwitch` 上做两件事：

1. `purgeSongAudio()` → `Assets.cache.clear("songs")`。**这才是有效的那一半。**
   一首歌的 `Inst` / `Voices`（`Paths.inst` / `Paths.voices` 解析到 `songs:` 库）在离开歌曲后
   一直留在 openfl 的资源缓存里，而且是解码后的数据 —— 手机上几十 MB 一首。
2. `purgeUnreferencedTextures()` —— 收尾用，**别指望它**。见下。

两件踩到的事实：

- **`FlxGame.switchState` 里本来就调了 `FlxG.bitmap.clearCache()`**，位置在「销毁旧 state」之后、
  「创建新 state」之前。所以歌里的舞台图/角色图其实**早就被回收了**；`FunkinMemory` 里那套
  `purgeTextureCache` 从来没被调用，也并没有造成「纹理只增不减」的灾难。之前的判断是错的。
  我们在 `postStateSwitch` 里再扫一遍，只能捡到「新 state 在自己 `create()` 里建了又扔掉」的贴图。
- 原来 `purgeTextureCache()` 里那段按 `"/week"`、`"/characters"` 关键词匹配、**专挑
  `useCount > 0`（正在画）的贴图销毁**的逻辑，正是 "This sprite was destroyed" 崩溃的模板，
  已删除。`purgeFilter` 一并删了。

判断「一张贴图能不能销毁」的正确规则只有一个：`useCount <= 0`（且 `!persist`）。
`FlxAtlasFrames` 会给父图 `incrementUseCount()`，所以还在用的图集天然被保护。

## 5. 怎么自己量一次

```bash
# 设备上跑起来，进 Freeplay 再进一首歌，然后：
adb shell dumpsys meminfo com.funkin.funkin | head -30
```

看 `TOTAL PSS` 与 `Java Heap` / `Native Heap`。目标：**PSS < 1024 MB**。

桌面端对照（构建后运行，任务管理器看「提交大小」）也能看出 preload 关掉前后的差异，
但绝对值不能直接拿来证明安卓达标 —— 安卓的纹理上传与 openfl 的音频缓冲是另一套账。
