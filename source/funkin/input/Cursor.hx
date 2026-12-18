package funkin.input;

#if FEATURE_HAXEUI
import haxe.ui.backend.flixel.CursorHelper;
#end
import funkin.Paths;
import lime.app.Future;
import openfl.display.BitmapData;

@:nullSafety
class Cursor
{
  /**
   * The current cursor mode.
   * Set this value to change the cursor graphic.
   */
  public static var cursorMode(default, set):Null<CursorMode> = null;

  /**
   * Show the cursor.
   */
  public static inline function show():Void
  {
    FlxG.mouse.visible = true;
    // Reset the cursor mode.
    Cursor.cursorMode = Default;
  }

  /**
   * Hide the cursor.
   */
  public static inline function hide():Void
  {
    FlxG.mouse.visible = false;
    // Reset the cursor mode.
    Cursor.cursorMode = null;
  }

  public static inline function toggle():Void
  {
    if (FlxG.mouse.visible)
    {
      hide();
    }
    else
    {
      show();
    }
  }

  /**
   * 默认指针用的图：`assets/preload/images/microui/all/cursor.png`（200×200 的画布，
   * 箭头本体只占 `x 55..171, y 27..174`，四周全是透明留白）。
   *
   * - `scale 0.22`：200px 画布 → 44px，箭头本体约 26×33px，和原来 32×32 的指针视觉尺寸一致；
   * - `offsetX/Y` 只是**兜底值**：真正用的偏移由 {@link contentAnchor} 在加载时按图的
   *   不透明像素现算（见 {@link computeHotspotOffset}）。写死数字迟早会和实际图对不上 ——
   *   这张图的箭头尖在 `(67, 27)`，按 0.22 缩放就是 `(-15, -6)`，而旧代码写的 `-10` 会让
   *   指针整体偏右 5px，看着指在按钮上、点下去却点空了。
   *
   * 走 {@link resolveDefaultParams()} 而不是字面量：图没被资源系统收录时整组退回旧指针
   * （32×32、scale 1），否则会出现「0.22 缩放的 32px 图」这种 7px 的小得看不见的指针。
   */
  public static final CURSOR_DEFAULT_PARAMS:CursorParams = resolveDefaultParams();

  static function resolveDefaultParams():CursorParams
  {
    var microui:CursorParams = {
      graphic: Paths.image('microui/all/cursor'),
      scale: 0.22,
      offsetX: -15,
      offsetY: -6,
      contentAnchor: true,
    };

    #if sys
    try
    {
      if (Assets.exists(microui.graphic, openfl.utils.AssetType.IMAGE)) return microui;
    }
    catch (e:Dynamic)
    {
      // 资源系统还没就绪，当作不存在处理。
    }

    return {
      graphic: "assets/images/cursor/cursor-default.png",
      scale: 1.0,
      offsetX: 0,
      offsetY: 0,
      contentAnchor: true,
    };
    #else
    return microui;
    #end
  }

  static var assetCursorDefault:Null<BitmapData> = null;

  public static final CURSOR_CROSS_PARAMS:CursorParams = {
    graphic: "assets/images/cursor/cursor-cross.png",
    scale: 1.0,
    offsetX: 0,
    offsetY: 0,
  };
  static var assetCursorCross:Null<BitmapData> = null;

  public static final CURSOR_ERASER_PARAMS:CursorParams = {
    graphic: "assets/images/cursor/cursor-eraser.png",
    scale: 1.0,
    offsetX: 0,
    offsetY: 0,
    contentAnchor: true,
  };
  static var assetCursorEraser:Null<BitmapData> = null;

  public static final CURSOR_GRABBING_PARAMS:CursorParams = {
    graphic: "assets/images/cursor/cursor-grabbing.png",
    scale: 1.0,
    offsetX: -8,
    offsetY: 0,
    contentAnchor: true,
  };
  static var assetCursorGrabbing:Null<BitmapData> = null;

  public static final CURSOR_HOURGLASS_PARAMS:CursorParams = {
    graphic: "assets/images/cursor/cursor-hourglass.png",
    scale: 1.0,
    offsetX: 0,
    offsetY: 0,
  };
  static var assetCursorHourglass:Null<BitmapData> = null;

