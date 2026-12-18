package funkin.modding;

/**
 * Which mod format a folder in `mods/` uses.
 *
 * A plain enum rather than a boolean, because there is a third case worth showing: a folder with
 * neither `pack.json` nor `_polymod_meta.json` is loaded by neither Polymod nor the Psych handler,
 * so it does nothing at all. Reporting it is how a mis-placed mod stops being silently ignored.
 *
 * The formats differ only in *layout*, never in what the game does with the content: every format
 * is translated into the same intermediate structures (a `PsychWeek`, a legacy chart) by its own
 * handler, and everything downstream - the story menu, freeplay, `PlayState` - only ever sees those
 * structures. That is what makes a single build able to run all three engines' mods at once, see
 * `docs/MOD_ENGINE_UNIFICATION_PLAN.md`.
 *
 * @see ModRegistry for the single place this is decided.
 */
enum abstract ModFormat(String) to String
{
  /**
   * A V-Slice mod, described by `_polymod_meta.json` and loaded by Polymod.
   */
  var VSlice;

  /**
   * A Psych Engine mod, described by `pack.json`.
   */
  var Psych;

  /**
   * A Codename Engine mod.
   *
   * Codename ships **no** metadata file at all - every folder in `mods/` is a mod - so the format
   * has to be recognised from the content instead: `data/weeks/weeks/*.xml`,
   * `songs/<id>/charts/<difficulty>.json`, or `data/characters/*.xml`.
   *
   * @see CodenameModHandler
   */
  var Codename;

  /**
   * 本引擎自有的**资源扩展包**（AssetsMod）。
   *
   * 它不是任何第三方引擎的格式：清单是本引擎自己定义的 `assetsmod.json`（`format: "assetsmod"`），
   * 里面只允许装「游戏跑起来不必需」的内容 —— 目前就是各周的非核心角色（bf / dad / gf 及其
   * 变体留在内置资源里）。UI、角色选择、背景/舞台、字体这些必备资源永远内置，不进资源包。
   *
   * 布局与内置资源一致（`data/characters/*.json` + `shared/images/characters/*`），所以
   * Polymod 会把包里的文件合并进同一个资源池，角色 JSON 里的 `assetPath` 一个字都不用改。
   * 但**分类**只认 `assetsmod.json`，所以它不会被误认成 Psych / Codename / V-Slice。
   *
   * @see AssetsModHandler
   */
  var AssetsMod;

  /**
   * 本引擎自有的**基础内容包**（BaseGame）。
   *
   * 整个游戏的「内容层」：所有周、所有曲目（谱面 + 音频）、角色、舞台、贴图、过场视频，
   * 全部收在**一个**包里。清单是本引擎自己定义的 `basegame.json`（`format: "basegame"`）。
   *
   * 引擎侧（可执行文件 + UI + 字体 + 图标 + 主菜单骨架）永远内置；内容层可以整个缺失，
   * 那时游戏照样进主菜单 / 设置 / 模组菜单，只是 Freeplay 空着并提示「未安装内容包」。
   *
   * 目录布局与内置资源保持一致：**包内相对路径 = 资源 id 去掉 `assets/` 前缀**
   * （`data/songs/...` → `assets/data/songs/...`，`shared/images/...` → `assets/shared/images/...`），
   * 所以谱面、角色 JSON 里的 `assetPath` 一个字都不用改。
   *
   * @see BaseGameHandler
   */
  var BaseGame;

  /**
   * MicroMod：本引擎自有的**轻量模组格式**，清单是 `project.json`。
   *
   * 与 Psych / V-Slice 的关键差别是它**只做一件事**：一个脚本、一个着色器、一个对外 API。
   * 目录名也换了一套（`lua/` `hxc/` `shaders/` `api/` `images/`），所以判定必须靠清单文件，
   * 不能靠内容探测 —— 否则 `hxc/` 一个文件都没有的 MicroMod 会被当成 Psych 资源包。
   *
   * 它的文件同样要走 Polymod 才进得了资源池：`ModRegistry.ensureVSliceMetadataFor()` 会给
   * 每个 MicroMod 写一份 `_polymod_meta.json`（`funkin_generated_for: "MicroMod"`），
   * 否则 `images/` 里的图在 `Paths.image()` 里根本不存在 —— 这正是「MicroMod 的图不显示」
   * 的根因。
   *
   * @see funkin.modding.micromod.MicroModHandler
   */
  var MicroMod;

  /**
   * Neither metadata file was found and the content does not look like any known engine.
   */
  var Unknown;
}
