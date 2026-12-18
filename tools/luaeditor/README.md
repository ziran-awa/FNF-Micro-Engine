# Micro Lua 编辑器（.NET / WinForms）

给 Psych 模组的 `.lua` 谱面脚本用的独立代码编辑器。游戏在「调试菜单 → Lua 脚本编辑器」
的工具栏上有个「外部编辑器 (F9)」按钮，按下它就会把**当前脚本**交给这个程序打开；
关掉它之后游戏会自动重新读盘并载入修改。

## 编译（只需一次）

双击 `build.bat`。它会用 Windows 自带的 .NET Framework 编译器（`csc.exe`）生成
`LuaEditor.exe`，不需要装 .NET SDK、不需要联网。产出就在本目录：

```
tools/luaeditor/
  LuaEditor.cs     源文件（单文件，C# 5，兼容 .NET Framework 4.x）
  build.bat        编译脚本（ASCII + CRLF，见下）
  build.log        上一次编译的完整 csc 输出（每次运行都重写）
  LuaEditor.exe    编译产物（游戏会自己往上找这个文件）
```

**也可以完全不管它**：游戏里第一次点「外部编辑器」，如果 `LuaEditor.exe` 不存在，
游戏会自己跑一次 `build.bat quiet`，编完自动打开当前脚本；失败时把 `build.log` 的最后
几行写到状态栏。所以玩家不需要知道「要先编译」。

### build.bat 的判断条件

| 步骤 | 判断 | 不满足时 |
| --- | --- | --- |
| 找编译器 | 依次试 `%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe`、`Framework\v4.0.30319`、`Framework64\v3.5`、`Framework\v3.5` | 打印「csc.exe not found」，写 `build.log`，`pause` 后退出 1 |
| 编译 | `csc /target:winexe /platform:anycpu /optimize+ /codepage:65001 /out:LuaEditor.exe /r:System.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll LuaEditor.cs` | `ERRORLEVEL != 0` 就 `type build.log` 打印错误、`pause`、退出 |
| 验产物 | `LuaEditor.exe` 是否真的存在 | 即使 `ERRORLEVEL == 0` 也当失败 —— 报成功却启动不了是最糟的结果 |
| 模式 | 第一个参数是 `quiet` 时 | 不 `pause`（会卡住调用它的游戏进程）、不自动启动编辑器 |

`/codepage:65001` 是给源文件里的中文注释用的：`LuaEditor.cs` 是 UTF-8 无 BOM，
不告诉 csc 编码，它按 GBK 读就会在注释里报一堆「无法识别的字符」。

### 为什么这个文件必须是 ASCII + CRLF

`build.bat` 曾经是 **UTF-8 + LF**（仓库里的文件大多是这样，编辑器和 Git 都偏爱 LF），
双击后窗口一闪就没了、连 `pause` 都没跑到。原因是 cmd.exe 解析批处理时按**行**读，
遇到纯 LF 结尾的文件，多行 `if (...)` 块和行尾 `^` 续行都会解析错：

- `^` 续行在 LF 下不会把下一行接上来，`/r:System.dll ...` 变成一条独立命令 → 报错；
- `if not "%CODE%"=="0" (` 这种跨行块找不到配对的 `)` → 整个块被丢弃，脚本直接走到文件尾；
- 走到文件尾 = 没有 `pause` = 窗口关闭 = 看起来「什么都没发生」。

所以本文件刻意：**全部 ASCII（连注释都是英文）+ CRLF 换行 + 不用括号块（改用 `goto` 标签）
+ 不用 `^` 续行**。改动它的时候别用会自动转成 LF 的编辑器，`git` 里也要确认没把 CRLF 改掉：

```bash
git config core.autocrlf false            # 只在需要时
file tools/luaeditor/build.bat            # 期望：ASCII text, with CRLF line terminators
```

游戏从 exe 所在目录**逐级向上**找 `tools/luaeditor/LuaEditor.exe`（最多 7 层），
所以 `export/release/windows/bin/Funkin.exe` 和 `export/debug/windows/bin/Funkin.exe`
都能找到仓库根目录这一份。发布版把整个 `tools/luaeditor/` 拷到 exe 旁边也能用。

## 功能

| 操作 | 快捷键 |
| --- | --- |
| 保存（先写 `xxx.lua.bak` 备份） | `Ctrl+S` |
| 另存为 | 工具栏 |
| 重新载入（放弃修改） | `Ctrl+R` |
| 查找（Enter 下一个 / Shift+Enter 上一个） | `Ctrl+F` |
| 转到行 | `Ctrl+G` |
| 缩进 / 反缩进 | `Tab` / `Shift+Tab` |

- Lua 语法着色：关键字、字符串、数字、注释（含 `--[[ ]]`）、Psych API 名、引擎注入的全局变量。
- 行号槽、当前行高亮、状态栏实时显示行列 / 文件路径。
- **换行风格与 BOM 原样保留**：打开时探测，保存时还原，避免一次保存就把整个文件重写成
  另一种换行（版本管理里看着像全文件改动）。
- 回车自动继承缩进，遇到 `then` / `do` / `else` / `repeat` / `function` 结束的行多缩一级。

## 与游戏的约定

1. 命令行第一个参数 = 要打开的文件绝对路径；
2. 有修改时关闭会问一次「保存后关闭？」—— 选「否」就是丢弃，游戏侧读到的是磁盘上的旧内容；
3. 保存前写 `xxx.lua.bak`（只有一层，不叠时间戳），和游戏内编辑器保持同一套「改坏了能退一步」。
