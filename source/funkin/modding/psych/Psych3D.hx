package funkin.modding.psych;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import funkin.play.PlayState;
import funkin.util.FileUtil;
import openfl.display.BitmapData;
import openfl.geom.Rectangle;

/**
 * 一个顶点。
 */
typedef Psych3DVec =
{
  var x:Float;
  var y:Float;
  var z:Float;
}

/** 一个贴图坐标。 */
typedef Psych3DUv =
{
  var u:Float;
  var v:Float;
}

/** 一个三角形：三个模型空间顶点 + 各自贴图坐标。 */
typedef Psych3DTri =
{
  var a:Psych3DVec;
  var b:Psych3DVec;
  var c:Psych3DVec;
  var ta:Psych3DUv;
  var tb:Psych3DUv;
  var tc:Psych3DUv;
}

/** 贴图：解码一次，采样时只读这个数组，不再走 `getPixel32`。 */
class Psych3DTexture
{
  public var w:Int = 0;
  public var h:Int = 0;
  public var px:Array<Int> = [];

  public function new(bitmap:BitmapData)
  {
    w = bitmap.width;
    h = bitmap.height;
    px.resize(w * h);

    for (y in 0...h)
    {
      for (x in 0...w)
      {
        px[y * w + x] = bitmap.getPixel32(x, y);
      }
    }
  }
}

/** 一个模型：几何 + 贴图 + 自己的变换。 */
class Psych3DModel
{
  public var tris:Array<Psych3DTri> = [];
  public var texture:Null<Psych3DTexture> = null;
  public var pos:Psych3DVec = {x: 0, y: 0, z: 0};
  public var rot:Psych3DVec = {x: 0, y: 0, z: 0};
  public var scale:Float = 1;

  public function new() {}
}

/**
 * 一帧里待画的一个三角形（已经投影到屏幕空间）。
 */
private typedef Psych3DDrawTri =
{
  var x0:Float;
  var y0:Float;
  var x1:Float;
  var y1:Float;
  var x2:Float;
  var y2:Float;
  var u0:Float;
  var v0:Float;
  var u1:Float;
  var v1:Float;
  var u2:Float;
  var v2:Float;
  var depth:Float;
  var shade:Float;
  var texture:Psych3DTexture;
}

/**
 * Lua 侧的「简单 3D 场景」。
 *
 * ## 为什么不用 flx3d / away3d
 *
 * 本项目里确实接了 `flx3d` + `away3d 5.0.9`（照 `source-codename`），但实测在这套
 * openfl 9 原生栈上：`Flx3DCamera` 建得出来（相机列表里能看到它），画面却完全没合成；
 * 退出这首歌时 away3d 自己的 `AGALProgram3DCache` 在 context 回收链里空引用崩掉
 * （`Program3D.hx#597 → AGALProgram3DCache#65`）。根因是 away3d 是 2014 年的库，
 * 对 openfl 9 的 `Context3D` 生命周期假设已经不成立。
 *
 * 所以这一层改成**纯软件渲染**：自己解析 OBJ、自己做模型/相机变换、自己光栅化到一张
 * `BitmapData`，再当成 `FlxSprite` 贴到画面上。好处是：
 * - 不碰 Stage3D / GL，不会让驱动或 context 挂掉；
 * - 桌面和安卓行为完全一致（安卓没有 Stage3D）；
 * - 分辨率固定 320×180，渲染量和屏幕大小无关，4K 也不会变慢。
 *
 * 代价是没有光照模型、没有阴影贴图，只有一个方向光近似；足够做「简单 3D 场景」。
 *
 * ## Lua 侧
 *
 * ```
 * add3DCamera('c')
 * add3DModel('c', 'mods/mymod/models/cube.obj', 'mods/mymod/images/skin.png')
 * set3DModelAngle('c', 1, 0, 45, 0)
 * ```
 *
 * 模型按下标（**从 1 起**）引用；`set3D*` 在目标不存在时静默返回。
 */
class Psych3D
{
  /** 内部渲染分辨率。屏幕多大都按这个尺寸画，再拉伸上去。 */
  public static inline var RENDER_W:Int = 320;

  /** 见 {@link RENDER_W}。 */
  public static inline var RENDER_H:Int = 180;

  /** 角度 → 弧度的换算因子。写成字面量是因为 `static inline` 只接受常量表达式。 */
  static inline var DEG:Float = 0.017453292519943295;

  /** tag → 场景。 */
  static var _scenes:Map<String, Psych3DScene> = new Map<String, Psych3DScene>();

