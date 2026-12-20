package funkin.system;

import flixel.input.keyboard.FlxKey;

/** 把主引擎（source）中修改过的键位同步到 Psych / Codename 的独立输入系统。 */
class MainKeybindSync
{
	public static function getMainKeys(action:funkin.input.Controls.Action):Array<FlxKey>
	{
		final result:Array<FlxKey> = [];
		final player = funkin.PlayerSettings.player1;
		if (player == null || player.controls == null) return result;
		final keys = player.controls.getKeysForAction(action);
		if (keys != null)
		{
			for (key in keys)
			{
				if (key != FlxKey.NONE && !result.contains(key)) result.push(key);
			}
		}
		return result;
	}

	public static function applyToPsych():Void
	{
		try
		{
			final map = backend.ClientPrefs.keyBinds;
			if (map == null) return;
			final pairs:Array<{main:funkin.input.Controls.Action, target:String}> = [
				{main: funkin.input.Controls.Action.NOTE_UP, target: 'note_up'},
				{main: funkin.input.Controls.Action.NOTE_LEFT, target: 'note_left'},
				{main: funkin.input.Controls.Action.NOTE_DOWN, target: 'note_down'},
				{main: funkin.input.Controls.Action.NOTE_RIGHT, target: 'note_right'},
				{main: funkin.input.Controls.Action.UI_UP, target: 'ui_up'},
				{main: funkin.input.Controls.Action.UI_LEFT, target: 'ui_left'},
				{main: funkin.input.Controls.Action.UI_DOWN, target: 'ui_down'},
				{main: funkin.input.Controls.Action.UI_RIGHT, target: 'ui_right'},
				{main: funkin.input.Controls.Action.ACCEPT, target: 'accept'},
				{main: funkin.input.Controls.Action.BACK, target: 'back'},
				{main: funkin.input.Controls.Action.PAUSE, target: 'pause'},
				{main: funkin.input.Controls.Action.RESET, target: 'reset'},
				{main: funkin.input.Controls.Action.VOLUME_MUTE, target: 'volume_mute'},
				{main: funkin.input.Controls.Action.VOLUME_UP, target: 'volume_up'},
				{main: funkin.input.Controls.Action.VOLUME_DOWN, target: 'volume_down'}
			];
			for (pair in pairs)
			{
				map.set(pair.target, getMainKeys(pair.main));
			}
		}
		catch (e:Dynamic)
		{
			trace('[PsychSource] Failed to sync main keybinds: $e');
		}
	}

	public static function applyToCnE():Void
	{
		try
		{
			final o = codename.funkin.options.Options;
			o.P1_NOTE_LEFT = getMainKeys(funkin.input.Controls.Action.NOTE_LEFT);
			o.P1_NOTE_DOWN = getMainKeys(funkin.input.Controls.Action.NOTE_DOWN);
			o.P1_NOTE_UP = getMainKeys(funkin.input.Controls.Action.NOTE_UP);
			o.P1_NOTE_RIGHT = getMainKeys(funkin.input.Controls.Action.NOTE_RIGHT);
			o.P1_LEFT = getMainKeys(funkin.input.Controls.Action.UI_LEFT);
			o.P1_DOWN = getMainKeys(funkin.input.Controls.Action.UI_DOWN);
			o.P1_UP = getMainKeys(funkin.input.Controls.Action.UI_UP);
			o.P1_RIGHT = getMainKeys(funkin.input.Controls.Action.UI_RIGHT);
			o.P1_ACCEPT = getMainKeys(funkin.input.Controls.Action.ACCEPT);
			o.P1_BACK = getMainKeys(funkin.input.Controls.Action.BACK);
			o.P1_PAUSE = getMainKeys(funkin.input.Controls.Action.PAUSE);
			o.P1_RESET = getMainKeys(funkin.input.Controls.Action.RESET);
			o.P1_VOLUME_UP = getMainKeys(funkin.input.Controls.Action.VOLUME_UP);
			o.P1_VOLUME_DOWN = getMainKeys(funkin.input.Controls.Action.VOLUME_DOWN);
			o.P1_VOLUME_MUTE = getMainKeys(funkin.input.Controls.Action.VOLUME_MUTE);

			// 单人模式的 SOLO 键位同时拼接 P1/P2；清空 P2 防止旧默认方向键继续生效。
			o.P2_NOTE_LEFT = [];
			o.P2_NOTE_DOWN = [];
			o.P2_NOTE_UP = [];
			o.P2_NOTE_RIGHT = [];
			o.P2_LEFT = [];
			o.P2_DOWN = [];
			o.P2_UP = [];
			o.P2_RIGHT = [];
			o.P2_ACCEPT = [];
			o.P2_BACK = [];
			o.P2_PAUSE = [];
			o.P2_RESET = [];
			o.P2_VOLUME_UP = [];
			o.P2_VOLUME_DOWN = [];
			o.P2_VOLUME_MUTE = [];

			codename.funkin.backend.utils.ControlsUtil.resetCustomControls();
			o.applyKeybinds();
			codename.funkin.backend.utils.ControlsUtil.loadCustomControls();
		}
		catch (e:Dynamic)
		{
			trace('[CodeName] Failed to sync main keybinds: $e');
		}
	}
}
