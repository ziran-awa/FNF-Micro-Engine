package hscript;

/**
 * Codename Engine's hscript fork 自带的「自定义反射对象」标记接口。
 *
 * 本项目的 hscript 用的是 haxelib 版（2.7.0），没有这个模块；但 CNE 的
 * `codename.funkin.backend.scripting.MultiThreadedScript` 会 `implements` 它，用来把
 * `hget`/`hset` 暴露给脚本。这里补一个同形的接口，保证编译期类型对得上即可 ——
 * 运行时的脚本反射仍然走 haxelib hscript 自己的路径。
 */
interface IHScriptCustomBehaviour
{
  public function hget(name:String):Dynamic;
  public function hset(name:String, value:Dynamic):Dynamic;
}
