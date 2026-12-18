# Psych Engine Lua API 参考表

> 自动提取自 `source/funkin/modding/psych/PsychLuaApi.hx` 的全部 `add(name, function...)` 注册。共 **287** 个 API。

> 「原版对照」以 `_api_diff.json` 的 Psych 0.6.3 名单为准；**兼容层独有**表示原版没有、本工程自行扩展。

> 生成命令：`python _gen_lua_api_table.py`（改完 API 后重跑即可刷新本表）。

## 分类一览

| 分类 | 数量 |
| --- | ---: |
| 精灵 / Sprite 创建与操作 | 24 |
| 歌曲 / Song & 分数 | 22 |
| 文本 / Text | 20 |
| 声音 / Sound & Music | 17 |
| 输入 / Input | 17 |
| Shader | 16 |
| 视频 / Video | 16 |
| 设置 / 成就 / 翻译 / 通知 | 16 |
| 脚本 / Script 调度 | 15 |
| 相机 / Camera | 14 |
| Tween / 缓动 | 13 |
| 动画 / Animation | 12 |
| 坐标 / 几何 | 10 |
| 存档 / Save | 10 |
| 组 / Group 与反射 | 10 |
| 3D 场景 | 9 |
| 字符串 / String & 颜色 | 9 |
| 属性 / 变量 / 调试 | 8 |
| 加载 / 预加载 | 7 |
| 角色 / Character | 7 |
| Haxe 互操作 | 5 |
| Substate / 对话 | 4 |
| 随机 / Random | 3 |
| Timer / 计时器 | 2 |
| 音符 / Note | 1 |
| **合计** | **287** |

## 精灵 / Sprite 创建与操作（24）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `addLuaSprite` | `tag:String, ?inFront:Bool = false` | `Void` | 原版同名 | 2697 |
| `getObjectOrder` | `tag:String, ?group:String = null` | `Int` | 原版同名 | 2736 |
| `getPropertyLuaSprite` | `tag:String, variable:String` | `Dynamic` | 原版同名 | 1209 |
| `luaSpriteAddAnimationByIndices` | `tag:String, name:String, prefix:String, indices:String, framerate:Int = 24, loop:Bool = true` | `Void` | 原版同名 | 1341 |
| `luaSpriteAddAnimationByPrefix` | `tag:String, name:String, prefix:String, ?framerate:Float = 24, ?loop:Bool = true` | `Void` | 原版同名 | 3712 |
| `luaSpriteExists` | `tag:String` | `Bool` | 原版同名 | 2618 |
| `luaSpriteMakeGraphic` | `tag:String, width:Int = 256, height:Int = 256, color:String = 'FFFFFF'` | `Void` | 原版同名 | 3707 |
| `makeAnimatedLuaSprite` | `tag:String, ?image:String = null, ?x:Float = 0, ?y:Float = 0, ?spriteType:String = 'auto'` | `Void` | 原版同名 | 2672 |
| `makeFlxAnimateSprite` | `?x:Float = 0, ?y:Float = 0, ?tag:String = ''` | `Dynamic` | 原版同名 | 1697 |
| `makeGraphic` | `tag:String, width:Int = 256, height:Int = 256, color:String = 'FFFFFF'` | `Void` | 原版同名 | 2685 |
| `makeLuaSprite` | `tag:String, ?image:String = null, ?x:Float = 0, ?y:Float = 0` | `Void` | 原版同名 | 2634 |
| `removeLuaSprite` | `tag:String, ?destroy:Bool = true, ?group:Null<String> = null` | `Void` | 原版同名 | 2712 |
| `scaleLuaSprite` | `tag:String, x:Float, y:Float` | `Void` | 原版同名 | 3719 |
| `scaleObject` | `tag:String, x:Float, y:Float, ?updateHitbox:Bool = true` | `Void` | 原版同名 | 2742 |
| `screenCenter` | `tag:String, ?pos:Null<String> = 'xy'` | `Void` | 原版同名 | 2766 |
| `setBlendMode` | `tag:String, ?blend:Null<String> = ''` | `Void` | 原版同名 | 2840 |
| `setGraphicSize` | `tag:String, x:Float, y:Float = 0, ?updateHitbox:Bool = true` | `Void` | 原版同名 | 2751 |
| `setLuaSpriteCamera` | `tag:String, camera:String = ''` | `Void` | 原版同名 | 1217 |
| `setLuaSpriteScrollFactor` | `tag:String, scrollX:Float, scrollY:Float` | `Void` | 原版同名 | 3702 |
| `setObjectOrder` | `tag:String, position:Int, ?group:String = null` | `Void` | 原版同名 | 2721 |
| `setPropertyLuaSprite` | `tag:String, variable:String, value:Dynamic` | `Void` | 原版同名 | 1213 |
| `setScrollFactor` | `tag:String, scrollX:Float, scrollY:Float` | `Void` | 原版同名 | 2784 |
| `updateHitbox` | `tag:String` | `Void` | 原版同名 | 2760 |
| `updateHitboxFromGroup` | `group:String, index:Int` | `Void` | 原版同名 | 1336 |

