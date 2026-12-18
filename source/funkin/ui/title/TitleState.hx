package funkin.ui.title;

import flixel.FlxSubState;
import flixel.graphics.frames.FlxAtlasFrames;
import flixel.group.FlxGroup;
import flixel.input.gamepad.FlxGamepad;
import funkin.ui.FullScreenScaleMode;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import flixel.util.FlxDirectionFlags;
import flixel.util.FlxTimer;
import funkin.util.HapticUtil;
import funkin.graphics.shaders.ColorSwap;
import funkin.graphics.shaders.LeftMaskShader;
import funkin.graphics.FunkinSprite;
import funkin.modding.PersonalizationAssets;
import funkin.Preferences;
import funkin.ui.MusicBeatState;
import funkin.audio.FunkinSound;
import funkin.ui.AtlasText;
import funkin.data.announcement.AnnouncementCenter;
import openfl.Assets;
import funkin.ui.mainmenu.MainMenuState;
import funkin.ui.transition.FlatWipe;
#if mobile
import funkin.util.TouchUtil;
import funkin.util.SwipeUtil;
#end
import flixel.text.FlxText;
import StringTools;

class TitleState extends MusicBeatState
{
  /**
   * Only play the credits once per session.
   */
  public static var initialized:Bool = false;

  /**
   * 还没弹过光敏性警告（弹过之后置 false，被谁顶掉都不会再弹第二次）。
   */
  var warningPending:Bool = false;

  /**
   * 开场是否已经排上，防止 `updateBootFlow()` 每帧重复触发 `beginTitleSequence()`。
   */
  var introScheduled:Bool = false;

  var blackScreen:FunkinSprite;
  var credGroup:FlxGroup;
  var textGroup:FlxGroup;

  var curWacky:Array<String> = [];
  var lastBeat:Int = 0;
  var swagShader:ColorSwap;

  // NEW! Buffer for the number cheat "67"
  var numberBuffer:String = "";
  var memePic:FunkinSprite;

  // NEW! Flag to prevent re-triggering while meme is visible
  var showingMeme:Bool = false;

  override public function create():Void
  {
    super.create();
    swagShader = new ColorSwap();

    curWacky = FlxG.random.getObject(getIntroTextShit());
    // Belt-and-braces: never let a broken introText.txt leave this null.
    if (curWacky == null || curWacky.length == 0) curWacky = DEFAULT_INTRO_TEXT.copy();
    funkin.FunkinMemory.cacheSound(Paths.music('girlfriendsRingtone/girlfriendsRingtone'));

    // 光敏性癫痫警告。标题开场本身就是强闪烁，所以它必须挡在开场之前。
    //
    // 「只在第一次启动游戏时显示」靠的是存档标记 `Preferences.seenPhotosensitivityWarning`：
    // 进程内的 `shownThisSession` 只能挡住「从主菜单退回标题页」，关掉游戏再进来就又弹一次，
    // 那不符合需求。两处都为真才算看过。
    if (PhotosensitivityWarning.shownThisSession || Preferences.seenPhotosensitivityWarning)
    {
      introScheduled = true;
      beginTitleSequence();
    }
    else
    {
      // 这里**不能**直接 `openSubState`：模组的 Module 脚本在 `super.create()` 里就收到了
      // CREATE 事件，有的会在这时抢一个自己的警示弹窗；而 flixel 的 `openSubState` 是覆盖式的
      // （`resetSubState()` 会把现有子状态 destroy 掉），谁后请求谁生效。
      // 一旦我们的警告被顶掉，它「关掉后开场」的回调就再也不会执行 —— `startIntro()` 没跑过，
      // `initialized` 永远是 false，标题页停在空画面且按什么键都没反应，正是「进不到主界面」。
      // 所以延迟到 `updateBootFlow()` 里逐帧推进，只认「屏幕上还有没有子状态」。
      warningPending = true;

      // 模组可能在我们之前就抢着弹了自己的警示（比如 `SeizureWarning` 模块）。
      // 监听一次「有子状态被打开」，遇到别人的就直接放弃我们这份，免得叠两层警示。
      subStateOpened.add(onSubStateOpened);
    }
  }

