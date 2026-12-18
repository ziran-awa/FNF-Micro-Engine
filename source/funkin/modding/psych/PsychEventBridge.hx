package funkin.modding.psych;

import flixel.FlxG;
import funkin.Paths;
import funkin.audio.FunkinSound;
import funkin.data.character.CharacterData.CharacterDataParser;
import funkin.data.event.SongEventRegistry;
import funkin.data.song.SongData.SongEventData;
import funkin.data.song.SongData.SongEventDataRaw;
import funkin.play.PlayState;
import funkin.play.character.BaseCharacter;
import funkin.play.character.BaseCharacter.CharacterType;
import haxe.Timer;

/**
 * Runs the song events a Psych Engine chart carries.
 *
 * Psych stores events as `[[strumTime, [[name, value1, value2], ...]], ...]` and fires them while
 * the song plays. `FNFLegacyImporter` now keeps that list (it used to be dropped), so this class
 * is what gives the events meaning:
 *
 * 1. Events whose name is one of Psych's **built-ins** (`Camera Follow Pos`, `Zoom Camera`,
 *    `Set Cam Zoom`, `Add Camera Zoom`, `Play Animation`, `Change Scroll Speed`, `Set Property`,
 *    `Play Sound`, ...) are translated onto the V-Slice song event which does the same thing and
 *    executed immediately - exactly like the Lua `triggerEvent` path in {@link
 *    funkin.modding.psych.PsychLuaApi}. This is the part that makes a Psych stage look right: its
 *    camera moves come from `Camera Follow Pos`, so without it the camera stays where V-Slice left
 *    it and the background reads as offset.
 * 2. Every other name is a **mod custom event**. Psych's own behaviour for those lives in a script
 *    the mod ships as `custom_events/<name>.lua`, so the name only has to reach Lua's `onEvent`.
 *    {@link funkin.modding.psych.PsychLuaManager} starts that script (Psych's `eventPushed`) and
 *    {@link funkin.play.PlayState} forwards the event.
 *
 * Events are claimed here rather than handed to `SongEventRegistry`, which would log "No event
 * handler for event with kind" for each of the hundreds of custom events a modchart fires.
 *
 * @see source-p/states/PlayState.hx for Psych's `triggerEvent`.
 */
@:nullSafety
class PsychEventBridge
{
  /**
   * The Psych event names which have a V-Slice equivalent, lower-cased for lookup.
   *
   * A name in this list is *not* automatically a success: `Set Property` and friends have no
   * V-Slice event and are performed directly, so they translate to `null` while still being
   * handled.
   */
  static final BUILTIN_EVENTS:Array<String> = [
    'camera follow pos', 'camerafollowpos', 'focus camera', 'focuscamera', 'zoom camera', 'zoomcamera',
    'set cam zoom', 'set camera zoom', 'setcamzoom', 'add camera zoom', 'addcamerazoom',
    'play animation', 'alt idle animation', 'hey!', 'change character', 'change scroll speed',
    'set cam speed', 'change camera bop', 'set property', 'play sound', 'hide hud', 'screen shake', 'health drain'
  ];

  /**
   * Whether the name is one of the events Psych implements itself, rather than a mod custom one.
   */
  public static function isBuiltin(name:Null<String>):Bool
  {
    if (name == null) return false;
    return BUILTIN_EVENTS.contains(StringTools.trim(name).toLowerCase());
  }

