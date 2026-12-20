package states.editors.content;

import haxe.Exception;
import sys.io.File;
import lime.app.Application;
import lime.ui.FileDialog;
import lime.ui.FileDialogFilter;
import flash.net.FileFilter;
import flixel.FlxBasic;

// 适配当前打包的 lime API（静态 FileDialog.openFile/saveFile/openDirectory）。
class FileDialogHandler extends FlxBasic
{
	public var onComplete:Void->Void;
	public var onCancel:Void->Void;
	public var onError:Void->Void;

	public var data:String;
	public var path:String;
	public var completed:Bool = true;

	public function new()
	{
		super();
	}

	function getWindow():lime.ui.Window
	{
		return Application.current != null ? Application.current.window : null;
	}

	public function save(?fileName:String = '', ?dataToSave:String = '', ?onComplete:Void->Void, ?onCancel:Void->Void, ?onError:Void->Void)
	{
		if(!completed) throw new Exception('You must finish previous operation before starting a new one.');
		_startUp(onComplete, onCancel, onError);

		var payload:String = dataToSave != null ? dataToSave : '';
		var filters = [new FileDialogFilter('JSON', 'json')];
		FileDialog.saveFile(getWindow(), 'Save File', function(savedPath:String, _)
		{
			if(savedPath == null)
			{
				finishCancel();
				return;
			}
			try
			{
				this.path = savedPath;
				File.saveContent(savedPath, payload);
				this.data = payload;
				finishComplete();
			}
			catch(e:Dynamic)
			{
				trace('Save failed: $e');
				finishError();
			}
		}, filters, fileName);
	}

	public function open(?defaultName:String = null, ?title:String = null, ?filter:Array<FileFilter> = null, ?onComplete:Void->Void, ?onCancel:Void->Void, ?onError:Void->Void)
	{
		if(!completed) throw new Exception('You must finish previous operation before starting a new one.');
		_startUp(onComplete, onCancel, onError);

		var filters:Array<FileDialogFilter> = [];
		if(filter != null)
		{
			for(f in filter)
			{
				var ext = StringTools.replace(f.extension, '*.', '');
				filters.push(new FileDialogFilter(f.description != null ? f.description : 'Files', ext));
			}
		}
		if(filters.length == 0) filters = null;

		FileDialog.openFile(getWindow(), title != null ? title : 'Open File', function(files:Array<String>, _)
		{
			if(files == null || files.length == 0)
			{
				finishCancel();
				return;
			}
			try
			{
				this.path = files[0].replace('\\', '/');
				this.data = File.getContent(this.path);
				finishComplete();
			}
			catch(e:Dynamic)
			{
				trace('Open failed: $e');
				finishError();
			}
		}, filters, defaultName);
	}

	public function openDirectory(?title:String = null, ?onComplete:Void->Void, ?onCancel:Void->Void, ?onError:Void->Void)
	{
		if(!completed) throw new Exception('You must finish previous operation before starting a new one.');
		_startUp(onComplete, onCancel, onError);

		FileDialog.openDirectory(getWindow(), title != null ? title : 'Select Folder', function(dirs:Array<String>)
		{
			if(dirs == null || dirs.length == 0)
			{
				finishCancel();
				return;
			}
			this.path = dirs[0].replace('\\', '/');
			finishComplete();
		});
	}

	function _startUp(onComplete:Void->Void, onCancel:Void->Void, onError:Void->Void)
	{
		this.onComplete = onComplete;
		this.onCancel = onCancel;
		this.onError = onError;
		this.completed = false;
		this.data = null;
		this.path = null;
	}

	function finishComplete()
	{
		this.completed = true;
		if(onComplete != null) onComplete();
	}

	function finishCancel()
	{
		this.completed = true;
		if(onCancel != null) onCancel();
	}

	function finishError()
	{
		this.completed = true;
		if(onError != null) onError();
	}

	override function destroy()
	{
		completed = true;
		onComplete = null;
		onCancel = null;
		onError = null;
		data = null;
		path = null;
		super.destroy();
	}
}
