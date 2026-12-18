# UI 转场与弹窗：用法与约定

> 2026-11-21。涉及 `source/funkin/ui/transition/FlatWipe.hx` 和 `source/funkin/ui/flat/FlatDialog.hx`。
> 本文只讲**怎么用**和**哪里会踩坑**；「为什么这么设计」的来龙去脉见代码注释。

---

## 0. 三条必须先知道的规矩

这三条不是风格偏好，是这个代码库里反复踩出来的坑。违反任何一条，表现都是「动画卡住不动」而不是报错。

### ① 不能让动画依赖 `FlxTween.globalManager` / `FlxTimer.globalManager`

本项目的 `clear()` 出现得比一般 flixel 项目频繁得多：

| 位置 | 动作 |
| --- | --- |
| `FreeplayState.goBack()` 第一行 | 两个都清 |
| 主菜单从 Freeplay 返回 | 两个都清 |
| 多数 `startExitState()` 路径 | 常带 |

被清掉的后果不是「动画提前结束」，而是**停在中间态再也不动**：弹窗关了但什么都没发生、帘子停在半空、菜单项永久停在屏幕外。

所以凡是「必须执行到」的跨帧逻辑，挂 `FlxG.signals.preUpdate` 自己算进度。参考 `NotificationToast.update(elapsed)` 和 `FlatWipe.tick()`。

### ② 一个属性只留一个写入点

两条补间同时 tween 同一个字段，结果是抖动。用**乘法拆成多个系数**，每帧统一写一次：

```haxe
// MainMenuState.updateMenuScale()
final s = itemBaseScale * itemSelectFactor * beatPulse;
item.scale.set(s, s);
```

正在被别处 tween 的对象要跳过（`if (item == flyingItem) continue;`）。

### ③ `openSubState()` 不触发 flixel 的 `transIn/transOut`

那套转场只在 **State 切换**时跑。主菜单 → Freeplay 是开子状态，所以这条路径必须自己画转场。

补一条容易踩的：**只有继承 `FlxTransitionableState` 的 State 才有 `transIn/transOut`**。`FlxTransitionableState.create()` 里调 `transitionIn()`，而

```
PlayState / FreeplayState / ResultState / LoadingState / CharSelectSubState
  → MusicBeatSubState → FlxSubState → FlxState
```

**整条线都没有 `transitionIn()`**。后果有两个：进出这些界面的切换是硬切（没有黑场），而且 `FlxTransitionableState.skipNextTransIn = true` 这个**静态**标记不会被它们消费——会一路漏给下一个创建出来的 `MusicBeatState`，表现是「退歌回主菜单时黑场淡入被莫名跳过」。给这些界面切 State **不要**写那行。

（历史上这类漏标记散落在多处，已清：`PlayState` 三处（暂停 / gameover / 换歌前）、`FreeplayState.create()`、`MainMenuState` 进 Freeplay 那对、`PauseSubState.quitToMenu()`。**清的时候不能一律删**——如果目标是真的 `FlxTransitionableState`（例如 `FreeplayState` 退场里那条 `switchState(MainMenuState)`），那行是需要的，只是要**就地**写在 `switchState` 前面，不能提前写在定时器/`openSubState` 之前。）

目前仍然存在的两处：`StickerSubState` 切出去前设的那对（目标是 `StoryMenuState` 时正确，是 `FreeplayState` 时仍会漏）——贴纸那条链有自己的动画，暂不动。

目标类型在调用点拿不到的场合（典型：`StickerSubState` 的 `targetState(this)` 回调），不要写死 `= true`，用：

```haxe
FlatWipe.skipTransInForNextState();
```

它挂 `FlxG.signals.preStateCreate`（在 `_state.create()` **之前**派发，那时已经能拿到真正的实例），只在实例是 `FlxTransitionableState` 时才设标记 —— 判断最准，也绝不会漏给下一个界面。`transOut` 改不了（那时候已经跑过了），但它总发生在帘幕底下，不值得处理。

---

## 1. `FlatWipe`：斜切帘幕

一块倾斜 −7° 的纯色板从右往左扫过画面，前沿一条 `FlatUI.ACCENT` 色带 + 两级渐隐拖尾。
配色全部读 `FlatUI`，亮暗主题自动跟随。

### 1.1 子状态之间（`cover` + `reveal`）

