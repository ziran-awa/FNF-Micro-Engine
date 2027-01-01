package funkin.ui.transition;

import funkin.data.notestyle.NoteStyleRegistry;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxTimer;
import flixel.util.typeLimit.NextState;
import funkin.graphics.FunkinSprite;
import funkin.util.L10n;
import openfl.display.BitmapData;
import funkin.graphics.shaders.ScreenWipeShader;
import funkin.play.PlayState;
import funkin.play.PlayStatePlaylist;
import funkin.play.song.Song.SongDifficulty;
import funkin.play.stage.Stage;
import funkin.ui.flat.FlatTheme;
import funkin.ui.freeplay.RoundRectArt;
import haxe.io.Path;
import lime.app.Future;
import lime.app.Promise;
import lime.utils.AssetLibrary;
import lime.utils.AssetManifest;
import lime.utils.Assets as LimeAssets;
import openfl.filters.ShaderFilter;
import openfl.utils.Assets as OpenFLAssets;

@:nullSafety
class LoadingState extends MusicBeatSubState
{
  inline static var MIN_TIME = 1.0;

  /**
   * 加载完成 → `PlayState` 这一跳的帘幕时长。
   *
   * 比别处短：玩家已经在这张加载页上等了 1.5 秒，收尾再拖 0.3 秒以上就会觉得"又卡了一下"。
   * 帘幕在这条链上的作用不是好看，而是把 `PlayState.create()`（加载舞台、建角色、实例化
   * 整张谱面的音符）那几百毫秒的同步卡顿**藏进遮住的画面**——原来这段是硬切，
   * 玩家看到的是"加载页 → 黑屏闪一下 → 游戏"。
   */
  inline static var SWITCH_COVER_DURATION:Float = 0.2;

  /// 底部进度条高度（novaflare 的 `barHeight`）。
  static inline final BAR_HEIGHT:Int = 10;
  /// 进度条前沿圆角滑块的宽度。
  static inline final KNOB_W:Int = 35;
  /// 加载旋转动画（CSS `.loading-1`：30×30、2px 黑环、top 透明、0.75s 一圈）。
  static inline final SPINNER_SIZE:Int = 30;
  static inline final SPINNER_THICKNESS:Float = 2;
  static inline final SPINNER_PERIOD:Float = 0.75;
  /// 加载完成后停留一小会儿再切走，让进度条真正走满。
  static inline final COMPLETE_DELAY:Float = 0.1;

  var asSubState:Bool = false;

  var target:NextState;
  var playParams:Null<PlayStateParams>;
  var stopMusic:Bool = false;
  var callbacks:Null<MultiCallback>;
  var danceLeft:Bool = false;

  /**
   * 伴奏加载失败时记下它的符号名（null = 伴奏没问题）。
   *
   * 伴奏缺失不能硬进 PlayState：`FunkinSound.playMusic` 会在 `Assets.getSound` 里
   * 踩同一个 lime 空引用，只是把崩溃点挪到了更后面。宁可退回选歌界面。
   * 人声缺失则放行 —— 静音也能玩，不值得整首歌进不去。
   */
  var failedInstrumental:Null<String> = null;

  var loadIcon:Null<FlxSprite> = null;
  var barTrack:Null<FlxSprite> = null;
  var barFill:Null<FlxSprite> = null;
  var barKnob:Null<FlxSprite> = null;
  var percentText:Null<FlxText> = null;
  var tagText:Null<FlxText> = null;

  /// 目标进度（0..1），由已完成的加载项算出。
  var intendedPercent:Float = 0;

  /// 实际显示的进度，指数平滑逼近 `intendedPercent`（novaflare 的 `curPercent`）。
  var curPercent(default, set):Float = 0;

  /// 所有回调都完成了，正在等进度条走满。
  var pendingComplete:Bool = false;

  /// 是否已经触发过切场景，防止重复。
  var completed:Bool = false;

  function new(target:NextState, stopMusic:Bool, ?playParams:PlayStateParams, ?customAction:Void->Void)
  {
    super();
    this.target = target;
    this.playParams = playParams;
    this.stopMusic = stopMusic;
    this.customAction = customAction;
  }

  var customAction:Null<Void->Void>;
  var customElapsed:Float = 0;
  var customDuration:Float = 0.85;

