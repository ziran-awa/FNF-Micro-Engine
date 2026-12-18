# Funkin' 仓库代码风格指南

这份简短的文档说明代码应该怎么排版，以保证全仓库风格一致、更容易维护。

## 关于 IDE 与扩展

强烈推荐使用 Visual Studio Code，因为本仓库内置了多种配置，能配合 VSCode 扩展自动处理一部分格式化。

另外，VSCode 也是唯一在 Haxe 上还有像样工具的 IDE，所以就是这样。

## 空白与缩进

VSCode 的 Haxe 扩展会读取仓库里的 `hxformat.json`，据此格式化仓库的代码文件。建议开启 VSCode 的「保存时格式化」。

## 变量与函数命名

建议给变量与函数起描述性的名字，使用 lowerCamelCase。名字长一些没有惩罚，只要别过度。

## 代码注释

VSCode 的 CodeDox 扩展对 JavaDoc 风格的注释有完整支持，公共函数应当尽量写上，以便使用者清楚每个函数怎么用。

示例：
```
/**
 * Finds the largest deviation from the desired time inside this VoicesGroup.
 *
 * @param targetTime	The time to check against.
 * 						If none is provided, it checks the time of all members against the first member of this VoicesGroup.
 * @return The largest deviation from the target time found.
 */
public function checkSyncError(?targetTime:Float):Float
```

## 注释掉不用的代码

不要把不用的代码段注释掉留在文件里。这类片段请放到别处或直接删掉。旧代码可以从旧的 Git 提交里取回；留着大段被注释的代码只会让文件变长、更难阅读。

## 许可头

不要在仓库的单个文件里写代码许可头，根目录的 `LICENSE.md` 已经覆盖了全部文件。

## import

import 应放在代码文件顶部，合并成一组，按字母序排列。条件 import（使用编译开关）例外，放在列表末尾（并尽量按字母序排列）。

示例：
```
import haxe.format.JsonParser;
import openfl.Assets;
import openfl.geom.Matrix;
import openfl.geom.Matrix3D;
#if sys
import funkin.io.FileUtil;
import sys.io.File;
#end
```

## 参数写法

[可选参数](https://haxe.org/manual/types-function-optional-arguments.html)与[默认值参数](https://haxe.org/manual/types-function-default-values.html)应当互斥，**不要**混用！

例如：如果你希望参数类型是 `Null<Int>`、不传值时值为 `null`，就用 `myFunction(?input:Int)`；如果你希望参数类型是 `Int`、不传值时值为 `0`，就用 `myFunction(input:Int = 0)`。

两者同时写在 Haxe 里是合法的，但 `myFunction(?input:Int = 0)` 得到的是默认值为 0 的 `Null<Int>`——它永远不会是 null，却被标注成可空！最直接的后果就是让空安全变得更烦。