  /**
   * 软件渲染在任何平台都能跑，所以这里恒 `true`。
   *
   * 保留这个 API 是为了让脚本还能写 `if not is3DAvailable() then return end`
   * （那套写法对 flx3d 时期是有意义的，留着不吃亏）。
   */
  public static function isAvailable():Bool
  {
    return true;
  }

  /**
   * 建一个 3D 场景层并挂到当前 State 上。
   *
   * 层铺满整个游戏窗口（`x/y/width/height` 只影响它的屏幕矩形，默认全屏），
   * 默认相机在 `z = -400` 看向原点，所以 `add3DModel` 之后立刻就能看见。
   *
   * @param tag    自己起的名字，后面 `add3DModel` / `set3D*` 都用它
   * @param x      屏幕坐标 X
   * @param y      屏幕坐标 Y
   * @param width  视口宽，`<= 0` 用游戏窗口宽
   * @param height 视口高，`<= 0` 用游戏窗口高
   */
  public static function addCamera(tag:String, x:Float = 0, y:Float = 0, width:Int = 0, height:Int = 0):Bool
  {
    return createScene(tag, x, y, width, height, false);
  }

  /**
   * 建一个 **3D 舞台**：铺满整个画面、不透明、并且画在**角色后面**。
   *
   * 和 {@link addCamera} 的区别就三点：
   * 1. 层插到 State 成员表的**最前面**（`insert(0, …)`），所以它先画 ——
   *    2D 角色、谱面、HUD 全都在它上面，正是「3D 舞台 + 2D 角色」要的层序；
   * 2. 背景默认不透明（纯黑），否则会透出引擎自己的 2D 舞台；
   * 3. **把 2D 舞台（`PlayState.currentStage`）隐藏掉** —— 不隐藏的话，
   *    那些 2D 背景图会盖在 3D 层上面。摘掉这个场景时会自动还原。
   *
   * 相机默认在 `(0, 0, -400)` 看向原点；用 `set3DCameraPos` / `set3DCameraAngle`
   * 调它就是在 3D 世界里推拉镜头。
   */
  public static function addStage(tag:String, x:Float = 0, y:Float = 0, width:Int = 0, height:Int = 0):Bool
  {
    return createScene(tag, x, y, width, height, true);
  }

  /**
   * 建场景的公共实现。
   *
   * @param behind `true` = 3D 舞台（插到最底层、不透明、隐藏 2D 舞台）；`false` = 覆盖层
   */
  static function createScene(tag:String, x:Float, y:Float, width:Int, height:Int, behind:Bool):Bool
  {
    if (tag == null || tag.length == 0) return false;
    if (_scenes.exists(tag)) return true;

    if (FlxG.state == null)
    {
      log('还没有正在运行的 State，3D 场景 "$tag" 建不了。');
      return false;
    }

    try
    {
      final scene:Psych3DScene = new Psych3DScene();

      final viewW:Float = width > 0 ? width : FlxG.width;
      final viewH:Float = height > 0 ? height : FlxG.height;

      scene.x = x;
      scene.y = y;
      scene.scale.set(viewW / RENDER_W, viewH / RENDER_H);

      // 只画在**游戏相机**上：`cameras` 默认包含所有相机，那样 HUD 那一遍会把它再画一次，
      // 直接盖住谱面。挂到 `FlxG.camera`（= camGame）就落在「游戏画面之上、HUD 之下」。
      final gameCamera:Null<FlxCamera> = FlxG.camera;
      if (gameCamera != null) scene.cameras = [gameCamera];

      if (behind)
      {
        // 舞台：先加进去再挪到最前面（`insert(0, …)` 会把它排在所有人之前 → 最先画 → 最底),
        // 并且刷成不透明背景。
        FlxG.state.insert(0, scene);
        scene.bgColor = 0xFF000000;
        scene.hidesStage = hidePlayStateStage(true);
      }
      else
      {
        FlxG.state.add(scene);
      }

      _scenes.set(tag, scene);

      // 成功也写日志：排查「什么都没有」时，最要紧的是先确认「到底有没有建」。
      final attached:Bool = FlxG.state.members != null && FlxG.state.members.indexOf(scene) >= 0;
      log('场景 "$tag" 已建（${behind ? '3D 舞台 / 最底层' : '覆盖层 / 最上层'}）：'
        + '缓冲 ${RENDER_W}x${RENDER_H} → 显示 ${Std.int(viewW)}x${Std.int(viewH)}'
        + ' @(${Std.int(x)},${Std.int(y)})，state=${Type.getClassName(Type.getClass(FlxG.state))}'
        + ' 成员=${attached} 序号=${FlxG.state.members == null ? -1 : FlxG.state.members.indexOf(scene)}'
        + '，相机=${gameCamera == null ? 'null' : 'ok'}');
      return true;
    }
    catch (e:Dynamic)
    {
      log('创建 3D 场景 "$tag" 失败：$e');
      return false;
    }
  }

