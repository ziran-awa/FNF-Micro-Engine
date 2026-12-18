# 代码风格指南

代码风格通过 Visual Studio Code 扩展强制执行。

## .hx
格式化由 `nadako.vshaxe` 扩展负责，其中包含 Haxe Formatter。
Haxe Formatter 会自动处理缩进风格、换行等问题，可在 `hxformat.json` 里配置。

代码质量由 `vshaxe.haxe-checkstyle` 扩展负责，其中包含 Haxe Checkstyle。

### Haxe Checkstyle 备注
* 各条检查可以调高等级，在 Problems 窗口里以不同严重度显示。
  * 把严重度设为 `IGNORE` 即可关闭某项检查。
* `IndentationCharacter` 检查用哪个字符缩进，`Indentation` 检查缩进有多深。
* `CommentedOutCode` 检查存在的原因：旧代码应该从 Git 历史里取回。
* TODO 事项：逐条开启并修复，以提升整体代码质量。
  - 重新配置 `MethodLength`
  - 重新配置 `CyclomaticComplexity`
  - 重新开启 `MagicNumber`
  - 重新配置 `NestedControlFlow`
  - 重新配置 `NestedIfDepth`
  - 为 `Trace` 想个办法
  - 修好 bug 并开启 `DocCommentStyle`

## .json
格式化由 `esbenp.prettier-vscode` 扩展负责，其中包含 Prettier。
Prettier 会自动处理 JSON 文件的格式化，可在 `.prettierrc.js` 里配置。

### Prettier 备注
* Prettier 会自动把放得下的表达式压成一行，但手动写成多行的会保持多行。
  * 也就是说：很长的单行对象会被展开，很短的多行对象不会被自动收拢。
  * 想让 Prettier 收拢短的多行对象，可以用正则替换手动删掉第一个换行。
