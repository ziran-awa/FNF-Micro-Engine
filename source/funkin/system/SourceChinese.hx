package funkin.system;

#if sys
import sys.FileSystem;
#end

/**
 * Psych / Codename 源码运行时的中文词库。
 *
 * 内容与源 source 保持一一对应：
 * - Psych 直接读取它自己的 `assets/shared/language/Chinese/**\/*.lang`（`key => 中文`），
 *   因此源语言文件更新后这里自动跟着变；
 * - Codename 用它的翻译 ID（`mainMenu.commit` / `optionsTree.*` / `pause.*` 等）做映射，
 *   源字符串仍取源 XML，缺失时才回退英文；
 * - 所有 UI 文案统一走这里返回，供两个运行时的 Language / TranslationUtil 调用。
 */
class SourceChinese
{
  static var loaded:Bool = false;
  static var psychLang:Map<String, String> = new Map();
  static var exact:Map<String, String> = new Map();
  static var cneIds:Map<String, String> = new Map();

  public static function ensureLoaded():Void
  {
    if (loaded) return;
    loaded = true;

    initExact();
    initCneIds();
    loadPsychLanguageFiles();
  }

  static function addExact(from:String, to:String):Void
  {
    if (from == null || from.length == 0) return;
    exact.set(from.trim().toLowerCase(), to);
  }

  static function initExact():Void
  {
    // 主菜单 / 通用按钮
    addExact('story mode', '故事模式');
    addExact('story_mode', '故事模式');
    addExact('freeplay', '自由模式');
    addExact('mods', '模组');
    addExact('credits', '制作名单');
    addExact('achievements', '成就');
    addExact('options', '设置');
    addExact('donate', '赞助');
    addExact('back', '返回');
    addExact('ok', '确定');
    addExact('cancel', '取消');
    addExact('yes', '是');
    addExact('no', '否');
    addExact('save', '保存');
    addExact('close', '关闭');
    addExact('play', '开始');
    addExact('continue', '继续');
    addExact('select', '选择');
    addExact('loading...', '加载中……');
    addExact('loading', '加载中');
    addExact('press enter to begin', '按 Enter 开始');
    addExact('you have to enable developer mode in the miscellaneous settings!', '你需要在其他设置中启用开发者模式！');

    // 选项常见名称（Psych / Codename 通用）
    addExact('framerate', '帧率上限');
    addExact('downscroll', '下落式');
    addExact('ghost tapping', '幽灵点击');
    addExact('centered strumlines', '居中轨道');
    addExact('naughtyness', '低俗内容');
    addExact('camera zoom on beat', '节拍镜头缩放');
    addExact('auto pause', '自动暂停');
    addExact('music volume', '音乐音量');
    addExact('sfx volume', '音效音量');
    addExact('song offset', '歌曲偏移');
    addExact('antialiasing', '抗锯齿');
    addExact('low memory mode', '低内存模式');
    addExact('gameplay shaders', '游戏着色器');
    addExact('vram-only sprites', '显存独占贴图');
    addExact('flashing menu', '闪烁菜单');
    addExact('fps counter', 'FPS 计数器');
    addExact('discord rpc', 'Discord 状态');
    addExact('colored healthbar', '彩色血条');

    // Psych 暂停/练习/编辑器菜单
    addExact('resume', '继续游戏');
    addExact('restart song', '重新开始');
    addExact('change difficulty', '更改难度');
    addExact('exit to menu', '退出到菜单');
    addExact('leave charting mode', '退出谱面编辑模式');
    addExact('skip time', '跳过时间');
    addExact('end song', '结束歌曲');
    addExact('toggle practice mode', '切换练习模式');
    addExact('toggle botplay', '切换自动游玩');
    addExact('practice mode', '练习模式');
    addExact('charting mode', '谱面编辑模式');
    addExact('blueballed', '死亡次数：{1}');
    addExact('blueballed: {1}', '死亡次数：{1}');
    addExact('freeplay_tip', '按 SPACE 试听歌曲 / 按 CTRL 打开玩法修改菜单 / 按 RESET 重置分数与准确率。');
    addExact('personal_best', '个人最佳：{1} ({2}%)');
    addExact('week_score', '本周得分：{1}');
    addExact('reset_score', '重置以下歌曲的分数：');
    addExact('reset_achievement', '重置成就：');
    addExact('options_controls', '键位');
    addExact('options_gameplay', '玩法');
    addExact('options_appearance', '外观');
    addExact('options_audio', '音频');
    addExact('options_graphics', '图形');
    addExact('options_ui', '界面');
    addExact('options_visuals', '视觉');
    addExact('options_difficulty', '难度');
    addExact('options_misc', '其他');
    addExact('controls_rebinding', '正在重新绑定 {1}');
    addExact('controls_rebinding2', '按住 ESC 取消\n按住 Backspace 清除');
  }