  /**
   * 别人（模组脚本）抢先弹了子状态时，认定警示已经有人负责，跳过我们自己的那一份。
   */
  function onSubStateOpened(sub:FlxSubState):Void
  {
    if (introScheduled || !warningPending) return;
    if (Std.isOfType(sub, PhotosensitivityWarning)) return;

    trace('[TitleState] 已有脚本打开子状态，跳过内置光敏性警告。');
    warningPending = false;
    PhotosensitivityWarning.shownThisSession = true;
  }

  /**
   * 启动流程控制器：先放光敏性警告，屏幕上不再有子状态了才开场。
   *
   * 不用「警告关掉后回调开场」那套，是因为任何脚本（模组的 Module、脚本弹窗）都能在中间插一个
   * 子状态，而 flixel 的 `openSubState()` 会把现有子状态直接销毁 —— 回调没了，开场也就永远不会
   * 开始。这里改成只看「当前有没有子状态」：没有就轮到下一步，谁插队都不会把流程锁死。
   */
  function updateBootFlow():Void
  {
    if (introScheduled) return;

    // 还有子状态（我们的警告、模组的警示、脚本弹窗）就先等着。
    // 注意 `subState` 要等 `resetSubState()` 才赋值，正在请求中的那个也算。
    if (subState != null) return;
    if (@:privateAccess _requestedSubState != null) return;

    if (!warningPending)
    {
      trace('[TitleState] 开场（光敏性警告已关闭或由脚本代劳）。');
      introScheduled = true;
      beginTitleSequence();
      return;
    }

    // 先标记再弹，警告就算被脚本顶掉也不会重复弹第二次。
    warningPending = false;
    PhotosensitivityWarning.shownThisSession = true;
    openSubState(new PhotosensitivityWarning());
  }

  /**
   * 原来的「延迟一秒再开场」逻辑，抽出来是因为光敏性警告要把开场推迟到玩家关掉它之后。
   */
  function beginTitleSequence():Void
  {
    if (!initialized)
    {
      new FlxTimer().start(1, function(tmr:FlxTimer)
      {
        startIntro();
      });
    }
    else
    {
      startIntro();
    }
  }

  var logoBl:FunkinSprite;
  var gfDance:FunkinSprite;
  var danceLeft:Bool = false;
  var titleText:FunkinSprite;
  var maskShader = new LeftMaskShader();

  /**
   * 给 `logoBl` 挂图集并建动画，优先用「个性化」里选的模组 logo。
   *
   * 加载失败（图集被删、xml 坏了、png 少了）就静默回退原版，不能让标题页挂掉 ——
   * 玩家改存档 / 卸模组之后经常出现这种状态，标题页是启动必经之路。
   *
   * 原版图集也读不到时**什么都不做**：`logoBl.frames = null` 会让 flixel 内部解引用崩掉，
   * 那是同一个函数里另一处 untested 的坑（原来的代码同样没防）。宁可不画 logo。
   */
  function setupLogoAtlas():Void
  {
    final customId:String = Preferences.personalizedTitleLogo;
    var frames:Null<FlxAtlasFrames> = null;

    if (customId.length > 0)
    {
      frames = PersonalizationAssets.loadAtlas(customId);
      if (frames == null)
      {
        trace(' WARNING '.warning() + '[TitleState] Could not load the personalized title logo "$customId", falling back to the base one.');
      }
    }

    if (frames == null) frames = Paths.getSparrowAtlas('logoBumpin');

    if (frames == null)
    {
      trace(' WARNING '.warning() + '[TitleState] Could not load "logoBumpin" either, the title logo will be hidden.');
      logoBl.visible = false;
      return;
    }

    final prefix:String = PersonalizationAssets.resolvePrefix(frames, 'logo bumpin', PersonalizationAssets.firstFramePrefix(frames));

    logoBl.frames = frames;
    logoBl.animation.addByPrefix('bump', prefix, 24);
    logoBl.animation.play('bump');
  }

