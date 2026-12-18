package funkin.play.stage;

import openfl.display.BlendMode;
import funkin.graphics.framebuffer.FrameBufferManager;
import flixel.util.FlxColor;
import funkin.graphics.FunkinCamera;
import flixel.FlxSprite;
import flixel.group.FlxSpriteGroup;
import flixel.math.FlxPoint;
import flixel.system.FlxAssets.FlxShader;
import flixel.util.FlxSort;
import openfl.display.BitmapData;
import funkin.modding.IScriptedClass.IPlayStateScriptedClass;
import funkin.modding.CodenameModHandler;
import funkin.modding.PsychModHandler;
import funkin.modding.events.ScriptEvent;
import funkin.modding.events.ScriptEventDispatcher;
import funkin.play.character.BaseCharacter;
import funkin.data.IRegistryEntry;
import funkin.data.stage.StageData;
import funkin.data.stage.StageData.StageDataCharacter;
import funkin.data.stage.StageRegistry;
import funkin.util.SortUtil;
import funkin.util.assets.FlxAnimationUtil;

typedef StagePropGroup = FlxTypedSpriteGroup<StageProp>;

/**
 * A Stage is a group of objects rendered in the PlayState.
 *
 * A Stage is comprised of one or more props, each of which is an FlxSprite.
 */
class Stage extends FlxSpriteGroup implements IPlayStateScriptedClass implements IRegistryEntry<StageData>
{
  public var stageName(get, never):String;

  function get_stageName():String
  {
    return _data?.name ?? 'Unknown';
  }

  public var camZoom(get, never):Float;

  function get_camZoom():Float
  {
    return _data?.cameraZoom ?? 1.0;
  }

  /**
   * Psych's `camera_speed`: a multiplier on the camera's follow rate.
   */
  public var camSpeed(get, never):Float;

  function get_camSpeed():Float
  {
    return _data?.cameraSpeed ?? 1.0;
  }

  var frameBufferMan:FrameBufferManager;

  /**
   * The texture that has the mask information. Used for shader effects.
   */
  public var maskTexture:BitmapData;

  var namedProps:Map<String, StageProp> = new Map<String, StageProp>();
  var characters:Map<String, BaseCharacter> = new Map<String, BaseCharacter>();
  var boppers:Array<Bopper> = new Array<Bopper>();

  /**
   * Whether this stage was read out of a Psych Engine mod.
   *
   * Psych's stage schema positions a character by the corner of its sprite, V-Slice by its feet,
   * so the same numbers in `characters` mean two different things. See `applyCharacterSlot`.
   *
   * Codename Engine's stage XML positions characters the same way Psych does, so a Codename stage
   * sets this too - it means "legacy corner positioning", not "Psych specifically".
   */
  var isPsychStage:Bool = false;

  /**
   * Whether this stage came from a Codename Engine mod.
   *
   * The one thing Codename does *not* share with Psych is the camera: `Character.getCameraPosition`
   * adds the boyfriend's offset with no sign flip, while Psych subtracts its x. So a Codename stage
   * has to skip `applyPsychCameraQuirk`.
   */
  var isCodenameStage:Bool = false;

  /**
   * The Stage elements get initialized at the beginning of the game.
   * They're used to cache the data needed to build the stage,
   * then accessed and fleshed out when the stage needs to be built.
   *
   * @param id
   */
  public function new(id:String, ?params:Dynamic)
  {
    super();

    this.id = id;

    // A Psych Engine or Codename Engine stage is not a file under `data/stages/`, so it is read
    // from its mod; the converters turn each engine's schema into the V-Slice one.
    var psychKey:Null<String> = #if sys PsychModHandler.findPsychStageKey(id) #else null #end;
    // 只有 `stages/<id>.lua` 的脚本舞台没有舞台 JSON，也是合法舞台（Psych 用 dummy 站位兜底）。
    #if sys
    if (psychKey == null) psychKey = PsychModHandler.findStageScriptKey(id);
    #end
    if (psychKey != null)
    {
      isCodenameStage = #if sys CodenameModHandler.isStageKey(psychKey) #else false #end;
      var engineName:String = isCodenameStage ? 'Codename' : 'Psych';
      trace('[Stage] Reading $engineName Engine stage "$id" from "$psychKey".');
      isPsychStage = true;
      _data = PsychModHandler.readPsychStage(psychKey);
    }
    else
    {
      _data = _fetchData(id);
    }

    if (_data == null)
    {
      throw 'Could not find stage data for stage id: $id';
    }
  }

  /**
   * Called when the player is moving into the PlayState where the song will be played.
   */
  public function onCreate(event:ScriptEvent):Void
  {
    if (frameBufferMan != null) frameBufferMan.dispose();
    frameBufferMan = new FrameBufferManager(FlxG.camera);
    setupFrameBuffers();

    buildStage();
    this.refresh();

    debugIconGroup = new FlxSpriteGroup();
    debugIconGroup.visible = false;
    debugIconGroup.zIndex = 1000000;
  }

