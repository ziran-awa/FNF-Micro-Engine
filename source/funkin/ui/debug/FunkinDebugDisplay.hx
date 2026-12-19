package funkin.ui.debug;

import flixel.FlxG;
import flixel.util.FlxStringUtil;
import funkin.Paths;
import funkin.Preferences;
import funkin.ui.debug.stats.FunkinStatsGraph;
import funkin.util.MemoryUtil;
import openfl.display.Shape;
import openfl.display.Sprite;
import openfl.text.TextField;
import openfl.text.TextFormat;
import openfl.Lib;
import openfl.system.Capabilities; // 只需 Capabilities
#if sys
import sys.io.Process;
#end

class FunkinDebugDisplay extends Sprite
{
  static final UPDATE_DELAY:Int = 100;
  static final INNER_RECT_DIFF:Int = 3;
  static final OUTER_RECT_DIMENSIONS:Array<Int> = [234, 201];
  static final OTHERS_OFFSET:Int = 8;
  /** Minimum panel width, matching the width the panel had before it was sized from its contents. */
  static final MIN_PANEL_WIDTH:Int = 234;
  /** Vertical gap between two blocks of the panel. */
  static final INFO_GAP:Float = 7;
  /** Vertical gap between a graph and its label. */
  static final LABEL_GAP:Float = 5;
  /** Width given to the text fields while their contents are measured; they are not clipped. */
  static final TEXT_MEASURE_WIDTH:Int = 500;

  /** 「仅 FPS」：大号当前帧率的字号。 */
  static final FPS_TEXT_SIZE:Int = 26;

  /** 「仅 FPS」：右侧小号 `FPS` 标签的字号。 */
  static final FPS_LABEL_SIZE:Int = 11;

  /** 「仅 FPS」：标签下面那个最高帧率的字号。 */
  static final FPS_CAP_SIZE:Int = 13;

  /** 大号数字和右边那列小字之间的间距。 */
  static final FPS_COLUMN_GAP:Float = 8;

  /** 「仅 FPS」的荧光绿（取自参考图 `#01FF7F`）。 */
  static final FPS_COLOR:Int = 0xFF01FF7F;

  /**
   * 「仅 FPS」的斜体倾角。
   *
   * 参考图里的数字是斜的，而 `fps.ttf`（HarmonyOS Sans SC Black）没有斜体字重，所以整组文字
   * 套一个 `transform.matrix` 做倾斜。设 0 就是正体。
   */
  static final FPS_SKEW:Float = 0.2;

  /**
   * 「仅 FPS」用的字体文件（放在 `assets/fonts/`）。
   *
   * 数字计数器比正文更需要粗、实的字形，所以单独一款；`Atlas.ttf`（MiSans）仍是调试面板
   * 其余文字的字体。找不到这个文件就退回 MiSans，不会因为缺字体把整块文字画成方块。
   */
  static final FPS_FONT_FILE:String = 'fps.ttf';

  #if (windows && sys)
  /** How often a new GPU usage sample is started, in seconds. */
  static final GPU_POLL_INTERVAL:Float = 5;
  #end

  #if windows
  /** Holds `ProcessorNameString`, the marketing name of the CPU (e.g. "AMD Ryzen 5 5600 6-Core"). */
  static final CPU_MODEL_KEY:String = 'HKLM\\HARDWARE\\DESCRIPTION\\System\\CentralProcessor\\0';
  /** Display class: one subkey per adapter, each holding a `DriverDesc` value. */
  static final GPU_CLASS_KEY:String = 'HKLM\\SYSTEM\\CurrentControlSet\\Control\\Class\\{4d36e968-e325-11ce-bfc1-08002be10318}';
  #end

  public var isAdvanced(get, set):Bool;

  /**
   * 当前显示模式。`Off` 不会走到这里——关闭时 `Main` 直接把本对象从舞台上摘掉。
   * @see DebugDisplayMode
   */
  public var mode(default, set):DebugDisplayMode = DebugDisplayMode.Simple;

  public var backgroundOpacity(default, set):Float = 0.5;

  var deltaTimeout:Float;
  var times:Array<Float>;
  var color:Int;

  var fps:Int;
  var fpsPeak:Int;

  /** 实际逻辑更新率（TPS）：每帧逻辑 update 打一次点，每秒统计一次。 */
  var tps:Int = 0;
  var tpsPeak:Int = 0;
  var updateTicks:Array<Float> = [];
  var gcMem:Float;
  var gcMemPeak:Float;
  var taskMem:Float;
  var taskMemPeak:Float;

  var background:Shape;
  var fpsGraph:FunkinStatsGraph;
  var gcMemGraph:FunkinStatsGraph;
  var taskMemGraph:FunkinStatsGraph;
  var infoDisplay:TextField;
  var sysInfoText:TextField;
  /** 「仅 FPS」那一组：大号帧率 + 右侧 `FPS` 标签 + 其下的最高帧率。 */
  var fpsGroup:Sprite;

  var fpsText:TextField;
  var fpsLabelText:TextField;
  var fpsCapText:TextField;

  /**
   * 「仅 FPS」模式下挂在帧率下面的内存折线图。
   *
   * 复用调试面板同一个 {@link FunkinStatsGraph} 与同一个 `gcMem` 采样值，所以不额外采集、
   * 不额外分配历史数组，只多一条折线。
   */
  var fpsMemGraph:FunkinStatsGraph;

  /** Bounds of the laid out elements, used to size the panel so nothing spills outside it. */
  var panelContentWidth:Float = MIN_PANEL_WIDTH;
  var panelContentHeight:Float = 0;

