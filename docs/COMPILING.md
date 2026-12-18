# 编译 Friday Night Funkin'

0. 准备工作
    - 从 [Haxe.org](https://haxe.org) 下载 Haxe
    - 从 [git-scm.com](https://www.git-scm.com) 下载 Git
    - **不要**用 GitHub 上的 Download ZIP 按钮下载仓库，否则很可能遇到各种报错！
    - 正确做法是打开命令行，依次执行下面的步骤…
1. 执行 `cd the\directory\you\want\the\source\code\in`，指定命令行的工作目录。
    - 例如 `cd C:\Users\YOURNAME\Documents` 会让后续操作在你「文档」文件夹里进行。
2. 执行 `git clone <本仓库地址>` 克隆基础仓库。
3. 执行 `cd funkin` 进入克隆下来的仓库目录。
4. 执行 `git submodule update --init --recursive` 下载游戏资源。
    - NOTE: 子模块中的内容遵循其各自仓库的许可，使用前请先阅读对应仓库的 LICENSE。
5. 执行 `haxelib --global install hmm`，再执行 `haxelib --global run hmm setup` 安装 hmm.json
6. 执行 `hmm install` 安装当前分支所需的全部 haxelib
8. 执行 `haxelib run lime setup` 初始化 Lime
9. 做各平台的额外配置
   - Windows：下载 [Visual Studio Build Tools](https://aka.ms/vs/17/release/vs_BuildTools.exe)
        - 安装时选择「Individual Components（单个组件）」，并确保勾选以下两项：
        - MSVC v143 VS 2022 C++ x64/x86 build tools
        - Windows 10/11 SDK
    - Mac：[`lime setup mac` 文档](https://lime.openfl.org/docs/advanced-setup/macos/)
    - Linux：[`lime setup linux` 文档](https://lime.openfl.org/docs/advanced-setup/linux/)
        - 引擎的某个依赖用到 libVLC，需要先装若干开发包才能编译。
          Ubuntu / Debian 系命令：`sudo apt install libvlc-dev libvlccore-dev libvlccore9`；其他发行版请参考 [hxvlc 的文档](https://github.com/MAJigsaw77/hxvlc?tab=readme-ov-file#dependencies)
    - HTML5：无需额外配置即可编译
10. 如果目标是原生平台，可能还需要执行 `lime rebuild <PLATFORM>` 与 `lime rebuild <PLATFORM> -debug`
11. 执行 `lime test <PLATFORM>` 构建并启动游戏（例如 `lime test windows`）

## 构建开关

有几个实用的构建开关可以加进构建命令里，改变构建的行为。完整列表见 `project.hxp`，下面说明其中一部分：

- `-debug`：以调试模式构建。会自动开启若干调试功能。
    - 包括启用游戏内调试函数、关闭编译期优化、启用资源重定向（见下文），以及启用 VSCode 调试服务器（部分机器上会拖慢游戏，但可以用断点做强大的调试）。
    - `-DGITHUB_BUILD` 只启用游戏内调试函数（例如在歌曲里按 `PgUp`/`PgDn` 做时间旅行），不开启其他调试项
- `-DFEATURE_POLYMOD_MODS` 或 `-DNO_FEATURE_POLYMOD_MODS`：强制开启或关闭模组支持。
- `-DREDIRECT_ASSETS_FOLDER` 或 `-DNO_REDIRECT_ASSETS_FOLDER`：强制开启或关闭资源重定向。
    - 该功能让游戏从工程的 `assets` 目录读取导出资源，而不是从导出后的目录读取。适合快速迭代，但如果把游戏打包成 zip 发给别人就会出错，所以发布构建里是关闭的。
- `-DFEATURE_DISCORD_RPC` 或 `-DNO_FEATURE_DISCORD_RPC`：强制开启或关闭 Discord Rich Presence 支持。
- `-DFEATURE_VIDEO_PLAYBACK` 或 `-DNO_FEATURE_VIDEO_PLAYBACK`：强制开启或关闭视频过场支持。
- `-DFEATURE_SCREENSHOTS` 或 `-DNO_FEATURE_SCREENSHOTS`：强制开启或关闭截图功能。
- `-DFEATURE_CHART_EDITOR` 或 `-DNO_FEATURE_CHART_EDITOR`：强制开启或关闭调试菜单里的谱面编辑器。
- `-DFEATURE_STAGE_EDITOR`：强制开启实验性的舞台编辑器。
- `-DFEATURE_GHOST_TAPPING`：强制开启反连打系统的实验性玩法改动。

# 疑难排查

编译过程中遇到问题，**不要**去 GitHub 提 issue。请查看[疑难排查指南](TROUBLESHOOTING.md)，那里有常见问题的解决步骤。
