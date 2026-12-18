# Psych Lua API / Freeplay / 虚拟按键 对齐报告

> 日期：2026-11-13 ｜ 对照基准：`source-p/psychlua`（Psych 0.6.3）、`source-nf/mobile/objects`
> 验证：Windows / Android 两条 `haxe ... --no-output` 均 `EXIT=0`、无 ERROR。

## 一、量化结果（静态审计）

| 指标 | 改动前 | 改动后 |
| --- | --- | --- |
| Lua 可调用全局函数 | 157 | **219** |
| 与原版签名完全一致 | 76 | **117** |
| 原版有、兼容层缺 | 87 | **25** |
| 同名重复注册 | 1（`addAnimationByIndices`） | **0** |

审计脚本：`_audit_api_diff.py`（输出 `_api_diff_report.txt` / `_api_diff.json`），
清单与交接提示词由 `_gen_lua_docs.py` 重建。

## 二、修正的语义偏差（按 source-p 逐条核对）

| API | 问题 | 修法 |
| --- | --- | --- |
| `getProperty` 系列 | 原版有 `allowMaps` / `allowInstances`，兼容层签名没有，mod 传 true 被吞 | 补齐 6 个函数的可选参数，并把 `allowMaps` 真正透传到 `readPath` / `writePath`（Map.get/set 分支） |
| `getRandomInt/Float` | 原版 `max` 可省、`exclude` 是逗号分隔排除值 | 补默认值与 `parseExcludedInts/Floats` |
| `addHaxeLibrary` | 第二参原版是**包名**（`flixel.FlxSprite`），兼容层当别名且只 resolve 裸类名，永远失败 | 改为拼包解析，短名注册 |
| `runHaxeCode` | 原版 4 参（`code, varsToBring, funcToRun, funcArgs`），兼容层只认 1 个 | 扩展 `PsychHScript.run()`：`varsToBring` 注入解释器变量，`funcToRun/funcArgs` 调片段内函数；补 `runHaxeFunction` |
| `getMidpointX/Y` 等 6 个 | 原版收变量名（支持点路径），`getScreenPosition*` 还收相机名；兼容层写死默认 `boyfriend` 且不拆路径 | 支持点路径解析 + 相机换算 |
| `objectPlayAnimation` | 丢掉 `startFrame` | `playAnimationOn()` 透传给 `animation.play` 第 4 参 |
| `cameraFlash` | 丢掉 `forced`，连续闪光被 flixel 吞掉 | 透传第 4 参 |
| `makeLuaText` | `text` / `width` 必填（原版可选） | 改可选并判空 |
| `setTextWidth` | `Int`（原版 `Float`） | 改 `Float` |
| `removeLuaSprite` | 缺第三参 `group` | 补参数（V-Slice 单舞台层，不分流） |
| `keyJustPressed/Pressed/Released` | 缺默认空串 | 补默认值 |
| `debugPrint` | `text` 缺默认值 | 补 |

**另修一个静默 bug**：`addAnimationByIndices` 在 `registerAnimation()` 和 `registerCompat()` 各注册一次。
`add()` 同名后注册覆盖先注册，导致支持 `Null` 前缀 / `Dynamic` 索引表 / `createInstance` 对象 /
自动 play 的完整版被弱实现盖掉。已删除重复注册。

## 三、补齐的 62 个 API

- **脚本通信（9）**：`getRunningScripts` `isRunning` `callScript` `callOnLuas/Scripts/HScript`
  `setOnLuas/Scripts/HScript`（`callAcross` 逐个 `PsychLuaScript.call()`，异常不穿 Lua C 边界）
- **音效（7+2）**：`get/setSoundVolume/Time/Pitch`、`soundFadeCancel`、`soundFadeIn/Out`
  （空 tag 指向 `FlxG.sound.music`，其余走 `objects.sounds`）
- **文本（4）**：`getTextSize/Font/Width`、`setTextAutoSize`
- **输入（4）**：`mouseClicked/Pressed/Released`（含中/右键）、`keyboardReleased`
- **存档（5）**：`initSaveData` `flushSaveData` `get/setDataFromSave` `eraseSaveData`
  （`FlxSave`，放在类级 `psychSaves`，不塞进每帧推给 Lua 的共享变量表）
- **计分 / 血量条（10）**：`add/setMisses/Hits`、`setRatingPercent/Name/FC`、`updateScoreText`、
  `setHealthBarColors/setTimeBarColors`、相机跟随点、取像素
- **字符串（3）**：`stringEndsWith/Split/Trim`
- **deprecated 别名（7）**：`addAnimationByIndicesLoop`、`luaSpritePlayAnimation`、
  `get/setPropertyLuaSprite`、`setLuaSpriteCamera`、`musicFadeIn/Out`、`luaSpriteAddAnimationByIndices`