  override function create():Void
  {
    // 全屏背景：funkay.png 按 cover 方式铺满（保持比例裁切），不再用纯色底。
    final bg:FunkinSprite = FunkinSprite.create('funkay');
    bg.antialiasing = true;
    final coverScale:Float = Math.max(FlxG.width / Math.max(1, bg.frameWidth), FlxG.height / Math.max(1, bg.frameHeight));
    bg.scale.set(coverScale, coverScale);
    bg.updateHitbox();
    bg.x = (FlxG.width - bg.width) * 0.5;
    bg.y = (FlxG.height - bg.height) * 0.5;
    bg.scrollFactor.set();
    bg.alpha = 0;
    add(bg);
    FlxTween.tween(bg, {alpha: 1}, 0.35, {ease: FlxEase.quadOut});

    // 背景上压一层很淡的暗角，保证底部的进度/百分比文字看得清。
    final scrim:FunkinSprite = new FunkinSprite().makeSolidColor(FlxG.width, FlxG.height, 0x40000000);
    scrim.scrollFactor.set();
    add(scrim);

    // 加载旋转动画：把 CSS `.loading-1` 的圆环（2px 黑环、顶部一象限透明）转成位图，
    // 每帧按 360° / 0.75s = 480°/s 线性旋转。
    final spinner:FlxSprite = new FlxSprite(0, 0, makeSpinnerGraphic());
    spinner.x = Math.round(FlxG.width * 0.5 - SPINNER_SIZE * 0.5);
    spinner.y = Math.round(FlxG.height * 0.42 - SPINNER_SIZE * 0.5);
    spinner.scrollFactor.set();
    add(spinner);
    loadIcon = spinner;

    final loadingText:FlxText = makeLoadText(18, 0xFFFFFFFF, 'center');
    loadingText.text = L10n.t('loading.ui_加载中_b4d2a1');
    loadingText.borderStyle = flixel.text.FlxTextBorderStyle.OUTLINE;
    loadingText.borderColor = 0xCC000000;
    loadingText.borderSize = 2;
    loadingText.fieldWidth = FlxG.width;
    loadingText.alignment = flixel.text.FlxText.FlxTextAlign.CENTER;
    loadingText.x = 0;
    loadingText.y = Math.round(FlxG.height * 0.42 + SPINNER_SIZE * 0.5 + 12);
    add(loadingText);

    // 底部进度条：半透明黑轨 + 白色进度 + 前沿圆角滑块。
    final track:FunkinSprite = new FunkinSprite(0, FlxG.height - BAR_HEIGHT).makeSolidColor(FlxG.width, BAR_HEIGHT, 0xFF000000);
    track.alpha = 0.4;
    track.scrollFactor.set();
    add(track);
    barTrack = track;

    final fill:FunkinSprite = new FunkinSprite(0, FlxG.height - BAR_HEIGHT).makeSolidColor(1, 1, 0xFFFFFFFF);
    fill.scale.set(1, BAR_HEIGHT);
    fill.alpha = 0.6;
    fill.scrollFactor.set();
    add(fill);
    barFill = fill;

    final knob:FlxSprite = new FlxSprite(0, FlxG.height - BAR_HEIGHT, RoundRectArt.getFill(KNOB_W, BAR_HEIGHT, Std.int(Math.ceil(BAR_HEIGHT / 2)), 0xFFFFFFFF));
    knob.alpha = 0.9;
    knob.scrollFactor.set();
    add(knob);
    barKnob = knob;

    final percent:FlxText = makeLoadText(18, FlatTheme.TEXT, 'right');
    percent.text = '0%';
    percent.x = FlxG.width - percent.fieldWidth - 12;
    percent.y = FlxG.height - percent.height - BAR_HEIGHT - 6;
    add(percent);
    percentText = percent;

    final tag:FlxText = makeLoadText(16, FlatTheme.TEXT_DIM, 'left');
    tag.text = randomTagLine();
    tag.x = 12;
    tag.y = FlxG.height - tag.height - BAR_HEIGHT - 6;
    add(tag);
    tagText = tag;

    if (customAction != null)
    {
      new FlxTimer().start(customDuration, _ -> onCustomTransitionDone());
      return;
    }

    initSongsManifest().onComplete(function(lib)
    {
      callbacks = new MultiCallback(onLoad);
      var introComplete = callbacks.add('introComplete');

      if (playParams != null)
      {
        // Load and cache the song's charts.
        if (playParams.targetSong == null)
        {
          throw 'Invalid parameter: Target song should not be null';
        }

        playParams.targetSong.cacheCharts(true);

        // Preload the song for the play state.
        var difficulty:String = playParams.targetDifficulty ?? Constants.DEFAULT_DIFFICULTY;
        var variation:String = playParams.targetVariation ?? Constants.DEFAULT_VARIATION;
        var targetChart:Null<SongDifficulty> = playParams.targetSong.getDifficulty(difficulty, variation);

        // ---- 兼容兜底：难度对不上就退，而不是直接抛死 ----
        //
        // Psych 模组的难度是「每首歌一份谱面」：某个周目可能只声明了 `easy`，也可能只导出了
        // 一份 `-hard`。而 `currentDifficulty` 是跨歌记住的，存档里记的 `normal` 落到这类歌上
        // 就是 null —— 老代码在这里 `throw`，玩家看到的是整首歌进不去（日志里是
        // `Couldn't retrieve chart data for song "..." on difficulty "normal"`）。
        //
        // 按 NF 的 `Difficulty.getFilePath()` 思路逐级退：默认难度 → 这首歌实际有的第一个难度。
        // 退完还拿不到才真的抛（那说明谱面本身就是坏的，报错才有意义）。
        if (targetChart == null)
        {
          // 先在同一个 variation 里退，再退到 `default` variation：Psych/Codename 移植的谱面
          // 有时只挂在 default 变体下，而选歌界面记的是另一个变体。
          var wantedVariations:Array<String> = [variation];
          if (!wantedVariations.contains(Constants.DEFAULT_VARIATION)) wantedVariations.push(Constants.DEFAULT_VARIATION);

          var fallbacks:Array<String> = [Constants.DEFAULT_DIFFICULTY];
          for (candidateVariation in wantedVariations)
          {
            for (candidate in playParams.targetSong.listDifficulties(candidateVariation))
            {
              if (!fallbacks.contains(candidate)) fallbacks.push(candidate);
            }
          }

          for (candidate in fallbacks)
          {
            if (candidate == null || candidate.length == 0 || candidate == difficulty) continue;

            for (candidateVariation in wantedVariations)
            {
              var retry:Null<SongDifficulty> = playParams.targetSong.getDifficulty(candidate, candidateVariation);
              if (retry == null) continue;

              trace('[LoadingState] 难度 "$difficulty"@$variation 不存在，改用 "$candidate"@$candidateVariation（歌=${playParams.targetSong.id}）');
              difficulty = candidate;
              variation = candidateVariation;
              targetChart = retry;
              // 必须写回参数：`PlayState` 用 `params.targetDifficulty` 决定记分/难度名，
              // 只改本地变量会出现「能进歌，但结算记在旧难度上」。
              playParams.targetDifficulty = candidate;
              playParams.targetVariation = candidateVariation;
              break;
            }

            if (targetChart != null) break;
          }
        }

        if (targetChart == null)
        {
          throw 'Couldn\'t retrieve chart data for song "${playParams.targetSong.songName}" on difficulty "$difficulty" and variation "$variation"';
        }
        // 编辑器 playtest 会把已经解码好的音轨直接塞进 `FlxG.sound.music`（`overrideMusic`），
        // `PlayState` 因此完全不会去碰 `songs` 库里的这两个符号。再预热一遍不只是白费时间 ——
        // 它还会**再解码一份**几十 MB 的伴奏/人声进内存（编辑器本来就常驻着一份）。
        // Psych 歌尤其明显：注册表里的 `songs/<id>/Inst` 并不存在，走的是磁盘兜底，
        // 兜不住就变成 `failedInstrumental`，把 playtest 直接判死（见下面 `onLoad()`）。
        final musicOverridden:Bool = playParams.overrideMusic == true;

        if (!musicOverridden)
        {
          var instPath:String = targetChart.getInstPath(playParams.targetInstrumental);
          var voicesPaths:Array<String> = targetChart.buildVoiceList();

          checkLoadSong(instPath, true);
          for (voicePath in voicesPaths)
          {
            checkLoadSong(voicePath);
          }
        }
        else
        {
          trace('[LoadingState] 编辑器 playtest：音轨由 FlxG.sound.music 提供，跳过资源预热。');
        }
      }

      checkLibrary('shared');
      checkLibrary('videos');
      checkLibrary(stageDirectory);
      checkLibrary('tutorial');

      // 缓存 note style（与直接切换分支保持一致）
      if (playParams != null)
      {
        var songDiff = playParams.targetSong.getDifficulty(playParams.targetDifficulty, playParams.targetVariation);
        if (songDiff != null)
        {
          var ns = NoteStyleRegistry.instance.fetchEntry(songDiff.noteStyle ?? '');
          if (ns == null) ns = NoteStyleRegistry.instance.fetchDefault();
          FunkinMemory.cacheNoteStyle(ns);
        }
      }

      var fadeTime:Float = 0.5;
      FlxG.camera.fade(FlxG.camera.bgColor, fadeTime, true);
      new FlxTimer().start(fadeTime + MIN_TIME, function(_) introComplete());
    });
  }