  public static final CURSOR_POINTER_PARAMS:CursorParams = {
    graphic: "assets/images/cursor/cursor-pointer.png",
    scale: 1.0,
    offsetX: -8,
    offsetY: 0,
    contentAnchor: true,
  };
  static var assetCursorPointer:Null<BitmapData> = null;

  public static final CURSOR_TEXT_PARAMS:CursorParams = {
    graphic: "assets/images/cursor/cursor-text.png",
    scale: 0.2,
    offsetX: 0,
    offsetY: 0,
  };
  static var assetCursorText:Null<BitmapData> = null;

  public static final CURSOR_TEXT_VERTICAL_PARAMS:CursorParams = {
    graphic: "assets/images/cursor/cursor-text-vertical.png",
    scale: 0.2,
    offsetX: 0,
    offsetY: 0,
  };
  static var assetCursorTextVertical:Null<BitmapData> = null;

  public static final CURSOR_ZOOM_IN_PARAMS:CursorParams = {
    graphic: "assets/images/cursor/cursor-zoom-in.png",
    scale: 1.0,
    offsetX: 0,
    offsetY: 0,
  };
  static var assetCursorZoomIn:Null<BitmapData> = null;

  public static final CURSOR_ZOOM_OUT_PARAMS:CursorParams = {
    graphic: "assets/images/cursor/cursor-zoom-out.png",
    scale: 1.0,
    offsetX: 0,
    offsetY: 0,
  };
  static var assetCursorZoomOut:Null<BitmapData> = null;

  public static final CURSOR_CROSSHAIR_PARAMS:CursorParams = {
    graphic: "assets/images/cursor/cursor-crosshair.png",
    scale: 1.0,
    offsetX: -16,
    offsetY: -16,
  };
  static var assetCursorCrosshair:Null<BitmapData> = null;

  public static final CURSOR_CELL_PARAMS:CursorParams = {
    graphic: "assets/images/cursor/cursor-cell.png",
    scale: 1.0,
    offsetX: -16,
    offsetY: -16,
  };
  static var assetCursorCell:Null<BitmapData> = null;

  public static final CURSOR_SCROLL_PARAMS:CursorParams = {
    graphic: "assets/images/cursor/cursor-scroll.png",
    scale: 0.2,
    offsetX: -15,
    offsetY: -15,
  };
  static var assetCursorScroll:Null<BitmapData> = null;

  static function set_cursorMode(value:Null<CursorMode>):Null<CursorMode>
  {
    if (value != null && cursorMode != value)
    {
      cursorMode = value;
      loadCursorGraphicSync(cursorMode);
    }
    return cursorMode;
  }

  /**
   * Loads the cursor graphic synchronously.
   *
   * @param value The cursor mode to load. If null, the cursor is unloaded.
   */
  static function loadCursorGraphicSync(?value:CursorMode = null):Void
  {
    applyCursorParams(value);
  }

  /**
   * Loads the cursor graphic asynchronously.
   *
   * @param value The cursor mode to load. If null, the cursor is unloaded.
   */
  static function loadCursorGraphicAsync(?value:CursorMode = null):Void
  {
    applyCursorParams(value, true);
  }

