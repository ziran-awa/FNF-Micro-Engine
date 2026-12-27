package;

import lime.system.System;
import flixel.FlxG;
import flixel.FlxGame;
import flixel.FlxState;
import funkin.ui.FullScreenScaleMode;
import funkin.Paths;
import funkin.Preferences;
import funkin.PlayerSettings;
import funkin.util.logging.CrashHandler;
import funkin.ui.debug.FunkinDebugDisplay;
import funkin.ui.debug.FunkinDebugDisplay.DebugDisplayMode;
#if hxvlc
import hxvlc.util.Handle;
#end
import openfl.display.Sprite;
import openfl.text.Font;
import openfl.events.Event;
import openfl.Lib;
import openfl.media.Video;
import openfl.net.NetStream;
import funkin.util.WindowUtil;

using funkin.util.AnsiUtil;

/**
 * The main class which initializes HaxeFlixel and starts the game in its initial state.
 */
class Main extends Sprite
{
  var gameWidth:Int = 1280; // Width of the game in pixels (might be less / more in actual pixels depending on your zoom).
  var gameHeight:Int = 720; // Height of the game in pixels (might be less / more in actual pixels depending on your zoom).
  var initialState:Class<FlxState> = funkin.InitState; // The FlxState the game starts with.
  var zoom:Float = -1; // If -1, zoom is automatically calculated to fit the window dimensions.
  var skipSplash:Bool = false; // Play the original HaxeFlixel opening splash (bouncing logo) on boot.

  // You can pretty much ignore everything from here on - your code should go in your states.

  public static function main():Void
  {
    // Set the current working directory for Android and iOS devices
    #if android
    // On Android use the External Files Dir, so saved logs/screenshots sit next to the mods.
    //
    // This runs before the SDL activity is fully initialised, so the JNI call can come back
    // empty. `Sys.setCwd('')` is a no-op that leaves the process in the APK's read-only root,
    // and everything that writes a relative path afterwards fails — `createModRoot()` throwing
    // `Could not create directory:mods` during preload was exactly that. Only chdir into a
    // directory that really exists, and fall back to the app's private storage.
    var androidCwd:String = '';
    try
    {
      androidCwd = extension.androidtools.content.Context.getExternalFilesDir();
    }
    catch (e:Dynamic)
    {
      androidCwd = '';
    }

    if (androidCwd == null || androidCwd.length == 0) androidCwd = lime.system.System.applicationStorageDirectory;

    if (androidCwd != null && androidCwd.length > 0)
    {
      try
      {
        Sys.setCwd(haxe.io.Path.addTrailingSlash(androidCwd));
      }
      catch (e:Dynamic)
      {
        trace(' WARNING '.warning() + 'Could not set the working directory to "$androidCwd": $e');
      }
    }
    #elseif ios
    // On iOS use Documents Dir.
    Sys.setCwd(haxe.io.Path.addTrailingSlash(lime.system.System.documentsDirectory));
    #end

    // We need to make the crash handler LITERALLY FIRST so nothing EVER gets past it.
    CrashHandler.initialize();
    CrashHandler.queryStatus();

    // 安卓：在加载 mod / 资源前先确认手机根目录的存储权限，避免读不到根目录的 mod 与源码引擎资源。
    funkin.system.MobileStorageAccess.ensureRootAccessBlocking();

    Lib.current.addChild(new Main());
  }