  /**
   * 隐藏 / 还原引擎的 2D 舞台。
   *
   * 用 `Std.isOfType` 而不是反射：字段是 `PlayState.currentStage`（`Stage extends FlxSpriteGroup`），
   * hxcpp 下走反射容易因为字段被优化掉而拿到 null。
   *
   * @return 这次调用是否真的动到了舞台（用于记录「要不要还原」）
   */
  static function hidePlayStateStage(hide:Bool):Bool
  {
    if (!Std.isOfType(FlxG.state, PlayState)) return false;

    final playState:PlayState = cast FlxG.state;
    final stage:Null<flixel.group.FlxSpriteGroup> = playState.currentStage;
    if (stage == null) return false;

    stage.visible = !hide;
    return true;
  }

  /** 摘掉一个 3D 场景。 */
  public static function removeCamera(tag:String):Void
  {
    final scene:Null<Psych3DScene> = _scenes.get(tag);
    if (scene == null) return;

    // 3D 舞台走人之前先把引擎的 2D 舞台放回来，否则回菜单/换歌之后场景是空的。
    if (scene.hidesStage) hidePlayStateStage(false);

    _scenes.remove(tag);

    try
    {
      if (FlxG.state != null) FlxG.state.remove(scene, true);
      else scene.destroy();
    }
    catch (e:Dynamic)
    {
      log('移除 3D 场景 "$tag" 时出错：$e');
    }
  }

  /** 全部清掉。换歌 / 退出 PlayState 时调。 */
  public static function clear():Void
  {
    if (!_scenes.keys().hasNext()) return;

    final tags:Array<String> = [];
    for (tag in _scenes.keys())
      tags.push(tag);
    for (tag in tags)
      removeCamera(tag);
  }

  /** 帧计数，只为心跳日志。 */
  static var _frames:Int = 0;

  /**
   * 每帧调一次：把所有场景重画一遍。
   *
   * 由 `PlayState.update()` 驱动（和 `songShaderBinding.update()` 挨着）。
   * 不走 `FlxState` 的成员遍历，是因为那条路一旦 sprite 没进对 State 就完全静默 ——
   * 排查「什么都没有」时连个日志都抓不到。
   */
  public static function update():Void
  {
    if (!_scenes.keys().hasNext()) return;

    _frames++;

    // 前 2 秒密集报（第 30 / 90 帧），之后每 10 秒一次。
    // 排查「什么都没有」时，这条能一眼分开三种情况：
    //   模型 0 个          → add3DModel 没成功（它的失败日志在上面）
    //   模型 ≥1 但 0 像素   → 变换/投影把它裁掉了（模型在相机背后或太小）
    //   像素 >0 却看不见    → 上传/绘制那一层的问题
    final heartbeat:Bool = _frames == 30 || _frames == 90 || _frames % 600 == 0;

    for (tag in _scenes.keys())
    {
      final scene:Null<Psych3DScene> = _scenes.get(tag);
      if (scene == null) continue;

      scene.redraw();

      if (heartbeat)
      {
        log('场景 "$tag"：模型 ${scene.models.length} 个，本帧画了 ${scene.lastPainted} 像素'
          + '（缓冲 ${RENDER_W}x${RENDER_H}，显示 ${Std.int(scene.width * scene.scale.x)}x${Std.int(scene.height * scene.scale.y)}'
          + ' @(${Std.int(scene.x)},${Std.int(scene.y)})，visible=${scene.visible} alpha=${scene.alpha}'
          + '，相机数 ${scene.cameras == null ? 0 : scene.cameras.length}）');
      }
    }
  }

