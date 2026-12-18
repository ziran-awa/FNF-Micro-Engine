package funkin;

import flixel.graphics.FlxGraphic;
import flixel.FlxG;
import funkin.play.notes.notestyle.NoteStyle;
import openfl.utils.AssetType;
import openfl.Assets;
import openfl.system.System;
import openfl.media.Sound;
import lime.app.Future;
import lime.app.Promise;

/**
 * Handles caching of textures and sounds for the game.
 * I did this hello, this can be improved later on and I have ideas on how, but for now this functions well enough. -Zack
 */
@:nullSafety
class FunkinMemory
{
  static var permanentCachedTextures:Map<String, FlxGraphic> = [];
  static var currentCachedTextures:Map<String, FlxGraphic> = [];
  static var previousCachedTextures:Map<String, FlxGraphic> = [];

  static var permanentCachedSounds:Map<String, Sound> = [];
  static var currentCachedSounds:Map<String, Sound> = [];
  static var previousCachedSounds:Map<String, Sound> = [];

  // `purgeFilter`（`/week`、`/characters`… 一组关键词）随「按关键词抢内存」那套逻辑一起删掉了：
  // 它只按 key 匹配、不看引用计数，会销毁正在绘制的贴图。见 `purgeTextureCache()` 末尾的说明。

