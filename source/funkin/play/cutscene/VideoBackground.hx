package funkin.play.cutscene;

import flixel.FlxG;
import flixel.FlxSprite;
import funkin.modding.psych.PsychMods;
import funkin.play.PlayState;
import funkin.play.character.BaseCharacter;
import funkin.play.stage.Stage;
#if hxvlc
import funkin.graphics.video.FunkinVideoSprite;
#end

/**
 * 视频当**背景**（不是过场）。
 *
 * 与 `VideoCutscene` 的区别是这套逻辑完全不带「过场状态机」：
 *
 * | | `VideoCutscene`（Psych 的 `startVideo`） | `VideoBackground`（本类） |
 * |---|---|---|
 * | 相机 | `camOther`，盖住整个画面 | 游戏相机（跟舞台一起被镜头缩放） |
 * | 遮黑 / 隐藏 HUD | 有（`isInCutscene = true`） | 没有 |
 * | 播完 | 起倒计时 / 结束歌曲 | 循环（默认）或停在最后一帧 |
 * | 音轨 | 正常出声 | 默认**静音**（背景不该和歌曲撞车） |
 * | 层级 | 永远在最上层 | 进 `Stage` 群组，按 `zIndex` 排在角色后面 |
 *
 * Lua 侧对应 `setVideoBackground()` / `clearVideoBackground()` / `setVideoBackgroundOption()`，
 * HScript 侧是 `game.setVideoBackground(...)`（`PlayState` 上的同名方法）。
 *
 * 只支持 hxvlc（桌面 / 安卓）。没有视频能力的 target 上 `play()` 返回 `false`，脚本可以据此降级。
 */
class VideoBackground
{
  /** 默认层级：比舞台道具和角色（0 / 100 / 200 / 300）都低，排在最后面画。 */
  public static final DEFAULT_Z_INDEX:Int = -100000;

  /** 与 `PsychLuaApi.PSYCH_VIDEO_EXTENSIONS` 同一份清单：路径没写扩展名时按顺序试。 */
  public static final VIDEO_EXTENSIONS:Array<String> = ['.mp4', '.webm', '.mkv', '.avi', '.mov'];

  #if hxvlc
  static var video:Null<FunkinVideoSprite> = null;
  #end

  /** 当前视频精灵（`FlxVideoSprite`），给 `setProperty('videoBackground.alpha', …)` 这类路径用。 */
  static var sprite:Null<FlxSprite> = null;

  /**
   * 把视频从它所在的容器里摘掉的闭包。必须是**加它的同一个**容器，否则 `remove()` 摘不掉
   * （角色和脚本精灵都住在 `Stage` 里，视频也一起住，才能按 zIndex 排到角色后面）。
   *
   * 用闭包而不是「存一个 group 引用 + 判断类型」：`Stage` 是 `FlxSpriteGroup`（父类是
   * `FlxSprite`，**不是** `FlxGroup`），两种容器的 `remove` 签名也不同，闭包让它们在
   * `play()` 里各自定型，销毁时不用再判断。
   */
  static var removeFromOwner:Null<Void->Void> = null;

  static var settings:VideoBackgroundOptions = null;

  /**
   * 被我们藏起来的舞台道具（`hideStage`）。销毁时按这张表恢复，别把 mod 的舞台永久搞黑。
   * **不会**动角色：角色和道具同住 `Stage` 群组，藏错一个就没法玩了。
   */
  static var hiddenProps:Array<FlxSprite> = [];

  /** 视频原生尺寸，`onFormatSetup` 之后才知道。 */
  static var nativeWidth:Float = 0;
  static var nativeHeight:Float = 0;

  /**
   * 当前背景视频的精灵，没有则 `null`。
   */
  public static function currentSprite():Null<FlxSprite>
  {
    return sprite;
  }

  public static function isActive():Bool
  {
    return sprite != null;
  }

