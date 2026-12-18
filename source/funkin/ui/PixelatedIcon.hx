package funkin.ui;

import funkin.graphics.FunkinSprite;
import funkin.data.character.CharacterData.CharacterDataParser;
import funkin.modding.PsychModHandler;

/**
 * The icon that gets used for Freeplay capsules and char select
 * NOT to be confused with the HealthIcon class, which is for the in-game icons
 */
@:nullSafety
class PixelatedIcon extends FunkinSprite
{
  /**
   * How tall a Psych Engine mod's health icon is drawn in the freeplay capsule, in pixels.
   *
   * Upstream draws V-Slice's `*pixel` art at a flat 2x, which happens to land around 70-115px
   * tall because that art is wide and short. Psych icons are square and shipped at whatever
   * resolution the artist picked (`150x150` is classic, but `512x512` and `1024x512` turn up),
   * so they are normalised to this height instead of being doubled. The capsule is 131px tall,
   * so 90 leaves a visible margin instead of swallowing it.
   */
  static final PSYCH_ICON_HEIGHT:Float = 90;

  /**
   * How far left a Psych icon is pulled, in unscaled pixels.
   *
   * `SongMenuItem` spawns every capsule icon at `x = 160` and expects it to end up around `x = 60`
   * (the V-Slice branch below gets there because Flixel places a sprite at
   * `x + origin.x * (1 - scale.x)`, and `origin.x = 100` at `scale = 2` is exactly a 100px shift).
   * Doing the same shift with `offset` keeps it correct for any scale.
   */
  static final PSYCH_ICON_INSET:Float = 100;

  public var char:String;
  var loadedIconId:Null<String> = null;
  var loadedIconModFolder:Null<String> = null;

  public function new(x:Float, y:Float)
  {
    super(x, y);

    this.char = '';

    this.makeGraphic(32, 32, 0x00000000);
    this.antialiasing = false;
    this.active = false;
  }