```haxe
// 盖上 —— 回调里再做重活
FlatWipe.cover(0.26, () -> openSubState(new FreeplayState({...})));

// 目标界面 create() 跑完后揭开（由它自己负责）
if (FlatWipe.isHolding()) FlatWipe.reveal(0.34);
```

**关键：盖满之后才 `openSubState`。** 子界面的 `create()` 是同步的（Freeplay 要遍历全部周/曲、建背景，几百首歌时几十到上百毫秒）。掉帧必须发生在画面被遮住的时候——这是转场对流畅性最实在的贡献，比视觉效果本身更重要。

### 1.2 跨 State（`coverState`）

```haxe
// 主菜单 → 故事模式/设置/模组…
FlatWipe.coverState(0.22, () ->
{
  FlxTransitionableState.skipNextTransIn = true;  // 必须
  FlxG.switchState(() -> new StoryMenuState());
});
```

揭开**不用你管**，基类已经收口：

| 基类 | 揭开时机 | 原因 |
| --- | --- | --- |
| `MusicBeatState.update()` | 第一帧 | `create()` 是在子类 `super.create()` 里被调的，那时列表还没 add 完 |
| `MusicBeatSubState.update()` | 第一帧（可延后） | `PlayState` / `LoadingState` / `FreeplayState` 都走这条线，不经过 `MusicBeatState` |
| `FlatUIState.update()` | 第二帧 | HaxeUI 布局走 `Toolkit.callLater`，第一帧组件位置还没算出来 |

`MusicBeatSubState` 上的 `deferCurtainReveal` 是唯一的例外开关：子类把它设成 `true`，第一帧就不掀，自己找时机。只有 `FreeplayState` 用——它要等 DJ 入场音乐放完（`onDJIntroDone()`）才掀，否则会先露出空歌单、随即被入场动画推一下。它设的值是 `FlatWipe.isHolding()`，**没有帘子时不要设**（设了没人掀，只能等 8 秒兜底）。

**但这套收口依赖子类记得 `super.update()`**，编译器保证不了（`ResultState.update()` 就没调）。所以 `coverState()` 额外挂了一次 `FlxG.signals.postStateSwitch.addOnce`：那个信号在目标 State 的 `create()` **返回之后**才派发（`FlxGame.switchState()` 末尾），从它起数 2 帧（`STATE_FALLBACK_FRAMES`）还没人掀就自己掀。2 帧够覆盖 `FlatUIState` 的第二帧收口，又远早于 `HOLD_TIMEOUT`。日志里出现 `[FlatWipe] WARNING: 目标界面没有揭开…` 就是有人漏了 `super.update()`。

**`skipNextTransIn = true` 只在目标是 `FlxTransitionableState` 子类时才写**（见 §0 ③），而且**必须写**：目标是它的时候，`transIn` 的黑场会在帘幕**底下**同时淡入，帘子 0.22 秒扫走、黑场还没淡完，看到的就是「帘子后面还是黑的」。反过来，目标是子状态时**绝对不能写**——标记不会被消费，只会漏给下一个界面。

目标类型在运行时才知道的场合，按类型判断：

```haxe
// ResultState.switchToNext()
final hasTransIn:Bool = Std.isOfType(next, FlxTransitionableState);
FlatWipe.coverState(0.22, () ->
{
  if (hasTransIn) FlxTransitionableState.skipNextTransIn = true;
  FlxG.switchState(() -> next);
});
```

三条硬切链对应的判断：`LoadingState` → `PlayState`（子状态，**不写**）、`GitarooPause` 重开（子状态，**不写**）、`GitarooPause` 退出 / `ResultState` 三个菜单目标（`FlxTransitionableState`，**写**）。

### 1.2.1 进歌这条链

`LoadingState.onLoad()` 原先是无条件硬切：加载页停在亮柠檬绿上，下一帧直接变成 `PlayState` 的第一帧，那几百毫秒的同步 `create()`（建舞台、建角色、实例化整张谱面的音符）裸露在玩家眼前，表现是「点了之后画面僵一下」。

现在走 `coverState(SWITCH_COVER_DURATION = 0.2, …)`。**时长比别处短**：玩家已经在这张页上等了 1.5 秒（`MIN_TIME` + 淡入），收尾再拖 0.3 秒以上就是「又卡了一下」。帘幕在这条链上唯一的作用是把 `create()` 藏进遮住的画面。