  var cachedSystemInfo:String;
  var cpuModel:String = 'N/A';
  var gpuModel:String = 'N/A';
  var userName:String = 'N/A';
  var cpuUsage:String = 'N/A';
  var gpuUsage:String = 'N/A';
  /** Logical processor count, used to report CPU usage the way Task Manager does. */
  var cpuCores:Int = 1;
  var lastCpuTime:Float = 0;
  var lastWallTime:Float = 0;

  #if (windows && sys)
  /** The `typeperf` process sampling GPU usage, or null when no sample is in flight. */
  var gpuPoll:Null<Process> = null;

  /**
   * Where `typeperf` writes its sample. The sample has to go to a *file* rather than a pipe: the
   * counter name header is around 10 KB, which is more than the 4 KB pipe buffer hxcpp creates, so
   * a child writing to a pipe would block until somebody read it - and nobody can read it without
   * blocking the game loop.
   */
  var gpuPollFile:String = '';

  /** Timestamp (ms) before which no new GPU sample may be started. */
  var gpuPollNextTime:Float = 0;

  /** Cleared once sampling turns out to be impossible here, so it is not retried forever. */
  var gpuPollUsable:Bool = true;
  #end

  public function new(x:Float = 10, y:Float = 10, color:Int = 0x000000):Void
  {
    super();
    this.x = x;
    this.y = y;
    this.deltaTimeout = 0.0;
    this.times = [];
    this.color = color;
    this.fps = 0;
    this.fpsPeak = 0;
    this.tps = 0;
    this.tpsPeak = 0;
    FlxG.signals.preUpdate.add(onGameUpdate);
    this.gcMem = 0.0;
    this.gcMemPeak = 0.0;
    this.taskMem = 0.0;
    this.taskMemPeak = 0.0;
    this.backgroundOpacity = 0;

    // Collect the static system info *before* the panel is built. `isAdvanced`'s setter calls
    // `buildDebugDisplay()`, which sizes the panel from the text it will show - and the simple
    // panel's text begins with `cachedSystemInfo`. Building first leaves that line empty, so the
    // panel ends up a row too short and the last memory line spills past the background.
    generateSystemInfo();

    this.isAdvanced = false;
  }

  /**
   * Collect static system info (CPU/GPU model, username) once. All reads are wrapped so a failure
   * on any platform just leaves that field as "N/A" instead of breaking the debug overlay.
   */
  function generateSystemInfo():Void
  {
    #if sys
    try
    {
      // Username works on every desktop target.
      var u:Null<String> = Sys.getEnv('USERNAME');
      if (u == null) u = Sys.getEnv('USER');
      if (u != null && u.length > 0) userName = u;
    }
    catch (e:Dynamic)
    {
    }

    try
    {
      // Needs no helper process, and is what CPU usage is normalised against.
      var cores:Null<Int> = Std.parseInt(Sys.getEnv('NUMBER_OF_PROCESSORS'));
      if (cores != null && cores > 0) cpuCores = cores;
    }
    catch (e:Dynamic)
    {
    }

    #if windows
    // `reg query` first, then PowerShell: `reg.exe` sits on this machine's command blacklist in some
    // launch contexts, and when it is blocked the query silently returns nothing. PowerShell reads
    // the same keys through .NET, so one of the two gets a model name instead of "N/A".
    try
    {
      cpuModel = firstValue(readRegistryValues(CPU_MODEL_KEY, 'ProcessorNameString', false));
    }
    catch (e:Dynamic)
    {
    }
    try
    {
      gpuModel = readGpuModel(readRegistryValues(GPU_CLASS_KEY, 'DriverDesc', true));
    }
    catch (e:Dynamic)
    {
    }
    #end

    if (cpuModel == 'N/A')
    {
      // Fall back to an environment read, which needs no helper process at all.
      try
      {
        var identifier:Null<String> = Sys.getEnv('PROCESSOR_IDENTIFIER');
        if (identifier != null && identifier.length > 0) cpuModel = identifier;
      }
      catch (e:Dynamic)
      {
      }
    }
    #end

    cachedSystemInfo = buildSystemInfoText(false);
  }

  /**
   * The system info block. `includeUsage` adds the live CPU/GPU percentages, which only the advanced
   * panel shows.
   */
  function buildSystemInfoText(includeUsage:Bool):String
  {
    var os:String = Capabilities.os != null ? Capabilities.os : 'Unknown';

    var info:Array<String> = [];
    info.push('System: $os');
    info.push('CPU: $cpuModel');
    if (includeUsage) info.push('CPU USAGE: $cpuUsage ($cpuCores 线程)');
    info.push('GPU: $gpuModel');
    if (includeUsage) info.push('GPU USAGE: $gpuUsage');
    info.push('USER: $userName');
    return info.join('\n');
  }

  #if sys
  /**
   * The first entry of a value list, or "N/A" when the list is empty.
   */
  static function firstValue(values:Array<String>):String
  {
    return (values != null && values.length > 0) ? values[0] : 'N/A';
  }

  /**
   * Collect every value stored under `valueName` in the given key.
   *
   * Two channels on purpose: `reg query` is the cheap one, but `reg.exe` can be refused by the
   * launch context (policy / AV / a wrapping shell) and then the query returns nothing at all.
   * PowerShell reads the same keys through .NET, so if `reg` comes back empty we ask it instead.
   * This runs once per session, so the extra process is not worth optimising away.
   *
   * @param all When true, subkeys are searched as well (`/s`); the GPU class key needs this.
   */
  static function readRegistryValues(key:String, valueName:String, all:Bool):Array<String>
  {
    var result:Array<String> = readRegistryViaReg(key, valueName, all);
    if (result.length == 0) result = readRegistryViaPowerShell(key, valueName, all);
    return result;
  }

