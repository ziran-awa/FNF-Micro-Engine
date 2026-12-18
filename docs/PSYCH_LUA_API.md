# Psych Engine Lua 可调用函数清单（V-Slice 兼容层）

> 静态扫描日期：2026-11-13 ｜ 扫描对象：`source/funkin/modding/psych/PsychLuaApi.hx`
> 已注册全局函数：**222 个**（222 处注册）｜ 引擎回调：**47 个** ｜ 每帧全局量：**40 个**

## 注册机制（读清单前先看）

- 所有 Lua 全局函数由 `PsychLuaApi.add(name, fn)` 注册（`PsychLuaApi.hx:1272`）。
  `llua` 的回调表是全局单例，所以每个脚本各存一份 `closures`，由 `PsychLuaManager` 在执行时切换。
- 因此 **同名注册两次 = 后一次静默覆盖前一次**，不会报错。
- 当前**没有**重复注册（历史上 `addAnimationByIndices` 曾注册两次，已合并）。
- `PsychNoteSkins.hx` 里的 `animation.add('static'/'pressed'/...)` 是**贴图动画名**，不是 Lua 函数，未计入本清单。
- `PsychHScript.hx` 的 `seed.set('FlxG', ...)` 等是 **HScript** 宿主变量，Lua 脚本用不到，未计入。
- 本清单按名称归类方便检索；准确签名以「源码」列指向的行为准。参数中的 `?` 表示可选参数。

## 一、Lua 可调用的全局函数

### 属性 / 反射 / 变量（14 个）

| 函数 | 参数 | 返回 | 源码 |
| --- | --- | --- | --- |
| `callMethod` | `funcToRun:String, ?args:Array<Dynamic>` | `Dynamic` | `PsychLuaApi.hx:1678` |
| `getLuaObject` | `name:String, ?text:Bool = false` | `Dynamic` | `PsychLuaApi.hx:1952` |
| `getObjectOrder` | `tag:String, ?group:String = null` | `Int` | `PsychLuaApi.hx:2083` |
| `getProperty` | `path:String, ?allowMaps:Bool = false` | `Dynamic` | `PsychLuaApi.hx:1880` |
| `getPropertyFromClass` | `className:String, path:String, ?allowMaps:Bool = false` | `Dynamic` | `PsychLuaApi.hx:1886` |
| `getPropertyFromGroup` | `group:String, index:Int, variable:String, ?allowMaps:Bool = false` | `Dynamic` | `PsychLuaApi.hx:2869` |
| `getPropertyLuaSprite` | `tag:String, variable:String` | `Dynamic` | `PsychLuaApi.hx:1073` |
| `getVar` | `name:String` | `Dynamic` | `PsychLuaApi.hx:1947` |
| `setObjectOrder` | `tag:String, position:Int, ?group:String = null` | `Void` | `PsychLuaApi.hx:2068` |
| `setProperty` | `path:String, value:Dynamic, ?allowMaps:Bool = false, ?allowInstances:Bool = false` | `Void` | `PsychLuaApi.hx:1881` |
| `setPropertyFromClass` | `className:String, path:String, value:Dynamic, ?allowMaps:Bool = false, ?allowInstances:Bool = false` | `Void` | `PsychLuaApi.hx:1916` |
| `setPropertyFromGroup` | `group:String, index:Int, variable:String, value:Dynamic, ?allowMaps:Bool = false, ?allowInstances:Bool = false, ?allowMismatch:Bool = false` | `Void` | `PsychLuaApi.hx:2851` |
| `setPropertyLuaSprite` | `tag:String, variable:String, value:Dynamic` | `Void` | `PsychLuaApi.hx:1077` |
| `setVar` | `name:String, value:Dynamic` | `Void` | `PsychLuaApi.hx:1948` |

### 补间动画（Tween）（13 个）