  public function new()
  {
    super();

    #if cpp
    // hxcpp's default GC target (25% free space) makes the major collector run every few seconds
    // under Psych mods, whose Lua callbacks allocate heavily - each major pause lands mid-song as
    // a multi-second freeze ("剧烈掉帧", and the slow-callback probe showed the collection itself
    // landing inside `hud.lua.onUpdatePost`/`stage3.lua.onUpdate`). Psych Engine tunes the same
    // knobs in its Main; match it: keep a large free-space floor and a high target so majors are
    // rare, and collect once up front where nothing is on screen.
    try
    {
      cpp.vm.Gc.setMinimumFreeSpace(192 * 1024 * 1024);
      cpp.vm.Gc.setTargetFreeSpacePercentage(400);
      cpp.vm.Gc.run(true);
    }
    catch (e:Dynamic)
    {
    }
    #end

    // Initialize custom logging.
    haxe.Log.trace = funkin.util.logging.AnsiTrace.trace;
    funkin.util.logging.AnsiTrace.traceBF();

    // Get OpenFL to stop complaining so much.
    // You can remove this line if you want to read debug messages.
    openfl.utils._internal.Log.level = openfl.utils._internal.Log.LogLevel.INFO;

    // NOTE: Mod loading and other heavy boot work now run inside `FunkinPreloader`'s chunked
    // boot sequence (it shows real progress on the VFD loading screen while each step runs),
    // which executes before this class is even created.

    if (stage != null)
    {
      init();
    }
    else
    {
      addEventListener(Event.ADDED_TO_STAGE, init);
    }
  }

  function init(?event:Event):Void
  {
    if (hasEventListener(Event.ADDED_TO_STAGE))
    {
      removeEventListener(Event.ADDED_TO_STAGE, init);
    }

    #if (sys && !mobile)
    // Force-kill the game to prevent background processing.
    Lib.current.stage.window.onClose.add(function()
    {
      trace(' EXITING '.bold().bg_red() + ' Game is exiting, cleaning up resources...');

      #if hxvlc
      // Clean up VLC threads to prevent memory leaks.
      hxvlc.util.Handle.dispose();
      #end

      Sys.exit(0);
    });
    #end

    // Manually crash the game when using a software renderer in order to give a nicer error message.
    var context = stage.window.context.type;
    if (context != WEBGL && context != OPENGL && context != OPENGLES)
    {
      var tech:String = #if web "WebGL" #elseif desktop "OpenGL" #else "OpenGL ES" #end;
      var requiredVersion:String = #if web '$tech 1.0 或更高版本' #elseif desktop '$tech 3.0 或更高版本' #else '$tech 2.0 或更高版本' #end;
      var desc:String = '无法创建 $tech 渲染上下文，游戏没法开始渲染。\n\n';
      #if web
      desc += '请确认显卡支持 $requiredVersion、显卡驱动已更新，并且在浏览器里开启了硬件加速。';
      #elseif desktop
      desc += '请确认显卡支持 $requiredVersion、显卡驱动已更新（核显/独显驱动都要，不要用系统自带的老驱动）。';
      #else
      desc += '请确认设备支持 $requiredVersion。';
      #end

      WindowUtil.showError('$tech 初始化失败', desc);
      System.exit(1);
    }

    setupGame();
  }

  /**
   * The debug display at the top left.
   */
  public static var debugDisplay:FunkinDebugDisplay;