## 歌曲 / Song & 分数（22）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `addHealth` | `value:Float` | `Void` | 原版同名 | 3459 |
| `addHits` | `value:Int = 0` | `Void` | 原版同名 | 1281 |
| `addMisses` | `value:Int = 0` | `Void` | 原版同名 | 1280 |
| `addScore` | `value:Int = 0` | `Void` | 原版同名 | 3463 |
| `endSong` | `—` | `Void` | 原版同名 | 3483 |
| `exitSong` | `?skipTransition:Bool = false` | `Bool` | 原版同名 | 2416 |
| `getHealth` | `—` | `Float` | 原版同名 | 3457 |
| `getScore` | `—` | `Float` | 兼容层独有 | 3462 |
| `getSongPosition` | `—` | `Float` | 原版同名 | 3461 |
| `loadSong` | `?name:String = null, ?difficultyNum:Dynamic = -1` | `Bool` | 原版同名 | 2432 |
| `restartSong` | `?skipTransition:Bool = false` | `Bool` | 原版同名 | 2394 |
| `setHealth` | `value:Float` | `Void` | 原版同名 | 3458 |
| `setHealthBarColors` | `left:String, right:String` | `Void` | 原版同名 | 1306 |
| `setHits` | `value:Int = 0` | `Void` | 原版同名 | 1283 |
| `setMisses` | `value:Int = 0` | `Void` | 原版同名 | 1282 |
| `setRatingFC` | `value:String` | `Void` | 原版同名 | 1286 |
| `setRatingName` | `value:String` | `Void` | 原版同名 | 1285 |
| `setRatingPercent` | `value:Float` | `Void` | 原版同名 | 1284 |
| `setScore` | `value:Int = 0` | `Void` | 原版同名 | 3464 |
| `setTimeBarColors` | `left:String, right:String` | `Void` | 原版同名 | 1307 |
| `startCountdown` | `—` | `Void` | 原版同名 | 3484 |
| `triggerEvent` | `name:String, ?value1:String = '', ?value2:String = ''` | `Bool` | 原版同名 | 3478 |

## 文本 / Text（20）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `addLuaText` | `tag:String, ?inFront:Bool = false` | `Void` | 原版同名 | 3070 |
| `getTextFont` | `tag:String` | `Dynamic` | 原版同名 | 1046 |
| `getTextSize` | `tag:String` | `Float` | 原版同名 | 1037 |
| `getTextString` | `tag:String` | `Dynamic` | 原版同名 | 1915 |
| `getTextWidth` | `tag:String` | `Float` | 原版同名 | 1051 |
| `luaTextExists` | `tag:String` | `Bool` | 原版同名 | 2619 |
| `makeLuaText` | `tag:String, ?text:Null<String> = '', ?width:Null<Int> = 0, ?x:Float = 0, ?y:Float = 0, ?size:Int = 16` | `Void` | 原版同名 | 3050 |
| `removeLuaText` | `tag:String, ?destroy:Bool = true` | `Void` | 原版同名 | 3082 |
| `setTextAlignment` | `tag:String, align:String` | `Void` | 原版同名 | 3132 |
| `setTextAutoSize` | `tag:String, value:Bool` | `Void` | 原版同名 | 1056 |
| `setTextBorder` | `tag:String, size:Float, color:String, ?style:String = 'outline'` | `Void` | 原版同名 | 3110 |
| `setTextColor` | `tag:String, color:String` | `Void` | 原版同名 | 3101 |
| `setTextFont` | `tag:String, font:String` | `Void` | 原版同名 | 3635 |
| `setTextHeight` | `tag:String, height:Float` | `Void` | 原版同名 | 3689 |
| `setTextItalic` | `tag:String, italic:Bool` | `Void` | 原版同名 | 3695 |
| `setTextSize` | `tag:String, size:Int` | `Void` | 原版同名 | 3093 |
| `setTextString` | `tag:String, value:Dynamic` | `Void` | 原版同名 | 1926 |
| `setTextWidth` | `tag:String, width:Float` | `Void` | 原版同名 | 3147 |
| `setTextWordWrap` | `tag:String, wrap:Bool` | `Void` | 兼容层独有 | 3153 |
| `updateScoreText` | `—` | `Void` | 原版同名 | 1287 |

