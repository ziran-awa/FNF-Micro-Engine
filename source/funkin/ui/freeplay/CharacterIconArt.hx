package funkin.ui.freeplay;

import flixel.FlxG;
import flixel.graphics.FlxGraphic;
import flixel.graphics.frames.FlxAtlasFrames;
import flixel.graphics.frames.FlxFrame;
import funkin.Paths;
import funkin.data.character.CharacterData.CharacterDataParser;
import funkin.modding.PsychModHandler;
import openfl.display.BitmapData;
import openfl.geom.Point;
import openfl.geom.Rectangle;

/**
 * 角色图标的位图工厂。
 *
 * 三套布局都认：
 * - Psych 模组：`<mod>/images/icon-<角色id>.png`（含图集 xml），走
 *   `CharacterData.getCharPixelIconAsset()` —— 它会按「角色归属于哪个模组」去那个模组里取图，
 *   避免不同模组同名图标互相顶掉。
 * - V-Slice：`images/icons/icon-<id>.png`，通常是 300×150 的两帧横排。
 * - 像素图集：`freeplay/icons/<id>pixel.png`，32×32。
 *
 * 取出来的是**第一帧**（待机态），并按角色 id 缓存。同一张图还会顺手算出主色调。
 *
 * 配色优先级见 {@link getColor}：Psych 角色 JSON 的 `healthbar_colors` → 图标主色 →
 * 玩家绿 / 对手红。前两个都是作者自己的选择，最后一个只是兜底。
 *
 * 缓存里的图都 `persist = true`：`FunkinMemory.purgeTextureCache()` 在切 State 时会清掉
 * 没人引用的贴图，不钉住的话第二次进 Freeplay 会拿到 Destroyed 的图。
 */
class CharacterIconArt
{
  /** 没有角色信息（随机曲目）时用的中性色。 */
  public static final DEFAULT_ACCENT:Int = 0xFF3F7BFF;

  /** 玩家位兜底色（Psych 默认的绿色）。 */
  public static final PLAYER_ACCENT:Int = 0xFF66FF33;

  /** 对手位兜底色。 */
  public static final OPPONENT_ACCENT:Int = 0xFFFF4444;

  /** 没有任何可用颜色时退回的角色。 */
  static inline final FALLBACK_CHARACTER:String = 'dad';

  static var frameCache:Map<String, FlxGraphic> = new Map<String, FlxGraphic>();

  /** 图标主色缓存，`-1` 表示「取自像素失败」。 */
  static var colorCache:Map<String, Int> = new Map<String, Int>();

  static var missingCache:Map<String, Bool> = new Map<String, Bool>();