  /**
   * 预加载一首歌的一条音轨。
   *
   * ⚠ **这里的加载会同步抛异常**，必须 try/catch。
   *
   * 触发条件：某个 mod 在 Polymod 里注册了音频符号、但对应的文件路径解析成空串。
   * 于是 `LimeBackend.loadAudioBuffer` 走到 `AudioBuffer.loadFromFile("")`，再进
   * lime 的 `HTTPRequest.load("")`；它的 onError 回调用 `errorResponse.responseData`，
   * 而这时候 `errorResponse` 是 null（错误值本身为空），直接空引用：
   *
   * ```
   * lime/net/HTTPRequest.hx#111   ← responseData = errorResponse.responseData
   * lime/app/Future.hx#159        ← listener(error)  已是错误态，所以是【同步】回调
   * lime/net/HTTPRequest.hx#109
   * lime/media/AudioBuffer.hx#368
   * polymod/backends/LimeBackend.hx#770
   * ```
   *
   * 因为同步，`try/catch` 能兜住 —— 这是唯一在我们自己代码里修得掉的位置
   * （不改 lime 的话）。兜不住的后果比崩溃更难看：`callbacks` 里这一项永远不会被释放，
   * `MultiCallback` 永远等不齐，`onLoad` 不执行 —— 表现就是「点了没反应、之后全不能用」。
   */
  function checkLoadSong(path:String, isInstrumental:Bool = false):Void
  {
    if (path == null || path == '') return;

    if (OpenFLAssets.cache.hasSound(path)) return;

    var symbolPath:Null<String> = path.split(':').pop();
    var songId:Null<String> = playParams?.targetSong?.id;
    var fileName:Null<String> = symbolPath == null ? null : Path.withoutDirectory(symbolPath);

    // **磁盘优先**，和 `Song.loadSongAudio` 完全一致的顺序 —— 预加载的和实际播放的
    // 必须是同一个来源，否则等于白预热。
    // 不能反过来用 `Assets.exists` 判断"符号能不能用"：它只查类型表，符号在表里就返回
    // true，哪怕 Polymod 解析不出真实路径（`valentine` 就是这种情况）。
    if (fileName != null && songId != null)
    {
      try
      {
        var safeSongId:String = songId;
        var safeFileName:String = fileName;
        var diskPath:Null<String> = Paths.psychSongAudioPath(safeSongId, safeFileName);
        if (diskPath == null)
        {
          // 磁盘上也没有 → 只能走 asset 符号。这行是"为什么还是进不去"的第一线索。
          trace('[LoadingState] 磁盘上找不到音轨（歌=$safeSongId 文件=$safeFileName），改用资源符号：$path');
        }
        if (diskPath != null)
        {
          // If the file on disk is not an audio container at all, feeding it to the
          // decoder would crash natively (silent game exit). Skip the track instead of
          // falling back to the asset path, which usually maps to the same bad file.
          if (!Paths.isLikelyAudioFile(diskPath))
          {
            trace('[LoadingState] 磁盘音轨不是合法音频文件，跳过该音轨（歌=$safeSongId 文件=$safeFileName）：$diskPath');
            return;
          }
          var sound:Null<openfl.media.Sound> = Paths.psychSongSound(safeSongId, safeFileName);
          if (sound != null)
          {
            trace('[LoadingState] 直读 mod 音轨：$diskPath');
            return;
          }
          trace('[LoadingState] 找到音轨文件但解码失败，改用资源加载：$diskPath');
        }
      }
      catch (error:Dynamic)
      {
        // 目录扫描/解码抛异常时退回常规资源加载。
        trace('[LoadingState] mod 音轨直读失败：$path (${Std.string(error)})');
      }
    }

    var library = Assets.getLibrary('songs');
    // @:privateAccess
    // library.types.set(symbolPath, SOUND);
    // @:privateAccess
    // library.pathGroups.set(symbolPath, [library.__cacheBreak(symbolPath)]);

    var callback = callbacks?.add('song:' + path);
    // 任何一条路径都必须放行，否则加载页永远等不齐。
    var release = function()
    {
      if (callback != null) callback();
    };

    try
    {
      var future = Assets.loadSound(path);
      future.onComplete(function(_) release());
      // 少了条音轨不该让整首歌都进不去：记一行日志，然后当作已加载。
      // 这行日志就是定位「是哪个 mod 的哪个文件坏了」的唯一线索。
      future.onError(function(error:Dynamic)
      {
        trace('[LoadingState] 音轨加载失败：$path (${Std.string(error)})');
        if (isInstrumental) failedInstrumental = path;
        release();
      });
    }
    catch (error:Dynamic)
    {
      trace('[LoadingState] 音轨加载异常：$path (${Std.string(error)})');
      if (isInstrumental) failedInstrumental = path;
      release();
    }
  }