## 声音 / Sound & Music（17）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `getSoundPitch` | `?tag:Null<String> = ''` | `Float` | 原版同名 | 996 |
| `getSoundTime` | `?tag:Null<String> = ''` | `Float` | 原版同名 | 978 |
| `getSoundVolume` | `?tag:Null<String> = ''` | `Float` | 原版同名 | 960 |
| `luaSoundExists` | `tag:String` | `Bool` | 原版同名 | 2620 |
| `musicFadeIn` | `duration:Float, fromValue:Float = 0, toValue:Float = 1` | `Void` | 原版同名 | 1227 |
| `musicFadeOut` | `duration:Float, toValue:Float = 0` | `Void` | 原版同名 | 1234 |
| `pauseSound` | `tag:String` | `Void` | 原版同名 | 4696 |
| `playMusic` | `sound:String, ?volume:Float = 1, ?loop:Bool = false` | `Void` | 原版同名 | 4698 |
| `playSound` | `sound:String, ?volume:Float = 1, ?tag:String = null, ?loop:Bool = false` | `Void` | 原版同名 | 4661 |
| `resumeSound` | `tag:String` | `Void` | 原版同名 | 4697 |
| `setSoundPitch` | `tag:Null<String>, value:Float, ?doPause:Bool = false` | `Void` | 原版同名 | 1010 |
| `setSoundTime` | `tag:Null<String>, value:Float` | `Void` | 原版同名 | 985 |
| `setSoundVolume` | `tag:Null<String>, value:Float` | `Void` | 原版同名 | 967 |
| `soundFadeCancel` | `?tag:Null<String> = ''` | `Void` | 原版同名 | 1023 |
| `soundFadeIn` | `tag:Null<String>, duration:Float, fromValue:Float = 0, toValue:Float = 1` | `Void` | 原版同名 | 1258 |
| `soundFadeOut` | `tag:Null<String>, duration:Float, toValue:Float = 0` | `Void` | 原版同名 | 1264 |
| `stopSound` | `tag:String` | `Void` | 原版同名 | 4695 |

## 输入 / Input（17）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `anyGamepadJustPressed` | `name:String` | `Bool` | 原版同名 | 1449 |
| `anyGamepadPressed` | `name:String` | `Bool` | 原版同名 | 1454 |
| `anyGamepadReleased` | `name:String` | `Bool` | 原版同名 | 1459 |
| `gamepadAnalogX` | `id:Int, ?leftStick:Bool = true` | `Float` | 原版同名 | 1464 |
| `gamepadAnalogY` | `id:Int, ?leftStick:Bool = true` | `Float` | 原版同名 | 1471 |
| `gamepadJustPressed` | `id:Int, name:String` | `Bool` | 原版同名 | 1478 |
| `gamepadPressed` | `id:Int, name:String` | `Bool` | 原版同名 | 1484 |
| `gamepadReleased` | `id:Int, name:String` | `Bool` | 原版同名 | 1490 |
| `keyJustPressed` | `?name:Null<String> = ''` | `Bool` | 原版同名 | 2100 |
| `keyPressed` | `?name:Null<String> = ''` | `Bool` | 原版同名 | 2106 |
| `keyReleased` | `?name:Null<String> = ''` | `Bool` | 原版同名 | 2110 |
| `keyboardJustPressed` | `name:String` | `Bool` | 原版同名 | 1993 |
| `keyboardPressed` | `name:String` | `Bool` | 原版同名 | 1995 |
| `keyboardReleased` | `name:String` | `Bool` | 原版同名 | 1082 |
| `mouseClicked` | `?button:Null<String> = 'left'` | `Bool` | 原版同名 | 1079 |
| `mousePressed` | `?button:Null<String> = 'left'` | `Bool` | 原版同名 | 1080 |
| `mouseReleased` | `?button:Null<String> = 'left'` | `Bool` | 原版同名 | 1081 |

## Shader（16）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `getShaderBool` | `obj:String, prop:String` | `Null<Bool>` | 原版同名 | 4861 |
| `getShaderBoolArray` | `obj:String, prop:String` | `Null<Array<Bool>` | 原版同名 | 4876 |
| `getShaderFloat` | `obj:String, prop:String` | `Null<Float>` | 原版同名 | 4851 |
| `getShaderFloatArray` | `obj:String, prop:String` | `Null<Array<Float>` | 原版同名 | 4866 |
| `getShaderInt` | `obj:String, prop:String` | `Null<Int>` | 原版同名 | 4856 |
| `getShaderIntArray` | `obj:String, prop:String` | `Null<Array<Int>` | 原版同名 | 4871 |
| `initLuaShader` | `name:String` | `Bool` | 原版同名 | 4799 |
| `removeSpriteShader` | `obj:String` | `Bool` | 原版同名 | 4842 |
| `setShaderBool` | `obj:String, prop:String, value:Bool` | `Bool` | 原版同名 | 4898 |
| `setShaderBoolArray` | `obj:String, prop:String, values:Array<Bool>` | `Bool` | 原版同名 | 4922 |
| `setShaderFloat` | `obj:String, prop:String, value:Float` | `Bool` | 原版同名 | 4882 |
| `setShaderFloatArray` | `obj:String, prop:String, values:Array<Float>` | `Bool` | 原版同名 | 4906 |
| `setShaderInt` | `obj:String, prop:String, value:Int` | `Bool` | 原版同名 | 4890 |
| `setShaderIntArray` | `obj:String, prop:String, values:Array<Int>` | `Bool` | 原版同名 | 4914 |
| `setShaderSampler2D` | `obj:String, prop:String, bitmapDataPath:String` | `Bool` | 原版同名 | 4930 |
| `setSpriteShader` | `obj:String, shader:String` | `Bool` | 原版同名 | 4810 |