两条没碰的：加载**过程**中不盖（进度条和 funkay 是给玩家看的，盖住是反效果）；伴奏缺失退回选歌那个分支也不盖（`FreeplayState` 是子状态，走的是 `openSubState`，没有跨 State 的揭开时机）。

### 1.2.2 退歌 / 重开 / 结算之后

这三条原来也都是硬切，都接在 `coverState` 上（时长 0.22，比别处短——玩家已经在等结果了）：

| 出口 | 之前 | 重活在哪 |
| --- | --- | --- |
| `GitarooPause` → 重开 | 硬切 | `new PlayState()` 重建舞台/角色/整张谱面音符 |
| `GitarooPause` → 退出到菜单 | 硬切 | `MainMenuState` 重建菜单列 + 开始预热歌单 |
| `ResultState` → 主菜单 / 选歌 / 故事模式 / 角色解锁 | 硬切 | 同上（`switchToNext()`，两处出口共用） |

`ResultState` 的揭开只靠兜底那 2 帧——它自己没调 `super.update()`。

**没接的**：`PauseSubState.quitToMenu()` 走的是 `StickerSubState`（贴纸动画）→ 目标界面，那段本来就有自己的动画在盖，帘幕再插一层会打架；`PlayState` 加载失败强制退回主菜单那条也不盖（那种场合先把界面给玩家看比好看重要）。

### 1.2.3 设置页（HaxeUI）这条链

`OptionsState` 继承 `FlatUIState` → HaxeUI 的 `UIState` → `FlxState`，**没有** flixel 的 `transIn/transOut`。所以：

- **出去**：所有出口统一走 `switchOutTo(next)` → `FlatWipe.leaveTo(next, 0.22)`。原来全是硬切，按「返回」的那一帧整屏设置界面直接消失、主菜单直接出现——这就是「设置界面转场很割裂」的主因。
- **个性化那个出口**原本是「先 `root.hidden = true` → 等一帧 → 切」。现在把 `root.hidden` 挪进帘幕盖满之后的回调里，否则玩家会先看到设置页整屏消失、黑一下，才轮到转场（那一下空白比转场本身更割裂）。等一帧的 `FlxTimer.wait(0)` 保留：HaxeUI 切换时会补发 MOUSE_UP，不等会「闪一下就回来」。
- **进来**：`MainMenuState.startExitState()` 里不再无条件写 `skipNextTransIn = true`，改用 `FlatWipe.skipTransInForNextState()`。`OptionsState` / `ModsMenu` 不消费那个静态标记，无条件写等于把它漏给下一个界面，「从设置回主菜单」的黑场就会时有时无。

同类页面（`ModsMenu` / `ModBrowserState` / `PersonalizationState` / `CreditsState`）的返回也一并接到了
`FlatWipe.leaveTo()`：它们都是从主菜单「出去」的页面，进来的路有帘幕、回去的路硬切，玩家会明显觉得
「只有设置页是完整的」。**新加这类页面时，返回一律用 `leaveTo`，不要裸写 `FlxG.switchState`。**

`leaveTo(next, duration = 0.26)` 做三件事：`coverState()` 盖上 → `skipTransInForNextState()`
按目标真实类型决定要不要跳黑场 → `switchState()`。它是这类出口唯一需要记的入口。

### 1.2.4 覆盖清单（改任何 State 出口前先看这张表）

| 路径 | 手段 |
| --- | --- |
| 标题 → 主菜单 | `leaveTo`（`purgeCache()` 放在盖住之后的回调里） |
| 主菜单 → 故事 / 选歌 / 设置 / 名单 / 汉化名单 / 模组 / 在线下载 / 个性化 / 角色解锁 | `startExitState()`（帘幕 + `skipTransInForNextState`） |
| 主菜单 ⇄ 选歌 | 子状态帘幕（`cover` / 等 DJ 入场结束再 `reveal`） |
| 主菜单 → 进歌 | 帘幕 → 加载页 → 帘幕 → `PlayState` |
| 设置 → 主菜单 / 个性化 / 画廊 / 校准 / 清档重启 | `switchOutTo()` → `leaveTo(next, 0.22)` |
| 设置 ⇄ 画廊 / 校准 / 移动端键位方案 | `leaveTo` |
| 模组菜单 / 在线下载 / 个性化 / 名单 / 汉化名单 / 谱面编辑器 / 舞台编辑器 → 主菜单 | `leaveTo` |
| 暂停 → 重开 / 退出到菜单 | `leaveTo`（`GitarooPause`） |
| 结算 → 主菜单 / 选歌 / 故事 / 角色解锁 | `switchToNext()`（`leaveTo` 语义，按目标类型判黑场） |