  /**
   * Take over one song event, if it is a Psych event rather than a V-Slice one.
   *
   * @param playState The running song.
   * @param event The event which just came due.
   * @return `true` when this class dealt with the event, so the caller skips `SongEventRegistry`.
   */
  public static function dispatch(playState:Null<PlayState>, event:Null<SongEventData>):Bool
  {
    if (playState == null || event == null) return false;

    var kind:String = event.eventKind == null ? '' : StringTools.trim(event.eventKind);
    if (kind.length == 0) return false;

    // A kind V-Slice registers a handler for is V-Slice's own business.
    if (SongEventRegistry.getEvent(kind) != null) return false;

    var value1:String = readValue(event, 'value1');
    var value2:String = readValue(event, 'value2');

    var translated:Null<SongEventData> = translate(playState, kind, value1, value2, event.time);
    if (translated != null)
    {
      try
      {
        SongEventRegistry.handleEvent(translated);
      }
      catch (e:Dynamic)
      {
        trace(' WARNING '.warning() + '[PsychEventBridge] Event "$kind" failed: $e');
      }
    }

    // Must be set: `SongEventRegistry.queryEvents()` walks the list once and returns every event
    // which is not activated yet, so an event left un-activated would fire on every frame.
    event.activated = true;

    return true;
  }