## 视频 / Video（16）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `clearVideoBackground` | `—` | `Void` | 兼容层独有 | 4000 |
| `getVideoBackgroundDuration` | `—` | `Float` | 兼容层独有 | 4028 |
| `getVideoBackgroundTime` | `—` | `Float` | 兼容层独有 | 4027 |
| `hasVideoBackground` | `—` | `Bool` | 兼容层独有 | 4004 |
| `makeVideoSprite` | `tag:String, videoPath:String, ?x:Float = 0, ?y:Float = 0` | `Void` | 兼容层独有 | 3804 |
| `pauseVideoBackground` | `—` | `Void` | 兼容层独有 | 4018 |
| `pauseVideoSprite` | `tag:String, ?pause:Bool = true` | `Void` | 兼容层独有 | 3920 |
| `playVideoSprite` | `tag:String, ?shouldLoop:Bool = false` | `Bool` | 兼容层独有 | 3868 |
| `removeVideoSprite` | `tag:String` | `Void` | 兼容层独有 | 3964 |
| `resumeVideoBackground` | `—` | `Void` | 兼容层独有 | 4022 |
| `resumeVideoSprite` | `tag:String` | `Void` | 兼容层独有 | 3939 |
| `setVideoBackground` | `path:String, ?options:Dynamic = null` | `Bool` | 兼容层独有 | 3985 |
| `setVideoBackgroundOption` | `name:String, value:Dynamic` | `Bool` | 兼容层独有 | 4005 |
| `setVideoSpritePos` | `tag:String, x:Float, y:Float` | `Void` | 兼容层独有 | 3955 |
| `startVideo` | `videoFile:String, ?canSkip:Bool = true, ?forMidSong:Bool = false, ?shouldLoop:Bool = false, ?playOnLoad:Bool = true` | `Void` | 原版同名 | 3763 |
| `stopVideoSprite` | `tag:String` | `Void` | 兼容层独有 | 3903 |

## 设置 / 成就 / 翻译 / 通知（16）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `achievementExists` | `name:String` | `Bool` | 兼容层独有 | 1755 |
| `addAchievementScore` | `name:String, ?value:Float = 1, ?saveIfNotUnlocked:Bool = true` | `Float` | 兼容层独有 | 1809 |
| `addTranslationPhrase` | `key:Null<String>, ?phrase:Null<String> = null` | `Void` | 兼容层独有 | 1387 |
| `changeDiscordClientID` | `?newID:String` | `Void` | 兼容层独有 | 1406 |
| `changeDiscordPresence` | `?details:String, ?state:String, ?smallImageKey:String, ?hasStartTimestamp:Bool, ?endTimestamp:Float, ?largeImageKey:String` | `Void` | 兼容层独有 | 1411 |
| `changeTransStickers` | `?sticker:String` | `Void` | 兼容层独有 | 1427 |
| `getAchievementScore` | `name:String` | `Float` | 兼容层独有 | 1784 |
| `getFileTranslation` | `key:Null<String>` | `String` | 兼容层独有 | 1393 |
| `getModSetting` | `saveTag:String, ?modName:String = null` | `Dynamic` | 原版同名 | 2119 |
| `getTranslationPhrase` | `key:Null<String>, ?defaultPhrase:Null<String> = null, ?values:Null<Array<Dynamic>> = null` | `String` | 兼容层独有 | 1370 |
| `isAchievementUnlocked` | `name:String` | `Dynamic` | 兼容层独有 | 1763 |
| `setAchievementScore` | `name:String, ?value:Float = 0, ?saveIfNotUnlocked:Bool = true` | `Float` | 兼容层独有 | 1793 |
| `setModSetting` | `saveTag:String, value:Dynamic, ?modName:String = null` | `Void` | 兼容层独有 | 2150 |
| `showNotification` | `title:String, ?text:String = '', ?kind:String = 'info', ?duration:Float = 5` | `Void` | 兼容层独有 | 2484 |
| `showPopUp` | `name:String, ?description:String = '', ?icon:String = '', ?song:String = ''` | `Void` | 兼容层独有 | 2489 |
| `unlockAchievement` | `name:String` | `Dynamic` | 兼容层独有 | 1772 |

