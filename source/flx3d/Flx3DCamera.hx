package flx3d;

#if THREE_D_SUPPORT
import away3d.cameras.Camera3D;
import away3d.containers.ObjectContainer3D;
import away3d.containers.View3D;
import away3d.entities.Mesh;
import away3d.entities.SegmentSet;
import away3d.entities.TextureProjector;
import away3d.events.Asset3DEvent;
import away3d.events.LoaderEvent;
import away3d.library.Asset3DLibrary;
import away3d.library.Asset3DLibraryBundle;
import away3d.library.assets.Asset3DType;
import away3d.lights.LightBase;
import away3d.loaders.misc.AssetLoaderContext;
import away3d.loaders.misc.AssetLoaderToken;
import away3d.loaders.parsers.*;
import away3d.materials.TextureMaterial;
import away3d.primitives.SkyBox;
import away3d.utils.Cast;
// 原版 `flx3d` 引的是 `away3d.utils.Utils.expect`，但 haxelib 上的 away3d 5.0.9
// 没有这个文件（它对应更新版）。这里用本文件末尾自带的 `expect()` 顶上。
import flixel.FlxG;
import flx3d.Flx3DUtil;
import haxe.io.Path;
import openfl.Assets;
#end
import flixel.FlxCamera;

class Flx3DCamera extends FlxCamera
{
	#if THREE_D_SUPPORT
	private static var __3DIDS:Int = 0;

	/**
	 * 断言 `asset` 是 `type` 的实例并返回它（类型收窄）。
	 *
	 * 等价于更新版 away3d 里的 `away3d.utils.Utils.expect`；haxelib 的 5.0.9 没带。
	 */
	static function expect<T>(asset:Dynamic, type:Class<T>):T
	{
		if (asset == null || !Std.isOfType(asset, type))
		{
			throw 'Expected ${Type.getClassName(type)}, got '
				+ (asset == null ? 'null' : Type.getClassName(Type.getClass(asset)));
		}
		return cast asset;
	}

	public var view:View3D;

	/**
	 * 已经加载完成的模型，按加载顺序排列。
	 *
	 * `Psych3D` 的 `set3DModelAngle(tag, index, …)` 要按下标取，所以这里公开。
	 * 注意：模型是**异步**加载的（`Asset3DEvent.ASSET_COMPLETE` 里才 push），
	 * 刚 `addModel` 完的同一帧里可能是空的。
	 */
	public var meshes:Array<Mesh> = [];

	public function new(X:Int = 0, Y:Int = 0, Width:Int = 0, Height:Int = 0, DefaultZoom:Float = 1)
	{
		if (!Flx3DUtil.is3DAvailable())
			throw "[Flx3DCamera] 3D is not available on this platform. Stages in use: "
				+ Flx3DUtil.getTotal3D()
				+ ", Max stages allowed: "
				+ FlxG.stage.stage3Ds.length
				+ ".";
		super(X, Y, Width, Height, DefaultZoom);
		__cur3DStageID = __3DIDS++;

		view = new View3D();
		view.width = this.width;
		view.height = this.height;
		view.visible = true;

		FlxG.stage.addChild(view);
	}

	public override function render()
	{
		super.render();

		view.x = FlxG.game.x + FlxG.game.scaleX * (flashSprite.x + flashSprite.scaleX * (_scrollRect.x + _scrollRect.scaleX * (_scrollRect.scrollRect.x)));
		view.x -= _scrollRect.scrollRect.width * ((zoom / initialZoom) - 1) / 2;
		view.y = FlxG.game.y + FlxG.game.scaleY * (flashSprite.y + flashSprite.scaleY * (_scrollRect.y + _scrollRect.scaleY * (_scrollRect.scrollRect.y)));
		view.y -= _scrollRect.scrollRect.height * ((zoom / initialZoom) - 1) / 2;

		view.width = _scrollRect.scrollRect.width / initialZoom;
		view.width += _scrollRect.scrollRect.width / initialZoom * ((zoom / initialZoom) - 1);
		view.height = _scrollRect.scrollRect.height / initialZoom;
		view.height += _scrollRect.scrollRect.height / initialZoom * ((zoom / initialZoom) - 1);

		view.render();
	}

	public function addModel(assetPath:String, callback:Asset3DEvent->Void, ?texturePath:String, smoothTexture:Bool = true)
	{
		var model = Assets.getBytes(assetPath);
		if (model == null)
			throw 'Model at ${assetPath} was not found.';

		var material:TextureMaterial = null;
		if (texturePath != null)
			material = new TextureMaterial(Cast.bitmapTexture(Assets.getBitmapData(texturePath, true, false)), smoothTexture);

		return addModelFromData(model, assetPath, callback, material);
	}