  public function resetStage():Void
  {
    // Reset positions of characters.
    if (getBoyfriend() != null)
    {
      var stageCharData:StageDataCharacter = _data.characters.bf;

      // Reset the character before it is placed, so the position is based on the idle animation.
      getBoyfriend().resetCharacter(true);
      applyCharacterSlot(getBoyfriend(), stageCharData);
      getBoyfriend().originalPosition.set(getBoyfriend().x, getBoyfriend().y);

      // Reapply the camera offsets.
      getBoyfriend().cameraFocusOffset.set(stageCharData.cameraOffsets[0], stageCharData.cameraOffsets[1]);
      applyPsychCameraQuirk(getBoyfriend(), BF);
      getBoyfriend().resetCameraFocusPoint();
    }
    else
    {
      log(' WARNING '.warning() + ' No boyfriend found while resetting stage.');
    }
    if (getGirlfriend() != null)
    {
      var stageCharData:StageDataCharacter = _data.characters.gf;

      getGirlfriend().resetCharacter(true);
      applyCharacterSlot(getGirlfriend(), stageCharData);
      getGirlfriend().originalPosition.set(getGirlfriend().x, getGirlfriend().y);

      // Reapply the camera offsets.
      getGirlfriend().cameraFocusOffset.set(stageCharData.cameraOffsets[0], stageCharData.cameraOffsets[1]);
      getGirlfriend().resetCameraFocusPoint();
    }
    if (getDad() != null)
    {
      var stageCharData:StageDataCharacter = _data.characters.dad;

      getDad().resetCharacter(true);
      applyCharacterSlot(getDad(), stageCharData);
      // 对手是 GF 系角色时原版会把他再挪到 GF 位（见 `applyGirlfriendStyleDadOffset`）。
      if (applyGirlfriendStyleDadOffset(getDad())) getDad().danceEvery = GIRLFRIEND_STYLE_DAD_DANCE_EVERY;
      getDad().originalPosition.set(getDad().x, getDad().y);

      // Reapply the camera offsets.
      getDad().cameraFocusOffset.set(stageCharData.cameraOffsets[0], stageCharData.cameraOffsets[1]);
      getDad().resetCameraFocusPoint();
    }

    // Reset positions of named props.
    for (dataProp in _data.props)
    {
      // Fetch the prop.
      var prop:StageProp = getNamedProp(dataProp.name);

      if (prop != null)
      {
        // Reset the position.
        prop.x = dataProp.position[0];
        prop.y = dataProp.position[1];
        prop.zIndex = dataProp.zIndex;

        // Reset danceEvery value.
        if (Std.isOfType(prop, Bopper))
        {
          cast(prop, Bopper).danceEvery = dataProp.danceEvery;
        }
      }
    }

    // We can assume unnamed props are not moving.
  }

  /**
   * The default stage construction routine. Called when the stage is going to be played in.
   * Instantiates each prop and adds it to the stage, while setting its parameters.
   */
  function buildStage():Void
  {
    log('Building stage "${this.id}" for display...');

    this.debugIconGroup = new FlxSpriteGroup();

    for (dataProp in _data.props)
    {
      log('Placing prop ${dataProp.name} (${dataProp.assetPath})');

      var isSolidColor = dataProp.assetPath.startsWith('#');
      var isAnimated = dataProp.animations.length > 0;

      var propSprite:StageProp;
      if (dataProp.danceEvery != 0 || isAnimated)
      {
        propSprite = new Bopper(dataProp.danceEvery);
      }
      else
      {
        propSprite = new StageProp();
      }

      if (isAnimated)
      {
        // Initalize sprite frames.
        switch (dataProp.animType)
        {
          case 'packer':
            propSprite.loadPacker(dataProp.assetPath);
          case 'animateatlas':
            propSprite.loadTextureAtlas(dataProp.assetPath, _data.directory, cast dataProp.atlasSettings);
          default: // 'sparrow'
            propSprite.loadSparrow(dataProp.assetPath);
        }
      }
      else if (isSolidColor)
      {
        var width:Int = 1;
        var height:Int = 1;
        switch (dataProp.scale)
        {
          case Left(value):
            width = Std.int(value);
            height = Std.int(value);

          case Right(values):
            width = Std.int(values[0]);
            height = Std.int(values[1]);
        }
        propSprite.makeSolidColor(width, height, FlxColor.fromString(dataProp.assetPath));
      }
      else
      {
        // Initalize static sprite.
        propSprite.loadTexture(dataProp.assetPath);

        // Disables calls to update() for a performance boost.
        propSprite.active = false;
      }

      if (propSprite.frames == null || propSprite.frames.numFrames == 0)
      {
        @:privateAccess
        log(' ERROR '.error() + ' Could not build texture for prop. Check the asset path (${Paths.currentLevel ?? 'default'}, ${dataProp.assetPath}).');
        continue;
      }

      if (!isSolidColor)
      {
        switch (dataProp.scale)
        {
          case Left(value):
            propSprite.scale.set(value, value);

          case Right(values):
            propSprite.scale.set(values[0], values[1]);
        }
      }
      propSprite.updateHitbox();

      propSprite.x = dataProp.position[0];
      propSprite.y = dataProp.position[1];

      propSprite.alpha = dataProp.alpha;

      // If pixel, disable antialiasing.
      propSprite.antialiasing = !dataProp.isPixel;

      // If pixel, we render it pixel perfect so there's less "mixels"
      // propSprite.pixelPerfectRender = dataProp.isPixel;
      // propSprite.pixelPerfectPosition = dataProp.isPixel;

      propSprite.scrollFactor.x = dataProp.scroll[0];
      propSprite.scrollFactor.y = dataProp.scroll[1];

      propSprite.angle = dataProp.angle;
      // `FlxColor.fromString` returns null for anything it cannot parse, and a null colour on a
      // sprite is `0x00000000` - alpha 0, i.e. an invisible prop. The converters normalise Psych's
      // colour strings, but a bad value in a hand-edited stage file should still draw white
      // instead of silently disappearing.
      if (!isSolidColor) propSprite.color = FlxColor.fromString(dataProp.color) ?? FlxColor.WHITE;
      @:privateAccess propSprite.blend = BlendMode.fromString(dataProp.blend);

      propSprite.zIndex = dataProp.zIndex;

      propSprite.flipX = dataProp.flipX;
      propSprite.flipY = dataProp.flipY;

      switch (dataProp.animType)
      {
        case 'packer':
          for (propAnim in dataProp.animations)
          {
            propSprite.animation.add(propAnim.name, propAnim.frameIndices);

            if (Std.isOfType(propSprite, Bopper))
            {
              cast(propSprite, Bopper).setAnimationOffsets(propAnim.name, propAnim.offsets[0], propAnim.offsets[1]);
            }
          }
        case 'animateatlas':
          FlxAnimationUtil.addTextureAtlasAnimations(propSprite, dataProp.animations);
        default: // 'sparrow'
          FlxAnimationUtil.addAtlasAnimations(propSprite, dataProp.animations);
          if (Std.isOfType(propSprite, Bopper))
          {
            for (propAnim in dataProp.animations)
            {
              cast(propSprite, Bopper).setAnimationOffsets(propAnim.name, propAnim.offsets[0], propAnim.offsets[1]);
            }
          }
      }

      if (Std.isOfType(propSprite, Bopper))
      {
        for (propAnim in dataProp.animations)
        {
          cast(propSprite, Bopper).setAnimationOffsets(propAnim.name, propAnim.offsets[0], propAnim.offsets[1]);
        }

        if (!Std.isOfType(propSprite, BaseCharacter))
        {
          cast(propSprite, Bopper).originalPosition.x = dataProp.position[0];
          cast(propSprite, Bopper).originalPosition.y = dataProp.position[1];
        }
      }

      if (dataProp.startingAnimation != null && propSprite is Bopper)
      {
        cast(propSprite, Bopper).playAnimation(dataProp.startingAnimation);
      }

      if (Std.isOfType(propSprite, BaseCharacter))
      {
        // Character stuff.
      }
      else if (Std.isOfType(propSprite, Bopper))
      {
        addBopper(cast propSprite, dataProp.name);
      }
      else
      {
        addProp(propSprite, dataProp.name);
      }
    }
  }