  /**
   * 往场景里加一个模型。
   *
   * 只认 `.obj` 的 `v` / `vt` / `f`（三角或四边形，自动扇形三角化）。
   * `vn` / `usemtl` / `mtllib` 会被忽略——光照由 {@link Psych3DScene} 自己按面法线算。
   *
   * @param tag         `addCamera` 用的名字
   * @param modelPath   模型路径。先按磁盘路径找（`mods/xxx/models/a.obj`，
   *                    或模组内相对路径 `models/a.obj`），再退回资源系统。
   * @param texturePath 贴图路径，可省；省了画成灰白
   * @param scale       统一缩放，`<= 0` 当 1
   */
  public static function addModel(tag:String, modelPath:String, ?texturePath:String, scale:Float = 1):Bool
  {
    final scene:Null<Psych3DScene> = _scenes.get(tag);
    if (scene == null)
    {
      log('add3DModel("$tag")：还没有这个场景，先 add3DCamera("$tag")。');
      return false;
    }

    final text:Null<String> = readText(modelPath);
    if (text == null)
    {
      log('读不到模型 "$modelPath"。路径按游戏工作目录（bin）算，形如 mods/<模组>/models/a.obj。');
      return false;
    }

    final model:Psych3DModel = new Psych3DModel();
    model.scale = scale <= 0 ? 1 : scale;

    final triCount:Int = parseObj(text, model);
    if (triCount == 0)
    {
      log('模型 "$modelPath" 里没解析出三角形（只支持 v / vt / f）。');
      return false;
    }

    if (texturePath != null && texturePath.length > 0)
    {
      final bitmap:Null<BitmapData> = readBitmap(texturePath);
      if (bitmap == null) log('读不到贴图 "$texturePath"，模型会画成灰白。');
      else model.texture = new Psych3DTexture(bitmap);
    }

    scene.models.push(model);

    log('模型 "$modelPath" 已载入：$triCount 个三角形，'
      + (model.texture == null ? '没有贴图（画灰白）' : '贴图 ${model.texture.w}x${model.texture.h}'));
    return true;
  }

  /** 相机位置。默认 `(0, 0, -400)`：z 越小离模型越远。 */
  public static function setCameraPos(tag:String, x:Float = 0, y:Float = 0, z:Float = -400):Void
  {
    final scene:Null<Psych3DScene> = _scenes.get(tag);
    if (scene == null) return;

    scene.camPos.x = x;
    scene.camPos.y = y;
    scene.camPos.z = z;
  }

  /** 相机朝向（度）。`y` 是左右转，转视角通常只动这一个。 */
  public static function setCameraAngle(tag:String, x:Float = 0, y:Float = 0, z:Float = 0):Void
  {
    final scene:Null<Psych3DScene> = _scenes.get(tag);
    if (scene == null) return;

    scene.camRot.x = x;
    scene.camRot.y = y;
    scene.camRot.z = z;
  }

  /**
   * 背景不透明度：`0` = 透明（只叠模型，游戏画面还看得见），`1` = 纯黑（完整的 3D 场景）。
   */
  public static function setBackground(tag:String, alpha:Float = 0):Void
  {
    final scene:Null<Psych3DScene> = _scenes.get(tag);
    if (scene == null) return;

    final a:Float = alpha < 0 ? 0 : (alpha > 1 ? 1 : alpha);
    scene.bgColor = (Std.int(a * 255) << 24);
  }

  /** 让第 `index` 个模型（**从 1 起**）转到指定角度。 */
  public static function setModelAngle(tag:String, index:Int = 1, x:Float = 0, y:Float = 0, z:Float = 0):Void
  {
    final model:Null<Psych3DModel> = modelAt(tag, index);
    if (model == null) return;

    model.rot.x = x;
    model.rot.y = y;
    model.rot.z = z;
  }

  /** 让第 `index` 个模型（**从 1 起**）缩放到指定倍数。 */
  public static function setModelScale(tag:String, index:Int = 1, scale:Float = 1):Void
  {
    final model:Null<Psych3DModel> = modelAt(tag, index);
    if (model == null) return;

    model.scale = scale <= 0 ? 1 : scale;
  }

  /** 第 `index` 个模型（1 起）；越界时返回 null，只报一次，避免脚本每帧调用就每帧写日志。 */
  static function modelAt(tag:String, index:Int):Null<Psych3DModel>
  {
    final scene:Null<Psych3DScene> = _scenes.get(tag);
    if (scene == null) return null;

    final i:Int = index - 1;
    if (i < 0 || i >= scene.models.length)
    {
      final warnKey:String = '$tag#$index';
      if (!_warnedIndex.exists(warnKey))
      {
        _warnedIndex.set(warnKey, true);
        log('场景 "$tag" 里没有第 $index 个模型（当前 ${scene.models.length} 个）。');
      }
      return null;
    }

    return scene.models[i];
  }

  static var _warnedIndex:Map<String, Bool> = new Map<String, Bool>();

  // ---- 读文件 ----