**有意不接的（不是遗漏）：**

- **角色选择 → 选歌**：它自己有 0.8s 的渐变遮罩（`fadeShader` + `transitionGradient`）+ 镜头位移，插帘幕会两层遮罩打架。
- **暂停 → 贴纸 → 目标界面**：`StickerSubState` 自带遮罩动画，同理。
- **`PlayState` 加载失败 → 主菜单**：刚弹过错误框，先把「出了什么事」给玩家看比好看重要。
- **`FreeplayState` 退场定时器**：那条链有自己的渐变与 `close()` 分支，帘幕会和它抢同一段时间。
- **启动流程（`InitState`）与 F4 调试入口**：不是玩家路径。

### 1.3 约束

- **不要给 `reveal()` 加「没有前置 cover 就自己补一次」的 fallback**。基类会无条件尝试揭开，那样每次进任意界面都会凭空画一道帘子。调用方自己守卫 `isHolding()`。
- 切 State / `close()` 之前要 `cancel()`：精灵挂在宿主上（`FlxG.state.subState ?? FlxG.state`，或 stage），宿主销毁后静态引用就指向已释放的对象。
- 漏了 `reveal()` 有 8 秒兜底（`HOLD_TIMEOUT`），但那只该当保险，不该当路径。
- **结算界面本身不要用它**：进去的时候有评级演出，再盖一层帘子会把那段演出吃掉。**离开**结算界面要用（见 §1.2.2）。

### 1.4 想调手感改这些

`FlatWipe` 文件顶部的常量：

| 常量 | 当前值 | 影响 |
| --- | --- | --- |
| `ANGLE` | `-7` | 倾斜角，越负越斜 |
| `PLATE_W_RATIO` / `PLATE_H_RATIO` | `1.1` / `1.3` | 主板相对视口的大小，必须够大到旋转后仍盖满 |
| `ACCENT_W` | `12` | 前沿强调带宽度 |
| `TRAIL_NEAR_W` / `TRAIL_FAR_W` | `30` / `86` | 两级拖尾宽度（alpha 在 `build()` 里） |
| `DEFAULT_COVER` / `DEFAULT_REVEAL` | `0.26` / `0.34` | 默认时长 |

调用侧各有自己的时长：`MainMenuState.FREEPLAY_COVER_DURATION`（0.26）、`EXIT_COVER_DURATION`（0.22）、`FreeplayState.REVEAL_DURATION`（0.34）、`LoadingState.SWITCH_COVER_DURATION`（0.2）、`ResultState.RESULT_EXIT_COVER`（0.22）、`GitarooPause.EXIT_COVER_DURATION`（0.22）。

**但所有时长最后都会被用户的「转场速度」档位缩放一次**（`FlatWipe.speedScale()`）：`Off` → 0（瞬时，帘子不出现但仍承担遮挡）、`Fast` → 0.55、`Normal` → 1.0、`Slow` → 1.6。所以调常量时说的是「标准档下的手感」，玩家仍可整体加速或关掉。

`Off` 档之所以还能「遮挡」：`startSweep()` 对 `duration <= 0.0001` 有瞬时分支，直接落位并**同步**执行回调——重活依旧发生在帘子（逻辑上）盖住的时候，只是没有任何动画帧。

---

## 2. `FlatDialog`：扁平弹窗

跟设置页（HaxeUI + `FlatUI`）同一套视觉：纯色 + 圆角 + 一条强调色，无渐变无描边。

### 三层用法

```haxe
// ① 一句话提示
openSubState(FlatDialog.info('没有可玩内容', BaseGameHandler.explainMissing()));

// ② 确认框
openSubState(new FlatDialog('删除存档？', '这个操作不可撤销。', [
  {label: '取消'},
  {label: '删除', accent: true, callback: doDelete},
]));

// ③ 带自定义内容
class SongSettingsSubState extends FlatDialog
{
  public function new(...) super('歌曲设置', songTitle, [{label: '完成', accent: true}], 520);
  override function contentHeight():Float return 100;
  override function buildContent(x:Float, y:Float, width:Float):Void { /* 用 makeText/makePlate */ }
}
```