  /**
   * 把一段视频铺到舞台背景上（替换掉正在播的那一个）。
   *
   * @param filePath 绝对路径，或 mod 内的相对路径（`videos/bg.mp4` / `bg.mp4` / `bg`）。
   * @param options 见 {@link VideoBackgroundOptions}；省略时全用默认值。
   * @return 是否真的开始播了（找不到文件 / 平台没有 hxvlc 时返回 `false`）。
   */
  public static function play(filePath:String, ?options:VideoBackgroundOptions):Bool
  {
    #if hxvlc
    final playState:Null<PlayState> = PlayState.instance;
    if (playState == null) return false;

    final resolved:Null<String> = resolvePath(filePath);
    if (resolved == null) return false;

    // Psych 的语义：开新的先杀旧的，否则会漏一个 hxvlc 播放器和一块纹理。
    destroy();

    final opts:VideoBackgroundOptions = options == null ? {} : options;
    settings = opts;

    final created:FunkinVideoSprite = new FunkinVideoSprite(0, 0);
    video = created;
    sprite = created;

    // `visible` 先关掉：纹理要等 `onFormatSetup` 才建好，在那之前每帧走绘制分支既浪费，
    // 也可能在纹理未就绪时撞 GL（那是没有 Haxe 栈的原生崩溃，`VideoCutscene` 踩过）。
    created.visible = false;
    created.active = false;

    created.bitmap.onFormatSetup.add(function():Void
    {
      if (video == null || video.bitmap == null || video.bitmap.bitmapData == null) return;

      nativeWidth = video.bitmap.bitmapData.width;
      nativeHeight = video.bitmap.bitmapData.height;

      applyLayout();

      // 音量必须在播放器起来之后设：`FlxInternalVideo.volume` 走的是 alSource，
      // load 之前那个 source 还没建。
      setVolumeInternal(volumeOption());

      video.visible = !(opts.paused == true);
      created.active = true;
    });

    created.bitmap.onEncounteredError.add(function(msg:String):Void
    {
      // 解码失败别把整首歌拖死：丢到 log 里，把背景清掉，舞台回到原来的样子。
      trace('VideoBackground: playback error ($msg)');
      // 不能在 dispatch 里直接销毁：那会把正在派发事件的播放器（连同 C++ 侧的媒体句柄）
      // 在回调栈上拆掉。等下一帧，让它自己的派发先退出。
      flixel.util.FlxTimer.wait(0, function():Void destroy());
    });

    created.bitmap.onEndReached.add(function():Void
    {
      if (video == null || video.bitmap == null) return;

      if (settings != null && settings.loop == false)
      {
        // 不循环就停在最后一帧，别去动 `cutsceneType`、也别结束歌曲 —— 它只是背景。
        video.pause();
        video.bitmap.time = video.bitmap.length;
        return;
      }

      video.bitmap.time = 0;
      video.resume();
    });

    final loadOptions:Array<String> = [];

    // 背景默认不吃音轨：省一路解码，也不会跟歌曲/人声抢声音。
    // 需要声音的 mod 用 `{audio = true, volume = 0.6}`。
    if (opts.audio != true) loadOptions.push(':no-audio');

    if (!created.load(resolved, loadOptions))
    {
      trace('VideoBackground: failed to load $resolved');
      destroy();
      return false;
    }

    created.zIndex = opts.zIndex == null ? DEFAULT_Z_INDEX : opts.zIndex;
    created.alpha = opts.alpha == null ? 1.0 : opts.alpha;
    created.scrollFactor.set(opts.scrollX == null ? 0.0 : opts.scrollX, opts.scrollY == null ? 0.0 : opts.scrollY);

    // 和角色住同一个群组，才会被 `Stage.refresh()` 按 zIndex 排到角色后面。
    // 摘除时用 `splice = false`：销毁统一由 `destroy()` 做一次，让 `remove(…, true)`
    // 顺手再 destroy 一遍就是双重销毁（FlxSprite 的 `destroy()` 不是为重复调用设计的）。
    final stage = playState.currentStage;
    if (stage != null)
    {
      stage.add(created);
      removeFromOwner = function():Void
      {
        stage.remove(created, false);
      };
    }
    else
    {
      playState.add(created);
      removeFromOwner = function():Void
      {
        playState.remove(created, false);
      };
    }

    // `Stage.preAdd` 会把舞台的相机塞给新成员；这里显式盖成脚本要的那台。
    applyCameraOption(opts.camera);
    created.zIndex = opts.zIndex == null ? DEFAULT_Z_INDEX : opts.zIndex;

    if (stage != null) stage.refresh();

    // 视频排在最底层，而 V-Slice / Psych 舞台的背景图是 zIndex 0~300 的道具，会**盖住**它。
    // 想真的「视频当背景」，默认就得把舞台自己的道具收起来（角色不动）；`{hideStage = false}`
    // 可以关掉这条，用在「只在舞台边上加一块视频屏」这类场景。
    if (opts.hideStage != false) hideStageProps();

    if (opts.paused != true) created.play();

    if (opts.rate != null && created.bitmap != null) created.bitmap.rate = opts.rate;

    return true;
    #else
    trace('VideoBackground: video playback is not available on this target.');
    return false;
    #end
  }