  /**
   * `reg query <key> [/s] /v <valueName>`, parsed line by line.
   */
  static function readRegistryViaReg(key:String, valueName:String, all:Bool):Array<String>
  {
    var result:Array<String> = [];

    try
    {
      var args:Array<String> = ['query', key];
      if (all) args.push('/s');
      args.push('/v');
      args.push(valueName);

      var p:Process = new Process('reg', args);
      var out:String = p.stdout.readAll().toString();
      p.close();

      // Output looks like: "    ProcessorNameString    REG_SZ    Intel(R) Core(TM) ..."
      for (line in out.split('\n'))
      {
        var t:String = line.trim();
        if (t.indexOf(valueName) != 0) continue;

        // Split on whitespace runs; the value is everything after the type token.
        var parts:Array<String> = new EReg('\\s+', '').split(t);
        // parts: [valueName, REG_*, value...]
        if (parts.length < 3) continue;

        var value:String = parts.slice(2).join(' ').trim();
        if (value.length > 0 && result.indexOf(value) < 0) result.push(value);
      }
    }
    catch (e:Dynamic)
    {
    }

    return result;
  }

  /**
   * PowerShell fallback for {@link readRegistryViaReg}, used when `reg.exe` produced nothing.
   *
   * `.GetValue()` is used rather than `Get-ItemProperty` because it returns a bare empty line instead
   * of an error when the value is missing from one of the subkeys.
   *
   * Every literal below is deliberately `$`-free and concatenated, so it does not depend on which
   * Haxe string style interpolates (`$` is only expanded in single-quoted strings, never in
   * double-quoted ones - the opposite of most languages).
   */
  static function readRegistryViaPowerShell(key:String, valueName:String, all:Bool):Array<String>
  {
    var result:Array<String> = [];

    try
    {
      var psKey:String = 'HKLM:\\' + key.substring('HKLM\\'.length);
      var script:String;

      if (all)
      {
        // The numbered adapter subkeys are probed one at a time on purpose. Recursing with
        // `Get-ChildItem` does not work here: the display class key also holds a `Properties`
        // subkey that denies access to a non-elevated process, and once enumeration hits it the
        // whole call yields an empty collection - after which `.GetValue()` binds to the *array*
        // and dies with "cannot convert DriverDesc to Int64".
        var probes:Array<String> = [];
        for (i in 0...4)
        {
          var path:String = '${psKey}\\000$i';
          probes.push("if (Test-Path '" + path + "') { (Get-Item '" + path + "').GetValue('" + valueName + "') }");
        }
        script = probes.join(' ');
      }
      else
      {
        script = "(Get-Item '" + psKey + "').GetValue('" + valueName + "')";
      }

      var p:Process = new Process('powershell', ['-NoProfile', '-NonInteractive', '-Command', script]);
      var out:String = p.stdout.readAll().toString();
      p.close();

      for (raw in out.split('\n'))
      {
        // PowerShell may prefix its first line with a BOM; strip it or the first value is unusable.
        var value:String = raw.split('\uFEFF').join('').trim();
        if (value.length == 0 || value.toLowerCase() == 'none') continue;
        if (result.indexOf(value) < 0) result.push(value);
      }
    }
    catch (e:Dynamic)
    {
    }

    return result;
  }

  #if windows
  /**
   * Pick the display adapter name out of the raw `DriverDesc` list.
   *
   * The display class key holds one subkey per adapter and the "first" one is not always the one you
   * want: machines running an Android emulator or a remote gaming tool register *virtual* adapters in
   * the same place (`MuMu Virtual Display Adapter`, `GameViewer Virtual Display Adapter`, ...). Real
   * adapters win here; virtual ones are only used as a last resort.
   */
  static function readGpuModel(adapters:Array<String>):String
  {
    if (adapters == null || adapters.length == 0) return 'N/A';

    for (adapter in adapters)
    {
      var lower:String = adapter.toLowerCase();
      if (lower.indexOf('virtual') >= 0) continue;
      if (lower.indexOf('mirror') >= 0) continue;
      return adapter;
    }

    return adapters[0];
  }
  #end
  #end

  /**
   * Measure a text field's laid out width, falling back to an estimate when the platform does not
   * report text metrics before the first render.
   */
  static function measureTextWidth(field:TextField, text:String, fontSize:Float):Float
  {
    field.text = text;

    var width:Float = field.textWidth;
    if (width > 0) return width;

    var longest:Int = 0;
    for (line in text.split('\n'))
      if (line.length > longest) longest = line.length;

    return longest * fontSize * 0.62;
  }

  /**
   * Measure a text field's laid out height, falling back to an estimate when the platform does not
   * report text metrics before the first render.
   */
  static function measureTextHeight(field:TextField, text:String, fontSize:Float):Float
  {
    field.text = text;

    var height:Float = field.textHeight;
    if (height > 0) return height;

    return Math.max(1, text.split('\n').length) * (fontSize + 4);
  }