	/**
	 * 用**已经读到的字节**加载模型。
	 *
	 * `addModel()` 走的是 `Assets.getBytes()`，那对 mod 目录里的磁盘文件不保证能取到
	 * （安卓尤其如此，见 `FileUtil.readBitmapFromPath()` 的来由）。`Psych3D` 先把字节和
	 * 贴图自己解析好，再从这里进来，路径与资源系统就解耦了。
	 *
	 * @param model    模型字节（OBJ/DAE/MD2/MD5/AWD）
	 * @param label    只用来判断扩展名 + 日志，可以是任意标识
	 * @param material 贴图材质；为 null 时用模型自带的 .mtl
	 */
	public function addModelFromData(model:Dynamic, label:String, callback:Asset3DEvent->Void, ?material:TextureMaterial):AssetLoaderToken
	{
		if (model == null)
			throw 'Model "$label" has no data.';

		var context = new AssetLoaderContext();
		var noExt = Path.withoutExtension(label);
		context.mapUrlToData(Path.withoutDirectory(noExt) + '.mtl', noExt + '.mtl');

		return loadData(model, context, switch (Path.extension(label).toLowerCase())
		{
			case "dae": new DAEParser();
			case "md2": new MD2Parser();
			case "md5": new MD5MeshParser();
			case "awd": new AWDParser();
			default: new OBJParser();
		}, (event:Asset3DEvent) ->
			{
				if (event.asset != null && event.asset.assetType == Asset3DType.MESH)
				{
					var mesh:Mesh = cast event.asset;
					if (material != null)
						mesh.material = material;
					meshes.push(mesh);
				}
				callback(event);
			});
	}

	private var __cur3DStageID:Int;
	private var _loaders:Map<Asset3DLibraryBundle, AssetLoaderToken> = [];

	private function loadData(data:Dynamic, context:AssetLoaderContext, parser:ParserBase, onAssetCallback:Asset3DEvent->Void):AssetLoaderToken
	{
		var token:AssetLoaderToken;

		var lib:Asset3DLibraryBundle = Asset3DLibraryBundle.getInstance('Flx3DView-${__cur3DStageID}');
		token = lib.loadData(data, context, null, parser);

		token.addEventListener(Asset3DEvent.ASSET_COMPLETE, (event:Asset3DEvent) ->
		{
			// ! Taken from Loader3D https://github.com/openfl/away3d/blob/master/away3d/loaders/Loader3D.hx#L207-L232
			if (event.type == Asset3DEvent.ASSET_COMPLETE)
			{
				var obj:ObjectContainer3D = switch (event.asset.assetType)
				{
					case Asset3DType.LIGHT: expect(event.asset, LightBase);
					case Asset3DType.CONTAINER: expect(event.asset, ObjectContainer3D);
					case Asset3DType.MESH: expect(event.asset, Mesh);
					case Asset3DType.SKYBOX: expect(event.asset, SkyBox);
					case Asset3DType.TEXTURE_PROJECTOR: expect(event.asset, TextureProjector);
					case Asset3DType.CAMERA: expect(event.asset, Camera3D);
					case Asset3DType.SEGMENT_SET: expect(event.asset, SegmentSet);
					default: null;
				}
				if (obj != null && obj.parent == null)
					view.scene.addChild(obj);
			}

			if (onAssetCallback != null)
				onAssetCallback(event);
		});

		token.addEventListener(LoaderEvent.RESOURCE_COMPLETE, (_) ->
		{
			trace("Loader Finished...");
		});

		_loaders.set(lib, token);

		return token;
	}

	override function destroy()
	{
		if (meshes != null)
			for (mesh in meshes)
				mesh.dispose();

		var bundle = Asset3DLibraryBundle.getInstance('Flx3DView-${__cur3DStageID}');
		bundle.stopAllLoadingSessions();
		@:privateAccess {
			if (bundle._loadingSessions != null)
			{
				for (load in bundle._loadingSessions)
				{
					load.dispose();
				}
			}
			Asset3DLibrary._instances.remove('Flx3DView-${__cur3DStageID}');
		}

		FlxG.stage.removeChild(view);
		try
		{
			view.dispose();
		}
		catch (e)
		{
		}

		super.destroy();
	}

	public function addChild(c)
		view.scene.addChild(c);
	#end
}
