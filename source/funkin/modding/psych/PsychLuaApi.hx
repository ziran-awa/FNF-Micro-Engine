package funkin.modding.psych;

import flixel.FlxG;
import flixel.FlxObject;
import flixel.math.FlxPoint;
import flixel.FlxCamera;
import flixel.FlxSprite;
import flixel.addons.display.FlxRuntimeShader;
import flixel.graphics.FlxGraphic;
import flixel.system.FlxAssets.FlxShader;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextAlign;
import flixel.text.FlxText.FlxTextBorderStyle;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxTimer;
import haxe.ds.StringMap;
import llua.Lua;
import llua.Lua.Lua_helper;
import llua.State;
import openfl.display.BitmapData;
import funkin.Assets;
import funkin.Conductor;
import funkin.Highscore;
import funkin.Paths;
import funkin.Preferences;
import funkin.audio.FunkinSound;
import funkin.data.event.SongEventRegistry;
import funkin.data.song.SongData.SongEventData;
import funkin.data.song.SongData.SongEventDataRaw;
import funkin.data.song.SongRegistry;
import funkin.graphics.FunkinSprite;
import funkin.modding.PsychModHandler;
import funkin.modding.psych.PsychMods;
import funkin.play.PlayState;
import funkin.play.cutscene.VideoCutscene;
import funkin.play.cutscene.VideoCutscene.CutsceneType;
import funkin.play.character.BaseCharacter;
import funkin.play.notes.NoteSprite;
import funkin.play.notes.Strumline;
import funkin.play.notes.StrumlineNote;
import funkin.ui.transition.LoadingState;

/**
 * The Psych Engine Lua API, mapped onto V-Slice's object model.
 *
 * Psych scripts address the game through names (`boyfriend`, `dad`, `gf`) and dotted paths
 * (`boyfriend.x`, `cameraSpeed`). V-Slice has no such globals - the characters live on the
 * current stage behind `getBoyfriend()` / `getDad()` / `getGirlfriend()` - so this class resolves
 * the names a script uses onto whatever object actually holds that state.
 *
 * Only the functions which stage scripts and modcharts rely on are implemented here; the long
 * tail of Psych's API (dialogue, shaders, substates) is added as it is needed.
 */
@:nullSafety
class PsychLuaApi
{
  /**
   * The script this API instance belongs to.
   */
  final script:PsychLuaScript;

  /**
   * The objects this script created.
   */
  public final objects:PsychLuaObjects = new PsychLuaObjects();

  /**
   * `initSaveData(name)` slots, mirroring Psych's `save_<name>` entries in
   * `MusicBeatState.getVariables()`. Kept off the shared variable table because that table is
   * pushed into Lua every frame and a raw FlxSave cannot be converted to a Lua value.
   */
  static final psychSaves:Map<String, flixel.util.FlxSave> = new Map<String, flixel.util.FlxSave>();

  // Per-call EReg literals allocate on every `getProperty` (mods call it dozens of times per
  // frame), which feeds the hxcpp GC that then pauses the whole main thread mid-song. Hoist them.
  static final GROUP_MEMBER_PATH:EReg = ~/^(.+)\.members\[(\d+)\]$/;
  static final GROUP_MEMBER_FIELD_PATH:EReg = ~/^(.+)\.members\[(\d+)\](?:\.(.+))?$/;