  function setupGame():Void
  {
    // 预加载 UI 字体（Path uiFont()）。HaxeUI 那边靠传资产路径自动注册，
    // 这里只是提前把 8 MB 的 ttf 读进来 + 资产缺失时早报警。
    registerUIFont();

    #if FEATURE_HAXEUI
    initHaxeUI();
    #end

    // addChild gets called by the user settings code.
    debugDisplay = new FunkinDebugDisplay(10, 10, 0xFFFFFF);

    // Add this signal so the player can toggle the debug display using a hotkey.
    FlxG.signals.postUpdate.add(handleDebugDisplayKeys);

    #if mobile
    // Add this signal so we can reposition and resize the memory and fps counter.
    FlxG.signals.preUpdate.add(repositionCounters.bind(true));
    #end

    #if hxvlc
    // Initialize hxvlc's Handle here so the videos are loading faster.
    Handle.initAsync(function(success:Bool):Void
    {
      if (success)
      {
        trace(' HXVLC '.bold().bg_orange() + ' LibVLC instance initialized!');
      }
      else
      {
        trace(' HXVLC '.bold().bg_orange() + ' LibVLC instance failed to initialize!');
      }
    });
    #end

    WindowUtil.setVSyncMode(funkin.Preferences.vsyncMode);

    // Force a `FunkinCamera` to be the default camera.
    // This allows the blend mode shader to work everywhere.
    untyped FlxG.cameras = new funkin.graphics.FunkinCameraFrontEnd();

    // 桌面端允许「无限制帧率」（0 = 不设上限）；移动端固定跟随屏幕刷新率，
    // 和 `Preferences.toggleFramerateCap()` 的 `#if !(mobile || web)` 保持一致 ——
    // 否则一份桌面存档同步到手机上会让游戏直接以无上限帧率启动。
    var framerate:Int = #if mobile Preferences.framerate #else (Preferences.unlockedFramerate ? 0 : Preferences.framerate) #end;

    var game:FlxGame = new FlxGame(gameWidth, gameHeight, initialState, framerate, framerate, skipSplash,
      (FlxG.stage.window.fullscreen || Preferences.autoFullscreen));

    // FlxG.game._customSoundTray wants just the class, it calls new from
    // create() in there, which gets called when it's added to the stage
    // which is why it needs to be added before addChild(game) here
    @:privateAccess
    game._customSoundTray = funkin.ui.options.FunkinSoundTray;

    addChild(game);

    #if FEATURE_DEBUG_FUNCTIONS
    #if !FLX_NO_DEBUG game.debugger.interaction.addTool(new funkin.util.TrackerToolButtonUtil()); #end
    funkin.util.macro.ConsoleMacro.init();
    #end

    #if !html5
    FlxG.scaleMode = new FullScreenScaleMode();
    #end

    #if mobile
    // Reposition and resize the memory and fps counter without lerping.
    repositionCounters(false);
    #end

    #if hxcpp_debug_server
    trace('hxcpp_debug_server is enabled! You can now connect to the game with a debugger.');
    #else
    trace('hxcpp_debug_server is disabled! This build does not support debugging.');
    #end
  }

  /**
   * 启动时把 UI 字体预加载一次。
   *
   * 这**不是**让中文能显示的前提。真正起作用的是 `Paths.uiFontFamily()` 返回**资产路径**，
   * HaxeUI 后端（`AssetsImpl#getFontInternal`）见路径就 `Assets.getFont()` 自己完成注册。
   *
   * 放在这里只为两件事：
   * - 启动阶段就把 8 MB 的 Atlas.ttf 读进来，避免第一帧布局时才加载导致的卡顿；
   * - 资产缺失时立刻打一条 warning，而不是让界面静默变成方块字。
   */
  function registerUIFont():Void
  {
    final path:String = Paths.uiFont();

    try
    {
      if (openfl.utils.Assets.exists(path, openfl.utils.AssetType.FONT))
      {
        final font:openfl.text.Font = openfl.utils.Assets.getFont(path);
        final family:String = (font != null && font.fontName != null) ? font.fontName : "(unknown)";
        trace('[Main] UI font loaded: $path (family "$family")');
      }
      else
      {
        trace(' WARNING '.warning() + '[Main] UI font asset is missing: $path — text will fall back to a CJK-less font.');
      }
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[Main] Could not load the UI font "$path": ' + Std.string(e));
    }
  }