  /**
   * Add a sprite to the stage.
   * @param prop The sprite to add.
   * @param name (Optional) A unique name for the sprite.
   *   You can call `getNamedProp(name)` to retrieve it later.
   */
  public function addProp(prop:StageProp, ?name:String = null):Void
  {
    if (name != null)
    {
      namedProps.set(name, prop);
      prop.name = name;
    }
    this.add(prop);
  }

  /**
   * Add a sprite to the stage which animates to the beat of the song.
   */
  public function addBopper(bopper:Bopper, ?name:String = null):Void
  {
    boppers.push(bopper);
    this.addProp(bopper, name);
    bopper.name = name;
  }

  /**
   * Refreshes the stage, by redoing the render order of all props.
   * It does this based on the `zIndex` of each prop.
   */
  public function refresh():Void
  {
    sort(SortUtil.byZIndex, FlxSort.ASCENDING);
  }

  /**
   * Sets a shader for each prop in the stage
   * @param shader The shader to apply to each prop
   */
  public function setShader(shader:FlxShader):Void
  {
    forEachAlive(function(prop:FlxSprite)
    {
      prop.shader = shader;
    });
  }

  /**
   * Adjusts the position and other properties of the soon-to-be child of this sprite group.
   * Private helper to avoid duplicate code in `add()` and `insert()`.
   *
   * @param	Sprite	The sprite or sprite group that is about to be added or inserted into the group.
   */
  override function preAdd(Sprite:FlxSprite):Void
  {
    if (Sprite == null) return;
    var sprite:FlxSprite = cast Sprite;
    sprite.x += x;
    sprite.y += y;
    sprite.alpha *= alpha;
    // Don't override scroll factors.
    // sprite.scrollFactor.copyFrom(scrollFactor);
    sprite.cameras = _cameras; // _cameras instead of cameras because get_cameras() will not return null

    if (clipRect != null) clipRectTransform(sprite, clipRect);
  }

  var debugIconGroup:FlxSpriteGroup;