  /**
   * Translate a Psych event into the V-Slice song event which behaves the same way.
   *
   * The events without a V-Slice equivalent are applied immediately here and return `null`; they
   * still count as handled, which is why the caller asks {@link isBuiltin} rather than testing the
   * return value alone.
   *
   * @param playState The running song.
   * @param name The Psych event name.
   * @param value1 The first value, as a string.
   * @param value2 The second value.
   * @param time When the event fires, in milliseconds.
   * @param setProperty The property writer to use for the `Set Property` event; Lua passes its
   *        script-aware one, song events use the plain resolver below.
   * @return The event to run, or `null` when nothing has to be dispatched.
   */
  public static function translate(playState:PlayState, name:String, value1:String, value2:String, time:Float,
      ?setProperty:String->Dynamic->Bool):Null<SongEventData>
  {
    var value:Null<Float> = parseOptionalFloat(value1);
    var second:Null<Float> = parseOptionalFloat(value2);

    switch (StringTools.trim(name))
    {
      case 'Camera Follow Pos', 'CameraFollowPos':
        // Psych 的事件实现（`source-p` `PlayState.hx:2131`）是两件事：
        //
        // ```haxe
        // isCameraOnForcedPos = false;
        // if (flValue1 != null || flValue2 != null) {
        //     isCameraOnForcedPos = true;      // 从此不再按分节重瞄
        //     camFollow.x = flValue1; camFollow.y = flValue2;
        // }
        // ```
        //
        // 少了这个开关，`camera.lua` 这类「每帧把镜头推到角色中点」的脚本会被谱面的分节事件
        // 每节拽回去一次（画面在脚本构图和分节构图之间来回跳）；反过来，脚本关掉它时我们又
        // 不知道该把镜头交还给谁，于是一旦被钉住就再也回不来。两种都是「相机没对准角色」。
        if (value == null && second == null)
        {
          // 空参数 = 交还给「当前这一节该看的人」。
          playState.psychCameraForcedPos = false;
          var target:Int = playState.psychGfSection() ? 2 : (playState.psychMustHitSection() ? 0 : 1);
          return makeEvent(time, 'FocusCamera', {char: target, x: 0.0, y: 0.0});
        }

        // `char: -1` is FocusCamera's absolute-position mode, which is the same behaviour.
        playState.psychCameraForcedPos = true;
        return makeEvent(time, 'FocusCamera', {char: -1, x: value ?? 0.0, y: second ?? 0.0});

      case 'Focus Camera', 'FocusCamera':
        // Psych 0.7's take on the same event: value1 picks the character (0/`bf`, 1/`dad`,
        // 2/`gf`), value2 is an optional offset strength the modchart rarely uses. V-Slice's
        // FocusCamera event carries the same meaning, so translate onto it.
        // (`FocusCamera` without the space is how 0.6.3-era charts write the event.)
        var target:Null<Int> = null;
        var name:String = StringTools.trim(value1 == null ? '' : value1).toLowerCase();
        if (name == 'bf' || name == 'boyfriend' || name == 'player') target = 0;
        else if (name == 'dad' || name == 'opponent') target = 1;
        else if (name == 'gf' || name == 'girlfriend') target = 2;
        else if (value != null) target = Std.int(value);

        if (target == null) return null;
        return makeEvent(time, 'FocusCamera', {char: target, x: second ?? 0.0, y: 0.0});

      case 'Zoom Camera', 'ZoomCamera':
        if (value == null) return null;
        return makeEvent(time, 'ZoomCamera', {zoom: value});

      case 'Set Cam Zoom', 'Set Camera Zoom':
        if (value == null) return null;
        playState.psychDefaultZoom = value;
        // Eased, not snapped: Psych leaves the per-frame lerp to move the camera into the new
        // `defaultCamZoom`, which is why its zoom glides instead of jumping.
        playState.resetCameraZoom(false);
        return null;

      case 'Add Camera Zoom', 'AddCameraZoom':
        // Psych 的实现是 `FlxG.camera.zoom += value`（source-p `PlayState.hx:2105`），而它的
        // update 每帧把 zoom 拉回 `defaultCamZoom`（`:1758`）—— 所以这是**临时**一提，不是
        // 改基准取景。我们旧版写成改 `currentCameraZoom`（基准值），一个谱面里 146 个这种事件
        // 会把镜头永久推到 3 倍以上，玩家看到的就是「镜头放大后回不到原样」。
        playState.psychAddCameraZoom(value ?? 0.015, second ?? 0.03);
        return null;

      case 'Hide Hud':
        // value1: '1'/'true' hides, anything else shows again. Mods alternate it across sections.
        var hide:Bool = parseOptionalBool(value1) ?? true;
        if (playState.camHUD != null) playState.camHUD.visible = !hide;
        return null;

      case 'Screen Shake':
        // value1 = duration in seconds, value2 = intensity (Psych's cameraShake scale).
        if (value != null && FlxG.camera != null) FlxG.camera.shake(value, (second ?? 0.015) * 0.015);
        return null;

      case 'Health Drain':
        // Psych drains health over `value1` seconds by `value2` (percent of max). It needs a
        // timer loop; until one is wired, skip silently rather than guessing the drain curve.
        return null;

      case 'Play Animation':
        // Psych passes the animation first and the character second, and defaults to the opponent.
        var animation:String = value1 != null && value1.length > 0 ? value1 : 'idle';
        return makeEvent(time, 'PlayAnimation', {target: animationTarget(value2, second), anim: animation, force: true});

      case 'Alt Idle Animation':
        setAltIdleAnimation(playState, animationTarget(value1, value), value2);
        return null;

      case 'Hey!':
        // Psych answers on Girlfriend's side and on Boyfriend's side separately, so `bf` asks for
        // Boyfriend's `hey` alone, `gf` for Girlfriend's `cheer` alone, and the opponent (or no
        // value at all) for both. The second value is how long the pose is held, and V-Slice's
        // event has nowhere to put it, so it is dropped.
        var answering:Int = heyTarget(value1, value);
        if (answering != 0)
        {
          var cheer:Null<String> = cheerOwner(playState);
          if (cheer != null) playNow(makeEvent(time, 'PlayAnimation', {target: cheer, anim: 'cheer', force: true}));
        }
        if (answering == 1) return null;
        return makeEvent(time, 'PlayAnimation', {target: 'bf', anim: 'hey', force: true});

      case 'Change Character':
        changeCharacter(playState, value1, value2);
        return null;

      case 'Change Scroll Speed':
        if (value == null) return null;
        return makeEvent(time, 'ScrollSpeed', {speed: value});

      case 'Set Cam Speed':
        // How fast the camera pans toward its follow target (`FlxG.camera.followLerp`). The mod
        // uses 0.05 for a slow glide and 99 for an instant snap; flixel clamps the lerp itself.
        if (value == null) return null;
        FlxG.camera.followLerp = value;
        return null;

      case 'Change Camera Bop':
        // Additive zoom per beat: value1 for the game camera, value2 for the HUD camera.
        // V-Slice keeps the game side as a multiplier, so convert (0.01 -> 1.01x).
        if (value != null) playState.cameraBopIntensity = 1.0 + value;
        if (second != null) playState.hudCameraZoomIntensity = second;
        return null;

      case 'Set Property':
        var literal:Null<Bool> = parseOptionalBool(value2);
        var assigned:Dynamic = second != null ? second : (literal != null ? literal : value2);
        if (setProperty != null) setProperty(value1, assigned);
        else
          applyProperty(playState, value1, assigned);
        return null;

      case 'Play Sound':
        try
        {
          FunkinSound.playOnce(Paths.sound(value1), second ?? 1.0);
        }
        catch (e:Dynamic)
        {
          trace(' WARNING '.warning() + '[PsychEventBridge] Play Sound "$value1" failed: $e');
        }
        return null;

      default:
        return null;
    }
  }