  #if FEATURE_HAXEUI
  function initHaxeUI():Void
  {
    // This has to come before Toolkit.init since locales get initialized there
    haxe.ui.locale.LocaleManager.instance.autoSetLocale = false;

    // Register embedded fonts so HaxeUI can find them by name.
    // Embedded font class generated from @:font metadata:
    // funkin.ui.VcrCnFont (source/funkin/ui/VcrCnFont.hx)
    //
    // The UI itself draws with Atlas.ttf (family `MiSans`, weight Bold — see
    // `Paths.UI_FONT_PATH`), which `project.hxp` embeds as a regular asset and `registerUIFont()`
    // loads at startup. This class stays registered because Lua/hscript mods still ask for the
    // old family name.
    try
    {
      Font.registerFont(funkin.ui.VcrCnFont);
    }
    catch (e:Dynamic)
    {
      // ignore if registration fails on some targets
    }

    // ★ 缩放必须在 `Toolkit.init()` **之前**钉成 1。
    //
    // `autoScale = true` 时 `Toolkit.scale` 取 `dpi / 120`：桌面 DPI≈96 刚好是 1，
    // 安卓手机 DPI 高，会算出 1.1 / 2 这类非整数倍。而 haxeui-flixel 里
    // `TextDisplayImpl.validateStyle()` 用 `fontSize * Toolkit.scale` 定字号、
    // `ComponentImpl.handleSize()` 用 `width * Toolkit.scale` 定控件像素尺寸，
    // 布局坐标本身却不乘这个系数 —— 于是字号和控件都比布局大一圈，
    // 表现为 FlatUI 所有页面的文字右侧被裁、居中文案右偏、滑条与数值错位。
    //
    // 关键点：`init()` 内部就会读一次 `Toolkit.scale` 并把 `_scaleX/_scaleY` 缓存下来，
    // 之后再设 `autoScale = false` 已经晚了（缓存不会重算），所以必须先设再 init。
    haxe.ui.Toolkit.autoScale = false;
    haxe.ui.Toolkit.scale = 1;

    // Calling this before any HaxeUI components get used is important:
    // - It initializes the theme styles.
    // - It scans the class path and registers any HaxeUI components.
    haxe.ui.Toolkit.init();
    // 主题跟设置走：暗色 `dark` / 亮色 `default`（haxeui-core 自带两套）。这里先按存档
    // 应用一次；存档尚未加载时会退回暗色，`InitState` 里还会再调一次 `applyThemePreference()`。
    funkin.ui.flat.FlatUI.applyThemePreference();
    // 再钉一次：防止初始化过程中有代码把缓存的倍率重算回 DPI 值。
    haxe.ui.Toolkit.autoScale = false;
    haxe.ui.Toolkit.scale = 1;
    // Don't focus on UI elements when they first appear.
    haxe.ui.focus.FocusManager.instance.autoFocus = false;
    funkin.input.Cursor.registerHaxeUICursors();
    haxe.ui.tooltips.ToolTipManager.defaultDelay = 200;

    // HaxeUI 的弹出层（下拉列表等）是直接挂在 Screen 上的，不在组件树里，拿不到任何组件的
    // 字体设置。补一条全局样式，否则下拉列表里的中文会变成空框。必须放在主题设置之后。
    funkin.ui.flat.FlatUI.initStyles();
  }
  #end

  function handleDebugDisplayKeys():Void
  {
    // Fires from `FlxG.signals.postUpdate` every frame - including during the flixel intro
    // splash, which runs before `InitState.create()` initializes `PlayerSettings`.
    if (PlayerSettings.player1 == null) return;
    if (PlayerSettings.player1.controls == null || !PlayerSettings.player1.controls.check(DEBUG_DISPLAY)) return;

    var nextMode:DebugDisplayMode;

    // 循环顺序：关 → 仅 FPS → 简单 → 详细 → 关。
    switch (Preferences.debugDisplay)
    {
      case DebugDisplayMode.Off:
        nextMode = DebugDisplayMode.Fps;
      case DebugDisplayMode.Fps:
        nextMode = DebugDisplayMode.Simple;
      case DebugDisplayMode.Simple:
        nextMode = DebugDisplayMode.Advanced;
      case DebugDisplayMode.Advanced:
        nextMode = DebugDisplayMode.Off;
      default:
        nextMode = DebugDisplayMode.Fps;
    }

    Preferences.debugDisplay = nextMode;
  }

  #if mobile
  function repositionCounters(lerp:Bool):Void
  {
    // Calling this so it gets scaled based on the resolution of the game and device's resolution.
    var scale:Float = Math.max(Math.min(FlxG.stage.stageWidth / FlxG.width, FlxG.stage.stageHeight / FlxG.height), 1);

    if (debugDisplay != null)
    {
      debugDisplay.scaleX = debugDisplay.scaleY = scale;

      if (FlxG.game != null)
      {
        final thypos:Float = Math.max(FullScreenScaleMode.notchSize.x, 10);

        if (lerp)
        {
          debugDisplay.x = flixel.math.FlxMath.lerp(debugDisplay.x, FlxG.game.x + thypos, FlxG.elapsed * 3);
        }
        else
        {
          debugDisplay.x = FlxG.game.x + thypos;
        }

        debugDisplay.y = FlxG.game.y + (3 * scale);
      }
    }
  }
  #end
}
