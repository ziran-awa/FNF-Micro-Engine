package funkin.ui.mainmenu;

/**
 * 「更多」侧边栏里的一行。
 *
 * 单独一个文件是因为 `MainMenuState` 和 `MoreSidebar` 都要用它 —— 模块级 typedef 挂在
 * `MoreSidebar.hx` 里的话，另一个文件得写 `import MoreSidebar.SidebarEntry` 才能解析到。
 */
typedef SidebarEntry = {
  /** `publicui/` 下的图标名（`mods` / `modsdown` / `themes` / `keys`…）；空字符串表示这行只写字。 */
  var icon:String;
  /** 显示的文字。 */
  var label:String;
  /** 点击 / 确认后执行。 */
  var callback:Void->Void;
}