  /**
   * 把当前背景视频销毁并从舞台上摘掉。没有视频时是空操作。
   */
  public static function destroy():Void
  {
    #if hxvlc
    final current:Null<FunkinVideoSprite> = video;
    video = null;
    sprite = null;

    if (current != null)
    {
      // 这里**不要** `onEndReached.removeAll()` 之类：错误回调 `onEncounteredError` 里就会走到
      // 本函数，而 lime 的 `Event.removeAll()` 是 `splice(0, len)`，正在 dispatch 的循环会被
      // 就地截断（下一个下标读到 null）。所有回调开头都先判 `video == null`，销毁后自然不会
      // 再动任何东西；`current.destroy()` 连同 bitmap 一起释放，也不会再有事件。
      current.stop();

      if (removeFromOwner != null)
      {
        removeFromOwner();
        removeFromOwner = null;
      }

      current.destroy();
    }
    #end

    sprite = null;
    removeFromOwner = null;
    settings = null;
    nativeWidth = 0;
    nativeHeight = 0;
    restoreStageProps();
  }

  /**
   * 把舞台道具藏起来，只留角色和这块视频。
   */
  static function hideStageProps():Void
  {
    final stage:Null<Stage> = PlayState.instance?.currentStage;
    if (stage == null) return;

    hiddenProps = [];

    stage.forEach(function(child:FlxSprite):Void
    {
      if (child == null || child == sprite) return;
      // 角色跟道具住在同一个群组里，藏道具顺手把角色藏了就没法玩了。
      if (Std.isOfType(child, BaseCharacter)) return;
      if (!child.visible) return;

      child.visible = false;
      hiddenProps.push(child);
    });
  }

  /**
   * 恢复 {@link hideStageProps} 藏起来的那些道具。只恢复我们藏过的，舞台上原本就不可见的
   * 东西保持原样。
   */
  static function restoreStageProps():Void
  {
    for (child in hiddenProps)
    {
      if (child != null) child.visible = true;
    }
    hiddenProps = [];
  }

  /**
   * 改一个选项。名字与 {@link VideoBackgroundOptions} 的字段一一对应。
   *
   * 值统一用 `Dynamic` 进来，好让 Lua（`setVideoBackgroundOption(name, value)`）和
   * HScript（`game.setVideoBackgroundOption('alpha', 0.5)`）共用同一段实现。
   *
   * @return 名字认不认识（`false` = 拼错了，脚本侧可以据此打日志）。
   */
  public static function setOption(name:String, value:Dynamic):Bool
  {
    if (name == null || value == null) return false;

    #if hxvlc
    final opts:VideoBackgroundOptions = settings == null ? (settings = {}) : settings;

    switch (name.toLowerCase())
    {
      case 'visible':
        if (sprite != null) sprite.visible = toBool(value);
        return true;
      case 'alpha':
        if (sprite != null) sprite.alpha = toFloat(value, 1.0);
        return true;
      case 'x':
        opts.x = toFloat(value, 0.0);
        applyLayout();
        return true;
      case 'y':
        opts.y = toFloat(value, 0.0);
        applyLayout();
        return true;
      case 'scale':
        opts.scale = toFloat(value, 1.0);
        applyLayout();
        return true;
      case 'fit':
        opts.fit = Std.string(value);
        applyLayout();
        return true;
      case 'scrollx':
        opts.scrollX = toFloat(value, 0.0);
        if (sprite != null) sprite.scrollFactor.x = opts.scrollX;
        return true;
      case 'scrolly':
        opts.scrollY = toFloat(value, 0.0);
        if (sprite != null) sprite.scrollFactor.y = opts.scrollY;
        return true;
      case 'zindex':
        opts.zIndex = Std.int(toFloat(value, DEFAULT_Z_INDEX));
        if (sprite != null)
        {
          sprite.zIndex = opts.zIndex;
          PlayState.instance?.currentStage?.refresh();
        }
        return true;
      case 'camera':
        opts.camera = Std.string(value);
        applyCameraOption(opts.camera);
        return true;
      case 'paused':
        opts.paused = toBool(value);
        applyPaused();
        return true;
      case 'loop':
        opts.loop = toBool(value);
        return true;
      case 'hidestage':
        opts.hideStage = toBool(value);
        if (opts.hideStage) hideStageProps();
        else restoreStageProps();
        return true;
      case 'volume':
        opts.volume = toFloat(value, 1.0);
        setVolumeInternal(opts.volume);
        return true;
      case 'rate':
        opts.rate = toFloat(value, 1.0);
        if (video != null && video.bitmap != null) video.bitmap.rate = opts.rate;
        return true;
      case 'time', 'position':
        if (video != null && video.bitmap != null) video.bitmap.time = Std.int(toFloat(value, 0.0) * 1000.0);
        return true;
      default:
        return false;
    }
    #else
    return false;
    #end
  }