### 约定

- **颜色只读 `FlatUI` 的 `static var`**，不写死、不用 `inline final`（后者会把值烤进代码，切亮色主题时白底白字）。
- 弹窗自带相机（`FlxG.cameras.add(popupCam, false)` 加在最后）。触摸判定**必须**传这台相机：`TouchUtil.overlaps(obj, dialogCamera())`。
- 指针坐标只认 `TouchUtil.touch`（安卓上 `FlxG.mouse` 恒在 `(0,0)`）。
- 回调是**同步**执行的（`finish()` 里音效 → `close()` → callback）。不要改成 `FlxTimer.wait`，见规矩 ①。callback 先存局部变量，`close()` 会 destroy。
- 打开后 `INPUT_DELAY`（0.16s）内不吃输入，避免「打开它的那一次点击」立刻命中空白区把窗关掉。
- `opaque()` 是 private 静态，子类要写全名 `FlatDialog.opaque(...)`。

### 什么不是弹窗

`funkin.ui.Prompt` 名字像弹窗，但它唯一的使用者 `ControlsMenu` 把它当**内嵌成员**用（`add` + `exists` 切换），因为「按任意键重新绑定」要求按键事件照常流到菜单。**不要把它改成 `SubState`。** 视觉已经对齐 `FlatUI`。

---

## 3. 主菜单的动画模型（改了会牵一发动全身）

菜单项的缩放是**每帧算出来的**，不是补间：

```
实际 scale = itemBaseScale × itemSelectFactor × beatPulse
```

- `itemBaseScale` ← `layoutMenuItems()` 按项数和屏幕高度算；
- `itemSelectFactor` ← 选中 1.06 / 未选中 1.0，指数逼近；
- `beatPulse` ← 每拍置峰值（跟随「节拍跳动」强度），指数衰减回 1.0。

想在主菜单加新的缩放效果，就乘一个新系数，**不要对 `item.scale` 建补间**。

### 透明度：主菜单一律不透明

主菜单**不用 alpha 表达任何东西**——既不用它表示「未选中」，也不用它做过场：

- 图集项本来就有 `idle` / `selected` 两套帧，再乘 0.6 只会让没选中的那几项发灰，看起来像「没加载完」；
- 文字项（`MenuListItem`）把 `useAlphaDim` 设为 `false`：alpha 恒 1.0，未选中改用 `IDLE_COLOR` 的灰蓝。
- `slideMenuColumnOut()` 只把整列移到屏幕左边界外，**不写 alpha = 0**；返回时的 `resetMenuColumnImmediate()` 也只写 1.0 并调 `select()` / `idle()`。
- 「更多」左侧那个独立图标改成靠 `positionMoreIcon()` 跟着移出屏幕，不再靠 alpha 隐藏。
- **确认演出（聚焦）也不用 alpha**：其它菜单项靠 `focusCollapse`（1 → 0）**缩到消失**，装饰（logo / 版本底板 / 水印）往左**推出屏幕**；返回时 `restoreMenuFocus()` 复位系数、还原 x、并把 `visible` 打开。

这样即使某条补间被 `globalManager.clear()` 掐断，最坏结果只是「整列偏在屏幕外 36px」，不会出现「回来了但全透明」。

---

## 4. Freeplay 的触摸滑动：停止才选中

歌单的视觉位置由浮点下标 `curSelectedFloat` 驱动，选中项下标是 `curSelectedFloat + 1`
（`grpCapsules.members[0]` 是「随机」胶囊，不是第一首歌）。

拖动/惯性**过程中**只调 `updateSongsScroll()`：它只排 `targetPos`，不写 `selected` /
`forceHighlight`、不播音效。松手或惯性停下时才调 `commitTouchSelection()`：

```
curSelected = round(curSelectedFloat)  →  音效 + 震动  →  changeSelection(0)
```

`changeSelection(0)` 负责重算分数 / 难度 / 封面，并把 `selected` 刷到新的一行
（`SongMenuItem.updateSelected()` 顺带带出高亮、缩放与光晕）。

**不要退回「每帧写 selected」**：那样每越过一行就亮一下、缩一下、响一声；而且曾经的下标
是 `i == curSelected`（少了 +1），高亮会追着一个错位的行跑。