  /**
   * Psych's `Change Character`: put a different character in one of the three slots.
   *
   * Psych prepares the sprite while the chart is loading and keeps the outgoing one in a map, so
   * the actor appears to change without a hitch; V-Slice builds a character per request, which is
   * why {@link precacheCharacters} runs at chart load. Where the character ends up is the same
   * sum in both engines - the stage's position for the slot plus the character's own `position`
   * from its JSON - so a form change lands where the mod author drew that form.
   *
   * Every `Change Character` in a Psych modchart is a transformation like that: `Akage
   * Reimagined` fires a hundred of them to swap Teto between her forms.
   *
   * @param playState The running song.
   * @param value1 Which slot. Psych numbers these differently from `Play Animation` and
   *        `Alt Idle Animation` - `1` is the opponent and `2` is Girlfriend here - so the two
   *        mappings stay separate.
   * @param value2 The character to swap in.
   */
  static function changeCharacter(playState:PlayState, value1:String, value2:String):Void
  {
    var stage = playState.currentStage;
    if (stage == null) return;

    var replacement:String = StringTools.trim(value2 == null ? '' : value2);
    if (replacement.length == 0) return;
    replacement = PsychModHandler.resolvePsychCharacterId(PsychMods.currentMod(), replacement);

    var slot:CharacterType = switch (StringTools.trim(value1 == null ? '' : value1).toLowerCase())
    {
      case 'dad', 'opponent', '1': DAD;
      case 'gf', 'girlfriend', '2': GF;
      default: BF;
    };

    var outgoing:Null<BaseCharacter> = switch (slot)
    {
      case DAD: stage.getDad();
      case GF: stage.getGirlfriend();
      default: stage.getBoyfriend();
    };

    // Psych skips the swap when the slot already holds that character, and its Girlfriend branch
    // does nothing at all when the stage has no Girlfriend to begin with.
    if (outgoing == null || outgoing.characterId == replacement) return;

    // Reading a character atlas is a synchronous file read; time it so a mid-song lazy load can
    // be told apart from a precached swap in the log.
    var swapFetchStart:Float = Timer.stamp();
    var incoming:Null<BaseCharacter> = CharacterDataParser.fetchCharacter(replacement);
    if (incoming == null)
    {
      trace(' WARNING '.warning() + '[PsychEventBridge] Change Character: no character named "$replacement".');
      return;
    }

    // A swap whose atlas was never precached reads it synchronously on this frame - seconds of
    // freeze. Log the loud ones so the missing `addCharacterToList` / chart event is findable.
    if ((Timer.stamp() - swapFetchStart) * 1000.0 > 50.0)
    {
      PsychLuaManager.fileLog('[probe] Change Character "$replacement" took '
        + flixel.math.FlxMath.roundDecimal((Timer.stamp() - swapFetchStart) * 1000.0, 0)
        + 'ms to build - precache it via addCharacterToList or a chart event to avoid the hitch.');
    }

    // Read what the swap has to preserve before the outgoing character leaves the stage.
    var alpha:Float = outgoing.alpha;
    var layer:Int = outgoing.zIndex;
    var opponentWasGirlfriend:Bool = slot == DAD && isGirlfriendCharacter(outgoing);

    switch (slot)
    {
      case DAD:
        stage.getDad(true);
      case GF:
        stage.getGirlfriend(true);
      default:
        stage.getBoyfriend(true);
    }

    // `addCharacter` supplies the name, flip and health icon, resets the pose to idle, and places
    // the character the way Psych does: the stage's position for the slot plus the character's own
    // `position` from its JSON, which is why a form change lands where the mod author drew that
    // form rather than where the previous one stood.
    stage.addCharacter(incoming, slot);

    // 血条配色是**角色自己的 JSON** 里写的（`healthbar_colors`），换人就得按新角色重读一次。
    // 以前只在 PlayState.create() 里上过一次色，歌中途 `Change Character` 之后血条还挂着
    // 上一个形态的配色（Boss 变身、对手换人时最明显）。
    switch (slot)
    {
      case DAD:
        playState.onHealthBarCharacterSwapped(true, replacement);
      case BF:
        playState.onHealthBarCharacterSwapped(false, replacement);
      default:
    }

    // Psych changes the sprite inside the dad/BF/GF group, so a layer a script gave that group
    // with `setObjectOrder` survives the change; V-Slice hangs the layer on the character, so the
    // outgoing one's is carried over. Its alpha travels the same way, which is what keeps a
    // faded-in opponent faded in.
    incoming.zIndex = layer;
    incoming.alpha = alpha;

    // The outgoing sprite is off the stage but may still be named by a script, a tween or the
    // debug console; keeping it out of the update loop means none of them can draw it again.
    outgoing.kill();

    // A Girlfriend character standing in the opponent's slot - the `Tutorial GF is Dad` setup -
    // hides the real Girlfriend for as long as it is there.
    if (slot == DAD)
    {
      var girlfriend:Null<BaseCharacter> = stage.getGirlfriend();
      if (girlfriend != null)
      {
        if (isGirlfriendCharacter(incoming)) girlfriend.visible = false;
        else if (opponentWasGirlfriend) girlfriend.visible = true;
      }
    }

    // The incoming character was appended to the stage group, and the group's sort is not stable,
    // so the new sprite has to be put on its layer explicitly or it could draw over the cast.
    stage.refresh();
  }

