# Mac 编译指南与注意事项

给 Mac 编译 FNF 时还有几件额外的事要处理（做正式发布时必须处理）。
- [生成 Universal Binary](#生成-universal-binary)
- 代码签名
- 公证（Notarizing）

## 生成 Universal Binary

执行 `scripts/macos-universal.sh` 脚本，它会自动分别编译 arm64 与 x86 两个版本的发行版。脚本本身也可以当作参考实现来看。

> 原 `art/macos-universal.sh` 已随原版美术一起从 `art/` 移除（上游 Funkin.art 仓库仍有）；
> `scripts/` 下还留着一份上游版本（按 `Funkin.app` 写的，本仓库可执行文件名是 `MicroEngine`，用前要自己改路径）。