  /**
   * Put a character where its slot in the stage data says it goes, and give it the slot's scale.
   *
   * The two schemas name the same position differently. V-Slice names the *feet* of the sprite
   * (hence `cornerPosition = stageData - characterOrigin`), and its `setScale` keeps those feet
   * still, which is why the origin is subtracted before the scale is applied here.
   *
   * Psych Engine names the *corner* of the sprite: `boyfriendGroup` sits at the slot position, the
   * character's own `position` from its JSON is added to it, and a group does not scale its
   * children, so neither value is scaled. Reproducing that means placing the character after the
   * scale has been applied, with the character's offset added alongside the slot position instead
   * of the origin.
   *
   * There is a second, smaller difference on top of that: flixel scales a sprite around the centre
   * of its frame, and V-Slice's `updateHitbox` cancels that out by moving the sprite's `offset`,
   * while Psych's `playAnim` overwrites `offset` with the animation's own offsets and so keeps the
   * shift. A scaled Psych character is therefore drawn half a frame closer to its own centre than
   * the number the mod author wrote, and the same number has to be put back here or a character at
   * scale 0.6 in `hungry` lands 200px away from where the mod puts it.
   *
   * The difference is not small: a Psych stage's slot is around `[770, 100]` on a 720p screen,
   * which is where the *top* of a character stands, so reading it as the feet lifts the whole cast
   * by one character height and drags it half a frame width to the left.
   */
  function applyCharacterSlot(character:BaseCharacter, slot:StageDataCharacter):Void
  {
    var finalScale:Float = character.getBaseScale() * slot.scale;

    if (isPsychStage)
    {
      // A real Psych/Codename stage: its slots are in Psych's corner coordinates, so the
      // character JSON's `position` (folded into globalOffsets) genuinely belongs on top of the
      // slot. `Bopper.getScreenPosition` switches off its globalOffsets pass to match.
      character.psychPositioning = true;
      character.setScale(finalScale);

      // Psych sets `char.x = group.x + positionArray[0]` and lets flixel place the scaled artwork:
      // the draw matrix already shifts a sprite by `origin * (1 - scale)` around the scale origin
      // (`FlxSprite.prepareComplexMatrix`). Adding that term here as well pushed every scaled
      // character out by it a second time - `phoneman` at `scale: 0.4` with a 2000px frame landed
      // 600px to the right of the slot its stage art was authored for, while the unscaled
      // boyfriend stayed put. That is the asymmetry that made the cast look scattered and dragged
      // the follow camera away from whoever was singing.
      // Psych 舞台的站位是「舞台槽位 + 角色 JSON 的 position」。模组角色的 position 已经由
      // `buildPsychCharacterData` 翻进了 globalOffsets；但内置角色（bf/gf/dad…）只有 V-Slice 的
      // `offsets` —— `bf` 是 [17,14]，Psych 是 [0,350]，两套坐标系混用会让角色整体偏掉。
      var offsets:Array<Float> = character.globalOffsets;
      if (!character.isPsychData())
      {
        var id:String = character.characterId;
        var slash:Int = id.lastIndexOf('/');
        if (slash >= 0) id = id.substr(slash + 1);
        var colon:Int = id.lastIndexOf(':');
        if (colon >= 0) id = id.substr(colon + 1);

        var psychPosition:Null<Array<Float>> = #if sys PsychModHandler.psychBaseCharacterPosition(id) #else null #end;
        if (psychPosition != null) offsets = psychPosition;
      }

      character.x = slot.position[0] + offsets[0];
      character.y = slot.position[1] + offsets[1];
      return;
    }

    character.psychPositioning = false;

    // Built-in V-Slice stage (this includes the fallback for a Psych mod with no `stages/*.json`).
    // The stage slot already is the character's standing point on *this* stage, so it is the only
    // authoritative position here. A Psych character JSON's `position` (e.g. [-900, -310]) is in
    // Psych's own stage coordinates - it belongs to the slot Psych would have used, not to a
    // V-Slice slot. Adding it here (setScale does that via globalOffsets) drags bf/dad hundreds of
    // pixels off their marks while gf stays put, scattering the cast and yanking the follow camera.
    var psychChar:Bool = character.isPsychData();
    // `psychPositioning` also tells Bopper.getScreenPosition not to re-apply globalOffsets when
    // drawing - without this the dropped [-900, -310] would come straight back at render time.
    character.psychPositioning = psychChar;
    character.setScale(finalScale); // Don't use scale.set for characters!
    var offX:Float = psychChar ? 0 : character.globalOffsets[0];
    var offY:Float = psychChar ? 0 : character.globalOffsets[1];
    character.x = slot.position[0] - character.characterOrigin.x + offX;
    character.y = slot.position[1] - character.characterOrigin.y + offY;

    if (psychChar)
    {
      // `camera_position` and `position` are written by the mod author in the *same* Psych stage
      // coordinate frame. `position` is dropped above because the character now stands on a
      // V-Slice slot, so `camera_position` has to be dropped with it: keeping the camera offset
      // while discarding the matching sprite offset left the follow point hundreds of pixels away
      // from the drawn character, which is why the camera framed empty stage while the cast sat in
      // a corner.
      //
      // A real Psych stage keeps both (the branch above), because there the sprite offsets are
      // applied and the pair stays consistent.
      character.cameraPosition = [0.0, 0.0];
      // 舞台侧的偏移同理：调用方（`addCharacter`/`resetStage`）接下来会重设 `cameraFocusOffset`
      // 并再算一次缓存点，但这里先清空，免得中途留下的旧偏移（换舞台 / 重开歌曲时上一位角色的
      // 槽位坐标）被任何一次 `resetCameraFocusPoint()` 固化进快照。
      character.cameraFocusOffset.set(0, 0);
      character.resetCameraFocusPoint();
    }
  }

  /**
   * Psych 里「对手是 GF 系角色」时女友位的舞蹈间隔（`startCharacterPos` 里写死的 2 拍）。
   */
  static final GIRLFRIEND_STYLE_DAD_DANCE_EVERY:Float = 2.0;