  /**
   * Psych's `Alt Idle Animation` changes the suffix used by future dances; it does not play an
   * animation once. Clear the cached alternation mode so the bopper rechecks the suffixed dances.
   */
  static function setAltIdleAnimation(playState:PlayState, targetName:String, suffix:String):Void
  {
    var stage = playState.currentStage;
    if (stage == null) return;

    var character:Null<BaseCharacter> = switch (targetName)
    {
      case 'boyfriend' | 'bf' | 'player': stage.getBoyfriend();
      case 'girlfriend' | 'gf': stage.getGirlfriend();
      default: stage.getDad();
    };

    if (character == null) return;

    character.shouldAlternate = null;
    character.idleSuffix = suffix;
  }

  /**
   * Build, once, the characters a chart's `Change Character` events will ask for.
   *
   * Psych prepares every character its events name while the chart loads (`addCharacterToList`
   * from `eventPushed`), and a modchart fires its first swap within seconds of the song starting.
   * Reading a character atlas is a synchronous file read, so doing it here keeps the swap - and
   * the notes around it - in time.
   *
   * @param events The events of the difficulty being loaded.
   */
  public static function precacheCharacters(events:Null<Array<SongEventData>>):Void
  {
    if (events == null) return;

    // A modchart swaps between the same handful of forms over and over - Akage Reimagined names
    // one form fifty times - so each name is built once.
    var seen:Array<String> = [];

    for (event in events)
    {
      if (event == null || event.eventKind == null) continue;
      if (StringTools.trim(event.eventKind) != 'Change Character') continue;

      var replacement:String = StringTools.trim(readValue(event, 'value2'));
      if (replacement.length == 0 || seen.contains(replacement)) continue;

      seen.push(replacement);
      precacheCharacter(replacement);
    }
  }