  /**
   * 读文本：磁盘优先，再退资源系统。
   *
   * 顺序是有讲究的：mod 里的 `.obj` 在磁盘上，但**不在** openfl 的资源清单里；
   * 反过来 APK 里的内置资源在磁盘上不存在。两边都试一遍，谁先命中用谁。
   */
  static function readText(path:String):Null<String>
  {
    if (path == null || path.length == 0) return null;

    #if sys
    for (candidate in diskCandidates(path))
    {
      try
      {
        if (!sys.FileSystem.exists(candidate) || sys.FileSystem.isDirectory(candidate)) continue;
        return sys.io.File.getContent(candidate);
      }
      catch (e:Dynamic) {}
    }

    // 模组内相对路径（`models/a.obj`），交给 Psych 的搜索顺序去猜。
    try
    {
      final resolved:Null<String> = PsychMods.findFile(path);
      if (resolved != null && resolved != path)
      {
        try
        {
          return sys.io.File.getContent(resolved);
        }
        catch (e:Dynamic) {}
      }
    }
    catch (e:Dynamic) {}
    #end

    try
    {
      final bytes = openfl.utils.Assets.getBytes(path);
      if (bytes != null) return bytes.toString();
    }
    catch (e:Dynamic) {}

    return null;
  }

  /**
   * 读贴图。走 `FileUtil.readBitmapFromPath()` —— 桌面 `BitmapData.fromFile()` 能用、
   * 安卓恒 null（见那个函数的注释），所以磁盘图一律从这一条进。
   */
  static function readBitmap(path:String):Null<BitmapData>
  {
    #if sys
    for (candidate in diskCandidates(path))
    {
      final disk:Null<BitmapData> = FileUtil.readBitmapFromPath(candidate);
      if (disk != null) return disk;
    }
    #end

    try
    {
      return openfl.utils.Assets.getBitmapData(path, false, false);
    }
    catch (e:Dynamic)
    {
      return null;
    }
  }

  #if sys
  /** 「游戏工作目录相对路径」的候选：原样，以及 exe 所在目录（`bin`）拼上去的版本。 */
  static function diskCandidates(path:String):Array<String>
  {
    final result:Array<String> = [path];

    try
    {
      final dir:String = FileUtil.get_gameDirectory();
      if (dir != null && dir.length > 0)
      {
        final joined:String = haxe.io.Path.join([dir, path]);
        if (!result.contains(joined)) result.push(joined);
      }
    }
    catch (e:Dynamic) {}

    return result;
  }
  #end

  // ---- OBJ 解析 ----

  /**
   * 按空白切一个 OBJ 行。
   *
   * **不能用 `~/\\s+/.split(line)`**：Haxe 的 `EReg.split` 在不带 `"g"` 标志时**只按第一个**
   * 匹配切分（`"v 1 2 3"` 会切成 `["v", "1 2 3"]`，长度 2），于是下面所有
   * `parts.length >= 4` 的判断永远不成立、三角形恒为 0 —— 表现是「场景建出来了但没东西」。
   * 手写扫描既避开这个坑，也比每行 new 一个 EReg 省。
   */
  static function tokenize(line:String):Array<String>
  {
    final out:Array<String> = [];
    final n:Int = line.length;
    var i:Int = 0;

    while (i < n)
    {
      while (i < n && isSpaceCode(line.charCodeAt(i))) i++;
      final start:Int = i;
      while (i < n && !isSpaceCode(line.charCodeAt(i))) i++;
      if (i > start) out.push(line.substring(start, i));
    }

    return out;
  }

  static inline function isSpaceCode(code:Int):Bool
  {
    return code == 32 || code == 9 || code == 13;
  }

