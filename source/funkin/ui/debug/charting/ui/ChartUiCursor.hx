package funkin.ui.debug.charting.ui;

/**
 * 鼠标指针形态。Codename 的 `CodeCursor` 简化版。
 *
 * 编辑器里同一帧可能有十几个控件在判断「鼠标在我身上吗」，如果每个都自己
 * `Cursor.setMode()`，最后设的那个说了算 —— 顺序一乱，鼠标就在箭头的和手的之间闪。
 * 所以每个控件只**申报**自己希望的形态，由 `ChartUiLayer` 在帧末统一裁决。
 */
enum abstract ChartUiCursor(Int) from Int to Int
{
  var ARROW = 0;
  var CLICK = 1;
  var IBEAM = 2;
}