  /**
   * 给 `gfDance` 挂图集并建左右两段摆动动画，优先用「个性化」里选的模组 GF。
   *
   * 帧下标不再写死 `[30, 0..14] / [15..29]`：模组图集的帧数经常不是 30，写死的话
   * 越界的下标会被 `addByIndices` 静默丢掉，动画只剩一半甚至什么都不播。这里按实际帧数
   * 对半切，并把最后一帧接到第一段开头（原版那个 `30` 就是干这个的），接缝不跳。
   */
  function setupGirlfriendAtlas():Void
  {
    final customId:String = Preferences.personalizedTitleGirlfriend;
    var frames:Null<FlxAtlasFrames> = null;

    if (customId.length > 0)
    {
      frames = PersonalizationAssets.loadAtlas(customId);
      if (frames == null)
      {
        trace(' WARNING '.warning() + '[TitleState] Could not load the personalized title GF "$customId", falling back to the base one.');
      }
    }

    if (frames == null) frames = Paths.getSparrowAtlas('gfDanceTitle');

    if (frames == null)
    {
      trace(' WARNING '.warning() + '[TitleState] Could not load "gfDanceTitle" either, the title GF will be hidden.');
      gfDance.visible = false;
      return;
    }

    final gfPrefix:String = PersonalizationAssets.resolvePrefix(frames, 'gfDance', PersonalizationAssets.firstFramePrefix(frames));
    gfDance.frames = frames;

    final frameCount:Int = (frames == null || frames.frames == null) ? 0 : frames.frames.length;
    if (frameCount < 2)
    {
      // 只有一帧的图集：不切段，直接循环那一帧，至少还能显示。
      gfDance.animation.addByPrefix('danceLeft', gfPrefix, 24);
      gfDance.animation.addByPrefix('danceRight', gfPrefix, 24);
    }
    else
    {
      final half:Int = Std.int(frameCount / 2);

      final leftIndices:Array<Int> = [frameCount - 1];
      for (i in 0...half)
        leftIndices.push(i);

      final rightIndices:Array<Int> = [];
      for (i in half...frameCount)
        rightIndices.push(i);

      gfDance.animation.addByIndices('danceLeft', gfPrefix, leftIndices, '', 24, false);
      gfDance.animation.addByIndices('danceRight', gfPrefix, rightIndices, '', 24, false);
    }

    // 先播一段：`addByIndices` 只是建动画，不 play 的话开场到第一拍之间 GF 是整个透明的
    // （帧没设，`frame` 为空 → 什么都不画）。
    gfDance.animation.play('danceLeft');
  }

  function startIntro():Void
  {
    if (!initialized || FlxG.sound.music == null) playMenuMusic();

    persistentUpdate = true;

    var bg:FunkinSprite = new FunkinSprite(-1).makeSolidColor(FlxG.width + 2, FlxG.height, FlxColor.BLACK);
    bg.screenCenter();
    add(bg);

    logoBl = new FunkinSprite(-150 + (FullScreenScaleMode.gameCutoutSize.x / 2.5), -100);
    setupLogoAtlas();
    logoBl.shader = swagShader.shader;
    logoBl.updateHitbox();

    gfDance = new FunkinSprite((FlxG.width * 0.4) + FullScreenScaleMode.gameCutoutSize.x / 2.5, FlxG.height * 0.07);
    setupGirlfriendAtlas();
    gfDance.shader = swagShader.shader;

    add(logoBl);
    add(gfDance);

    var titleTextPath:String = 'title-screen-text' #if mobile + '-mobile' #end;

    // On mobile, the text is shifted more to the left to center it properly.
    titleText = FunkinSprite.createTextureAtlas(#if mobile 50 #else 100 #end + (FullScreenScaleMode.gameCutoutSize.x / 2), FlxG.height * 0.8, titleTextPath, {
      cacheOnLoad: true
    });
    titleText.anim.addByFrameLabel('idle', "Idle", 24);
    titleText.anim.addByFrameLabel('press', "Confirm", 24);
    titleText.animation.play('idle');
    titleText.updateHitbox();
    titleText.shader = swagShader.shader;

    memePic = new FunkinSprite(0, 0);
    memePic.loadGraphic(Paths.image('memePic')); // 确保图片在 assets/images/memePic.png
    memePic.screenCenter();
    memePic.visible = false;
    add(memePic);