| 函数 | 参数 | 返回 | 源码 |
| --- | --- | --- | --- |
| `cancelTween` | `tag:String` | `Void` | `PsychLuaApi.hx:2532` |
| `doTweenAlpha` | `tag:String, vars:String, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | `PsychLuaApi.hx:2507` |
| `doTweenAngle` | `tag:String, vars:String, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | `PsychLuaApi.hx:2518` |
| `doTweenColor` | `tag:String, vars:String, color:String, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | `PsychLuaApi.hx:2905` |
| `doTweenX` | `tag:String, vars:String, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | `PsychLuaApi.hx:2485` |
| `doTweenY` | `tag:String, vars:String, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | `PsychLuaApi.hx:2496` |
| `doTweenZoom` | `tag:String, camera:String, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | `PsychLuaApi.hx:2525` |
| `noteTweenAlpha` | `tag:String, note:Int, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | `PsychLuaApi.hx:2932` |
| `noteTweenAngle` | `tag:String, note:Int, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | `PsychLuaApi.hx:2936` |
| `noteTweenDirection` | `tag:String, note:Int, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | `PsychLuaApi.hx:972` |
| `noteTweenX` | `tag:String, note:Int, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | `PsychLuaApi.hx:2924` |
| `noteTweenY` | `tag:String, note:Int, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | `PsychLuaApi.hx:2928` |
| `startTween` | `tag:String, vars:String, values:Any = null, duration:Float, ?options:Any = null` | `Void` | `PsychLuaApi.hx:2543` |

### 计时器（2 个）

| 函数 | 参数 | 返回 | 源码 |
| --- | --- | --- | --- |
| `cancelTimer` | `tag:String` | `Void` | `PsychLuaApi.hx:2651` |
| `runTimer` | `tag:String, ?time:Float = 1, ?loops:Int = 1` | `String` | `PsychLuaApi.hx:2635` |

### 文本对象（20 个）

| 函数 | 参数 | 返回 | 源码 |
| --- | --- | --- | --- |
| `addLuaText` | `tag:String, ?inFront:Bool = false` | `Void` | `PsychLuaApi.hx:2377` |
| `getTextFont` | `tag:String` | `Dynamic` | `PsychLuaApi.hx:918` |
| `getTextSize` | `tag:String` | `Float` | `PsychLuaApi.hx:909` |
| `getTextString` | `tag:String` | `Dynamic` | `PsychLuaApi.hx:1303` |
| `getTextWidth` | `tag:String` | `Float` | `PsychLuaApi.hx:923` |
| `luaTextExists` | `tag:String` | `Bool` | `PsychLuaApi.hx:1975` |
| `makeLuaText` | `tag:String, ?text:Null<String> = '', ?width:Null<Int> = 0, ?x:Float = 0, ?y:Float = 0, ?size:Int = 16` | `Void` | `PsychLuaApi.hx:2357` |
| `removeLuaText` | `tag:String, ?destroy:Bool = true` | `Void` | `PsychLuaApi.hx:2389` |
| `setTextAlignment` | `tag:String, align:String` | `Void` | `PsychLuaApi.hx:2439` |
| `setTextAutoSize` | `tag:String, value:Bool` | `Void` | `PsychLuaApi.hx:928` |
| `setTextBorder` | `tag:String, size:Float, color:String, ?style:String = 'outline'` | `Void` | `PsychLuaApi.hx:2417` |
| `setTextColor` | `tag:String, color:String` | `Void` | `PsychLuaApi.hx:2408` |
| `setTextFont` | `tag:String, font:String` | `Void` | `PsychLuaApi.hx:2942` |
| `setTextHeight` | `tag:String, height:Float` | `Void` | `PsychLuaApi.hx:2974` |
| `setTextItalic` | `tag:String, italic:Bool` | `Void` | `PsychLuaApi.hx:2980` |
| `setTextSize` | `tag:String, size:Int` | `Void` | `PsychLuaApi.hx:2400` |
| `setTextString` | `tag:String, value:Dynamic` | `Void` | `PsychLuaApi.hx:1314` |
| `setTextWidth` | `tag:String, width:Float` | `Void` | `PsychLuaApi.hx:2454` |
| `setTextWordWrap` | `tag:String, wrap:Bool` | `Void` | `PsychLuaApi.hx:2460` |
| `updateScoreText` | `—` | `Void` | `PsychLuaApi.hx:1151` |

### 动画 / 角色动作（12 个）

| 函数 | 参数 | 返回 | 源码 |
| --- | --- | --- | --- |
| `addAnimation` | `tag:String, name:String, frames:Dynamic, ?framerate:Float = 24, ?loop:Bool = true` | `Void` | `PsychLuaApi.hx:2232` |
| `addAnimationByIndices` | `tag:String, name:String, prefix:Null<String>, indices:Dynamic, ?framerate:Float = 24, ?loop:Bool = false` | `Void` | `PsychLuaApi.hx:2248` |
| `addAnimationByIndicesLoop` | `obj:String, name:String, prefix:String, indices:String, framerate:Int = 24` | `Void` | `PsychLuaApi.hx:1052` |
| `addAnimationByPrefix` | `tag:String, name:String, prefix:String, ?framerate:Float = 24, ?loop:Bool = true` | `Void` | `PsychLuaApi.hx:2222` |
| `addOffset` | `tag:String, anim:String, x:Float, y:Float` | `Void` | `PsychLuaApi.hx:2293` |
| `characterDance` | `character:String` | `Void` | `PsychLuaApi.hx:2299` |
| `characterPlayAnim` | `character:String, name:String, ?forced:Bool = false` | `Void` | `PsychLuaApi.hx:2896` |
| `luaSpriteAddAnimationByIndices` | `tag:String, name:String, prefix:String, indices:String, framerate:Int = 24, loop:Bool = true` | `Void` | `PsychLuaApi.hx:1205` |
| `luaSpriteAddAnimationByPrefix` | `tag:String, name:String, prefix:String, ?framerate:Float = 24, ?loop:Bool = true` | `Void` | `PsychLuaApi.hx:2997` |
| `luaSpritePlayAnimation` | `tag:String, name:String, forced:Bool = false` | `Void` | `PsychLuaApi.hx:1063` |
| `objectPlayAnimation` | `tag:String, name:String, ?forced:Bool = false, ?startFrame:Int = 0` | `Void` | `PsychLuaApi.hx:2883` |
| `playAnim` | `tag:String, name:String, ?forced:Bool = false, ?reverse:Bool = false, ?startFrame:Int = 0` | `Void` | `PsychLuaApi.hx:2269` |

### 着色器（16 个）

| 函数 | 参数 | 返回 | 源码 |
| --- | --- | --- | --- |
| `getShaderBool` | `obj:String, prop:String` | `Null<Bool>` | `PsychLuaApi.hx:3831` |
| `getShaderBoolArray` | `obj:String, prop:String` | `Null<Array<Bool>>` | `PsychLuaApi.hx:3846` |
| `getShaderFloat` | `obj:String, prop:String` | `Null<Float>` | `PsychLuaApi.hx:3821` |
| `getShaderFloatArray` | `obj:String, prop:String` | `Null<Array<Float>>` | `PsychLuaApi.hx:3836` |
| `getShaderInt` | `obj:String, prop:String` | `Null<Int>` | `PsychLuaApi.hx:3826` |
| `getShaderIntArray` | `obj:String, prop:String` | `Null<Array<Int>>` | `PsychLuaApi.hx:3841` |
| `initLuaShader` | `name:String` | `Bool` | `PsychLuaApi.hx:3769` |
| `removeSpriteShader` | `obj:String` | `Bool` | `PsychLuaApi.hx:3812` |
| `setShaderBool` | `obj:String, prop:String, value:Bool` | `Bool` | `PsychLuaApi.hx:3868` |
| `setShaderBoolArray` | `obj:String, prop:String, values:Array<Bool>` | `Bool` | `PsychLuaApi.hx:3892` |
| `setShaderFloat` | `obj:String, prop:String, value:Float` | `Bool` | `PsychLuaApi.hx:3852` |
| `setShaderFloatArray` | `obj:String, prop:String, values:Array<Float>` | `Bool` | `PsychLuaApi.hx:3876` |
| `setShaderInt` | `obj:String, prop:String, value:Int` | `Bool` | `PsychLuaApi.hx:3860` |
| `setShaderIntArray` | `obj:String, prop:String, values:Array<Int>` | `Bool` | `PsychLuaApi.hx:3884` |
| `setShaderSampler2D` | `obj:String, prop:String, bitmapDataPath:String` | `Bool` | `PsychLuaApi.hx:3900` |
| `setSpriteShader` | `obj:String, shader:String` | `Bool` | `PsychLuaApi.hx:3780` |

### 相机 / 屏幕坐标（23 个）

| 函数 | 参数 | 返回 | 源码 |
| --- | --- | --- | --- |
| `addCameraFollowPoint` | `?x:Float = 0, ?y:Float = 0` | `Void` | `PsychLuaApi.hx:2677` |
| `addCameraScroll` | `?x:Float = 0, ?y:Float = 0` | `Void` | `PsychLuaApi.hx:968` |
| `cameraFade` | `camera:String, color:String, duration:Float, ?forced:Bool = false, ?isFadeIn:Bool = false` | `Void` | `PsychLuaApi.hx:2728` |
| `cameraFlash` | `camera:String, color:String, duration:Float, ?forced:Bool = false` | `Void` | `PsychLuaApi.hx:2706` |
| `cameraSetTarget` | `target:String` | `Void` | `PsychLuaApi.hx:2745` |
| `cameraShake` | `camera:String, intensity:Float, duration:Float` | `Void` | `PsychLuaApi.hx:2691` |
| `getCameraFollowX` | `—` | `Float` | `PsychLuaApi.hx:1174` |
| `getCameraFollowY` | `—` | `Float` | `PsychLuaApi.hx:1179` |
| `getCameraScrollX` | `—` | `Float` | `PsychLuaApi.hx:2679` |
| `getCameraScrollY` | `—` | `Float` | `PsychLuaApi.hx:2685` |
| `getGraphicMidpointX` | `?tag:Null<String> = 'boyfriend'` | `Float` | `PsychLuaApi.hx:3039` |
| `getGraphicMidpointY` | `?tag:Null<String> = 'boyfriend'` | `Float` | `PsychLuaApi.hx:3040` |
| `getMidpointX` | `?tag:Null<String> = 'boyfriend'` | `Float` | `PsychLuaApi.hx:3037` |
| `getMidpointY` | `?tag:Null<String> = 'boyfriend'` | `Float` | `PsychLuaApi.hx:3038` |
| `getScreenPositionX` | `?tag:Null<String> = 'boyfriend', ?camera:Null<String> = 'game'` | `Float` | `PsychLuaApi.hx:3033` |
| `getScreenPositionY` | `?tag:Null<String> = 'boyfriend', ?camera:Null<String> = 'game'` | `Float` | `PsychLuaApi.hx:3035` |
| `screenCenter` | `tag:String, ?pos:Null<String> = 'xy'` | `Void` | `PsychLuaApi.hx:2113` |
| `setActiveNotesCopyY` | `copyY:Bool, ?noteType:String = ''` | `Void` | `PsychLuaApi.hx:2832` |
| `setCameraFollowPoint` | `x:Float, y:Float` | `Void` | `PsychLuaApi.hx:2676` |
| `setCameraScroll` | `x:Float, y:Float` | `Void` | `PsychLuaApi.hx:2670` |
| `setCameraZoom` | `value:Float` | `Void` | `PsychLuaApi.hx:2668` |
| `setLuaSpriteCamera` | `tag:String, camera:String = ''` | `Void` | `PsychLuaApi.hx:1081` |
| `setObjectCamera` | `tag:String, ?camera:Null<String> = 'game'` | `Void` | `PsychLuaApi.hx:2139` |

### 音频（9 个）

| 函数 | 参数 | 返回 | 源码 |
| --- | --- | --- | --- |
| `luaSoundExists` | `tag:String` | `Bool` | `PsychLuaApi.hx:1976` |
| `pauseSound` | `tag:String` | `Void` | `PsychLuaApi.hx:3666` |
| `playMusic` | `sound:String, ?volume:Float = 1, ?loop:Bool = false` | `Void` | `PsychLuaApi.hx:3668` |
| `playSound` | `sound:String, ?volume:Float = 1, ?tag:String = null, ?loop:Bool = false` | `Void` | `PsychLuaApi.hx:3643` |
| `precacheImage` | `image:String, ?allowGPU:Bool = true` | `Void` | `PsychLuaApi.hx:2203` |
| `precacheMusic` | `name:String` | `Void` | `PsychLuaApi.hx:2803` |
| `precacheSound` | `name:String` | `Void` | `PsychLuaApi.hx:2792` |
| `resumeSound` | `tag:String` | `Void` | `PsychLuaApi.hx:3667` |
| `stopSound` | `tag:String` | `Void` | `PsychLuaApi.hx:3665` |

### 键盘 / 鼠标输入（8 个）

| 函数 | 参数 | 返回 | 源码 |
| --- | --- | --- | --- |
| `getMouseX` | `?camera:Null<String> = 'game'` | `Float` | `PsychLuaApi.hx:2778` |
| `getMouseY` | `?camera:Null<String> = 'game'` | `Float` | `PsychLuaApi.hx:2779` |
| `keyboardJustPressed` | `name:String` | `Bool` | `PsychLuaApi.hx:1345` |
| `keyboardPressed` | `name:String` | `Bool` | `PsychLuaApi.hx:1357` |
| `keyboardReleased` | `name:String` | `Bool` | `PsychLuaApi.hx:954` |
| `keyJustPressed` | `?name:Null<String> = ''` | `Bool` | `PsychLuaApi.hx:1472` |
| `keyPressed` | `?name:Null<String> = ''` | `Bool` | `PsychLuaApi.hx:1478` |
| `keyReleased` | `?name:Null<String> = ''` | `Bool` | `PsychLuaApi.hx:1482` |

### 游戏流程 / 计分 / 事件（24 个）

| 函数 | 参数 | 返回 | 源码 |
| --- | --- | --- | --- |
| `addCharacterToList` | `name:String, type:String` | `Void` | `PsychLuaApi.hx:3134` |
| `addHealth` | `value:Float` | `Void` | `PsychLuaApi.hx:2766` |
| `addScore` | `value:Int = 0` | `Void` | `PsychLuaApi.hx:2770` |
| `close` | `—` | `Bool` | `PsychLuaApi.hx:1961` |
| `closeCustomSubstate` | `—` | `Void` | `PsychLuaApi.hx:1843` |
| `endSong` | `—` | `Void` | `PsychLuaApi.hx:2790` |
| `exitSong` | `?skipTransition:Bool = false` | `Bool` | `PsychLuaApi.hx:1782` |
| `getCharacterX` | `type:String` | `Float` | `PsychLuaApi.hx:2773` |
| `getCharacterY` | `type:String` | `Float` | `PsychLuaApi.hx:2775` |
| `getHealth` | `—` | `Float` | `PsychLuaApi.hx:2764` |
| `getScore` | `—` | `Float` | `PsychLuaApi.hx:2769` |
| `getSongPosition` | `—` | `Float` | `PsychLuaApi.hx:2768` |
| `insertToCustomSubstate` | `—` | `Void` | `PsychLuaApi.hx:1222` |
| `loadSong` | `?name:String = null, ?difficultyNum:Dynamic = -1` | `Bool` | `PsychLuaApi.hx:1798` |
| `openCustomSubstate` | `name:String, ?stopMusic:Bool = false` | `Void` | `PsychLuaApi.hx:1838` |
| `restartSong` | `?skipTransition:Bool = false` | `Bool` | `PsychLuaApi.hx:1760` |
| `setCharacterX` | `type:String, value:Float` | `Void` | `PsychLuaApi.hx:2774` |
| `setCharacterY` | `type:String, value:Float` | `Void` | `PsychLuaApi.hx:2776` |
| `setHealth` | `value:Float` | `Void` | `PsychLuaApi.hx:2765` |
| `setHealthBarColors` | `left:String, right:String` | `Void` | `PsychLuaApi.hx:1170` |
| `setScore` | `value:Int = 0` | `Void` | `PsychLuaApi.hx:2771` |
| `startCountdown` | `—` | `Void` | `PsychLuaApi.hx:2791` |
| `startVideo` | `videoFile:String, ?canSkip:Bool = true, ?forMidSong:Bool = false, ?shouldLoop:Bool = false, ?playOnLoad:Bool = true` | `Void` | `PsychLuaApi.hx:3048` |
| `triggerEvent` | `name:String, ?value1:String = '', ?value2:String = ''` | `Bool` | `PsychLuaApi.hx:2785` |

### 对象 / 精灵创建与摆放（19 个）

| 函数 | 参数 | 返回 | 源码 |
| --- | --- | --- | --- |
| `addInstance` | `objectName:String, ?inFront:Bool = false` | `Void` | `PsychLuaApi.hx:1655` |
| `addLuaSprite` | `tag:String, ?inFront:Bool = false` | `Void` | `PsychLuaApi.hx:2044` |
| `createInstance` | `variableToSave:String, className:String, ?args:Array<Dynamic>` | `Bool` | `PsychLuaApi.hx:1614` |
| `loadFrames` | `variable:String, image:String, ?spriteType:String = 'auto'` | `Void` | `PsychLuaApi.hx:1587` |
| `loadGraphic` | `variable:String, image:String, ?gridX:Int = 0, ?gridY:Int = 0` | `Void` | `PsychLuaApi.hx:1543` |
| `luaSpriteExists` | `tag:String` | `Bool` | `PsychLuaApi.hx:1974` |
| `luaSpriteMakeGraphic` | `tag:String, width:Int = 256, height:Int = 256, color:String = 'FFFFFF'` | `Void` | `PsychLuaApi.hx:2992` |
| `makeAnimatedLuaSprite` | `tag:String, ?image:String = null, ?x:Float = 0, ?y:Float = 0, ?spriteType:String = 'auto'` | `Void` | `PsychLuaApi.hx:2019` |
| `makeGraphic` | `tag:String, width:Int = 256, height:Int = 256, color:String = 'FFFFFF'` | `Void` | `PsychLuaApi.hx:2032` |
| `makeLuaSprite` | `tag:String, ?image:String = null, ?x:Float = 0, ?y:Float = 0` | `Void` | `PsychLuaApi.hx:1981` |
| `removeLuaSprite` | `tag:String, ?destroy:Bool = true, ?group:Null<String> = null` | `Void` | `PsychLuaApi.hx:2059` |
| `scaleLuaSprite` | `tag:String, x:Float, y:Float` | `Void` | `PsychLuaApi.hx:3004` |
| `scaleObject` | `tag:String, x:Float, y:Float, ?updateHitbox:Bool = true` | `Void` | `PsychLuaApi.hx:2089` |
| `setBlendMode` | `tag:String, ?blend:Null<String> = ''` | `Void` | `PsychLuaApi.hx:2187` |
| `setGraphicSize` | `tag:String, x:Float, y:Float = 0, ?updateHitbox:Bool = true` | `Void` | `PsychLuaApi.hx:2098` |
| `setLuaSpriteScrollFactor` | `tag:String, scrollX:Float, scrollY:Float` | `Void` | `PsychLuaApi.hx:2987` |
| `setScrollFactor` | `tag:String, scrollX:Float, scrollY:Float` | `Void` | `PsychLuaApi.hx:2131` |
| `updateHitbox` | `tag:String` | `Void` | `PsychLuaApi.hx:2107` |
| `updateHitboxFromGroup` | `group:String, index:Int` | `Void` | `PsychLuaApi.hx:1200` |

### 工具 / 随机 / 颜色 / 杂项（16 个）

| 函数 | 参数 | 返回 | 源码 |
| --- | --- | --- | --- |
| `addHaxeLibrary` | `libName:String, ?libPackage:Null<String> = ''` | `Void` | `PsychLuaApi.hx:3122` |
| `checkFileExists` | `filename:String, ?absolute:Bool = false` | `Bool` | `PsychLuaApi.hx:1282` |
| `debugPrint` | `?text:Dynamic = '', ?color:Null<String> = 'WHITE'` | `Void` | `PsychLuaApi.hx:1967` |
| `FlxColor` | `color:String` | `Int` | `PsychLuaApi.hx:2814` |
| `getColorFromHex` | `color:String` | `Int` | `PsychLuaApi.hx:2817` |
| `getColorFromName` | `color:String` | `Int` | `PsychLuaApi.hx:2815` |
| `getColorFromString` | `color:String` | `Int` | `PsychLuaApi.hx:2816` |
| `getModSetting` | `saveTag:String, ?modName:String = null` | `Dynamic` | `PsychLuaApi.hx:1491` |
| `getRandomBool` | `chance:Float = 50` | `Bool` | `PsychLuaApi.hx:3027` |
| `getRandomFloat` | `min:Float, ?max:Null<Float> = null, ?exclude:Null<String> = ''` | `Float` | `PsychLuaApi.hx:3022` |
| `getRandomInt` | `min:Int, ?max:Null<Int> = null, ?exclude:Null<String> = ''` | `Int` | `PsychLuaApi.hx:3017` |
| `runHaxeCode` | `code:String, ?varsToBring:Dynamic = null, ?funcToRun:Null<String> = null, ?funcArgs:Null<Array<Dynamic>> = null` | `Dynamic` | `PsychLuaApi.hx:3106` |
| `setModSetting` | `saveTag:String, value:Dynamic, ?modName:String = null` | `Void` | `PsychLuaApi.hx:1522` |
| `showNotification` | `title:String, ?text:String = '', ?kind:String = 'info', ?duration:Float = 5` | `Void` | `PsychLuaApi.hx:1850` |
| `showPopUp` | `name:String, ?description:String = '', ?icon:String = '', ?song:String = ''` | `Void` | `PsychLuaApi.hx:1855` |
| `stringStartsWith` | `str:String, start:String` | `Bool` | `PsychLuaApi.hx:1340` |

### 其它（46 个）

| 函数 | 参数 | 返回 | 源码 |
| --- | --- | --- | --- |
| `addHits` | `value:Int = 0` | `Void` | `PsychLuaApi.hx:1145` |
| `addMisses` | `value:Int = 0` | `Void` | `PsychLuaApi.hx:1144` |
| `addTranslationPhrase` | `key:Null<String>, ?phrase:Null<String> = null` | `Void` | `PsychLuaApi.hx:1251` |
| `callOnHScript` | `funcName:String, ?args:Array<Dynamic> = null, ?ignoreStops:Bool = false, ?ignoreSelf:Bool = true, ?excludeScripts:Array<String> = null, ?excludeValues:Array<Dynamic> = null` | `Dynamic` | `PsychLuaApi.hx:785` |
| `callOnLuas` | `funcName:String, ?args:Array<Dynamic> = null, ?ignoreStops:Bool = false, ?ignoreSelf:Bool = true, ?excludeScripts:Array<String> = null, ?excludeValues:Array<Dynamic> = null` | `Dynamic` | `PsychLuaApi.hx:775` |
| `callOnScripts` | `funcName:String, ?args:Array<Dynamic> = null, ?ignoreStops:Bool = false, ?ignoreSelf:Bool = true, ?excludeScripts:Array<String> = null, ?excludeValues:Array<Dynamic> = null` | `Dynamic` | `PsychLuaApi.hx:780` |
| `callScript` | `luaFile:String, funcName:String, ?args:Array<Dynamic> = null` | `Dynamic` | `PsychLuaApi.hx:792` |
| `eraseSaveData` | `name:String` | `Void` | `PsychLuaApi.hx:1038` |
| `flushSaveData` | `name:String` | `Void` | `PsychLuaApi.hx:1016` |
| `getDataFromSave` | `name:String, field:String, ?defaultValue:Dynamic = null` | `Dynamic` | `PsychLuaApi.hx:1026` |
| `getFileTranslation` | `key:Null<String>` | `String` | `PsychLuaApi.hx:1257` |
| `getPixelColor` | `obj:String, x:Int, y:Int` | `Int` | `PsychLuaApi.hx:1184` |
| `getRunningScripts` | `—` | `Dynamic` | `PsychLuaApi.hx:731` |
| `getSoundPitch` | `?tag:Null<String> = ''` | `Float` | `PsychLuaApi.hx:868` |
| `getSoundTime` | `?tag:Null<String> = ''` | `Float` | `PsychLuaApi.hx:850` |
| `getSoundVolume` | `?tag:Null<String> = ''` | `Float` | `PsychLuaApi.hx:832` |
| `getTranslationPhrase` | `key:Null<String>, ?defaultPhrase:Null<String> = null, ?values:Null<Array<Dynamic>> = null` | `String` | `PsychLuaApi.hx:1234` |
| `initSaveData` | `name:String, ?folder:Null<String> = 'psychenginemods'` | `Void` | `PsychLuaApi.hx:1002` |
| `instanceArg` | `instanceName:String, ?className:Null<String> = null` | `Dynamic` | `PsychLuaApi.hx:1216` |
| `isRunning` | `scriptFile:String` | `Bool` | `PsychLuaApi.hx:741` |
| `mouseClicked` | `?button:Null<String> = 'left'` | `Bool` | `PsychLuaApi.hx:951` |
| `mousePressed` | `?button:Null<String> = 'left'` | `Bool` | `PsychLuaApi.hx:952` |
| `mouseReleased` | `?button:Null<String> = 'left'` | `Bool` | `PsychLuaApi.hx:953` |
| `musicFadeIn` | `duration:Float, fromValue:Float = 0, toValue:Float = 1` | `Void` | `PsychLuaApi.hx:1091` |
| `musicFadeOut` | `duration:Float, toValue:Float = 0` | `Void` | `PsychLuaApi.hx:1098` |
| `objectsOverlap` | `obj1:String, obj2:String` | `Bool` | `PsychLuaApi.hx:985` |
| `runHaxeFunction` | `funcToRun:String, ?funcArgs:Null<Array<Dynamic>> = null` | `Dynamic` | `PsychLuaApi.hx:3116` |
| `setDataFromSave` | `name:String, field:String, value:Dynamic` | `Void` | `PsychLuaApi.hx:1032` |
| `setHits` | `value:Int = 0` | `Void` | `PsychLuaApi.hx:1147` |
| `setMisses` | `value:Int = 0` | `Void` | `PsychLuaApi.hx:1146` |
| `setOnHScript` | `varName:String, arg:Dynamic, ?ignoreSelf:Bool = false, ?exclusions:Array<String> = null` | `Void` | `PsychLuaApi.hx:824` |
| `setOnLuas` | `varName:String, arg:Dynamic, ?ignoreSelf:Bool = false, ?exclusions:Array<String> = null` | `Void` | `PsychLuaApi.hx:814` |
| `setOnScripts` | `varName:String, arg:Dynamic, ?ignoreSelf:Bool = false, ?exclusions:Array<String> = null` | `Void` | `PsychLuaApi.hx:819` |
| `setRatingFC` | `value:String` | `Void` | `PsychLuaApi.hx:1150` |
| `setRatingName` | `value:String` | `Void` | `PsychLuaApi.hx:1149` |
| `setRatingPercent` | `value:Float` | `Void` | `PsychLuaApi.hx:1148` |
| `setSoundPitch` | `tag:Null<String>, value:Float, ?doPause:Bool = false` | `Void` | `PsychLuaApi.hx:882` |
| `setSoundTime` | `tag:Null<String>, value:Float` | `Void` | `PsychLuaApi.hx:857` |
| `setSoundVolume` | `tag:Null<String>, value:Float` | `Void` | `PsychLuaApi.hx:839` |
| `setTimeBarColors` | `left:String, right:String` | `Void` | `PsychLuaApi.hx:1171` |
| `soundFadeCancel` | `?tag:Null<String> = ''` | `Void` | `PsychLuaApi.hx:895` |
| `soundFadeIn` | `tag:Null<String>, duration:Float, fromValue:Float = 0, toValue:Float = 1` | `Void` | `PsychLuaApi.hx:1122` |
| `soundFadeOut` | `tag:Null<String>, duration:Float, toValue:Float = 0` | `Void` | `PsychLuaApi.hx:1128` |
| `stringEndsWith` | `str:String, end:String` | `Bool` | `PsychLuaApi.hx:1107` |
| `stringSplit` | `str:String, split:String` | `Dynamic` | `PsychLuaApi.hx:1111` |
| `stringTrim` | `str:String` | `String` | `PsychLuaApi.hx:1116` |

## 二、Lua 侧可实现、由引擎派发的回调

这些是**反方向**的：Lua 脚本定义 `function onXxx(...)`，引擎在对应时机调用。
来源：`PsychLuaManager.hx` 中出现/派发的 `47` 个 `onXxx` 名字；
是否逐帧派发、参数与返回值（`Function_Stop` 拦截）以源码为准。

| 回调 | 回调 | 回调 | 回调 |
| --- | --- | --- | --- |
| `onBeatHit` | `onBotPlayMode` | `onCountdownStarted` | `onCountdownTick` |
| `onCreate` | `onCreatePost` | `onCustomSubstateCreate` | `onCustomSubstateDestroy` |
| `onCustomSubstateUpdate` | `onDestroy` | `onDestroyPost` | `onEndSong` |
| `onEvent` | `onGameOver` | `onGameOverConfirm` | `onGameOverStart` |
| `onGhostTap` | `onKeyPress` | `onKeyPressed` | `onKeyRelease` |
| `onKeyReleased` | `onMoveCamera` | `onNextDialogue` | `onPause` |
| `onPlayerHit` | `onPlayerMiss` | `onRecalculateRating` | `onResume` |
| `onSectionHit` | `onSkipDialogue` | `onSongEnd` | `onSongStart` |
| `onSoundFinished` | `onSpawnNote` | `onSpawnNotePost` | `onStartCountdown` |
| `onStartSong` | `onStateCreate` | `onStateCreatePost` | `onStateDestroy` |
| `onStateDestroyPost` | `onStepHit` | `onTimerCompleted` | `onTweenCompleted` |
| `onUpdate` | `onUpdatePost` | `onUpdateScore` | — |

## 三、引擎推送的 Lua 全局变量（值，不是函数）

`PsychLuaManager.publishGlobals()` 每帧全量推送 40 个（另加 16 个 `defaultPlayerStrumX0..3` / `defaultOpponentStrumY0..3` 系列）：

`altAnim`、`botPlay`、`boyfriendName`、`bpm`、`combo`、`crochet`  
`curBeat`、`curBpm`、`curDecBeat`、`curDecStep`、`curMeasure`、`curStep`  
`deaths`、`difficulty`、`difficultyName`、`downscroll`、`gfSection`、`health`  
`healthGainMult`、`healthLossMult`、`hits`、`inGameOver`、`isStoryMode`、`misses`  
`mustHitSection`、`playbackRate`、`practice`、`rating`、`ratingFC`、`ratingName`  
`score`、`screenHeight`、`screenWidth`、`scrollSpeed`、`songLength`、`songName`  
`startedCountdown`、`stepCrochet`、`totalNotesHit`、`totalPlayed`  

另有脚本构造时注入的常量：`Function_Continue`、`Function_Stop`、`Function_StopAll`、`Function_StopHScript`、`Function_StopLua`，以及 `seenCutscene`（一次性快照，**不**每帧覆盖）。

## 四、核对 / 重新生成

- 差集审计：`python _audit_psych_api.py`（mod 脚本实际调用 vs 已注册名）。
- 重新提取：`python _extract_lua_api.py`（打印 JSON：函数签名 / 回调 / 全局量）。
- 重建本清单与提示词：`python _gen_lua_docs.py`（只写 `docs/` 下这两个 md，源码只读）。
- 原版语义对照（**只读**）：`source-p/psychlua/FunkinLua.hx`、`source-p/psychlua/LuaUtils.hx`。
- mod 脚本位置：`export/release/windows/bin/mods/<mod>/`；实机日志 `psychlua.log` 在 exe 同目录。