  #if sys
  /**
   * Sample CPU usage over a long enough window to be readable.
   *
   * `Sys.cpuTime()` is CPU *seconds burned by this process* (hxcpp on Windows reads them through
   * `GetProcessTimes`), so dividing its delta by the wall-clock delta gives the load on a single
   * core. Dividing by the logical processor count as well turns that into a fraction of the whole
   * machine - the number Task Manager shows. Without that divisor a game using one thread of a
   * 12-thread CPU reports 100%+ instead of ~8%, which is exactly what "the usage is wrong" looks
   * like.
   */
  function updateCpuUsage():Void
  {
    try
    {
      // `Lib.getTimer()` is a monotonic millisecond clock; `Sys.time()` can jump when the system
      // clock is adjusted and only has second/15ms granularity besides.
      var nowWall:Float = Lib.getTimer() / 1000.0;
      var nowCpu:Float = Sys.cpuTime();

      if (lastWallTime <= 0)
      {
        lastWallTime = nowWall;
        lastCpuTime = nowCpu;
        return;
      }

      var dt:Float = nowWall - lastWallTime;
      // Too short to be meaningful; a large jump means the process was suspended.
      if (dt < 0.5 || dt > 10) return;

      var cores:Int = cpuCores > 0 ? cpuCores : 1;
      var pct:Float = ((nowCpu - lastCpuTime) / (dt * cores)) * 100.0;
      if (pct < 0) pct = 0;
      if (pct > 100) pct = 100;

      lastWallTime = nowWall;
      lastCpuTime = nowCpu;
      cpuUsage = '${Std.int(pct)}%';
    }
    catch (e:Dynamic)
    {
      cpuUsage = 'N/A';
    }
  }
  #end

  #if (windows && sys)
  /**
   * Sample GPU usage from the Windows performance counters, without ever blocking the game loop.
   *
   * `typeperf` needs roughly 1.5s to enumerate counters and take one sample, so it is launched as a
   * background process every few seconds and its result is collected on a later refresh: the process
   * is only read once `exitCode(false)` says it finished, and nothing here waits for it.
   *
   * The counters ("GPU Engine(*engtype_3D)") exist on Windows 10 1709+ with a driver that publishes
   * them, for every vendor. If the very first attempt yields nothing, polling is switched off for
   * good and the panel keeps showing N/A instead of spawning processes forever.
   */
  function updateGpuUsage():Void
  {
    if (!gpuPollUsable) return;

    var now:Float = Lib.getTimer();

    if (gpuPoll == null)
    {
      if (now < gpuPollNextTime) return;

      if (gpuPollFile.length == 0)
      {
        var temp:String = Sys.getEnv('TEMP');
        if (temp == null || temp.length == 0) temp = Sys.getEnv('TMP');
        if (temp == null || temp.length == 0) return;
        gpuPollFile = temp + '/funkin-debug-gpu.csv';
      }

      // A stale file would be mistaken for the new sample.
      try
        sys.FileSystem.deleteFile(gpuPollFile)
      catch (e:Dynamic)
      {
      }

      try
      {
        gpuPoll = new Process('typeperf', [
          '\\GPU Engine(*engtype_3D)\\Utilization Percentage',
          '-sc',
          '1',
          '-o',
          gpuPollFile
        ]);
      }
      catch (e:Dynamic)
      {
        gpuPollUsable = false;
        gpuUsage = 'N/A';
      }

      return;
    }

    // `block = false` never waits; null means the sampler is still running.
    var exitCode:Null<Int> = gpuPoll.exitCode(false);
    if (exitCode == null) return;

    try
      gpuPoll.close()
    catch (e:Dynamic)
    {
    }
    gpuPoll = null;
    gpuPollNextTime = now + (GPU_POLL_INTERVAL * 1000);

    var csv:String = '';
    try
      csv = sys.io.File.getContent(gpuPollFile)
    catch (e:Dynamic)
    {
    }

    var value:Null<Float> = parseGpuUsage(csv);
    if (value == null)
    {
      gpuPollUsable = false;
      gpuUsage = 'N/A';
      return;
    }

    gpuUsage = '${Std.int(value)}%';
  }
  #end

  /**
   * Pull the busiest 3D engine's utilization percentage out of a `typeperf` sample.
   *
   * A sample is one CSV row: a timestamp followed by one column per (process, engine) instance.
   * The maximum is taken rather than the sum, because summing would count the same GPU work once per
   * engine instance; Task Manager's GPU figure is likewise the busiest engine's share.
   */
  static function parseGpuUsage(csv:String):Null<Float>
  {
    if (csv == null || csv.length == 0) return null;

    // The last quoted row is the sample; the first is the "(PDH-CSV 4.0)" header.
    var sample:Null<String> = null;
    for (line in csv.split('\n'))
    {
      var trimmed:String = line.trim();
      if (trimmed.length == 0) continue;
      if (trimmed.indexOf('"') != 0) continue;
      sample = trimmed;
    }
    if (sample == null) return null;

    var fields:Array<String> = sample.split(',');
    var best:Null<Float> = null;

    // Skip field 0 (the timestamp), which parses as a bare day-of-month number.
    for (i in 1...fields.length)
    {
      var value:String = fields[i].split('"').join('').trim();
      if (value.length == 0) continue;

      var parsed:Null<Float> = Std.parseFloat(value);
      if (parsed == null) continue;
      if (best == null || parsed > best) best = parsed;
    }

    return best;
  }

