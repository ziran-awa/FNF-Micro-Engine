# Tracy 性能分析

从 v0.5.1 起，Funkin' 支持了一个强大的插桩式分析器 Tracy。这个开发工具能让你看到游戏在任意时刻究竟在做什么、每个函数调用耗时多久，甚至内存是怎么分配与释放的。排查和解决性能问题时，它是最有力的工具。

## 如何使用 Tracy

1. 下载 [Tracy](https://github.com/wolfpld/tracy)
2. 带 `FEATURE_DEBUG_TRACY` 开关构建游戏。例如 `lime build windows -debug -DFEATURE_DEBUG_TRACY`
3. 启动 Tracy，点击 Connect。Tracy 会开始等待 Funkin' 启动。
4. 启动开启了 Tracy 的游戏。

![Image](https://github.com/user-attachments/assets/2a394ca7-bc21-4fe3-ae55-347768fb5b87)