  static function initCneIds():Void
  {
    cneIds.set('mainMenu.commit', '提交：{0} ({1})');
    cneIds.set('mainMenu.openMods', '[{0}] 打开模组菜单');

    cneIds.set('game.score', '分数：{0}');
    cneIds.set('game.misses', '失误：{0}');
    cneIds.set('game.comboBreaks', '断连：{0}');
    cneIds.set('game.accuracy', '准确率：{0} - {1}');
    cneIds.set('game.combo', '连击：{0}');

    cneIds.set('story.score', '本周得分：{0}');
    cneIds.set('story.tracks', '曲目列表');

    cneIds.set('freeplay.score', '个人最佳：{0}');
    cneIds.set('freeplay.solo', '单人');
    cneIds.set('freeplay.opponentMode', '对手模式');
    cneIds.set('freeplay.coopMode', '合作模式');
    cneIds.set('freeplay.coopModeSwitched', '合作模式（切换）');

    cneIds.set('pause.resume', '继续游戏');
    cneIds.set('pause.restartSong', '重新开始');
    cneIds.set('pause.changeControls', '更改键位');
    cneIds.set('pause.changeOptions', '更改设置');
    cneIds.set('pause.exitToMenu', '退出到菜单');
    cneIds.set('pause.exitToCharter', '退出到谱面编辑器');
    cneIds.set('pause.resumeCutscene', '继续过场');
    cneIds.set('pause.skipCutscene', '跳过过场');
    cneIds.set('pause.restartCutscene', '重开过场');
    cneIds.set('pause.deathCounter', '死亡次数：{0}');
    cneIds.set('pause.coopMode', '合作模式');
    cneIds.set('pause.opponentMode', '对手模式');

    cneIds.set('mods.disableMods', '禁用模组');
    cneIds.set('mods.modsTitle', '选择模组');
    cneIds.set('mods.addonsTitle', '切换附加内容');
    cneIds.set('mods.addonsChanged', '切换附加内容后请选择模组应用更改。');

    cneIds.set('credits.name', '制作名单');
    cneIds.set('credits.madePossible', '让这一切成为可能的人们！');
    cneIds.set('credits.selectCodename', '查看 Codename 引擎的全部贡献者！');
    cneIds.set('credits.selectBase', '打开原版游戏的 itch.io 页面进行赞助！');
    cneIds.set('credits.mainDev', ' *- 核心开发团队成员！*');
    cneIds.set('credits.totalContributions', '总贡献：~{0}~ / *{1}* (~{2}%~) - 选择打开 GitHub 主页');
    cneIds.set('credits.downloadingList', '正在下载名单……');
    cneIds.set('credits.allContributors', '引擎的全部贡献者！按 RESET 刷新名单（每 2 分钟一次）。');

    cneIds.set('diff.easy', '简单');
    cneIds.set('diff.normal', '普通');
    cneIds.set('diff.hard', '困难');
    cneIds.set('diff.erect', 'Erect');
    cneIds.set('diff.nightmare', '噩梦');

    cneIds.set('updateAvailable.title', '发现新版本');
    cneIds.set('updateAvailable.install', '安装');
    cneIds.set('updateAvailable.skip', '跳过');
    cneIds.set('updateScreen.general-1', '正在准备更新安装……');
    cneIds.set('updateScreen.part-1', '创建安装目录并清理旧更新文件……');
    cneIds.set('updateScreen.general-2', '正在下载更新资源……');
    cneIds.set('updateScreen.part-2', '正在下载文件 {0}');
    cneIds.set('updateScreen.general-3', '正在下载新引擎可执行文件……');
    cneIds.set('updateScreen.part-3', '正在下载 {0}');
    cneIds.set('updateScreen.general-4', '正在安装新文件……');
    cneIds.set('updateScreen.part-4', '正在安装 {0}');

    // Options.xml 的分类与主要选项名
    cneIds.set('optionsMenu.desc-missing', '没有描述');
    cneIds.set('optionsMenu.advanced', '高级');
    cneIds.set('optionsMenu.header.title', '设置菜单');
    cneIds.set('optionsMenu.header.desc', '选择一个分类继续。');
    cneIds.set('optionsTree.controls-name', '键位');
    cneIds.set('optionsTree.controls-desc', '更改玩家 1 和玩家 2 的操作键位！');
    cneIds.set('optionsTree.gameplay-name', '玩法');
    cneIds.set('optionsTree.gameplay-desc', '更改下落式、滚动速度、低俗内容等玩法选项。');
    cneIds.set('optionsTree.gameplay.advanced-desc', '更改更多高级选项，例如音频流式加载……');
    cneIds.set('optionsTree.appearance-name', '外观');
    cneIds.set('optionsTree.appearance-desc', '更改闪烁菜单等外观选项。');
    cneIds.set('optionsTree.appearance.advanced-desc', '更改显存独占贴图、抗锯齿、着色器等高级选项。');
    cneIds.set('optionsTree.language-name', '语言');
    cneIds.set('optionsTree.language-desc', '更改引擎使用的语言。');
    cneIds.set('optionsTree.miscellaneous-name', '其他');
    cneIds.set('optionsTree.miscellaneous-desc', '重置存档或引擎设置。');
    cneIds.set('optionsTree.debug-name', '调试选项');
    cneIds.set('optionsTree.debug-desc', '开发者模式的调试选项。');

    cneIds.set('AppearanceOptions.framerate-name', '帧率上限');
    cneIds.set('AppearanceOptions.framerate-desc', '字面意思，应该不用多解释。');
    cneIds.set('AppearanceOptions.framerate-unlimited', '无限制');
    cneIds.set('AppearanceOptions.fpsCounter-name', 'FPS 计数器');
    cneIds.set('AppearanceOptions.fpsCounter-desc', '启用后在左上角显示帧率与内存占用。');
    cneIds.set('AppearanceOptions.fpsAdvanced-name', '更多选项');
    cneIds.set('AppearanceOptions.fpsAdvanced-desc', '选择 FPS 计数器上显示的调试信息类别。');
    cneIds.set('AppearanceOptions.flashingMenu-name', '闪烁菜单');
    cneIds.set('AppearanceOptions.flashingMenu-desc', '取消勾选后，在主菜单选择选项时不会闪烁，其他闪烁也会变慢。');
    cneIds.set('AppearanceOptions.colorHealthBar-name', '彩色血条');
    cneIds.set('AppearanceOptions.colorHealthBar-desc', '取消勾选后使用原版第 6 周的红绿血条。');
    cneIds.set('AppearanceOptions.discordRPC-name', 'Discord 状态');
    cneIds.set('AppearanceOptions.discordRPC-desc', '取消勾选后不会在 Discord 的「正在玩」中显示 Codename Engine。');
    cneIds.set('AppearanceOptions.Advanced.quality-name', '画质');
    cneIds.set('AppearanceOptions.Advanced.quality-low', '低');
    cneIds.set('AppearanceOptions.Advanced.quality-high', '高');
    cneIds.set('AppearanceOptions.Advanced.quality-custom', '自定义');
    cneIds.set('AppearanceOptions.Advanced.antialiasing-name', '抗锯齿');
    cneIds.set('AppearanceOptions.Advanced.antialiasing-desc', '取消勾选后禁用所有精灵的抗锯齿，可提升性能。');
    cneIds.set('AppearanceOptions.Advanced.lowMemoryMode-name', '低内存模式');
    cneIds.set('AppearanceOptions.Advanced.lowMemoryMode-desc', '启用后禁用部分舞台背景元素以减少内存占用。');
    cneIds.set('AppearanceOptions.Advanced.gameplayShaders-name', '游戏着色器');
    cneIds.set('AppearanceOptions.Advanced.gameplayShaders-desc', '取消勾选后不加载游玩时的着色器特效，适合性能较弱的设备。');
    cneIds.set('AppearanceOptions.Advanced.gpuOnlyBitmaps-name', '显存独占贴图');
    cneIds.set('AppearanceOptions.Advanced.gpuOnlyBitmaps-desc', '启用后贴图只存放在显存中，可释放大量内存（实验性）。');

    cneIds.set('GameplayOptions.downscroll-name', '下落式');
    cneIds.set('GameplayOptions.downscroll-desc', '启用后音符会从上往下掉落，而不是从下往上。');
    cneIds.set('GameplayOptions.ghostTapping-name', '幽灵点击');
    cneIds.set('GameplayOptions.ghostTapping-desc', '取消勾选后，在空轨道上按键会被判定为失误。');
    cneIds.set('GameplayOptions.centeredFields-name', '居中轨道');
    cneIds.set('GameplayOptions.centeredFields-desc', '启用后只显示可操作的轨道并水平居中（也称 Middlescroll）。');
    cneIds.set('GameplayOptions.naughtyness-name', '低俗内容');
    cneIds.set('GameplayOptions.naughtyness-desc', '取消勾选后会和谐第 7 周过场等低俗内容。');
    cneIds.set('GameplayOptions.camZoomOnBeat-name', '节拍镜头缩放');
    cneIds.set('GameplayOptions.camZoomOnBeat-desc', '取消勾选后镜头不再每 4 拍拉近一次。');
    cneIds.set('GameplayOptions.autoPause-name', '自动暂停');
    cneIds.set('GameplayOptions.autoPause-desc', '启用后切换窗口会自动暂停游戏。');
    cneIds.set('GameplayOptions.volumeMusic-name', '音乐音量');
    cneIds.set('GameplayOptions.volumeMusic-desc', '只调整音乐的音量。');
    cneIds.set('GameplayOptions.volumeSFX-name', '音效音量');
    cneIds.set('GameplayOptions.volumeSFX-desc', '只调整音效的音量。');
    cneIds.set('GameplayOptions.songOffset-name', '歌曲偏移');
    cneIds.set('GameplayOptions.songOffset-desc', '调整歌曲开始时应用的偏移量。');

    cneIds.set('KeybindsOptions.left', '左');
    cneIds.set('KeybindsOptions.down', '下');
    cneIds.set('KeybindsOptions.up', '上');
    cneIds.set('KeybindsOptions.right', '右');
    cneIds.set('KeybindsOptions.category.notes', '音符');
    cneIds.set('KeybindsOptions.category.ui', '界面');
    cneIds.set('KeybindsOptions.ui.accept', '确认');
    cneIds.set('KeybindsOptions.ui.back', '返回');
    cneIds.set('KeybindsOptions.ui.reset', '重置');
    cneIds.set('KeybindsOptions.ui.pause', '暂停');
    cneIds.set('KeybindsOptions.ui.changeMode', '切换模式');
    cneIds.set('KeybindsOptions.category.engine', '引擎');
    cneIds.set('KeybindsOptions.engine.switchMod', '切换模组');
    cneIds.set('KeybindsOptions.engine.fpsCounter', 'FPS 计数器');
    cneIds.set('KeybindsOptions.category.volume', '音量');
    cneIds.set('KeybindsOptions.volume.up', '增大');
    cneIds.set('KeybindsOptions.volume.down', '减小');
    cneIds.set('KeybindsOptions.volume.mute', '静音');
    cneIds.set('KeybindsOptions.category.developer', '开发者');
    cneIds.set('KeybindsOptions.developer.devMenus', '开发者菜单');
    cneIds.set('KeybindsOptions.developer.openConsole', '打开控制台');
    cneIds.set('KeybindsOptions.developer.reloadState', '重载状态');
    cneIds.set('KeybindsOptions.developer.openInspector', '打开检查器');
  }