  /**
   * 取角色图标的第一帧。
   *
   * 解析顺序（**mod 归属优先于「谁先被 Polymod 合并」**）：
   *
   * `psych:<mod>/<name>`（角色自带归属）：
   * 1. 角色数据 —— 读该角色的 `healthIcon.id` / `healthIcon.modFolder`，取模组自己的图，再回退游戏包；
   * 2. 按角色名找那个模组的 `icon-<名字>`；3. 游戏包的同名图标。
   *
   * 裸角色名（原版角色 / V-Slice 角色 / 周 JSON 里的 icon 名）：
   * 1. 游戏包里的同名图标（`assets/images/icons/icon-<名字>.png`，绕开合并池）——
   *    **原版角色锁死原版**，模组里同名的 `icon-bf.png` 不会顶掉它；
   * 2. 游戏包没有这个名字，才去这首歌所属的 `modFolder` 里找同名图标；
   * 3. 角色数据（唯一归属的模组 / V-Slice 的 `icons/`）。
   *
   * 最后两条是所有情况共用的退路：按文件名猜（老式放在 `images/` 根的 `icon-*`）、
   * V-Slice 的 32×32 像素图集。
   *
   * @param charId 角色 id（`bf` / `psych:Akage/miku` / `dad-christmas` …）
   * @param modFolder 这首歌所属的 mod 目录名，给裸角色名当归属上下文；原版歌传 `null`。
   * @return 单帧位图；找不到资源时返回 `null`。
   */
  public static function getFrame(charId:Null<String>, ?modFolder:Null<String> = null):Null<FlxGraphic>
  {
    if (charId == null || charId.length == 0) return null;

    final id:String = charId;
    final name:String = PsychModHandler.psychCharacterNameFromId(id);

    // 角色 id 自己带 `psych:<mod>/` 时，它就是最准的归属；否则才用「当前歌曲的 mod」。
    final ownerMod:Null<String> = psychOwnerMod(id) ?? ((modFolder != null && modFolder.length > 0) ? modFolder : null);

    // 缓存要带 mod：同一个 `bf` 在不同模组里是不同的图。
    final cacheKey:String = (ownerMod == null ? '' : ownerMod.toLowerCase() + '@/') + id;

    final cached:Null<FlxGraphic> = frameCache.get(cacheKey);
    if (cached != null && !cached.isDestroyed) return cached;

    if (missingCache.get(cacheKey) == true) return null;

    // 1~3. 先按「归属」找，绝不先走 Polymod 的合并池（那里谁先谁赢，同名的图标会串模组）。
    final isPsychId:Bool = PsychModHandler.psychCharacterKeyFromId(id) != null;

    var result:Null<FlxGraphic> = null;

    if (isPsychId)
    {
      // `psych:<mod>/<name>` 自带归属，角色数据里还有作者写的 `healthIcon.id`（图标名不一定
      // 等于角色名，比如 `miku-3`）和 `healthIcon.modFolder` —— 这条路最准，也自带 base 回退。
      result = frameFromCharacterData(id);

      if (result == null && ownerMod != null) result = frameFromMod(ownerMod, name);
      if (result == null) result = frameFromBase(name);
    }
    else
    {
      // 裸角色名（原版角色、V-Slice 角色、Psych 周 JSON 里写的 icon 名）没有归属信息。
      //
      // **先查游戏包自带**：`bf` / `gf` / `dad` 这些原版角色的脸必须永远是原版的，即使这首歌
      // 来自一个也放了 `icon-bf.png` 的模组 —— 那是「覆盖」，会让原版角色顶着别人的脸出场。
      // 游戏包没有这个名字，才说明它是模组自带的角色（`miku`、`qt` …），这时才去这首歌的模组里取。
      result = frameFromBase(name);
      if (result == null && ownerMod != null) result = frameFromMod(ownerMod, name);

      // 游戏包也没有这个角色（模组自带的 V-Slice 角色），再回到角色数据：
      // 它会按「唯一归属的 mod」或 V-Slice 的 `icons/` 去找。
      if (result == null) result = frameFromCharacterData(id);
    }

    // 3.5 角色 JSON 的 `healthicon`。
    //
    // 谱面 / 周 JSON / lua 里写下来的经常只是**角色名**（`guardian`），而作者给这个角色画的图标
    // 可能叫别的名字（`guardian-pixel`）。Psych 自己就是读角色 JSON 的 `healthicon` 来决定画哪张，
    // 所以按角色名找不到图时，必须去 `<mod>/characters/<名字>.json` 问一句再放弃 ——
    // 否则模组里明明有图，Freeplay 还是会显示成空白 / 退回原版。
    if (result == null && ownerMod != null)
    {
      final healthIcon:Null<String> = PsychModHandler.readPsychHealthIcon(id, ownerMod);
      if (healthIcon != null && healthIcon.length > 0 && healthIcon != name)
      {
        result = frameFromMod(ownerMod, healthIcon);
        if (result == null) result = frameFromBase(healthIcon);
      }
    }

    // 4. 猜路径（老式模组把 `icon-xxx.png` 直接放在 `images/` 根）。
    if (result == null) result = frameFromAssetKeys(id, highResKeys(id));

    // 5. 最后才是 V-Slice 的像素图集。
    if (result == null) result = frameFromAssetKeys(id, pixelKeys(id));

    if (result == null)
    {
      missingCache.set(cacheKey, true);
      return null;
    }

    frameCache.set(cacheKey, result);
    return result;
  }