  /**
   * 角色的 id 是不是 GF 系（Psych 的 `curCharacter.startsWith('gf')`）。
   *
   * id 形如 `psych:<mod>/<name>`、`codename:<mod>/<name>` 或内置的 `gf`，所以先取最后一段路径名，
   * 再去掉 `<引擎>:` 前缀。
   */
  static function isGirlfriendStyleCharacter(character:BaseCharacter):Bool
  {
    if (character == null) return false;

    var id:String = character.characterId;
    if (id == null || id.length == 0) return false;

    var name:String = id;
    var slash:Int = name.lastIndexOf('/');
    if (slash >= 0) name = name.substr(slash + 1);
    var colon:Int = name.lastIndexOf(':');
    if (colon >= 0) name = name.substr(colon + 1);

    return name.toLowerCase().startsWith('gf');
  }

  /**
   * Psych 的 `startCharacterPos(dad, true)`：`player2` 用 GF 系角色时，他站到 GF 位上。
   *
   * 原版（`source-nf/games/PlayState.hx`）里 `dad` 是加进 `dadGroup` 的，而 `dadGroup` 本身位于
   * `opponent` 坐标；`startCharacterPos` 在入组**之前**执行 `char.setPosition(GF_X, GF_Y)`，
   * 随后 `FlxSpriteGroup.preAdd` 又给子对象补了一次组坐标（`sprite.x += x`）。所以那个对手的
   * 世界坐标是 **`opponent + girlfriend + position`**，不是 `girlfriend + position`。
   *
   * 这不是「原版想要的效果」，但它是原版**实际**画出来的位置：`"player2": "gf"` 的谱面（例如
   * backrooms）在原版里对手就落在 `opponent + girlfriend` 上。要做到站位一致只能照抄这层叠加，
   * 否则对手会偏出一整个 GF 位。
   *
   * @param character 已经按对手位摆好的角色。
   * @return 是否是「GF 系对手」（调用方还要据此改滚动系数与舞蹈间隔）。
   */
  function applyGirlfriendStyleDadOffset(character:BaseCharacter):Bool
  {
    if (!isPsychStage || !isGirlfriendStyleCharacter(character)) return false;

    character.x += _data.characters.gf.position[0];
    character.y += _data.characters.gf.position[1];

    return true;
  }

  /**
   * Match Psych Engine's sign for the boyfriend's per-character camera offset.
   *
   * V-Slice adds every character's `cameraOffsets` (Psych's `camera_position`) to the focus
   * point unchanged. Psych's `PlayState.moveCamera` does the same for the opponent and
   * girlfriend, but for the boyfriend it subtracts the x component:
   *
   *     camFollow.x -= boyfriend.cameraPosition[0] - boyfriendCameraOffset[0]
   *
   * A mod therefore writes a negative x (for example `[-270, -280]` on the eight-feet-tall
   * boyfriend) expecting the camera to shift the opposite way. With the point already built as
   * `center + cameraPosition[0] + stageOffset[0]`, subtracting it twice flips just that term.
   *
   * 触发条件：Psych 舞台上的所有角色，或者来自 Psych 角色 JSON 的 boyfriend——后一种情况
   * （mod 只带角色、舞台解析失败回退到原生舞台，或直接引用 Psych 角色）此前按 V-Slice 的
   * 加法处理，玩家 JSON 的 camera_position x 方向就反了。
   */
  function applyPsychCameraQuirk(character:BaseCharacter, charType:CharacterType):Void
  {
    if (charType != BF) return;
    // Codename adds this offset with its own sign, so the Psych flip would push the camera the
    // wrong way on a Codename stage.
    if (isCodenameStage) return;

    // Only on a real Psych stage. There the character's own `camera_position` really is applied
    // alongside its `position` (both are in Psych's coordinate frame), so the flip mirrors Psych's
    // formula. On a V-Slice stage the opposite happens - `applyCharacterSlot` drops both, because
    // the sprite stands on a V-Slice slot - and flipping a value that is no longer applied would
    // push the camera off the character it is supposed to frame.
    if (!isPsychStage) return;

    // 只改**偏移**，改完由调用方 `resetCameraFocusPoint()` 重算缓存点 —— 直接写
    // `cameraFocusPoint` 的话，一旦之后有人调 `resetCameraFocusPoint()`（换缩放、重开），
    // 这个镜像就被抹掉了，镜头会朝反方向偏 2×camera_position。
    character.cameraFocusOffset.x -= 2 * character.characterCameraOffsets[0];
  }