  function buildDebugDisplay(activeMode:DebugDisplayMode):Void
  {
    removeChildren(0, numChildren);

    // 换模式时先把上一个模式的字段清空：每帧的 `updateXxxDisplay()` 还会按旧引用写字，
    // 留着不清就会往已经摘下来的 TextField 里刷内容。
    infoDisplay = null;
    sysInfoText = null;
    fpsGraph = null;
    gcMemGraph = null;
    taskMemGraph = null;
    fpsText = null;
    fpsLabelText = null;
    fpsCapText = null;
    fpsGroup = null;
    background = null;

    // Lay the elements out with a cursor and size the panel from what they actually measure, rather
    // than from hand-tuned multipliers. The old multipliers assumed a fixed number of rows, so
    // adding the CPU/GPU lines made them run past the bottom of the panel and overlap the memory
    // graphs, and a long CPU or GPU model name ran past its right edge.
    panelContentWidth = MIN_PANEL_WIDTH;
    panelContentHeight = 0;

    switch (activeMode)
    {
      case DebugDisplayMode.Fps:
        createFpsElements();
      case DebugDisplayMode.Advanced:
        createAdvancedElements();
      default:
        createSimpleElements();
    }

    // 「仅 FPS」就是字面意思：一行数字，不要底板。
    if (activeMode != DebugDisplayMode.Fps)
    {
      var panelWidth:Float = Math.max(MIN_PANEL_WIDTH, panelContentWidth);
      var panelHeight:Float = Math.max(1, panelContentHeight);

      background = new Shape();
      background.graphics.beginFill(0x3d3f41, 1);
      background.graphics.drawRect(0, 0, panelWidth + (INNER_RECT_DIFF * 2), panelHeight + (INNER_RECT_DIFF * 2));
      background.graphics.endFill();
      background.graphics.beginFill(0x2c2f30, 1);
      background.graphics.drawRect(INNER_RECT_DIFF, INNER_RECT_DIFF, panelWidth, panelHeight);
      background.graphics.endFill();
      background.alpha = backgroundOpacity;
      addChildAt(background, 0);
    }

    switch (activeMode)
    {
      case DebugDisplayMode.Fps:
        updateFpsOnlyDisplay();
      case DebugDisplayMode.Advanced:
        updateAdvancedDisplay();
      default:
        updateSimpleDisplay();
    }
  }

  /**
   * 「仅 FPS」模式的元素，排版照参考图：
   *
   * ```
   * 144 ／ FPS
   *       165
   * ```
   *
   * 左边是老大一个当前帧率，右边一列小字：上面是 `FPS` 标签，下面是设定的最高帧率。
   * 整组是荧光绿 + 斜体（`fps.ttf` 没有斜体字重，靠 {@link FPS_SKEW} 的矩阵倾斜做出来）。
   *
   * 字用的是 `assets/fonts/fps.ttf`（见 {@link FPS_FONT_FILE}）；文件缺失时
   * {@link Paths.fontFamily} 会回退到 MiSans，不会画出方块。
   */
  function createFpsElements():Void
  {
    // 缺 fps.ttf 时退到 MiSans：`Paths.fontFamily` 的第二参数就是兜底族名。
    final fpsPath:String = Paths.font(FPS_FONT_FILE);
    final fpsFamily:String = Paths.fontFamily(fpsPath, Paths.fontFamily(Paths.UI_FONT_PATH));
    // 字体确实嵌入了才开 `embedFonts`；否则整行会不显示（不是回退，是空白）。
    final embedded:Bool = Paths.hasFontAsset(fpsPath) || Paths.hasFontAsset(Paths.UI_FONT_PATH);

    fpsGroup = new Sprite();
    fpsGroup.mouseEnabled = false;
    // 位置由 {@link applyFpsSkew} 通过矩阵一次性写入（矩阵里含平移，先写 x/y 会被覆盖）。

    fpsText = createFpsField(fpsFamily, embedded, FPS_TEXT_SIZE);
    fpsLabelText = createFpsField(fpsFamily, embedded, FPS_LABEL_SIZE);
    fpsLabelText.text = 'FPS';
    fpsCapText = createFpsField(fpsFamily, embedded, FPS_CAP_SIZE);

    fpsGroup.addChild(fpsText);
    fpsGroup.addChild(fpsLabelText);
    fpsGroup.addChild(fpsCapText);

    // 内存折线图：贴在帧率上限那行下面。宽度取 120px、高 28px，足够看出波动又不抢视线。
    // 图自带的文字标签在这个模式下关掉（内存数值已经并进上面那行）。
    fpsMemGraph = new FunkinStatsGraph(0, 0, 120, 28, FPS_COLOR);
    fpsMemGraph.minValue = 0;
    fpsMemGraph.mouseEnabled = false;
    fpsMemGraph.textDisplay.visible = false;
    fpsGroup.addChild(fpsMemGraph);
    addChild(fpsGroup);

    updateFpsOnlyDisplay();
    applyFpsSkew();
  }

  function createFpsField(family:String, embedded:Bool, size:Int):TextField
  {
    final field:TextField = new TextField();
    field.selectable = false;
    field.mouseEnabled = false;
    field.multiline = false;
    field.antiAliasType = NORMAL;
    field.embedFonts = embedded;
    field.defaultTextFormat = new TextFormat(family, size, FPS_COLOR);
    return field;
  }

  /**
   * 把倾斜矩阵套在整组上，同时定位。
   *
   * `x' = x - k*y + k*h`：顶部右移、底部不动，视觉上就是右倾的斜体；减去 `k*h` 只是让底边
   * 保持在原来的 x 上，免得整块往右飘。
   *
   * ⚠ `transform.matrix` 是**含平移的局部矩阵**，写它会把 `x` / `y` 一起改掉，所以位置只在这里设置。
   */
  function applyFpsSkew():Void
  {
    if (fpsGroup == null || fpsText == null) return;

    // 基准高度用大号数字那一行：整组的视觉主体就是它。
    final height:Float = Math.max(1, measureTextHeight(fpsText, fpsText.text, FPS_TEXT_SIZE));
    final matrix:openfl.geom.Matrix = new openfl.geom.Matrix(1, 0, -FPS_SKEW, 1, OTHERS_OFFSET + FPS_SKEW * height, OTHERS_OFFSET);
    fpsGroup.transform.matrix = matrix;
  }