  /**
   * V-Slice 那套 **freeplay 专用小图标**：`images/freeplay/icons/<名字>pixel.png` + 同名 `.xml`。
   *
   * 和 {@link getFrame} 的 `images/icons/icon-<名字>.png`（血条 / 胶囊用的 health icon）是**两套素材**：
   * V-Slice 自己的 freeplay 画的是这一套精灵图，帧名是 `idle0001` / `confirm0001` 这种。
   * 取的是 `idle*` 的第一帧（没有就取第 0 帧），再按帧矩形裁出来。
   *
   * 找不到时返回 `null`，调用方可以继续退回 {@link getFrame}。
   *
   * @param charId 角色 id（`bf` / `sky` / `psych:<mod>/<name>`）。
   */
  public static function getFreeplaySpriteIcon(charId:Null<String>):Null<FlxGraphic>
  {
    if (charId == null || charId.length == 0) return null;

    for (key in spriteIconKeys(charId))
    {
      final cacheKey:String = 'sprite@$key';
      final cached:Null<FlxGraphic> = frameCache.get(cacheKey);
      if (cached != null && !cached.isDestroyed) return cached;

      try
      {
        final imageAsset:String = Paths.image(key);
        if (!openfl.utils.Assets.exists(imageAsset)) continue;

        // 有 xml 就走图集：像素图的帧尺寸和整张图的高度并不相等
        // （`bfpixel` 是 42×28 的帧塞在 119×56 的画布里），按「宽是高的整数倍」硬切会切歪。
        final xmlAsset:String = Paths.file('images/$key.xml');
        if (openfl.utils.Assets.exists(xmlAsset))
        {
          final atlas:Null<FlxAtlasFrames> = Paths.getSparrowAtlas(key);
          final frame:Null<FlxFrame> = atlas == null ? null : pickIdleFrame(atlas);
          if (frame != null)
          {
            final fromAtlas:Null<FlxGraphic> = graphicFromFrame(frame, cacheKey);
            if (fromAtlas != null)
            {
              fromAtlas.persist = true;
              frameCache.set(cacheKey, fromAtlas);
              return fromAtlas;
            }
          }
        }

        // 没有 xml：整张图当一帧（内部再按「宽是高的整数倍」试着裁）。
        final source:Null<FlxGraphic> = FlxG.bitmap.add(imageAsset);
        if (source == null || source.bitmap == null) continue;

        final graphic:Null<FlxGraphic> = cacheGraphic(source.bitmap, cacheKey);
        if (graphic != null)
        {
          graphic.persist = true;
          frameCache.set(cacheKey, graphic);
          return graphic;
        }
      }
      catch (e:Dynamic)
      {
        trace('[CharacterIconArt] 读取 V-Slice 小图标失败 ($key): $e');
      }
    }

    return null;
  }

  /** `images/freeplay/icons/<名字>pixel` 的候选 key（含 `-` 变体退回主 id）。 */
  static function spriteIconKeys(charId:String):Array<String>
  {
    final name:String = PsychModHandler.psychCharacterNameFromId(charId);
    final keys:Array<String> = [];

    keys.push('freeplay/icons/${name}pixel');
    if (name != charId) keys.push('freeplay/icons/${charId}pixel');

    final dash:Int = charId.indexOf('-');
    if (dash > 0) keys.push('freeplay/icons/${charId.substr(0, dash)}pixel');

    final nameDash:Int = name.indexOf('-');
    if (nameDash > 0) keys.push('freeplay/icons/${name.substr(0, nameDash)}pixel');

    return keys;
  }