  function checkLibrary(library:String):Void
  {
    if (Assets.getLibrary(library) != null) return;

    @:privateAccess
    if (!LimeAssets.libraryPaths.exists(library))
    {
      // 原版这里是 `throw`。在装了一堆 mod 的环境里，缺一个可选库（比如某 mod 自带
      // 但没打包的库）会把整首歌彻底堵死，不值得 —— 记一行日志跳过。
      trace('[LoadingState] 资源库不存在，已跳过：$library');
      return;
    }

    var callback = callbacks?.add('library:' + library);
    var release = function()
    {
      if (callback != null) callback();
    };

    try
    {
      var future = Assets.loadLibrary(library);
      future.onComplete(function(_) release());
      future.onError(function(error:Dynamic)
      {
        trace('[LoadingState] 资源库加载失败，已跳过：$library (${Std.string(error)})');
        release();
      });
    }
    catch (error:Dynamic)
    {
      trace('[LoadingState] 资源库加载异常，已跳过：$library (${Std.string(error)})');
      release();
    }
  }

  override function beatHit():Bool
  {
    // super.beatHit() returns false if a module cancelled the event.
    if (!super.beatHit()) return false;

    danceLeft = !danceLeft;

    return true;
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    // CSS `animation: loading-1 infinite 0.75s linear;` → 360° / 0.75s 线性旋转。
    if (loadIcon != null) loadIcon.angle = (loadIcon.angle + (360 / SPINNER_PERIOD) * elapsed) % 360;

    // 自定义转场：进度条在固定时长内走到 100%。
    if (customAction != null)
    {
      customElapsed += elapsed;
      intendedPercent = Math.min(1, customElapsed / customDuration);
    }
    // 进度 = 已完成项 / 总项（`numRemaining` 会随着加载完成递减）。
    else if (callbacks != null && callbacks.length > 0)
    {
      intendedPercent = 1 - callbacks.numRemaining / callbacks.length;
    }

    // 指数平滑逼近目标值，避免进度条一跳一跳（novaflare 同款写法）。
    if (curPercent != intendedPercent)
    {
      if (Math.abs(curPercent - intendedPercent) < 0.005) curPercent = intendedPercent;
      else curPercent = FlxMath.lerp(intendedPercent, curPercent, Math.exp(-elapsed * 15));
    }
  }

  function set_curPercent(value:Float):Float
  {
    if (curPercent == value) return value;

    curPercent = value;
    updateBar();
    return value;
  }

  /**
   * 把 `curPercent` 画到底部进度条、滑块与百分比文字上。
   */
  function updateBar():Void
  {
    if (barFill == null) return;

    barFill.scale.x = Math.max(1, FlxG.width * curPercent);
    barFill.updateHitbox();

    // 滑块贴着进度前沿走（novaflare 的 `button.x = width * percent - width * percent`）。
    if (barKnob != null) barKnob.x = FlxG.width * curPercent - KNOB_W * curPercent;

    if (percentText != null)
    {
      final percent:Float = Math.floor(curPercent * 10000) / 100;
      if (percent % 1 == 0)
        percentText.text = percent + '.00%';
      else if ((percent * 10) % 1 == 0)
        percentText.text = percent + '0%';
      else
        percentText.text = percent + '%';
    }
  }