  /**
   * Runtime translation phrases, mirroring Psych 0.7's `Language.phrases`.
   *
   * V-Slice has no `ClientPrefs.data.language` and no `.lang` loader, so the table starts empty
   * and `getTranslationPhrase()` falls back to the caller's default (which is what mods shipping
   * English text rely on). `addTranslationPhrase()` lets a script inject its own strings, and
   * the table is shared by every Lua state so phrases registered in one script are visible in
   * the others - the same scoping Psych's static `phrases` map has.
   */
  static final translationPhrases:StringMap<String> = new StringMap<String>();
  static final TRANSLATION_KEY_CHARS:EReg = ~/[~&\\\/;:<>#.,'"%?!]/g;

  /**
   * The API functions this script registered, keyed by the Lua name.
   *
   * `llua` keeps one *global* callback table (`Lua_helper.callbacks`) shared by every Lua state,
   * so a plain `add_callback` would let the last script loaded win every name. Instead each script
   * keeps its own copy here, and {@link funkin.modding.psych.PsychLuaManager} points the global
   * table at the running script's map while that script executes, so an API call always lands on
   * the script that made it.
   */
  public final closures:StringMap<Dynamic> = new StringMap<Dynamic>();

  /**
   * Tweens this script started through `doTween*` / `noteTween*` / `startTween`, keyed by the
   * tag Psych's `cancelTween(tag)` names. Psych cancels a tween by tag; without this table a
   * `cancelTween` call was a silent no-op and Show Time!'s battle/switch mode kept tweening the
   * strums into the wrong spot.
   */
  final activeTweens:Map<String, FlxTween> = new Map<String, FlxTween>();

  /**
   * The state new sprites are added to, or `null` outside gameplay.
   */
  public var host:Null<PsychLuaHost> = null;

  public function new(script:PsychLuaScript)
  {
    this.script = script;
    // Object lookups are global across scripts (Psych keeps one shared variable table), so the
    // store registers its entries with their owning script.
    objects.owner = script;
  }

  /**
   * Bind a host and register every function.
   */
  public function install(host:Null<PsychLuaHost>):Void
  {
    this.host = host;

    // MicroMod 的导出 API 先注册：`registerAll()` 里的内置函数随后覆盖同名导出，
    // 保证「内置优先、micromod 绝不覆盖内置」。
    funkin.modding.micromod.MicroModApi.installInto(this);

    registerAll();
  }

  function state():State
  {
    return script.state;
  }

  /* ===================== object resolution ===================== */
  /**
   * Resolve a Psych object name to the V-Slice object that holds it.
   *
   * @param name `boyfriend`, `dad`, `gf`, a camera name, the group a character lives in, or a tag
   *        this script created.
   * @return The object, or `null` when the name means nothing here.
   */
  public function resolve(name:String):Dynamic
  {
    if (name == null || name.length == 0) return null;

    // `notes.members[3]` / `strumLineNotes.members[7]` - Psych's `getObjectDirectly` reaches
    // group members through the `members` array syntax, and mods address notes this way for
    // shaders (`setSpriteShader('notes.members['..i..']', 'red')` in Show Time!'s hud.lua).
    var groupMember:EReg = GROUP_MEMBER_PATH;
    if (groupMember.match(name))
    {
      var memberIndex:Null<Int> = Std.parseInt(groupMember.matched(2));
      if (memberIndex == null) return null;
      return resolveGroupMember(groupMember.matched(1), memberIndex);
    }
    var playState:Null<PlayState> = host?.playState();

    switch (name)
    {
      case 'boyfriend', 'bf', 'player':
        return host?.boyfriend();
      case 'dad', 'opponent':
        return host?.opponent();
      case 'gf', 'girlfriend':
        return host?.girlfriend();
      // Psych keeps the cast in sprite groups and scripts position them through those; the group is
      // the anchor the character's own offset is measured from, which is what the stand-in exposes.
      case 'boyfriendGroup', 'bfGroup':
        return anchorFor(host?.boyfriend());
      case 'dadGroup', 'opponentGroup':
        return anchorFor(host?.opponent());
      case 'gfGroup', 'girlfriendGroup':
        return anchorFor(host?.girlfriend());
      case 'game', 'playstate', 'PlayState':
        return playState;
      case 'camera', 'camGame', 'camgame':
        return playState?.camGame;
      // Scripts pin the camera by writing `camFollow.x`/`camFollow.y` every frame.
      case 'camFollow', 'camFollowPos':
        return playState?.cameraFollowPoint;
      case 'camHUD', 'camhud', 'hudCamera':
        return playState?.camHUD;
      case 'camOther', 'camother':
        return playState?.camOther;
      case 'camCutscene', 'camcutscene':
        return playState?.camCutscene;
      // Psych exposes the video sprite as `game.videoCutscene`. Scripts that load a video with
      // `playOnLoad = false` start it later via `callMethod('videoCutscene.play')` (Pibby
      // Rescript does this at step 3344); without this root `callMethod` falls back to PlayState
      // and warns "target not found", so the deferred video never plays.
      case 'videoCutscene':
        return funkin.play.cutscene.VideoCutscene.currentVideoSprite();
      // 自定义 API `setVideoBackground()` 建出来的背景视频精灵。暴露成 tag 之后，
      // `setProperty('videoBackground.alpha', 0.5)` / `doTweenX('bg', 'videoBackground', …)` /
      // `setObjectOrder('videoBackground', 0)` 这些通用接口全部直接可用。
      case 'videoBackground', 'videobg', 'bgVideo':
        return funkin.play.cutscene.VideoBackground.currentSprite();
      // The health bar icons and bar keep Psych's names in V-Slice.
      case 'iconP1':
        return playState?.iconP1;
      case 'iconP2':
        return playState?.iconP2;
      case 'healthBar':
        return playState?.healthBar;
      case 'healthBarBG':
        return playState?.healthBarBG;
      // HUD pieces V-Slice rebuilt under different names. The time bar now exists for real (see
      // `PlayState.initSongProgressBar`) and mods place their own art relative to it
      // (`Akage Reimagined/scripts/icons.lua` does `getProperty('timeBar.x') - 440`), so hand back
      // the real objects. Only when the bar is disabled do scripts get the harmless stand-in.
      // `scoreTxt` is NOT stubbed: V-Slice's real `scoreText` must hide when the mod hides it,
      // otherwise the engine's score line stays on top of the mod's custom HUD.
      case 'timeBar':
        return (playState?.songProgressBar : Dynamic) ?? hudStub(playState);
      case 'timeTxt':
        return (playState?.songProgressText : Dynamic) ?? hudStub(playState);
      case 'timeBarBG':
        return (playState?.songProgressBG : Dynamic) ?? hudStub(playState);
      case 'comboGroup', 'rating', 'botplayTxt', 'botplayText', 'countdownReady', 'countdownSet', 'countdownGo', 'skipText':
        return hudStub(playState);
      case 'scoreTxt':
        return playState?.scoreText;
      // `getProperty('playerStrums.length')` / `opponentStrums.length` / `notes.length` are walked
      // every frame by global scripts. Only the length is read off the root; members are reached
      // through `*FromGroup`, so a length-bearing stand-in is enough.
      case 'playerStrums', 'playerStrumline':
        return groupLengthStandin(playState?.playerStrumline);
      case 'opponentStrums', 'opponentStrumline':
        return groupLengthStandin(playState?.opponentStrumline);
      case 'strumLineNotes', 'strums':
        var playerCount:Int = playState?.playerStrumline?.strumlineNotes?.length ?? 0;
        var opponentCount:Int = playState?.opponentStrumline?.strumlineNotes?.length ?? 0;
        return untyped {length: playerCount + opponentCount};
      case 'notes':
        return untyped {length: PsychLuaManager.spawnedNoteCount()};
      // Psych's judgement rating table; custom note-type scripts iterate it from `goodNoteHit`.
      // V-Slice scores differently, so expose an empty table - the lookup simply misses and the
      // script keeps running instead of dying on `nil - 1`.
      case 'ratingsData':
        return untyped {length: 0};
      // `getProperty('unspawnNotes.length')` walks every chart note in `onCreate`. Only the length
      // is read that way; members are addressed through `getPropertyFromGroup`/`setPropertyFromGroup`.
      case 'unspawnNotes', 'unSpawnNotes':
        return untyped {length: PsychLuaManager.unspawnCount()};
      default:
    }

    var sprite:Null<FlxSprite> = objects.getSprite(name);
    if (sprite != null) return sprite;

    var text:Null<FlxText> = objects.getText(name);
    if (text != null) return text;

    // Objects a script created through `createInstance` (FlxBackdrop & friends), keyed by tag.
    return PsychLuaManager.luaVariables.get(name);
  }

  /**
   * The group stand-in for a character, or `null` when that slot is empty.
   */
  function anchorFor(character:Null<BaseCharacter>):Null<PsychCharacterAnchor>
  {
    return character == null ? null : new PsychCharacterAnchor(character);
  }

  /**
   * A lightweight `{length}` stand-in for a strumline, for `getProperty('playerStrums.length')`.
   */
  function groupLengthStandin(line:Null<Strumline>):Dynamic
  {
    return untyped {length: line?.strumlineNotes?.length ?? 0};
  }

  /**
   * A harmless sprite-shaped stand-in for a Psych HUD element V-Slice does not keep under that
   * name (combo group, rating sprite, botplay label, countdown sprites, and the time bar when the
   * player has disabled it). Reads return numeric/boolean defaults anchored at the health bar so
   * arithmetic like `getProperty('timeBar.x') - 440` still produces sane coordinates; writes are
   * accepted and discarded, so `setProperty('timeBar.visible', false)` neither errors nor hides
   * anything real.
   */
  function hudStub(playState:Null<PlayState>):Dynamic
  {
    var barX:Float = playState?.healthBar?.x ?? 0;
    var barY:Float = playState?.healthBar?.y ?? 0;
    return untyped {
      x: barX,
      y: barY,
      width: 0,
      height: 0,
      alpha: 1,
      angle: 0,
      visible: true,
      flipX: false,
      flipY: false,
      color: 0xFFFFFFFF,
      text: '',
      antialiasing: true,
      scale: {
        x: 1,
        y: 1
      },
      origin: {x: 0, y: 0},
      offset: {x: 0, y: 0}
    };
  }

  /**
   * Read a Psych property path, for example `boyfriend.x` or `singAnimations[0]`.
   *
   * @param path The path.
   * @return The value, or `null`.
   */
  public function getProperty(path:String, allowMaps:Bool = false):Dynamic
  {
    if (path == null || path.length == 0) return null;

    // Root segment in `group.members[N]` (or `group.members[N].field`) form, e.g. the note
    // shader probes `getProperty('notes.members[0].shader')` in hud.lua.
    var groupMember:EReg = GROUP_MEMBER_FIELD_PATH;
    if (groupMember.match(path))
    {
      var memberIndex:Null<Int> = Std.parseInt(groupMember.matched(2));
      if (memberIndex == null) return null;
      var member:Null<FlxSprite> = resolveGroupMember(groupMember.matched(1), memberIndex);
      if (member == null) return null;
      var rest:Null<String> = groupMember.matched(3);
      return rest == null ? member : readPath(member, rest);
    }

    var separator:Int = firstPathSeparator(path);
    if (separator < 0) return readBareProperty(path);

    var rootName:String = path.substring(0, separator);
    var root:Dynamic = resolve(rootName);
    if (root == null) root = readBareProperty(rootName);
    if (root == null) return null;

    return readPath(root, path.substr(separator + 1), allowMaps);
  }

  /**
   * Read one of Psych's PlayState-level names, which have no object in front of them.
   *
   * @param name The bare name, for example `defaultCamZoom`.
   * @return The value, or `null` when the name means nothing here.
   */
  function readBareProperty(name:String):Dynamic
  {
    var playState:Null<PlayState> = host?.playState();
    if (playState == null) return null;

    return switch (name)
    {
      case 'defaultCamZoom', 'camZoom': playState.psychDefaultZoom ?? playState.currentCameraZoom;
      case 'cameraSpeed': playState.psychCameraSpeed;
      case 'camZoomingDecay': playState.psychCamZoomingDecay;
      case 'health': playState.health;
      case 'score': playState.songScore;
      // Psych's `PlayState.combo` / `misses` fields (`source-p` PlayState.hx:177): scripts read
      // them with bare `getProperty('combo')` (hud.lua's goodNoteHit compares it every note hit),
      // and a null here kills the callback with "compare number with nil".
      case 'combo': Highscore.tallies.combo;
      case 'misses': Highscore.tallies.missed;
      // Psych's directional sing animation table. Note-type scripts index it with
      // `singAnimations[math.abs(dir)+1]`; Psych hands Lua arrays 1-based, so slot 1 is LEFT. The
      // four names repeat so the player's 4-7 lane range resolves too instead of hitting `nil`.
      case 'singAnimations':
        ['singLEFT', 'singDOWN', 'singUP', 'singRIGHT', 'singLEFT', 'singDOWN', 'singUP', 'singRIGHT'];
      case 'strumsBlocked':
        var blocked:Bool = playState.playerStrumline?.psychInputBlocked == true;
        [blocked, blocked, blocked, blocked];
      case 'showRating': playState.psychShowRating;
      case 'showCombo', 'showComboNum': playState.psychShowCombo;
      case 'isCameraOnForcedPos': playState.psychCameraForcedPos;
      // Psych's time-bar globals: `songPercent` is the 0..1 playhead and `songLength` the track's
      // length in ms. Mods time their own HUD off them, and a `nil` here aborts the whole callback
      // on the first arithmetic.
      case 'songPercent': playState.songPercent;
      case 'songLength': FlxG.sound.music?.length ?? 0.0;
      case 'camZooming': playState.psychCamZooming;
      default: null;
    };
  }

  /**
   * Write a Psych property path.
   *
   * @param path The path.
   * @param value The value to set.
   * @return Whether the write went through.
   */
  public function setProperty(path:String, value:Dynamic, allowMaps:Bool = false):Bool
  {
    if (path == null || path.length == 0) return false;

    // 隐藏 HUD 时把「同一件东西的其它部分」一起隐藏。
    //
    // 脚本隐藏 HUD 通常是逐个对象写 `visible = false`（`timeBar`、`healthBar`、`scoreTxt`…）。
    // 但引擎这边一件 HUD 由两三个对象拼成：时间条 = 底轨 + 填充 + 文字，血条 = 边框图 + 填充条。
    // 只隐藏填充条，底轨/边框就留在屏幕上 —— 这正是「隐藏 HUD 后进度条和血条边框还在」。
    if (path == 'timeBar.visible' || path == 'timeTxt.visible' || path == 'healthBar.visible' || path == 'healthBarBG.visible')
    {
      var hidden:Bool = value == false;
      var state:Null<PlayState> = host?.playState();
      if (state != null)
      {
        if (path == 'timeBar.visible' || path == 'timeTxt.visible')
        {
          if (state.songProgressBar != null) state.songProgressBar.visible = !hidden;
          if (state.songProgressBG != null) state.songProgressBG.visible = !hidden;
          if (state.songProgressText != null) state.songProgressText.visible = !hidden;
        }
        else
        {
          if (state.healthBar != null) state.healthBar.visible = !hidden;
          if (state.healthBarBG != null) state.healthBarBG.visible = !hidden;
        }
        return true;
      }
    }

    // Root segment in `group.members[N]` (or `group.members[N].field`) form.
    var groupMember:EReg = GROUP_MEMBER_FIELD_PATH;
    if (groupMember.match(path))
    {
      var memberIndex:Null<Int> = Std.parseInt(groupMember.matched(2));
      if (memberIndex == null) return false;
      var member:Null<FlxSprite> = resolveGroupMember(groupMember.matched(1), memberIndex);
      if (member == null) return false;
      var rest:Null<String> = groupMember.matched(3);
      if (rest == null) return false;
      if (writeMemberField(member, rest, value)) return true;
      return writePath(member, rest, value, allowMaps);
    }

    var separator:Int = firstPathSeparator(path);
    if (separator < 0) return writeBareProperty(path, value);

    var rootName:String = path.substring(0, separator);
    var restPath:String = path.substr(separator + 1);

    // Camera zoom needs the engine's baseline fields. V-Slice re-applies `currentCameraZoom` to
    // the game camera every frame (`FlxG.camera.zoom = currentCameraZoom * bopMultiplier`) and
    // decays `camHUD.zoom` toward `defaultHUDCameraZoom`, so a script's direct write would be
    // erased within the same frame - Show Time!'s hud.lua pins `camGame.zoom` to 0.3 (the
    // Deltarune framing) every `onUpdate` and never sees it stick. Psych's engine only ever
    // decays toward its baseline, so routing the write into the baseline reproduces it: the
    // written zoom persists and the beat bop still pulses around it.
    if (restPath == 'zoom')
    {
      var playState:Null<PlayState> = host?.playState();
      switch (rootName.toLowerCase())
      {
        case 'camgame' | 'camera':
          if (playState != null)
          {
            var amount:Float = toFloat(value);
            playState.cancelCameraZoomTween();
            playState.currentCameraZoom = amount;
            playState.cameraBopMultiplier = 1.0;
            playState.camGame.zoom = amount;
          }
          return true;

        case 'camhud' | 'hudcamera':
          if (playState != null)
          {
            var amount:Float = toFloat(value);
            playState.defaultHUDCameraZoom = amount;
            playState.camHUD.zoom = amount;
          }
          return true;

        default:
      }
    }

    var root:Dynamic = resolve(rootName);
    if (root == null) root = readBareProperty(rootName);
    if (root == null) return false;

    return writePath(root, restPath, value);
  }

  /**
   * Write one of Psych's PlayState-level names.
   *
   * `defaultCamZoom` is the one that matters in practice: Psych scripts set it constantly to pin
   * the song's baseline camera zoom, and without it the stage is framed at the wrong scale - which
   * reads as the background being the wrong size and in the wrong place.
   *
   * @param name The bare name.
   * @param value The value to set.
   * @return Whether the write went through.
   */
  function writeBareProperty(name:String, value:Dynamic):Bool
  {
    var playState:Null<PlayState> = host?.playState();
    if (playState == null) return false;

    switch (name)
    {
      case 'cameraSpeed':
        return setCameraSpeed(value);

      case 'defaultCamZoom', 'camZoom':
        playState.psychDefaultZoom = toFloat(value);
        // Eased: Psych's update loop lerps the camera toward `defaultCamZoom` every frame, so a
        // script writing the base zoom mid-song glides instead of snapping.
        playState.resetCameraZoom(false);
        return true;

      // Psych 的 `camZoomingDecay`：底座缩放的衰减倍率（默认 1）。作者把它调小就是为了让缩放
      // 更慢更柔；写不进去的话，我们这边会按 1 收得比作者预期快得多，手感就成了「一下子缩完」。
      case 'camZoomingDecay':
        playState.psychCamZoomingDecay = toFloat(value);
        return true;

      case 'health':
        playState.health = toFloat(value);
        return true;

      case 'score':
        playState.songScore = toFloat(value);
        return true;

      // Psych's `PlayState.combo` / `misses` are plain fields; the tally structs are where this
      // engine keeps the same numbers (hud.lua resets the combo on a bad rating hit).
      case 'combo':
        Highscore.tallies.combo = Std.int(toFloat(value));
        return true;

      case 'misses':
        Highscore.tallies.missed = Std.int(toFloat(value));
        return true;

      case 'strumsBlocked':
        // Psych gates input per-strum with `strumsBlocked`; scripts set the whole array
        // (`setProperty('strumsBlocked', {b, b, b, b})`) to lock the player's keys during a
        // battle switch. Map it onto the player strumline's input gate.
        var line:Null<Strumline> = playState.playerStrumline;
        if (line == null) return false;

        var blocked:Bool = toBool(value);
        line.psychInputBlocked = blocked;
        line.clearHeldKeys();
        return true;

      // Psych's HUD toggles. `sin_ratings.lua` in Myths of Tubyland hides the rating pop-ups and
      // the combo counter in `onCreatePost`; with no place to store the flags the engine kept
      // drawing both, which is exactly what the mod was written to prevent.
      case 'showRating':
        playState.psychShowRating = toBool(value);
        return true;

      case 'showCombo', 'showComboNum':
        playState.psychShowCombo = toBool(value);
        return true;

      // Cutscene camera lock. `camFollow.x`/`camFollow.y` already route to `cameraFollowPoint`
      // (see `resolve()`); this is the switch that makes the camera stop following the cast and
      // sit on that point instead - Psych stage scripts set it in `onCreatePost` and then move
      // `camFollow` every frame for pans, close-ups and shake-free framing.
      case 'isCameraOnForcedPos':
        playState.psychCameraForcedPos = toBool(value);
        return true;

      // Psych's per-beat zoom bop switch. In Psych this is also the master gate for the per-frame
      // `FlxG.camera.zoom` lerp (`source-p` `PlayState.hx:1757`), so a script that turns it off owns
      // the zoom outright; V-Slice's bop amplitude is the same switch from the bop side.
      case 'camZooming':
        playState.psychCamZooming = toBool(value);
        playState.cameraBopIntensity = toBool(value) ? funkin.util.Constants.DEFAULT_BOP_INTENSITY : 1.0;
        return true;

      default:
        return false;
    }
  }

  /**
   * Walk the remaining path segments and read the final field.
   */
  function readPath(target:Dynamic, path:String, allowMaps:Bool = false):Dynamic
  {
    var segments:Array<String> = pathSegments(path);
    var current:Dynamic = target;

    for (i in 0...segments.length)
    {
      if (current == null) return null;
      current = readPathSegment(current, segments[i], allowMaps);
    }

    return segments.length == 0 ? null : current;
  }

  /**
   * Walk the remaining path segments and write the final field.
   */
  function writePath(target:Dynamic, path:String, value:Dynamic, allowMaps:Bool = false):Bool
  {
    var segments:Array<String> = pathSegments(path);
    var current:Dynamic = target;

    if (segments.length == 0) return false;

    for (i in 0...(segments.length - 1))
    {
      if (current == null) return false;
      current = readPathSegment(current, segments[i], allowMaps);
    }

    return current != null && writePathSegment(current, segments[segments.length - 1], value, allowMaps);
  }

  /**
   * Find where the root object ends in a dotted or indexed property path.
   */
  static function firstPathSeparator(path:String):Int
  {
    var dot:Int = path.indexOf('.');
    var bracket:Int = path.indexOf('[');
    if (dot < 0) return bracket;
    if (bracket < 0) return dot;
    return dot < bracket ? dot : bracket;
  }

  /**
   * Split `foo.bar[2].baz` into its field and array-index segments.
   */
  static function pathSegments(path:String):Array<String>
  {
    var result:Array<String> = [];
    var segment:StringBuf = new StringBuf();

    for (i in 0...path.length)
    {
      var character:String = path.charAt(i);
      if (character == '.' || character == '[' || character == ']')
      {
        if (segment.length > 0)
        {
          result.push(segment.toString());
          segment = new StringBuf();
        }
      }
      else
      {
        segment.add(character);
      }
    }

    if (segment.length > 0) result.push(segment.toString());
    return result;
  }

  /**
   * Read a field or a zero-based Haxe array index from a property path.
   */
  function readPathSegment(target:Dynamic, segment:String, allowMaps:Bool = false):Dynamic
  {
    if (Std.isOfType(target, Array))
    {
      var index:Null<Int> = Std.parseInt(segment);
      var values:Array<Dynamic> = cast target;
      if (index == null || index < 0 || index >= values.length) return null;
      return values[index];
    }

    // Psych's `allowMaps` routes the segment through the object's Map.get() instead of a
    // Reflect field lookup. Duck-typed so StringMap / IntMap / object maps all work.
    if (allowMaps && target != null && Reflect.hasField(target, 'get'))
    {
      try
      {
        return Reflect.callMethod(target, Reflect.field(target, 'get'), [segment]);
      }
      catch (e:Dynamic) {}
    }

    return readField(target, segment);
  }

  /**
   * Write a field or a zero-based Haxe array index in a property path.
   */
  function writePathSegment(target:Dynamic, segment:String, value:Dynamic, allowMaps:Bool = false):Bool
  {
    // `nil` 一律不写。脚本读到一个不存在的全局（例如拼错的 `defaultPlayerStrumX0`）就会把它
    // 原样传给 `setProperty(..., 'x', nil)`；写进去等于把 Float 字段砸成 0 ——
    // 四个 receptor 一起变 0 就是「音符全部叠在一起」。宁可不写，也不要写坏。
    if (value == null) return false;

    if (Std.isOfType(target, Array))
    {
      var index:Null<Int> = Std.parseInt(segment);
      var values:Array<Dynamic> = cast target;
      if (index == null || index < 0 || index >= values.length) return false;
      values[index] = value;
      return true;
    }

    if (allowMaps && target != null && Reflect.hasField(target, 'set'))
    {
      try
      {
        Reflect.callMethod(target, Reflect.field(target, 'set'), [segment, value]);
        return true;
      }
      catch (e:Dynamic) {}
    }

    return writeField(target, segment, value);
  }

  /**
   * Log a message from inside a Lua call.
   *
   * Everything the API does runs while Lua is executing, and re-entering Haxe's trace system from
   * there deadlocks the game, so log lines are written straight to stdout instead.
   *
   * Repeats are suppressed entirely: hud.lua probes four missing sustain-effect sprites once per
   * frame while the red flash tween runs, and even plain stdout writes stall the game then.
   */
  function logToConsole(message:String):Void
  {
    var line:String = '[lua:${script.fileName}] $message';
    if (!PsychLuaManager.markLoggedLine(line)) return;
    Sys.stdout().writeString('$line\n');
    PsychLuaManager.fileLog(line, true);
  }

  function readField(target:Dynamic, field:String):Dynamic
  {
    if (target == null) return null;

    try
    {
      return Reflect.getProperty(target, field);
    }
    catch (e:Dynamic)
    {
      return null;
    }
  }

  function writeField(target:Dynamic, field:String, value:Dynamic):Bool
  {
    if (target == null) return false;

    try
    {
      Reflect.setProperty(target, field, cast value);
      return true;
    }
    catch (e:Dynamic)
    {
      logToConsole('WARNING: could not set "$field" on ${target}: $e');
      return false;
    }
  }

  /* ===================== camera speed ===================== */
  /**
   * Psych's `cameraSpeed`, which V-Slice keeps as the camera's follow lerp rate.
   */
  public var cameraSpeed:Float = 1.0;

  function setCameraSpeed(value:Dynamic):Bool
  {
    var speed:Null<Float> = Std.parseFloat(Std.string(value));
    if (speed == null || Math.isNaN(speed)) return false;

    cameraSpeed = speed;
    host?.applyCameraSpeed(speed);
    return true;
  }

  /* ===================== function registration ===================== */
  function registerAll():Void
  {
    var s:State = state();

    registerProperty(s);
    registerSprites(s);
    registerAnimation(s);
    registerText(s);
    registerTween(s);
    registerTimer(s);
    registerCamera(s);
    registerGameState(s);
    registerSound(s);
    registerShaders(s);
    registerCompat(s);
    registerPsychExtras(s);
    registerParity(s);
    registerRemainingParity(s);

    // 模组自己的 `api/*.hx`（{@link PsychLuaCustomApi}）。放最后：它要拿 `closures` 判断重名，
    // 而此时内置 API 已经全部登记好，才谈得上「内置优先」。
    registerCustomApis();
  }

  /**
   * 把模组 `api/*.hx` 导出的函数挂到**这个脚本**的 Lua state 上。
   *
   * `llua` 的 C 闭包是 per-state 的，所以不能「注册一次全脚本共享」：每建一个 Lua 脚本都要在
   * 它自己的 state 上再装一遍。函数本体不存在这里 —— 它住在 `PsychLuaCustomApi` 的 hscript
   * 解释器里，这里只放一层转发。
   *
   * 重名一律让给内置：否则一个 mod 导出 `setProperty` 就能劫持所有脚本。
   */
  function registerCustomApis():Void
  {
    // 自省：脚本里 `for _,n in ipairs(getCustomLuaApis()) do print(n) end` 一次看全。
    // 先注册它再判空 —— 没有自定义 API 时，这个查询本身仍然应该可用（返回空表）。
    add('getCustomLuaApis', function():Array<String> return PsychLuaCustomApi.names());

    final names:Array<String> = PsychLuaCustomApi.names();
    if (names.length == 0) return;

    for (name in names)
    {
      if (PsychLuaCustomApi.isBuiltinName(name, closures)) continue;

      final apiName:String = name;
      add(apiName, Reflect.makeVarArgs(function(args:Array<Dynamic>):Dynamic {
        return PsychLuaCustomApi.invoke(apiName, args, host);
      }));
    }
  }

  /**
   * APIs Psych 0.6.3 exposes but the first compatibility layer shipped without. Every entry
   * below was checked against `source-p/psychlua` (FunkinLua / ExtraFunctions / TextFunctions /
   * DeprecatedFunctions / HScript). Calling a missing global aborts the rest of a mod script,
   * so even a read-only helper matters.
   *
   * Deliberately absent: the HScript multi-instance loaders (`addLuaScript` / `addHScript` and
   * friends), FlxAnimate sprites, and the gamepad family - V-Slice has no equivalent object to
   * map them onto, and a silent no-op would be worse than an honest "not registered".
   */
  function registerParity(s:State):Void
  {
    // ---------------------------------------------------------------- scripts
    // Psych 0.6.3 FunkinLua.hx:212-265. `callOnLuas` / `setOnLuas` are how one mod script
    // drives another (HUD scripts talking to stage scripts, etc).
    add('getRunningScripts', function():Dynamic
    {
      final names:Array<String> = [];
      for (lua in PsychLuaManager.scripts)
      {
        names.push(lua.fileName);
      }
      return names;
    });

    add('isRunning', function(scriptFile:String):Bool
    {
      if (scriptFile == null || scriptFile.length == 0) return false;
      for (lua in PsychLuaManager.scripts)
      {
        if (lua.fileName == scriptFile || StringTools.endsWith(lua.path, scriptFile)) return true;
      }
      return false;
    });

    function callAcross(funcName:String, args:Null<Array<Dynamic>>, ignoreSelf:Bool,
        exclusions:Null<Array<String>>):Dynamic
    {
      if (funcName == null || funcName.length == 0) return null;
      final callArgs:Array<Dynamic> = args == null ? [] : args;
      final skip:Array<String> = exclusions == null ? [] : exclusions;
      var result:Dynamic = null;
      for (lua in PsychLuaManager.scripts)
      {
        if (ignoreSelf && lua == script) continue;
        if (skip.contains(lua.fileName)) continue;
        try
        {
          final value:Dynamic = lua.call(funcName, callArgs);
          if (value != null) result = value;
        }
        catch (e:Dynamic)
        {
          // A Lua callback throwing must never cross the C boundary - Psych keeps going too.
        }
      }
      return result;
    }

    add('callOnLuas', function(funcName:String, ?args:Array<Dynamic> = null, ?ignoreStops:Bool = false,
      ?ignoreSelf:Bool = true, ?excludeScripts:Array<String> = null, ?excludeValues:Array<Dynamic> = null):Dynamic
    {
      return callAcross(funcName, args, ignoreSelf != false, excludeScripts);
    });
    add('callOnScripts', function(funcName:String, ?args:Array<Dynamic> = null, ?ignoreStops:Bool = false,
      ?ignoreSelf:Bool = true, ?excludeScripts:Array<String> = null, ?excludeValues:Array<Dynamic> = null):Dynamic
    {
      return callAcross(funcName, args, ignoreSelf != false, excludeScripts);
    });
    add('callOnHScript', function(funcName:String, ?args:Array<Dynamic> = null, ?ignoreStops:Bool = false,
      ?ignoreSelf:Bool = true, ?excludeScripts:Array<String> = null, ?excludeValues:Array<Dynamic> = null):Dynamic
    {
      // This port has one shared HScript host rather than per-script instances; forwarding to
      // the loaded Lua scripts keeps the cross-script call from disappearing entirely.
      return callAcross(funcName, args, ignoreSelf != false, excludeScripts);
    });
    add('callScript', function(luaFile:String, funcName:String, ?args:Array<Dynamic> = null):Dynamic
    {
      if (luaFile == null || funcName == null) return null;
      for (lua in PsychLuaManager.scripts)
      {
        if (lua.fileName == luaFile || StringTools.endsWith(lua.path, luaFile))
        {
          try
          {
            return lua.call(funcName, args == null ? [] : args);
          }
          catch (e:Dynamic)
          {
            return null;
          }
        }
      }
      return null;
    });

    // `publishGlobals()` pushes the shared variable table into every Lua state, so writing once
    // here is equivalent to Psych's per-script `setOnLuas` loop.
    add('setOnLuas', function(varName:String, arg:Dynamic, ?ignoreSelf:Bool = false,
      ?exclusions:Array<String> = null):Void
    {
      if (varName != null) PsychLuaManager.luaVariables.set(varName, arg);
    });
    add('setOnScripts', function(varName:String, arg:Dynamic, ?ignoreSelf:Bool = false,
      ?exclusions:Array<String> = null):Void
    {
      if (varName != null) PsychLuaManager.luaVariables.set(varName, arg);
    });
    add('setOnHScript', function(varName:String, arg:Dynamic, ?ignoreSelf:Bool = false,
      ?exclusions:Array<String> = null):Void
    {
      if (varName != null) PsychLuaManager.luaVariables.set(varName, arg);
    });

    // ---------------------------------------------------------------- sounds
    // Psych 0.6.3 FunkinLua.hx:1420-1505. An empty tag addresses the music itself.
    add('getSoundVolume', function(?tag:Null<String> = ''):Float
    {
      final music:Null<flixel.sound.FlxSound> = FlxG.sound.music;
      if (tag == null || tag.length == 0) return music == null ? 0 : music.volume;
      final snd:Null<funkin.audio.FunkinSound> = objects.sounds.get(tag);
      return snd == null ? 0 : snd.volume;
    });
    add('setSoundVolume', function(tag:Null<String>, value:Float):Void
    {
      final music:Null<flixel.sound.FlxSound> = FlxG.sound.music;
      if (tag == null || tag.length == 0)
      {
        if (music != null) music.volume = value;
        return;
      }
      final snd:Null<funkin.audio.FunkinSound> = objects.sounds.get(tag);
      if (snd != null) snd.volume = value;
    });
    add('getSoundTime', function(?tag:Null<String> = ''):Float
    {
      final music:Null<flixel.sound.FlxSound> = FlxG.sound.music;
      if (tag == null || tag.length == 0) return music == null ? 0 : music.time;
      final snd:Null<funkin.audio.FunkinSound> = objects.sounds.get(tag);
      return snd == null ? 0 : snd.time;
    });
    add('setSoundTime', function(tag:Null<String>, value:Float):Void
    {
      final music:Null<flixel.sound.FlxSound> = FlxG.sound.music;
      if (tag == null || tag.length == 0)
      {
        if (music != null) music.time = value;
        return;
      }
      final snd:Null<funkin.audio.FunkinSound> = objects.sounds.get(tag);
      if (snd != null) snd.time = value;
    });
    add('getSoundPitch', function(?tag:Null<String> = ''):Float
    {
      final target:Dynamic = (tag == null || tag.length == 0) ? FlxG.sound.music : objects.sounds.get(tag);
      if (target == null) return 1;
      try
      {
        final value:Dynamic = Reflect.getProperty(target, 'pitch');
        return value == null ? 1 : cast(value, Float);
      }
      catch (e:Dynamic)
      {
        return 1; // Builds without FLX_PITCH report 1 in Psych too.
      }
    });
    add('setSoundPitch', function(tag:Null<String>, value:Float, ?doPause:Bool = false):Void
    {
      final target:Dynamic = (tag == null || tag.length == 0) ? FlxG.sound.music : objects.sounds.get(tag);
      if (target == null) return;
      try
      {
        final wasPlaying:Bool = Reflect.getProperty(target, 'playing') == true;
        if (doPause == true) Reflect.callMethod(target, Reflect.field(target, 'pause'), []);
        Reflect.setProperty(target, 'pitch', value);
        if (doPause == true && wasPlaying) Reflect.callMethod(target, Reflect.field(target, 'play'), []);
      }
      catch (e:Dynamic) {}
    });
    add('soundFadeCancel', function(?tag:Null<String> = ''):Void
    {
      final target:Dynamic = (tag == null || tag.length == 0) ? FlxG.sound.music : objects.sounds.get(tag);
      if (target == null) return;
      try
      {
        final tween:Null<flixel.tweens.FlxTween> = Reflect.getProperty(target, 'fadeTween');
        if (tween != null) tween.cancel();
      }
      catch (e:Dynamic) {}
    });

    // ---------------------------------------------------------------- text
    // Psych 0.6.3 TextFunctions.hx:150-183.
    add('getTextSize', function(tag:String):Float
    {
      final txt:Null<FlxText> = objects.getText(tag);
      if (txt == null) return -1;
      // `FlxText.size` is a nullable getter; reading it directly makes null-safety inject an
      // implicit int() conversion that rejects null. Reflect keeps it a plain Dynamic.
      final size:Dynamic = Reflect.getProperty(txt, 'size');
      return size == null ? -1 : size;
    });
    add('getTextFont', function(tag:String):Dynamic
    {
      final txt:Null<FlxText> = objects.getText(tag);
      return txt == null ? null : txt.font;
    });
    add('getTextWidth', function(tag:String):Float
    {
      final txt:Null<FlxText> = objects.getText(tag);
      return txt == null ? 0 : txt.fieldWidth;
    });
    add('setTextAutoSize', function(tag:String, value:Bool):Void
    {
      final txt:Null<FlxText> = objects.getText(tag);
      if (txt == null) return;
      try
      {
        Reflect.setProperty(txt, 'autoSize', value == true);
      }
      catch (e:Dynamic) {}
    });

    // ---------------------------------------------------------------- mouse / keyboard
    // Psych 0.6.3 FunkinLua.hx:619-651 + ExtraFunctions.hx:19.
    function mouseButtonState(button:Null<String>, state:String):Bool
    {
      final which:String = (button == null ? 'left' : button.trim().toLowerCase());
      return switch (which)
      {
        case 'middle': Reflect.getProperty(FlxG.mouse, state + 'Middle') == true;
        case 'right': Reflect.getProperty(FlxG.mouse, state + 'Right') == true;
        default: Reflect.getProperty(FlxG.mouse, state) == true;
      };
    }
    add('mouseClicked', function(?button:Null<String> = 'left'):Bool return mouseButtonState(button, 'justPressed'));
    add('mousePressed', function(?button:Null<String> = 'left'):Bool return mouseButtonState(button, 'pressed'));
    add('mouseReleased', function(?button:Null<String> = 'left'):Bool return mouseButtonState(button, 'justReleased'));
    add('keyboardReleased', function(name:String):Bool
    {
      if (name == null) return false;
      // Same inlined-getter problem as `keyboardJustPressed` below: go through `checkStatus`.
      try
      {
        final key:Null<flixel.input.keyboard.FlxKey> = flixel.input.keyboard.FlxKey.fromString(name.toUpperCase());
        if (key == null) return false;
        return FlxG.keys.checkStatus(key, flixel.input.FlxInput.FlxInputState.JUST_RELEASED);
      }
      catch (e:Dynamic) {}
      try
      {
        return Reflect.getProperty(FlxG.keys.justReleased, name) == true;
      }
      catch (e:Dynamic)
      {
        return false;
      }
    });

    // ---------------------------------------------------------------- camera / misc
    add('addCameraScroll', function(?x:Float = 0, ?y:Float = 0):Void
    {
      host?.addCameraFollowPoint(x, y);
    });
    add('noteTweenDirection', function(tag:String, note:Int, value:Dynamic, duration:Float,
      ?ease:Null<String> = 'linear'):Void
    {
      // Psych tweens Note.direction, which V-Slice expresses as the sprite angle. Forward to the
      // existing noteTweenAngle implementation so the tween still lands on the note.
      final fn:Null<Dynamic> = closures.get('noteTweenAngle');
      if (fn == null) return;
      try
      {
        Reflect.callMethod(null, fn, [tag, note, value, duration, ease]);
      }
      catch (e:Dynamic) {}
    });
    add('objectsOverlap', function(obj1:String, obj2:String):Bool
    {
      final a:Dynamic = resolve(obj1);
      final b:Dynamic = resolve(obj2);
      if (a == null || b == null) return false;
      try
      {
        return FlxG.overlap(cast(a, flixel.FlxObject), cast(b, flixel.FlxObject)) == true;
      }
      catch (e:Dynamic)
      {
        return false;
      }
    });

    // ---------------------------------------------------------------- save data
    // Psych 0.6.3 ExtraFunctions.hx:96-138 uses one bound FlxSave per name.
    add('initSaveData', function(name:String, ?folder:Null<String> = 'psychenginemods'):Void
    {
      if (name == null || name.length == 0 || psychSaves.exists(name)) return;
      try
      {
        final save:flixel.util.FlxSave = new flixel.util.FlxSave();
        save.bind(name, folder == null ? null : folder);
        psychSaves.set(name, save);
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: initSaveData("$name") failed: $e');
      }
    });
    add('flushSaveData', function(name:String):Void
    {
      final save:Null<flixel.util.FlxSave> = name == null ? null : psychSaves.get(name);
      if (save == null) return;
      try
      {
        save.flush();
      }
      catch (e:Dynamic) {}
    });
    add('getDataFromSave', function(name:String, field:String, ?defaultValue:Dynamic = null):Dynamic
    {
      final save:Null<flixel.util.FlxSave> = name == null ? null : psychSaves.get(name);
      if (save == null || save.data == null) return defaultValue;
      return Reflect.hasField(save.data, field) ? Reflect.field(save.data, field) : defaultValue;
    });
    add('setDataFromSave', function(name:String, field:String, value:Dynamic):Void
    {
      final save:Null<flixel.util.FlxSave> = name == null ? null : psychSaves.get(name);
      if (save == null || save.data == null) return;
      Reflect.setField(save.data, field, value);
    });
    add('eraseSaveData', function(name:String):Void
    {
      final save:Null<flixel.util.FlxSave> = name == null ? null : psychSaves.get(name);
      if (save == null) return;
      try
      {
        save.erase();
      }
      catch (e:Dynamic) {}
      psychSaves.remove(name);
    });

    // ---------------------------------------------------------------- deprecated aliases
    // Psych 0.6.3 DeprecatedFunctions.hx. Mods still ship these in older charts.
    add('addAnimationByIndicesLoop', function(obj:String, name:String, prefix:String, indices:String,
      framerate:Int = 24):Void
    {
      final fn:Null<Dynamic> = closures.get('addAnimationByIndices');
      if (fn == null) return;
      try
      {
        Reflect.callMethod(null, fn, [obj, name, prefix, indices, framerate, true]);
      }
      catch (e:Dynamic) {}
    });
    add('luaSpritePlayAnimation', function(tag:String, name:String, forced:Bool = false):Void
    {
      final fn:Null<Dynamic> = closures.get('objectPlayAnimation');
      if (fn == null) return;
      try
      {
        Reflect.callMethod(null, fn, [tag, name, forced, 0]);
      }
      catch (e:Dynamic) {}
    });
    add('getPropertyLuaSprite', function(tag:String, variable:String):Dynamic
    {
      return getProperty('$tag.$variable', true);
    });
    add('setPropertyLuaSprite', function(tag:String, variable:String, value:Dynamic):Void
    {
      setProperty('$tag.$variable', value, true);
    });
    add('setLuaSpriteCamera', function(tag:String, camera:String = ''):Void
    {
      final fn:Null<Dynamic> = closures.get('setObjectCamera');
      if (fn == null) return;
      try
      {
        Reflect.callMethod(null, fn, [tag, camera]);
      }
      catch (e:Dynamic) {}
    });
    add('musicFadeIn', function(duration:Float, fromValue:Float = 0, toValue:Float = 1):Void
    {
      final music:Null<flixel.sound.FlxSound> = FlxG.sound.music;
      if (music == null) return;
      music.volume = fromValue;
      music.fadeIn(duration, fromValue, toValue);
    });
    add('musicFadeOut', function(duration:Float, toValue:Float = 0):Void
    {
      final music:Null<flixel.sound.FlxSound> = FlxG.sound.music;
      if (music != null) music.fadeOut(duration, toValue);
    });

    // ---------------------------------------------------------------- strings
    // Psych 0.6.3 ExtraFunctions.hx:210-223. These are used constantly by HUD scripts to
    // parse chart metadata, and a missing one aborts the rest of the callback.
    add('stringEndsWith', function(str:String, end:String):Bool
    {
      return str != null && end != null && StringTools.endsWith(str, end);
    });
    add('stringSplit', function(str:String, split:String):Dynamic
    {
      if (str == null) return [];
      return str.split(split == null ? '' : split);
    });
    add('stringTrim', function(str:String):String
    {
      return str == null ? '' : StringTools.trim(str);
    });

    // ---------------------------------------------------------------- sound fades
    add('soundFadeIn', function(tag:Null<String>, duration:Float, fromValue:Float = 0, toValue:Float = 1):Void
    {
      final target:Null<flixel.sound.FlxSound> = (tag == null || tag.length == 0)
        ? FlxG.sound.music : objects.sounds.get(tag);
      if (target != null) target.fadeIn(duration, fromValue, toValue);
    });
    add('soundFadeOut', function(tag:Null<String>, duration:Float, toValue:Float = 0):Void
    {
      final target:Null<flixel.sound.FlxSound> = (tag == null || tag.length == 0)
        ? FlxG.sound.music : objects.sounds.get(tag);
      if (target != null) target.fadeOut(duration, toValue);
    });

    // ---------------------------------------------------------------- score / rating
    // V-Slice does not expose Psych's `songMisses` / `songHits` / `ratingPercent` as writable
    // fields. Keep them in the shared variable table so scripts that write then read them stay
    // consistent; the engine HUD is deliberately not driven from here (it has its own scorer).
    function statValue(name:String):Float
    {
      final value:Dynamic = PsychLuaManager.luaVariables.get(name);
      return value == null ? 0 : value;
    }
    add('addMisses', function(value:Int = 0):Void PsychLuaManager.luaVariables.set('misses', statValue('misses') + value));
    add('addHits', function(value:Int = 0):Void PsychLuaManager.luaVariables.set('hits', statValue('hits') + value));
    add('setMisses', function(value:Int = 0):Void PsychLuaManager.luaVariables.set('misses', value));
    add('setHits', function(value:Int = 0):Void PsychLuaManager.luaVariables.set('hits', value));
    add('setRatingPercent', function(value:Float):Void PsychLuaManager.luaVariables.set('rating', value));
    add('setRatingName', function(value:String):Void PsychLuaManager.luaVariables.set('ratingName', value));
    add('setRatingFC', function(value:String):Void PsychLuaManager.luaVariables.set('ratingFC', value));
    add('updateScoreText', function():Void
    {
      // V-Slice rebuilds its score text itself; Psych scripts call this after changing score.
      // Intentionally a no-op - there is no separate cached text to refresh.
    });

    function applyBarColors(targetName:String, left:Null<String>, right:Null<String>):Void
    {
      final bar:Dynamic = resolve(targetName);
      if (bar == null) return;
      try
      {
        final leftColor:Dynamic = (left == null || left.length == 0) ? null : parseColor(left);
        final rightColor:Dynamic = (right == null || right.length == 0) ? null : parseColor(right);
        final setter:Null<Dynamic> = Reflect.field(bar, 'setColors');
        if (setter != null) Reflect.callMethod(bar, setter, [leftColor, rightColor]);
      }
      catch (e:Dynamic) {}
    }
    add('setHealthBarColors', function(left:String, right:String):Void applyBarColors('healthBar', left, right));
    add('setTimeBarColors', function(left:String, right:String):Void applyBarColors('timeBar', left, right));

    // ---------------------------------------------------------------- camera / pixel
    add('getCameraFollowX', function():Float
    {
      final point:Dynamic = host?.playState()?.cameraFollowPoint;
      return point == null ? 0 : point.x;
    });
    add('getCameraFollowY', function():Float
    {
      final point:Dynamic = host?.playState()?.cameraFollowPoint;
      return point == null ? 0 : point.y;
    });
    add('getPixelColor', function(obj:String, x:Int, y:Int):Int
    {
      final sprite:Dynamic = resolve(obj);
      if (sprite == null) return 0xFF000000;
      try
      {
        final pixels:BitmapData = sprite.pixels;
        return pixels.getPixel32(x, y);
      }
      catch (e:Dynamic)
      {
        return 0xFF000000;
      }
    });

    // ---------------------------------------------------------------- deprecated / reflection
    add('updateHitboxFromGroup', function(group:String, index:Int):Void
    {
      final sprite:Null<FlxSprite> = resolveGroupMember(group, index);
      if (sprite != null) sprite.updateHitbox();
    });
    add('luaSpriteAddAnimationByIndices', function(tag:String, name:String, prefix:String, indices:String,
      framerate:Int = 24, loop:Bool = true):Void
    {
      final fn:Null<Dynamic> = closures.get('addAnimationByIndices');
      if (fn == null) return;
      try
      {
        Reflect.callMethod(null, fn, [tag, name, prefix, indices, framerate, loop]);
      }
      catch (e:Dynamic) {}
    });
    add('instanceArg', function(instanceName:String, ?className:Null<String> = null):Dynamic
    {
      // Psych wraps an object created by `createInstance` so it can be passed as an argument to
      // another instance's constructor. Both live in the same shared variable table here.
      return PsychLuaManager.luaVariables.get(instanceName);
    });
    add('insertToCustomSubstate', function():Void
    {
      // `addLuaSprite` already routes into `PsychLuaManager.customSubstate` when one is open,
      // so a script calling this after add is a no-op rather than an error.
    });

    // ---------------------------------------------------------------- translations (Psych 0.7)
    // `Language.getPhrase()` in source-p/backend/Language.hx: look up the normalized key,
    // fall back to `defaultPhrase`, then to the key itself, then substitute `{1}`, `{2}`, ...
    // Without this, a mod that wraps it as `TR(key, default)` dies on the very first call in
    // onCreatePost (MythsOfTubbyland/stages/lakeside.lua:9) and the rest of that callback
    // never runs.
    add('getTranslationPhrase', function(key:Null<String>, ?defaultPhrase:Null<String> = null,
      ?values:Null<Array<Dynamic>> = null):String
    {
      if (key == null) return '';
      final normalized:String = translationKey(key);
      var phrase:Null<String> = translationPhrases.get(normalized);
      if (phrase == null) phrase = defaultPhrase;
      if (phrase == null) phrase = key;
      if (values != null)
      {
        for (i in 0...values.length)
        {
          phrase = phrase.replace('{${i + 1}}', Std.string(values[i]));
        }
      }
      return phrase;
    });
    add('addTranslationPhrase', function(key:Null<String>, ?phrase:Null<String> = null):Void
    {
      if (key == null || phrase == null) return;
      translationPhrases.set(translationKey(key), phrase);
    });
    // Psych's `getFileTranslation()` only rewrites a path when a phrase explicitly maps it.
    add('getFileTranslation', function(key:Null<String>):String
    {
      if (key == null) return '';
      final normalized:String = StringTools.trim(key).toLowerCase();
      final mapped:Null<String> = translationPhrases.get(normalized);
      return mapped == null ? key : mapped;
    });

    // ----------------------------------------------------- Discord RPC
    // Psych backend/Discord.hx 的 `changeDiscordPresence` / `changeDiscordClientID`。
    // discord.lua 这类模组每帧在 `onUpdatePost` 里调，缺失会每帧抛 `nil value`。
    // 本分支未编译 Discord RPC（`FEATURE_DISCORD_RPC` 未定义），做成空实现：既清掉报错，
    // 行为上也和 sandbox 关掉 RPC 时一致。要真同步 Rich Presence，开启该宏并接 DiscordClient 即可。
    add('changeDiscordClientID', function(?newID:String):Void
    {
      // 本分支的 clientID 是编译期常量，运行时切换无意义；保留接口仅避免脚本报错。
    });

    add('changeDiscordPresence', function(?details:String, ?state:String, ?smallImageKey:String, ?hasStartTimestamp:Bool, ?endTimestamp:Float, ?largeImageKey:String):Void
    {
      // 空实现：未编译 Discord RPC。参数按 Psych 签名原样接收，方便将来直接接到 DiscordClient。
    });

    // ----------------------------------------------------- 运行时追加脚本
    // Psych FunkinLua.hx 的 `addLuaScript`：`Intro.lua` 等会在 `onCreate` 里再拉一个脚本进来。
    // 缺失时 `Intro.lua` 的 `onCreate` 第一行就崩，整段逻辑跳过。
    add('addLuaScript', function(luaFile:String, ?ignoreAlreadyRunning:Bool = false):Void
    {
      PsychLuaManager.addRuntimeScript(luaFile, ignoreAlreadyRunning == true);
    });

    // ----------------------------------------------------- 转场贴纸
    // Psych 0.7 的 `changeTransStickers(modName)`：切换转场贴纸包。本分支没有贴纸子状态等价物，
    // 做成无害空实现，至少让调用它的脚本（bfbg.lua）的 `onCreate` 不再崩。
    add('changeTransStickers', function(?sticker:String):Void
    {
      // no-op：本分支无转场贴纸系统。
    });
  }

  /**
   * The last slice of Psych 0.6.3's callback surface: the 35 names registered by `source-p`
   * that the first compatibility waves left out. `registerParity`'s header used to declare the
   * gamepad / FlxAnimate / HScript-multi-instance families "deliberately absent" because V-Slice
   * had no equivalent object. That is no longer true - the engine now has `FlxGamepadManager`,
   * an `animate`-backed `FunkinSprite`, and a multi-script `PsychLuaManager` - so they are wired
   * up here instead. An absent global aborts the rest of a mod script, so every name Psych ships
   * is registered; where V-Slice genuinely has no subsystem (achievements, loading percentages)
   * the implementation keeps Psych's state semantics in a save slot rather than lying silently.
   */
  function registerRemainingParity(s:State):Void
  {
    // ------------------------------------------------------------- gamepad (ExtraFunctions.hx:21-58)
    // Psych passes button names as Strings and reflects into justPressed/pressed/justReleased.
    // flixel's git build uses the `FlxGamepadInputID` abstract, which has a macro-built
    // `fromString()`; unknown names resolve to NONE so a bad name is a clean `false`, not a throw.
    add('anyGamepadJustPressed', function(name:String):Bool
    {
      final id:Null<flixel.input.gamepad.FlxGamepadInputID> = flixel.input.gamepad.FlxGamepadInputID.fromString(name);
      return id != null && id != flixel.input.gamepad.FlxGamepadInputID.NONE && FlxG.gamepads.anyJustPressed(id);
    });
    add('anyGamepadPressed', function(name:String):Bool
    {
      final id:Null<flixel.input.gamepad.FlxGamepadInputID> = flixel.input.gamepad.FlxGamepadInputID.fromString(name);
      return id != null && id != flixel.input.gamepad.FlxGamepadInputID.NONE && FlxG.gamepads.anyPressed(id);
    });
    add('anyGamepadReleased', function(name:String):Bool
    {
      final id:Null<flixel.input.gamepad.FlxGamepadInputID> = flixel.input.gamepad.FlxGamepadInputID.fromString(name);
      return id != null && id != flixel.input.gamepad.FlxGamepadInputID.NONE && FlxG.gamepads.anyJustReleased(id);
    });
    add('gamepadAnalogX', function(id:Int, ?leftStick:Bool = true):Float
    {
      final pad:Null<flixel.input.gamepad.FlxGamepad> = FlxG.gamepads.getByID(id);
      if (pad == null) return 0.0;
      return leftStick == false ? pad.getXAxis(flixel.input.gamepad.FlxGamepadInputID.RIGHT_ANALOG_STICK)
        : pad.getXAxis(flixel.input.gamepad.FlxGamepadInputID.LEFT_ANALOG_STICK);
    });
    add('gamepadAnalogY', function(id:Int, ?leftStick:Bool = true):Float
    {
      final pad:Null<flixel.input.gamepad.FlxGamepad> = FlxG.gamepads.getByID(id);
      if (pad == null) return 0.0;
      return leftStick == false ? pad.getYAxis(flixel.input.gamepad.FlxGamepadInputID.RIGHT_ANALOG_STICK)
        : pad.getYAxis(flixel.input.gamepad.FlxGamepadInputID.LEFT_ANALOG_STICK);
    });
    add('gamepadJustPressed', function(id:Int, name:String):Bool
    {
      final pad:Null<flixel.input.gamepad.FlxGamepad> = FlxG.gamepads.getByID(id);
      if (pad == null || name == null) return false;
      return Reflect.getProperty(pad.justPressed, name) == true;
    });
    add('gamepadPressed', function(id:Int, name:String):Bool
    {
      final pad:Null<flixel.input.gamepad.FlxGamepad> = FlxG.gamepads.getByID(id);
      if (pad == null || name == null) return false;
      return Reflect.getProperty(pad.pressed, name) == true;
    });
    add('gamepadReleased', function(id:Int, name:String):Bool
    {
      final pad:Null<flixel.input.gamepad.FlxGamepad> = FlxG.gamepads.getByID(id);
      if (pad == null || name == null) return false;
      return Reflect.getProperty(pad.justReleased, name) == true;
    });

    // ------------------------------------------------------------- file IO (ExtraFunctions.hx:163-205)
    // All disk IO stays behind #if sys. Paths mirror Psych: relative paths are mod-aware via
    // PsychMods.findFile, `absolute` skips that lookup. Failures return false / '' rather than
    // throwing across the Lua C boundary.
    add('saveFile', function(path:String, content:String, ?absolute:Bool = false):Bool
    {
      #if sys
      if (path == null || path.length == 0) return false;
      final target:String = absolute == true ? path : modWritablePath(path);
      try
      {
        sys.io.File.saveContent(target, content);
        return true;
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: saveFile("$path") failed: $e');
        return false;
      }
      #else
      return false;
      #end
    });
    add('deleteFile', function(path:String, ?ignoreModFolders:Bool = false, ?absolute:Bool = false):Bool
    {
      #if sys
      if (path == null || path.length == 0) return false;
      try
      {
        var target:String = path;
        if (absolute != true) target = PsychMods.findFile(path, ignoreModFolders == true) ?? modWritablePath(path);
        if (sys.FileSystem.exists(target))
        {
          sys.FileSystem.deleteFile(target);
          return true;
        }
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: deleteFile("$path") failed: $e');
      }
      return false;
      #else
      return false;
      #end
    });
    add('getTextFromFile', function(path:String, ?ignoreModFolders:Bool = false):String
    {
      #if sys
      if (path == null || path.length == 0) return '';
      try
      {
        final found:Null<String> = PsychMods.findFile(path, ignoreModFolders == true);
        final target:String = found ?? path;
        if (sys.FileSystem.exists(target)) return sys.io.File.getContent(target);
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: getTextFromFile("$path") failed: $e');
      }
      return '';
      #else
      return '';
      #end
    });
    add('directoryFileList', function(folder:String):Dynamic
    {
      final list:Array<String> = [];
      #if sys
      if (folder == null || folder.length == 0) return list;
      try
      {
        if (sys.FileSystem.exists(folder))
        {
          for (entry in sys.FileSystem.readDirectory(folder))
          {
            if (!list.contains(entry)) list.push(entry);
          }
        }
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: directoryFileList("$folder") failed: $e');
      }
      #end
      return list;
    });

    // ------------------------------------------------------------- runtime scripts (FunkinLua.hx)
    add('removeLuaScript', function(luaFile:String, ?ignoreStops:Bool = false):Bool
    {
      return PsychLuaManager.removeRuntimeScript(luaFile);
    });
    add('addHScript', function(hscriptFile:String, ?ignoreAlreadyRunning:Bool = false):Void
    {
      // This port drives HScript through the shared PsychHScript host and has no per-file HScript
      // instance registry to add to. Route to the runtime script loader so a same-named script at
      // least becomes available; an HScript file the manager cannot load is reported, not fatal.
      PsychLuaManager.addRuntimeScript(hscriptFile, ignoreAlreadyRunning == true);
    });
    add('removeHScript', function(hscriptFile:String, ?ignoreStops:Bool = false):Bool
    {
      return PsychLuaManager.removeRuntimeScript(hscriptFile);
    });
    add('removeVar', function(name:String):Void
    {
      if (name != null) PsychLuaManager.luaVariables.remove(name);
    });

    // ------------------------------------------------------------- callbacks (HScript.hx:301-320)
    // Psych's createCallback binds a caller-supplied Lua function under `name`. linc_luajit's
    // Convert.fromLua cannot represent LUA_TFUNCTION (the case is commented out upstream), so the
    // callback arrives in Haxe as null - but the raw function is still on the Lua stack at index
    // 2 when this Haxe stub runs. Bind it directly with pushvalue/setglobal: the script then calls
    // `name()` as an ordinary Lua global, which is exactly Psych's semantics and never crosses
    // the Haxe trampoline (a Haxe trampoline would try to Reflect-call a Lua function and crash).
    add('createCallback', function(name:String, func:Dynamic):Void
    {
      if (name == null || name.length == 0) return;
      bindLuaArgumentAsGlobal(name, 2);
    });
    add('createGlobalCallback', function(name:String, func:Dynamic):Void
    {
      if (name == null || name.length == 0) return;
      // Global variant: bind on this state now, and remember the name so the next publishGlobals
      // can mirror it. No installed mod uses this, so a per-state binding is a faithful-enough
      //降级 without risking a native crash from re-pushing a dead function reference.
      bindLuaArgumentAsGlobal(name, 2);
    });

    // ------------------------------------------------------------- reflection (ReflectionFunctions.hx)
    add('callMethodFromClass', function(className:String, funcToRun:String, ?args:Array<Dynamic>):Dynamic
    {
      if (className == null || funcToRun == null) return null;
      var cls:Null<Dynamic> = Type.resolveClass(className);
      if (cls == null) cls = Type.resolveClass('funkin.' + className);
      if (cls == null)
      {
        logToConsole('WARNING: callMethodFromClass("$className") class not found.');
        return null;
      }
      try
      {
        return Reflect.callMethod(cls, Reflect.field(cls, funcToRun), args == null ? [] : args);
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: callMethodFromClass("$className.$funcToRun") failed: $e');
        return null;
      }
    });
    add('addToGroup', function(group:String, tag:String, ?index:Int = -1):Void
    {
      final idx:Int = index ?? -1;
      final sprite:Null<FlxSprite> = objects.getSprite(tag) ?? resolveSprite(tag);
      if (sprite == null) return;
      final target:Dynamic = resolve(group);
      if (target == null) return;
      try
      {
        if (idx < 0)
        {
          if (Std.isOfType(target, Array)) target.push(sprite);
          else target.add(sprite);
        }
        else target.insert(idx, sprite);
      }
      catch (e:Dynamic) {}
    });
    add('removeFromGroup', function(group:String, ?index:Int = -1, ?tag:String = null, ?destroy:Bool = true):Void
    {
      final idx:Int = index ?? -1;
      final target:Dynamic = resolve(group);
      if (target == null) return;
      try
      {
        var sprite:Null<FlxSprite> = (tag == null) ? null : (objects.getSprite(tag) ?? resolveSprite(tag));
        if (Std.isOfType(target, Array))
        {
          if (sprite != null) target.remove(sprite);
          else if (idx >= 0 && idx < target.length) sprite = target[idx];
          if (sprite != null && destroy == true) sprite.destroy();
        }
        else
        {
          final members:Array<Dynamic> = target.members;
          if (sprite == null && idx >= 0 && idx < members.length) sprite = members[idx];
          if (sprite != null)
          {
            target.remove(sprite, true);
            if (destroy == true) sprite.destroy();
          }
        }
      }
      catch (e:Dynamic) {}
    });

    // ------------------------------------------------------------- FlxAnimate (FlxAnimateFunctions.hx)
    // V-Slice's FunkinSprite is animate-backed; `anim` exposes addBySymbol / addBySymbolIndices.
    // A plain Lua-made sprite has no symbol controller, so those calls are a clean no-op there.
    add('makeFlxAnimateSprite', function(?x:Float = 0, ?y:Float = 0, ?tag:String = ''):Dynamic
    {
      final spr:FunkinSprite = new FunkinSprite(x, y);
      if (tag != null && tag.length > 0) objects.sprites.set(tag, spr);
      return spr;
    });
    add('loadAnimateAtlas', function(tag:String, path:String, ?library:String = ''):Void
    {
      final spr:Null<FlxSprite> = objects.getSprite(tag) ?? resolveSprite(tag);
      if (spr == null) return;
      try
      {
        if (Std.isOfType(spr, FunkinSprite)) cast(spr, FunkinSprite).loadTextureAtlas(path, library);
      }
      catch (e:Dynamic) {}
    });
    add('addAnimationBySymbol', function(tag:String, name:String, prefix:String, ?framerate:Float = 24, ?loop:Bool = false):Void
    {
      addSymbolAnim(tag, name, prefix, null, framerate, loop);
    });
    add('addAnimationBySymbolIndices', function(tag:String, name:String, prefix:String, indices:Dynamic, ?framerate:Float = 24, ?loop:Bool = false):Void
    {
      addSymbolAnim(tag, name, prefix, parseAnimationIndices(indices), framerate, loop);
    });

    // ------------------------------------------------------------- misc (FunkinLua.hx / LoadingState)
    add('loadMultipleFrames', function(variable:String, images:Array<String>):Void
    {
      // Psych swaps in a multi-atlas frame set. V-Slice has no runtime multi-atlas builder that
      // can be applied after creation; keep the call harmless and log once so a mod relying on the
      // visual change is diagnosable rather than silently broken.
      logToConsole('INFO: loadMultipleFrames("$variable") - V-Slice builds atlases at load time; runtime swap skipped.');
    });
    add('getLoadMax', function():Int return 100);
    add('getLoaded', function():Int return 100);
    add('startDialogue', function(dialogueFile:String, ?music:String = null):Bool
    {
      // Dialogue cutscenes are driven by per-song event scripts in V-Slice, not a runtime
      // DialogueBox with a JSON schema. The call is registered so scripts continue, but there is
      // no dialogue subsystem to hand the file to.
      logToConsole('INFO: startDialogue("$dialogueFile") - no runtime dialogue subsystem in this build.');
      return false;
    });

    // ------------------------------------------------------------- achievements (Achievements.hx)
    // V-Slice has no achievement backend. Keep Psych's observable state (exists / unlocked / score)
    // in a dedicated save so scripts that gate rewards on these calls see consistent values across
    // restarts. Unknown names behave like Psych: query -> null/-1, unlock -> null.
    final achSave:flixel.util.FlxSave = new flixel.util.FlxSave();
    try
    {
      achSave.bind('psychAchievements');
    }
    catch (e:Dynamic) {}
    final achUnlocked:StringMap<Bool> = new StringMap<Bool>();
    final achScores:StringMap<Float> = new StringMap<Float>();
    final achKnown:StringMap<Bool> = new StringMap<Bool>();

    add('achievementExists', function(name:String):Bool
    {
      if (name == null) return false;
      if (achKnown.exists(name)) return achKnown.get(name) ?? false;
      final known:Bool = Reflect.field(achSave.data, name) != null;
      achKnown.set(name, known);
      return known;
    });
    add('isAchievementUnlocked', function(name:String):Dynamic
    {
      if (name == null || !achievementKnown(name, achSave, achKnown)) return null;
      if (achUnlocked.exists(name)) return achUnlocked.get(name);
      final value:Dynamic = Reflect.field(achSave.data, name + '_unlocked');
      final unlocked:Bool = value == true;
      achUnlocked.set(name, unlocked);
      return unlocked;
    });
    add('unlockAchievement', function(name:String):Dynamic
    {
      if (name == null || !achievementKnown(name, achSave, achKnown)) return null;
      achUnlocked.set(name, true);
      Reflect.setField(achSave.data, name + '_unlocked', true);
      try
      {
        achSave.flush();
      }
      catch (e:Dynamic) {}
      return true;
    });
    add('getAchievementScore', function(name:String):Float
    {
      if (name == null || !achievementKnown(name, achSave, achKnown)) return -1;
      if (achScores.exists(name)) return achScores.get(name) ?? 0;
      final value:Dynamic = Reflect.field(achSave.data, name + '_score');
      final score:Float = (value is Float || value is Int) ? value : 0;
      achScores.set(name, score);
      return score;
    });
    add('setAchievementScore', function(name:String, ?value:Float = 0, ?saveIfNotUnlocked:Bool = true):Float
    {
      if (name == null || !achievementKnown(name, achSave, achKnown)) return -1;
      final score:Float = value == null ? 0 : value;
      achScores.set(name, score);
      Reflect.setField(achSave.data, name + '_score', score);
      if (saveIfNotUnlocked != false)
      {
        try
        {
          achSave.flush();
        }
        catch (e:Dynamic) {}
      }
      return score;
    });
    add('addAchievementScore', function(name:String, ?value:Float = 1, ?saveIfNotUnlocked:Bool = true):Float
    {
      return setAchievementScoreValue(name, (value == null ? 1 : value), saveIfNotUnlocked, achSave, achKnown, achScores);
    });
  }

  /**
   * Bind the Lua value at `argIndex` on the current call's stack as a global named `name`.
   * Used by createCallback/createGlobalCallback for caller-supplied Lua functions, which the Haxe
   * converter cannot represent but which remain on the stack while the native trampoline runs.
   */
  function bindLuaArgumentAsGlobal(name:String, argIndex:Int):Void
  {
    #if cpp
    if (Lua.type(state(), argIndex) != Lua.LUA_TFUNCTION) return;
    try
    {
      Lua.pushvalue(state(), argIndex);
      Lua.setglobal(state(), name);
    }
    catch (e:Dynamic) {}
    #end
  }

  /**
   * Resolve a relative path to a writable location for the current mod, mirroring Psych's
   * `File.saveContent(Paths.mods(path))`. Falls back to the first mod search dir / CWD so a
   * script can still write when no mod is active.
   */
  static function modWritablePath(path:String):String
  {
    #if sys
    final dirs:Array<String> = PsychMods.searchDirs();
    if (dirs != null && dirs.length > 0) return dirs[0] + '/' + path;
    return path;
    #else
    return path;
    #end
  }

  /** Whether an achievement name is known to the save-backed Psych achievement shim. */
  static function achievementKnown(name:String, save:flixel.util.FlxSave, known:StringMap<Bool>):Bool
  {
    if (known.exists(name)) return known.get(name) ?? false;
    final exists:Bool = Reflect.field(save.data, name) != null;
    known.set(name, exists);
    return exists;
  }

  /** Shared score-mutation helper so addAchievementScore reuses setAchievementScore's semantics. */
  static function setAchievementScoreValue(name:String, delta:Float, ?saveIfNotUnlocked:Bool,
      save:flixel.util.FlxSave, known:StringMap<Bool>, scores:StringMap<Float>):Float
  {
    if (!achievementKnown(name, save, known)) return -1;
    final current:Float = scores.exists(name) ? (scores.get(name) ?? 0) : 0;
    final next:Float = current + delta;
    scores.set(name, next);
    Reflect.setField(save.data, name + '_score', next);
    if (saveIfNotUnlocked != false)
    {
      try
      {
        save.flush();
      }
      catch (e:Dynamic) {}
    }
    return next;
  }

  /** `Language.formatKey()`: strip punctuation, turn spaces into underscores, lowercase. */
  static function translationKey(key:String):String
  {
    return TRANSLATION_KEY_CHARS.replace(key.split(' ').join('_'), '').toLowerCase();
  }

  /**
   * Psych APIs the first port shipped without, every one of which aborts a real mod script the
   * moment it is called (`attempt to call a nil value` stops the rest of the script cold).
   *
   * The funk mod's `cutscene.lua` dies on `checkFileExists` (its video never plays), `tenna.lua`
   * and `hud.lua` die on `createInstance` (their backdrops never build), and the custom pause
   * dies on `openCustomSubstate` - each silently read as "that script did nothing".
   */
  function registerPsychExtras(s:State):Void
  {
    add('checkFileExists', function(filename:String, ?absolute:Bool = false):Bool
    {
      if (filename == null || filename.length == 0) return false;
      #if sys
      if (absolute == true) return sys.FileSystem.exists(filename);

      // Psych's `Paths.getPath(filename, TEXT)`: mods first (search dirs), then base assets.
      if (PsychMods.findFile(filename, false) != null) return true;
      try
      {
        return Assets.exists(Paths.file(filename));
      }
      catch (e:Dynamic)
      {
        return false;
      }
      #else
      return false;
      #end
    });

    add('getTextString', function(tag:String):Dynamic
    {
      var target:Dynamic = resolve(tag);
      if (target != null && Reflect.getProperty(target, 'text') != null)
      {
        return Reflect.getProperty(target, 'text');
      }
      logToConsole('WARNING: getTextString("$tag") is not a text object.');
      return null;
    });

    add('setTextString', function(tag:String, value:Dynamic):Void
    {
      // Texts made by `makeLuaText` live in the text map; check it first, then fall back to the
      // generic resolver (createInstance'd FlxText, customSubstate objects, ...).
      var txt:Null<FlxText> = objects.getText(tag);
      if (txt != null)
      {
        txt.text = Std.string(value);
        return;
      }

      var target:Dynamic = resolve(tag);
      if (target != null && Reflect.getProperty(target, 'text') != null)
      {
        Reflect.setProperty(target, 'text', Std.string(value));
        return;
      }

      // Diagnostic: how many texts/sprites this script actually created, so a missing tag in the
      // log distinguishes "makeLuaText never ran" from "ran into a different script's store".
      var textCount:Int = 0;
      for (_ in objects.texts.keys())
        textCount++;
      logToConsole('WARNING: setTextString("$tag") is not a text object (this script made $textCount text(s)).');
    });

    add('stringStartsWith', function(str:String, start:String):Bool
    {
      return str != null && start != null && StringTools.startsWith(Std.string(str), Std.string(start));
    });

    // `Reflect.getProperty(FlxG.keys.justPressed, 'SPACE')` reads an inlined getter that hxcpp never
    // emits as a method, so the old spelling silently answered `false` for every key - QTE stage
    // scripts (`keyboardJustPressed('SPACE')` in Myths of Tubyland's lakeside.lua) could then never
    // be cleared, and the song stalled inside its own hazard. Go through `checkStatus`, which is a
    // real method on `FlxKeyManager`.
    function readKey(name:String, state:String):Bool
    {
      if (name == null || name.length == 0) return false;
      try
      {
        final key:Null<flixel.input.keyboard.FlxKey> = flixel.input.keyboard.FlxKey.fromString(name.toUpperCase());
        if (key == null) return false;
        return switch (state)
        {
          case 'justPressed': FlxG.keys.checkStatus(key, flixel.input.FlxInput.FlxInputState.JUST_PRESSED);
          case 'justReleased': FlxG.keys.checkStatus(key, flixel.input.FlxInput.FlxInputState.JUST_RELEASED);
          default: FlxG.keys.checkStatus(key, flixel.input.FlxInput.FlxInputState.PRESSED);
        }
      }
      catch (e:Dynamic) {}

      try
      {
        return switch (state)
        {
          case 'justPressed': Reflect.getProperty(FlxG.keys.justPressed, name) == true;
          case 'justReleased': Reflect.getProperty(FlxG.keys.justReleased, name) == true;
          default: Reflect.getProperty(FlxG.keys.pressed, name) == true;
        }
      }
      catch (e:Dynamic)
      {
        return false;
      }
    }

    add('keyboardJustPressed', function(name:String):Bool return readKey(name, 'justPressed'));

    add('keyboardPressed', function(name:String):Bool return readKey(name, 'pressed'));

    // Psych's control-based input checkers: `left/down/up/right` map to the note lanes, anything
    // else ('accept', 'back', 'pause'...) resolves through this port's `Controls` action
    // properties (`ACCEPT_P`, `BACK_P`, ...), which mirror Psych's `controls.justPressed(name)`.
    function readControl(controls:Dynamic, action:String, trigger:String):Bool
    {
      var field:String = action + (trigger.length > 0 ? '_' + trigger : '');
      try
      {
        return Reflect.getProperty(controls, field) == true;
      }
      catch (e:Dynamic)
      {
        return false;
      }
    }

    // Typed access to the Controls action properties. These are `get, never` properties backed by
    // `inline` getters, which reflection (`Reflect.getProperty`) cannot reliably reach on hxcpp -
    // Show Time!'s cutscene select UI polls `keyJustPressed('ui_left')` every frame and a silent
    // `false` there makes the whole menu unresponsive, so every action is listed explicitly.
    function actionBool(controls:funkin.input.Controls, base:String, trigger:String):Bool
    {
      return switch (trigger)
      {
        case 'P':
          switch (base)
          {
            case 'UI_LEFT': controls.UI_LEFT_P;
            case 'UI_RIGHT': controls.UI_RIGHT_P;
            case 'UI_UP': controls.UI_UP_P;
            case 'UI_DOWN': controls.UI_DOWN_P;
            case 'NOTE_LEFT': controls.NOTE_LEFT_P;
            case 'NOTE_RIGHT': controls.NOTE_RIGHT_P;
            case 'NOTE_UP': controls.NOTE_UP_P;
            case 'NOTE_DOWN': controls.NOTE_DOWN_P;
            case 'ACCEPT': controls.ACCEPT_P;
            case 'BACK': controls.BACK_P;
            case 'PAUSE': controls.PAUSE_P;
            case 'RESET': controls.RESET_P;
            default: false;
          }
        case 'R':
          switch (base)
          {
            case 'UI_LEFT': controls.UI_LEFT_R;
            case 'UI_RIGHT': controls.UI_RIGHT_R;
            case 'UI_UP': controls.UI_UP_R;
            case 'UI_DOWN': controls.UI_DOWN_R;
            case 'NOTE_LEFT': controls.NOTE_LEFT_R;
            case 'NOTE_RIGHT': controls.NOTE_RIGHT_R;
            case 'NOTE_UP': controls.NOTE_UP_R;
            case 'NOTE_DOWN': controls.NOTE_DOWN_R;
            case 'ACCEPT': controls.ACCEPT_R;
            case 'BACK': controls.BACK_R;
            case 'PAUSE': controls.PAUSE_R;
            case 'RESET': controls.RESET_R;
            default: false;
          }
        default:
          switch (base)
          {
            case 'UI_LEFT': controls.UI_LEFT;
            case 'UI_RIGHT': controls.UI_RIGHT;
            case 'UI_UP': controls.UI_UP;
            case 'UI_DOWN': controls.UI_DOWN;
            case 'NOTE_LEFT': controls.NOTE_LEFT;
            case 'NOTE_RIGHT': controls.NOTE_RIGHT;
            case 'NOTE_UP': controls.NOTE_UP;
            case 'NOTE_DOWN': controls.NOTE_DOWN;
            case 'ACCEPT': controls.ACCEPT;
            case 'BACK': controls.BACK;
            case 'PAUSE': controls.PAUSE;
            case 'RESET': controls.RESET;
            default: false;
          }
      };
    }

    function psychControlPressed(name:String, trigger:String):Bool
    {
      var controls:Null<funkin.input.Controls> = funkin.PlayerSettings.player1?.controls;
      if (controls == null) return false;

      var key:String = (name == null ? '' : name).toLowerCase().trim();

      return switch (key)
      {
        case 'left', 'note_left': actionBool(controls, 'NOTE_LEFT', trigger);
        case 'down', 'note_down': actionBool(controls, 'NOTE_DOWN', trigger);
        case 'up', 'note_up': actionBool(controls, 'NOTE_UP', trigger);
        case 'right', 'note_right': actionBool(controls, 'NOTE_RIGHT', trigger);
        case 'ui_left': actionBool(controls, 'UI_LEFT', trigger);
        case 'ui_down': actionBool(controls, 'UI_DOWN', trigger);
        case 'ui_up': actionBool(controls, 'UI_UP', trigger);
        case 'ui_right': actionBool(controls, 'UI_RIGHT', trigger);
        case 'accept': actionBool(controls, 'ACCEPT', trigger);
        case 'back': actionBool(controls, 'BACK', trigger);
        case 'pause': actionBool(controls, 'PAUSE', trigger);
        case 'reset': actionBool(controls, 'RESET', trigger);
        default: actionBool(controls, key.toUpperCase(), trigger);
      };
    }

    add('keyJustPressed', function(?name:Null<String> = ''):Bool
    {
      var pressed:Bool = psychControlPressed(name == null ? '' : name, 'P');
      if (pressed) PsychLuaManager.fileLog('[probe] keyJustPressed("$name") = true (script=${script.fileName})');
      return pressed;
    });
    add('keyPressed', function(?name:Null<String> = ''):Bool
    {
      return psychControlPressed(name == null ? '' : name, '');
    });
    add('keyReleased', function(?name:Null<String> = ''):Bool
    {
      return psychControlPressed(name == null ? '' : name, 'R');
    });

    // Psych's `getModSetting` (LuaUtils.getModSetting): a value saved for this mod wins, and when
    // nothing was saved the default the mod declares in `data/settings.json` is returned instead,
    // so scripts work without the player ever opening the mod settings menu. This build has no
    // settings menu, so `setModSetting` keeps values for the session only.
    add('getModSetting', function(saveTag:String, ?modName:String = null):Dynamic
    {
      var folder:Null<String> = (modName == null || StringTools.trim(modName).length == 0) ? script.modFolder : StringTools.trim(modName);
      if (folder == null || folder.length == 0)
      {
        logToConsole('ERROR: getModSetting: Argument #2 is null and script is not inside a mod folder!');
        return null;
      }

      var saved:Null<StringMap<Dynamic>> = modSettingsSaved.get(folder);
      if (saved != null && saved.exists(saveTag)) return saved.get(saveTag);

      // Values a snippet persisted through Psych's own path (`FlxG.save.data.modSettings`).
      var persisted:Dynamic = PsychHScript.savedModSetting(folder, saveTag);
      if (persisted != null) return persisted;

      var defaults:Null<StringMap<Dynamic>> = loadModSettingsDefaults(folder);
      if (defaults == null)
      {
        logToConsole('ERROR: getModSetting: settings.json could not be found for mod "$folder"!');
        return null;
      }
      if (defaults.exists(saveTag)) return defaults.get(saveTag);

      logToConsole('ERROR: getModSetting: "$saveTag" could not be found inside $folder\'s settings!');
      return null;
    });

    // Psych itself only exposes `getModSetting` to Lua, but mods (hud.lua of this very mod) call
    // `setModSetting` for their in-game toggles; without it the call is a Lua error. Values live
    // for the session in the same map `getModSetting` checks first.
    add('setModSetting', function(saveTag:String, value:Dynamic, ?modName:String = null):Void
    {
      var folder:Null<String> = (modName == null || StringTools.trim(modName).length == 0) ? script.modFolder : StringTools.trim(modName);
      if (folder == null || folder.length == 0)
      {
        logToConsole('ERROR: setModSetting: Argument #3 is null and script is not inside a mod folder!');
        return;
      }

      var saved:Null<StringMap<Dynamic>> = modSettingsSaved.get(folder);
      if (saved == null)
      {
        saved = new StringMap<Dynamic>();
        modSettingsSaved.set(folder, saved);
      }

      if (value == null) saved.remove(saveTag);
      else
        saved.set(saveTag, value);
    });

    add('loadGraphic', function(variable:String, image:String, ?gridX:Int = 0, ?gridY:Int = 0):Void
    {
      var target:Null<FlxSprite> = objects.getSprite(variable);
      if (target == null)
      {
        var raw:Dynamic = resolve(variable);
        if (raw != null && Std.isOfType(raw, FlxSprite)) target = cast raw;
      }
      if (target == null)
      {
        logToConsole('WARNING: loadGraphic("$variable") has no such sprite.');
        return;
      }

      var path:Null<String> = resolveImagePath(image);
      if (path == null)
      {
        logToConsole('WARNING: loadGraphic("$variable") image "$image" not found under images/.');
        return;
      }

      try
      {
        var imagePath:String = Paths.image(path);
        if (!Assets.exists(imagePath, openfl.utils.AssetType.IMAGE) && path.toLowerCase() == 'empty')
        {
          // Psych's built-in `empty` white pixel (see makeLuaSprite).
          target.makeGraphic(5, 5, 0xFFFFFFFF);
        }
        else if (gridX != 0 || gridY != 0)
        {
          target.loadGraphic(imagePath, true, gridX, gridY);
        }
        else
        {
          target.loadGraphic(imagePath);
        }
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: loadGraphic("$variable") could not load "$image": $e');
      }
    });

    add('loadFrames', function(variable:String, image:String, ?spriteType:String = 'auto'):Void
    {
      var target:Null<FlxSprite> = objects.getSprite(variable);
      if (target == null)
      {
        var raw:Dynamic = resolve(variable);
        if (raw != null && Std.isOfType(raw, FlxSprite)) target = cast raw;
      }
      if (target == null)
      {
        logToConsole('WARNING: loadFrames("$variable") has no such sprite.');
        return;
      }

      var path:Null<String> = resolveImagePath(image);
      if (path == null)
      {
        logToConsole('WARNING: loadFrames("$variable") image "$image" not found under images/.');
        return;
      }

      // Any FlxSprite qualifies - Psych's `LuaUtils.loadFrames(spr:FlxSprite, ...)` does not care
      // how the object was made. Show Time! loads frames onto `createInstance`-made FlxBackdrop
      // objects (`starbg`, `static`, `resultsbg`), which are NOT FunkinSprites.
      loadAnimFrames(target, variable, path, spriteType);
    });

    add('createInstance', function(variableToSave:String, className:String, ?args:Array<Dynamic>):Bool
    {
      if (variableToSave == null || variableToSave.length == 0) return false;
      var tag:String = StringTools.trim(variableToSave).split('.').join('');

      if (PsychLuaManager.luaVariables.get(tag) != null)
      {
        logToConsole('WARNING: createInstance("$tag") is already being used and cannot be replaced.');
        return false;
      }

      var cls:Null<Dynamic> = Type.resolveClass(className);
      // source-p keeps its letter-art widget in `objects.Alphabet`; V-Slice has no `objects`
      // package, so resolve that Psych name to the text-backed stand-in below. Without this the
      // `createInstance` fails and every following `addInstance` / `setProperty` / tween on that
      // tag is dead too (Pibby Rescript's blueballed photosensitivity warning is built entirely
      // out of three `objects.Alphabet` instances).
      if (cls == null && className == 'objects.Alphabet') cls = PsychAlphabet;
      if (cls == null)
      {
        logToConsole('WARNING: createInstance: class "$className" not found.');
        return false;
      }

      try
      {
        // `Convert.fromLuaTable` turns `{nil, nil, 500, 0}` into `[null, null, 500, 0]`; anything
        // else a script passes (a string, a table with string keys) is dropped, like Psych's
        // `Std.isOfType(args, Array)` guard.
        var parsed:Array<Dynamic> = [];
        if (args != null && Std.isOfType(args, Array)) parsed = cast args;
        var obj:Dynamic = Type.createInstance(cls, parsed);
        if (obj == null)
        {
          logToConsole('WARNING: createInstance("$tag") failed - the arguments may be wrong.');
          return false;
        }
        PsychLuaManager.luaVariables.set(tag, obj);
        return true;
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: createInstance("$tag") threw: $e');
        return false;
      }
    });

    add('addInstance', function(objectName:String, ?inFront:Bool = false):Void
    {
      var obj:Dynamic = PsychLuaManager.luaVariables.get(objectName);
      if (obj == null) obj = resolve(objectName);

      if (obj == null)
      {
        logToConsole('WARNING: addInstance: can\'t add what doesn\'t exist ("$objectName").');
        return;
      }

      if (Std.isOfType(obj, FlxSprite))
      {
        host?.addSprite(cast obj, inFront);
        return;
      }

      // Non-sprite objects (groups etc.) go straight onto the state.
      var playState:Null<PlayState> = host?.playState();
      if (playState == null) return;
      playState.add(cast obj);
    });

    add('callMethod', function(funcToRun:String, ?args:Array<Dynamic>):Dynamic
    {
      if (funcToRun == null || funcToRun.length == 0) return null;
      var split:Array<String> = funcToRun.split('.');
      for (i in 0...split.length)
        split[i] = StringTools.trim(split[i]);

      // Show Time invokes this every frame with `callMethod('camGame.snapToTarget', {''})`.
      // Resolve the camera directly (rather than falling back to PlayState reflection) and treat
      // the empty string as Psych's no-argument placeholder. A missing-root warning on every
      // camera update was flushing the Lua log repeatedly and causing visible frame hitches.
      if (split.length == 2 && split[0].toLowerCase() == 'camgame' && split[1] == 'snapToTarget')
      {
        var camera = host?.playState()?.camGame;
        if (camera != null) camera.snapToTarget();
        return null;
      }

      var parent:Dynamic = null;
      var variable:Dynamic = PsychLuaManager.luaVariables.get(split[0]);
      if (variable != null)
      {
        parent = variable;
        split.shift();
      }
      else
      {
        parent = resolve(split[0]);
        if (parent != null)
        {
          // The resolved object IS the root: drop it from the path, otherwise the walk below looks
          // for a property named e.g. "camGame" *on* the camera and warns '"camGame" not found'.
          split.shift();
        }
        else
        {
          parent = host?.playState();
        }
      }

      if (parent == null || split.length == 0)
      {
        logToConsole('WARNING: callMethod("$funcToRun"): target not found.');
        return null;
      }

      var obj:Dynamic = parent;
      var index:Int = 0;
      while (index < split.length - 1)
      {
        obj = Reflect.getProperty(obj, split[index]);
        if (obj == null)
        {
          logToConsole('WARNING: callMethod("$funcToRun"): "${split[index]}" not found.');
          return null;
        }
        index++;
      }

      var fn:Dynamic = Reflect.getProperty(obj, split[split.length - 1]);
      if (!Reflect.isFunction(fn))
      {
        logToConsole('WARNING: callMethod("$funcToRun") is not a function.');
        return null;
      }

      var parsed:Array<Dynamic> = [];
      if (args != null && Std.isOfType(args, Array)) parsed = cast args;
      if (parsed.length == 1 && parsed[0] == '') parsed.resize(0);
      try
      {
        return Reflect.callMethod(obj, fn, parsed);
      }
      catch (e:Dynamic)
      {
        // An exception here would cross the Lua C boundary; mods pass placeholder args ({''})
        // to zero-argument methods, so failures here are expected and must not take the game down.
        logToConsole('WARNING: callMethod("$funcToRun") failed: $e');
        return null;
      }
    });

    add('restartSong', function(?skipTransition:Bool = false):Bool
    {
      var playState:Null<PlayState> = host?.playState();
      if (playState == null) return false;

      playState.persistentUpdate = false;

      // Psych rebuilds the whole state on restart (source-p `PlayState.restartSong` ->
      // `FlxG.resetState()`): the old state's cameras die with it, so a fade a script left
      // running (e.g. cutscene.lua fades `camOther` to black before restarting) is gone, and
      // the previous run's Lua sprites (full-screen black intro covers) are destroyed with
      // the stage. The engine's in-place `needsReset` rebuild reuses the same cameras and
      // stage, which kept both the black fade overlay and the old covers alive - the next
      // run started behind a permanent black screen. `PlayState` supports `resetState`
      // through its no-arg constructor (`lastParams` fallback).
      flixel.addons.transition.FlxTransitionableState.skipNextTransIn = skipTransition == true;
      flixel.addons.transition.FlxTransitionableState.skipNextTransOut = skipTransition == true;
      playState.closeSubState();
      FlxG.resetState();
      return true;
    });

    add('exitSong', function(?skipTransition:Bool = false):Bool
    {
      var playState:Null<PlayState> = host?.playState();
      if (playState == null) return false;

      playState.deathCounter = 0;
      if (skipTransition == true)
      {
        flixel.addons.transition.FlxTransitionableState.skipNextTransIn = true;
        flixel.addons.transition.FlxTransitionableState.skipNextTransOut = true;
      }

      FlxG.switchState(() -> funkin.ui.freeplay.FreeplayState.build(null));
      return true;
    });

    add('loadSong', function(?name:String = null, ?difficultyNum:Dynamic = -1):Bool
    {
      var playState:Null<PlayState> = host?.playState();
      // `Song.id` is the slug ("show-time"); slugify is idempotent so this also normalises any
      // display name that slipped through.
      var songName:String = (name == null || name.length < 1) ? (playState?.currentSong?.id ?? '') : name;
      if (songName.length == 0)
      {
        logToConsole('WARNING: loadSong: no song name given.');
        return false;
      }

      // Psych passes display names ("Show Time!"); the registry is keyed by the slugified id.
      var songId:String = PsychModHandler.slugify(songName);
      var songEntry = funkin.data.song.SongRegistry.instance.fetchEntry(songId);
      if (songEntry == null)
      {
        logToConsole('WARNING: loadSong("$songName"): no song with that id.');
        return false;
      }

      var difficulty:String;
      switch (Std.int(toFloat(difficultyNum)))
      {
        case 0:
          difficulty = 'easy';
        case 2:
          difficulty = 'hard';
        default:
          difficulty = 'normal';
      }

      var song:funkin.play.song.Song = songEntry;
      LoadingState.loadPlayState({
        targetSong: song,
        targetDifficulty: difficulty
      }, true);
      return true;
    });

    add('openCustomSubstate', function(name:String, ?stopMusic:Bool = false):Void
    {
      PsychLuaManager.openCustomSubstate(name, stopMusic);
    });

    add('closeCustomSubstate', function():Void
    {
      PsychLuaManager.closeCustomSubstate();
    });

    // 右下角 Windows 风格通知：脚本 / 模组里随时可以弹一条提示，跨 State 也不会被吞掉。
    // `showPopUp` 沿用 Psych 的函数名，方便直接搬脚本过来（图标/歌曲参数本分支没有成就图，忽略）。
    add('showNotification', function(title:String, ?text:String = '', ?kind:String = 'info', ?duration:Float = 5):Void
    {
      funkin.ui.notifications.NotificationCenter.show(title, text, kind, duration);
    });

    add('showPopUp', function(name:String, ?description:String = '', ?icon:String = '', ?song:String = ''):Void
    {
      funkin.ui.notifications.NotificationCenter.show(name, description, 'success', 6);
    });
  }

  /**
   * Register one function for this script.
   *
   * The closure is kept in this script's own `closures` map (so it is never overwritten by another
   * script's registration). The native C stub that lets Lua call the name is installed in *this*
   * state via `add_callback_function`; which closure it actually runs is decided at call time by
   * `PsychLuaManager`, which points `Lua_helper.callbacks` at the running script's map.
   */
  function add(name:String, fn:Dynamic):Void
  {
    closures.set(name, fn);
    Lua.add_callback_function(state(), name);
  }

  /**
   * 供 `MicroModApi` 注册导出的 API 函数。
   *
   * 与 {@link add} 相同，只是公开入口；导出函数与内置函数走同一条注册路径。
   */
  public function registerExternal(name:String, fn:Dynamic):Void
  {
    add(name, fn);
  }

  function registerProperty(s:State):Void
  {
    // Psych 0.6.3 ReflectionFunctions: `allowMaps` / `allowInstances` 让脚本走进 Map 与实例
    // 字段。本层的路径解析本来就比原版宽（数组索引 / group.members[N]），这里把开关透传
    // 下去，免得 mod 传了 true 却被静默吞掉、读到 nil 后整段逻辑跳过。
    add('getProperty', function(path:String, ?allowMaps:Bool = false):Dynamic return getProperty(path, allowMaps == true));
    add('setProperty', function(path:String, value:Dynamic, ?allowMaps:Bool = false, ?allowInstances:Bool = false):Void
    {
      setProperty(path, value, allowMaps == true);
    });

    add('getPropertyFromClass', function(className:String, path:String, ?allowMaps:Bool = false):Dynamic
    {
      // Psych class names first: `backend.ClientPrefs`, `states.PlayState`, `backend.Conductor`
      // and friends do not exist in this codebase, and `Type.resolveClass` on them would fail.
      var psych:PsychClassAccess = accessPsychClass(className, path, null, false);
      if (psych.handled) return psych.value;

      // Psych's game-over screen is not a reflectable class here; serve back the value the script
      // stored earlier in `onCreate`.
      if (isGameOverSubstateClass(className))
      {
        return PsychLuaManager.gameOverOverrides[path];
      }

      var cls:Null<Dynamic> = Type.resolveClass(className);
      if (cls == null)
      {
        logToConsole('WARNING: getPropertyFromClass("$className") class not found.');
        return null;
      }
      try
      {
        return walkReflectPath(cls, path, null, false);
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: getPropertyFromClass("$className", "$path") failed: $e');
        return null;
      }
    });
    add('setPropertyFromClass', function(className:String, path:String, value:Dynamic, ?allowMaps:Bool = false,
      ?allowInstances:Bool = false):Void
    {
      var psych:PsychClassAccess = accessPsychClass(className, path, value, true);
      if (psych.handled) return;

      if (isGameOverSubstateClass(className))
      {
        PsychLuaManager.gameOverOverrides[path] = value;
        return;
      }

      var cls:Null<Dynamic> = Type.resolveClass(className);
      if (cls == null)
      {
        logToConsole('WARNING: setPropertyFromClass("$className") class not found.');
        return;
      }
      try
      {
        walkReflectPath(cls, path, value, true);
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: setPropertyFromClass("$className", "$path") failed: $e');
      }
    });

    // Psych keeps script variables in the same global table as `createInstance`d objects and
    // HScript's `setVar` (`MusicBeatState.getVariables()`), so a `setVar('currentSkip',1)` in
    // cutscene.lua is readable by hud.lua's HScript and vice versa (`videoLoaded`).
    add('getVar', function(name:String):Dynamic return PsychLuaManager.luaVariables.get(name));
    add('setVar', function(name:String, value:Dynamic):Void PsychLuaManager.luaVariables.set(name, value));

    // Psych's `getLuaObject(tag, ?text)`: fetch a sprite/text this script created earlier.
    // The tag table is shared (`luaVariables`), matching how `setVar`/`getVar` already share it.
    add('getLuaObject', function(name:String, ?text:Bool = false):Dynamic
    {
      if (name == null) return null;
      return PsychLuaManager.luaVariables.get(name);
    });

    // Psych's `close()`: the script asks to stop receiving callbacks, typically at the end of a
    // one-shot intro, so that its `onUpdate`/`onStepHit` handlers do not run for the rest of the
    // song. Psych returns the flag it just set, and mods occasionally branch on it.
    add('close', function():Bool
    {
      script.stop();
      return true;
    });

    add('debugPrint', function(?text:Dynamic = '', ?color:Null<String> = 'WHITE'):Void
    {
      // Written straight to stdout, because this runs inside a Lua call and re-entering Haxe's
      // trace system from there deadlocks.
      Sys.stdout().writeString('[lua:${script.fileName}] ${Std.string(text)}\n');
    });

    add('luaSpriteExists', function(tag:String):Bool return objects.spriteExists(tag));
    add('luaTextExists', function(tag:String):Bool return objects.textExists(tag));
    add('luaSoundExists', function(tag:String):Bool return objects.sounds.exists(tag));

    // Psych's `midpoint(tag)`. The shipped `camera.lua` computes
    // `midpoint(dad)[1] + getProperty('dad.cameraPosition[0]')`, and with `midpoint` missing that
    // expression threw every frame, so the script's camera logic never ran - which reads as the
    // camera never aiming at whoever is singing.
    //
    // `getMidpointX`/`getMidpointY` already exist below and go through `geometry()`; `midpoint` is
    // built on the same two values so all three always agree. Lua arrays are 1-based: `[1]` is x.
    add('midpoint', function(?tag:Null<String> = 'boyfriend'):Dynamic return [geometry(tag, 'midX'), geometry(tag, 'midY')]);
  }

  function registerSprites(s:State):Void
  {
    add('makeLuaSprite', function(tag:String, ?image:String = null, ?x:Float = 0, ?y:Float = 0):Void
    {
      var sprite:FunkinSprite = new FunkinSprite(x, y);

      if (image != null && image.length > 0)
      {
        var path:Null<String> = resolveImagePath(image);
        if (path != null)
        {
          var imagePath:String = Paths.image(path);
          if (Assets.exists(imagePath, openfl.utils.AssetType.IMAGE))
          {
            try
            {
              sprite.loadGraphic(imagePath);
            }
            catch (e:Dynamic)
            {
              logToConsole('WARNING: makeLuaSprite("$tag") could not load image "$image": $e');
            }
          }
          else if (path.toLowerCase() == 'empty')
          {
            // Psych ships `assets/images/empty.png` (a small white pixel) which mods recolor into
            // bars and overlays (`makeLuaSprite('UpperBar', 'empty', ...)`); nothing is looked up
            // on disk, so stand in the same white pixel here.
            sprite.makeGraphic(5, 5, 0xFFFFFFFF);
          }
          else
          {
            logToConsole('WARNING: makeLuaSprite("$tag") image "$path" not found under images/.');
          }
        }
      }

      objects.addSprite(tag, sprite);
    });

    add('makeAnimatedLuaSprite', function(tag:String, ?image:String = null, ?x:Float = 0, ?y:Float = 0, ?spriteType:String = 'auto'):Void
    {
      var sprite:FunkinSprite = new FunkinSprite(x, y);
      var path:Null<String> = (image == null || image.length == 0) ? null : resolveImagePath(image);

      if (path != null)
      {
        loadAnimFrames(sprite, tag, path, spriteType);
      }

      objects.addSprite(tag, sprite);
    });

    add('makeGraphic', function(tag:String, width:Int = 256, height:Int = 256, color:String = 'FFFFFF'):Void
    {
      var sprite:Null<FlxSprite> = objects.getSprite(tag);
      if (sprite == null)
      {
        logToConsole('WARNING: makeGraphic("$tag") has no such sprite.');
        return;
      }

      sprite.makeGraphic(width, height, parseColor(color), true);
    });

    add('addLuaSprite', function(tag:String, ?inFront:Bool = false):Void
    {
      var sprite:Null<FlxSprite> = objects.getSprite(tag);
      if (sprite == null)
      {
        logToConsole('WARNING: addLuaSprite("$tag") has no such sprite.');
        return;
      }

      host?.addSprite(sprite, inFront);
      objects.onStage.set(tag, true);
    });

    // Psych 0.6.3 FunkinLua.hx:1102 还有 `?group:String = null`；V-Slice 只有一个舞台层，
    // 所以这里保留参数但不分流，mod 传第三参时不会再出现参数数量不匹配。
    add('removeLuaSprite', function(tag:String, ?destroy:Bool = true, ?group:Null<String> = null):Void
    {
      var sprite:Null<FlxSprite> = objects.getSprite(tag);
      if (sprite == null) return;

      host?.removeSprite(sprite, destroy);
      objects.removeSprite(tag);
    });

    add('setObjectOrder', function(tag:String, position:Int, ?group:String = null):Void
    {
      // `createInstance` objects (tenna.lua's `starbg` FlxBackdrop) live in the shared variable
      // table, not the sprite registry - without the fallback the reorder silently does nothing
      // and the backdrop keeps its insertion zIndex, drawing on top of the stage.
      var sprite:Null<FlxSprite> = objects.getSprite(tag) ?? resolveSprite(tag);
      if (sprite == null) return;

      if (host?.setSpriteOrder(sprite, position) != true)
      {
        sprite.zIndex = position;
        host?.refreshStage();
      }
    });

    add('getObjectOrder', function(tag:String, ?group:String = null):Int
    {
      var sprite:Null<FlxSprite> = objects.getSprite(tag) ?? resolveSprite(tag);
      return sprite == null ? -1 : sprite.zIndex;
    });

    add('scaleObject', function(tag:String, x:Float, y:Float, ?updateHitbox:Bool = true):Void
    {
      var sprite:Null<FlxSprite> = objects.getSprite(tag) ?? resolveSprite(tag);
      if (sprite == null) return;

      sprite.scale.set(x, y);
      if (updateHitbox != false) sprite.updateHitbox();
    });

    add('setGraphicSize', function(tag:String, x:Float, y:Float = 0, ?updateHitbox:Bool = true):Void
    {
      var sprite:Null<FlxSprite> = objects.getSprite(tag) ?? resolveSprite(tag);
      if (sprite == null) return;

      sprite.setGraphicSize(Std.int(x), Std.int(y));
      if (updateHitbox != false) sprite.updateHitbox();
    });

    add('updateHitbox', function(tag:String):Void
    {
      var sprite:Null<FlxSprite> = objects.getSprite(tag) ?? resolveSprite(tag);
      if (sprite != null) sprite.updateHitbox();
    });

    add('screenCenter', function(tag:String, ?pos:Null<String> = 'xy'):Void
    {
      var sprite:Null<FlxSprite> = objects.getSprite(tag) ?? resolveSprite(tag);
      if (sprite == null) return;

      var where:String = pos == null ? 'xy' : pos.toLowerCase();

      switch (where)
      {
        case 'x':
          sprite.screenCenter(X);
        case 'y':
          sprite.screenCenter(Y);
        default:
          sprite.screenCenter(XY);
      }
    });

    add('setScrollFactor', function(tag:String, scrollX:Float, scrollY:Float):Void
    {
      // Psych applies this to every Lua-created object, texts included; `resolveSprite` covers
      // `createInstance` objects (starbg) which are not in the sprite registry.
      var obj:Null<flixel.FlxObject> = cast(objects.getSprite(tag) ?? objects.getText(tag) ?? resolveSprite(tag));
      if (obj != null) obj.scrollFactor.set(scrollX, scrollY);
    });

    add('setObjectCamera', function(tag:String, ?camera:Null<String> = 'game'):Void
    {
      // `startVideo()` exposes its sprite as `videoCutscene`; intro cutscenes move it onto
      // `camOther` so it plays above the stage but under the cutscene UI. `resolveSprite` also
      // reaches `createInstance`d objects (Show Time!'s `lines_boxbg` / `static`), which were
      // silently left on the default camera and rendered offset from the note box.
      var obj:Null<flixel.FlxObject> = cast(objects.getSprite(tag) ?? objects.getText(tag) ?? resolveSprite(tag));
      if (obj == null && tag != null && tag.toLowerCase() == 'videocutscene')
      {
        obj = funkin.play.cutscene.VideoCutscene.currentVideoSprite();
      }
      if (obj == null) return;

      var playState:Null<PlayState> = host?.playState();
      if (playState == null) return;

      var target:String = camera == null ? 'game' : camera.toLowerCase();

      switch (target)
      {
        case 'hud', 'camhud':
          obj.cameras = [playState.camHUD];
        case 'other', 'camother':
          obj.cameras = [playState.camOther];
        case 'game', 'camgame':
          obj.cameras = [playState.camGame];
        default:
          // Custom cameras: Show Time!'s HUD assigns its battle box art to cameras the script
          // itself created (`runHaxeCode` -> `new FlxCamera(...)` -> `setVar('battleCam', cam)`),
          // then pins sprites with `setObjectCamera('ui_stats', 'battleUICam')`. Resolve the name
          // against the Lua variable table (and anything `resolve` knows) before falling back.
          var custom:Null<FlxCamera> = null;
          // `target` is the lowercased `camera` (or 'game'), so these two cover both spellings.
          for (name in [camera, target])
          {
            if (name == null) continue;
            var candidate:Dynamic = PsychLuaManager.luaVariables.get(name);
            if (candidate == null) candidate = resolve(name);
            if (candidate != null && Std.isOfType(candidate, FlxCamera))
            {
              custom = candidate;
              break;
            }
          }
          obj.cameras = [custom != null ? custom : playState.camGame];
      }
    });

    add('setBlendMode', function(tag:String, ?blend:Null<String> = ''):Void
    {
      var sprite:Null<FlxSprite> = objects.getSprite(tag);
      if (sprite == null) return;

      var mode:String = blend == null ? '' : blend.toLowerCase();

      sprite.blend = switch (mode)
      {
        case 'add', 'additive': openfl.display.BlendMode.ADD;
        case 'multiply': openfl.display.BlendMode.MULTIPLY;
        case 'screen': openfl.display.BlendMode.SCREEN;
        default: openfl.display.BlendMode.NORMAL;
      }
    });

    add('precacheImage', function(image:String, ?allowGPU:Bool = true):Void
    {
      var path:Null<String> = resolveImagePath(image);
      if (path == null) return;

      try
      {
        var graphic:FlxGraphic = FlxG.bitmap.add(Paths.image(path));
        if (graphic != null && allowGPU) graphic.persist = true;
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: precacheImage("$image") failed: $e');
      }
    });
  }

  function registerAnimation(s:State):Void
  {
    add('addAnimationByPrefix', function(tag:String, name:String, prefix:String, ?framerate:Float = 24, ?loop:Bool = true):Void
    {
      var sprite:Null<FlxSprite> = animationSprite(tag);
      if (sprite == null || sprite.frames == null) return;

      sprite.animation.addByPrefix(name, prefix, Std.int(framerate == null ? 24.0 : framerate), loop == true);

      playAddedAnimationIfNeeded(sprite, name);
    });

    add('addAnimation', function(tag:String, name:String, frames:Dynamic, ?framerate:Float = 24, ?loop:Bool = true):Void
    {
      var sprite:Null<FlxSprite> = animationSprite(tag);
      if (sprite == null || sprite.frames == null) return;

      var indices:Array<Int> = parseAnimationIndices(frames);
      if (indices.length == 0)
      {
        logToConsole('WARNING: addAnimation("$name") received no valid frame indices.');
        return;
      }

      sprite.animation.add(name, indices, Std.int(framerate == null ? 24.0 : framerate), loop == true);
      playAddedAnimationIfNeeded(sprite, name);
    });

    add('addAnimationByIndices', function(tag:String, name:String, prefix:Null<String>, indices:Dynamic, ?framerate:Float = 24,
        ?loop:Bool = false):Void
    {
      var sprite:Null<FlxSprite> = animationSprite(tag);
      if (sprite == null || sprite.frames == null) return;

      var parsed:Array<Int> = parseAnimationIndices(indices);
      if (parsed.length == 0)
      {
        logToConsole('WARNING: addAnimationByIndices("$name") received no valid frame indices.');
        return;
      }

      if (prefix == null)
        sprite.animation.add(name, parsed, Std.int(framerate == null ? 24.0 : framerate), loop == true);
      else
        sprite.animation.addByIndices(name, prefix, parsed, '', Std.int(framerate == null ? 24.0 : framerate), loop == true);

      playAddedAnimationIfNeeded(sprite, name);
    });

    add('playAnim', function(tag:String, name:String, ?forced:Bool = false, ?reverse:Bool = false, ?startFrame:Int = 0):Void
    {
      var sprite:Null<FlxSprite> = objects.getSprite(tag) ?? resolveSprite(tag);
      if (sprite == null) return;

      // Characters must go through their own pipeline: `Bopper.playAnimation()` runs
      // `correctAnimationName` and, crucially, `applyAnimationOffsets`, which keeps the drawn
      // offsets (`getScreenPosition`) in sync. A raw `animation.play()` left `animOffsets` at the
      // previous animation's value, so a Lua-triggered sing/idle drew the character offset wrong.
      if (Std.isOfType(sprite, BaseCharacter))
      {
        var character:BaseCharacter = cast sprite;
        // Let the character resolve aliases and suffixes itself, as Psych does when the object
        // exposes playAnim. Checking animation.exists(name) here rejects valid corrected names.
        character.playAnimation(name, forced, false, reverse, startFrame);
        return;
      }

      if (sprite.animation.exists(name))
      {
        sprite.animation.play(name, forced, reverse, startFrame);
      }
    });

    add('addOffset', function(tag:String, anim:String, x:Float, y:Float):Void
    {
      // V-Slice stores per-animation offsets on the character data, which Lua cannot reach;
      // recorded here so the call is harmless rather than an error.
    });

    add('characterDance', function(character:String):Void
    {
      var target:Dynamic = resolve(character);
      if (target == null) return;

      try
      {
        Reflect.callMethod(target, Reflect.field(target, 'dance'), []);
      }
      catch (e:Dynamic)
      {
      }
    });
  }

  function animationSprite(tag:String):Null<FlxSprite>
  {
    return objects.getSprite(tag) ?? resolveSprite(tag);
  }

  /**
   * Psych's `addAnimationBySymbol[Indices]` target an atlas-backed sprite's symbol controller.
   * V-Slice's `FunkinSprite` extends `FlxAnimate`, whose `anim` exposes those exact methods.
   * For a plain sprite (or before an atlas is loaded) fall back to prefix-based frames so the
   * call still registers an animation instead of vanishing.
   */
  function addSymbolAnim(tag:String, name:String, prefix:String, ?indices:Null<Array<Int>>,
      ?framerate:Float = 24, ?loop:Bool = false):Void
  {
    final sprite:Null<FlxSprite> = animationSprite(tag);
    if (sprite == null) return;
    final rate:Int = Std.int(framerate == null ? 24.0 : framerate);
    final looping:Bool = loop == true;

    if (Std.isOfType(sprite, animate.FlxAnimate))
    {
      final animateSprite:animate.FlxAnimate = cast sprite;
      if (animateSprite.anim != null)
      {
        try
        {
          if (indices != null)
            animateSprite.anim.addBySymbolIndices(name, prefix, indices, rate, looping);
          else
            animateSprite.anim.addBySymbol(name, prefix, rate, looping);
          playAddedAnimationIfNeeded(sprite, name);
          return;
        }
        catch (e:Dynamic) {}
      }
    }

    // Fallback: register an equivalent prefix animation on the ordinary controller.
    if (indices != null && indices.length > 0)
      sprite.animation.addByIndices(name, prefix, indices, '', rate, looping);
    else
      sprite.animation.addByPrefix(name, prefix, rate, looping);
    playAddedAnimationIfNeeded(sprite, name);
  }

  function parseAnimationIndices(value:Dynamic):Array<Int>
  {
    if (value == null) return [0];

    var values:Array<Dynamic>;
    if (Std.isOfType(value, String))
      values = cast(StringTools.trim(Std.string(value)).split(','));
    else if (Std.isOfType(value, Array))
      values = cast value;
    else
    {
      logToConsole('WARNING: animation frame indices must be a comma-separated string or array.');
      return [];
    }

    var result:Array<Int> = [];
    for (entry in values)
    {
      var parsed:Null<Int> = Std.parseInt(StringTools.trim(Std.string(entry)));
      if (parsed != null) result.push(parsed);
    }
    return result;
  }

  function playAddedAnimationIfNeeded(sprite:FlxSprite, name:String):Void
  {
    // Psych starts the first animation added to a sprite. Characters use Bopper's playback
    // pipeline so their animation offsets are updated with the new pose.
    if (sprite.animation.curAnim != null) return;

    if (Std.isOfType(sprite, BaseCharacter))
      cast(sprite, BaseCharacter).playAnimation(name, true);
    else
      sprite.animation.play(name, true);
  }

  function registerText(s:State):Void
  {
    add('makeLuaText', function(tag:String, ?text:Null<String> = '', ?width:Null<Int> = 0, ?x:Float = 0, ?y:Float = 0,
      ?size:Int = 16):Void
    {
      // 原版 TextFunctions.hx:8 的 text/width 都可省；`makeLuaText('tag')` 是常见写法。
      final label:String = text == null ? '' : text;
      final fieldWidth:Int = width == null ? 0 : width;
      var fontSize:Int = (size == null || size <= 0) ? 16 : size;
      var txt:FlxText = new FlxText(x, y, fieldWidth, label, fontSize);
      // Psych's TextFunctions.makeLuaText: VCR 16px, centered, 2px black outline, on camHUD with
      // a locked scrollFactor. The camHUD default matters even when the script later calls
      // setObjectCamera: anything left unpinned would otherwise ride the game camera, and with
      // Show Time! zooming camGame to 0.3 those texts would render tiny and misplaced.
      txt.setFormat(Paths.uiFont(), fontSize, 0xFFFFFFFF, FlxTextAlign.CENTER, FlxTextBorderStyle.OUTLINE, 0xFF000000);
      txt.borderSize = 2;
      txt.scrollFactor.set(0, 0);
      var playState:Null<PlayState> = host?.playState();
      if (playState != null) txt.cameras = [playState.camHUD];
      objects.addText(tag, txt);
    });

    add('addLuaText', function(tag:String, ?inFront:Bool = false):Void
    {
      var txt:Null<FlxText> = objects.getText(tag);
      if (txt == null)
      {
        logToConsole('WARNING: addLuaText("$tag") has no such text.');
        return;
      }
      host?.addSprite(txt, inFront);
      objects.onStage.set(tag, true);
    });

    add('removeLuaText', function(tag:String, ?destroy:Bool = true):Void
    {
      var txt:Null<FlxText> = objects.getText(tag);
      if (txt == null) return;
      host?.removeSprite(txt, destroy);
      objects.removeText(tag);
    });

    // NOTE: `setTextString` is registered once above (text map first, resolver fallback); do not
    // add a second registration or the last one silently wins and drops the other's behaviour.

    add('setTextSize', function(tag:String, size:Int):Void
    {
      var txt:Null<FlxText> = objects.getText(tag);
      if (txt == null) return;
      var t:FlxText = cast txt;
      t.size = size;
    });

    add('setTextColor', function(tag:String, color:String):Void
    {
      var txt:Null<FlxText> = objects.getText(tag);
      if (txt != null) txt.color = parseColor(color);
    });

    // Psych signature: setTextBorder(tag, size, color, ?style='outline'). The old parameter order
    // (style first) made every mod call such as `setTextBorder(t, 4, 'FFFFFF')` pass a number as
    // the style and dropped the border entirely.
    add('setTextBorder', function(tag:String, size:Float, color:String, ?style:String = 'outline'):Void
    {
      var txt:Null<FlxText> = objects.getText(tag);
      if (txt == null) return;
      var t:FlxText = cast txt;

      // Psych forces `none` when the size is not positive. `size` is not optional, so only the
      // positivity matters here: on a static target a `Float` cannot be `null` anyway.
      var styleName:String = (size > 0) ? Std.string(style) : 'none';

      t.borderStyle = switch (styleName.toLowerCase())
      {
        case 'shadow': FlxTextBorderStyle.SHADOW;
        case 'outline_fast', 'outlinefast': FlxTextBorderStyle.OUTLINE_FAST;
        case 'none': FlxTextBorderStyle.NONE;
        default: FlxTextBorderStyle.OUTLINE;
      };

      t.borderColor = parseColor(color);
      if (size > 0) t.borderSize = size;
    });

    add('setTextAlignment', function(tag:String, align:String):Void
    {
      var txt:Null<FlxText> = objects.getText(tag);
      if (txt == null) return;
      var t:FlxText = cast txt;

      t.alignment = switch (align.toLowerCase())
      {
        case 'left': FlxTextAlign.LEFT;
        case 'right': FlxTextAlign.RIGHT;
        case 'justify': FlxTextAlign.JUSTIFY;
        default: FlxTextAlign.CENTER;
      };
    });

    add('setTextWidth', function(tag:String, width:Float):Void
    {
      var txt:Null<FlxText> = objects.getText(tag);
      if (txt != null) txt.fieldWidth = width;
    });

    add('setTextWordWrap', function(tag:String, wrap:Bool):Void
    {
      var txt:Null<FlxText> = objects.getText(tag);
      if (txt != null) txt.wordWrap = wrap == true;
    });
  }

  function registerTween(s:State):Void
  {
    // Fire the owning script's `onTweenCompleted(tag)` when one of its `doTween*` tweens ends, the
    // way Psych does; modcharts chain most of their sequencing off it.
    var tweenOptions = function(tag:String, ease:Null<String>):flixel.tweens.TweenOptions
    {
      return {
        ease: parseEase(ease),
        onComplete: function(tween:FlxTween):Void
        {
          // Only drop this tween's own slot; a newer tween may have reused the same tag.
          if (activeTweens.get(tag) == tween) activeTweens.remove(tag);
          PsychLuaManager.fileLog('[probe] tweenCompleted tag=$tag script=${script.fileName}');
          script.call('onTweenCompleted', [tag]);
        }
      };
    };

    add('doTweenX', function(tag:String, vars:String, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'):Void
    {
      var target:Dynamic = resolveTweenTarget(vars);
      if (target == null)
      {
        PsychLuaManager.fileLog('[probe] doTweenX("$tag") target "$vars" not found');
        return;
      }
      activeTweens.set(tag, FlxTween.tween(target, sanitizeTweenFields({x: toFloat(value)}), duration, tweenOptions(tag, ease)));
    });

    add('doTweenY', function(tag:String, vars:String, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'):Void
    {
      var target:Dynamic = resolveTweenTarget(vars);
      if (target == null)
      {
        PsychLuaManager.fileLog('[probe] doTweenY("$tag") target "$vars" not found');
        return;
      }
      activeTweens.set(tag, FlxTween.tween(target, sanitizeTweenFields({y: toFloat(value)}), duration, tweenOptions(tag, ease)));
    });

    add('doTweenAlpha', function(tag:String, vars:String, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'):Void
    {
      var target:Dynamic = resolveTweenTarget(vars);
      if (target == null)
      {
        PsychLuaManager.fileLog('[probe] doTweenAlpha("$tag") target "$vars" not found');
        return;
      }
      activeTweens.set(tag, FlxTween.tween(target, sanitizeTweenFields({alpha: toFloat(value)}), duration, tweenOptions(tag, ease)));
    });

    add('doTweenAngle', function(tag:String, vars:String, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'):Void
    {
      var target:Dynamic = resolveTweenTarget(vars);
      if (target == null) return;
      activeTweens.set(tag, FlxTween.tween(target, sanitizeTweenFields({angle: toFloat(value)}), duration, tweenOptions(tag, ease)));
    });

    add('doTweenZoom', function(tag:String, camera:String, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'):Void
    {
      var cam:Dynamic = resolveTweenTarget(camera);
      if (cam == null) return;
      activeTweens.set(tag, FlxTween.tween(cam, sanitizeTweenFields({zoom: toFloat(value)}), duration, tweenOptions(tag, ease)));
    });

    add('cancelTween', function(tag:String):Void
    {
      if (tag == null) return;
      var tween:Null<FlxTween> = activeTweens.get(tag);
      if (tween != null)
      {
        activeTweens.remove(tag);
        tween.cancel();
      }
    });

    add('startTween', function(tag:String, vars:String, values:Any = null, duration:Float, ?options:Any = null):Void
    {
      var target:Dynamic = resolveTweenTarget(vars);
      if (target == null || values == null) return;

      // Psych tweens *every* field the script put in the values table (`startTween('idk', 'game',
      // {playbackRate = 0}, ...) slows the song on game over). Hard-coding x/y/alpha built a
      // VarTween for `x` on objects that have no such property, which crashed with
      // "The object does not have the property x" - and silently dropped the actual field.
      var fields:Dynamic = {};
      var fieldNames:Array<String> = Reflect.fields(values);
      PsychLuaManager.fileLog('[probe] startTween("$tag","$vars") values=[${fieldNames.join(',')}] options=${options == null ? 'null' : Std.string(Reflect.fields(options))} script=${script.fileName}');
      if (fieldNames.length == 0) return;
      for (field in fieldNames)
      {
        Reflect.setField(fields, field, readField(values, field));
      }

      var ease:Null<String> = null;
      if (options != null)
      {
        var rawEase:Dynamic = readField(options, 'ease');
        if (rawEase != null) ease = Std.string(rawEase);
      }
      var sanitized:Dynamic = sanitizeTweenFields(fields);
      if (Reflect.fields(sanitized).length == 0)
      {
        PsychLuaManager.fileLog('[probe] startTween("$tag") skipped - all fields were reserved option keys');
        return;
      }
      activeTweens.set(tag, FlxTween.tween(target, sanitized, duration, tweenOptions(tag, ease)));
    });
  }

  /**
   * Psych mods sometimes put tween-option names (`ease`, `type`, ...) inside the *values*
   * table instead of the `options` argument (`startTween('x', 'obj', {ease='linear'}, ...)`).
   * Flixel's VarTween treats every key in `values` as a property of the target and throws
   * "The object does not have the property ease" on its first update, crashing the game.
   * Strip reserved option keys before building the VarTween, and log when one was present
   * so the offending script call can be found.
   */
  function sanitizeTweenFields(fields:Dynamic):Dynamic
  {
    var names:Array<String> = Reflect.fields(fields);
    var out:Dynamic = {};
    for (name in names)
    {
      switch (name)
      {
        case 'ease', 'type', 'onComplete', 'onStart', 'onUpdate', 'loopDelay', 'startDelay', 'pause':
          PsychLuaManager.fileLog('[probe] tween field "$name" stripped (reserved option key) script=${script.fileName}');
        default:
          Reflect.setField(out, name, Reflect.field(fields, name));
      }
    }
    return out;
  }

  /**
   * Psych's `LuaUtils.tweenPrepare` accepts nested targets: `doTweenX(tag, 'dad.scale', ...)`
   * resolves the `dad` object, takes its `scale` FlxPoint and tweens the point. Tenna's dialogue
   * box animations in Show Time! pulse the host character this way. Resolve the whole name
   * first (plain tags, `group.members[N]`, engine names), then fall back to root + trailing
   * field for the nested spellings.
   */
  function resolveTweenTarget(vars:String):Dynamic
  {
    var target:Dynamic = resolve(vars);
    if (target != null) return target;
    if (vars == null) return null;

    var dot:Int = vars.lastIndexOf('.');
    if (dot <= 0 || dot >= vars.length - 1) return null;

    var root:Dynamic = resolve(vars.substring(0, dot));
    if (root == null) return null;

    return readField(root, vars.substring(dot + 1));
  }

  /**
   * Psych's `timer_<tag>` registry. Psych stores timers in the global `MusicBeatState` variables
   * map, so a tag set by one script is reachable from another; mirror that with a static map.
   */
  static var timers:Map<String, FlxTimer> = [];

  function registerTimer(s:State):Void
  {
    // Psych's `FunkinLua.runTimer`: cancels any timer already registered under the same tag
    // first, tracks it under `timer_<tag>` for `cancelTimer`, reports
    // `onTimerCompleted(originalTag, loops, loopsLeft)` and returns the registered key.
    add('runTimer', function(tag:String, ?time:Float = 1, ?loops:Int = 1):String
    {
      cancelTaggedTimer(tag);

      var timer:FlxTimer = new FlxTimer().start(time, function(tmr:FlxTimer)
      {
        if (tmr.finished) timers.remove('timer_$tag');
        script.call('onTimerCompleted', [tag, tmr.loops, tmr.loopsLeft]);
      }, loops);
      timers.set('timer_$tag', timer);
      return 'timer_$tag';
    });

    // Psych's `LuaUtils.cancelTimer`: cancels ONLY the timer stored under `timer_<tag>`.
    // The old implementation cancelled every timer alive in the game, so one script's
    // cancelTimer silently killed every other script's timers too.
    add('cancelTimer', function(tag:String):Void
    {
      cancelTaggedTimer(tag);
    });
  }

  static function cancelTaggedTimer(tag:String):Void
  {
    var key:String = 'timer_$tag';
    var timer:Null<FlxTimer> = timers.get(key);
    if (timer == null) return;
    timers.remove(key);
    timer.cancel();
  }

  function registerCamera(s:State):Void
  {
    add('setCameraZoom', function(value:Float):Void host?.setCameraZoom(value));

    add('setCameraScroll', function(x:Float, y:Float):Void
    {
      var cam:Null<funkin.graphics.FunkinCamera> = host?.playState()?.camGame;
      if (cam != null) cam.scroll.set(x - FlxG.width / 2, y - FlxG.height / 2);
    });

    add('setCameraFollowPoint', function(x:Float, y:Float):Void host?.setCameraFollowPoint(x, y));
    add('addCameraFollowPoint', function(?x:Float = 0, ?y:Float = 0):Void host?.addCameraFollowPoint(x, y));

    add('getCameraScrollX', function():Float
    {
      var cam = host?.playState()?.camGame;
      return cam == null ? 0 : cam.scroll.x + FlxG.width / 2;
    });

    add('getCameraScrollY', function():Float
    {
      var cam = host?.playState()?.camGame;
      return cam == null ? 0 : cam.scroll.y + FlxG.height / 2;
    });

    add('cameraShake', function(camera:String, intensity:Float, duration:Float):Void
    {
      var cam:Dynamic = resolve(camera);
      if (cam == null) cam = host?.playState()?.camGame;
      if (cam == null) return;

      try
      {
        FlxG.camera.shake(intensity / 100.0, duration);
      }
      catch (e:Dynamic)
      {
      }
    });

    add('cameraFlash', function(camera:String, color:String, duration:Float, ?forced:Bool = false):Void
    {
      var cam:Dynamic = resolve(camera);
      if (cam == null) cam = host?.playState()?.camGame;
      if (cam == null) return;

      try
      {
        // Psych 0.6.3: flash(color, duration, null, forced)。第 4 参被丢掉时，连续闪光
        // 会被 flixel 自己吞掉（上一次还没结束），mod 的闪光事件看起来"随机不生效"。
        cast(cam, flixel.FlxCamera).flash(parseColor(color), duration, null, forced == true);
      }
      catch (e:Dynamic)
      {
      }
    });

    // Psych's 5th arg is named `fadeOut` in source-p but is passed straight through as flixel's
    // `FadeIn`: `cameraFade(cam,'000000',0.25)` fades TO the color, and
    // `cameraFade(cam,'000000',0.25,false,true)` fades back IN from it (used to reveal an intro
    // video). The old mapping inverted both calls, so a cutscene selection ended on a black
    // screen and the video reveal faded the other way.
    add('cameraFade', function(camera:String, color:String, duration:Float, ?forced:Bool = false, ?isFadeIn:Bool = false):Void
    {
      var cam:Dynamic = resolve(camera);
      if (cam == null) cam = host?.playState()?.camGame;
      PsychLuaManager.fileLog('[probe] cameraFade cam=$camera resolved=${cam != null} dur=$duration fadeIn=$isFadeIn (script=${script.fileName})');
      if (cam == null) return;

      try
      {
        var target:flixel.FlxCamera = cast cam;
        target.fade(parseColor(color), duration, isFadeIn == true);
      }
      catch (e:Dynamic)
      {
      }
    });

    add('cameraSetTarget', function(target:String):Void
    {
      var obj:Dynamic = resolve(target);
      if (obj == null) return;

      try
      {
        var x:Float = cast(Reflect.getProperty(obj, 'x'), Float);
        var y:Float = cast(Reflect.getProperty(obj, 'y'), Float);
        host?.setCameraFollowPoint(x, y);
      }
      catch (e:Dynamic)
      {
      }
    });
  }

  function registerGameState(s:State):Void
  {
    add('getHealth', function():Float return host?.health() ?? 1.0);
    add('setHealth', function(value:Float):Void host?.setHealth(value));
    add('addHealth', function(value:Float):Void host?.setHealth((host?.health() ?? 1.0) + value));

    add('getSongPosition', function():Float return host?.songPosition() ?? 0.0);
    add('getScore', function():Float return host?.score() ?? 0.0);
    add('addScore', function(value:Int = 0):Void host?.addScore(value));
    add('setScore', function(value:Int = 0):Void host?.setScore(value));

    add('getCharacterX', function(type:String):Float return characterAxis(type, 'x'));
    add('setCharacterX', function(type:String, value:Float):Void setCharacterAxis(type, 'x', value));
    add('getCharacterY', function(type:String):Float return characterAxis(type, 'y'));
    add('setCharacterY', function(type:String, value:Float):Void setCharacterAxis(type, 'y', value));

    add('getMouseX', function(?camera:Null<String> = 'game'):Float return FlxG.mouse.x);
    add('getMouseY', function(?camera:Null<String> = 'game'):Float return FlxG.mouse.y);

    // Psych's `triggerEvent` is how modcharts drive everything the engine does on its own:
    // the camera, camera zoom, character animations, scroll speed and so on. Nearly every stage
    // script carries the same `Camera Follow Pos` boilerplate, so leaving this empty means the
    // camera never goes where the mod was written to put it and the whole stage looks offset.
    add('triggerEvent', function(name:String, ?value1:String = '', ?value2:String = ''):Bool
    {
      return triggerPsychEvent(name, value1, value2);
    });

    add('endSong', function():Void host?.endSong());
    add('startCountdown', function():Void host?.startCountdown());
    add('precacheSound', function(name:String):Void
    {
      try
      {
        FlxG.sound.load(Paths.sound(name));
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: precacheSound("$name") failed: $e');
      }
    });
    add('precacheMusic', function(name:String):Void
    {
      try
      {
        FlxG.sound.load(Paths.music(name));
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: precacheMusic("$name") failed: $e');
      }
    });
    add('FlxColor', function(color:String):Int return parseColor(color));
    add('getColorFromName', function(color:String):Int return parseColor(color));
    add('getColorFromString', function(color:String):Int return parseColor(color));
    add('getColorFromHex', function(color:String):Int return parseColor('#$color'));
  }

  /**
   * The long tail of Psych's API, plus the Psych events.
   *
   * A missing function is not a harmless no-op for a mod: Lua raises "attempt to call a nil
   * value" at the call site, and the rest of that callback never runs. One unimplemented name can
   * therefore cost a script its whole setup - which is exactly what "some scripts don't work"
   * looks like from the outside.
   */
  function registerCompat(s:State):Void
  {
    // Apply per-frame note state to the live strumline groups instead of making Lua walk the
    // stable Psych note-index table, which retains every note spawned during the whole song.
    add('setActiveNotesCopyY', function(copyY:Bool, ?noteType:String = ''):Void
    {
      var playState:Null<PlayState> = host?.playState();
      if (playState == null) return;

      for (strumline in [playState.opponentStrumline, playState.playerStrumline])
      {
        if (strumline == null || strumline.notes == null || strumline.notes.members == null) continue;

        for (note in strumline.notes.members)
        {
          if (note == null || !note.alive) continue;
          if (noteType != null && noteType.length > 0 && PsychLuaManager.psychNoteType(note) != noteType) continue;
          note.copyY = copyY;
        }
      }
    });

    // --- grouped property access (strumlines and the note group) ---
    add('setPropertyFromGroup', function(group:String, index:Int, variable:String, value:Dynamic, ?allowMaps:Bool = false,
      ?allowInstances:Bool = false, ?allowMismatch:Bool = false):Void
    {
      // `unspawnNotes` has no sprites yet; its members are chart notes held by the manager.
      if (isUnspawnGroup(group))
      {
        PsychLuaManager.writeUnspawnField(index, variable, value);
        return;
      }

      var target:Null<FlxSprite> = resolveGroupMember(group, index);
      if (target == null) return;

      // Note-specific Psych names have to be intercepted before reflection, because NoteSprite's
      // `noteData` is a structured object here rather than Psych's lane integer.
      if (!writeMemberField(target, variable, value)) writePath(target, variable, value);
    });

    add('getPropertyFromGroup', function(group:String, index:Int, variable:String, ?allowMaps:Bool = false):Dynamic
    {
      if (isUnspawnGroup(group))
      {
        return PsychLuaManager.readUnspawnField(index, variable);
      }

      var target:Null<FlxSprite> = resolveGroupMember(group, index);
      if (target == null) return null;

      return readMemberField(target, variable);
    });

    // --- animation ---
    add('objectPlayAnimation', function(tag:String, name:String, ?forced:Bool = false, ?startFrame:Int = 0):Void
    {
      var target:Dynamic = resolve(tag);
      if (target == null) return;

      playAnimationOn(target, name, forced == true, startFrame == null ? 0 : startFrame);
    });

    // `addAnimationByIndices` 曾在这里重复注册过一份较弱的实现（只认 objects.sprites、
    // 只吃逗号字符串）。`add()` 同名后注册会静默覆盖先注册，导致 registerAnimation() 里那份
    // 支持 Null 前缀 / Dynamic 索引表 / createInstance 对象 / 自动 play 的完整版完全失效。
    // 已合并到 registerAnimation()，这里不要再注册第二次。

    add('characterPlayAnim', function(character:String, name:String, ?forced:Bool = false):Void
    {
      var target:Null<BaseCharacter> = cast resolve(character);
      if (target == null) return;

      target.playAnimation(name, forced == true, forced == true);
    });

    // --- tweens ---
    add('doTweenColor', function(tag:String, vars:String, color:String, duration:Float, ?ease:Null<String> = 'linear'):Void
    {
      var target:Dynamic = resolveTweenTarget(vars);
      if (target == null) return;

      var current:Dynamic = readField(target, 'color');
      var from:Int = current == null ? 0xFFFFFFFF : Std.int(toFloat(current));

      try
      {
        activeTweens.set(tag, FlxTween.color(cast target, duration, from, parseColor(color), {ease: parseEase(ease)}));
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: doTweenColor("$tag") failed: $e');
      }
    });

    // Psych tweens the strums by index, 0-3 being the opponent's and 4-7 the player's.
    add('noteTweenX', function(tag:String, note:Int, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'):Void
    {
      tweenStrum(tag, note, 'x', value, duration, ease);
    });
    add('noteTweenY', function(tag:String, note:Int, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'):Void
    {
      tweenStrum(tag, note, 'y', value, duration, ease);
    });
    add('noteTweenAlpha', function(tag:String, note:Int, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'):Void
    {
      tweenStrum(tag, note, 'alpha', value, duration, ease);
    });
    add('noteTweenAngle', function(tag:String, note:Int, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'):Void
    {
      tweenStrum(tag, note, 'angle', value, duration, ease);
    });

    // --- text ---
    add('setTextFont', function(tag:String, font:String):Void
    {
      var txt:Null<FlxText> = objects.getText(tag);
      if (txt == null)
      {
        var raw:Dynamic = resolve(tag);
        if (raw != null && Std.isOfType(raw, FlxText)) txt = cast raw;
      }
      if (txt == null) return;

      var name:String = Std.string(font);
      if (name.indexOf('\\') >= 0) name = name.split('\\').join('/');
      if (name.indexOf('assets/fonts/') == 0) name = name.substr('assets/fonts/'.length);
      while (name.indexOf('fonts/') == 0)
      {
        name = name.substr('fonts/'.length);
      }

      // Psych hands `Paths.font(name)` to flixel (`assets/fonts/<name>`); Polymod resolves that
      // path into the active mod first. Many Psych mods request a font their pack never actually
      // shipped - lakeside.lua asks for `Cinzel-Black.ttf`, which exists neither in this build nor
      // in the mod. Assigning that missing asset path does NOT throw: flixel silently falls back to
      // its built-in pixel font (zero CJK glyphs), so every LuaText renders as boxes / the wrong
      // face. Keep a real font when one is available, otherwise pin the project font (MiSans).
      var fontPath:String = Paths.font(name);
      try
      {
        if (!Assets.exists(fontPath, openfl.utils.AssetType.FONT) && !Assets.exists(fontPath))
        {
          fontPath = Paths.uiFont();
        }
      }
      catch (e:Dynamic)
      {
        fontPath = Paths.uiFont();
      }

      try
      {
        txt.font = fontPath;
      }
      catch (e:Dynamic)
      {
        // A font the game does not ship would otherwise stop the whole callback here; never leave
        // the text on flixel's default face either.
        logToConsole('WARNING: setTextFont("$tag", "$font") failed: $e');
        try
        {
          txt.font = Paths.uiFont();
        }
        catch (e2:Dynamic) {}
      }
    });

    add('setTextHeight', function(tag:String, height:Float):Void
    {
      var txt:Null<FlxText> = objects.getText(tag);
      if (txt != null) txt.fieldHeight = height;
    });

    add('setTextItalic', function(tag:String, italic:Bool):Void
    {
      var txt:Null<FlxText> = objects.getText(tag);
      if (txt != null) txt.italic = italic == true;
    });

    // --- sprites, the newer alias names ---
    add('setLuaSpriteScrollFactor', function(tag:String, scrollX:Float, scrollY:Float):Void
    {
      var sprite:Null<FlxSprite> = objects.getSprite(tag);
      if (sprite != null) sprite.scrollFactor.set(scrollX, scrollY);
    });
    add('luaSpriteMakeGraphic', function(tag:String, width:Int = 256, height:Int = 256, color:String = 'FFFFFF'):Void
    {
      var sprite:Null<FlxSprite> = objects.getSprite(tag);
      if (sprite != null) sprite.makeGraphic(width, height, parseColor(color));
    });
    add('luaSpriteAddAnimationByPrefix', function(tag:String, name:String, prefix:String, ?framerate:Float = 24, ?loop:Bool = true):Void
    {
      var sprite:Null<FlxSprite> = objects.getSprite(tag);
      if (sprite == null || sprite.frames == null) return;

      sprite.animation.addByPrefix(name, prefix, Std.int(framerate == null ? 24.0 : framerate), loop == true);
    });
    add('scaleLuaSprite', function(tag:String, x:Float, y:Float):Void
    {
      var sprite:Null<FlxSprite> = objects.getSprite(tag);
      if (sprite == null) return;

      sprite.scale.set(x, y);
      sprite.updateHitbox();
    });

    // --- random ---
    // Psych 0.6.3 ExtraFunctions.hx:226-243：`max` 可省略（Int 默认 MAX_VALUE，Float 默认 1），
    // `exclude` 是逗号分隔的排除值列表。之前两个参数都必填且无 exclude，mod 里
    // `getRandomInt(0, 3, '1')` 会多传一个参数、`getRandomInt(0)` 会拿不到上限。
    add('getRandomInt', function(min:Int, ?max:Null<Int> = null, ?exclude:Null<String> = ''):Int
    {
      final upper:Int = max == null ? 2147483647 : max;
      return FlxG.random.int(min, upper, parseExcludedInts(exclude));
    });
    add('getRandomFloat', function(min:Float, ?max:Null<Float> = null, ?exclude:Null<String> = ''):Float
    {
      final upper:Float = max == null ? 1.0 : max;
      return FlxG.random.float(min, upper, parseExcludedFloats(exclude));
    });
    add('getRandomBool', function(chance:Float = 50):Bool return FlxG.random.bool(chance));

    // --- read-only geometry ---
    // 原版 FunkinLua.hx:869-929 这些函数都收**变量名**（可带点路径），且 getScreenPosition*
    // 还收一个相机名。旧实现写死默认 `boyfriend` 且不拆点路径，mod 传自定义 sprite 名时
    // 一律静默返回 0。保留默认值只是为了让老脚本仍可用。
    add('getScreenPositionX', function(?tag:Null<String> = 'boyfriend', ?camera:Null<String> = 'game'):Float
      return geometry(tag, 'screenX', camera));
    add('getScreenPositionY', function(?tag:Null<String> = 'boyfriend', ?camera:Null<String> = 'game'):Float
      return geometry(tag, 'screenY', camera));
    add('getMidpointX', function(?tag:Null<String> = 'boyfriend'):Float return geometry(tag, 'midX'));
    add('getMidpointY', function(?tag:Null<String> = 'boyfriend'):Float return geometry(tag, 'midY'));
    add('getGraphicMidpointX', function(?tag:Null<String> = 'boyfriend'):Float return geometry(tag, 'graphicMidX'));
    add('getGraphicMidpointY', function(?tag:Null<String> = 'boyfriend'):Float return geometry(tag, 'graphicMidY'));

    // --- known gaps ---
    // Psych signature: startVideo(videoFile, canSkip = true, forMidSong = false,
    // shouldLoop = false, playOnLoad = true). Mods ship the files loose as `videos/<name>.mp4`;
    // hxvlc plays that disk path directly. A video started from `onStartCountdown` starts the
    // countdown when it finishes, one started from `onEndSong` ends the song, and a mid-song video
    // just plays over the stage.
    add('startVideo', function(videoFile:String, ?canSkip:Bool = true, ?forMidSong:Bool = false, ?shouldLoop:Bool = false, ?playOnLoad:Bool = true):Void
    {
      #if sys
      // 路径解析统一走 `VideoBackground.resolvePath`：扩展名清单只有一份，而且顺带把
      // Windows 上大小写写错的路径（`videos/BG.mp4` 对着磁盘的 `bg.mp4`）也修掉 ——
      // `PsychMods.findFile` 是精确匹配的，以前这种 mod 的视频直接找不到。
      final relative:String = 'videos/' + videoFile;
      final resolved:Null<String> = funkin.play.cutscene.VideoBackground.resolvePath(relative);

      if (resolved == null)
      {
        // Same behaviour as Psych: log and don't start anything. The script's Function_Stop still
        // blocks the countdown/end, but the file name in the log is then obvious.
        logToConsole('ERROR: startVideo("$videoFile"): no video found under videos/ (looked for .mp4/.webm/.mkv/.avi/.mov).');
        return;
      }

      // Only an explicit `forMidSong`, or a call from `onStartCountdown` (intro) or `onEndSong`
      // (outro) gets a special finish action. Anything else - chart events (`onEvent`),
      // `onSongStart`, `onUpdate`, ... - is a mid-song overlay that plays over the stage and does
      // nothing when it finishes. BF-31world's `playVideo` event and hungry's `onSongStart` video
      // both rely on this default, otherwise we would restart the countdown mid-song.
      // Psych semantics (PlayState.startVideo): the ONLY discriminator is `forMidSong`.
      // `inCutscene = !forMidSong` and a non-mid-song video always resumes the flow when it
      // finishes (`startAndEnd` -> endSong when the song is ending, startCountdown otherwise).
      // The call site does not matter: Show Time! starts its intro video from a TIMER callback
      // (onTimerCompleted 'cutsceneTransition'), so a dispatch-context heuristic would classify
      // it as a mid-song overlay and the countdown would never resume - a black, frozen screen.
      var type:CutsceneType = forMidSong == true ? MIDSONG : (PsychLuaManager.songEnding ? ENDING : STARTING);

      logToConsole('startVideo("$videoFile") -> $resolved ($type)');
      VideoCutscene.playFilePath(resolved, type, shouldLoop ?? false, playOnLoad ?? true);
      #else
      logToConsole('WARNING: startVideo("$videoFile") is only supported on desktop (hxvlc) builds.');
      #end
    });
    // --- 视频精灵（Psych 0.7 `makeVideoSprite` / `playVideoSprite`）---
    //
    // 很多 mod 的过场脚本第一行就是 `makeVideoSprite(...)`；缺这两个函数时脚本当场
    // `attempt to call global 'makeVideoSprite' (a nil value)`，整段 onCreate 中断，
    // 后面的黑幕/计时器/回调全都不再建立 —— 表现为「过场不播、歌直接开始」。
    add('makeVideoSprite', function(tag:String, videoPath:String, ?x:Float = 0, ?y:Float = 0):Void
    {
      #if hxvlc
      if (tag == null || tag.length == 0) return;

      final resolved:Null<String> = funkin.play.cutscene.VideoBackground.resolvePath('videos/' + videoPath);
      if (resolved == null)
      {
        logToConsole('ERROR: makeVideoSprite("$videoPath"): no video found under videos/ '
          + '(looked for .mp4/.webm/.mkv/.avi/.mov).');
        return;
      }

      var sprite:funkin.graphics.video.FunkinVideoSprite = new funkin.graphics.video.FunkinVideoSprite(x, y);
      try
      {
        if (!sprite.load(resolved))
        {
          logToConsole('WARNING: makeVideoSprite("$videoPath"): hxvlc could not load "$resolved".');
          return;
        }
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: makeVideoSprite("$videoPath") failed: $e');
        return;
      }

      // 与 Psych 一致：创建后**不自动播放**，等 `playVideoSprite(tag)`。
      // 也先不显示，避免纹理还没解码就被绘制。
      sprite.visible = false;

      // 全屏铺满：视频原尺寸通常不是 1280x720，不缩放就只占中间一块。
      // hxvlc 给尺寸的时机不固定（`onFormatSetup` 里 `bitmap.width` 可能还是 0），
      // 所以逐帧轮询到拿到非零尺寸为止（最多 120 帧）。
      var fitTries:Int = 0;

      function fitVideoToScreen():Void
      {
        if (sprite.bitmap == null) return;

        var frameWidth:Float = sprite.bitmap.width;
        var frameHeight:Float = sprite.bitmap.height;

        if (frameWidth <= 0 || frameHeight <= 0)
        {
          if (fitTries++ < 120) flixel.util.FlxTimer.wait(0, fitVideoToScreen);
          return;
        }

        sprite.scale.set(FlxG.width / frameWidth, FlxG.height / frameHeight);
        sprite.updateHitbox();
        sprite.setPosition((FlxG.width - sprite.width) * 0.5, (FlxG.height - sprite.height) * 0.5);
      }

      flixel.util.FlxTimer.wait(0, fitVideoToScreen);

      objects.addSprite(tag, sprite);
      host?.addSprite(sprite, true);
      #else
      logToConsole('WARNING: makeVideoSprite is only supported on hxvlc builds.');
      #end
    });

    add('playVideoSprite', function(tag:String, ?shouldLoop:Bool = false):Bool
    {
      final sprite:Null<FlxSprite> = objects.getSprite(tag);
      if (sprite == null)
      {
        logToConsole('WARNING: playVideoSprite("$tag"): no such video sprite.');
        return false;
      }

      #if hxvlc
      if (!Std.isOfType(sprite, funkin.graphics.video.FunkinVideoSprite)) return false;

      final video:funkin.graphics.video.FunkinVideoSprite = cast sprite;
      try
      {
        // 保险：`makeVideoSprite` 时可能还没有 host（脚本在 `onCreate` 早期就建视频），
        // 那样精灵只是登记在对象表里、从未进入显示列表 —— census 里表现为
        // `created-not-added`，播放时自然什么都看不到。这里在播放前补一次挂载。
        host?.addSprite(video, true);

        // hxvlc 的循环是通过 `load()` 的播放选项设的（`--input-repeat`），创建时已经加载过，
        // 这里只负责开始播放；`shouldLoop` 目前不生效，记一条提示而不是静默忽略。
        if (shouldLoop == true) logToConsole('NOTE: playVideoSprite("$tag"): looping is not supported yet.');
        return video.play();
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: playVideoSprite("$tag") failed: $e');
        return false;
      }
      #else
      return false;
      #end
    });

    add('stopVideoSprite', function(tag:String):Void
    {
      #if hxvlc
      final video:Null<funkin.graphics.video.FunkinVideoSprite> = videoSpriteFor(tag);
      if (video == null) return;
      try
      {
        video.stop();
        video.visible = false;
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: stopVideoSprite("$tag") failed: $e');
      }
      #end
    });

    add('pauseVideoSprite', function(tag:String, ?pause:Bool = true):Void
    {
      #if hxvlc
      final video:Null<funkin.graphics.video.FunkinVideoSprite> = videoSpriteFor(tag);
      if (video == null) return;
      try
      {
        // 用一个函数表达「暂停/继续」：Psych 的脚本既写 pauseVideoSprite(tag) 也写
        // pauseVideoSprite(tag, false)，两边的调用点都在过场里。
        if (pause == false) video.resume();
        else video.pause();
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: pauseVideoSprite("$tag") failed: $e');
      }
      #end
    });

    add('resumeVideoSprite', function(tag:String):Void
    {
      #if hxvlc
      final video:Null<funkin.graphics.video.FunkinVideoSprite> = videoSpriteFor(tag);
      if (video == null) return;
      try
      {
        video.resume();
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: resumeVideoSprite("$tag") failed: $e');
      }
      #end
    });

    add('setVideoSpritePos', function(tag:String, x:Float, y:Float):Void
    {
      #if hxvlc
      final video:Null<funkin.graphics.video.FunkinVideoSprite> = videoSpriteFor(tag);
      if (video == null) return;
      video.setPosition(x ?? 0, y ?? 0);
      #end
    });

    add('removeVideoSprite', function(tag:String):Void
    {
      #if hxvlc
      final video:Null<funkin.graphics.video.FunkinVideoSprite> = videoSpriteFor(tag);
      if (video == null) return;

      try
      {
        video.stop();
      }
      catch (e:Dynamic) {}

      host?.removeSprite(video, true);
      objects.removeSprite(tag);
      #end
    });

    // --- 自定义：视频当**背景** ---
    // 与上面的 `startVideo` 是两件事：那是过场（camOther 盖满屏幕、遮黑、播完起倒计时/结束歌曲），
    // 这一组是舞台背景（进 Stage 群组、排在角色后面、默认静音 + 循环、跟镜头一起缩放）。
    // 实现在 funkin.play.cutscene.VideoBackground；HScript 侧对应 `game.setVideoBackground(...)`。
    add('setVideoBackground', function(path:String, ?options:Dynamic = null):Bool
    {
      if (path == null || path.length == 0) return false;

      final playState:Null<PlayState> = PlayState.instance;
      if (playState == null) return false;

      final ok:Bool = playState.setVideoBackground(path, options);
      if (!ok)
      {
        logToConsole('ERROR: setVideoBackground("$path"): no playable video found '
          + '(looked under videos/ for .mp4/.webm/.mkv/.avi/.mov).');
      }
      return ok;
    });
    add('clearVideoBackground', function():Void
    {
      PlayState.instance?.clearVideoBackground();
    });
    add('hasVideoBackground', function():Bool return funkin.play.cutscene.VideoBackground.isActive());
    add('setVideoBackgroundOption', function(name:String, value:Dynamic):Bool
    {
      final playState:Null<PlayState> = PlayState.instance;
      if (playState == null) return false;

      final ok:Bool = playState.setVideoBackgroundOption(name, value);
      if (!ok)
      {
        logToConsole('WARNING: setVideoBackgroundOption("$name"): unknown option (or no background video is playing).');
      }
      return ok;
    });
    // 两个最常用的开关各给一个短名字，脚本里读起来比 `setVideoBackgroundOption('paused', …)` 顺。
    add('pauseVideoBackground', function():Void
    {
      PlayState.instance?.setVideoBackgroundOption('paused', true);
    });
    add('resumeVideoBackground', function():Void
    {
      PlayState.instance?.setVideoBackgroundOption('paused', false);
    });
    // 视频时间轴（秒）：做「视频卡点」时脚本要对拍子取时间，而不是自己数 elapsed。
    add('getVideoBackgroundTime', function():Float return funkin.play.cutscene.VideoBackground.getTime());
    add('getVideoBackgroundDuration', function():Float return funkin.play.cutscene.VideoBackground.getDuration());

    add('runHaxeCode', function(code:String, ?varsToBring:Dynamic = null, ?funcToRun:Null<String> = null,
      ?funcArgs:Null<Array<Dynamic>> = null):Dynamic
    {
      if (code == null || code.length == 0) return null;
      // Psych 0.6.3 HScript.hx:354：可以把 Lua 变量带进 HScript、并直接调用片段里定义的
      // 某个函数。之前只认第一个参数，mod 用 `runHaxeCode(code, {x=1}, 'onCreate')` 时
      // 后三个全被丢掉，函数根本不会被调用。
      var result:Dynamic = PsychHScript.run(code, script.modFolder, host, varsToBring, funcToRun, funcArgs);
      return result == null ? '' : result;
    });
    add('runHaxeFunction', function(funcToRun:String, ?funcArgs:Null<Array<Dynamic>> = null):Dynamic
    {
      // 复用同一段缓存的空片段，只播种子、调已注册的函数。
      var result:Dynamic = PsychHScript.run('', script.modFolder, host, null, funcToRun, funcArgs);
      return result == null ? '' : result;
    });
    add('addHaxeLibrary', function(libName:String, ?libPackage:Null<String> = ''):Void
    {
      // Psych 0.6.3 HScript.hx:389：第二个参数是**包名**（`addHaxeLibrary('FlxSprite','flixel')`
      // -> resolve `flixel.FlxSprite`），不是别名。旧实现把它当别名，且只 resolve 裸类名
      // （永远失败），所以带包的写法整个没生效。
      final pkg:String = libPackage == null ? '' : libPackage;
      final full:String = pkg.length > 0 ? '$pkg.$libName' : libName;
      var cls:Null<Dynamic> = Type.resolveClass(full);
      if (cls == null) cls = Type.resolveEnum(full);
      if (cls == null && full != libName) cls = Type.resolveClass(libName);
      if (cls != null) PsychLuaManager.luaVariables.set(libName, cls);
    });

    // ---- 3D 场景（flx3d + away3d）----
    //
    // 原版 Psych 没有 3D，这套是给 `flx3d` 补的平坦入口。`Flx3DCamera` 在 Haxe 里要
    // 手动 `FlxG.cameras.add()` 才会 `render()`、模型要自己读字节、相机默认还停在原点
    // —— 这三件事 Lua 都写不出来，所以包成一层：
    //
    //   add3DCamera('c')                                     -- 全屏、相机退到 z=-400
    //   add3DModel('c', 'mods/mymod/models/cube.obj', 'mods/mymod/images/skin.png')
    //   set3DModelAngle('c', 1, 0, 45, 0)                     -- 模型 1 起
    //   set3DBackground('c', 1)                               -- 想要纯 3D 场景就把背景刷黑
    //
    // 全部返回 Bool / Void，失败写入 `psychlua.log`（`[Psych3D]` 前缀），不抛异常。
    add('is3DAvailable', function():Bool {
      return Psych3D.isAvailable();
    });
    add('add3DCamera', function(tag:String, x:Float = 0, y:Float = 0, width:Int = 0, height:Int = 0):Bool {
      return Psych3D.addCamera(tag, x, y, width, height);
    });
    // 3D **舞台**：不透明、画在角色后面、自动隐藏引擎的 2D 舞台（摘掉时还原）。
    // 「3D 舞台 + 2D 角色/UI」用这一个就够，不用再手动藏背景。
    add('add3DStage', function(tag:String, x:Float = 0, y:Float = 0, width:Int = 0, height:Int = 0):Bool {
      return Psych3D.addStage(tag, x, y, width, height);
    });
    add('remove3DCamera', function(tag:String):Void {
      Psych3D.removeCamera(tag);
    });
    add('add3DModel', function(tag:String, modelPath:String, ?texturePath:String, scale:Float = 1):Bool {
      return Psych3D.addModel(tag, modelPath, texturePath, scale);
    });
    add('set3DCameraPos', function(tag:String, x:Float = 0, y:Float = 0, z:Float = -400):Void {
      Psych3D.setCameraPos(tag, x, y, z);
    });
    add('set3DCameraAngle', function(tag:String, x:Float = 0, y:Float = 0, z:Float = 0):Void {
      Psych3D.setCameraAngle(tag, x, y, z);
    });
    add('set3DBackground', function(tag:String, alpha:Float = 0):Void {
      Psych3D.setBackground(tag, alpha);
    });
    add('set3DModelAngle', function(tag:String, index:Int = 1, x:Float = 0, y:Float = 0, z:Float = 0):Void {
      Psych3D.setModelAngle(tag, index, x, y, z);
    });
    add('set3DModelScale', function(tag:String, index:Int = 1, scale:Float = 1):Void {
      Psych3D.setModelScale(tag, index, scale);
    });

    add('addCharacterToList', function(name:String, type:String):Void
    {
      // Psych precaches the character HERE so later `Change Character` swaps never hitch. Mods
      // swap to characters their scripts name (not the chart), so a no-op here would turn the
      // first swap mid-song into a multi-second synchronous atlas load. The instance is thrown
      // away; its atlas stays in the bitmap cache.
      if (!PsychEventBridge.precacheCharacter(name))
      {
        logToConsole('WARNING: addCharacterToList("$name", "$type"): no character data found.');
      }
    });
  }

  /**
   * Whether a group path addresses Psych's pre-spawn `unspawnNotes` group (bare or `.members`).
   */
  function isUnspawnGroup(group:String):Bool
  {
    if (group == null) return false;
    var name:String = StringTools.trim(group).toLowerCase();
    if (name.endsWith('.members')) name = name.substr(0, name.length - '.members'.length);
    return name == 'unspawnnotes';
  }

  /**
   * Whether a dotted class name is Psych's game-over screen (`substates.GameOverSubstate`).
   */
  function isGameOverSubstateClass(className:String):Bool
  {
    if (className == null) return false;
    var name:String = StringTools.trim(className).toLowerCase();
    return name == 'substates.gameoversubstate' || name == 'gameoversubstate';
  }

  /**
   * One `getPropertyFromClass` / `setPropertyFromClass` attempt against the Psych class aliases.
   */
  function accessPsychClass(className:String, path:String, value:Dynamic, isSet:Bool):PsychClassAccess
  {
    if (className == null || path == null || StringTools.trim(path).length == 0) return {handled: false, value: null};

    var name:String = StringTools.trim(className).toLowerCase();

    // --- FlxG: the most-read "class" in mods, and the one that used to break them ---
    //
    // `Type.resolveClass('flixel.FlxG')` fails on a C++ target, so the lookup used to return
    // `null`. A script then computed `nil * 2` while sizing a sprite, the arithmetic error aborted
    // the callback, and every statement after it - including the `setProperty(..., 'alpha', 0)`
    // which hides a freshly built black overlay - never ran. That is what left a full-screen
    // opaque sprite on `funk`'s `custom_events/backgroundfade.lua` and blacked out the stage.
    //
    // Psych exposes the screen size here, which is what mods size their overlays and text from.
    if (name == 'flixel.flxg' || name == 'flxg')
    {
      var field:String = StringTools.trim(path);
      switch (field)
      {
        case 'width':
          return {handled: true, value: FlxG.width};
        case 'height':
          return {handled: true, value: FlxG.height};
        case 'volume':
          if (isSet) FlxG.sound.volume = value;
          return {handled: true, value: FlxG.sound.volume};
        case 'mute':
          if (isSet) FlxG.sound.muted = value == true;
          return {handled: true, value: FlxG.sound.muted};
        default:
          // Anything else resolves against the real class statics, when reflection can reach one.
          var flxg:Null<Dynamic> = Type.resolveClass('flixel.FlxG');
          if (flxg == null) return {handled: true, value: null};
          try
          {
            return {handled: true, value: walkReflectPath(flxg, path, value, isSet)};
          }
          catch (e:Dynamic)
          {
            return {handled: true, value: null};
          }
      }
    }

    // --- ClientPrefs: settings live in `funkin.Preferences` under different names ---
    if (name == 'backend.clientprefs' || name == 'clientprefs')
    {
      return accessClientPrefs(path, value, isSet);
    }

    // --- Conductor: this project keeps `songPosition` and friends on `Conductor.instance` ---
    if (name == 'backend.conductor' || name == 'conductor')
    {
      var instance = Conductor.instance;
      if (instance == null) return {handled: true, value: null};
      try
      {
        return {handled: true, value: walkReflectPath(instance, path, value, isSet)};
      }
      catch (e:Dynamic)
      {
        return {handled: true, value: null};
      }
    }

    // --- PlayState: statics this codebase carries elsewhere ---
    if (name == 'states.playstate' || name == 'playstate')
    {
      var trimmed:String = StringTools.trim(path);

      if (trimmed == 'seenCutscene')
      {
        if (isSet) PsychLuaManager.seenCutscene = value == true;
        return {handled: true, value: PsychLuaManager.seenCutscene};
      }

      if (trimmed == 'chartingMode')
      {
        // There is no charting mode here; mods read it to decide whether gameplay edits are safe.
        return {handled: true, value: false};
      }

      var cls:Null<Dynamic> = Type.resolveClass('funkin.play.PlayState');
      if (cls != null)
      {
        try
        {
          return {handled: true, value: walkReflectPath(cls, path, value, isSet)};
        }
        catch (e:Dynamic)
        {
          return {handled: true, value: null};
        }
      }
      return {handled: true, value: null};
    }

    // --- Main: the entry class lives in the `funkin` package here ---
    if (name == 'main' || name == 'backend.main')
    {
      // Mods written for Psych's mobile forks branch on `Main.platform` (`'Phones'` vs anything
      // else) to pick touch controls - and some read it every frame, so a missing-field warning
      // would spam the log 60x a second. This desktop build is always "not a phone"; `'PCs'` is
      // the value those forks use on desktop.
      if (StringTools.trim(path) == 'platform') return {handled: true, value: isSet ? null : 'PCs'};

      var cls:Null<Dynamic> = Type.resolveClass('funkin.Main');
      if (cls == null) cls = Type.resolveClass('Main');
      if (cls != null)
      {
        try
        {
          return {handled: true, value: walkReflectPath(cls, path, value, isSet)};
        }
        catch (e:Dynamic)
        {
          return {handled: true, value: null};
        }
      }
      return {handled: true, value: null};
    }

    return {handled: false, value: null};
  }

  /**
   * Serve a `ClientPrefs` access against `funkin.Preferences`.
   *
   * Psych nests its settings under a `data.` table (`data.downScroll`); this project keeps the
   * same settings as static accessors on `Preferences`, matched case-insensitively. Settings
   * without an equivalent serve Psych's defaults and silently drop writes, which beats `nil`
   * arithmetic killing the rest of the callback.
   */
  function accessClientPrefs(path:String, value:Dynamic, isSet:Bool):PsychClassAccess
  {
    var name:String = StringTools.trim(path);
    if (name.indexOf('data.') == 0) name = name.substr(5);

    var lower:String = name.toLowerCase();

    // No equivalent in this codebase: Psych's defaults.
    if (lower == 'noreset' || lower == 'ghosttapping' || lower == 'widescreen' || lower == 'middlescrolldads') return {handled: true, value: false};
    if (lower == 'combooffset') return {handled: true, value: [0, 0, 0, 0]};

    // `framerate` is a (get,set) accessor; Reflect.getProperty on hxcpp does not reliably invoke
    // static property accessors and came back null, which made settings.lua's onDestroy die on
    // string concatenation. Go through the typed accessor (defaults to 60).
    if (lower == 'framerate')
    {
      try
      {
        if (isSet) Preferences.framerate = Std.int(toFloat(value));
        return {handled: true, value: Preferences.framerate};
      }
      catch (e:Dynamic)
      {
        return {handled: true, value: 60};
      }
    }

    var fields:Array<String> = Type.getClassFields(Preferences);
    for (field in fields)
    {
      if (field.toLowerCase() == lower)
      {
        try
        {
          if (isSet)
          {
            Reflect.setProperty(Preferences, field, value);
          }
          return {handled: true, value: Reflect.getProperty(Preferences, field)};
        }
        catch (e:Dynamic)
        {
          return {handled: true, value: null};
        }
      }
    }

    return {handled: true, value: null};
  }

  /**
   * Walk a dot property path over an object tree.
   *
   * Psych's Lua layer walks nested paths like `sound.music.volume` or `application.window.x`
   * segment by segment; a single `Reflect.getProperty` call cannot, and would fail on them.
   */
  function walkReflectPath(root:Dynamic, path:String, value:Dynamic, isSet:Bool):Dynamic
  {
    var parts:Array<String> = StringTools.trim(path).split('.');
    var obj:Dynamic = root;

    for (i in 0...(parts.length - 1))
    {
      if (obj == null) return null;
      obj = Reflect.getProperty(obj, parts[i]);
    }

    if (obj == null) return null;

    var last:String = parts[parts.length - 1];
    if (isSet)
    {
      Reflect.setProperty(obj, last, value);
    }
    return Reflect.getProperty(obj, last);
  }

  /**
   * Resolve Psych's grouped object names (`playerStrums`, `opponentStrums`, `strumLineNotes`,
   * `notes`).
   *
   * @param group The group name.
   * @param index The index inside the group. Psych concatenates the opponent's strums with the
   *              player's, so `strumLineNotes` 4-7 are the player's. `notes` is the single combined
   *              group every scrolling note (both sides) lives in, in spawn order.
   * @return The sprite, or `null` for an empty group slot.
   */
  function resolveGroupMember(group:String, index:Int):Null<FlxSprite>
  {
    if (group == null || index < 0) return null;

    // Scripts address groups either bare (`playerStrums`) or with the FlxGroup member list
    // (`strumLineNotes.members`); the trailing `.members` is not part of the name.
    var name:String = StringTools.trim(group).toLowerCase();
    if (name.endsWith('.members')) name = name.substr(0, name.length - '.members'.length);

    // `notes` is not a strumline: it is the combined, spawn-ordered group of scrolling notes that
    // `PsychLuaManager` maintains.
    if (name == 'notes')
    {
      return PsychLuaManager.noteAtIndex(index);
    }

    var playState:Null<PlayState> = host?.playState();
    if (playState == null) return null;

    var player:Null<Strumline> = playState.playerStrumline;
    var opponent:Null<Strumline> = playState.opponentStrumline;

    var line:Null<Strumline> = null;
    var offset:Int = 0;

    switch (name)
    {
      case 'playerstrums', 'playerstrumline':
        line = player;
      case 'opponentstrums', 'opponentstrumline':
        line = opponent;
      case 'strumlinenotes', 'strums':
        line = index < 4 ? opponent : player;
        offset = index < 4 ? 0 : 4;
      default:
        return null;
    }

    if (line == null) return null;

    var local:Int = index - offset;
    if (local < 0 || local >= line.strumlineNotes.length) return null;

    return line.getByIndex(local);
  }

  /**
   * Read a property off a group member, translating the note fields Psych exposes.
   *
   * A scrolling note is a {@link NoteSprite}, whose `noteData` is a structured
   * `SongNoteData`; Psych scripts expect a lane integer there, plus `noteType`, `mustPress` and
   * `isSustainNote`, none of which are fields on the V-Slice sprite under those names.
   */
  function readMemberField(target:FlxSprite, variable:String):Dynamic
  {
    if (Std.isOfType(target, NoteSprite))
    {
      var note:NoteSprite = cast target;
      switch (variable)
      {
        case 'noteData':
          return PsychLuaManager.psychNoteData(note, PsychLuaManager.isPlayerNote(note));
        case 'noteType':
          return PsychLuaManager.psychNoteType(note);
        case 'mustPress':
          return PsychLuaManager.isPlayerNote(note);
        case 'isSustainNote':
          return note.isHoldNote;
        case 'wasGoodHit':
          return note.hasBeenHit;
        case 'sustainLength', 'length':
          return note.length;
        case 'copyY':
          return note.copyY;
        case 'copyX':
          return note.copyX;
        case 'gfNote':
          return false;
        default:
      }
    }

    return readPath(target, variable);
  }

  /**
   * Receptor 上会让音符跟着动的字段（Psych 的 `Note.followStrumNote` 复制的那几个）。
   */
  static final PSYCH_STRUM_FOLLOW_FIELDS:Array<String> = ['x', 'y', 'alpha'];

  /**
   * Write a property on a group member, translating the note fields Psych exposes.
   *
   * @return Whether the write was handled here. A `false` lets the caller fall back to reflection.
   */
  function writeMemberField(target:FlxSprite, variable:String, value:Dynamic):Bool
  {
    // Receptor 的跟随字段：脚本直接写 `playerStrums[i].x` / `opponentStrums[i].alpha`
    // （lakeside 把玩家箭头搬到屏幕中间、把对手轨道整列透明化）时，已经在屏幕上的音符和长条
    // 必须**同一帧**跟着走，否则 `onUpdatePost` 里写完到下一帧 `updateNotes()` 之间，
    // 音符还留在旧位置 / 旧 alpha 上，看起来就是「音符没进判定区」「对手音符没隐藏」。
    if (Std.isOfType(target, StrumlineNote) && PSYCH_STRUM_FOLLOW_FIELDS.indexOf(variable) >= 0)
    {
      final strum:StrumlineNote = cast target;
      writePath(strum, variable, value);

      final playState:Null<PlayState> = host?.playState();
      final line:Null<Strumline> = playState == null ? null : (strum.isPlayer ? playState.playerStrumline : playState.opponentStrumline);
      if (line != null) line.syncNotesToStrums();
      return true;
    }

    // Receptor re-skin: `setPropertyFromGroup('playerStrums', i, 'texture', skin)` is how a Psych
    // script restyles the whole strumline (Psych's `StrumNote.texture` + `reloadNote`).
    if (Std.isOfType(target, StrumlineNote) && variable == 'texture')
    {
      var strum:StrumlineNote = cast target;
      var skin:Null<String> = value == null ? null : Std.string(value);
      var applied:Bool = skin == null ? false : PsychNoteSkins.applyToStrum(strum, skin, host?.playState()?.noteStyle);
      if (!applied && skin != null)
      {
        logToConsole('WARNING: could not apply note skin "$skin" to a strum (atlas not found).');
      }
      return true;
    }

    if (!Std.isOfType(target, NoteSprite)) return false;
    var note:NoteSprite = cast target;

    // Only the top-level Psych names are intercepted; a dotted path such as `scale.x` falls through
    // to the normal reflective writer.
    if (variable.indexOf('.') >= 0) return false;

    switch (variable)
    {
      // Spawned-note re-skin (`Note.texture` + `reloadNote`).
      case 'texture':
        var skin:Null<String> = value == null ? null : Std.string(value);
        var applied:Bool = skin == null ? false : PsychNoteSkins.applyToNote(note, skin, host?.playState()?.noteStyle);
        if (!applied && skin != null)
        {
          logToConsole('WARNING: could not apply note skin "$skin" to a note (atlas not found).');
        }
        return true;
      // Re-laning a spawned note is not modelled; reflecting an int onto `noteData` would corrupt
      // the sprite's structured SongNoteData, so accept the write as a no-op.
      case 'noteData', 'mustPress', 'isSustainNote':
        return true;
      case 'noteType':
        note.kind = Std.string(value);
        return true;
      case 'multAlpha':
        // 真正的 Psych 字段：每帧 `alpha = receptor.alpha * multAlpha`（见 Strumline.updateNotes）。
        // 不能再直接写 `alpha` —— 那样下一帧就被 copyAlpha 覆盖掉。
        note.multAlpha = toFloat(value);
        return true;
      case 'copyAlpha':
        note.copyAlpha = toBool(value);
        return true;
      case 'copyY':
        note.copyY = toBool(value);
        return true;
      case 'copyX':
        note.copyX = toBool(value);
        return true;
      case 'strumTime':
        note.strumTime = toFloat(value);
        return true;
      case 'sustainLength', 'length':
        note.length = toFloat(value);
        return true;
      default:
        return false;
    }
  }

  /**
   * Tween one of the eight strum notes, addressed the way Psych addresses them.
   */
  function tweenStrum(tag:String, index:Int, field:String, value:Dynamic, duration:Float, ease:Null<String>):Void
  {
    var target:Null<FlxSprite> = resolveGroupMember('strumLineNotes', index);
    if (target == null) return;

    var amount:Float = toFloat(value);

    switch (field)
    {
      case 'x':
        activeTweens.set(tag, FlxTween.tween(target, {x: amount}, duration, {ease: parseEase(ease)}));
      case 'y':
        activeTweens.set(tag, FlxTween.tween(target, {y: amount}, duration, {ease: parseEase(ease)}));
      case 'alpha':
        activeTweens.set(tag, FlxTween.tween(target, {alpha: amount}, duration, {ease: parseEase(ease)}));
      case 'angle':
        activeTweens.set(tag, FlxTween.tween(target, {angle: amount}, duration, {ease: parseEase(ease)}));
      default:
    }
  }

  /**
   * Play an animation on whatever object a script named, character or sprite.
   */
  function playAnimationOn(target:Dynamic, name:String, forced:Bool, startFrame:Int = 0):Void
  {
    if (Std.isOfType(target, BaseCharacter))
    {
      var character:BaseCharacter = cast target;
      character.playAnimation(name, forced, forced);
      return;
    }

    var animation:Dynamic = readField(target, 'animation');
    if (animation == null) return;

    try
    {
      // flixel: play(Name, Forced, Reverse, StartFrame)。原版 deprecated 别名会把
      // `startFrame` 透传，之前兼容层丢掉了第 4 参。
      Reflect.callMethod(animation, Reflect.field(animation, 'play'), [name, forced, false, startFrame]);
    }
    catch (e:Dynamic)
    {
      logToConsole('WARNING: objectPlayAnimation("$name") failed: $e');
    }
  }

  /**
   * Read one of the geometry helpers Psych exposes, for example `getMidpointX('dad')`.
   */
  /**
   * 取一个已注册的视频精灵。
   *
   * 视频函数都只对 `makeVideoSprite` 建出来的对象有效，类型不对时报一条警告并返回 `null`，
   * 免得把普通精灵当视频去 `stop()`（hxvlc 的对象在非视频节点上调用会抛原生异常）。
   *
   * @param tag Lua 标签。
   */
  function videoSpriteFor(tag:String):Null<funkin.graphics.video.FunkinVideoSprite>
  {
    #if hxvlc
    final sprite:Null<FlxSprite> = objects.getSprite(tag);
    if (sprite == null)
    {
      logToConsole('WARNING: "$tag" is not a video sprite.');
      return null;
    }

    if (!Std.isOfType(sprite, funkin.graphics.video.FunkinVideoSprite))
    {
      logToConsole('WARNING: "$tag" is not a video sprite.');
      return null;
    }

    return cast sprite;
    #else
    return null;
    #end
  }

  function geometry(tag:Null<String>, which:String, ?camera:Null<String> = null):Float
  {
    final name:String = tag == null || tag.length == 0 ? 'boyfriend' : tag;
    var target:Dynamic = resolve(name);
    if (target == null)
    {
      // `sprite.child` 之类的点路径：原版靠 getPropertyLoop() 走到末段对象。
      final separator:Int = firstPathSeparator(name);
      if (separator > 0)
      {
        final root:Dynamic = resolve(name.substring(0, separator));
        if (root != null) target = readPath(root, name.substr(separator + 1));
      }
    }
    if (target == null) return 0.0;

    if ((which == 'screenX' || which == 'screenY') && camera != null && Std.isOfType(target, flixel.FlxObject))
    {
      final cam:Null<flixel.FlxCamera> = resolve(camera);
      if (cam != null)
      {
        try
        {
          final point:flixel.math.FlxPoint = cast(target, flixel.FlxObject).getScreenPosition(null, cam);
          return which == 'screenX' ? point.x : point.y;
        }
        catch (e:Dynamic) {}
      }
    }

    return switch (which)
    {
      case 'screenX': toFloat(readField(target, 'x'));
      case 'screenY': toFloat(readField(target, 'y'));
      case 'midX': toFloat(readField(target, 'x')) + toFloat(readField(target, 'width')) * 0.5;
      case 'midY': toFloat(readField(target, 'y')) + toFloat(readField(target, 'height')) * 0.5;
      case 'graphicMidX': toFloat(readField(target, 'x')) + toFloat(readField(target, 'frameWidth')) * 0.5;
      case 'graphicMidY': toFloat(readField(target, 'y')) + toFloat(readField(target, 'frameHeight')) * 0.5;
      default: 0.0;
    };
  }

  function registerSound(s:State):Void
  {
    add('playSound', function(sound:String, ?volume:Float = 1, ?tag:String = null, ?loop:Bool = false):Void
    {
      // `tag` is optional in Psych - `playSound('snd_menumove')` plays immediately and simply
      // cannot be stopped later. The old early-return on a missing tag swallowed every untagged
      // sound, including the cutscene menu's move blip.
      try
      {
        // `FunkinSound` is V-Slice's audio wrapper; it keeps the sound on the game's own
        // pipeline so it pauses with the game like every other sound effect.
        //
        // Psych announces `onSoundFinished(tag)` when a *tagged, non-looping* sound runs out, and
        // mods chain their cutscenes on it (`playSound('boom','boom'); ... onSoundFinished`). The
        // completion callback is handed straight to the loader - the sound is created with
        // `autoDestroy = false`, so it outlives the callback and can still be stopped by tag.
        final finishedTag:Null<String> = (tag == null || tag.length == 0) ? null : tag;
        final notifier:Null<PsychLuaScript> = (finishedTag == null || loop == true) ? null : script;

        var loaded:Null<funkin.audio.FunkinSound> = funkin.audio.FunkinSound.load(Paths.sound(sound), volume == null ? 1.0 : volume, loop == true, false,
          false, false, function()
          {
            if (notifier == null || finishedTag == null || notifier.closed) return;
            notifier.call('onSoundFinished', [finishedTag]);
          }, null, false);
        if (loaded == null) return;

        loaded.play();
        if (tag != null && tag.length > 0) objects.sounds.set(tag, loaded);
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: playSound("$sound") failed: $e');
      }
    });

    add('stopSound', function(tag:String):Void objects.sounds.get(tag)?.stop());
    add('pauseSound', function(tag:String):Void objects.sounds.get(tag)?.pause());
    add('resumeSound', function(tag:String):Void objects.sounds.get(tag)?.resume());
    add('playMusic', function(sound:String, ?volume:Float = 1, ?loop:Bool = false):Void
    {
      try
      {
        FunkinSound.playMusic(sound, {startingVolume: volume == null ? 1.0 : volume, loop: loop == true});
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: playMusic("$sound") failed: $e');
      }
    });
  }

  /* ===================== Psych events ===================== */
  /**
   * Psych's `triggerEvent`, mapped onto V-Slice's song events.
   *
   * Psych has a small event system of its own: a script calls `triggerEvent('Camera Follow Pos',
   * x, y)` and the engine reacts. V-Slice models the same behaviours as *song* events
   * (`FocusCamera`, `ZoomCamera`, `PlayAnimation`, `ScrollSpeed`, ...), so the Psych names are
   * translated onto those instead of being reimplemented, and a modchart gets exactly the
   * behaviour the base game has.
   *
   * The camera is the case that matters: nearly every Psych stage script carries `Camera Follow
   * Pos` boilerplate in `onUpdate`, and while `triggerEvent` did nothing the camera stayed on its
   * default target, which makes the whole stage look shifted.
   *
   * Every call is also forwarded to each script's `onEvent`, as Psych does, because stage scripts
   * also use the mechanism as a message channel for custom names (`zeta`, `Flash`, ...) which only
   * ever reach Lua.
   *
   * @param name The Psych event name.
   * @param value1 The first value, as the string Lua passes.
   * @param value2 The second value.
   * @return Whether the engine recognised the name.
   */
  function triggerPsychEvent(name:String, value1:Null<String>, value2:Null<String>):Bool
  {
    if (name == null) return false;

    // Lua omits an argument rather than passing an empty string, and Psych treats the two the
    // same, so normalise once here and keep the rest of the chain non-null.
    var first:String = value1 == null ? '' : value1;
    var second:String = value2 == null ? '' : value2;

    var handled:Bool = false;
    var translated:Null<SongEventData> = translatePsychEvent(name, first, second);

    if (translated != null)
    {
      try
      {
        SongEventRegistry.handleEvent(translated);
        handled = true;
      }
      catch (e:Dynamic)
      {
        logToConsole('WARNING: triggerEvent("$name", "$first", "$second") failed: $e');
      }
    }

    PsychLuaManager.onEvent(name, first, second, Conductor.instance.songPosition);

    return handled;
  }

  /**
   * Translate a Psych event name into the equivalent V-Slice song event.
   *
   * The mapping itself lives in {@link PsychEventBridge}, because a Psych *chart* carries the same
   * event names and has to be handled while the song plays (see
   * `PlayState.processSongEvents()`); this method only supplies the script-aware property writer.
   *
   * @return The event to run, or `null` when V-Slice has no equivalent - the Lua side still sees
   *         those through `onEvent`.
   */
  function translatePsychEvent(name:String, value1:String, value2:String):Null<SongEventData>
  {
    var playState:Null<PlayState> = host?.playState();
    if (playState == null) return null;

    // `setProperty` gained an optional `allowMaps` argument; wrap it so the bridge still sees
    // the two-argument callback shape it was written against.
    return PsychEventBridge.translate(playState, name, value1, value2, Conductor.instance.songPosition,
      function(path:String, value:Dynamic):Bool return setProperty(path, value));
  }

  /* ===================== shaders ===================== */
  /**
   * Register the runtime shader API.
   *
   * Psych mods ship shaders as plain `<name>.frag` / `<name>.vert` files in the mod's `shaders/`
   * folder, and their scripts call `initLuaShader(name)` and then `setSpriteShader(obj, name)`.
   * See {@link funkin.modding.psych.PsychShader} for where the files are looked up.
   *
   * Everything here is registered even when the platform cannot run runtime shaders, and simply
   * reports failure: a Lua call to a name which does not exist raises, and would abort the rest of
   * the callback it happened in.
   */
  function registerShaders(s:State):Void
  {
    add('initLuaShader', function(name:String):Bool
    {
      if (!PsychShader.load(name))
      {
        logToConsole('WARNING: initLuaShader("$name") - no shaders/$name.frag or .vert found.');
        return false;
      }

      return true;
    });

    add('setSpriteShader', function(obj:String, shader:String):Bool
    {
      var target:Null<FlxSprite> = resolveSprite(obj);
      if (target == null)
      {
        var known:Array<String> = [for (k in objects.sprites.keys()) k];
        PsychLuaManager.fileLog('[probe] setSpriteShader("$obj") not found; objects=${known.join(',')} script=${script.fileName}');
        logToConsole('WARNING: setSpriteShader("$obj", "$shader") - object not found.');
        return false;
      }

      // Mods (hud.lua's note-shader loop) call this every time a tween moves, guarded by a
      // `getProperty(note..'.shader')` check. If the guard misses - or the tween keeps changing -
      // re-creating a `FlxRuntimeShader` per sprite per call multiplies into hundreds of shader
      // compilations inside one frame (the 4.2s `hud.lua.onUpdatePost` spike). Skip when the same
      // name is already attached to this sprite; a different name still rebuilds, and the cached
      // instance stays per-sprite so `setShaderFloat` keeps Psych's per-sprite uniforms.
      final attached:Null<String> = attachedShaderNames.get(target);
      if (attached != null && attached == shader && Std.isOfType(target.shader, FlxRuntimeShader)) return true;

      var shaderObject:Null<FlxShader> = PsychShader.create(shader);
      if (shaderObject == null)
      {
        logToConsole('WARNING: setSpriteShader("$obj", "$shader") - shader not found.');
        return false;
      }

      target.shader = shaderObject;
      attachedShaderNames.set(target, shader);
      return true;
    });

    add('removeSpriteShader', function(obj:String):Bool
    {
      var target:Null<FlxSprite> = resolveSprite(obj);
      if (target == null) return false;

      clearSpriteShader(target);
      return true;
    });

    add('getShaderFloat', function(obj:String, prop:String):Null<Float>
    {
      var shader:Null<FlxRuntimeShader> = getRuntimeShader(obj);
      return shader == null ? null : shader.getFloat(prop);
    });
    add('getShaderInt', function(obj:String, prop:String):Null<Int>
    {
      var shader:Null<FlxRuntimeShader> = getRuntimeShader(obj);
      return shader == null ? null : shader.getInt(prop);
    });
    add('getShaderBool', function(obj:String, prop:String):Null<Bool>
    {
      var shader:Null<FlxRuntimeShader> = getRuntimeShader(obj);
      return shader == null ? null : shader.getBool(prop);
    });
    add('getShaderFloatArray', function(obj:String, prop:String):Null<Array<Float>>
    {
      var shader:Null<FlxRuntimeShader> = getRuntimeShader(obj);
      return shader == null ? null : shader.getFloatArray(prop);
    });
    add('getShaderIntArray', function(obj:String, prop:String):Null<Array<Int>>
    {
      var shader:Null<FlxRuntimeShader> = getRuntimeShader(obj);
      return shader == null ? null : shader.getIntArray(prop);
    });
    add('getShaderBoolArray', function(obj:String, prop:String):Null<Array<Bool>>
    {
      var shader:Null<FlxRuntimeShader> = getRuntimeShader(obj);
      return shader == null ? null : shader.getBoolArray(prop);
    });

    add('setShaderFloat', function(obj:String, prop:String, value:Float):Bool
    {
      var shader:Null<FlxRuntimeShader> = getRuntimeShader(obj);
      if (shader == null) return false;

      shader.setFloat(prop, value);
      return true;
    });
    add('setShaderInt', function(obj:String, prop:String, value:Int):Bool
    {
      var shader:Null<FlxRuntimeShader> = getRuntimeShader(obj);
      if (shader == null) return false;

      shader.setInt(prop, value);
      return true;
    });
    add('setShaderBool', function(obj:String, prop:String, value:Bool):Bool
    {
      var shader:Null<FlxRuntimeShader> = getRuntimeShader(obj);
      if (shader == null) return false;

      shader.setBool(prop, value);
      return true;
    });
    add('setShaderFloatArray', function(obj:String, prop:String, values:Array<Float>):Bool
    {
      var shader:Null<FlxRuntimeShader> = getRuntimeShader(obj);
      if (shader == null || values == null) return false;

      shader.setFloatArray(prop, values);
      return true;
    });
    add('setShaderIntArray', function(obj:String, prop:String, values:Array<Int>):Bool
    {
      var shader:Null<FlxRuntimeShader> = getRuntimeShader(obj);
      if (shader == null || values == null) return false;

      shader.setIntArray(prop, values);
      return true;
    });
    add('setShaderBoolArray', function(obj:String, prop:String, values:Array<Bool>):Bool
    {
      var shader:Null<FlxRuntimeShader> = getRuntimeShader(obj);
      if (shader == null || values == null) return false;

      shader.setBoolArray(prop, values);
      return true;
    });
    add('setShaderSampler2D', function(obj:String, prop:String, bitmapDataPath:String):Bool
    {
      var shader:Null<FlxRuntimeShader> = getRuntimeShader(obj);
      if (shader == null) return false;

      var graphic:Null<FlxGraphic> = resolveGraphic(bitmapDataPath);
      if (graphic == null || graphic.bitmap == null) return false;

      shader.setBitmapData(prop, graphic.bitmap);
      return true;
    });
  }

  /**
   * Resolve the object a shader call names: a sprite this script created, a character, or one of
   * the cameras.
   *
   * Psych also accepts dotted paths (`icon.scale`) there, but only ever to reach a sprite, and our
   * `resolve()` already covers every name a script can hold a sprite under.
   */
  function resolveSprite(obj:String):Null<FlxSprite>
  {
    if (obj == null || obj.length == 0) return null;

    var resolved:Dynamic = resolve(obj);
    // `boyfriendGroup` / `dadGroup` resolve to the Psych group stand-in rather than a sprite. It
    // forwards `zIndex` to the character it holds, which is what stage scripts reach for
    // (`setObjectOrder('dr1F', getObjectOrder('boyfriendGroup') + 1)`).
    if (Std.isOfType(resolved, PsychCharacterAnchor)) return (cast resolved : PsychCharacterAnchor).character;
    return Std.isOfType(resolved, FlxSprite) ? cast resolved : null;
  }

  /**
   * Detach a runtime shader from a sprite, putting it back to the engine's default rendering.
   *
   * `FlxSprite.shader` is declared as non-nullable even though the renderer treats `null` as
   * "no shader" and every sprite starts out that way (`FlxSprite.drawComplex` only applies a
   * shader when the field holds one). The null safety checker has to be switched off for the one
   * assignment which restores that state.
   */
  @:nullSafety(Off)
  static function clearSpriteShader(target:FlxSprite):Void
  {
    target.shader = null;
    attachedShaderNames.remove(target);
  }

  /**
   * Shader name currently attached per sprite (`setSpriteShader`'s cache key), so re-attaching the
   * same shader to the same sprite skips the expensive `FlxRuntimeShader` construction. Kept per
   * sprite - not global - because Psych's `setShaderFloat` uniforms are per-sprite instances.
   */
  static final attachedShaderNames:haxe.ds.ObjectMap<FlxSprite, String> = new haxe.ds.ObjectMap<FlxSprite, String>();

  /**
   * The runtime shader currently attached to the named object, or `null` when it has none.
   */
  function getRuntimeShader(obj:String):Null<FlxRuntimeShader>
  {
    var target:Null<FlxSprite> = resolveSprite(obj);
    if (target == null) return null;

    return Std.isOfType(target.shader, FlxRuntimeShader) ? cast target.shader : null;
  }

  /**
   * Load the bitmap `setShaderSampler2D` names, which is a path under `images/` without extension.
   */
  function resolveGraphic(name:String):Null<FlxGraphic>
  {
    var path:Null<String> = resolveImagePath(name);
    if (path == null) return null;

    try
    {
      return FlxG.bitmap.add(Paths.image(path));
    }
    catch (e:Dynamic)
    {
      logToConsole('WARNING: Could not load image "$name" for setShaderSampler2D: $e');
      return null;
    }
  }

  /* ===================== helpers ===================== */
  function characterAxis(type:String, axis:String):Float
  {
    var target:Dynamic = resolve(type);
    if (target == null) return 0.0;

    var value:Dynamic = readField(target, axis);
    return value == null ? 0.0 : toFloat(value);
  }

  function setCharacterAxis(type:String, axis:String, value:Float):Void
  {
    var target:Dynamic = resolve(type);
    if (target == null) return;

    writeField(target, axis, value);
  }

  /**
   * Per-mod mod settings changed at runtime through `setModSetting`, keyed by mod folder.
   *
   * This mirrors the role of Psych's `FlxG.save.data.modSettings` - the map `getModSetting`
   * consults before falling back to a mod's `data/settings.json` defaults. The values only live
   * for the session: this build has no mod settings menu and carries no Psych save data, so
   * nothing here reaches the disk. Defaults are re-read from `settings.json` every session, which
   * is exactly how a mod with untouched settings behaves in Psych.
   */
  static final modSettingsSaved:StringMap<StringMap<Dynamic>> = new StringMap<StringMap<Dynamic>>();

  /**
   * Parsed `data/settings.json` defaults per mod, and which mods were found to have no (or a
   * broken) settings file.
   *
   * Without the cache, `getModSetting` re-read and re-parsed the file on every call - and mods
   * like this one read `consoleBorders` from their per-frame `onUpdatePost`, which would have
   * meant sixty disk reads and JSON parses a second. Missing files are cached too, so a mod
   * without settings reports the problem once instead of every frame.
   */
  static final modSettingsDefaults:StringMap<StringMap<Dynamic>> = new StringMap<StringMap<Dynamic>>();

  static final modSettingsNoFile:StringMap<Bool> = new StringMap<Bool>();

  /**
   * The defaults a mod declares in its `data/settings.json`, keyed by each entry's `save` tag.
   *
   * The parsing follows Psych's `LuaUtils.getModSetting`: plain settings take their `value`
   * (which may legitimately be `false`), keybind entries build a keyboard/gamepad pair, and the
   * result is `null` when the file is missing or malformed so the caller can report it.
   */
  function loadModSettingsDefaults(modName:String):Null<StringMap<Dynamic>>
  {
    #if sys
    if (modSettingsNoFile.exists(modName)) return null;

    var cached:Null<StringMap<Dynamic>> = modSettingsDefaults.get(modName);
    if (cached != null) return cached;

    var path:Null<String> = PsychMods.mods('$modName/data/settings.json');
    if (path == null || !sys.FileSystem.exists(path))
    {
      modSettingsNoFile.set(modName, true);
      return null;
    }

    var result:StringMap<Dynamic> = new StringMap<Dynamic>();
    try
    {
      var entries:Dynamic = funkin.modding.PsychJson.parse(sys.io.File.getContent(path));
      var list:Array<Dynamic> = cast entries;
      if (list == null)
      {
        modSettingsNoFile.set(modName, true);
        return null;
      }

      for (entry in list)
      {
        if (entry == null) continue;

        var tag:Dynamic = Reflect.field(entry, 'save');
        if (tag == null) continue;
        var key:String = Std.string(tag);
        if (result.exists(key)) continue;

        var type:Dynamic = Reflect.field(entry, 'type');
        var typeName:String = type == null ? '' : Std.string(type);
        if (typeName != 'keybind' && typeName != 'key')
        {
          var value:Dynamic = Reflect.field(entry, 'value');
          if (value != null) result.set(key, value);
        }
        else
        {
          var keyboard:Dynamic = Reflect.field(entry, 'keyboard');
          var gamepad:Dynamic = Reflect.field(entry, 'gamepad');
          result.set(key, {
            keyboard: keyboard == null ? 'NONE' : keyboard,
            gamepad: gamepad == null ? 'NONE' : gamepad
          });
        }
      }
    }
    catch (e:Dynamic)
    {
      logToConsole('ERROR: getModSetting: could not parse settings.json of mod "$modName": $e');
      modSettingsNoFile.set(modName, true);
      return null;
    }
    modSettingsDefaults.set(modName, result);
    return result;
    #else
    return null;
    #end
  }

  /**
   * Psych sprite names are relative to `images/`, and may omit the extension.
   *
   * Scripts in the wild are inconsistent: some pass `'foo'`, others `'images/foo.png'`, Windows
   * paths with backslashes, or a leading `./`. V-Slice's `Paths.image` always appends `.png`, so a
   * name that already carries an extension would otherwise resolve to `foo.png.png` and silently
   * fail to load - the "some Lua textures don't load" report.
   */
  public static function resolveImagePath(image:String):Null<String>
  {
    if (image == null || image.length == 0) return null;

    var path:String = image;
    path = path.split('\\').join('/');
    while (path.startsWith('./'))
    {
      path = path.substr(2);
    }
    if (path.startsWith('images/')) path = path.substr('images/'.length);

    var lower:String = path.toLowerCase();
    for (extension in ['.png', '.jpg', '.jpeg', '.gif', '.webp'])
    {
      if (lower.endsWith(extension))
      {
        path = path.substr(0, path.length - extension.length);
        break;
      }
    }

    if (path.length == 0) return null;

    // Psych looks images up through `FileSystem.exists`, which is case-insensitive on Windows, so
    // mods ship references like `Sus/cargo/recuerdos_insanos` against `sus/cargo/...`. Rewrite the
    // reference to the case that actually exists in the mods (cached; misses keep the original).
    var corrected:Null<String> = funkin.modding.psych.PsychMods.correctCase('images/$path');
    if (corrected != null && corrected.startsWith('images/')) path = corrected.substr('images/'.length);

    return path;
  }

  /**
   * Put frames (or a plain bitmap) on a sprite made through `makeAnimatedLuaSprite`.
   *
   * Mirrors Psych's `LuaUtils.loadFrames` + `Paths.getAtlas`: a `spriteType` forces one format;
   * otherwise the sidecar metadata which actually ships beside the PNG wins (Sparrow XML,
   * TexturePacker JSON, Packer TXT), and a sheet with no metadata is loaded as a plain graphic the
   * way Psych's last-resort path does.
   */
  function loadAnimFrames(sprite:FlxSprite, tag:String, path:String, spriteType:Null<String>):Void
  {
    var imagePath:String = Paths.image(path);
    if (!Assets.exists(imagePath, openfl.utils.AssetType.IMAGE))
    {
      logToConsole('WARNING: makeAnimatedLuaSprite("$tag") image "$path" not found under images/.');
      return;
    }

    var xmlPath:String = Paths.file('images/$path.xml');
    var jsonPath:String = Paths.file('images/$path.json');
    var txtPath:String = Paths.file('images/$path.txt');

    var kind:String = (spriteType == null ? 'auto' : Std.string(spriteType)).toLowerCase().split(' ').join('');

    try
    {
      switch (kind)
      {
        case 'sparrow', 'sparrowatlas', 'sparrowv2':
          sprite.frames = Paths.getSparrowAtlas(path);
        case 'packer', 'packeratlas', 'pac':
          sprite.frames = Paths.getPackerAtlas(path);
        case 'aseprite', 'ase', 'json', 'jsoni8', 'texture', 'textureatlas', 'tex':
          sprite.frames = flixel.graphics.frames.FlxAtlasFrames.fromTexturePackerJson(imagePath, Assets.getText(jsonPath));
        default:
          if (Assets.exists(xmlPath, openfl.utils.AssetType.TEXT)) sprite.frames = Paths.getSparrowAtlas(path);
          else if (Assets.exists(jsonPath,
            openfl.utils.AssetType.TEXT)) sprite.frames = flixel.graphics.frames.FlxAtlasFrames.fromTexturePackerJson(imagePath, Assets.getText(jsonPath));
          else if (Assets.exists(txtPath, openfl.utils.AssetType.TEXT)) sprite.frames = Paths.getPackerAtlas(path);
          else
            sprite.loadGraphic(imagePath);
      }
    }
    catch (e:Dynamic)
    {
      logToConsole('WARNING: makeAnimatedLuaSprite("$tag") could not parse atlas "$path" ($e); loading it as a plain image.');
      try
      {
        sprite.loadGraphic(imagePath);
      }
      catch (e2:Dynamic)
      {
      }
    }
  }

  static function toFloat(value:Dynamic):Float
  {
    if (value == null) return 0.0;
    var parsed:Null<Float> = Std.parseFloat(Std.string(value));
    return (parsed == null || Math.isNaN(parsed)) ? 0.0 : parsed;
  }

  /**
   * Read a boolean from a Lua value. `setProperty('strumsBlocked', {b, b, b, b})` arrives as an
   * Array (llua converts number-keyed tables); a bare boolean passes straight through.
   */
  static function toBool(value:Dynamic):Bool
  {
    if (value == null) return false;
    if (Std.isOfType(value, Bool)) return cast value;
    if (Std.isOfType(value, Array))
    {
      var arr:Array<Dynamic> = cast value;
      return arr.length > 0 && toBool(arr[0]);
    }
    return value == true;
  }

  /**
   * Psych's `getRandomInt(min, max, exclude)` takes the exclusions as a comma-separated string.
   * An empty string means "exclude nothing" - passing `[]` to FlxRandom is the same thing.
   */
  static function parseExcludedInts(exclude:Null<String>):Array<Int>
  {
    var result:Array<Int> = [];
    if (exclude == null || exclude.length == 0) return result;
    for (part in exclude.split(','))
    {
      final value:Null<Int> = Std.parseInt(StringTools.trim(part));
      if (value != null) result.push(value);
    }
    return result;
  }

  static function parseExcludedFloats(exclude:Null<String>):Array<Float>
  {
    var result:Array<Float> = [];
    if (exclude == null || exclude.length == 0) return result;
    for (part in exclude.split(','))
    {
      final value:Null<Float> = Std.parseFloat(StringTools.trim(part));
      if (value != null && Math.isFinite(value)) result.push(value);
    }
    return result;
  }

  /**
   * Psych writes colours as `#RRGGBB`, `RRGGBB` or a name such as `WHITE`.
   */
  public static function parseColor(value:String):Int
  {
    if (value == null || value.length == 0) return 0xFFFFFFFF;

    var text:String = StringTools.trim(value);
    if (!text.startsWith('#')) text = '#$text';

    var parsed:Null<Int> = flixel.util.FlxColor.fromString(text);
    return parsed == null ? 0xFFFFFFFF : parsed;
  }

  /**
   * Psych ease names are close to Flixel's, but capitalised differently.
   */
  static function parseEase(name:Null<String>):Float->Float
  {
    if (name == null) return FlxEase.linear;

    return switch (name.toLowerCase())
    {
      case 'sinein': FlxEase.sineIn;
      case 'sineout': FlxEase.sineOut;
      case 'sineinout': FlxEase.sineInOut;
      case 'quadin': FlxEase.quadIn;
      case 'quadout': FlxEase.quadOut;
      case 'quadinout': FlxEase.quadInOut;
      case 'cubein': FlxEase.cubeIn;
      case 'cubeout': FlxEase.cubeOut;
      case 'cubeinout': FlxEase.cubeInOut;
      case 'expoin': FlxEase.expoIn;
      case 'expoout': FlxEase.expoOut;
      case 'expoinout': FlxEase.expoInOut;
      case 'circin': FlxEase.circIn;
      case 'circout': FlxEase.circOut;
      case 'circinout': FlxEase.circInOut;
      case 'elasticin': FlxEase.elasticIn;
      case 'elasticout': FlxEase.elasticOut;
      case 'backin': FlxEase.backIn;
      case 'backout': FlxEase.backOut;
      case 'bouncein': FlxEase.bounceIn;
      case 'bounceout': FlxEase.bounceOut;
      default: FlxEase.linear;
    }
  }
}

/**
 * One `getPropertyFromClass` / `setPropertyFromClass` attempt against the Psych class aliases.
 *
 * `handled = true` when the call was served (or intentionally dropped), with the value for reads.
 */
typedef PsychClassAccess =
{
  var handled:Bool;
  var value:Dynamic;
}

/**
 * Text-backed stand-in for source-p's `objects.Alphabet` (a `FlxSpriteGroup` of per-letter art).
 *
 * V-Slice ships neither the `objects` package nor Psych's alphabet atlas, so `Type.resolveClass`
 * cannot answer `createInstance('...', 'objects.Alphabet', ...)`. Extending `FlxText` keeps the
 * whole name surface scripts actually use real (`x` / `y` / `alpha` / `color` / `scale` / `text`),
 * and stays a `FlxSprite` so `addInstance` routes it through the normal sprite add path.
 *
 * The default flixel pixel font is monospaced on purpose: mods line up ASCII warning screens with
 * leading spaces (`[[ ... ]]`), which a proportional CJK font would visibly scatter.
 */
class PsychAlphabet extends FlxText
{
  public function new(x:Float = 0, y:Float = 0, text:String = '', bold:Bool = true)
  {
    super(x, y, 0, text == null ? '' : text, bold ? 26 : 20);
    // `FlxText` already owns a `bold` setter - just forward Psych's fourth argument to it.
    this.bold = bold;
  }

  /** source-p's `Alphabet.setScale(x, ?y)`; `scaleObject` already writes `scale` directly. */
  public function setScale(newX:Float, ?newY:Null<Float>):Void
  {
    scale.set(newX, newY ?? newX);
  }

  /** source-p's `Alphabet.setAlignmentFromString('center')`. */
  public function setAlignmentFromString(align:String):Void
  {
    alignment = switch (align == null ? '' : align.toLowerCase().trim())
    {
      case 'right': FlxTextAlign.RIGHT;
      case 'center' | 'centered': FlxTextAlign.CENTER;
      default: FlxTextAlign.LEFT;
    };
  }
}