  /** 图集里的待机帧（`idle0001` 这种帧名），没有就取第一帧。 */
  static function pickIdleFrame(atlas:FlxAtlasFrames):Null<FlxFrame>
  {
    final frames:Null<Array<FlxFrame>> = atlas.frames;
    if (frames == null || frames.length == 0) return null;

    for (frame in frames)
    {
      if (frame == null || frame.name == null) continue;
      if (frame.name.startsWith('idle')) return frame;
    }

    return frames[0];
  }

  /**
   * `psych:<mod>/<name>` → `<mod>`；不是这种 id 时返回 `null`。
   */
  static function psychOwnerMod(charId:String):Null<String>
  {
    final key:Null<String> = PsychModHandler.psychCharacterKeyFromId(charId);
    if (key == null) return null;

    final slash:Int = key.indexOf('/');
    if (slash <= 0) return null;

    return key.substr(0, slash);
  }

  /**
   * 读指定模组自己的图标（`images/icons/icon-<名字>.png`，含图集 xml）。
   */
  static function frameFromMod(modFolder:String, name:String):Null<FlxGraphic>
  {
    try
    {
      final frame:Null<FlxFrame> = PsychModHandler.loadModIconFrame(modFolder, name);
      if (frame == null) return null;

      return graphicFromFrame(frame, 'mod:$modFolder:$name');
    }
    catch (e:Dynamic)
    {
      trace('[CharacterIconArt] 读取模组图标失败 ($modFolder/$name): $e');
      return null;
    }
  }

  /**
   * 读游戏包自己的图标（跳过 mods，避免别的模组同名图顶替）。
   */
  static function frameFromBase(name:String):Null<FlxGraphic>
  {
    try
    {
      final frame:Null<FlxFrame> = PsychModHandler.loadBaseIconFrame(name);
      if (frame == null) return null;

      return graphicFromFrame(frame, 'base:$name');
    }
    catch (e:Dynamic)
    {
      trace('[CharacterIconArt] 读取原版图标失败 ($name): $e');
      return null;
    }
  }

  /**
   * 取角色配色。
   *
   * 顺序：
   * 1. Psych 角色 JSON 的 `healthbar_colors` —— 作者亲手定的颜色，最准；
   * 2. 图标像素的主色（V-Slice 角色没有血量色，只能从图里提）；
   * 3. 兜底：玩家绿、对手红（Psych 的默认血条色）。
   *
   * @param charId 角色 id。
   * @param isPlayer 这个角色是不是玩家位，只影响第 3 步的兜底色。
   * @param modFolder 这首歌所属的 mod 目录名；裸角色名要靠它判断该读哪个模组的图标。
   */
  public static function getColor(charId:Null<String>, ?isPlayer:Bool = false, ?modFolder:Null<String> = null):Int
  {
    if (charId == null || charId.length == 0) return DEFAULT_ACCENT;

    // 图标可能来自哪个模组，血量色就得在哪个模组里找（同名角色在不同模组里颜色可以不同）。
    // 但原版角色（游戏包自带这张脸）的血量色也只能取原版的 —— 否则 `bf` 会拿到模组给
    // 自己那只 bf 定的颜色，和原版图标对不上。
    final baseOwned:Bool = psychOwnerMod(charId) == null && Paths.hasBaseCharacterIcon(PsychModHandler.psychCharacterNameFromId(charId));

    final ownerMod:Null<String> = psychOwnerMod(charId) ?? ((baseOwned || modFolder == null || modFolder.length == 0) ? null : modFolder);

    final health:Null<Int> = PsychModHandler.readPsychHealthColor(charId, ownerMod);
    if (health != null) return health;

    final colorKey:String = (ownerMod == null ? '' : ownerMod.toLowerCase() + '@/') + charId;

    final cached:Null<Int> = colorCache.get(colorKey);
    if (cached != null && cached >= 0) return cached;

    var dominant:Int = -1;

    if (cached == null)
    {
      final frame:Null<FlxGraphic> = getFrame(charId, ownerMod);
      if (frame != null && frame.bitmap != null) dominant = dominantColor(frame.bitmap);
      colorCache.set(colorKey, dominant);
    }

    if (dominant >= 0) return dominant;

    return isPlayer ? PLAYER_ACCENT : OPPONENT_ACCENT;
  }