  /**
   * Used by the PlayState to add a character to the stage.
   */
  public function addCharacter(character:BaseCharacter, charType:CharacterType):Void
  {
    if (character == null) return;

    #if FEATURE_DEBUG_FUNCTIONS
    // Temporary marker that shows where the character's location is relative to.
    // Should display at the stage position of the character (before any offsets).
    // TODO: Make this a toggle? It's useful to turn on from time to time.
    var debugIcon:FlxSprite = new FlxSprite(0, 0);
    var debugIcon2:FlxSprite = new FlxSprite(0, 0);
    debugIcon.makeGraphic(8, 8, 0xffff00ff);
    debugIcon2.makeGraphic(8, 8, 0xff00ffff);
    debugIcon.visible = true;
    debugIcon2.visible = true;
    debugIcon.zIndex = 1000000;
    debugIcon2.zIndex = 1000000;
    #end

    // Apply position and z-index.
    var stageCharData:StageDataCharacter = null;

    // 对手是 GF 系角色时，原版把他摆在 GF 位上再叠一层对手组坐标（见 `applyGirlfriendStyleDadOffset`）。
    var girlfriendStyleDad:Bool = (charType == DAD) && isPsychStage && isGirlfriendStyleCharacter(character);

    switch (charType)
    {
      case BF:
        this.characters.set('bf', character);
        stageCharData = _data.characters.bf;
        character.flipX = !character.getDataFlipX();
        character.name = 'bf';
        character.initHealthIcon(false);
      case GF:
        this.characters.set('gf', character);
        stageCharData = _data.characters.gf;
        character.flipX = character.getDataFlipX();
        character.name = 'gf';
      case DAD:
        this.characters.set('dad', character);
        stageCharData = _data.characters.dad;
        character.flipX = character.getDataFlipX();
        character.name = 'dad';
        character.initHealthIcon(true);
      default:
        this.characters.set(character.characterId, character);
    }

    // Reset the character before adding it to the stage.
    // This ensures positioning is based on the idle animation.
    character.resetCharacter(true);

    if (stageCharData != null)
    {
      character.zIndex = stageCharData.zIndex;

      applyCharacterSlot(character, stageCharData);
      // 原版把 GF 系对手摆在 GF 位上再叠对手组坐标，这里补上同样的叠加。
      if (girlfriendStyleDad) applyGirlfriendStyleDadOffset(character);
      character.originalPosition.set(character.x, character.y);

      // 舞台这一侧的相机偏移记进角色的 `cameraFocusOffset`（角色自己的 `camera_position`
      // 已经在 `resetCameraFocusPoint` 里算进去了），再连同 Psych 的 bf 镜像一起算成缓存点。
      character.cameraFocusOffset.set(stageCharData.cameraOffsets[0], stageCharData.cameraOffsets[1]);
      applyPsychCameraQuirk(character, charType);

      // Reset the camera focus point to be based on the new original position.
      character.resetCameraFocusPoint();

      // Psych 的 `startCharacterPos` 给 GF 系对手写死了 0.95 的视差；舞台 JSON 里对手位的
      // `scroll` 是 [1,1]，这里不能被它覆盖回去。
      character.scrollFactor.x = girlfriendStyleDad ? 0.95 : stageCharData.scroll[0];
      character.scrollFactor.y = girlfriendStyleDad ? 0.95 : stageCharData.scroll[1];

      character.alpha = stageCharData.alpha;
      character.angle = stageCharData.angle;

      // 同一段原版代码把舞蹈间隔设成 2 拍（女友角色的节奏）。
      if (girlfriendStyleDad) character.danceEvery = GIRLFRIEND_STYLE_DAD_DANCE_EVERY;

      #if FEATURE_DEBUG_FUNCTIONS
      // Draw the debug icon at the character's feet.
      if (charType == BF || charType == DAD)
      {
        debugIcon.x = stageCharData.position[0];
        debugIcon.y = stageCharData.position[1];
        debugIcon2.x = character.x;
        debugIcon2.y = character.y;
      }
      #end
    }

    // Set the characters type
    character.characterType = charType;

    // Add the character to the scene.
    this.add(character);

    ScriptEventDispatcher.callEvent(character, new ScriptEvent(ADDED, false));

    #if FEATURE_DEBUG_FUNCTIONS
    debugIconGroup.add(debugIcon);
    debugIconGroup.add(debugIcon2);
    #end
  }

  /**
   * 谱面本身没有女友位（Psych 谱面 `player3: null`）。
   *
   * 和 `hide_girlfriend` 的区别：那个是**舞台**不要 GF，这个是**这首歌**不要 GF —— 同一张舞台
   * 可以给一首有 GF 的歌用，也可以给一首没有的歌用，所以不能写回 `StageData`（舞台数据是
   * 按 id 复用的）。只影响这一首。
   */
  var girlfriendAbsent:Bool = false;

  /**
   * 每次进歌（含重开）开始时复位「这首歌有没有 GF」的临时标记。
   *
   * {@link markGirlfriendAbsent} 写在 Stage 实例上，而 `StageRegistry` 会缓存这个实例
   * （`entries.get(id)`）并跨歌复用 —— 一首 `player3: null` 的歌给 `mainStage` 打过标记之后，
   * 下一首用同一张舞台、明明有 GF 的歌也会跟着没有。复位的时机必须是「这首歌开始」，
   * 也就是 `PlayState.loadStage` 拿回实例之后、`initCharacters` 判断之前。
   */
  public function beginSong():Void
  {
    girlfriendAbsent = false;
  }

  /**
   * 谱面没有 GF 时调用一次，让按 `hide_girlfriend` 处理的女友位逻辑也把这里当成空的。
   *
   * 相机焦点、`FocusCamera` 事件和 Psych 的 `setProperty('gf...')` 都靠
   * {@link isGirlfriendHidden} 判断「女友位在不在」，光是不创建角色是不够的：舞台数据里
   * 仍然留着一个 `girlfriend` 坐标槽，镜头会往一个空位偏。
   */
  public function markGirlfriendAbsent():Void
  {
    girlfriendAbsent = true;
  }