  static function applyCursorParams(mode:Null<CursorMode>, async:Bool = false)
  {
    if (mode == null)
    {
      FlxG.mouse.unload();
      return;
    }

    var data = switch (mode)
    {
      case Default: { cache: assetCursorDefault, params: CURSOR_DEFAULT_PARAMS, set: (bmp) -> assetCursorDefault = bmp };
      case Cross: { cache: assetCursorCross, params: CURSOR_CROSS_PARAMS, set: (bmp) -> assetCursorCross = bmp };
      case Eraser: { cache: assetCursorEraser, params: CURSOR_ERASER_PARAMS, set: (bmp) -> assetCursorEraser = bmp };
      case Grabbing: { cache: assetCursorGrabbing, params: CURSOR_GRABBING_PARAMS, set: (bmp) -> assetCursorGrabbing = bmp };
      case Hourglass: { cache: assetCursorHourglass, params: CURSOR_HOURGLASS_PARAMS, set: (bmp) -> assetCursorHourglass = bmp };
      case Pointer: { cache: assetCursorPointer, params: CURSOR_POINTER_PARAMS, set: (bmp) -> assetCursorPointer = bmp };
      case Text: { cache: assetCursorText, params: CURSOR_TEXT_PARAMS, set: (bmp) -> assetCursorText = bmp };
      case TextVertical: { cache: assetCursorTextVertical, params: CURSOR_TEXT_VERTICAL_PARAMS, set: (bmp) -> assetCursorTextVertical = bmp };
      case ZoomIn: { cache: assetCursorZoomIn, params: CURSOR_ZOOM_IN_PARAMS, set: (bmp) -> assetCursorZoomIn = bmp };
      case ZoomOut: { cache: assetCursorZoomOut, params: CURSOR_ZOOM_OUT_PARAMS, set: (bmp) -> assetCursorZoomOut = bmp };
      case Crosshair: { cache: assetCursorCrosshair, params: CURSOR_CROSSHAIR_PARAMS, set: (bmp) -> assetCursorCrosshair = bmp };
      case Cell: { cache: assetCursorCell, params: CURSOR_CELL_PARAMS, set: (bmp) -> assetCursorCell = bmp };
      case Scroll: { cache: assetCursorScroll, params: CURSOR_SCROLL_PARAMS, set: (bmp) -> assetCursorScroll = bmp };
      default: null;
    }

    if (data == null)
    {
      FlxG.mouse.unload();
      return;
    }

    if (data.cache != null)
    {
      applyGraphic(data.cache, data.params);
      return;
    }

    if (async)
    {
      var future:Future<BitmapData> = Assets.loadBitmapData(data.params.graphic);
      future.onComplete((bmp:BitmapData) -> {
        data.set(bmp);
        applyGraphic(bmp, data.params);
      });
      future.onError(onCursorError.bind(mode));
    }
    else
    {
      var bitmapData:Null<BitmapData> = null;

      try
      {
        bitmapData = Assets.getBitmapData(data.params.graphic);
      }
      catch (e:Dynamic)
      {
        trace(' WARNING '.warning() + '[Cursor] Could not load "${data.params.graphic}": $e');
      }

      // 自定义指针图缺失时退回系统指针，而不是让 `FlxG.mouse.load(null)` 画出空图 ——
      // 玩家看不到指针比看到默认箭头糟糕得多。
      if (bitmapData == null)
      {
        FlxG.mouse.unload();
        return;
      }

      data.set(bitmapData);
      applyGraphic(bitmapData, data.params);
    }
  }

  private static function applyGraphic(graphic:BitmapData, params:CursorParams):Void
  {
    final resolved:CursorParams = resolveParams(graphic, params);
    FlxG.mouse.load(graphic, resolved.scale, resolved.offsetX, resolved.offsetY);
  }

  /**
   * 把 `offsetX/Y` 换算成「让指针尖正好落在鼠标点上」的值。
   *
   * `FlxMouse.load()` 里 `cursor.x = XOffset; cursor.x` 是**未缩放**图的左上角，
   * 内容像素 `p` 会画在 `XOffset + p * Scale`。所以想要尖端对齐鼠标点，
   * 偏移就得是 `-尖端像素 * Scale`。
   */
  static function resolveParams(graphic:BitmapData, params:CursorParams):CursorParams
  {
    if (params.contentAnchor != true) return params;

    final hotspot:Null<{x:Int, y:Int}> = computeHotspotOffset(graphic, params.scale);
    if (hotspot == null) return params;

    return {
      graphic: params.graphic,
      scale: params.scale,
      offsetX: hotspot.x,
      offsetY: hotspot.y,
    };
  }