  /**
   * Caches textures that are always required.
   */
  public static inline function initialCache():Void
  {
    var allImages:Array<String> = Assets.list();

    for (file in allImages)
    {
      if (!(file.endsWith(".png") #if FEATURE_COMPRESSED_TEXTURES || file.endsWith(".astc") #end)
        || file.contains("chart-editor")
        || !file.contains("ui/"))
      {
        continue;
      }

      file = file.replace(" ", ""); // Handle stray spaces.

      if (file.contains("shared") || Assets.exists('shared:$file', AssetType.IMAGE))
      {
        file = 'shared:$file';
      }
      permanentCacheTexture(file);
    }

    permanentCacheTexture(Paths.image("healthBar"));
    permanentCacheTexture(Paths.image("menuDesat"));
    permanentCacheTexture(Paths.image("notes", "shared"));
    permanentCacheTexture(Paths.image("noteSplashes", "shared"));
    permanentCacheTexture(Paths.image("noteStrumline", "shared"));
    permanentCacheTexture(Paths.image("NOTE_hold_assets"));
    // dude
    permanentCacheTexture(Paths.image("fonts/bold", null));
    permanentCacheTexture(Paths.image("fonts/default", null));
    permanentCacheTexture(Paths.image("fonts/freeplay-clear", null));

    var allSounds:Array<String> = Assets.list(AssetType.SOUND);

    for (file in allSounds)
    {
      if (!file.endsWith(".ogg") || !file.contains("countdown/")) continue;

      file = file.replace(" ", "");

      if (file.contains("shared") || Assets.exists('shared:$file', AssetType.SOUND))
      {
        file = 'shared:$file';
      }

      permanentCacheSound(file);
    }

    permanentCacheSound(Paths.sound("cancelMenu"));
    permanentCacheSound(Paths.sound("confirmMenu"));
    permanentCacheSound(Paths.sound("screenshot"));
    permanentCacheSound(Paths.sound("scrollMenu"));
    permanentCacheSound(Paths.sound("soundtray/Voldown"));
    permanentCacheSound(Paths.sound("soundtray/VolMAX"));
    permanentCacheSound(Paths.sound("soundtray/Volup"));
    permanentCacheSound(Paths.music("freakyMenu/freakyMenu"));
    permanentCacheSound(Paths.music("offsetsLoop/offsetsLoop"));
    permanentCacheSound(Paths.music("offsetsLoop/drumsLoop"));
    permanentCacheSound(Paths.sound("missnote1", "shared"));
    permanentCacheSound(Paths.sound("missnote2", "shared"));
    permanentCacheSound(Paths.sound("missnote3", "shared"));
  }

  /**
   * Clears the current texture and sound caches.
   * @param callGarbageCollector Whether to call the system's garbage collector after purging.
   */
  public static inline function purgeCache(callGarbageCollector:Bool = false):Void
  {
    preparePurgeTextureCache();
    purgeTextureCache();
    preparePurgeSoundCache();
    purgeSoundCache();
    #if (cpp || neko || hl)
    if (callGarbageCollector) funkin.util.MemoryUtil.collect(true);
    #end
  }

  ///// TEXTURES /////

  /**
   * Ensures a texture with the given key is cached.
   * @param key The key of the texture to cache.
   */
  public static function cacheTexture(key:String):Void
  {
    if (currentCachedTextures.exists(key)) return;

    if (previousCachedTextures.exists(key))
    {
      // Move the texture from the previous cache to the current cache.
      var graphic:Null<FlxGraphic> = previousCachedTextures.get(key);
      previousCachedTextures.remove(key);
      if (graphic != null) currentCachedTextures.set(key, graphic);
      return;
    }

    var graphic:Null<FlxGraphic> = FlxGraphic.fromAssetKey(key, false, null, true);
    if (graphic == null)
    {
      FlxG.log.warn('Failed to cache graphic: $key');
      return;
    }

    log('Cached asset $key');
    graphic.persist = true;
    currentCachedTextures.set(key, graphic);
    forceRender(graphic);
  }

  /**
   * Permanently caches a texture with the given key.
   * @param key The key of the texture to cache.
   */
  static function permanentCacheTexture(key:String):Void
  {
    if (permanentCachedTextures.exists(key)) return;

    var graphic:Null<FlxGraphic> = FlxGraphic.fromAssetKey(key, false, null, true);
    if (graphic == null)
    {
      FlxG.log.warn('Failed to cache graphic: $key');
      return;
    }

    log('Cached graphic $key');
    graphic.persist = true;
    permanentCachedTextures.set(key, graphic);
    forceRender(graphic);
    currentCachedTextures = permanentCachedTextures.copy();
  }

  public static function getCachedGraphic(path:String):Null<FlxGraphic>
  {
    if (permanentCachedTextures.exists(path)) return permanentCachedTextures.get(path);
    if (currentCachedTextures.exists(path)) return currentCachedTextures.get(path);
    if (previousCachedTextures.exists(path)) return previousCachedTextures.get(path); // just in case

    return null;
  }

  /**
   * Prepares the cache for purging unused textures.
   */
  public inline static function preparePurgeTextureCache():Void
  {
    previousCachedTextures = currentCachedTextures.copy();

    for (graphicKey in previousCachedTextures.keys())
    {
      if (permanentCachedTextures.exists(graphicKey))
      {
        previousCachedTextures.remove(graphicKey);
      }
    }

    currentCachedTextures = permanentCachedTextures.copy();
  }

  /**
   * Whether a graphic can be destroyed without pulling the rug out from under a live sprite.
   *
   * `useCount` counts the sprites currently rendering the graphic. A graphic can still be above
   * zero while this runs: flixel does not guarantee that the outgoing state is destroyed before
   * the incoming one is created, and `persistentDraw` states keep drawing for a frame or two.
   * Destroying one of those turns the next `draw()` into
   * `Cannot queue <key>. This sprite was destroyed.` and takes the whole game down.
   */
  static function canDestroy(graphic:Null<FlxGraphic>):Bool
  {
    return graphic != null && !graphic.isDestroyed && graphic.useCount <= 0;
  }

  /**
   * Purges unused textures from the cache.
   */
  public static function purgeTextureCache():Void
  {
    // 歌曲进行中不回收纹理：谱面/角色/舞台的图随时可能重新出现在舞台上，而 `canDestroy()` 的
    // 引用判断只看"当前是否被某个对象持有"——一个正在被 `FlxAnimate` 使用的占位图在内存里
    // 可能暂时没有持有者，回收后下一帧绘制就抛 `Cannot queue …. This sprite was destroyed.`。
    // 菜单切换才是回收的正确时机（那时上一状态的资源确实已经不需要了）。
    if (funkin.play.PlayState.instance != null) return;

    for (graphicKey in previousCachedTextures.keys())
    {
      if (permanentCachedTextures.exists(graphicKey))
      {
        previousCachedTextures.remove(graphicKey);
        continue;
      }

      if (graphicKey.contains("fonts")) continue;

      // flixel-animate 的占位图永不回收：加载失败的 Animate 资产会一直用它绘制。
      if (graphicKey.toLowerCase().contains('flixel/images/logo/')) continue;

      var graphic:Null<FlxGraphic> = previousCachedTextures.get(graphicKey);
      if (graphic != null)
      {
        // Still on screen somewhere: leave it in the cache. The next purge will pick it up
        // once the sprite holding it is gone.
        if (!canDestroy(graphic)) continue;

        FlxG.bitmap.remove(graphic);
        graphic.persist = false;
        graphic.destroy();
        previousCachedTextures.remove(graphicKey);
        Assets.cache.clear(graphicKey);
      }
    }
    @:privateAccess
    if (FlxG.bitmap._cache == null)
    {
      @:privateAccess
      FlxG.bitmap._cache = new Map();
    }

    // 这里原本还有一段“进歌前按 key 关键词抢内存”的循环：只匹配 `/week`、`/characters` 之类的
    // 关键词，**专挑 `useCount > 0`（正在画）的贴图下手**，正是 "This sprite was destroyed" 的
    // 崩溃模板，已经删除。真正的回收在 `purgeUnreferencedTextures()`：只在 `useCount <= 0` 时动手，
    // 并且由 `FlxG.signals.postStateSwitch` 触发（那时旧 state 已被销毁，引用都放掉了）。
  }

  /**
   * 运行时临时位图：`FlxText` 的每串字一张（`text`、`text9084`），`makeGraphic(w, h, color)`
   * 生成的纯色底片按 `宽x高:颜色` 命名（`1x1:0`、`64x64:4294967295`）。
   *
   * 这两类的共同点是**共享**：同尺寸同色的底片在 flixel 里被所有精灵复用，文字位图在
   * `regenGraphic()` 换尺寸时也是"销毁旧的、复用 key 造新的"。`useCount` 只统计"谁 set 过
   * graphic"，一旦有路径绕开它（`FlxText.regenGraphic()` 就是直接 `oldGraphic.destroy()`，
   * 不问还有谁在用），计数就和实际持有者对不上 —— 这时候回收，下一帧必崩：
   * `Cannot queue <key>. This sprite was destroyed.`
   *
   * 它们本来就由 flixel 自己在 `useCount` 归零时摘掉，不需要这里再抢一次。
   */
  static final RUNTIME_BITMAP_KEY:EReg = ~/^(text\d*|\d+x\d+:.+)$/;

  static function isRuntimeBitmapKey(key:String):Bool
  {
    if (key == null || key.length == 0) return false;
    // 资源 key 一定带路径（`assets/images/…`、`shared:images/…`），先排掉再跑正则，
    // 免得 `textures/xxx` 这类被误伤。
    if (key.indexOf('/') >= 0) return false;
    return RUNTIME_BITMAP_KEY.match(key);
  }

  ///// STATE SWITCH /////

  /** Whether {@link installStateSwitchPurge} already hooked the signal. */
  static var _stateSwitchPurgeHooked:Bool = false;

  /**
   * Free what the state we just left was holding, on every state switch.
   *
   * `FunkinMemory` has always had the pieces for this (`purgeTextureCache`, `purgeSoundCache`,
   * `permanentCachedTextures` / `currentCachedTextures` / `previousCachedTextures`) but **nothing
   * ever called them**, so the caches only grew.
   *
   * The big one is audio, and flixel does not help here: textures are swept by
   * `FlxG.bitmap.clearCache()` inside `FlxGame.switchState`, but a song's `Inst` / `Voices` stay in
   * the `songs:` asset cache - decoded - for the rest of the session. That is tens of megabytes per
   * song on a phone.
   *
   * The hook is `FlxG.signals.postStateSwitch`, which `FlxGame.switchState` dispatches *after* the
   * outgoing state has been destroyed *and* the incoming one has run `create()`. That ordering is
   * the whole point:
   *
   * - the old state is gone, so nothing of it is still drawing and nothing will miss its audio;
   * - the new state has already loaded what it needs, so its assets are referenced and safe.
   *
   * Called once from `InitState.create()`, after `initialCache()`.
   */
  public static function installStateSwitchPurge():Void
  {
    if (_stateSwitchPurgeHooked) return;
    _stateSwitchPurgeHooked = true;

    FlxG.signals.postStateSwitch.add(onPostStateSwitch);
    log('State-switch purge installed.');
  }

  static function onPostStateSwitch():Void
  {
    var freedTextures:Int = purgeUnreferencedTextures();
    purgeSongAudio();

    if (freedTextures > 0)
    {
      log('State switch freed $freedTextures texture(s) and the song audio cache.');
    }

    #if cpp
    // The bitmaps are handed to the GPU and their wrappers to the GC; a minor collection here keeps
    // the next song from tripping over the previous one's leftovers.
    funkin.util.MemoryUtil.collect(false);
    #end
  }

  /**
   * Destroy graphics that flixel is still caching even though nothing draws them.
   *
   * Note what flixel already does for us: `FlxGame.switchState` calls `FlxG.bitmap.clearCache()`
   * *after* destroying the outgoing state, which drops every non-persistent graphic whose
   * `useCount` has reached zero. A song's stage art and character atlases are therefore already
   * freed before `postStateSwitch` fires - this function is not what saves that memory.
   *
   * What it still catches is the gap on the other side of the switch: anything the *incoming*
   * state created and then let go of inside its own `create()`. Those graphics were added to the
   * cache after flixel's sweep, so without a second pass they would sit there until the next
   * switch.
   *
   * Deliberately conservative - a graphic survives when any of these is true:
   *
   * - it is in `permanentCachedTextures` / `currentCachedTextures` (note styles, note splashes, the
   *   menu chrome - things `cacheTexture` was asked to keep);
   * - `FlxGraphic.persist` is set, which is how the freeplay artwork marks itself;
   * - its key mentions `fonts` (glyph atlases are shared by every `FlxText` on screen);
   * - `useCount > 0`, i.e. some live sprite still points at it. Destroying one of those is what
   *   produces `Cannot queue <key>. This sprite was destroyed.`;
   * - `destroyOnNoUse` is off, which is flixel's own way of saying "do not drop this when idle".
   *
   * That is deliberately stricter than flixel's own `FlxG.bitmap.clearCache()`: a graphics atlas
   * reference (`FlxAtlasFrames`) bumps `useCount`, so anything a live frames collection depends on
   * is left alone as well.
   *
   * @return How many graphics were destroyed.
   */
  public static function purgeUnreferencedTextures():Int
  {
    // 同 `purgeTextureCache`：歌曲进行中不回收，避免把仍在舞台上的贴图清掉导致绘制崩溃。
    if (funkin.play.PlayState.instance != null) return 0;

    @:privateAccess
    var cache = FlxG.bitmap._cache;
    if (cache == null) return 0;

    var freed:Int = 0;

    // Snapshot the keys: destroying a graphic removes its entry from the very map being iterated.
    var keys:Array<String> = [];
    @:privateAccess
    for (key in cache.keys())
      keys.push(key);

    for (key in keys)
    {
      if (key == null || key.length == 0) continue;
      if (key.toLowerCase().contains("fonts")) continue;

      // flixel-animate 的占位图**必须留着**：任何 `FlxAnimate` 的图集加载失败时都会退回绘制
      // `flixel/images/logo/default.png`，而那个精灵不会重新绑定 graphic。把它回收掉之后，
      // 下一次绘制就会在 `FlxCamera.queue` 里抛 `Cannot queue …. This sprite was destroyed.`
      // ——这正是 Tubbyland 那首歌崩溃的原因（存在一个加载失败的 Animate 角色）。
      if (key.toLowerCase().contains('flixel/images/logo/')) continue;

      if (permanentCachedTextures.exists(key) || currentCachedTextures.exists(key)) continue;

      // 运行时临时位图不归这里管（见 `isRuntimeBitmapKey`）：它们是**共享**的，
      // 而持有者之间没有任何引用计数能把"还有谁在画"说清楚。
      if (isRuntimeBitmapKey(key)) continue;

      @:privateAccess
      var graphic:Null<FlxGraphic> = cache.get(key);
      if (graphic == null || graphic.persist || !graphic.destroyOnNoUse) continue;
      if (!canDestroy(graphic)) continue;

      FlxG.bitmap.remove(graphic);
      graphic.persist = false;
      graphic.destroy();
      Assets.cache.clear(key);
      freed++;
    }

    @:privateAccess
    if (FlxG.bitmap._cache == null) FlxG.bitmap._cache = new Map();

    return freed;
  }

  /**
   * Drop the decoded audio of a song once we have left it.
   *
   * `Paths.inst()` / `Paths.voices()` resolve into the `songs:` asset library, so clearing that one
   * name throws away every chart's Inst/Voices while leaving `music:`, `shared:` and the permanently
   * cached menu sounds alone. The `Sound` objects a live `FlxSound` still holds keep playing; only
   * the openfl-side cache entry goes away, so a later look-up simply re-reads the file.
   */
  public static function purgeSongAudio():Void
  {
    Assets.cache.clear("songs");
  }

  /**
   * Forces the GPU to load and upload a FlxGraphic.
   * @param graphic The graphic to force render.
   */
  private static function forceRender(graphic:FlxGraphic):Void
  {
    if (graphic == null) return;

    var bmp:Null<FlxGraphic> = FlxG.bitmap.get(graphic.key);
    if (bmp != null && bmp.bitmap != null) var _:Int = bmp.bitmap.width; // Trigger

    // Draws sprite and actually caches it.
    var sprite = new flixel.FlxSprite();
    sprite.loadGraphic(graphic);
    sprite.draw(); // Draw sprite and load it into game's memory.
    graphic.bitmap?.getTexture(FlxG.stage.context3D); // Just in case that didn't work...
    sprite.destroy();
  }

  /**
   * Determine whether the texture with the given key is cached.
   * @param key The key of the texture to check.
   * @return Whether the texture is cached.
   */
  public static function isTextureCached(key:String):Bool
  {
    return FlxG.bitmap.get(key) != null
      && (permanentCachedTextures.exists(key) || currentCachedTextures.exists(key) || previousCachedTextures.exists(key));
  }

  ///// NOTE STYLE //////

  /**
   *  Caches all assets for the given note style.
   * @param style The note style to cache.
   */
  public static function cacheNoteStyle(style:NoteStyle):Void
  {
    // TODO: Texture paths should fall back to the default values.
    cacheTexture(Paths.image(style.getNoteAssetPath() ?? "note"));
    cacheTexture(style.getHoldNoteAssetPath() ?? "noteHold");
    cacheTexture(Paths.image(style.getStrumlineAssetPath() ?? "strumline"));
    cacheTexture(Paths.image(style.getSplashAssetPath() ?? "noteSplash"));

    cacheTexture(Paths.image(style.getHoldCoverDirectionAssetPath(LEFT) ?? "LEFT"));
    cacheTexture(Paths.image(style.getHoldCoverDirectionAssetPath(RIGHT) ?? "RIGHT"));
    cacheTexture(Paths.image(style.getHoldCoverDirectionAssetPath(UP) ?? "UP"));
    cacheTexture(Paths.image(style.getHoldCoverDirectionAssetPath(DOWN) ?? "DOWN"));

    // cacheTexture(Paths.image(style.buildCountdownSpritePath(THREE) ?? "THREE"));
    cacheTexture(Paths.image(style.buildCountdownSpritePath(TWO) ?? "TWO"));
    cacheTexture(Paths.image(style.buildCountdownSpritePath(ONE) ?? "ONE"));
    cacheTexture(Paths.image(style.buildCountdownSpritePath(GO) ?? "GO"));

    cacheSound(style.getCountdownSoundPath(THREE) ?? "THREE");
    cacheSound(style.getCountdownSoundPath(TWO) ?? "TWO");
    cacheSound(style.getCountdownSoundPath(ONE) ?? "ONE");
    cacheSound(style.getCountdownSoundPath(GO) ?? "GO");

    cacheTexture(Paths.image(style.buildJudgementSpritePath("sick") ?? 'sick'));
    cacheTexture(Paths.image(style.buildJudgementSpritePath("good") ?? 'good'));
    cacheTexture(Paths.image(style.buildJudgementSpritePath("bad") ?? 'bad'));
    cacheTexture(Paths.image(style.buildJudgementSpritePath("shit") ?? 'shit'));

    cacheTexture(Paths.image(style.buildComboNumSpritePath(0) ?? '0'));
    cacheTexture(Paths.image(style.buildComboNumSpritePath(1) ?? '1'));
    cacheTexture(Paths.image(style.buildComboNumSpritePath(2) ?? '2'));
    cacheTexture(Paths.image(style.buildComboNumSpritePath(3) ?? '3'));
    cacheTexture(Paths.image(style.buildComboNumSpritePath(4) ?? '4'));
    cacheTexture(Paths.image(style.buildComboNumSpritePath(5) ?? '5'));
    cacheTexture(Paths.image(style.buildComboNumSpritePath(6) ?? '6'));
    cacheTexture(Paths.image(style.buildComboNumSpritePath(7) ?? '7'));
    cacheTexture(Paths.image(style.buildComboNumSpritePath(8) ?? '8'));
    cacheTexture(Paths.image(style.buildComboNumSpritePath(9) ?? '9'));
  }

  ///// SOUND //////

  /**
   * Caches a sound with the given key.
   * @param key The key of the sound to cache.
   */
  public static function cacheSound(key:String):Void
  {
    if (currentCachedSounds.exists(key)) return;

    if (previousCachedSounds.exists(key))
    {
      // Move the texture from the previous cache to the current cache.
      var sound:Null<Sound> = previousCachedSounds.get(key);
      previousCachedSounds.remove(key);
      if (sound != null) currentCachedSounds.set(key, sound);
      return;
    }

    var sound:Null<Sound> = Assets.getSound(key, true);
    if (sound == null) return;
    else
      currentCachedSounds.set(key, sound);
  }

  /**
   * Permanently caches a sound with the given key.
   * @param key The key of the sound to cache.
   */
  public static function permanentCacheSound(key:String):Void
  {
    if (permanentCachedSounds.exists(key)) return;

    var sound:Null<Sound> = Assets.getSound(key, true);
    if (sound == null) return;
    else
      permanentCachedSounds.set(key, sound);

    if (sound != null) currentCachedSounds.set(key, sound);
  }

  /**
   * Prepares the cache for purging unused sounds.
   */
  public static function preparePurgeSoundCache():Void
  {
    previousCachedSounds = currentCachedSounds.copy();

    for (key in previousCachedSounds.keys())
    {
      if (permanentCachedSounds.exists(key))
      {
        previousCachedSounds.remove(key);
      }
    }

    currentCachedSounds = permanentCachedSounds.copy();
  }

  /**
   * Purges unused sounds from the cache.
   */
  public static inline function purgeSoundCache():Void
  {
    for (key in previousCachedSounds.keys())
    {
      if (permanentCachedSounds.exists(key))
      {
        previousCachedSounds.remove(key);
        continue;
      }

      var sound:Null<Sound> = previousCachedSounds.get(key);
      if (sound != null)
      {
        Assets.cache.removeSound(key);
        previousCachedSounds.remove(key);
      }
    }
    Assets.cache.clear("songs");
    Assets.cache.clear("music");
    // Felt lazy.
    var key = Paths.music("freakyMenu/freakyMenu");
    var sound:Null<Sound> = Assets.getSound(key, true);
    if (sound != null)
    {
      permanentCachedSounds.set(key, sound);
      currentCachedSounds.set(key, sound);
    }
  }

  ///// MISC /////

  /**
   * Clears all Freeplay assets from memory.
   */
  public static inline function clearFreeplay():Void
  {
    var keysToRemove:Array<String> = [];

    @:privateAccess
    for (key in FlxG.bitmap._cache.keys())
    {
      if (!key.contains("freeplay")) continue;
      if (permanentCachedTextures.exists(key) || key.contains("fonts")) continue;

      keysToRemove.push(key);
    }

    @:privateAccess
    for (key in keysToRemove)
    {
      log('Cleaning asset $key');
      var obj:Null<FlxGraphic> = FlxG.bitmap.get(key);
      if (obj != null)
      {
        obj.destroy();
      }
      FlxG.bitmap.removeKey(key);
      if (currentCachedTextures.exists(key)) currentCachedTextures.remove(key);
      Assets.cache.clear(key);
    }

    preparePurgeSoundCache();
    purgeSoundCache();
  }

  /**
   * Clears all sticker assets from memory.
   */
  public static inline function clearStickers():Void
  {
    var keysToRemove:Array<String> = [];

    @:privateAccess
    for (key in FlxG.bitmap._cache.keys())
    {
      if (!key.contains("stickers")) continue;
      if (permanentCachedTextures.exists(key) || key.contains("fonts")) continue;

      keysToRemove.push(key);
    }

    @:privateAccess
    for (key in keysToRemove)
    {
      log('Cleaning asset $key');
      var obj:Null<FlxGraphic> = FlxG.bitmap.get(key);
      if (obj != null)
      {
        obj.destroy();
      }
      FlxG.bitmap.removeKey(key);
      if (currentCachedTextures.exists(key)) currentCachedTextures.remove(key);
      Assets.cache.clear(key);
    }
  }

  /**
   * Sends a trace with fancy ANSI colors.
   * @param message The message to log.
   */
  private static function log(message:String):Void
  {
    trace(' MEMORY '.bg_bright_lilac().bold() + ' ${message}');
  }
}