  /**
   * 排一次版：大号数字在左，右边一列 `FPS` 标签 + 最高帧率。
   *
   * 数字位数会变（`9` → `144`），所以每次内容变化都要重排，不能只在建的时候算一次。
   */
  function layoutFpsElements():Void
  {
    if (fpsGroup == null || fpsText == null || fpsLabelText == null || fpsCapText == null) return;

    final numberWidth:Float = measureTextWidth(fpsText, fpsText.text, FPS_TEXT_SIZE);
    final numberHeight:Float = measureTextHeight(fpsText, fpsText.text, FPS_TEXT_SIZE);
    final labelHeight:Float = measureTextHeight(fpsLabelText, fpsLabelText.text, FPS_LABEL_SIZE);
    final capHeight:Float = measureTextHeight(fpsCapText, fpsCapText.text, FPS_CAP_SIZE);

    // 高度显式写回：`TextField` 的默认高度是 100，拿它算定位和倾斜基准都会飞。
    // 宽度给一点余量，`TextField` 会按宽度裁字，测出来的 `textWidth` 往往差一两像素。
    fpsText.width = Math.ceil(numberWidth) + 2;
    fpsText.height = numberHeight;
    fpsText.x = 0;
    fpsText.y = 0;

    fpsLabelText.x = numberWidth + FPS_COLUMN_GAP;
    fpsLabelText.y = 0;

    // 最高帧率贴着大号数字的底边（参考图里 `2000` 是和数字同一基线），但别和 `FPS` 重叠。
    fpsCapText.x = fpsLabelText.x;
    fpsCapText.y = Math.max(labelHeight, numberHeight - capHeight);
  }

  function createAdvancedElements():Void
  {
    final graphsWidth:Int = OUTER_RECT_DIMENSIONS[0] + (INNER_RECT_DIFF * 2) - (OTHERS_OFFSET * 3);
    final graphsHeight:Int = 25;
    final fontSize:Int = 12;

    var cursor:Float = OTHERS_OFFSET;
    var widest:Float = MIN_PANEL_WIDTH;

    // System info: CPU/GPU model, their usage, and the current user.
    sysInfoText = new TextField();
    sysInfoText.x = OTHERS_OFFSET;
    sysInfoText.y = cursor;
    sysInfoText.width = TEXT_MEASURE_WIDTH;
    sysInfoText.selectable = false;
    sysInfoText.mouseEnabled = false;
    sysInfoText.defaultTextFormat = new TextFormat(Paths.fontFamily(Paths.UI_FONT_PATH), 10, color);
    sysInfoText.embedFonts = Paths.hasFontAsset(Paths.UI_FONT_PATH);
    sysInfoText.antiAliasType = NORMAL;
    sysInfoText.multiline = true;
    sysInfoText.text = buildSystemInfoText(true);
    addChild(sysInfoText);

    widest = Math.max(widest, OTHERS_OFFSET + measureTextWidth(sysInfoText, sysInfoText.text, 10) + OTHERS_OFFSET);
    cursor += measureTextHeight(sysInfoText, sysInfoText.text, 10) + INFO_GAP;

    // FPS graph. A graph draws its label directly above itself, so the graph is pushed down by the
    // height of its own label - which is why the label offset is measured instead of hardcoded.
    fpsGraph = new FunkinStatsGraph(OTHERS_OFFSET, 0, graphsWidth, graphsHeight, color);
    fpsGraph.minValue = 0;
    var fpsLabel:String = 'FPS: 000\nAVG FPS: 000\n1% LOW FPS: 000';
    fpsGraph.textDisplay.y = -(measureTextHeight(fpsGraph.textDisplay, fpsLabel, fontSize) + LABEL_GAP);
    fpsGraph.y = cursor - fpsGraph.textDisplay.y;
    fpsGraph.textDisplay.text = fpsLabel;
    addChild(fpsGraph);
    cursor = fpsGraph.y + fpsGraph.axisHeight + INFO_GAP;

    if (MemoryUtil.supportsGCMem())
    {
      gcMemGraph = new FunkinStatsGraph(OTHERS_OFFSET, 0, graphsWidth, graphsHeight, color);
      gcMemGraph.minValue = 0;
      var gcLabel:String = 'GC MEM: 0000.0mb / 0000.0mb';
      gcMemGraph.textDisplay.y = -(measureTextHeight(gcMemGraph.textDisplay, gcLabel, fontSize) + LABEL_GAP);
      gcMemGraph.y = cursor - gcMemGraph.textDisplay.y;
      gcMemGraph.textDisplay.text = gcLabel;
      addChild(gcMemGraph);
      cursor = gcMemGraph.y + gcMemGraph.axisHeight + INFO_GAP;
    }

    if (MemoryUtil.supportsTaskMem())
    {
      taskMemGraph = new FunkinStatsGraph(OTHERS_OFFSET, 0, graphsWidth, graphsHeight, color);
      taskMemGraph.minValue = 0;
      var taskLabel:String = 'TASK MEM: 0000.0mb / 0000.0mb';
      taskMemGraph.textDisplay.y = -(measureTextHeight(taskMemGraph.textDisplay, taskLabel, fontSize) + LABEL_GAP);
      taskMemGraph.y = cursor - taskMemGraph.textDisplay.y;
      taskMemGraph.textDisplay.text = taskLabel;
      addChild(taskMemGraph);
      cursor = taskMemGraph.y + taskMemGraph.axisHeight;
    }

    panelContentWidth = widest;
    panelContentHeight = cursor + OTHERS_OFFSET;
  }