    add(titleText);

    if (!initialized) // Fix an issue where returning to the credits would play a black screen.
    {
      credGroup = new FlxGroup();
      add(credGroup);
    }

    textGroup = new FlxGroup();

    blackScreen = bg.clone();

    if (credGroup != null)
    {
      credGroup.add(blackScreen);
      credGroup.add(textGroup);
    }

    // 版本号只在主菜单左下角的半透明底板里显示（见 `MusicBeatState.createVersionTexts`），
    // 标题页不再重复一遍；顺手把水印也藏掉，免得开场全屏背景里只剩一行孤零零的版本号。
    if (leftWatermarkText != null) leftWatermarkText.visible = false;

    FlxG.mouse.visible = false;

    if (initialized) skipIntro();
    else
      initialized = true;
  }

  function playMenuMusic():Void
  {
    var shouldFadeIn:Bool = (FlxG.sound.music == null);
    // Load music. Includes logic to handle BPM changes.
    FunkinSound.playMusic('freakyMenu', {
      startingVolume: 0.0,
      overrideExisting: true,
      restartTrack: false,
      // Continue playing this music between states, until a different music track gets played.
      persist: true
    });
    // Fade from 0.0 to 1 over 4 seconds
    if (shouldFadeIn) FlxG.sound.music.fadeIn(4.0, 0.0, 1.0);

    // 按 freakyMenu 的 BPM 每拍 bump 屏幕。
    menuBumpEnabled = true;
  }

  /**
   * Fallback shown when no usable intro text could be loaded.
   * Mods may override `data/introText.txt`; some ship a 0-byte placeholder (e.g. BF-31world),
   * which used to leave `curWacky` as `null` and crash the title screen on beat 9.
   */
  static final DEFAULT_INTRO_TEXT:Array<String> = ['周五放克', '汉化版'];

  function getIntroTextShit():Array<Array<String>>
  {
    var fullText:String = null;

    // A missing or unreadable introText.txt must never take down the title screen.
    try
    {
      fullText = Assets.getText(Paths.txt('introText'));
    }
    catch (e:Dynamic)
    {
      fullText = null;
    }

    // Split into lines and remove empty lines.
    // NOTE: Strip CR as well, otherwise Windows CRLF files leave a trailing '\r'
    // glued onto the second half of every entry.
    var firstArray:Array<String> = [];
    if (fullText != null)
    {
      for (line in fullText.split('\n'))
      {
        var trimmed:String = StringTools.trim(StringTools.replace(line, '\r', ''));
        if (trimmed != '') firstArray.push(trimmed);
      }
    }

    var swagGoodArray:Array<Array<String>> = [];

    for (i in firstArray)
    {
      var halves:Array<String> = i.split('--');
      // A line without a '--' separator yields a single-element array, which would make
      // `curWacky[1]` read out of bounds later on. Pad it so every entry has two halves.
      if (halves.length < 2) halves.push('');
      swagGoodArray.push(halves);
    }

    if (swagGoodArray.length == 0)
    {
      swagGoodArray.push(DEFAULT_INTRO_TEXT.copy());
    }

    return swagGoodArray;
  }

  /**
   * Safe accessor for `curWacky`, so a malformed intro text file can never crash `beatHit()`.
   */
  inline function curWackyAt(index:Int):String
  {
    if (curWacky == null || index < 0 || index >= curWacky.length) return '';
    var value:String = curWacky[index];
    return value == null ? '' : value;
  }

  var transitioning:Bool = false;

  override function update(elapsed:Float):Void
  {
    FlxG.bitmapLog.add(FlxG.camera.buffer);

    #if (desktop || android)
    // Pressing BACK on the title screen should close the game.
    // This lets you exit without leaving fullscreen mode.
    // Only applicable on desktop and Android.
    if (#if android FlxG.android.justReleased.BACK || #end controls.BACK_P)
    {
      openfl.Lib.application.window.close();
    }
    #end

    Conductor.instance.update();

    funkin.input.Cursor.hide();

    if (FlxG.keys.justPressed.Y)
    {
      FlxTween.cancelTweensOf(FlxG.stage.window, ['x', 'y']);
      FlxTween.tween(FlxG.stage.window, {x: FlxG.stage.window.x + 300}, 1.4, {ease: FlxEase.quadInOut, type: PINGPONG, startDelay: 0.35});
      FlxTween.tween(FlxG.stage.window, {y: FlxG.stage.window.y + 100}, 0.7, {ease: FlxEase.quadInOut, type: PINGPONG});
    }

    if (FlxG.sound.music != null) Conductor.instance.update(FlxG.sound.music.time);

    updateMenuBump(elapsed);

    // 警告 → 开场，逐帧推进（见 updateBootFlow 的注释）。
    updateBootFlow();

    // 手动打开公告栏。`I` 在标题页没被占用（开场只认 ENTER / 触摸 / 手柄 START），
    // 所以不会和「按任意键开始」抢输入；手机上仍然靠开场自动弹的那次。
    // `subState == null`：弹窗一开，标题页的 update 会被 `persistentUpdate = false` 停掉，
    // 这里再判一次是为了盖住「已经请求开子状态、下一帧才真正创建」那个空隙。
    if (skippedIntro && !transitioning && subState == null && FlxG.keys.justPressed.I)
    {
      AnnouncementCenter.openBoard(this);
    }

    // do controls.PAUSE | controls.ACCEPT instead?
    var pressedEnter:Bool = FlxG.keys.justPressed.ENTER #if mobile || (TouchUtil.justReleased && !SwipeUtil.justSwipedAny) #end;

    var gamepad:FlxGamepad = FlxG.gamepads.lastActive;

    if (gamepad != null)
    {
      if (gamepad.justPressed.START || gamepad.justPressed.ACCEPT) pressedEnter = true;
    }

    // If you spam Enter, we should skip the transition.
    if (pressedEnter && transitioning && skippedIntro)
    {
      moveToMainMenu();
    }

    if (pressedEnter && !transitioning && skippedIntro)
    {
      if (FlxG.sound.music != null) FlxG.sound.music.onComplete = null;
      titleText.animation.play('press');
      FlxG.camera.flash(FlxColor.WHITE, 1);
      FunkinSound.playOnce(Paths.sound('confirmMenu'), 0.7);
      transitioning = true;

      #if FEATURE_HAPTICS
      HapticUtil.vibrate(0.1, 0.5, 0.5);
      #end

      new FlxTimer().start(2, function(tmr:FlxTimer)
      {
        moveToMainMenu();
      });
    }
    if (pressedEnter && !skippedIntro && initialized) skipIntro();

    if ((FlxG.sound.music?.volume ?? 1.0) < 0.8 && initialized)
    {
      FlxG.sound.music.volume += 0.5 * elapsed;
    }

    // TODO: Maybe use the dxdy method for swiping instead.
    if (controls.UI_LEFT #if mobile || SwipeUtil.justSwipedLeft #end) swagShader.update(-elapsed * 0.1);
    if (controls.UI_RIGHT #if mobile || SwipeUtil.justSwipedRight #end) swagShader.update(elapsed * 0.1);
    if (!cheatActive && skippedIntro) cheatCodeShit();

    // NEW! Check for the number cheat "67"
    if (!cheatActive && skippedIntro) checkNumberCheat();

    super.update(elapsed);
  }

  function moveToMainMenu():Void
  {
    // 清缓存是同步重活，挪进帘幕盖住之后的回调里 —— 那是这段路上唯一可能卡一下的地方。
    FlatWipe.leaveTo(() ->
    {
      funkin.FunkinMemory.purgeCache();
      return new MainMenuState();
    });
  }

  override function draw()
  {
    super.draw();
  }

  var cheatArray:Array<Int> = [0x0001, 0x0010, 0x0001, 0x0010, 0x0100, 0x1000, 0x0100, 0x1000];
  var curCheatPos:Int = 0;
  var cheatActive:Bool = false;

  function cheatCodeShit():Void
  {
    if (controls.NOTE_DOWN_P || controls.UI_DOWN_P #if mobile || SwipeUtil.justSwipedUp #end) codePress(FlxDirectionFlags.DOWN.toInt());
    if (controls.NOTE_UP_P || controls.UI_UP_P #if mobile || SwipeUtil.justSwipedDown #end) codePress(FlxDirectionFlags.UP.toInt());
    if (controls.NOTE_LEFT_P || controls.UI_LEFT_P #if mobile || SwipeUtil.justSwipedLeft #end) codePress(FlxDirectionFlags.LEFT.toInt());
    if (controls.NOTE_RIGHT_P || controls.UI_RIGHT_P #if mobile || SwipeUtil.justSwipedRight #end) codePress(FlxDirectionFlags.RIGHT.toInt());
  }

  function codePress(input:Int):Void
  {
    if (input == cheatArray[curCheatPos])
    {
      curCheatPos += 1;
      if (curCheatPos >= cheatArray.length) startCheat();
    }
    else
      curCheatPos = 0;
  }

  function startCheat():Void
  {
    cheatActive = true;

    FunkinSound.playMusic('girlfriendsRingtone', {
      startingVolume: 0.0,
      overrideExisting: true,
      restartTrack: true
    });

    FlxG.sound.music.fadeIn(4.0, 0.0, 1.0);

    FlxG.camera.flash(FlxColor.WHITE, 1);
    FunkinSound.playOnce(Paths.sound('confirmMenu'), 0.7);
  }

  // NEW! Number cheat handler – now with 3‑second meme display
  function checkNumberCheat():Void
  {
    // If meme is currently visible, ignore further inputs
    if (showingMeme) return;

    if (FlxG.keys.justPressed.SIX)
    {
      numberBuffer += "6";
    }
    else if (FlxG.keys.justPressed.SEVEN)
    {
      numberBuffer += "7";
    }
    else if (FlxG.keys.justPressed.ANY)
    {
      // Pressing any other key resets the buffer
      numberBuffer = "";
    }

    // Keep only last 2 digits
    if (numberBuffer.length > 2) numberBuffer = numberBuffer.substring(numberBuffer.length - 2);

    // If buffer exactly matches "67", trigger the easter egg
    if (numberBuffer == "67")
    {
      // Show the meme image
      memePic.visible = true;
      showingMeme = true;

      // Play sounds
      FunkinSound.playOnce(Paths.sound('meme1'), 100);
      // You can also play meme2 here or after delay

      // Flash white
      FlxG.camera.flash(FlxColor.WHITE, 1);

      #if FEATURE_HAPTICS
      HapticUtil.vibrate(0.1, 0.5, 0.5);
      #end

      // Wait 3 seconds, then hide the meme and optionally open a URL
      new FlxTimer().start(3.0, function(_)
      {
        FunkinSound.playOnce(Paths.sound('meme2'), 300);
        memePic.visible = false;
        showingMeme = false;

        // (Optional) Open a URL after 3 seconds
        // FlxG.openURL("https://example.com");
      });

      // Clear the buffer to prevent repeated triggering
      numberBuffer = "";
    }
  }

  function createCoolText(textArray:Array<String>):Void
  {
    if (credGroup == null || textGroup == null) return;

    for (i in 0...textArray.length)
    {
      var money:FlxText = new FlxText(0, 0, textArray[i], 42);
      money.setFormat(Paths.uiFont(), 42, 0xFFFFFFFF, "center", 0xFF000000);
      money.screenCenter(X);
      money.y += (i * 60) + 200;
      // credGroup.add(money);
      textGroup.add(money);
    }
  }

  function addMoreText(text:String):Void
  {
    if (credGroup == null || textGroup == null) return;

    HapticUtil.vibrate();

    var coolText:FlxText = new FlxText(0, 0, text.trim(), 42);
    coolText.setFormat(Paths.uiFont(), 42, 0xFFFFFFFF, "center", 0xFF000000);
    coolText.screenCenter(X);
    coolText.y += (textGroup.length * 60) + 200;
    textGroup.add(coolText);
  }

  function deleteCoolText():Void
  {
    if (credGroup == null || textGroup == null) return;

    while (textGroup.members.length > 0)
    {
      // credGroup.remove(textGroup.members[0], true);
      textGroup.remove(textGroup.members[0], true);
    }
  }

  var isRainbow:Bool = false;
  var skippedIntro:Bool = false;

  override function beatHit():Bool
  {
    // super.beatHit() returns false if a module cancelled the event.
    if (!super.beatHit()) return false;

    menuBumpBeat();

    if (!skippedIntro)
    {
      // FlxG.log.add(Conductor.instance.currentBeat);
      // if the user is draggin the window some beats will
      // be missed so this is just to compensate
      if (Conductor.instance.currentBeat > lastBeat)
      {
        // TODO: Why does it perform ALL the previous steps each beat?
        for (i in lastBeat...Conductor.instance.currentBeat)
        {
          switch (i + 1)
          {
            case 1:
              createCoolText(['由', '孜然233333']);
            case 3:
              addMoreText('修改');
            case 4:
              deleteCoolText();
            case 5:
              createCoolText(['原', '周五夜放克']);
            case 7:
              addMoreText('Base game');
            case 8:
              deleteCoolText();
            case 9:
              createCoolText([curWackyAt(0)]);
            case 11:
              addMoreText(curWackyAt(1));
            case 12:
              deleteCoolText();
            case 13:
              addMoreText('Micro');
            case 14:
              // easter egg for when the game is trending with the wrong spelling
              // the random intro text would be "trending--only on x"

              if (curWackyAt(0) == "trending") addMoreText('Engin');
              else
                addMoreText('Engine');
            case 15:
              addMoreText('For');
            case 16:
              addMoreText('Fans');
            case 17:
              skipIntro();
          }
        }
      }
      lastBeat = Conductor.instance.currentBeat;
    }

    if (skippedIntro)
    {
      if (cheatActive && Conductor.instance.currentBeat % 2 == 0) swagShader.update(0.125);

      // 只有真的建好了动画才 play：图集缺失时 `setupLogoAtlas()` 会把 sprite 藏起来，
      // 此时 `exists('bump')` 是 false，硬 play 会让内部 `curAnim` 停在 null 后面被解引用。
      if (logoBl != null && logoBl.animation != null && logoBl.animation.exists('bump'))
      {
        logoBl.animation.play('bump', true);
      }

      danceLeft = !danceLeft;

      if (gfDance != null && gfDance.animation != null)
      {
        final wanted:String = danceLeft ? 'danceRight' : 'danceLeft';
        if (gfDance.animation.exists(wanted)) gfDance.animation.play(wanted);
      }
    }

    return true;
  }

  function skipIntro():Void
  {
    if (!skippedIntro)
    {
      FlxG.camera.flash(FlxColor.WHITE, initialized ? 1 : 4);

      if (credGroup != null) remove(credGroup);
      skippedIntro = true;

      // 开场结束后标题页才真正可操作，这时弹公告不会被开场动画盖住；弹窗是 substate，
      // 会暂停标题页的输入，玩家没关掉之前不会被误触。`AnnouncementCenter` 按 id 去重，
      // 所以退回标题页也不会重复弹。
      //
      // 设置里可以整个关掉（偏好设置 → 启动公告），关掉后连读都不读，标题页直接进。
      new FlxTimer().start(0.6, function(_:FlxTimer)
      {
        // 这 0.6 秒里玩家可能已经按了 ENTER 开始转场：别往一个正在退场的界面上挂弹窗，
        // 否则弹窗会跟 State 一起被销毁，更新提示也就丢了。
        if (FlxG.state != this || transitioning) return;

        // 发现新版本时先弹更新提示（source-nf 的 `OutdatedState` 就是挡在进主菜单之前），
        // 玩家关掉之后再轮到启动公告 —— 两个都是 substate，同时开会互相顶掉。
        if (funkin.util.UpdateChecker.promptIfOutdated(this, showStartupAnnouncement)) return;

        showStartupAnnouncement();
      });
    }
  }

  /**
   * 标题页的启动公告（设置里关掉就整个跳过）。
   */
  function showStartupAnnouncement():Void
  {
    if (!Preferences.showAnnouncements) return;
    AnnouncementCenter.showPopup(this);
  }
}