## 脚本 / Script 调度（15）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `addHScript` | `hscriptFile:String, ?ignoreAlreadyRunning:Bool = false` | `Void` | 原版同名 | 1590 |
| `addLuaScript` | `luaFile:String, ?ignoreAlreadyRunning:Bool = false` | `Void` | 原版同名 | 1419 |
| `callOnHScript` | `funcName:String, ?args:Array<Dynamic> = null, ?ignoreStops:Bool = false, ?ignoreSelf:Bool = true, ?excludeScripts:Array<String> = null, ?excludeValues:Array<Dynamic> = null` | `Dynamic` | 原版同名 | 913 |
| `callOnLuas` | `funcName:String, ?args:Array<Dynamic> = null, ?ignoreStops:Bool = false, ?ignoreSelf:Bool = true, ?excludeScripts:Array<String> = null, ?excludeValues:Array<Dynamic> = null` | `Dynamic` | 原版同名 | 903 |
| `callOnScripts` | `funcName:String, ?args:Array<Dynamic> = null, ?ignoreStops:Bool = false, ?ignoreSelf:Bool = true, ?excludeScripts:Array<String> = null, ?excludeValues:Array<Dynamic> = null` | `Dynamic` | 原版同名 | 908 |
| `callScript` | `luaFile:String, funcName:String, ?args:Array<Dynamic> = null` | `Dynamic` | 原版同名 | 920 |
| `close` | `—` | `Bool` | 原版同名 | 2605 |
| `getCustomLuaApis` | `—` | `Array<String>` | 兼容层独有 | 828 |
| `getRunningScripts` | `—` | `Dynamic` | 原版同名 | 859 |
| `isRunning` | `scriptFile:String` | `Bool` | 原版同名 | 869 |
| `removeHScript` | `hscriptFile:String, ?ignoreStops:Bool = false` | `Bool` | 原版同名 | 1597 |
| `removeLuaScript` | `luaFile:String, ?ignoreStops:Bool = false` | `Bool` | 原版同名 | 1586 |
| `setOnHScript` | `varName:String, arg:Dynamic, ?ignoreSelf:Bool = false, ?exclusions:Array<String> = null` | `Void` | 原版同名 | 952 |
| `setOnLuas` | `varName:String, arg:Dynamic, ?ignoreSelf:Bool = false, ?exclusions:Array<String> = null` | `Void` | 原版同名 | 942 |
| `setOnScripts` | `varName:String, arg:Dynamic, ?ignoreSelf:Bool = false, ?exclusions:Array<String> = null` | `Void` | 原版同名 | 947 |

## 相机 / Camera（14）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `addCameraFollowPoint` | `?x:Float = 0, ?y:Float = 0` | `Void` | 原版同名 | 3370 |
| `addCameraScroll` | `?x:Float = 0, ?y:Float = 0` | `Void` | 原版同名 | 1104 |
| `cameraFade` | `camera:String, color:String, duration:Float, ?forced:Bool = false, ?isFadeIn:Bool = false` | `Void` | 原版同名 | 3421 |
| `cameraFlash` | `camera:String, color:String, duration:Float, ?forced:Bool = false` | `Void` | 原版同名 | 3399 |
| `cameraSetTarget` | `target:String` | `Void` | 原版同名 | 3438 |
| `cameraShake` | `camera:String, intensity:Float, duration:Float` | `Void` | 原版同名 | 3384 |
| `getCameraFollowX` | `—` | `Float` | 原版同名 | 1310 |
| `getCameraFollowY` | `—` | `Float` | 原版同名 | 1315 |
| `getCameraScrollX` | `—` | `Float` | 原版同名 | 3372 |
| `getCameraScrollY` | `—` | `Float` | 原版同名 | 3378 |
| `setCameraFollowPoint` | `x:Float, y:Float` | `Void` | 原版同名 | 3369 |
| `setCameraScroll` | `x:Float, y:Float` | `Void` | 原版同名 | 3363 |
| `setCameraZoom` | `value:Float` | `Void` | 兼容层独有 | 3361 |
| `setObjectCamera` | `tag:String, ?camera:Null<String> = 'game'` | `Void` | 原版同名 | 2792 |

