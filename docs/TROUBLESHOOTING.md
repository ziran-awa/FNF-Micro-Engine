# 常见编译问题排查

- 输出里带 `WARNING` 或 `(WDeprecated)` 的任何内容
  - 不影响编译，可以安全忽略。

- `This version of hxcpp` … `Would you like to do this now [y/n]`
  - 在控制台输入 “y” 并回车。

- 调用栈极深的奇怪宏错误：重启 Visual Studio Code
  - NOTE: 这是 Polymod 内部某处引起的，而且似乎只在程序里另有编译错误时出现。目前有悬赏。

- `Get Thread Context Failed`
  - 构建时关掉其他占用资源大的应用。

- `Type not found: T1`
  - 由 `json2object` 抛出，检查 `@:default` 的数据类型是否正确。
  - NOTE: 不支持 `flixel.util.typeLimit.OneOfTwo`。

- `Class lists not properly generated. Try cleaning out your export folder, restarting your IDE, and rebuilding your project.`
  - 这是 HTML5 特有的 bug。按提示的步骤做一遍（别忘了也重启 IDE）。

- `LINK : fatal error LNK1201: error writing to program database ''; check for insufficient disk space, invalid path, or insufficient privilege`
  - 当 `export` 文件夹里的 PDB 文件被占用或超过 4 GB 时会出现。试着删掉 `export` 文件夹后从头重新构建。

- `error: RPC failed; curl 92 HTTP/2 stream 0 was not closed cleanly: PROTOCOL_ERROR (err 1)`
  - 克隆时网络较差会出现这个错误。常见解法是在终端里执行 `git config --global http.postBuffer 4096M`。

- 仓库里缺少 `assets` 文件夹，或者 `assets` 文件夹是空的。
  - 说明仓库没克隆对！复制你的 `funkin` 文件夹路径并执行 `cd the\path\you\copied`，然后从**第 4 步**开始照编译指南重做一遍。

- 其他编译问题可能是装了坏版本的库导致的。试着删掉 `.haxelib` 文件夹，然后从**第 5 步**开始照指南重做一遍。

## Lime 相关问题
- 段错误（Segmentation fault）和/或在 `Done mapping time changes: [SongTimeChange(0ms,102bpm)]` 之后崩溃
  - 原因是用了官方版 Lime 而不是本工程的 Lime 分支。重装 Lime 即可修复。
    （NOTE: 务必通过 `hmm` 重装，例如 `hmm reinstall -f lime`，以保证拿到的是本工程的 Lime 版本。）

- `Uncaught exception - Could not find lime.ndll.` … `Advanced users may run "lime rebuild cpp" instead.`
  - 如果在 Linux 上：
    - 二进制文件的 GLibC 版本可能比你系统支持的更新。执行下面的命令即可修复。
      ```
      cd .haxelib/lime/git
      git submodule init
      git submodule sync
      git submodule update
      cd ../../..
      # Note: 这里的命令与包名可能因发行版不同而不同。
      sudo apt install libgl1-mesa-dev libglu1-mesa-dev g++ g++-multilib gcc-multilib libasound2-dev libx11-dev libxext-dev libxi-dev libxrandr-dev libxinerama-dev libpulse-dev
      lime rebuild cpp -64 -release -clean
      ```