  /**
   * Build one character ahead of its `Change Character` swap.
   *
   * Fetching is enough: the instance is thrown away, but the atlas it read stays in the bitmap
   * cache, which is the part that costs anything.
   *
   * @return Whether character data for the name was found.
   */
  public static function precacheCharacter(name:Null<String>):Bool
  {
    var replacement:String = StringTools.trim(name == null ? '' : name);
    if (replacement.length == 0) return false;
    replacement = PsychModHandler.resolvePsychCharacterId(PsychMods.currentMod(), replacement);

    var prepared:Null<BaseCharacter> = CharacterDataParser.fetchCharacter(replacement);
    prepared?.kill();
    return prepared != null;
  }

  /**
   * Whether the character is one of the Girlfriend characters.
   *
   * Psych spells the check `startsWith('gf')`, which covers the bare `gf` as well as the
   * `gf-<something>` variants, and uses it both for the opponent dressed as Girlfriend and for
   * who answers a `Hey!`.
   */
  static function isGirlfriendCharacter(character:Null<BaseCharacter>):Bool
  {
    if (character == null) return false;

    var id:Null<String> = character.characterId;
    if (id == null) return false;

    return PsychModHandler.isPsychGirlfriendCharacterId(id);
  }

  /**
   * Who answers the Girlfriend side of a `Hey!`, or `null` when there is nobody to answer.
   *
   * Psych gives the cheer to Girlfriend, or to the opponent when the opponent is standing in for
   * her, and skips it outright when the stage has no Girlfriend at all.
   */
  static function cheerOwner(playState:PlayState):Null<String>
  {
    if (isGirlfriendCharacter(playState.currentStage?.getDad())) return 'dad';

    return playState.currentStage?.getGirlfriend() == null ? null : 'gf';
  }