  /**
   * 当前播放位置（秒）。没有视频时返回 `0`。
   */
  public static function getTime():Float
  {
    #if hxvlc
    if (video != null && video.bitmap != null) return haxe.Int64.toInt(video.bitmap.time) / 1000.0;
    #end
    return 0;
  }

  /**
   * 视频总长（秒）。没有视频时返回 `0`。
   */
  public static function getDuration():Float
  {
    #if hxvlc
    if (video != null && video.bitmap != null) return haxe.Int64.toInt(video.bitmap.length) / 1000.0;
    #end
    return 0;
  }

  /**
   * 把 `Dynamic`（Lua 传上来的表 / HScript 的匿名结构）读成选项结构。
   *
   * 用 `Reflect.field` 而不是强转：linc_luajit 把 Lua 表转成 hxcpp 的 `hx::Anon`，
   * 它就是一个普通的动态对象，字段名能直接取；hscript 的匿名结构同理。
   * 字段缺失 / 类型不对时返回 `null`，调用方各自用默认值兜住。
   */
  public static function optionsFromDynamic(value:Dynamic):VideoBackgroundOptions
  {
    final opts:VideoBackgroundOptions = {};
    if (value == null) return opts;

    // `setVideoBackground('bg.mp4', true)` 这种老式位置参数也接。
    if (Std.isOfType(value, Bool))
    {
      opts.loop = cast value;
      return opts;
    }

    opts.loop = readBool(value, 'loop');
    opts.paused = readBool(value, 'paused');
    opts.audio = readBool(value, 'audio');
    opts.hideStage = readBool(value, 'hideStage');
    opts.alpha = readFloat(value, 'alpha');
    opts.volume = readFloat(value, 'volume');
    opts.x = readFloat(value, 'x');
    opts.y = readFloat(value, 'y');
    opts.scale = readFloat(value, 'scale');
    opts.scrollX = readFloat(value, 'scrollX');
    opts.scrollY = readFloat(value, 'scrollY');
    opts.rate = readFloat(value, 'rate');
    opts.fit = readString(value, 'fit');
    opts.camera = readString(value, 'camera');

    final zIndex:Null<Float> = readFloat(value, 'zIndex');
    if (zIndex != null) opts.zIndex = Std.int(zIndex);

    return opts;
  }

  /**
   * 解析视频路径：绝对路径 / mod 相对路径 / `videos/` 前缀 / 省略扩展名，都认。
   *
   * `startVideo` 与 `setVideoBackground` 共用这一份，顺便把 Windows 上大小写写错的路径
   * （`Sus/BG.mp4` 对着磁盘上的 `sus/bg.mp4`）也修掉 —— `findFile` 是精确匹配的。
   */
  public static function resolvePath(filePath:String):Null<String>
  {
    #if sys
    if (filePath == null || filePath.length == 0) return null;

    final trimmed:String = StringTools.trim(filePath);
    if (trimmed.length == 0) return null;

    if (sys.FileSystem.exists(trimmed) && !sys.FileSystem.isDirectory(trimmed)) return trimmed;

    var candidates:Array<String> = [];
    final stripped:String = trimmed.startsWith('videos/') ? trimmed.substr('videos/'.length) : trimmed;

    final hasExtension:Bool = VIDEO_EXTENSIONS.indexOf(extensionOf(trimmed)) != -1;

    if (hasExtension)
    {
      candidates.push(trimmed);
      candidates.push('videos/$trimmed');
      candidates.push('videos/$stripped');
    }
    else
    {
      for (extension in VIDEO_EXTENSIONS)
      {
        candidates.push('$trimmed$extension');
        candidates.push('videos/$trimmed$extension');
        candidates.push('videos/$stripped$extension');
      }
    }

    for (candidate in candidates)
    {
      var found:Null<String> = PsychMods.findFile(candidate);
      if (found != null) return found;

      // 大小写不一致的 mod 很常见（Windows 上它能跑，我们的精确匹配跑不了）。
      final fixed:Null<String> = PsychMods.correctCase(candidate);
      if (fixed != null)
      {
        found = PsychMods.findFile(fixed);
        if (found != null) return found;
      }
    }

    return null;
    #else
    return null;
    #end
  }

