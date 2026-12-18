# FNF: Micro Engine

基于 Friday Night Funkin'（V-Slice 架构）的中文强化版引擎，内置 Psych Engine 模组兼容层、完整中文界面、在线模组浏览器与自定义触屏按键等功能。

## 构建

1. 按 `docs/COMPILING.md` 安装 Haxe / HaxeFlixel 构建环境。
2. 初始化子模块（`assets/` 为内容资源、`art/` 为美术资源）：

   ```bash
   git submodule update --init --recursive
   ```

3. 类型检查：

   ```bash
   haxe --no-output export/release/windows/haxe/release.hxml
   ```

4. 构建（Release）：

   ```bash
   lime build windows
   ```

## 文档

- [编译指南](docs/COMPILING.md)
- [安装模组](docs/INSTALLING_MODS.md)
- [模组制作](MICROMOD_GUIDE.md)
- [Psych Lua 兼容接口](docs/PSYCH_LUA_API.md)
- [常见问题](docs/TROUBLESHOOTING.md)

## 许可

代码授权见 [LICENSE.md](LICENSE.md)；`assets/`、`art/` 子模块中的内容遵循其各自仓库的许可。
