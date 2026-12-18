# Psych Lua API 一览（含作用）

共 **262** 个已注册函数，对照 Psych 0.6.3 的 204 个（缺失仅 8 个，见文末）。

| # | 函数 | 参数 | 作用 |
|---|---|---|---|
| 1 | `achievementExists` | `name:String` | 工具函数 |
| 2 | `addAchievementScore` | `name:String, ?value:Float = 1, ?saveIfNotUnlocked:Bo…` | 工具函数 |
| 3 | `addAnimation` | `tag:String, name:String, frames:Dynamic, ?framerate:…` | 累加/追加该项（动画、相机偏移、角色或计数） |
| 4 | `addAnimationByIndices` | `tag:String, name:String, prefix:Null<String>, indice…` | 累加/追加该项（动画、相机偏移、角色或计数） |
| 5 | `addAnimationByIndicesLoop` | `obj:String, name:String, prefix:String, indices:Stri…` | 累加/追加该项（动画、相机偏移、角色或计数） |
| 6 | `addAnimationByPrefix` | `tag:String, name:String, prefix:String, ?framerate:F…` | 累加/追加该项（动画、相机偏移、角色或计数） |
| 7 | `addAnimationBySymbol` | `tag:String, name:String, prefix:String, ?framerate:F…` | 累加/追加该项（动画、相机偏移、角色或计数） |
| 8 | `addAnimationBySymbolIndices` | `tag:String, name:String, prefix:String, indices:Dyna…` | 累加/追加该项（动画、相机偏移、角色或计数） |
| 9 | `addCameraFollowPoint` | `?x:Float = 0, ?y:Float = 0` | 给镜头跟随点加偏移 |
| 10 | `addCameraScroll` | `?x:Float = 0, ?y:Float = 0` | 按增量平移镜头 |
| 11 | `addCharacterToList` | `name:String, type:String` | 预载角色图集，供换角色事件使用 |
| 12 | `addHaxeLibrary` | `libName:String, ?libPackage:Null<String> = ''` | 预导入 Haxe 类，供 runHaxeCode 使用 |
| 13 | `addHealth` | `value:Float` | 累加/追加该项（动画、相机偏移、角色或计数） |
| 14 | `addHits` | `value:Int = 0` | 累加/追加该项（动画、相机偏移、角色或计数） |
| 15 | `addHScript` | `hscriptFile:String, ?ignoreAlreadyRunning:Bool = false` | 工具函数 |
| 16 | `addInstance` | `objectName:String, ?inFront:Bool = false` | 工具函数 |
| 17 | `addLuaScript` | `luaFile:String, ?ignoreAlreadyRunning:Bool = false` | 工具函数 |
| 18 | `addLuaSprite` | `tag:String, ?inFront:Bool = false` | 把精灵加入场景；inFront=true 时画在角色前面 |
| 19 | `addLuaText` | `tag:String, ?inFront:Bool = false` | 把文本加入场景 |
| 20 | `addMisses` | `value:Int = 0` | 累加/追加该项（动画、相机偏移、角色或计数） |
| 21 | `addOffset` | `tag:String, anim:String, x:Float, y:Float` | 工具函数 |
| 22 | `addScore` | `value:Int = 0` | 加分 |
| 23 | `addToGroup` | `group:String, tag:String, ?index:Int = -1` | 工具函数 |
| 24 | `addTranslationPhrase` | `key:Null<String>, ?phrase:Null<String> = null` | 工具函数 |
| 25 | `anyGamepadJustPressed` | `name:String` | 工具函数 |
| 26 | `anyGamepadPressed` | `name:String` | 工具函数 |
| 27 | `anyGamepadReleased` | `name:String` | 工具函数 |
| 28 | `callMethod` | `funcToRun:String, ?args:Array<Dynamic>` | 工具函数 |
| 29 | `callMethodFromClass` | `className:String, funcToRun:String, ?args:Array<Dyna…` | 工具函数 |
| 30 | `callOnHScript` | `funcName:String, ?args:Array<Dynamic> = null, ?ignor…` | 工具函数 |
| 31 | `callOnLuas` | `funcName:String, ?args:Array<Dynamic> = null, ?ignor…` | 调用所有已加载脚本的同名函数 |
| 32 | `callOnScripts` | `funcName:String, ?args:Array<Dynamic> = null, ?ignor…` | 调用所有脚本的同名函数（兼容别名） |
| 33 | `callScript` | `luaFile:String, funcName:String, ?args:Array<Dynamic…` | 工具函数 |
| 34 | `cameraFade` | `camera:String, color:String, duration:Float, ?forced…` | 工具函数 |
| 35 | `cameraFlash` | `camera:String, color:String, duration:Float, ?forced…` | 工具函数 |
| 36 | `cameraSetTarget` | `target:String` | 指定镜头跟随哪个角色（bf/dad/gf） |
| 37 | `cameraShake` | `camera:String, intensity:Float, duration:Float` | 镜头震动 |
| 38 | `cancelTimer` | `tag:String` | 取消计时器 |
| 39 | `cancelTween` | `tag:String` | 取消指定补间 |
| 40 | `changeDiscordClientID` | `?newID:String` | 工具函数 |
| 41 | `changeDiscordPresence` | `?details:String, ?state:String, ?smallImageKey:Strin…` | 工具函数 |
| 42 | `changeTransStickers` | `?sticker:String` | 工具函数 |
| 43 | `characterDance` | `character:String` | 工具函数 |
| 44 | `characterPlayAnim` | `character:String, name:String, ?forced:Bool = false` | 让角色播放指定动画（可强制） |
| 45 | `checkFileExists` | `filename:String, ?absolute:Bool = false` | 工具函数 |
| 46 | `close` | `` | 移除 / 取消对应对象或状态 |
| 47 | `closeCustomSubstate` | `` | 关闭自定义子状态 |
| 48 | `createCallback` | `name:String, func:Dynamic` | 工具函数 |
| 49 | `createGlobalCallback` | `name:String, func:Dynamic` | 工具函数 |
| 50 | `createInstance` | `variableToSave:String, className:String, ?args:Array…` | 工具函数 |
| 51 | `debugPrint` | `?text:Dynamic = '', ?color:Null<String> = 'WHITE'` | 工具函数 |
| 52 | `deleteFile` | `path:String, ?ignoreModFolders:Bool = false, ?absolu…` | 工具函数 |
| 53 | `directoryFileList` | `folder:String` | 工具函数 |
| 54 | `doTweenAlpha` | `tag:String, vars:String, value:Dynamic, duration:Flo…` | 补间透明度（淡入淡出） |
| 55 | `doTweenAngle` | `tag:String, vars:String, value:Dynamic, duration:Flo…` | 补间旋转角度 |
| 56 | `doTweenColor` | `tag:String, vars:String, color:String, duration:Floa…` | 补间颜色 |
| 57 | `doTweenX` | `tag:String, vars:String, value:Dynamic, duration:Flo…` | 补间改变 x 坐标，带缓动与完成回调 |
| 58 | `doTweenY` | `tag:String, vars:String, value:Dynamic, duration:Flo…` | 补间改变 y 坐标 |
| 59 | `doTweenZoom` | `tag:String, camera:String, value:Dynamic, duration:F…` | 补间相机缩放 |
| 60 | `endSong` | `` | 工具函数 |
| 61 | `eraseSaveData` | `name:String` | 工具函数 |
| 62 | `exitSong` | `?skipTransition:Bool = false` | 工具函数 |
| 63 | `flushSaveData` | `name:String` | 工具函数 |
| 64 | `FlxColor` | `color:String` | 工具函数 |
| 65 | `gamepadAnalogX` | `id:Int, ?leftStick:Bool = true` | 工具函数 |
| 66 | `gamepadAnalogY` | `id:Int, ?leftStick:Bool = true` | 工具函数 |
| 67 | `gamepadJustPressed` | `id:Int, name:String` | 工具函数 |
| 68 | `gamepadPressed` | `id:Int, name:String` | 工具函数 |
| 69 | `gamepadReleased` | `id:Int, name:String` | 工具函数 |
| 70 | `getAchievementScore` | `name:String` | 读取对应属性 |
| 71 | `getCameraFollowX` | `` | 读取对应属性 |
| 72 | `getCameraFollowY` | `` | 读取对应属性 |
| 73 | `getCameraScrollX` | `` | 读取对应属性 |
| 74 | `getCameraScrollY` | `` | 读取对应属性 |
| 75 | `getCharacterX` | `type:String` | 读取对应属性 |
| 76 | `getCharacterY` | `type:String` | 读取对应属性 |
| 77 | `getColorFromHex` | `color:String` | 读取对应属性 |
| 78 | `getColorFromName` | `color:String` | 读取对应属性 |
| 79 | `getColorFromString` | `color:String` | 读取对应属性 |
| 80 | `getDataFromSave` | `name:String, field:String, ?defaultValue:Dynamic = null` | 读取对应属性 |
| 81 | `getFileTranslation` | `key:Null<String>` | 读取对应属性 |
| 82 | `getGraphicMidpointX` | `?tag:Null<String> = 'boyfriend'` | 读取对应属性 |
| 83 | `getGraphicMidpointY` | `?tag:Null<String> = 'boyfriend'` | 读取对应属性 |
| 84 | `getHealth` | `` | 读取当前血量 |
| 85 | `getLoaded` | `` | 读取对应属性 |
| 86 | `getLoadMax` | `` | 读取对应属性 |
| 87 | `getLuaObject` | `name:String, ?text:Bool = false` | 读取对应属性 |
| 88 | `getMidpointX` | `?tag:Null<String> = 'boyfriend'` | 读取角色/对象中点 x（相机跟随计算用） |
| 89 | `getMidpointY` | `?tag:Null<String> = 'boyfriend'` | 读取角色/对象中点 y |
| 90 | `getModSetting` | `saveTag:String, ?modName:String = null` | 读取对应属性 |
| 91 | `getMouseX` | `?camera:Null<String> = 'game'` | 读取对应属性 |
| 92 | `getMouseY` | `?camera:Null<String> = 'game'` | 读取对应属性 |
| 93 | `getObjectOrder` | `tag:String, ?group:String = null` | 读取对象当前层级，配合 setObjectOrder 做相对定位 |
| 94 | `getPixelColor` | `obj:String, x:Int, y:Int` | 读取对应属性 |
| 95 | `getProperty` | `path:String, ?allowMaps:Bool = false` | 读取任意对象字段，mod 改 HUD/镜头的核心手段 |
| 96 | `getPropertyFromClass` | `className:String, path:String, ?allowMaps:Bool = false` | 读取 Haxe 类静态字段（如 FlxG.width、ClientPrefs） |
| 97 | `getPropertyFromGroup` | `group:String, index:Int, variable:String, ?allowMaps…` | 按下标读取组内成员字段（如 strumLineNotes[i].x） |
| 98 | `getPropertyLuaSprite` | `tag:String, variable:String` | 读取对应属性 |
| 99 | `getRandomBool` | `chance:Float = 50` | 读取对应属性 |
| 100 | `getRandomFloat` | `min:Float, ?max:Null<Float> = null, ?exclude:Null<St…` | 读取对应属性 |
| 101 | `getRandomInt` | `min:Int, ?max:Null<Int> = null, ?exclude:Null<String…` | 返回区间内随机整数 |
| 102 | `getRunningScripts` | `` | 列出正在运行的脚本 |
| 103 | `getScore` | `` | 读取对应属性 |
| 104 | `getScreenPositionX` | `?tag:Null<String> = 'boyfriend', ?camera:Null<String…` | 读取对应属性 |
| 105 | `getScreenPositionY` | `?tag:Null<String> = 'boyfriend', ?camera:Null<String…` | 读取对应属性 |
| 106 | `getShaderBool` | `obj:String, prop:String` | 读取对应属性 |
| 107 | `getShaderBoolArray` | `obj:String, prop:String` | 读取对应属性 |
| 108 | `getShaderFloat` | `obj:String, prop:String` | 读取对应属性 |
| 109 | `getShaderFloatArray` | `obj:String, prop:String` | 读取对应属性 |
| 110 | `getShaderInt` | `obj:String, prop:String` | 读取对应属性 |
| 111 | `getShaderIntArray` | `obj:String, prop:String` | 读取对应属性 |
| 112 | `getSongPosition` | `` | 读取对应属性 |
| 113 | `getSoundPitch` | `?tag:Null<String> = ''` | 读取对应属性 |
| 114 | `getSoundTime` | `?tag:Null<String> = ''` | 读取对应属性 |
| 115 | `getSoundVolume` | `?tag:Null<String> = ''` | 读取对应属性 |
| 116 | `getTextFont` | `tag:String` | 读取对应属性 |
| 117 | `getTextFromFile` | `path:String, ?ignoreModFolders:Bool = false` | 读取对应属性 |
| 118 | `getTextSize` | `tag:String` | 读取对应属性 |
| 119 | `getTextString` | `tag:String` | 读取对应属性 |
| 120 | `getTextWidth` | `tag:String` | 读取对应属性 |
| 121 | `getTranslationPhrase` | `key:Null<String>, ?defaultPhrase:Null<String> = null…` | 读取对应属性 |
| 122 | `getVar` | `name:String` | 读取对应属性 |
| 123 | `initLuaShader` | `name:String` | 初始化自定义着色器 |
| 124 | `initSaveData` | `name:String, ?folder:Null<String> = 'psychenginemods'` | 工具函数 |
| 125 | `insertToCustomSubstate` | `` | 工具函数 |
| 126 | `instanceArg` | `instanceName:String, ?className:Null<String> = null` | 工具函数 |
| 127 | `isAchievementUnlocked` | `name:String` | 布尔判断 |
| 128 | `isRunning` | `scriptFile:String` | 判断某脚本是否已加载 |
| 129 | `keyboardJustPressed` | `name:String` | 判断按键是否刚按下 |
| 130 | `keyboardPressed` | `name:String` | 工具函数 |
| 131 | `keyboardReleased` | `name:String` | 工具函数 |
| 132 | `keyJustPressed` | `?name:Null<String> = ''` | 工具函数 |
| 133 | `keyPressed` | `?name:Null<String> = ''` | 工具函数 |
| 134 | `keyReleased` | `?name:Null<String> = ''` | 工具函数 |
| 135 | `loadAnimateAtlas` | `tag:String, path:String, ?library:String = ''` | 工具函数 |
| 136 | `loadFrames` | `variable:String, image:String, ?spriteType:String = …` | 工具函数 |
| 137 | `loadGraphic` | `variable:String, image:String, ?gridX:Int = 0, ?grid…` | 工具函数 |
| 138 | `loadMultipleFrames` | `variable:String, images:Array<String>` | 工具函数 |
| 139 | `loadSong` | `?name:String = null, ?difficultyNum:Dynamic = -1` | 工具函数 |
| 140 | `luaSoundExists` | `tag:String` | 判断音频标签是否存在 |
| 141 | `luaSpriteAddAnimationByIndices` | `tag:String, name:String, prefix:String, indices:Stri…` | Lua 对象相关的查询操作 |
| 142 | `luaSpriteAddAnimationByPrefix` | `tag:String, name:String, prefix:String, ?framerate:F…` | Lua 对象相关的查询操作 |
| 143 | `luaSpriteExists` | `tag:String` | 判断精灵标签是否存在 |
| 144 | `luaSpriteMakeGraphic` | `tag:String, width:Int = 256, height:Int = 256, color…` | Lua 对象相关的查询操作 |
| 145 | `luaSpritePlayAnimation` | `tag:String, name:String, forced:Bool = false` | Lua 对象相关的查询操作 |
| 146 | `luaTextExists` | `tag:String` | 判断文本标签是否存在 |
| 147 | `makeAnimatedLuaSprite` | `tag:String, ?image:String = null, ?x:Float = 0, ?y:F…` | 创建带图集的动画精灵 |
| 148 | `makeFlxAnimateSprite` | `?x:Float = 0, ?y:Float = 0, ?tag:String = ''` | 创建对象并登记为 Lua 标签 |
| 149 | `makeGraphic` | `tag:String, width:Int = 256, height:Int = 256, color…` | 给精灵生成纯色矩形；常用于全屏遮罩/背景块 |
| 150 | `makeLuaSprite` | `tag:String, ?image:String = null, ?x:Float = 0, ?y:F…` | 创建图片精灵（stage/HUD）；参数=标签,图片,坐标 |
| 151 | `makeLuaText` | `tag:String, ?text:Null<String> = '', ?width:Null<Int…` | 创建文本对象用于 HUD 显示 |
| 152 | `midpoint` | `?tag:Null<String> = 'boyfriend'` | 返回 {x,y} 中点数组；Psych 脚本常用 midpoint(dad)[1] |
| 153 | `mouseClicked` | `?button:Null<String> = 'left'` | 判断鼠标点击位置 |
| 154 | `mousePressed` | `?button:Null<String> = 'left'` | 工具函数 |
| 155 | `mouseReleased` | `?button:Null<String> = 'left'` | 工具函数 |
| 156 | `musicFadeIn` | `duration:Float, fromValue:Float = 0, toValue:Float = 1` | 工具函数 |
| 157 | `musicFadeOut` | `duration:Float, toValue:Float = 0` | 工具函数 |
| 158 | `noteTweenAlpha` | `tag:String, note:Int, value:Dynamic, duration:Float,…` | 补间某条轨道透明度 |
| 159 | `noteTweenAngle` | `tag:String, note:Int, value:Dynamic, duration:Float,…` | 补间旋转单条音符轨道 |
| 160 | `noteTweenDirection` | `tag:String, note:Int, value:Dynamic, duration:Float,…` | 补间改变轨道方向 |
| 161 | `noteTweenX` | `tag:String, note:Int, value:Dynamic, duration:Float,…` | 补间移动单条音符轨道到新 x（中置轨道核心） |
| 162 | `noteTweenY` | `tag:String, note:Int, value:Dynamic, duration:Float,…` | 补间移动/改变某条音符轨道 |
| 163 | `objectPlayAnimation` | `tag:String, name:String, ?forced:Bool = false, ?star…` | 工具函数 |
| 164 | `objectsOverlap` | `obj1:String, obj2:String` | 工具函数 |
| 165 | `openCustomSubstate` | `name:String, ?stopMusic:Bool = false` | 打开自定义子状态（自制暂停菜单等） |
| 166 | `pauseSound` | `tag:String` | 工具函数 |
| 167 | `playAnim` | `tag:String, name:String, ?forced:Bool = false, ?reve…` | 播放对应动画或音频 |
| 168 | `playMusic` | `sound:String, ?volume:Float = 1, ?loop:Bool = false` | 播放音乐（可循环、带淡入） |
| 169 | `playSound` | `sound:String, ?volume:Float = 1, ?tag:String = null,…` | 播放音效 |
| 170 | `precacheImage` | `image:String, ?allowGPU:Bool = true` | 工具函数 |
| 171 | `precacheMusic` | `name:String` | 工具函数 |
| 172 | `precacheSound` | `name:String` | 工具函数 |
| 173 | `removeFromGroup` | `group:String, ?index:Int = -1, ?tag:String = null, ?…` | 移除 / 取消对应对象或状态 |
| 174 | `removeHScript` | `hscriptFile:String, ?ignoreStops:Bool = false` | 移除 / 取消对应对象或状态 |
| 175 | `removeLuaScript` | `luaFile:String, ?ignoreStops:Bool = false` | 移除 / 取消对应对象或状态 |
| 176 | `removeLuaSprite` | `tag:String, ?destroy:Bool = true, ?group:Null<String…` | 移除并销毁精灵 |
| 177 | `removeLuaText` | `tag:String, ?destroy:Bool = true` | 移除 / 取消对应对象或状态 |
| 178 | `removeSpriteShader` | `obj:String` | 移除 / 取消对应对象或状态 |
| 179 | `removeVar` | `name:String` | 移除 / 取消对应对象或状态 |
| 180 | `restartSong` | `?skipTransition:Bool = false` | 工具函数 |
| 181 | `resumeSound` | `tag:String` | 工具函数 |
| 182 | `runHaxeCode` | `code:String, ?varsToBring:Dynamic = null, ?funcToRun…` | 执行 Haxe 代码（Psych 中作用域按脚本持久） |
| 183 | `runHaxeFunction` | `funcToRun:String, ?funcArgs:Null<Array<Dynamic>> = null` | 工具函数 |
| 184 | `runTimer` | `tag:String, ?time:Float = 1, ?loops:Int = 1` | 启动计时器，到点回调 |
| 185 | `saveFile` | `path:String, content:String, ?absolute:Bool = false` | 工具函数 |
| 186 | `scaleLuaSprite` | `tag:String, x:Float, y:Float` | 工具函数 |
| 187 | `scaleObject` | `tag:String, x:Float, y:Float, ?updateHitbox:Bool = true` | 缩放对象；null 表示不改该轴 |
| 188 | `screenCenter` | `tag:String, ?pos:Null<String> = 'xy'` | 工具函数 |
| 189 | `setAchievementScore` | `name:String, ?value:Float = 0, ?saveIfNotUnlocked:Bo…` | 设置对应属性 |
| 190 | `setActiveNotesCopyY` | `copyY:Bool, ?noteType:String = ''` | 设置对应属性 |
| 191 | `setBlendMode` | `tag:String, ?blend:Null<String> = ''` | 设置混合模式（add/multiply 等） |
| 192 | `setCameraFollowPoint` | `x:Float, y:Float` | 设置对应属性 |
| 193 | `setCameraScroll` | `x:Float, y:Float` | 设置对应属性 |
| 194 | `setCameraZoom` | `value:Float` | 设置镜头缩放 |
| 195 | `setCharacterX` | `type:String, value:Float` | 设置对应属性 |
| 196 | `setCharacterY` | `type:String, value:Float` | 设置对应属性 |
| 197 | `setDataFromSave` | `name:String, field:String, value:Dynamic` | 设置对应属性 |
| 198 | `setGraphicSize` | `tag:String, x:Float, y:Float = 0, ?updateHitbox:Bool…` | 设置对应属性 |
| 199 | `setHealth` | `value:Float` | 设置血量 |
| 200 | `setHealthBarColors` | `left:String, right:String` | 设置对应属性 |
| 201 | `setHits` | `value:Int = 0` | 设置对应属性 |
| 202 | `setLuaSpriteCamera` | `tag:String, camera:String = ''` | 设置对应属性 |
| 203 | `setLuaSpriteScrollFactor` | `tag:String, scrollX:Float, scrollY:Float` | 设置对应属性 |
| 204 | `setMisses` | `value:Int = 0` | 设置对应属性 |
| 205 | `setModSetting` | `saveTag:String, value:Dynamic, ?modName:String = null` | 设置对应属性 |
| 206 | `setObjectCamera` | `tag:String, ?camera:Null<String> = 'game'` | 指定对象跟随 game / hud 相机 |
| 207 | `setObjectOrder` | `tag:String, position:Int, ?group:String = null` | 设定绘制层级；mod 用它把遮罩压在角色后/前 |
| 208 | `setOnHScript` | `varName:String, arg:Dynamic, ?ignoreSelf:Bool = fals…` | 设置对应属性 |
| 209 | `setOnLuas` | `varName:String, arg:Dynamic, ?ignoreSelf:Bool = fals…` | 设置对应属性 |
| 210 | `setOnScripts` | `varName:String, arg:Dynamic, ?ignoreSelf:Bool = fals…` | 设置对应属性 |
| 211 | `setProperty` | `path:String, value:Dynamic, ?allowMaps:Bool = false,…` | 写入任意对象字段 |
| 212 | `setPropertyFromClass` | `className:String, path:String, value:Dynamic, ?allow…` | 写入 Haxe 类静态字段 |
| 213 | `setPropertyFromGroup` | `group:String, index:Int, variable:String, value:Dyna…` | 按下标写入组内成员字段 |
| 214 | `setPropertyLuaSprite` | `tag:String, variable:String, value:Dynamic` | 设置对应属性 |
| 215 | `setRatingFC` | `value:String` | 设置对应属性 |
| 216 | `setRatingName` | `value:String` | 设置对应属性 |
| 217 | `setRatingPercent` | `value:Float` | 设置对应属性 |
| 218 | `setScore` | `value:Int = 0` | 设置对应属性 |
| 219 | `setScrollFactor` | `tag:String, scrollX:Float, scrollY:Float` | 设置视差系数；0 表示不随镜头移动 |
| 220 | `setShaderBool` | `obj:String, prop:String, value:Bool` | 设置对应属性 |
| 221 | `setShaderBoolArray` | `obj:String, prop:String, values:Array<Bool>` | 设置对应属性 |
| 222 | `setShaderFloat` | `obj:String, prop:String, value:Float` | 设置对应属性 |
| 223 | `setShaderFloatArray` | `obj:String, prop:String, values:Array<Float>` | 设置对应属性 |
| 224 | `setShaderInt` | `obj:String, prop:String, value:Int` | 设置对应属性 |
| 225 | `setShaderIntArray` | `obj:String, prop:String, values:Array<Int>` | 设置对应属性 |
| 226 | `setShaderSampler2D` | `obj:String, prop:String, bitmapDataPath:String` | 设置对应属性 |
| 227 | `setSoundPitch` | `tag:Null<String>, value:Float, ?doPause:Bool = false` | 设置对应属性 |
| 228 | `setSoundTime` | `tag:Null<String>, value:Float` | 设置对应属性 |
| 229 | `setSoundVolume` | `tag:Null<String>, value:Float` | 设置音量 |
| 230 | `setSpriteShader` | `obj:String, shader:String` | 给精灵挂着色器实现色相/饱和度等效果 |
| 231 | `setTextAlignment` | `tag:String, align:String` | 设置对齐方式 |
| 232 | `setTextAutoSize` | `tag:String, value:Bool` | 设置对应属性 |
| 233 | `setTextBorder` | `tag:String, size:Float, color:String, ?style:String …` | 设置描边粗细/颜色/样式 |
| 234 | `setTextColor` | `tag:String, color:String` | 设置文字颜色 |
| 235 | `setTextFont` | `tag:String, font:String` | 设置字体 |
| 236 | `setTextHeight` | `tag:String, height:Float` | 设置对应属性 |
| 237 | `setTextItalic` | `tag:String, italic:Bool` | 设置对应属性 |
| 238 | `setTextSize` | `tag:String, size:Int` | 设置字号 |
| 239 | `setTextString` | `tag:String, value:Dynamic` | 设置文本内容 |
| 240 | `setTextWidth` | `tag:String, width:Float` | 设置对应属性 |
| 241 | `setTextWordWrap` | `tag:String, wrap:Bool` | 设置对应属性 |
| 242 | `setTimeBarColors` | `left:String, right:String` | 设置对应属性 |
| 243 | `setVar` | `name:String, value:Dynamic` | 把 Lua 变量注入 runHaxeCode 的作用域 |
| 244 | `showNotification` | `title:String, ?text:String = '', ?kind:String = 'inf…` | 工具函数 |
| 245 | `showPopUp` | `name:String, ?description:String = '', ?icon:String …` | 工具函数 |
| 246 | `soundFadeCancel` | `?tag:Null<String> = ''` | 工具函数 |
| 247 | `soundFadeIn` | `tag:Null<String>, duration:Float, fromValue:Float = …` | 工具函数 |
| 248 | `soundFadeOut` | `tag:Null<String>, duration:Float, toValue:Float = 0` | 工具函数 |
| 249 | `startCountdown` | `` | 开启对应状态或流程 |
| 250 | `startDialogue` | `dialogueFile:String, ?music:String = null` | 开启对应状态或流程 |
| 251 | `startTween` | `tag:String, vars:String, values:Any = null, duration…` | 开启对应状态或流程 |
| 252 | `startVideo` | `videoFile:String, ?canSkip:Bool = true, ?forMidSong:…` | 开启对应状态或流程 |
| 253 | `stopSound` | `tag:String` | 工具函数 |
| 254 | `stringEndsWith` | `str:String, end:String` | 工具函数 |
| 255 | `stringSplit` | `str:String, split:String` | 工具函数 |
| 256 | `stringStartsWith` | `str:String, start:String` | 判断字符串前缀 |
| 257 | `stringTrim` | `str:String` | 工具函数 |
| 258 | `triggerEvent` | `name:String, ?value1:String = '', ?value2:String = ''` | 工具函数 |
| 259 | `unlockAchievement` | `name:String` | 工具函数 |
| 260 | `updateHitbox` | `tag:String` | 工具函数 |
| 261 | `updateHitboxFromGroup` | `group:String, index:Int` | 工具函数 |
| 262 | `updateScoreText` | `` | 工具函数 |

## 与 Psych 0.6.3 的差异

缺失见 `lua_api_table.md` 附表；核心结论：覆盖率已超额，`runHaxeCode` 的**作用域语义**才是阻塞点。