  /**
   * 走角色数据取图标：Psych 模组的图标、被模组独占的图标、带 xml 的图集都归这条路管。
   */
  static function frameFromCharacterData(charId:String):Null<FlxGraphic>
  {
    try
    {
      final frame:Null<FlxFrame> = CharacterDataParser.getCharPixelIconAsset(charId);
      if (frame == null) return null;

      return graphicFromFrame(frame, charId);
    }
    catch (e:Dynamic)
    {
      trace('[CharacterIconArt] 读取角色图标失败 ($charId): $e');
      return null;
    }
  }

  /**
   * 把 `FlxFrame` 变成独立的单帧贴图。
   *
   * 直接按帧在源图里的矩形裁，绕开 `frame.paint()` 的偏移处理：图标图集（xml）的帧经常
   * 带 offset，走 paint 会画到边界外面去。
   */
  static function graphicFromFrame(frame:FlxFrame, key:String):Null<FlxGraphic>
  {
    final parent:Null<FlxGraphic> = frame.parent;
    if (parent == null || parent.bitmap == null) return null;

    final rect = frame.frame;
    final sourceWidth:Int = Std.int(rect.width);
    final sourceHeight:Int = Std.int(rect.height);
    if (sourceWidth <= 0 || sourceHeight <= 0) return null;

    final sheet:BitmapData = new BitmapData(sourceWidth, sourceHeight, true, 0x00000000);
    sheet.copyPixels(parent.bitmap, new Rectangle(rect.x, rect.y, sourceWidth, sourceHeight), new Point(0, 0));

    return cacheGraphic(sheet, key);
  }

  /**
   * 按文件名猜路径（角色数据缺失、或按名字直接放图的老式模组）。
   */
  static function frameFromAssetKeys(charId:String, keys:Array<String>):Null<FlxGraphic>
  {
    for (candidate in keys)
    {
      if (!Assets.exists(Paths.image(candidate))) continue;

      try
      {
        final source:Null<FlxGraphic> = FlxG.bitmap.add(Paths.image(candidate));
        if (source == null || source.bitmap == null) continue;

        return cacheGraphic(source.bitmap, candidate);
      }
      catch (e:Dynamic)
      {
        trace('[CharacterIconArt] 读取角色图标失败 ($candidate): $e');
      }
    }

    return null;
  }

  /** 高清图标的候选 key（150×150 那一档）。 */
  static function highResKeys(charId:String):Array<String>
  {
    final keys:Array<String> = [];

    // Psych 图标没有 `icons/` 目录，直接躺在模组的 `images/` 里（合并后的 `assets/images`）。
    final name:String = PsychModHandler.psychCharacterNameFromId(charId);
    keys.push('icon-$name');
    keys.push('icons/icon-$charId');

    // `dad-christmas` / `monster-christmas` 这类变体：全名没有就退回主 id。
    final dash:Int = charId.indexOf('-');
    if (dash > 0) keys.push('icons/icon-' + charId.substr(0, dash));

    final nameDash:Int = name.indexOf('-');
    if (nameDash > 0) keys.push('icon-' + name.substr(0, nameDash));

    return keys;
  }

  /** V-Slice 的 32×32 像素图集。 */
  static function pixelKeys(charId:String):Array<String>
  {
    final keys:Array<String> = ['freeplay/icons/${charId}pixel'];

    final dash:Int = charId.indexOf('-');
    if (dash > 0) keys.push('freeplay/icons/${charId.substr(0, dash)}pixel');

    return keys;
  }