  static function extensionOf(path:String):String
  {
    final dot:Int = path.lastIndexOf('.');
    final slash:Int = path.lastIndexOf('/');
    if (dot <= slash || dot < 0) return '';
    return path.substr(dot).toLowerCase();
  }

  /**
   * 按 `fit` / `scale` / `x` / `y` 重算尺寸与位置。
   *
   * 默认 `cover`：等比放大到**完全盖住** `FlxG.width × FlxG.height`，多出来的部分从两侧裁掉。
   * 视频比例几乎不会正好是 16:9，用 `contain` 会露出舞台背景，所以 cover 更符合「当背景」。
   */
  static function applyLayout():Void
  {
    if (sprite == null) return;
    if (nativeWidth <= 0 || nativeHeight <= 0) return;

    final opts:VideoBackgroundOptions = settings == null ? {} : settings;
    final fit:String = opts.fit == null ? 'cover' : opts.fit.toLowerCase();

    var scaleX:Float = 1.0;
    var scaleY:Float = 1.0;

    switch (fit)
    {
      case 'stretch':
        scaleX = FlxG.width / nativeWidth;
        scaleY = FlxG.height / nativeHeight;
      case 'contain':
        final s:Float = Math.min(FlxG.width / nativeWidth, FlxG.height / nativeHeight);
        scaleX = s;
        scaleY = s;
      case 'none', 'original':
        scaleX = 1.0;
        scaleY = 1.0;
      default: // cover
        final s:Float = Math.max(FlxG.width / nativeWidth, FlxG.height / nativeHeight);
        scaleX = s;
        scaleY = s;
    }

    final manual:Float = opts.scale == null ? 1.0 : opts.scale;
    scaleX *= manual;
    scaleY *= manual;

    sprite.scale.set(scaleX, scaleY);
    // `updateHitbox` 会把 `offset` 设成 `-0.5 * (宽-帧宽)`，也就是让缩放绕**帧中心**发生；
    // 少了这一步，缩放锚点留在左上角，视频会往右下角跑。
    sprite.updateHitbox();

    final offsetX:Float = opts.x == null ? 0.0 : opts.x;
    final offsetY:Float = opts.y == null ? 0.0 : opts.y;
    sprite.setPosition((FlxG.width - sprite.width) * 0.5 + offsetX, (FlxG.height - sprite.height) * 0.5 + offsetY);
  }

  static function applyPaused():Void
  {
    #if hxvlc
    if (video == null) return;
    if (settings != null && settings.paused == true)
    {
      video.pause();
    }
    else
    {
      video.resume();
      video.visible = true;
    }
    #end
  }

  static function applyCameraOption(camera:Null<String>):Void
  {
    if (sprite == null) return;

    final playState:Null<PlayState> = PlayState.instance;
    if (playState == null) return;

    final target:String = camera == null ? 'game' : camera.toLowerCase().trim();

    switch (target)
    {
      case 'hud', 'camhud':
        sprite.cameras = [playState.camHUD];
      case 'other', 'camother':
        sprite.cameras = [playState.camOther];
      case 'cutscene', 'camcutscene':
        sprite.cameras = [playState.camCutscene];
      default:
        sprite.cameras = [playState.camGame];
    }
  }

  static function volumeOption():Float
  {
    if (settings == null || settings.volume == null) return 1.0;
    return settings.volume;
  }