  /** 读取 Psych 自带的中文 `.lang` 文件（key => 中文）。 */
  static function loadPsychLanguageFiles():Void
  {
    #if sys
    try
    {
      final cwd:String = Sys.getCwd();
      final exeDir:String = haxe.io.Path.directory(Sys.programPath());
      final roots:Array<String> = [
        haxe.io.Path.join([cwd, 'assets', 'shared', 'language', 'Chinese']),
        haxe.io.Path.join([cwd, 'Psych', 'assets', 'shared', 'language', 'Chinese']),
        haxe.io.Path.join([exeDir, 'Psych', 'assets', 'shared', 'language', 'Chinese']),
        haxe.io.Path.join([exeDir, 'assets', 'shared', 'language', 'Chinese'])
      ];
      for (dir in roots)
      {
        if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) continue;
        loadLangDir(dir);
      }
    }
    catch (e:Dynamic) {}
    #end
  }

  #if sys
  static function loadLangDir(dir:String):Void
  {
    try
    {
      for (name in FileSystem.readDirectory(dir))
      {
        final full:String = haxe.io.Path.join([dir, name]);
        if (FileSystem.isDirectory(full))
        {
          loadLangDir(full);
          continue;
        }
        if (!name.toLowerCase().endsWith('.lang')) continue;

        final content:String = sys.io.File.getContent(full);
        for (rawLine in content.split('\n'))
        {
          final line:String = StringTools.trim(rawLine);
          if (line.length == 0 || line.startsWith('//') || line.startsWith('#')) continue;
          final sep:Int = line.indexOf('=>');
          if (sep <= 0) continue;
          final key:String = StringTools.trim(line.substr(0, sep)).toLowerCase();
          final value:String = StringTools.trim(line.substr(sep + 2));
          if (key.length > 0 && value.length > 0 && !psychLang.exists(key)) psychLang.set(key, value);
        }
      }
    }
    catch (e:Dynamic) {}
  }
  #end

  static function formatTemplate(template:String, values:Array<Dynamic>):String
  {
    if (template == null) return '';
    if (values != null)
    {
      for (i in 0...values.length)
      {
        final v:String = values[i] == null ? '' : Std.string(values[i]);
        template = StringTools.replace(template, '{${i + 1}}', v);
        template = StringTools.replace(template, '{${i}}', v);
      }
    }
    return template;
  }

  /** Psych `backend.Language.getPhrase` 的中文覆盖。 */
  public static function translatePsych(key:String, current:String, defaultPhrase:String, ?values:Array<Dynamic>):String
  {
    ensureLoaded();
    if (key != null)
    {
      final k:String = key.toLowerCase();
      if (psychLang.exists(k))
      {
        final value:String = psychLang.get(k);
        if (value.indexOf('{') >= 0 && values != null)
          return formatTemplate(value, values);
        return value;
      }
      if (exact.exists(k))
      {
        final value:String = exact.get(k);
        return values != null ? formatTemplate(value, values) : value;
      }
    }
    if (current != null)
    {
      final lower:String = StringTools.trim(current).toLowerCase();
      if (exact.exists(lower)) return exact.get(lower);
    }
    if (defaultPhrase != null)
    {
      final lower:String = StringTools.trim(defaultPhrase).toLowerCase();
      if (exact.exists(lower)) return exact.get(lower);
    }
    return current;
  }

  /** Codename `TranslationUtil.get` 的中文覆盖（按翻译 ID，保留源占位符参数）。 */
  public static function translateCne(id:String, current:String):String
  {
    ensureLoaded();
    if (id != null && cneIds.exists(id)) return cneIds.get(id);
    if (current != null)
    {
      final lower:String = StringTools.trim(current).toLowerCase();
      if (exact.exists(lower)) return exact.get(lower);
    }
    return current;
  }

  /** 菜单项 / 选项字符串的通用中文映射（优先精确匹配，再按内置 key 表）。 */
  public static function translateText(text:String):String
  {
    ensureLoaded();
    if (text == null) return '';
    final lower:String = StringTools.trim(text).toLowerCase();
    if (exact.exists(lower)) return exact.get(lower);
    if (psychLang.exists(lower)) return psychLang.get(lower);
    return text;
  }
}