  /**
   * 找指针图的「尖」：最上面一行不透明像素，取这一行的水平中点。
   *
   * 箭头、手型、橡皮这类指针的尖端都在最上一行，这个判据比写死像素靠谱 ——
   * 换图、换分辨率、换皮肤都不用再手调偏移。
   * 全是透明像素（图加载失败）时返回 `null`，调用方退回原参数。
   */
  static function computeHotspotOffset(graphic:BitmapData, scale:Float):Null<{x:Int, y:Int}>
  {
    final width:Int = graphic.width;
    final height:Int = graphic.height;

    for (y in 0...height)
    {
      var firstX:Int = -1;
      var lastX:Int = -1;

      for (x in 0...width)
      {
        // 只看 alpha：阈值 8 是为了跳过抗锯齿边缘的近乎透明的像素。
        if (((graphic.getPixel32(x, y) >>> 24) & 0xFF) > 8)
        {
          if (firstX == -1) firstX = x;
          lastX = x;
        }
      }

      if (firstX != -1)
      {
        final tipX:Int = Std.int((firstX + lastX) / 2);
        return {x: -Std.int(Math.round(tipX * scale)), y: -Std.int(Math.round(y * scale))};
      }
    }

    return null;
  }

  static function onCursorError(cursorMode:CursorMode, error:String):Void
  {
    trace("Failed to load cursor graphic for cursor mode " + cursorMode + ": " + error);
  }

  #if FEATURE_HAXEUI
  public static function registerHaxeUICursors():Void
  {
    CursorHelper.useCustomCursors = true;
    registerHaxeUICursor('default', CURSOR_DEFAULT_PARAMS);
    registerHaxeUICursor('cross', CURSOR_CROSS_PARAMS);
    registerHaxeUICursor('eraser', CURSOR_ERASER_PARAMS);
    registerHaxeUICursor('grabbing', CURSOR_GRABBING_PARAMS);
    registerHaxeUICursor('hourglass', CURSOR_HOURGLASS_PARAMS);
    registerHaxeUICursor('pointer', CURSOR_POINTER_PARAMS);
    registerHaxeUICursor('move', CURSOR_POINTER_PARAMS);
    registerHaxeUICursor('text', CURSOR_TEXT_PARAMS);
    registerHaxeUICursor('text-vertical', CURSOR_TEXT_VERTICAL_PARAMS);
    registerHaxeUICursor('zoom-in', CURSOR_ZOOM_IN_PARAMS);
    registerHaxeUICursor('zoom-out', CURSOR_ZOOM_OUT_PARAMS);
    registerHaxeUICursor('crosshair', CURSOR_CROSSHAIR_PARAMS);
    registerHaxeUICursor('cell', CURSOR_CELL_PARAMS);
    registerHaxeUICursor('scroll', CURSOR_SCROLL_PARAMS);
  }

  public static function registerHaxeUICursor(id:String, params:CursorParams):Void
  {
    // HaxeUI 自己也会用 `FlxG.mouse.load()` 换指针（鼠标移到面板上时），
    // 所以这里必须和 `applyGraphic()` 用同一套算出来的偏移，否则一进面板指针又偏了。
    final resolved:CursorParams = resolveParamsForPath(params);
    CursorHelper.registerCursor(id, resolved.graphic, resolved.scale, resolved.offsetX, resolved.offsetY);
  }

  static function resolveParamsForPath(params:CursorParams):CursorParams
  {
    if (params.contentAnchor != true) return params;

    #if sys
    try
    {
      final bmp:Null<BitmapData> = Assets.getBitmapData(params.graphic);
      if (bmp != null) return resolveParams(bmp, params);
    }
    catch (e:Dynamic)
    {
      // 还没进资源系统就当没有，用参数里的兜底偏移。
    }
    #end

    return params;
  }
  #end
}

// https://developer.mozilla.org/en-US/docs/Web/CSS/cursor
enum CursorMode
{
  Default;
  Cross;
  Eraser;
  Grabbing;
  Hourglass;
  Pointer;
  Text;
  TextVertical;
  ZoomIn;
  ZoomOut;
  Crosshair;
  Cell;
  Scroll;
}

/**
 * Static data describing how a cursor should be rendered.
 */
typedef CursorParams =
{
  graphic:String,
  scale:Float,
  offsetX:Int,
  offsetY:Int,

  /**
   * `true` 表示「热点在图的尖端」，加载时按不透明像素现算偏移（见 `Cursor.computeHotspotOffset`）。
   *
   * 箭头、手型、橡皮这类指针是尖对齐；十字准星、文本 I 型、放大镜的热点在图中心，
   * 那些模式不要开这个开关，继续用各自调好的固定偏移。
   */
  ?contentAnchor:Bool,
}