  public function setCharacter(char:String):Void
  {
    var characterData = CharacterDataParser.fetchCharacterData(char);
    var healthIconData = characterData?.healthIcon;
    var iconId:String = healthIconData?.id ?? char;
    var modFolder:Null<String> = healthIconData?.modFolder;
    if (this.char == char && loadedIconId == iconId && loadedIconModFolder == modFolder)
    {
      this.visible = true;
      return;
    }

    var psychAtlas = modFolder == null ? null : PsychModHandler.loadPsychIconAtlas(modFolder, iconId);
    var psychGraphic = modFolder == null || psychAtlas != null ? null : PsychModHandler.loadPsychIconGraphic(modFolder, iconId);
    var baseLibrary:String = 'preload';

    if (modFolder != null && psychAtlas == null && psychGraphic == null)
    {
      var baseIconPath:Null<String> = Paths.resolveBaseCharacterIcon(iconId);
      if (baseIconPath == null)
      {
        trace(' WARNING '.warning() + ' Character ${char} has no health icon in its owning mod "$modFolder" or the base game.');
        this.visible = false;
        return;
      }

      baseLibrary = Paths.getLibrary(baseIconPath);
      iconId = Paths.stripLibrary(baseIconPath);
    }

    // V-Slice and Psych Engine name their icons differently; `resolveCharacterIcon` handles both.
    var resolved:Null<String> = modFolder == null ? Paths.resolveCharacterIcon(iconId) : null;
    if (modFolder != null) resolved = iconId;

    // `resolveCharacterIcon` 返回的是**裸 key**（`freeplay/icons/bfpixel` / `icons/icon-bf`），
    // 用它配 `preload` 加载就等于查 Polymod 的合并池：别的模组放一张同名 `bfpixel.png` 就能把
    // 原版角色的脸顶掉 —— 这才是「原版同名角色变成 mod 里的」真正来源。`vanillaicons` 独立库里
    // 有这个 key 时，把加载源钉死在那儿。
    if (modFolder == null && resolved != null && Paths.hasBaseIconKey(resolved)) baseLibrary = Paths.VANILLA_ICON_LIBRARY;

    // 老分支可能返回带库前缀的 `preload:icons/icon-bf`；拆开，别把前缀拼进文件名里。
    if (resolved != null && resolved.indexOf(':') > 0)
    {
      baseLibrary = Paths.getLibrary(resolved);
      resolved = Paths.stripLibrary(resolved);
    }

    if (modFolder == null && resolved == null)
    {
      trace(' WARNING '.warning() + ' Character ${char} has no freeplay icon.');
      this.visible = false;
      return;
    }

    var resolvedPath:String = resolved ?? '';

    this.visible = true;
    this.char = char; // if we went past this its safe to assume the icon exists so we can assign it
    loadedIconId = iconId;
    loadedIconModFolder = modFolder;

    var isAnimated = psychAtlas != null
      || (resolvedPath.length > 0 && Assets.exists(Paths.file('images/$resolvedPath.xml', openfl.utils.AssetType.TEXT, baseLibrary)));

    if (isAnimated)
    {
      this.frames = psychAtlas ?? Paths.getSparrowAtlas(resolvedPath, baseLibrary);
    }
    else
    {
      if (psychGraphic != null)
        this.loadGraphic(psychGraphic);
      else
        this.loadGraphic(Paths.image(resolvedPath, baseLibrary));

      // Legacy health icons (every Psych Engine mod icon, plus V-Slice's own `icon-bf`) are two
      // square frames stitched horizontally, one image 300x150: healthy on the left, losing on the
      // right. `HealthIcon` slices that sheet at 150x150; loading it here as a single frame draws
      // both states squashed together in the freeplay capsule. When the sheet is wider than it is
      // tall, reload it sliced into square frames and park on the first (healthy) one.
      // After a single-frame `loadGraphic`, the sprite's width/height equal the bitmap's.
      var sheetWidth:Int = Std.int(this.width);
      var sheetHeight:Int = Std.int(this.height);
      if (sheetHeight > 0 && sheetWidth >= Std.int(sheetHeight * 1.5))
      {
        if (psychGraphic != null)
          this.loadGraphic(psychGraphic, true, sheetHeight, sheetHeight);
        else
          this.loadGraphic(Paths.image(resolvedPath, baseLibrary), true, sheetHeight, sheetHeight);
      }
    }

    if (resolvedPath.startsWith('icons/') || modFolder != null)
    {
      // Drawing a Psych icon at upstream's flat 2x is what makes it swallow the capsule: a
      // 300x150 sheet becomes 600x300 (the capsule is only 585x131) and a 512x512 one becomes
      // 1024x1024. Derive the scale from the art's own height so every mod's icon lands in the
      // same slot no matter what resolution it was exported at.
      final sourceHeight:Float = Math.max(this.frameHeight, 1);
      final iconScale:Float = PSYCH_ICON_HEIGHT / sourceHeight;
      this.scale.set(iconScale, iconScale);

      // Park the pivot at the sprite's top-left, then do the horizontal shift with `offset`.
      // `offset` is honoured by both of Flixel's draw paths, whereas `origin` is ignored by the
      // simple one (the path a scale of exactly 1 takes), so this keeps the placement identical
      // for art that happens to already be `PSYCH_ICON_HEIGHT` tall.
      this.origin.set(0, 0);
      this.offset.set(PSYCH_ICON_INSET, 0);
    }
    else
    {
      this.scale.x = this.scale.y = 2;

      // TODO: Move this to JSON later!! (This code pisses me off) - Abnormal
      switch (char)
      {
        case 'parents-christmas':
          this.origin.x = 140;
        case 'sserafim-kazuha':
          this.origin.x = 195;
        default:
          this.origin.x = 100;
      }
    }

    if (isAnimated)
    {
      this.active = true;
      this.animation.addByPrefix('idle', 'idle0', 10, true);
      this.animation.addByPrefix('confirm', 'confirm0', 10, false);
      this.animation.addByPrefix('confirm-hold', 'confirm-hold0', 10, true);

      this.animation.onFinish.add(function(name:String):Void
      {
        if (name == 'confirm') this.animation.play('confirm-hold');
      });

      this.animation.play('idle');
    }
  }
}