  /**
   * Whether the stage asks for Girlfriend to be hidden (`hide_girlfriend`).
   *
   * Psych does not build her at all in that case, leaving `gf` null, and both the camera
   * (`moveCameraSection`) and the scripts that poke at her quietly depend on it. A Psych stage has
   * no field of its own for "there is no girlfriend", so the slot's alpha carries it.
   *
   * 谱面把 `player3` 留空（这歌不要 GF）时同样为真，见 {@link markGirlfriendAbsent}。
   */
  public function isGirlfriendHidden():Bool
  {
    return girlfriendAbsent || _data?.characters?.gf?.alpha == 0;
  }

  /**
   * Get the position of the girlfriend character, as defined in the stage data.
   * @return An FlxPoint position. 没有女友位时是 `(0, 0)`。
   */
  public inline function getGirlfriendPosition():FlxPoint
  {
    final slot:Null<StageDataCharacter> = _data?.characters?.gf;
    if (slot == null || girlfriendAbsent) return new FlxPoint(0, 0);
    return new FlxPoint(slot.position[0], slot.position[1]);
  }

  /**
   * Get the position of the boyfriend character, as defined in the stage data.
   * @return An FlxPoint position.
   */
  public inline function getBoyfriendPosition():FlxPoint
  {
    return new FlxPoint(_data.characters.bf.position[0], _data.characters.bf.position[1]);
  }

  /**
   * Get the position of the dad character, as defined in the stage data.
   * @return An FlxPoint position.
   */
  public inline function getDadPosition():FlxPoint
  {
    return new FlxPoint(_data.characters.dad.position[0], _data.characters.dad.position[1]);
  }

  /**
   * Retrieves a given character from the stage.
   */
  public function getCharacter(id:String):BaseCharacter
  {
    return this.characters.get(id);
  }

  /**
   * Retrieve the Boyfriend character.
   * @param pop If true, the character will be removed from the stage as well.
   * @return The Boyfriend character.
   */
  public function getBoyfriend(pop:Bool = false):BaseCharacter
  {
    if (pop)
    {
      var boyfriend:BaseCharacter = getCharacter('bf');

      // Remove the character from the stage.
      this.remove(boyfriend);
      this.characters.remove('bf');

      return boyfriend;
    }
    else
    {
      return getCharacter('bf');
    }
  }

  /**
   * Retrieve the player/Boyfriend character.
   * @param pop If true, the character will be removed from the stage as well.
   * @return The player/Boyfriend character.
   */
  public function getPlayer(pop:Bool = false):BaseCharacter
  {
    return getBoyfriend(pop);
  }

  /**
   * Retrieve the Girlfriend character.
   * @param pop If true, the character will be removed from the stage as well.
   * @return The Girlfriend character.
   */
  public function getGirlfriend(pop:Bool = false):BaseCharacter
  {
    if (pop)
    {
      var girlfriend:BaseCharacter = getCharacter('gf');

      // Remove the character from the stage.
      this.remove(girlfriend);
      this.characters.remove('gf');

      return girlfriend;
    }
    else
    {
      return getCharacter('gf');
    }
  }

  /**
   * Retrieve the Dad character.
   * @param pop If true, the character will be removed from the stage as well.
   * @return The Dad character.
   */
  public function getDad(pop:Bool = false):BaseCharacter
  {
    if (pop)
    {
      var dad:BaseCharacter = getCharacter('dad');

      // Remove the character from the stage.
      this.remove(dad);
      this.characters.remove('dad');

      return dad;
    }
    else
    {
      return getCharacter('dad');
    }
  }

  /**
   * Retrieve the opponent/Dad character.
   * @param pop If true, the character will be removed from the stage as well.
   * @return The opponent character.
   */
  public function getOpponent(pop:Bool = false):BaseCharacter
  {
    return getDad(pop);
  }

  /**
   * Retrieve a specific prop by the name assigned in the JSON file.
   * @param name The name of the prop to retrieve.
   * @return The corresponding FlxSprite.
   */
  public function getNamedProp(name:String):StageProp
  {
    return this.namedProps.get(name);
  }

  /**
   * Pause the animations of ALL sprites in this group.
   */
  public function pause():Void
  {
    forEachAlive(function(prop:FlxSprite)
    {
      if (prop.animation != null) prop.animation.pause();
    });
  }

  /**
   * Resume the animations of ALL sprites in this group.
   */
  public function resume():Void
  {
    forEachAlive(function(prop:FlxSprite)
    {
      if (prop.animation != null) prop.animation.resume();
    });
  }

  /**
   * Retrieve a list of all the asset paths required to load the stage.
   * Override this in a scripted class to ensure that all necessary assets are loaded!
   *
   * @return An array of file names.
   */
  public function fetchAssetPaths():Array<String>
  {
    var result:Array<String> = [];
    for (dataProp in _data.props)
    {
      result.push(Paths.image(dataProp.assetPath));
    }
    return result;
  }

  /**
   * Dispatch an event to all the characters in the stage.
   * @param event The script event to dispatch.
   */
  public function dispatchToCharacters(event:ScriptEvent):Void
  {
    var charList = this.characters.keys().array();

    // Dad, then BF, then GF, in that order.

    if (charList.contains('dad'))
    {
      dispatchToCharacter('dad', event);
      charList.remove('dad');
    }

    if (charList.contains('bf'))
    {
      dispatchToCharacter('bf', event);
      charList.remove('bf');
    }

    if (charList.contains('gf'))
    {
      dispatchToCharacter('gf', event);
      charList.remove('gf');
    }

    // Then the rest of the characters, if any.
    for (characterId in charList)
    {
      dispatchToCharacter(characterId, event);
    }
  }