  /**
   * 生成 CSS `.loading-1` 风格的圆环位图：
   * `border: 2px solid #000; border-top-color: transparent; border-radius: 100%`。
   *
   * 边框按圆环等分为四个 90° 象限（由两条 45° 对角线切开），顶部象限留空；
   * 用 3×3 超采样让 2px 的细环边缘不发锯齿。
   */
  static function makeSpinnerGraphic():FlxGraphic
  {
    final size:Int = SPINNER_SIZE;
    final bitmap:BitmapData = new BitmapData(size, size, true, 0x00000000);
    final cx:Float = size * 0.5;
    final cy:Float = size * 0.5;
    final rOuter:Float = size * 0.5;
    final rInner:Float = rOuter - SPINNER_THICKNESS;
    final colorRGB:Int = 0xFFFFFF;

    for (py in 0...size)
    {
      for (px in 0...size)
      {
        var hits:Int = 0;
        for (sy in 0...3)
        {
          for (sx in 0...3)
          {
            final fx:Float = px + (sx + 0.5) / 3.0;
            final fy:Float = py + (sy + 0.5) / 3.0;
            final dx:Float = fx - cx;
            final dy:Float = fy - cy;
            final dist:Float = Math.sqrt(dx * dx + dy * dy);
            if (dist > rOuter || dist < rInner) continue;

            // border-top-color: transparent → 顶部象限（dy < 0 且 |dy| >= |dx|）不画。
            if (dy < 0 && Math.abs(dy) >= Math.abs(dx)) continue;
            hits++;
          }
        }

        if (hits == 0) continue;
        final alpha:Int = Std.int(hits / 9.0 * 255);
        bitmap.setPixel32(px, py, (alpha << 24) | colorRGB);
      }
    }

    final graphic:FlxGraphic = FlxGraphic.fromBitmapData(bitmap, false, 'loading-spinner');
    if (graphic != null) graphic.persist = true;
    return graphic;
  }

  function makeLoadText(size:Int, color:Int, align:String):FlxText
  {
    final text:FlxText = new FlxText(0, 0, 320, '', size);
    text.font = Paths.UI_FONT_PATH;
    // FlatUI 的色值只有 RGB，这里补上不透明 alpha。
    text.color = 0xFF000000 | (color & 0xFFFFFF);
    text.alignment = align;
    text.scrollFactor.set();
    return text;
  }

  /**
   * 左下角那行随机小字（novaflare 的 JustSay / Tags）。
   * 复用标题页的 `introText.txt`，读不到就留空。
   */
  static function randomTagLine():String
  {
    try
    {
      final raw:Null<String> = Assets.getText(Paths.txt('introText'));
      if (raw != null)
      {
        final lines:Array<String> = raw.split('\n').map(line -> line.split('\r').join('').trim()).filter(line -> line.length > 0);
        if (lines.length > 0) return L10n.t('loading.ui_标签_7a3c1f') + lines[FlxG.random.int(0, lines.length - 1)];
      }
    }
    catch (e:Dynamic) {}

    return '';
  }

  function onLoad():Void
  {
    // 回调都结束了：让进度条走满，再停留一小会儿收尾（novaflare 在 100% 后等 0.1 秒）。
    intendedPercent = 1;
    pendingComplete = true;

    FlxTimer.wait(COMPLETE_DELAY, function()
    {
      if (completed) return;
      completed = true;
      completeLoad();
    });
  }

  function onCustomTransitionDone():Void
  {
    if (completed) return;
    completed = true;
    intendedPercent = 1;
    curPercent = 1;
    updateBar();
    completeLoad();
  }