  static function setVolumeInternal(value:Float):Void
  {
    #if hxvlc
    if (video == null || video.bitmap == null) return;
    // Psych/`hxvlc` 的 volume 是 AL gain，0 = 静音、1 = 原声。
    var gain:Float = value;
    if (gain < 0) gain = 0;
    if (gain > 1) gain = 1;
    video.bitmap.volume = gain;
    #end
  }

  static function toFloat(value:Dynamic, fallback:Float):Float
  {
    if (value == null) return fallback;
    if (Std.isOfType(value, Float) || Std.isOfType(value, Int)) return cast(value, Float);
    final parsed:Null<Float> = Std.parseFloat(Std.string(value));
    return parsed == null ? fallback : parsed;
  }

  static function toBool(value:Dynamic):Bool
  {
    if (value == null) return false;
    if (Std.isOfType(value, Bool)) return cast value;
    if (Std.isOfType(value, Float) || Std.isOfType(value, Int)) return toFloat(value, 0) != 0;
    final text:String = Std.string(value).toLowerCase();
    return text == 'true' || text == '1';
  }

  static function readFloat(source:Dynamic, field:String):Null<Float>
  {
    try
    {
      final value:Dynamic = Reflect.field(source, field);
      if (value == null) return null;
      if (Std.isOfType(value, Bool)) return null;
      return toFloat(value, 0);
    }
    catch (e:Dynamic)
    {
      return null;
    }
  }

  static function readBool(source:Dynamic, field:String):Null<Bool>
  {
    try
    {
      final value:Dynamic = Reflect.field(source, field);
      if (value == null) return null;
      return toBool(value);
    }
    catch (e:Dynamic)
    {
      return null;
    }
  }

  static function readString(source:Dynamic, field:String):Null<String>
  {
    try
    {
      final value:Dynamic = Reflect.field(source, field);
      if (value == null) return null;
      return Std.string(value);
    }
    catch (e:Dynamic)
    {
      return null;
    }
  }
}

/**
 * `setVideoBackground(path, { ... })` 的选项表。Lua 侧的键名与这里**同名**（大小写不敏感），
 * 省略的字段用默认值。
 */
typedef VideoBackgroundOptions =
{
  /** 播完是否重头再来。默认 `true`（背景通常要一直循环）。 */
  ?loop:Bool,
  /** 起始是否暂停（配合 `setVideoBackgroundOption('paused', false)` 手动开播）。默认 `false`。 */
  ?paused:Bool,
  /** 是否解码音轨。默认 `false` —— 背景视频静音，省一路解码。 */
  ?audio:Bool,
  /**
   * 是否把舞台自己的道具（背景图、灯、道具）藏起来。默认 `true`。
   *
   * 视频排在最底层，不藏的话会被舞台背景图整个盖住 —— 那就不是"背景"了。
   * 角色**不受影响**（它们和道具同住 `Stage` 群组，这里只挑非角色成员）。
   * 设成 `false` 可以保留舞台，只在外围铺一块视频。
   */
  ?hideStage:Bool,
  /** 音量（仅 `audio = true` 时有效）。默认 `1`。 */
  ?volume:Float,
  /** 透明度。默认 `1`。 */
  ?alpha:Float,
  /**
   * 适配方式：`cover`（默认，等比放大到盖满屏幕）/ `contain`（整段可见，可能露边）/
   * `stretch`（拉伸到满屏，比例会变形）/ `none`（原始尺寸）。
   */
  ?fit:String,
  /** 相对居中位置的横向偏移（像素）。默认 `0`。 */
  ?x:Float,
  /** 相对居中位置的纵向偏移（像素）。默认 `0`。 */
  ?y:Float,
  /** 在 `fit` 结果上再乘的手动倍率。默认 `1`。 */
  ?scale:Float,
  /** 视差。`0`（默认）= 钉在屏幕上不随镜头滚动；`1` = 跟世界一起滚。 */
  ?scrollX:Float,
  /** 视差，见 `scrollX`。 */
  ?scrollY:Float,
  /** 层级。默认 `-100000`（排在所有角色后面）；给 `1000` 之类就跑到角色前面。 */
  ?zIndex:Int,
  /** 画在哪台相机上：`game`（默认）/ `hud` / `other` / `cutscene`。 */
  ?camera:String,
  /** 播放速率倍率。默认 `1`。 */
  ?rate:Float
}