  /**
   * 把 OBJ 文本灌进 `model`，返回三角形数量。
   *
   * 只接受 `v` / `vt` / `f`：
   * - `f` 支持 `v`、`v/vt`、`v//vn`、`v/vt/vn` 四种写法，索引可正可负（负数按「从末尾数」）；
   * - 多边形按扇形三角化；
   * - 没有 `vt` 的面用 (0,0)，反正贴图会退化成单色。
   */
  static function parseObj(text:String, model:Psych3DModel):Int
  {
    final verts:Array<Psych3DVec> = [];
    final uvs:Array<Psych3DUv> = [];

    for (rawLine in text.split('\n'))
    {
      final line:String = StringTools.trim(rawLine);
      if (line.length == 0 || line.charAt(0) == '#') continue;

      final parts:Array<String> = tokenize(line);
      if (parts.length == 0) continue;

      switch (parts[0])
      {
        case 'v' if (parts.length >= 4):
          verts.push({
            x: Std.parseFloat(parts[1]),
            y: Std.parseFloat(parts[2]),
            z: Std.parseFloat(parts[3])
          });

        case 'vt' if (parts.length >= 3):
          uvs.push({u: Std.parseFloat(parts[1]), v: Std.parseFloat(parts[2])});

        case 'f' if (parts.length >= 4):
          final idx:Array<Int> = [];
          final uvIdx:Array<Int> = [];

          for (i in 1...parts.length)
          {
            final token:String = parts[i];
            final slash:Int = token.indexOf('/');
            final vPart:String = slash < 0 ? token : token.substr(0, slash);

            idx.push(resolveObjIndex(vPart, verts.length));

            var uvPart:String = '';
            if (slash >= 0)
            {
              final rest:String = token.substr(slash + 1);
              final next:Int = rest.indexOf('/');
              uvPart = next < 0 ? rest : rest.substr(0, next);
            }
            uvIdx.push(uvPart.length == 0 ? -1 : resolveObjIndex(uvPart, uvs.length));
          }

          // 扇形三角化：0-1-2, 0-2-3, ...
          for (k in 2...idx.length)
          {
            final ia:Int = idx[0], ib:Int = idx[k - 1], ic:Int = idx[k];
            if (ia < 0 || ib < 0 || ic < 0) continue;

            final ua:Int = uvIdx[0], ub:Int = uvIdx[k - 1], uc:Int = uvIdx[k];

            model.tris.push({
              a: verts[ia],
              b: verts[ib],
              c: verts[ic],
              ta: ua < 0 ? {u: 0.0, v: 0.0} : uvs[ua],
              tb: ub < 0 ? {u: 0.0, v: 0.0} : uvs[ub],
              tc: uc < 0 ? {u: 0.0, v: 0.0} : uvs[uc]
            });
          }
      }
    }

    return model.tris.length;
  }

  /** OBJ 索引是 1 起；负数表示「倒数第 |n| 个」。越界返回 -1。 */
  static function resolveObjIndex(token:String, count:Int):Int
  {
    final raw:Null<Int> = Std.parseInt(token);
    if (raw == null || raw == 0) return -1;

    final index:Int = raw > 0 ? raw - 1 : count + raw;
    return (index < 0 || index >= count) ? -1 : index;
  }

  // ---- 数学 ----

  /** 模型空间 → 世界空间（缩放 → X/Y/Z 旋转 → 平移）。 */
  public static function modelToWorld(x:Float, y:Float, z:Float, model:Psych3DModel):Psych3DVec
  {
    final s:Float = model.scale;
    var px:Float = x * s;
    var py:Float = y * s;
    var pz:Float = z * s;

    if (model.rot.x != 0)
    {
      final c:Float = Math.cos(model.rot.x * DEG);
      final sn:Float = Math.sin(model.rot.x * DEG);
      final ny:Float = py * c - pz * sn;
      pz = py * sn + pz * c;
      py = ny;
    }

    if (model.rot.y != 0)
    {
      final c:Float = Math.cos(model.rot.y * DEG);
      final sn:Float = Math.sin(model.rot.y * DEG);
      final nx:Float = px * c + pz * sn;
      pz = -px * sn + pz * c;
      px = nx;
    }

    if (model.rot.z != 0)
    {
      final c:Float = Math.cos(model.rot.z * DEG);
      final sn:Float = Math.sin(model.rot.z * DEG);
      final nx:Float = px * c - py * sn;
      py = px * sn + py * c;
      px = nx;
    }

    return {x: px + model.pos.x, y: py + model.pos.y, z: pz + model.pos.z};
  }

  /** 世界空间 → 相机空间（平移后按相机角度的**逆**旋转）。 */
  public static function worldToCamera(x:Float, y:Float, z:Float, camPos:Psych3DVec, camRot:Psych3DVec):Psych3DVec
  {
    var dx:Float = x - camPos.x;
    var dy:Float = y - camPos.y;
    var dz:Float = z - camPos.z;

    if (camRot.y != 0)
    {
      final c:Float = Math.cos(-camRot.y * DEG);
      final sn:Float = Math.sin(-camRot.y * DEG);
      final nx:Float = dx * c - dz * sn;
      final nz:Float = dx * sn + dz * c;
      dx = nx;
      dz = nz;
    }

    if (camRot.x != 0)
    {
      final c:Float = Math.cos(-camRot.x * DEG);
      final sn:Float = Math.sin(-camRot.x * DEG);
      final ny:Float = dy * c - dz * sn;
      final nz:Float = dy * sn + dz * c;
      dy = ny;
      dz = nz;
    }

    return {x: dx, y: dy, z: dz};
  }

  /** 统一走 `psychlua.log`：release 会把 `trace` 剔掉，写文件才看得到。 */
  static function log(message:String):Void
  {
    PsychLuaManager.fileLog('[Psych3D] $message');
  }
}

