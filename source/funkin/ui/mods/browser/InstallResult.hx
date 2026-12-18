package funkin.ui.mods.browser;

/**
 * 解包结果。`ok = false` 时 `message` 是可以直接显示给玩家的原因。
 */
typedef InstallResult =
{
  var ok:Bool;
  var folder:String;
  var fileCount:Int;
  var message:String;
}