  function completeLoad():Void
  {
    if (customAction != null)
    {
      final action = customAction;
      customAction = null;
      // 原实现直接 `action()`（内部常是裸 `FlxG.switchState`），LoadingState 进度走满后毫无收尾地硬切。
      // 先用 stage 层帘幕盖稳，再执行切换动作，最后淡入目标界面；跳过目标 `transIn` 与旧 `transOut` 避免双转场。
      FlatWipe.coverState(0.18, function()
      {
        FlatWipe.skipTransInForNextState();
        FlatWipe.skipOutroForCurrentState();
        try
        {
          action();
        }
        catch (e:Dynamic)
        {
          trace('[LoadingState] custom transition action failed: $e');
        }
        FlatWipe.reveal(0.3);
      });
      return;
    }

    // Stop the instrumental.
    @:nullSafety(Off)
    if (stopMusic && FlxG.sound.music != null)
    {
      FlxG.sound.music.destroy();
      FlxG.sound.music = null;
    }

    // 伴奏都没加载出来就别进 PlayState 了：`FunkinSound.playMusic` 会在
    // `Assets.getSound` 里踩同一处 lime 空引用（见 `checkLoadSong` 的注释），
    // 结果只是把崩溃点从加载页挪到游玩页，用户看到的仍然是"卡住/崩了"。
    // 直接退回选歌，并把是哪个文件缺了写进日志。
    //
    // **但 playtest 不算**：`overrideMusic` 的时候 `PlayState` 根本不读这个符号，
    // 它用编辑器已经解码好的 `FlxG.sound.music`。这里再判死就等于「Psych 歌点了 Enter
    // 什么都进不去」—— 注册表里 `songs/<id>/Inst` 对模组歌曲通常不存在，正是这条判死的
    // 主要受害者。
    if (failedInstrumental != null && playParams != null && playParams.overrideMusic != true)
    {
      trace('[LoadingState] 伴奏缺失，放弃进入歌曲：$failedInstrumental');
      // 不带参数地回选歌界面：`rememberedCharacterId` 万一是个失效的角色 id，
      // `FreeplayState` 构造会把它原样交给 `PlayerRegistry`，那就从"进不了歌"
      // 变成"连选歌都进不去"了。
      FlxG.switchState(() -> new funkin.ui.freeplay.FreeplayState());
      return;
    }

    if (asSubState)
    {
      // ★ 这里原来写的是 `FlxG.state.openSubState(cast target)`，而 `target` 的类型是
      // `NextState` —— `loadPlayState()` 传进来的实际是 `() -> PlayState` 这个**闭包**，
      // 不是实例。`cast` 把编译器的类型检查绕过去了，所以一直能编译；运行期
      // `openSubState()` 收到的是一个函数，子状态根本没打开 ——
      // 表现就是「加载页一闪，又回到编辑器」。
      //
      // 先把 `NextState` 的三种形态（实例 / Class / `() -> FlxState`）统一解析成实例。
      var resolved:Dynamic = target;

      if (Reflect.isFunction(resolved))
      {
        resolved = resolved();
      }
      else if (Std.isOfType(resolved, Class))
      {
        resolved = Type.createInstance(cast resolved, []);
      }

      this.close();

      if (resolved == null)
      {
        trace('[LoadingState] playtest 目标状态构造失败（playStateCtor 返回 null），留在编辑器。');
        return;
      }

      // 判据必须是 `FlxBasic`，**不是** `openfl.display.DisplayObject`：
      // flixel 自己管理渲染列表，`FlxState` / `FlxSubState` 都继承 `FlxBasic`，
      // 和 OpenFL 的显示对象体系没有关系。写成 DisplayObject 会把正确的
      // `funkin.play.PlayState` 判成「不是可显示对象」而直接 return。
      if (!Std.isOfType(resolved, flixel.FlxBasic))
      {
        trace('[LoadingState] playtest 目标不是 Flixel 对象（实际类型 '
          + Std.string(Type.getClass(resolved)) + '），留在编辑器。');
        return;
      }

      trace('[LoadingState] playtest 打开子状态：' + Std.string(Type.getClass(resolved)));
      FlxG.state.openSubState(cast resolved);
    }
    else
    {
      // 切换前清理缓存（与原直接切换分支保持一致）
      FlxG.signals.preStateSwitch.addOnce(function()
      {
        funkin.FunkinMemory.clearFreeplay();
        funkin.FunkinMemory.purgeCache(true);
      });

      // 帘幕盖满之后才 `switchState()`。原来这里是无条件硬切：加载页停在亮柠檬绿上，
      // 下一帧直接变成 `PlayState` 的第一帧 —— 那几百毫秒的同步 `create()` 就裸露在
      // 玩家眼前（表现是"点了之后画面僵一下"）。`coverState()` 把这一段遮住。
      //
      // **这里不能写 `skipNextTransIn = true`。** `PlayState` 继承的是 `MusicBeatSubState`
      // → `FlxSubState` → `FlxState`，**没有** `FlxTransitionableState.transitionIn()`，
      // 这个静态标记不会被它消费，只会一路漏给"下一个创建出来的 `MusicBeatState`"
      // （退歌回主菜单时黑场淡入被莫名跳过）。主菜单那条链上写它是为了压掉目标 State 的
      // 黑场，而这里的 `PlayState` 本来就没有黑场。
      FlatWipe.coverState(SWITCH_COVER_DURATION, () ->
      {
        FlxG.switchState(target);
      });
    }
  }

  static function getSongPath():String
  {
    return Paths.inst(PlayState.instance?.currentSong.id ?? throw 'Cannot retrieve song path');
  }

  static var stageDirectory:String = "shared";

  /**
   * Starts the transition to a new `PlayState` to start a new song.
   * First switches to the `LoadingState` if assets need to be loaded.
   * @param params The parameters for the next `PlayState`.
   * @param asSubState Whether to open as a substate rather than switching to the `PlayState`.
   * @param shouldStopMusic Whether to stop the current music while loading.
   */
  /** 以 LoadingState 的视觉样式执行一次自定义转场（用于 Psych/CNE 的进入与退出）。 */
  public static function transition(action:Void->Void, ?duration:Float = 0.85):Void
  {
    final state = new LoadingState(() -> new flixel.FlxState(), false, null, action);
    final d:Float = duration == null ? 0.85 : duration;
    final mul:Float = switch (funkin.Preferences.transitionSpeed)
    {
      case 'Off': 0.05;
      case 'Fast': 0.6;
      case 'Slow': 1.5;
      default: 1.0;
    };
    state.customDuration = d * mul;
    FlxG.switchState(state);
  }