  function createSimpleElements():Void
  {
    infoDisplay = new TextField();
    infoDisplay.x = OTHERS_OFFSET;
    infoDisplay.y = OTHERS_OFFSET;
    infoDisplay.width = TEXT_MEASURE_WIDTH;
    infoDisplay.selectable = false;
    infoDisplay.mouseEnabled = false;
    infoDisplay.defaultTextFormat = new TextFormat(Paths.fontFamily(Paths.UI_FONT_PATH), 12, color, JUSTIFY);
    infoDisplay.embedFonts = Paths.hasFontAsset(Paths.UI_FONT_PATH);
    infoDisplay.antiAliasType = NORMAL;
    infoDisplay.multiline = true;

    // Seed the field with the same lines the refresh produces, so the panel is sized for what is
    // really shown; the simple panel used to clip its own text once the CPU/GPU rows were added.
    infoDisplay.text = buildSimpleInfoText();
    addChild(infoDisplay);

    panelContentWidth = Math.max(MIN_PANEL_WIDTH, OTHERS_OFFSET + measureTextWidth(infoDisplay, infoDisplay.text, 12) + OTHERS_OFFSET);
    panelContentHeight = OTHERS_OFFSET + measureTextHeight(infoDisplay, infoDisplay.text, 12) + OTHERS_OFFSET;
  }

  /**
   * The simple panel's contents (static system info, FPS, and the memory lines that this platform
   * supports).
   */
  function buildSimpleInfoText():String
  {
    var info:Array<String> = [];
    // `cachedSystemInfo` is only populated by `generateSystemInfo()`; fall back to rebuilding it so
    // the panel can never be sized from a missing first line.
    info.push((cachedSystemInfo != null && cachedSystemInfo.length > 0) ? cachedSystemInfo : buildSystemInfoText(false));
    info.push('FPS: $fps');
    info.push('TPS: $tps');
    if (MemoryUtil.supportsGCMem())
      info.push('GC MEM: ${FlxStringUtil.formatBytes(gcMem).toLowerCase()} / ${FlxStringUtil.formatBytes(gcMemPeak).toLowerCase()}');
    if (MemoryUtil.supportsTaskMem())
      info.push('TASK MEM: ${FlxStringUtil.formatBytes(taskMem).toLowerCase()} / ${FlxStringUtil.formatBytes(taskMemPeak).toLowerCase()}');
    return info.join('\n');
  }

  /** 每次逻辑 update 调用一次（与绘制帧率无关），用于统计真实 TPS。 */
  function onGameUpdate():Void
  {
    final now:Float = Lib.getTimer();
    updateTicks.push(now);
    while (updateTicks.length > 0 && updateTicks[0] < now - 1000)
      updateTicks.shift();
  }

  override function __enterFrame(deltaTime:Float):Void
  {
    final currentTime:Float = Lib.getTimer();
    times.push(currentTime);
    while (times[0] < currentTime - 1000)
      times.shift();

    if (deltaTimeout < UPDATE_DELAY)
    {
      deltaTimeout += deltaTime;
      return;
    }

    fps = times.length;
    if (fps > fpsPeak) fpsPeak = fps;
    tps = updateTicks.length;
    if (tps > tpsPeak) tpsPeak = tps;

    if (MemoryUtil.supportsGCMem())
    {
      gcMem = MemoryUtil.getGCMemory();
      if (gcMem > gcMemPeak) gcMemPeak = gcMem;
    }

    if (MemoryUtil.supportsTaskMem())
    {
      taskMem = MemoryUtil.getTaskMemory();
      if (taskMem > taskMemPeak) taskMemPeak = taskMem;
    }

    switch (mode)
    {
      case DebugDisplayMode.Fps:
        updateFpsOnlyDisplay();
      case DebugDisplayMode.Advanced:
        updateAdvancedDisplay();
      default:
        updateSimpleDisplay();
    }

    deltaTimeout = 0.0;
  }

  /**
   * 「仅 FPS」模式的内容：大号当前帧率 + 右侧 `FPS` 标签 + 其下的设定最高帧率。
   *
   * 只在文本真的变了才写回去——`TextField.text` 的 setter 会重排整段文字，每帧无脑赋值在
   * 高刷屏上是白烧 CPU（这个面板恰恰是用来量帧率的）。
   */
  function updateFpsOnlyDisplay():Void
  {
    if (fpsText == null || fpsCapText == null) return;

    // 仿 NovaFlare FPSCounter：可选显示 TPS 或 FPS（默认 TPS）。
    final showTps:Bool = Preferences.fpsDisplayMode == 'TPS';
    final number:String = Std.string(showTps ? tps : fps);
    final labelText:String = showTps ? 'TPS' : 'FPS';
    // 扁平化：原本只显示帧率上限（`240` 下面那个 `500`），把内存占用并到同一行，
    // 用两个空格分隔——不新增文字行、不新增背景，保持最薄的显示。
    final cap:String = '${showTps ? updateFramerateCapText() : framerateCapText()}  ${formatMemorySize(gcMem)}';

    var changed:Bool = false;

    if (fpsText.text != number)
    {
      fpsText.text = number;
      changed = true;
    }

    if (fpsLabelText != null && fpsLabelText.text != labelText)
    {
      fpsLabelText.text = labelText;
      changed = true;
    }

    if (fpsCapText.text != cap)
    {
      fpsCapText.text = cap;
      changed = true;
    }

    // 折线图每帧推进一次，并跟着上限那行定位（`applyFpsSkew` 会写这两行的 x/y）。
    if (fpsMemGraph != null)
    {
      fpsMemGraph.maxValue = Math.max(gcMem, gcMemPeak);
      fpsMemGraph.update(gcMem);
      fpsMemGraph.x = Std.int(fpsCapText.x);
      fpsMemGraph.y = Std.int(fpsCapText.y + FPS_CAP_SIZE + 6);
    }

    // 位数变了宽度就变，右边那列得跟着挪。
    if (changed) layoutFpsElements();
  }