/**
 * 一个场景层：一张离屏位图 + 一堆模型，每帧自己重画。
 *
 * 继承 `FlxSprite` 是为了白拿 flixel 的调度：加进 State 之后 `update()` 每帧会被调，
 * 不需要在 `PlayState` 里再挂一条更新线。
 */
class Psych3DScene extends FlxSprite
{
  /** 离屏缓冲。它是 `pixels`，所以改完直接就是下一帧画面。 */
  public var buffer:BitmapData;

  public var models:Array<Psych3DModel> = [];

  public var camPos:Psych3DVec = {x: 0, y: 0, z: -400};
  public var camRot:Psych3DVec = {x: 0, y: 0, z: 0};

  /** 背景色（ARGB）。`alpha = 0` 表示透明，只画模型。 */
  public var bgColor:Int = 0x00000000;

  /** 这个场景是不是「3D 舞台」（建的时候隐藏了 2D 舞台，摘的时候要还原）。 */
  public var hidesStage:Bool = false;

  var _bufferRect:Rectangle;
  var _drawList:Array<Psych3DDrawTri> = [];

  public function new()
  {
    super();

    buffer = new BitmapData(Psych3D.RENDER_W, Psych3D.RENDER_H, true, 0x00000000);
    pixels = buffer;

    scrollFactor.set(0, 0);
    antialiasing = false;

    // 缩放要以**左上角**为锚点：`origin` 默认在图像中心，那样 `scale` 一放大，
    // 画面会被推到屏幕外（只看得见右下四分之一）。
    origin.set(0, 0);
    offset.set(0, 0);

    _bufferRect = new Rectangle(0, 0, Psych3D.RENDER_W, Psych3D.RENDER_H);
  }

  /**
   * 上一帧实际写进缓冲的像素数，给心跳日志用（0 = 什么都没画出来）。
   */
  public var lastPainted:Int = 0;

  /**
   * 画一帧。
   *
   * 流程：模型变换 → 相机变换 → 透视投影 → 按深度从远到近排序 → 逐三角形光栅化。
   * 只做画家算法不做 z-buffer：面片排序对凸的多面体（立方体这类）完全够用，
   * 复杂模型会有穿插，但这一层是给「简单 3D 场景」用的。
   *
   * **不在这里覆写 `update()`**：驱动权交给 `Psych3D.update()`（由 `PlayState.update` 调）。
   * 之前靠 `FlxState` 遍历成员来跑，一旦这个 sprite 没进到正确的 State 成员表里，
   * 表现就是「一声不响什么都没有」——现在至少心跳日志能说明它到底有没有被调。
   */
  public function redraw():Void
  {
    lastPainted = 0;
    buffer.fillRect(_bufferRect, bgColor);

    if (models.length == 0) return;

    _drawList.resize(0);

    final halfW:Float = Psych3D.RENDER_W * 0.5;
    final halfH:Float = Psych3D.RENDER_H * 0.5;
    // 60° 视场角的焦距。
    final focal:Float = 0.866 * Psych3D.RENDER_H;

    for (model in models)
    {
      final texture:Null<Psych3DTexture> = model.texture;

      for (tri in model.tris)
      {
        final wa:Psych3DVec = Psych3D.modelToWorld(tri.a.x, tri.a.y, tri.a.z, model);
        final wb:Psych3DVec = Psych3D.modelToWorld(tri.b.x, tri.b.y, tri.b.z, model);
        final wc:Psych3DVec = Psych3D.modelToWorld(tri.c.x, tri.c.y, tri.c.z, model);

        final ca:Psych3DVec = Psych3D.worldToCamera(wa.x, wa.y, wa.z, camPos, camRot);
        final cb:Psych3DVec = Psych3D.worldToCamera(wb.x, wb.y, wb.z, camPos, camRot);
        final cc:Psych3DVec = Psych3D.worldToCamera(wc.x, wc.y, wc.z, camPos, camRot);

        // 近裁剪：任意一个顶点跑到相机后面就整片丢掉。简单，但对「看方块」够用。
        if (ca.z < 1 || cb.z < 1 || cc.z < 1) continue;

        // 面法线（相机空间）→ 一个廉价的明暗：越正对相机越亮。
        final e1x:Float = cb.x - ca.x, e1y:Float = cb.y - ca.y, e1z:Float = cb.z - ca.z;
        final e2x:Float = cc.x - ca.x, e2y:Float = cc.y - ca.y, e2z:Float = cc.z - ca.z;
        final nx:Float = e1y * e2z - e1z * e2y;
        final ny:Float = e1z * e2x - e1x * e2z;
        final nz:Float = e1x * e2y - e1y * e2x;
        final len:Float = Math.sqrt(nx * nx + ny * ny + nz * nz);
        final shade:Float = len <= 0 ? 1 : 0.45 + 0.55 * Math.abs(nz / len);

        _drawList.push({
          x0: ca.x * focal / ca.z + halfW,
          y0: -ca.y * focal / ca.z + halfH,
          x1: cb.x * focal / cb.z + halfW,
          y1: -cb.y * focal / cb.z + halfH,
          x2: cc.x * focal / cc.z + halfW,
          y2: -cc.y * focal / cc.z + halfH,
          u0: tri.ta.u,
          v0: tri.ta.v,
          u1: tri.tb.u,
          v1: tri.tb.v,
          u2: tri.tc.u,
          v2: tri.tc.v,
          depth: (ca.z + cb.z + cc.z) / 3,
          shade: shade,
          texture: texture
        });
      }
    }

    if (_drawList.length == 0) return;

    // 远的先画（depth 大 = 远）。
    _drawList.sort(function(p, q) return p.depth > q.depth ? -1 : (p.depth < q.depth ? 1 : 0));

    for (tri in _drawList)
      rasterize(tri);
  }