  public static function loadPlayState(params:PlayStateParams, shouldStopMusic = false, asSubState = false, ?onConstruct:PlayState->Void):Void
  {
    // Psych/Codename 歌在 Freeplay 里可能是还没解析谱面的轻量外壳（选中后才异步加载）。
    // 不管从哪条路进歌（Freeplay / 联机 / 剧情 / 存档直进），这里都同步兜底加载完整版，
    // 保证后面的 cacheCharts()/getDifficulty() 拿到真实谱面。
    #if sys
    if (params != null && params.targetSong != null)
    {
      final songId:String = params.targetSong.id;
      if (funkin.data.song.SongRegistry.instance.isPsychSongPending(songId))
      {
        final loadedSong:Null<funkin.play.song.Song> = funkin.data.song.SongRegistry.instance.ensurePsychSongLoaded(songId);
        if (loadedSong != null) params.targetSong = loadedSong;
      }
    }
    #end

    // 路线 2：全局 Codename 模式且存在配套 CNE 运行时，进入歌曲时交由其原版运行时启动；
    // 菜单/设置等前端仍保留当前修改的 source，玩家可随时返回设置切回本体引擎。
    #if sys
    if (!asSubState && funkin.system.EngineMode.isCurrentModeRestricted())
    {
      final requestedSongId:Null<String> = params != null && params.targetSong != null ? params.targetSong.id : null;
      if (!funkin.system.EngineMode.canRunSongInCurrentMode(requestedSongId))
      {
        trace('[EngineMode] Song "$requestedSongId" cannot run in ${funkin.system.EngineMode.currentMode()} mode, returning to Freeplay.');
        FlxG.switchState(new funkin.ui.freeplay.FreeplayState());
        return;
      }
    }
    if (!asSubState && funkin.system.CneRuntime.canRun())
    {
      // 先切到 LoadingState 样式的转场状态，等旧前端状态销毁后再切换 CNE 资源根目录/清缓存。
      LoadingState.transition(function()
      {
        funkin.system.CneRuntime.enterSong(params);
      });
      return;
    }
    if (!asSubState && funkin.system.PsychSourceRuntime.canRun())
    {
      // 先切到 LoadingState 样式的转场状态，避免在旧前端状态下切换 CWD 与 Psych 资源。
      LoadingState.transition(function()
      {
        if (!funkin.system.PsychSourceRuntime.enterSong(params))
        {
          funkin.system.PsychSourceRuntime.restoreFrontend();
          LoadingState.loadPlayState(params, shouldStopMusic, false, onConstruct);
        }
      });
      return;
    }
    #end

    var daChart:Null<SongDifficulty> = params.targetSong?.getDifficulty(params.targetDifficulty ?? Constants.DEFAULT_DIFFICULTY,
      params.targetVariation ?? Constants.DEFAULT_VARIATION);

    var daStage:Null<Stage> = funkin.data.stage.StageRegistry.instance.fetchEntry(daChart?.stage ?? Constants.DEFAULT_STAGE);
    stageDirectory = daStage?._data?.directory ?? "shared";
    Paths.setCurrentLevel(stageDirectory);

    if (funkin.ui.FullScreenScaleMode.instance != null) funkin.ui.FullScreenScaleMode.instance.onMeasurePostAwait();

    // 仿 NovaFlare：按歌曲来源/引擎模式直接选择 PlayState 类（PlayState 或 CodenamePlayState）。
    var playStateCtor:() -> PlayState = function()
    {
      return funkin.system.EngineMode.createPlayState(params);
    };

    if (onConstruct != null)
    {
      playStateCtor = function()
      {
        return funkin.system.EngineMode.createPlayState(params, onConstruct);
      };
    }

    // 所有平台统一走 LoadingState（进歌时显示加载动画，资源已预加载时快速通过 MIN_TIME）
    var loadStateCtor = function()
    {
      var result = new LoadingState(playStateCtor, shouldStopMusic, params);
      @:privateAccess
      result.asSubState = asSubState;
      return result;
    }
    if (asSubState)
    {
      FlxG.state.openSubState(cast loadStateCtor());
    }
    else
    {
      FlxG.switchState(loadStateCtor);
    }
  }

  #if NO_PRELOAD_ALL
  static function isSoundLoaded(path:String):Bool
  {
    return OpenFLAssets.cache.hasSound(path);
  }