  /**
   * 内存数值的显示文本。
   *
   * `MemoryUtil.getGCMemory()` 返回的是**字节**，之前直接 `Std.int(gcMem)MB` 会显示成
   * 几亿 MB。这里按量级换算：≥1GB 显示两位小数的 GB，否则退回 MB。
   */
  static function formatMemorySize(bytes:Float):String
  {
    final gb:Float = bytes / (1024.0 * 1024.0 * 1024.0);
    if (gb >= 1.0) return '${Math.round(gb * 100) / 100}GB';

    return '${Math.round(bytes / (1024.0 * 1024.0))}MB';
  }

  /**
   * 上限那一行显示的文本。
   *
   * 开了「无限制帧率」时 `FlxG.drawFramerate` 是 0，但 `framerateCap()` 会退回存档里的值
   * （例如 240）—— 看起来就像「帧率被锁在 240」，玩家会以为显示错了。这里直接写「不限」，
   * 和实际运行状态一致。
   */
  static function framerateCapText():String
  {
    try
    {
      if (FlxG.drawFramerate == 0 && Preferences.unlockedFramerate) return '不限';
    }
    catch (e:Dynamic) {}

    return Std.string(framerateCap());
  }

  /**
   * 当前设定的最高帧率。
   *
   * `FlxG.drawFramerate == 0` 表示「不限帧」（偏好里的解锁帧率）；这时优先用偏好里存的值，
   * 再退到显示器刷新率——总之要给出一个玩家能对照的数字，而不是 0。
   */
  /** TPS 模式下显示的逻辑更新上限（对应 `FlxG.updateFramerate`）。 */
  static function updateFramerateCapText():String
  {
    try
    {
      if (FlxG.updateFramerate == 0 && Preferences.unlockedFramerate) return '不限';
      if (FlxG.updateFramerate > 0) return Std.string(FlxG.updateFramerate);
    }
    catch (e:Dynamic) {}

    final stored:Int = Preferences.framerate;
    return Std.string(stored > 0 ? stored : framerateCap());
  }

  static function framerateCap():Int
  {
    try
    {
      if (FlxG.drawFramerate > 0) return FlxG.drawFramerate;

      final stored:Int = Preferences.framerate;
      if (stored > 0) return stored;

      return Std.int(FlxG.stage.window.displayMode.refreshRate);
    }
    catch (e:Dynamic)
    {
      // 启动早期存档 / 舞台还没就绪时拿不到，返回 0 让文本显示 `帧率/0` 而不是崩。
      return 0;
    }
  }

  function updateAdvancedDisplay():Void
  {
    updateFPSGraph();
    updateGcMemGraph();
    updateTaskMemGraph();
    updateCpuUsage();
    #if (windows && sys)
    updateGpuUsage();
    #end

    if (sysInfoText != null) sysInfoText.text = buildSystemInfoText(true);

    var info:Array<String> = [];
    info.push('FPS: $fps');
    info.push('TPS: $tps');
    info.push('AVG FPS: ${Math.floor(fpsGraph.average())}');
    info.push('1% LOW FPS: ${Math.floor(fpsGraph.lowest())}');
    fpsGraph.textDisplay.text = info.join('\n');

    if (gcMemGraph != null)
      gcMemGraph.textDisplay.text = 'GC MEM: ${FlxStringUtil.formatBytes(gcMem).toLowerCase()} / ${FlxStringUtil.formatBytes(gcMemPeak).toLowerCase()}';
    if (taskMemGraph != null)
      taskMemGraph.textDisplay.text = 'TASK MEM: ${FlxStringUtil.formatBytes(taskMem).toLowerCase()} / ${FlxStringUtil.formatBytes(taskMemPeak).toLowerCase()}';
  }

  function updateSimpleDisplay():Void
  {
    if (infoDisplay != null)
    {
      infoDisplay.text = buildSimpleInfoText();
    }
  }

  function updateFPSGraph():Void
  {
    fpsGraph.maxValue = fpsPeak;
    fpsGraph.update(fps);
  }

  function updateGcMemGraph():Void
  {
    if (gcMemGraph != null)
    {
      gcMemGraph.maxValue = gcMemPeak;
      gcMemGraph.update(gcMem);
    }
  }

  function updateTaskMemGraph():Void
  {
    if (taskMemGraph != null)
    {
      taskMemGraph.maxValue = taskMemPeak;
      taskMemGraph.update(taskMem);
    }
  }

  function get_isAdvanced():Bool
  {
    return mode == DebugDisplayMode.Advanced;
  }

  /**
   * 兼容老调用点（`Preferences.setDebugDisplayMode()` 里的 `isAdvanced = ...`）。
   * 新代码请直接写 {@link mode}。
   */
  function set_isAdvanced(value:Bool):Bool
  {
    mode = value ? DebugDisplayMode.Advanced : DebugDisplayMode.Simple;
    return value;
  }

  function set_mode(value:DebugDisplayMode):DebugDisplayMode
  {
    buildDebugDisplay(value);
    return mode = value;
  }

  function set_backgroundOpacity(value:Float):Float
  {
    if (background != null) background.alpha = value;
    return backgroundOpacity = value;
  }
}

enum abstract DebugDisplayMode(String) from String to String
{
  var Off;
  /** 只显示 `帧率/设定最高帧率` 一行。 */
  var Fps;
  var Simple;
  var Advanced;
}