  /** 填充一个三角形：重心坐标插值 UV + 最近邻采样 + 上面算好的明暗。 */
  function rasterize(tri:Psych3DDrawTri):Void
  {
    final area:Float = (tri.x1 - tri.x0) * (tri.y2 - tri.y0) - (tri.x2 - tri.x0) * (tri.y1 - tri.y0);
    if (area > -0.0001 && area < 0.0001) return;

    var minX:Int = Std.int(Math.min(tri.x0, Math.min(tri.x1, tri.x2)));
    var maxX:Int = Std.int(Math.max(tri.x0, Math.max(tri.x1, tri.x2))) + 1;
    var minY:Int = Std.int(Math.min(tri.y0, Math.min(tri.y1, tri.y2)));
    var maxY:Int = Std.int(Math.max(tri.y0, Math.max(tri.y1, tri.y2))) + 1;

    if (minX < 0) minX = 0;
    if (minY < 0) minY = 0;
    if (maxX > Psych3D.RENDER_W) maxX = Psych3D.RENDER_W;
    if (maxY > Psych3D.RENDER_H) maxY = Psych3D.RENDER_H;
    if (minX >= maxX || minY >= maxY) return;

    final texture:Null<Psych3DTexture> = tri.texture;
    final invArea:Float = 1 / area;
    final shade:Float = tri.shade;

    for (py in minY...maxY)
    {
      final fy:Float = py + 0.5;

      for (px in minX...maxX)
      {
        final fx:Float = px + 0.5;

        final w0:Float = ((tri.y1 - tri.y2) * (fx - tri.x2) + (tri.x2 - tri.x1) * (fy - tri.y2)) * invArea;
        final w1:Float = ((tri.y2 - tri.y0) * (fx - tri.x2) + (tri.x0 - tri.x2) * (fy - tri.y2)) * invArea;
        final w2:Float = 1 - w0 - w1;

        if (w0 < 0 || w1 < 0 || w2 < 0) continue;

        var color:Int;
        if (texture == null)
        {
          color = 0xFFB0B0B0;
        }
        else
        {
          final u:Float = w0 * tri.u0 + w1 * tri.u1 + w2 * tri.u2;
          final v:Float = w0 * tri.v0 + w1 * tri.v1 + w2 * tri.v2;

          var tx:Int = Std.int(u * texture.w) % texture.w;
          if (tx < 0) tx += texture.w;
          // OBJ 的 v 轴朝上，位图朝下。
          var ty:Int = Std.int((1 - v) * texture.h) % texture.h;
          if (ty < 0) ty += texture.h;

          color = texture.px[ty * texture.w + tx];
        }

        final alpha:Int = (color >>> 24) & 0xFF;
        if (alpha == 0) continue;

        final r:Int = Std.int(((color >> 16) & 0xFF) * shade);
        final g:Int = Std.int(((color >> 8) & 0xFF) * shade);
        final b:Int = Std.int((color & 0xFF) * shade);

        buffer.setPixel32(px, py, (alpha << 24) | (r << 16) | (g << 8) | b);
        lastPainted++;
      }
    }
  }

  override public function destroy():Void
  {
    // `pixels` 会把位图注册进 `FlxG.bitmap` 缓存，不摘掉的话每开一次歌就多一份 320×180 的帧。
    try
    {
      if (graphic != null) FlxG.bitmap.remove(graphic);
    }
    catch (e:Dynamic) {}

    models.resize(0);
    _drawList.resize(0);
    buffer = null;

    super.destroy();
  }
}