- **其它**：`runHaxeFunction`、`addCameraScroll`、`noteTweenDirection`、`objectsOverlap`、
  `updateHitboxFromGroup`、`instanceArg`、`insertToCustomSubstate`、`getCameraFollowX/Y`

> 计分与评级保存在共享变量表，保证脚本读写一致；**引擎 HUD 不联动**（V-Slice 有自己的计分器，
> 没有 Psych 的可写 `songMisses` / `ratingPercent` 字段）。这是有意为之，不是漏实现。

### 剩余 25 个缺失的原因

| 类别 | 数量 | 原因 |
| --- | --- | --- |
| FlxAnimate 系列 | 4 | 本工程没有 `flxanimate` 库与 `FlxAnimateSprite` |
| 动态脚本加载 | 4 | `add/removeLuaScript`、`add/removeHScript` 需要多实例加载器；本层由 `PsychLuaManager` 统一加载 |
| 文件系统 | 4 | `saveFile/deleteFile/directoryFileList/getTextFromFile` 涉及 Android 包内资源与沙箱路径 |
| gamepad | 6 | 桌面手柄体系，本工程未接 |
| 反射 / 分组 | 5 | `addToGroup/removeFromGroup/callMethodFromClass/loadMultipleFrames` 缺对应 group 抽象 |
| `startDialogue` | 1 | 无对话系统 |

这些做成 no-op 会让 mod 以为生效却什么都没发生，因此**不注册**，比静默 stub 更诚实。

## 四、Freeplay 跟手

`FreeplayState.handleDirectionalInput()` 原本：首次按下响应后，按住方向键的接下来 **0.9 秒完全无响应**
（`spamTimer > 0` 且 `< 0.9` 时既没进连发也不触发首按），之后才以 0.07s 连发。

改为：
- 首按当帧用 `controls.UI_UP_P` / `UI_DOWN_P` 立即响应，不再依赖 `spamTimer <= 0` 的边界；
- 按住 **0.25s** 进入连发（`SELECT_REPEAT_DELAY`），间隔 **0.055s**（`SELECT_REPEAT_INTERVAL`）；
- 连发用 `while (spamTimer >= interval) spamTimer -= interval`，保留余量，帧率无关；
- 切入连发时扣掉 delay，避免刚切换那一帧一次翻 4 格；
- 列表视觉跟随 `SELECT_SCROLL_RATE` 14 → 22（约 0.1s 到位）。

## 五、虚拟按键（仿 source-nf `mobile/objects/MobileControls.hx` + `mobile/flixel/FlxHitbox.hx`）

- `FunkinHintAlphaStyle.INSTANT_TILL_PRESS`：source-nf 的 `createHint()` 是 `onDown/onUp` 直接改 alpha，
  不跑补间。`initTween()` 支持 0 时长（直接赋值，不建 tween），Hitbox 四块改用它，多指连打更跟手。
- Hitbox 主图改为 source-nf 的白色 3px 描边矩形 + 淡填充，再用 `hint.color` 乘上方向色
  （乘色只能变暗，白色底是必须的）。
- `FunkinHitboxCurrent`（等价 `CurrentManager`）+ `FunkinHitbox.current`：按方向取 hint，
  调用方不必关心当前 scheme。
- `FunkinHitbox.updateButtonsColors()`（等价 `MobileControls.updateButtonsColors()`），
  默认色板取 source-nf `FlxHitbox.getColor()` 的 4K 回退值。

多点触控与滑入触发沿用现有 `FunkinButton`：它已按 `touchPointID` 追踪、
`updateStatus()` 里 `status == NORMAL && newInput.pressed` 会响应手指滑入，与 source-nf 的
`multiTouch` / `allowSwiping` 语义一致，未重复实现。

## 六、改动文件

| 文件 | 内容 |
| --- | --- |
| `source/funkin/modding/psych/PsychLuaApi.hx` | 语义修正 + `registerParity()` 补齐 + 删除重复注册 |
| `source/funkin/modding/psych/PsychHScript.hx` | `run()` 支持 `varsToBring` / `funcToRun` / `funcArgs` |
| `source/funkin/ui/freeplay/FreeplayState.hx` | 方向键死区与滚动速率 |
| `source/funkin/mobile/ui/FunkinHitbox.hx` | 即时反馈 / 描边矩形 / `current` / `updateButtonsColors` |
| `docs/PSYCH_LUA_API.md`、`docs/PSYCH_LUA_HANDOFF_PROMPT.md` | 按 219 个函数重生成 |
| `_audit_api_diff.py`、`_apply_api_parity.py`、`_add_api_parity.py`、`_add_api_parity2.py`、`_apply_mobile_parity.py` | 可复现审计 / 改动脚本 |

> 完整 Windows / Android 构建按约定由用户手动执行；本次只做静态类型检查，未启动游戏。