## Tween / 缓动（13）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `cancelTween` | `tag:String` | `Void` | 原版同名 | 3225 |
| `doTweenAlpha` | `tag:String, vars:String, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | 原版同名 | 3200 |
| `doTweenAngle` | `tag:String, vars:String, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | 原版同名 | 3211 |
| `doTweenColor` | `tag:String, vars:String, color:String, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | 原版同名 | 3598 |
| `doTweenX` | `tag:String, vars:String, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | 原版同名 | 3178 |
| `doTweenY` | `tag:String, vars:String, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | 原版同名 | 3189 |
| `doTweenZoom` | `tag:String, camera:String, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | 原版同名 | 3218 |
| `noteTweenAlpha` | `tag:String, note:Int, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | 原版同名 | 3625 |
| `noteTweenAngle` | `tag:String, note:Int, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | 原版同名 | 3629 |
| `noteTweenDirection` | `tag:String, note:Int, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | 原版同名 | 1108 |
| `noteTweenX` | `tag:String, note:Int, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | 原版同名 | 3617 |
| `noteTweenY` | `tag:String, note:Int, value:Dynamic, duration:Float, ?ease:Null<String> = 'linear'` | `Void` | 原版同名 | 3621 |
| `startTween` | `tag:String, vars:String, values:Any = null, duration:Float, ?options:Any = null` | `Void` | 原版同名 | 3236 |

## 动画 / Animation（12）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `addAnimation` | `tag:String, name:String, frames:Dynamic, ?framerate:Float = 24, ?loop:Bool = true` | `Void` | 原版同名 | 2885 |
| `addAnimationByIndices` | `tag:String, name:String, prefix:Null<String>, indices:Dynamic, ?framerate:Float = 24, ?loop:Bool = false` | `Void` | 原版同名 | 2901 |
| `addAnimationByIndicesLoop` | `obj:String, name:String, prefix:String, indices:String, framerate:Int = 24` | `Void` | 原版同名 | 1188 |
| `addAnimationByPrefix` | `tag:String, name:String, prefix:String, ?framerate:Float = 24, ?loop:Bool = true` | `Void` | 原版同名 | 2875 |
| `addAnimationBySymbol` | `tag:String, name:String, prefix:String, ?framerate:Float = 24, ?loop:Bool = false` | `Void` | 原版同名 | 1713 |
| `addAnimationBySymbolIndices` | `tag:String, name:String, prefix:String, indices:Dynamic, ?framerate:Float = 24, ?loop:Bool = false` | `Void` | 原版同名 | 1717 |
| `addOffset` | `tag:String, anim:String, x:Float, y:Float` | `Void` | 原版同名 | 2946 |
| `loadAnimateAtlas` | `tag:String, path:String, ?library:String = ''` | `Void` | 原版同名 | 1703 |
| `loadMultipleFrames` | `variable:String, images:Array<String>` | `Void` | 原版同名 | 1723 |
| `luaSpritePlayAnimation` | `tag:String, name:String, forced:Bool = false` | `Void` | 原版同名 | 1199 |
| `objectPlayAnimation` | `tag:String, name:String, ?forced:Bool = false, ?startFrame:Int = 0` | `Void` | 原版同名 | 3576 |
| `playAnim` | `tag:String, name:String, ?forced:Bool = false, ?reverse:Bool = false, ?startFrame:Int = 0` | `Void` | 原版同名 | 2922 |

## 坐标 / 几何（10）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `getGraphicMidpointX` | `?tag:Null<String> = 'boyfriend'` | `Float` | 原版同名 | 3754 |
| `getGraphicMidpointY` | `?tag:Null<String> = 'boyfriend'` | `Float` | 原版同名 | 3755 |
| `getMidpointX` | `?tag:Null<String> = 'boyfriend'` | `Float` | 原版同名 | 3752 |
| `getMidpointY` | `?tag:Null<String> = 'boyfriend'` | `Float` | 原版同名 | 3753 |
| `getMouseX` | `?camera:Null<String> = 'game'` | `Float` | 原版同名 | 3471 |
| `getMouseY` | `?camera:Null<String> = 'game'` | `Float` | 原版同名 | 3472 |
| `getScreenPositionX` | `?tag:Null<String> = 'boyfriend', ?camera:Null<String> = 'game'` | `Float` | 原版同名 | 3748 |
| `getScreenPositionY` | `?tag:Null<String> = 'boyfriend', ?camera:Null<String> = 'game'` | `Float` | 原版同名 | 3750 |
| `midpoint` | `?tag:Null<String> = 'boyfriend'` | `Dynamic` | 兼容层独有 | 2629 |
| `objectsOverlap` | `obj1:String, obj2:String` | `Bool` | 原版同名 | 1121 |