  /**
   * Dispatch an event to a specific character.
   * @param characterId The ID of the character to dispatch to.
   * @param event The script event to dispatch.
   */
  public function dispatchToCharacter(characterId:String, event:ScriptEvent):Void
  {
    var character:BaseCharacter = getCharacter(characterId);
    if (character != null)
    {
      ScriptEventDispatcher.callEvent(character, event);
    }
  }

  /**
   * onDestroy gets called when the player is leaving the PlayState,
   * and is used to clean up any objects that need to be destroyed.
   */
  public function onDestroy(event:ScriptEvent):Void
  {
    // Make sure to call kill() when returning a stage to cache,
    // and destroy() only when performing a hard cache refresh.
    kill();

    for (prop in this.namedProps)
    {
      if (prop != null)
      {
        remove(prop);
        prop.kill();
        prop.destroy();
      }
    }
    namedProps.clear();

    for (char in this.characters)
    {
      if (char != null)
      {
        remove(char);
        char.kill();
        char.destroy();
      }
    }
    characters.clear();

    for (bopper in boppers)
    {
      if (bopper != null)
      {
        remove(bopper);
        bopper.kill();
        bopper.destroy();
      }
    }
    boppers = [];

    if (group != null)
    {
      for (sprite in this.group)
      {
        if (sprite != null)
        {
          sprite.kill();
          sprite.destroy();
          remove(sprite);
        }
      }
      group.clear();
    }

    if (debugIconGroup != null && debugIconGroup.group != null)
    {
      debugIconGroup.kill();
    }
    else
    {
      debugIconGroup = null;
    }

    if (frameBufferMan != null)
    {
      frameBufferMan.dispose();
    }
  }

  /**
   * A function that gets called once per step in the song.
   * @param curStep The current step number.
   */
  public function onStepHit(event:SongTimeScriptEvent):Void
  {
  }

  /**
   * A function that gets called once per beat in the song (once every four steps).
   * @param curStep The current beat number.
   */
  public function onBeatHit(event:SongTimeScriptEvent):Void
  {
  }

  public function onUpdate(event:UpdateScriptEvent)
  {
  }

  public override function kill()
  {
    _skipTransformChildren = true;
    alive = false;
    exists = false;
    _skipTransformChildren = false;
    if (group != null) group.kill();
  }

  public override function remove(Sprite:FlxSprite, Splice:Bool = false):FlxSprite
  {
    if (Sprite == null) return Sprite;
    var sprite:FlxSprite = cast Sprite;
    sprite.x -= x;
    sprite.y -= y;
    // alpha
    sprite.cameras = null;

    if (group != null) group.remove(Sprite, Splice);
    return Sprite;
  }

  override function draw():Void
  {
    if (frameBufferMan != null)
    {
      frameBufferMan.lock();
    }
    super.draw();
    if (frameBufferMan != null)
    {
      frameBufferMan.unlock();
    }
    frameBuffersUpdated();
  }

  /**
   * Called when the frame buffer manager is ready.
   * Create frame buffers inside this method.
   */
  function setupFrameBuffers():Void
  {
  }

  /**
   * Called when all the frame buffers are updated. If you need any
   * frame buffers before `grabScreen()`, make sure you
   * grab the screen inside this method since it immediately uses the
   * frame buffers.
   */
  function frameBuffersUpdated():Void
  {
  }

  public function onScriptEvent(event:ScriptEvent)
  {
    // Ensure all custom events get broadcast to the elements of the stage.
    // If we do it here, we don't have to add a handler to EACH script event function.
    for (bopper in boppers)
    {
      ScriptEventDispatcher.callEvent(bopper, event);
    }
  }

  public function onPause(event:PauseScriptEvent)
  {
  }

  public function onResume(event:ScriptEvent)
  {
  }

  public function onSongStart(event:ScriptEvent)
  {
  }

  public function onSongEnd(event:ScriptEvent)
  {
  }

  public function onGameOver(event:ScriptEvent)
  {
  }

  public function onCountdownStart(event:CountdownScriptEvent)
  {
  }

  public function onCountdownStep(event:CountdownScriptEvent)
  {
  }

  public function onCountdownEnd(event:CountdownScriptEvent)
  {
  }

  public function onNoteIncoming(event:NoteScriptEvent)
  {
  }

  public function onNoteHit(event:HitNoteScriptEvent)
  {
  }

  public function onNoteMiss(event:NoteScriptEvent)
  {
  }

  public function onNoteHoldDrop(event:HoldNoteScriptEvent)
  {
  }

  public function onSongEvent(event:SongEventScriptEvent)
  {
  }

  public function onNoteGhostMiss(event:GhostMissNoteScriptEvent)
  {
  }

  public function onSongLoaded(event:SongLoadScriptEvent)
  {
  }

  public function onSongRetry(event:SongRetryEvent)
  {
  }

  static function log(message:String):Void
  {
    trace(' STAGE '.bold().bg_red() + ' $message');
  }
}
