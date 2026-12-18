package funkin.modding.psych;

typedef PsychLuaScriptEntry =
{
  /**
   * 脚本所属的模组目录名（`mods/` 下面那一层）。
   */
  var modFolder:String;

  /**
   * 分组名（`脚本` / `舞台` / `角色` / `歌曲` / `事件` / `音符类型`），用于列表分组标题。
   */
  var group:String;

  /**
   * 相对模组根目录的路径，`scripts/foo/bar.lua` 这种。
   */
  var relative:String;

  /**
   * 绝对路径。
   */
  var path:String;

  /**
   * 文件名，列表里显示用。
   */
  var name:String;
}