## 存档 / Save（10）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `checkFileExists` | `filename:String, ?absolute:Bool = false` | `Bool` | 原版同名 | 1894 |
| `deleteFile` | `path:String, ?ignoreModFolders:Bool = false, ?absolute:Bool = false` | `Bool` | 原版同名 | 1520 |
| `directoryFileList` | `folder:String` | `Dynamic` | 原版同名 | 1562 |
| `eraseSaveData` | `name:String` | `Void` | 原版同名 | 1174 |
| `flushSaveData` | `name:String` | `Void` | 原版同名 | 1152 |
| `getDataFromSave` | `name:String, field:String, ?defaultValue:Dynamic = null` | `Dynamic` | 原版同名 | 1162 |
| `getTextFromFile` | `path:String, ?ignoreModFolders:Bool = false` | `String` | 原版同名 | 1543 |
| `initSaveData` | `name:String, ?folder:Null<String> = 'psychenginemods'` | `Void` | 原版同名 | 1138 |
| `saveFile` | `path:String, content:String, ?absolute:Bool = false` | `Bool` | 原版同名 | 1501 |
| `setDataFromSave` | `name:String, field:String, value:Dynamic` | `Void` | 原版同名 | 1168 |

## 组 / Group 与反射（10）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `addInstance` | `objectName:String, ?inFront:Bool = false` | `Void` | 原版同名 | 2289 |
| `addToGroup` | `group:String, tag:String, ?index:Int = -1` | `Void` | 原版同名 | 1648 |
| `callMethod` | `funcToRun:String, ?args:Array<Dynamic>` | `Dynamic` | 原版同名 | 2312 |
| `callMethodFromClass` | `className:String, funcToRun:String, ?args:Array<Dynamic>` | `Dynamic` | 原版同名 | 1628 |
| `createInstance` | `variableToSave:String, className:String, ?args:Array<Dynamic>` | `Bool` | 原版同名 | 2242 |
| `getLuaObject` | `name:String, ?text:Bool = false` | `Dynamic` | 兼容层独有 | 2596 |
| `getPropertyFromGroup` | `group:String, index:Int, variable:String, ?allowMaps:Bool = false` | `Dynamic` | 原版同名 | 3562 |
| `instanceArg` | `instanceName:String, ?className:Null<String> = null` | `Dynamic` | 原版同名 | 1352 |
| `removeFromGroup` | `group:String, ?index:Int = -1, ?tag:String = null, ?destroy:Bool = true` | `Void` | 原版同名 | 1666 |
| `setPropertyFromGroup` | `group:String, index:Int, variable:String, value:Dynamic, ?allowMaps:Bool = false, ?allowInstances:Bool = false, ?allowMismatch:Bool = false` | `Void` | 原版同名 | 3544 |

## 3D 场景（9）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `add3DCamera` | `tag:String, x:Float = 0, y:Float = 0, width:Int = 0, height:Int = 0` | `Bool` | 兼容层独有 | 4074 |
| `add3DModel` | `tag:String, modelPath:String, ?texturePath:String, scale:Float = 1` | `Bool` | 兼容层独有 | 4080 |
| `is3DAvailable` | `—` | `Bool` | 兼容层独有 | 4071 |
| `remove3DCamera` | `tag:String` | `Void` | 兼容层独有 | 4077 |
| `set3DBackground` | `tag:String, alpha:Float = 0` | `Void` | 兼容层独有 | 4089 |
| `set3DCameraAngle` | `tag:String, x:Float = 0, y:Float = 0, z:Float = 0` | `Void` | 兼容层独有 | 4086 |
| `set3DCameraPos` | `tag:String, x:Float = 0, y:Float = 0, z:Float = -400` | `Void` | 兼容层独有 | 4083 |
| `set3DModelAngle` | `tag:String, index:Int = 1, x:Float = 0, y:Float = 0, z:Float = 0` | `Void` | 兼容层独有 | 4092 |
| `set3DModelScale` | `tag:String, index:Int = 1, scale:Float = 1` | `Void` | 兼容层独有 | 4095 |

## 字符串 / String & 颜色（9）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `FlxColor` | `color:String` | `Int` | 原版同名 | 3507 |
| `getColorFromHex` | `color:String` | `Int` | 原版同名 | 3510 |
| `getColorFromName` | `color:String` | `Int` | 原版同名 | 3508 |
| `getColorFromString` | `color:String` | `Int` | 原版同名 | 3509 |
| `getPixelColor` | `obj:String, x:Int, y:Int` | `Int` | 原版同名 | 1320 |
| `stringEndsWith` | `str:String, end:String` | `Bool` | 原版同名 | 1243 |
| `stringSplit` | `str:String, split:String` | `Dynamic` | 原版同名 | 1247 |
| `stringStartsWith` | `str:String, start:String` | `Bool` | 原版同名 | 1952 |
| `stringTrim` | `str:String` | `String` | 原版同名 | 1252 |