  /**
   * 把整张贴图的第一帧裁出来并缓存。
   *
   * 帧宽度的判断和 `HealthIcon.legacyFrameSize()` 一致：宽度是高度的整数倍时，
   * 高度就是帧边长（300×150 的两帧图集）；否则整张图当成一帧。
   */
  static function cacheGraphic(sheet:BitmapData, key:String):Null<FlxGraphic>
  {
    final cacheKey:String = 'freeplay:charIcon:$key';

    final existing:Null<FlxGraphic> = FlxG.bitmap.get(cacheKey);
    if (existing != null && !existing.isDestroyed) return existing;

    final frameWidth:Int = firstFrameWidth(sheet);

    final cropped:BitmapData = new BitmapData(frameWidth, sheet.height, true, 0x00000000);
    cropped.copyPixels(sheet, new Rectangle(0, 0, frameWidth, sheet.height), new Point(0, 0));

    final graphic:Null<FlxGraphic> = FlxG.bitmap.add(cropped, false, cacheKey);
    if (graphic == null) return null;

    graphic.persist = true;

    return graphic;
  }

  static function firstFrameWidth(sheet:BitmapData):Int
  {
    if (sheet.width <= 0 || sheet.height <= 0) return sheet.width;

    // 横排多帧：宽是高的整数倍。
    if (sheet.width > sheet.height && sheet.width % sheet.height == 0) return sheet.height;

    return sheet.width;
  }

  /**
   * 算图标主色。
   *
   * 直接照搬 source-nf 那种「数最多的像素色」会得到黑色 —— 图标有一整圈描边。
   * 这里先丢掉过暗/过亮的像素，再把颜色量化成 16 级一档去投票，最后把胜出的颜色提亮一点，
   * 免得深色角色的背景压得太死。
   */
  static function dominantColor(bitmap:BitmapData):Int
  {
    final step:Int = Std.int(Math.max(1, Math.min(bitmap.width, bitmap.height) / 32));

    final counts:Map<Int, Int> = new Map<Int, Int>();
    final sums:Map<Int, {r:Int, g:Int, b:Int}> = new Map<Int, {r:Int, g:Int, b:Int}>();

    var y:Int = 0;
    while (y < bitmap.height)
    {
      var x:Int = 0;
      while (x < bitmap.width)
      {
        final argb:Int = bitmap.getPixel32(x, y);
        final alpha:Int = (argb >>> 24) & 0xFF;

        if (alpha >= 128)
        {
          final r:Int = (argb >> 16) & 0xFF;
          final g:Int = (argb >> 8) & 0xFF;
          final b:Int = argb & 0xFF;
          final luminance:Float = 0.299 * r + 0.587 * g + 0.114 * b;

          // 黑色描边、纯白高光都不代表角色配色。
          if (luminance >= 42 && luminance <= 232)
          {
            final bucket:Int = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4);
            final current:Null<Int> = counts.get(bucket);
            counts.set(bucket, (current == null ? 0 : current) + 1);

            final sum:Null<{r:Int, g:Int, b:Int}> = sums.get(bucket);
            if (sum == null) sums.set(bucket, {r: r, g: g, b: b});
            else
            {
              sum.r += r;
              sum.g += g;
              sum.b += b;
            }
          }
        }

        x += step;
      }

      y += step;
    }

    var bestBucket:Int = -1;
    var bestCount:Int = 0;

    for (bucket in counts.keys())
    {
      final count:Int = counts.get(bucket) ?? 0;
      if (count > bestCount)
      {
        bestCount = count;
        bestBucket = bucket;
      }
    }

    if (bestBucket < 0 || bestCount <= 0) return -1;

    final sum:{r:Int, g:Int, b:Int} = sums.get(bestBucket) ?? {r: 0, g: 0, b: 0};

    var r:Int = Std.int(sum.r / bestCount);
    var g:Int = Std.int(sum.g / bestCount);
    var b:Int = Std.int(sum.b / bestCount);

    // 提亮 22%，深色角色（spooky、怪物那类）染出来的背景才不至于一片黑。
    r = Std.int(r + (255 - r) * 0.22);
    g = Std.int(g + (255 - g) * 0.22);
    b = Std.int(b + (255 - b) * 0.22);

    return (r << 16) | (g << 8) | b;
  }
}