  /**
   * Run a song event immediately, for the Psych events which drive two things at once.
   */
  static function playNow(event:Null<SongEventData>):Void
  {
    if (event == null) return;

    try
    {
      SongEventRegistry.handleEvent(event);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychEventBridge] Event "${event.eventKind}" failed: $e');
    }
  }

  /**
   * Read one of an event's values as the string Lua sees.
   *
   * Psych events store them as `value1` / `value2`; V-Slice's own events use named schema fields
   * (`char`, `zoom`, ...), which read as an empty string here.
   *
   * @param event The event.
   * @param key The field to read.
   * @return The value, or `''` when the field is absent.
   */
  public static function readValue(event:Null<SongEventData>, key:String):String
  {
    if (event == null) return '';

    var value:Dynamic = event.value;
    if (value == null) return '';

    if (!Reflect.hasField(value, key)) return '';

    var field:Dynamic = Reflect.field(value, key);
    if (field == null) return '';

    if (Std.isOfType(field, Bool)) return field ? 'true' : 'false';

    return Std.string(field);
  }

  /**
   * Write a Psych `Set Property` path against the song, for events which come from the chart
   * rather than from a script.
   *
   * Script events go through the script's own `setProperty`, which also knows the sprites that
   * script created; a chart event can only address the characters, the cameras and the handful of
   * PlayState values Psych exposes.
   */
  static function applyProperty(playState:PlayState, path:String, value:Dynamic):Bool
  {
    if (path == null || path.length == 0) return false;

    var dot:Int = path.indexOf('.');
    if (dot < 0)
    {
      switch (StringTools.trim(path))
      {
        case 'defaultCamZoom', 'camZoom':
          playState.psychDefaultZoom = parseOptionalFloat(Std.string(value));
          // Eased like `Set Cam Zoom`: Psych lets the update loop's lerp walk the camera there.
          playState.resetCameraZoom(false);
          return true;
        case 'health':
          var health:Null<Float> = parseOptionalFloat(Std.string(value));
          if (health != null) playState.health = health;
          return true;
        case 'score':
          var score:Null<Float> = parseOptionalFloat(Std.string(value));
          if (score != null) playState.songScore = score;
          return true;
        default:
          return false;
      }
    }

    var root:String = path.substring(0, dot).toLowerCase();
    var rest:String = path.substring(dot + 1);

    var target:Dynamic = switch (root)
    {
      case 'boyfriend', 'bf', 'player': playState.currentStage?.getBoyfriend();
      case 'dad', 'opponent': playState.currentStage?.getDad();
      case 'gf', 'girlfriend': playState.currentStage?.getGirlfriend();
      case 'camera', 'camgame': playState.camGame;
      case 'camhud', 'hudcamera': playState.camHUD;
      case 'game', 'playstate': playState;
      default: null;
    };

    if (target == null) return false;

    try
    {
      Reflect.setProperty(target, rest, value);
      return true;
    }
    catch (e:Dynamic)
    {
      return false;
    }
  }

  static function makeEvent(time:Float, kind:String, value:Dynamic):SongEventData
  {
    return new SongEventDataRaw(time, kind, value);
  }

  /**
   * Map the character `Play Animation` and `Alt Idle Animation` name onto the names V-Slice's
   * `PlayAnimation` event expects.
   *
   * Psych accepts both names (`bf`, `gf`, `dad`) and numbers, and these numbers are not the ones
   * `Change Character` uses: here `1` is Boyfriend, `2` is Girlfriend, and everything else -
   * `0`, a name Psych does not list, and a value that was never sent - means the opponent.
   */
  static function animationTarget(name:String, index:Null<Float>):String
  {
    var key:String = name == null ? '' : StringTools.trim(name).toLowerCase();

    switch (key)
    {
      case 'bf', 'boyfriend':
        return 'bf';
      case 'gf', 'girlfriend':
        return 'gf';
      case 'dad', 'opponent':
        return 'dad';
      default:
    }

    if (index != null)
    {
      switch (Std.int(index))
      {
        case 1:
          return 'bf';
        case 2:
          return 'gf';
        default:
          return 'dad';
      }
    }

    return 'dad';
  }

  /**
   * Who a `Hey!` asks for, as `0` for Boyfriend, `1` for Girlfriend and `2` for the opponent.
   *
   * Psych reads this one differently again from the other two events - `0` and `1` are named
   * outright, and the opponent is both the default and the value `2` - so it gets its own reader
   * rather than sharing {@link animationTarget}.
   */
  static function heyTarget(name:String, index:Null<Float>):Int
  {
    var key:String = name == null ? '' : StringTools.trim(name).toLowerCase();

    switch (key)
    {
      case 'bf', 'boyfriend', '0':
        return 0;
      case 'gf', 'girlfriend', '1':
        return 1;
      case 'dad', 'opponent', '2':
        return 2;
      default:
    }

    if (index != null)
    {
      switch (Std.int(index))
      {
        case 0:
          return 0;
        case 1:
          return 1;
        default:
          return 2;
      }
    }

    return 2;
  }

  static function parseOptionalFloat(value:String):Null<Float>
  {
    if (value == null) return null;

    var trimmed:String = StringTools.trim(value);
    if (trimmed.length == 0) return null;

    var parsed:Null<Float> = Std.parseFloat(trimmed);
    return (parsed == null || Math.isNaN(parsed)) ? null : parsed;
  }

  static function parseOptionalBool(value:String):Null<Bool>
  {
    if (value == null) return null;

    return switch (StringTools.trim(value).toLowerCase())
    {
      case 'true': true;
      case 'false': false;
      default: null;
    };
  }
}