## 属性 / 变量 / 调试（8）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `debugPrint` | `?text:Dynamic = '', ?color:Null<String> = 'WHITE'` | `Void` | 原版同名 | 2611 |
| `getProperty` | `path:String, ?allowMaps:Bool = false` | `Dynamic` | 原版同名 | 2524 |
| `getPropertyFromClass` | `className:String, path:String, ?allowMaps:Bool = false` | `Dynamic` | 原版同名 | 2530 |
| `getVar` | `name:String` | `Dynamic` | 原版同名 | 2591 |
| `removeVar` | `name:String` | `Void` | 兼容层独有 | 1601 |
| `setProperty` | `path:String, value:Dynamic, ?allowMaps:Bool = false, ?allowInstances:Bool = false` | `Void` | 原版同名 | 2525 |
| `setPropertyFromClass` | `className:String, path:String, value:Dynamic, ?allowMaps:Bool = false, ?allowInstances:Bool = false` | `Void` | 原版同名 | 2560 |
| `setVar` | `name:String, value:Dynamic` | `Void` | 原版同名 | 2592 |

## 加载 / 预加载（7）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `getLoadMax` | `—` | `Int` | 兼容层独有 | 1730 |
| `getLoaded` | `—` | `Int` | 兼容层独有 | 1731 |
| `loadFrames` | `variable:String, image:String, ?spriteType:String = 'auto'` | `Void` | 原版同名 | 2215 |
| `loadGraphic` | `variable:String, image:String, ?gridX:Int = 0, ?gridY:Int = 0` | `Void` | 原版同名 | 2171 |
| `precacheImage` | `image:String, ?allowGPU:Bool = true` | `Void` | 原版同名 | 2856 |
| `precacheMusic` | `name:String` | `Void` | 原版同名 | 3496 |
| `precacheSound` | `name:String` | `Void` | 原版同名 | 3485 |

## 角色 / Character（7）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `addCharacterToList` | `name:String, type:String` | `Void` | 原版同名 | 4099 |
| `characterDance` | `character:String` | `Void` | 原版同名 | 2952 |
| `characterPlayAnim` | `character:String, name:String, ?forced:Bool = false` | `Void` | 原版同名 | 3589 |
| `getCharacterX` | `type:String` | `Float` | 原版同名 | 3466 |
| `getCharacterY` | `type:String` | `Float` | 原版同名 | 3468 |
| `setCharacterX` | `type:String, value:Float` | `Void` | 原版同名 | 3467 |
| `setCharacterY` | `type:String, value:Float` | `Void` | 原版同名 | 3469 |

## Haxe 互操作（5）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `addHaxeLibrary` | `libName:String, ?libPackage:Null<String> = ''` | `Void` | 原版同名 | 4046 |
| `createCallback` | `name:String, func:Dynamic` | `Void` | 兼容层独有 | 1613 |
| `createGlobalCallback` | `name:String, func:Dynamic` | `Void` | 兼容层独有 | 1618 |
| `runHaxeCode` | `code:String, ?varsToBring:Dynamic = null, ?funcToRun:Null<String> = null, ?funcArgs:Null<Array<Dynamic>> = null` | `Dynamic` | 原版同名 | 4030 |
| `runHaxeFunction` | `funcToRun:String, ?funcArgs:Null<Array<Dynamic>> = null` | `Dynamic` | 原版同名 | 4040 |

## Substate / 对话（4）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `closeCustomSubstate` | `—` | `Void` | 原版同名 | 2477 |
| `insertToCustomSubstate` | `—` | `Void` | 原版同名 | 1358 |
| `openCustomSubstate` | `name:String, ?stopMusic:Bool = false` | `Void` | 原版同名 | 2472 |
| `startDialogue` | `dialogueFile:String, ?music:String = null` | `Bool` | 原版同名 | 1732 |

## 随机 / Random（3）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `getRandomBool` | `chance:Float = 50` | `Bool` | 原版同名 | 3742 |
| `getRandomFloat` | `min:Float, ?max:Null<Float> = null, ?exclude:Null<String> = ''` | `Float` | 原版同名 | 3737 |
| `getRandomInt` | `min:Int, ?max:Null<Int> = null, ?exclude:Null<String> = ''` | `Int` | 原版同名 | 3732 |

## Timer / 计时器（2）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `cancelTimer` | `tag:String` | `Void` | 原版同名 | 3344 |
| `runTimer` | `tag:String, ?time:Float = 1, ?loops:Int = 1` | `String` | 原版同名 | 3328 |

## 音符 / Note（1）

| API | 参数 | 返回 | 原版对照 | 行 |
| --- | --- | --- | --- | ---: |
| `setActiveNotesCopyY` | `copyY:Bool, ?noteType:String = ''` | `Void` | 兼容层独有 | 3525 |