  static function isLibraryLoaded(library:String):Bool
  {
    return Assets.getLibrary(library) != null;
  }
  #else
  static function preloadLevelAssets():Void
  {
    // TODO: This section is a hack! Redo this later when we have a proper asset caching system.
    // FunkinSprite.preparePurgeCache();
    // funkin.FunkinMemory.purgeSoundCache();

    // List all image assets in the level's library.

    // This is crude and I want to remove it when we have a proper asset caching system.
    // TODO: Get rid of this junk!
    // var library = PlayStatePlaylist.campaignId != null ? openfl.utils.Assets.getLibrary(PlayStatePlaylist.campaignId) : null;

    // if (library == null) return; // We don't need to do anymore precaching.

    // var assets = library.list(lime.utils.AssetType.IMAGE);
    // trace('Got ${assets.length} assets: ${assets}');

    // TODO: assets includes non-images! This is a bug with Polymod
    // for (asset in assets)
    // {
    //   // Exclude items of the wrong type.
    //   var path = '${PlayStatePlaylist.campaignId}:${asset}';
    //   // TODO DUMB HACK DUMB HACK why doesn't filtering by AssetType.IMAGE above work
    //   // I will fix this properly later I swear -eric
    //   if (!path.endsWith('.png')) continue;

    //   new Future<String>(function() {
    //     FunkinSprite.cacheTexture(path);
    //     // Another dumb hack: FlxAnimate fetches from OpenFL's BitmapData cache directly and skips the FlxGraphic cache.
    //     // Since FlxGraphic tells OpenFL to not cache it, we have to do it manually.
    //     if (path.endsWith('spritemap1.png'))
    //     {
    //       trace('Preloading FlxAnimate asset: ${path}');
    //       openfl.Assets.getBitmapData(path, true);
    //     }
    //     return 'Done precaching ${path}';
    //   }, true);

    //   trace('Queued ${path} for precaching');
    //   // FunkinSprite.cacheTexture(path);
    // }

    // FunkinSprite.cacheAllNoteStyleTextures(noteStyle) // This will replace the stuff above!
    // FunkinSprite.cacheAllCharacterTextures(player)
    // FunkinSprite.cacheAllCharacterTextures(girlfriend)
    // FunkinSprite.cacheAllCharacterTextures(opponent)
    // FunkinSprite.cacheAllStageTextures(stage)
    // FunkinSprite.cacheAllSongTextures(stage)

    // FunkinSprite.purgeCache();
  }
  #end

  override function destroy():Void
  {
    super.destroy();

    callbacks = null;
  }

  static function initSongsManifest():Future<AssetLibrary>
  {
    var id = 'songs';
    var promise = new Promise<AssetLibrary>();

    var library = LimeAssets.getLibrary(id);

    if (library != null)
    {
      return Future.withValue(library);
    }

    var path = id;
    var rootPath = null;

    @:privateAccess
    var libraryPaths = LimeAssets.libraryPaths;
    if (libraryPaths.exists(id))
    {
      path = libraryPaths[id] ?? path;
      rootPath = Path.directory(path);
    }
    else
    {
      if (path.endsWith('.bundle'))
      {
        rootPath = path;
        path += '/library.json';
      }
      else
      {
        rootPath = Path.directory(path);
      }
      @:privateAccess
      path = LimeAssets.__cacheBreak(path);
    }

    AssetManifest.loadFromFile(path, rootPath).onComplete(function(manifest)
    {
      if (manifest == null)
      {
        promise.error('Cannot parse asset manifest for library \'' + id + '\'');
        return;
      }

      var library = AssetLibrary.fromManifest(manifest);

      if (library == null)
      {
        promise.error('Cannot open library \'' + id + '\'');
      }
      else
      {
        @:privateAccess
        LimeAssets.libraries.set(id, library);
        library.onChange.add(LimeAssets.onChange.dispatch);
        promise.completeWith(Future.withValue(library));
      }
    }).onError(function(_)
    {
        promise.error('There is no asset library with an ID of \'' + id + '\'');
    });

    return promise.future;
  }

  public static function transitionToState(state:NextState, stopMusic:Bool = false):Void
  {
    FlxG.switchState(() -> new LoadingState(state, stopMusic));
  }

  /**
   * 通用「加载页 → 目标 State」切换（novaflare 的 `LoadingState.loadAndSwitchState`）。
   *
   * 与 {@link transitionToState} 等价，保留两个名字是为了方便脚本/旧代码迁移。
   */
  public static function loadAndSwitchState(target:NextState, stopMusic:Bool = false):Void
  {
    transitionToState(target, stopMusic);
  }
}

@:nullSafety
class MultiCallback
{
  public var callback:Void->Void;
  public var logId:Null<String>;
  public var length(default, null) = 0;
  public var numRemaining(default, null) = 0;

  var unfired = new Map<String, Void->Void>();
  var fired = new Array<String>();

  public function new(callback:Void->Void, ?logId:String)
  {
    this.callback = callback;
    this.logId = logId;
  }

  public function add(id = 'untitled'):Void->Void
  {
    id = '$length:$id';
    length++;
    numRemaining++;
    var func:Void->Void = function()
    {
      if (unfired.exists(id))
      {
        unfired.remove(id);
        fired.push(id);
        numRemaining--;

        if (logId != null) log('fired $id, $numRemaining remaining');

        if (numRemaining == 0)
        {
          if (logId != null) log('all callbacks fired');
          callback();
        }
      }
      else
        log('already fired $id');
    }
    unfired[id] = func;
    return func;
  }

  inline function log(msg):Void
  {
    if (logId != null) trace('$logId: $msg');
  }

  public function getFired():Array<String> return fired.copy();

  public function getUnfired():Array<Void->Void> return unfired.array();

  /**
   * Perform an FlxG.switchState with a nice transition
   * @param state
   * @param transitionTex
   * @param time
   */
  public static function coolSwitchState(state:NextState, transitionTex:String = "shaderTransitionStuff/coolDots", time:Float = 2)
  {
    var screenShit:FunkinSprite = FunkinSprite.create('shaderTransitionStuff/coolDots');
    var screenWipeShit:ScreenWipeShader = new ScreenWipeShader();

    screenWipeShit.funnyShit.input = screenShit.pixels;
    FlxTween.tween(screenWipeShit, {daAlphaShit: 1}, time, {
      ease: FlxEase.quadInOut,
      onComplete: function(twn)
      {
        screenShit.destroy();
        FlxG.switchState(state);
      }
    });
    FlxG.camera.filters = [new ShaderFilter(screenWipeShit)];
  }
}
