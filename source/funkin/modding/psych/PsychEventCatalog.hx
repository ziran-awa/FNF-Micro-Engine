package funkin.modding.psych;

import funkin.data.event.SongEventSchema;
import funkin.data.song.SongData.SongEventData;

/**
 * Psych Engine 的**事件名目录**，给铺面编辑器用。
 *
 * Psych 的事件和 V-Slice 是两种东西：
 *
 * | | V-Slice | Psych |
 * |---|---|---|
 * | 形状 | `{t, e: 'ZoomCamera', v: {zoom: 1.1}}` | `[t, [['Zoom Camera', '1.1', '0.02']]]` |
 * | 名字 | 引擎里一个事件类（`SongEventRegistry`） | 字符串，`triggerEvent` 的 switch 认它 |
 * | 参数 | 具名字段 | 只有 `value1` / `value2` 两个字符串 |
 *
 * 所以编辑器打开 Psych 谱面时不能只列 `SongEventRegistry` 里的 id：那些名字一个都对不上，
 * 事件工具箱会直接抛 `not in dropdown`，选中的事件也没 schema 可画表单。
 *
 * 这个类补的就是缺的那一半：
 * 1. {@link BUILTIN_EVENTS} —— `source-p/states/editors/ChartingState.hx` 的 `defaultEvents`，
 *    也就是 Psych 官方编辑器的整张事件表；编辑 Psych 谱面时下拉里**只**出这些名字；
 * 2. {@link customEvents} —— 已启用模组 `custom_events/*.lua` 的文件名（Psych 把自定义事件
 *    做成同名脚本，事件名就是脚本名）；
 * 3. {@link schema} —— 给这些名字合成一份只有 `value1` / `value2` 两个文本框的 schema，
 *    事件工具箱拿它就能画出表单，写回去的形状和导入时一致。
 *
 * @see source-p/states/editors/ChartingState.hx `defaultEvents`
 * @see source-p/states/PlayState.hx `triggerEvent`
 * @see funkin.modding.psych.PsychEventBridge 运行时把名字翻译成 V-Slice 事件
 */
@:nullSafety
class PsychEventCatalog
{
  /**
   * Psych 官方引擎的事件名，逐条照抄 `source-p/states/editors/ChartingState.hx` 的
   * `defaultEvents`（那个数组的第 0 项是空事件 "Nothing"，编辑器里没有意义，跳过）。
   *
   * **这是编辑 Psych 谱面时唯一可选的事件表。** 顺序不重要（下拉按下拉字母序排），
   * 但**大小写必须和 Psych 一致** —— 谱面里存的是字符串，`PsychEventBridge` 虽然大小写不敏感，
   * 但编辑器要保持原样，免得作者在两边看到两种写法。
   *
   * 不在这张表里的事件名（`Zoom Camera` / `Hide HUD` 这类其它引擎的写法）运行时仍然认
   * （见 {@link PsychEventBridge}），但**不会**出现在下拉里 —— 写进 Psych 谱面的事件必须是
   * 官方引擎认得的名字，否则打开 Psych 就什么都不发生。
   */
  public static final BUILTIN_EVENTS:Array<String> = [
    'Dadbattle Spotlight',
    'Hey!',
    'Set GF Speed',
    'Philly Glow',
    'Kill Henchmen',
    'Add Camera Zoom',
    'BG Freaks Expression',
    'Trigger BG Ghouls',
    'Play Animation',
    'Camera Follow Pos',
    'Alt Idle Animation',
    'Screen Shake',
    'Change Character',
    'Change Scroll Speed',
    'Set Property',
    'Play Sound'
  ];

  /**
   * 内置事件的**简述**，给事件工具箱显示。
   *
   * 这份文案对齐 `source-p/states/editors/ChartingState.hx` 的 `defaultEvents`
   * （那个数组的第二项就是 Psych 编辑器里显示的说明）。模组自己的
   * `custom_events/<名字>.txt` 优先于这里的任何一条 —— 见 {@link describe}。
   *
   * 注意：这是**静态表**，不能放 `L10n.t()`（类初始化时语言还没定，见项目记忆里的 `static final` 坑）。
   */
  static final BUILTIN_DESCRIPTIONS:Map<String, String> = [
    'Hey!' => '播放 Bopeebo 的 hey 动画。\n值 1：BF / GF（留空 = 两人都做）\n值 2：动画时长（留空 = 0.6 秒）',
    'Set GF Speed' => '设置女友点头速度。\n值 1：1 = 正常，2 = 1/2 速，4 = 1/4 速（必须是整数）',
    'Dadbattle Spotlight' => 'Dad Battle 的聚光灯。\n值 1：0 = 关，1 = 开，2 = 对准 Dad，3 = 对准 BF',
    'Philly Glow' => '第三周的霓虹灯。\n值 1：0 / 1 / 2 = 关 / 开 / 重置渐变',
    'Kill Henchmen' => '清掉舞台上的打手（Mom 的歌用）',
    'Add Camera Zoom' => '镜头缩放叠加。\n值 1：摄像机增量（默认 0.015）\n值 2：HUD 增量（默认 0.03）',
    'BG Freaks Expression' => 'school 舞台的观众表情',
    'Trigger BG Ghouls' => 'schoolEvil 舞台的僵尸出场',
    'Play Animation' => '让角色播一次动画，播完回 idle。\n值 1：动画名\n值 2：角色（Dad / BF / GF）',
    'Camera Follow Pos' => '把镜头跟随点移到指定位置。\n值 1：X\n值 2：Y\n两个都留空 = 恢复正常跟随',
    'Alt Idle Animation' => '给 idle 动画加后缀。\n值 1：角色（Dad / BF / GF）\n值 2：后缀（例如 -alt，留空 = 关闭）',
    'Screen Shake' => '屏幕震动。\n值 1：摄像机（"时长, 强度"，例如 "1, 0.05"）\n值 2：HUD',
    'Change Character' => '换角色。\n值 1：位置（Dad / BF / GF）\n值 2：新角色名',
    'Change Scroll Speed' => '变速。\n值 1：倍率（1 = 不变）\n值 2：过渡时长（秒）',
    'Set Property' => '改一个变量。\n值 1：变量名\n值 2：新值',
    'Play Sound' => '播一个音效。\n值 1：文件名\n值 2：音量（0 ~ 1，默认 1）',
    'Zoom Camera' => '缩放镜头。\n值 1：缩放值（1 = 原大小）',
    'Focus Camera' => '把镜头对准某个角色。\n值 1：角色 / 位置',
    'Set Cam Zoom' => '直接设置摄像机与 HUD 的缩放。\n值 1：摄像机缩放\n值 2：HUD 缩放',
    'Set Cam Speed' => '设置镜头跟随速度。\n值 1：速度倍率；写 instant 会立刻贴到位',
    'Change Camera Bop' => '设置镜头随节拍缩放（bop）的幅度。\n值 1：摄像机幅度\n值 2：HUD 幅度',
    'Hide HUD' => '隐藏 / 显示 HUD。\n值 1：0 = 显示，1 = 隐藏',
    'Health Drain' => '持续掉血。\n值 1：每秒掉的血量（正数 = 掉血）'
  ];

  /**
   * 事件说明文字，给事件工具箱显示（对齐 `source-nf` 编辑器的「下拉 + 一段说明」）。
   *
   * 顺序和 Psych 自己的习惯一致：先看模组有没有 `custom_events/<名字>.txt`（Psych 的约定就是
   * 「脚本 + 同名 txt 文档」，作者写在那里的说明比任何内置文案都准），没有再回落到
   * {@link BUILTIN_DESCRIPTIONS}。两个都没有就返回 `null`（工具箱显示空行，不报错）。
   */
  public static function describe(name:Null<String>):Null<String>
  {
    if (name == null) return null;

    final trimmed:String = StringTools.trim(name);
    if (trimmed.length == 0) return null;

    // 事件工具箱每次 `refresh()` 都会问一次说明；`readModDescription()` 里面是「遍历所有模组的
    // 脚本清单 + 可能读一次 .txt」，不缓存的话每次刷新都在做磁盘 IO（编辑器卡顿的来源之一）。
    // 空结果也缓存（存成空串），否则不存在的说明每帧都要重新扫一遍盘。
    final cacheKey:String = trimmed.toLowerCase();
    final cached:Null<String> = descriptionCache.get(cacheKey);
    if (cached != null) return cached.length == 0 ? null : cached;

    final text:Null<String> = resolveDescription(trimmed);
    descriptionCache.set(cacheKey, text == null ? '' : text);
    return text;
  }

  /**
   * `describe()` 的实际查找逻辑，结果由 {@link describe} 缓存。
   */
  static function resolveDescription(trimmed:String):Null<String>
  {
    #if sys
    final fromMod:Null<String> = readModDescription(trimmed);
    if (fromMod != null && fromMod.length > 0) return fromMod;
    #end

    final exact:Null<String> = BUILTIN_DESCRIPTIONS.get(trimmed);
    if (exact != null) return exact;

    // 大小写不敏感兜底：手改过的谱面里大小写常常和文档对不上。
    final wanted:String = trimmed.toLowerCase();
    for (key => text in BUILTIN_DESCRIPTIONS)
    {
      if (key.toLowerCase() == wanted) return text;
    }

    return null;
  }

  /** 事件说明缓存（键是小写事件名，空串表示"查过、没有说明"）。 */
  static final descriptionCache:Map<String, String> = [];

  #if sys
  /**
   * 读模组里跟事件同名的 `.txt`（`custom_events/<名字>.txt`）。
   *
   * 用 `PsychLuaScriptIndex` 的清单定位就够了：它已经把每个已启用模组的 `custom_events/`
   * 扫过一遍，`entry.path` 就是绝对路径，同目录的 `.txt` 直接拼。
   */
  static function readModDescription(name:String):Null<String>
  {
    final wanted:String = name.toLowerCase();

    for (entry in PsychLuaScriptIndex.list())
    {
      if (entry == null || entry.relative == null || entry.path == null) continue;
      if (!StringTools.startsWith(entry.relative, 'custom_events/')) continue;

      final fileName:String = entry.name == null ? '' : entry.name;
      if (!StringTools.endsWith(fileName.toLowerCase(), '.lua')) continue;

      final base:String = StringTools.trim(fileName.substr(0, fileName.length - 4));
      if (base.toLowerCase() != wanted) continue;

      final txtPath:String = haxe.io.Path.join([haxe.io.Path.directory(entry.path), '$base.txt']);
      if (!sys.FileSystem.exists(txtPath)) continue;

      try
      {
        final text:Null<String> = sys.io.File.getContent(txtPath);
        if (text == null) continue;

        // Psych 的 .txt 常是 CRLF + 制表符，直接显示会带一堆竖线空白。
        final cleaned:String = text.split('\r').join('').split('\t').join('  ').trim();
        if (cleaned.length == 0) continue;
        return cleaned;
      }
      catch (e:Dynamic)
      {
        // 读不了就当没有说明，不该因为它让整个面板报错。
      }
    }

    return null;
  }
  #end

  /**
   * 两字段 schema 的缓存。`getSchema()` 会被编辑器每帧问一次，没必要每次新建。
   */
  static var cachedSchema:Null<SongEventSchema> = null;

  /**
   * 自定义事件名缓存（`custom_events/*.lua` 的文件名）。
   *
   * 扫一次盘要遍历所有已启用模组，编辑器开着的时候模组不会变，
   * 改完文件夹用 {@link refresh} 清掉即可。
   */
  static var cachedCustom:Null<Array<String>> = null;

  /**
   * 名字是不是 Psych 自己实现的事件（大小写不敏感）。
   */
  public static function isBuiltin(name:Null<String>):Bool
  {
    if (name == null) return false;
    final wanted:String = StringTools.trim(name).toLowerCase();
    if (wanted.length == 0) return false;

    for (event in BUILTIN_EVENTS)
    {
      if (event.toLowerCase() == wanted) return true;
    }

    return false;
  }

  /**
   * 模组自定义事件名：`custom_events/<name>.lua` 的 `<name>`。
   *
   * 只扫 `custom_events/` 一棵目录（Psych 的 `PsychLuaScriptIndex` 已经把各引擎的脚本位置
   * 都收在一份清单里，这里只是按目录前缀筛出来）。名字去重、排序，并且**排除**与内置同名的，
   * 否则下拉里会出现两条一模一样的。
   */
  public static function customEvents(refresh:Bool = false):Array<String>
  {
    if (refresh) cachedCustom = null;

    final cached:Null<Array<String>> = cachedCustom;
    if (cached != null) return cached;

    final result:Array<String> = [];
    final seen:Map<String, Bool> = [];

    #if sys
    for (entry in PsychLuaScriptIndex.list())
    {
      if (entry == null || entry.relative == null) continue;
      if (!StringTools.startsWith(entry.relative, 'custom_events/')) continue;

      final fileName:String = entry.name == null ? '' : entry.name;
      if (!StringTools.endsWith(fileName.toLowerCase(), '.lua')) continue;

      final name:String = StringTools.trim(fileName.substr(0, fileName.length - 4));
      if (name.length == 0) continue;

      final key:String = name.toLowerCase();
      if (seen.exists(key) || isBuiltin(name)) continue;

      seen.set(key, true);
      result.push(name);
    }
    #end

    result.sort(function(a:String, b:String):Int
    {
      final la:String = a.toLowerCase();
      final lb:String = b.toLowerCase();
      if (la == lb) return 0;
      return la < lb ? -1 : 1;
    });

    cachedCustom = result;
    return result;
  }

  /** 丢掉自定义事件缓存（改完模组文件夹后调用）。 */
  public static function refresh():Void
  {
    cachedCustom = null;
    descriptionCache.clear();
  }

  /** 内置 + 自定义，全部可选的名字。 */
  public static function allNames():Array<String>
  {
    final result:Array<String> = BUILTIN_EVENTS.copy();
    final seen:Map<String, Bool> = [];

    for (name in BUILTIN_EVENTS)
      seen.set(name.toLowerCase(), true);

    for (name in customEvents())
    {
      final key:String = name.toLowerCase();
      if (seen.exists(key)) continue;
      seen.set(key, true);
      result.push(name);
    }

    result.sort(function(a:String, b:String):Int
    {
      final la:String = a.toLowerCase();
      final lb:String = b.toLowerCase();
      if (la == lb) return 0;
      return la < lb ? -1 : 1;
    });

    return result;
  }

  /**
   * 下拉里该额外补充的名字。
   *
   * 除了内置与自定义事件，还要把**当前谱面里已经在用的 kind** 带进来：模组可能写了拼错的名字、
   * 或者用了别的引擎的事件名，它们不在目录里，但下拉里必须有一条对应项，
   * 否则事件工具箱 `refresh()` 会抛「kind 不在下拉里」，整块面板直接失效。
   *
   * @param chartEvents 当前谱面的事件，用来补齐谱面里已经在用的 kind。
   * @param includeRegistered 是否也补上 `SongEventRegistry` 里的 V-Slice id。编辑 Psych 谱面时
   *        要传 `true` —— 那是唯一的下拉来源，漏掉的话旧谱面里的这类事件会被当成"未知 kind"。
   */
  public static function extraNames(?chartEvents:Array<SongEventData>, includeRegistered:Bool = false):Array<String>
  {
    final result:Array<String> = allNames();
    final seen:Map<String, Bool> = [];

    for (name in result)
      seen.set(name.toLowerCase(), true);

    if (chartEvents != null)
    {
      for (event in chartEvents)
      {
        if (event == null) continue;
        final kind:Null<String> = event.eventKind;
        if (kind == null || kind.length == 0) continue;

        final key:String = kind.toLowerCase();
        if (seen.exists(key)) continue;

        // 已经是 V-Slice 注册表里的 id（`ZoomCamera` 这种）就不用重复加 —— 除非调用方
        // 明确要（编辑 Psych 谱面时下拉里没有注册表那一批）。
        if (!includeRegistered && funkin.data.event.SongEventRegistry.getEvent(kind) != null) continue;

        seen.set(key, true);
        result.push(kind);
      }
    }

    return result;
  }

  /**
   * 每个 Psych 事件自己的**类型化表单**（照 Codename 编辑器 `EventsData.defaultEventsParams` 的做法）。
   *
   * 以前所有 Psych 事件共用 {@link schema} 那份「value1 / value2 两个自由字符串」的表单 ——
   * 排谱的人得靠记忆知道哪个值填什么（`Add Camera Zoom` 的 value1 是 camGame 的缩放增量、
   * value2 是 camHUD 的），填错不会有任何提示，事件详情面板等于一个裸 JSON 编辑器。
   *
   * 这里按事件给出**人类可读的字段标题**、能枚举的地方给**下拉**（角色 / 机位），
   * 让「事件详情」变成和 Codename 一样的表单。
   *
   * 注意：存进谱面的键始终是 `value1` / `value2`（`name` 不改），只改 `title` 和控件类型，
   * 所以导回 Psych 的 `events` 数组时形状完全不变。
   *
   * @param kind 事件名（大小写不敏感）。
   * @return 该事件的表单 schema；不认识的 kind 退回通用的两字段 schema。
   */
  public static function schemaFor(kind:Null<String>):SongEventSchema
  {
    if (kind == null) return schema();

    final key:String = kind.toLowerCase().trim();
    if (key.length == 0) return schema();

    final cached:Null<SongEventSchema> = perKindSchemas.get(key);
    if (cached != null) return cached;

    final built:SongEventSchema = switch (key)
    {
      case 'hey!':
        new SongEventSchema([
          enumField('value1', '角色', [['Boyfriend', 'bf'], ['Dad', 'dad'], ['Girlfriend', 'gf']]),
          strField('value2', '替换后的待机动画名（可留空）')
        ]);

      case 'set gf speed':
        new SongEventSchema([floatField('value1', '速度倍率', 1.0, 0.1, 10.0, 0.1), strField('value2', '(未使用)')]);

      case 'add camera zoom':
        new SongEventSchema([
          floatField('value1', 'camGame 缩放增量', 0.05, -10.0, 10.0, 0.01),
          floatField('value2', 'camHUD 缩放增量（可留 0）', 0.0, -10.0, 10.0, 0.01)
        ]);

      case 'play animation':
        new SongEventSchema([
          enumField('value1', '角色', [['Boyfriend', 'bf'], ['Dad', 'dad'], ['Girlfriend', 'gf']]),
          strField('value2', '动画名（如 idle / singLEFT）')
        ]);

      case 'camera follow pos':
        new SongEventSchema([strField('value1', 'X 坐标（留空 = 默认跟随）'), strField('value2', 'Y 坐标（留空 = 默认跟随）')]);

      case 'alt idle animation':
        new SongEventSchema([
          enumField('value1', '角色', [['Boyfriend', 'bf'], ['Dad', 'dad'], ['Girlfriend', 'gf']]),
          strField('value2', '动画后缀（拼成 `idle-后缀`）')
        ]);

      case 'screen shake':
        new SongEventSchema([
          floatField('value1', '持续时间（秒）', 0.5, 0.0, 10.0, 0.01),
          floatField('value2', '强度', 0.05, 0.0, 10.0, 0.01)
        ]);

      case 'change character':
        new SongEventSchema([
          enumField('value1', '槽位', [['Boyfriend', 'bf'], ['Dad', 'dad'], ['Girlfriend', 'gf']]),
          characterField('value2', '新角色 id')
        ]);

      case 'change scroll speed':
        new SongEventSchema([
          floatField('value1', '速度倍率', 1.0, 0.01, 99.0, 0.01),
          floatField('value2', '渐变时长（步，0 = 立即）', 0.0, 0.0, 9999.0, 1.0)
        ]);

      case 'set property':
        new SongEventSchema([strField('value1', '变量名，或 JSON `{"var":…,"value":…}`'), strField('value2', '(未使用)')]);

      case 'play sound':
        new SongEventSchema([strField('value1', '音效 id'), strField('value2', '音量 0~1（可留空）')]);

      case 'kill henchmen':
        // 这个事件没有参数：给一份空表单，面板上就不会出现两个没用的输入框。
        new SongEventSchema([]);

      case 'philly glow' | 'trigger bg ghouls' | 'hide hud':
        new SongEventSchema([enumField('value1', '开关', [['开 (1)', '1'], ['关 (0)', '0']])]);

      case 'zoom camera' | 'set cam zoom':
        new SongEventSchema([floatField('value1', '缩放值', 1.0, 0.01, 10.0, 0.01)]);

      case 'set cam speed':
        new SongEventSchema([floatField('value1', '速度倍率', 1.0, 0.01, 99.0, 0.01)]);

      case 'change camera bop':
        new SongEventSchema([floatField('value1', 'bop 强度', 1.0, 0.0, 10.0, 0.1)]);

      case 'health drain':
        new SongEventSchema([floatField('value1', '每秒扣血', 0.05, 0.0, 1.0, 0.01)]);

      case 'focus camera':
        new SongEventSchema([enumField('value1', '机位', [['Boyfriend', 'bf'], ['Dad', 'dad'], ['Girlfriend', 'gf']])]);

      case 'dadbattle spotlight':
        new SongEventSchema([enumField('value1', '开关', [['开 (1)', '1'], ['关 (0)', '0']])]);

      case 'bg freaks expression':
        new SongEventSchema([strField('value1', '表情索引（如 0 / 1 / 2）')]);

      default:
        return schema();
    }

    perKindSchemas.set(key, built);
    return built;
  }

  /** 每个 kind 的表单缓存（编辑器每帧都会问一次，不缓存就是每帧新建一堆对象）。 */
  static final perKindSchemas:Map<String, SongEventSchema> = [];

  static function strField(name:String, title:String, ?defaultValue:String = ''):funkin.data.event.SongEventSchema.SongEventSchemaField
  {
    return {
      name: name,
      title: title,
      type: 'string',
      defaultValue: defaultValue
    };
  }

  /**
   * 数值字段（步进器）。
   *
   * `min` / `max` / `step` 会被工具箱直接套到 `NumberStepper` 上，所以填进来的值
   * 不会超出范围、也不会出现「0.05 被写成 0.0500001」这种手误。
   */
  static function floatField(name:String, title:String, defaultValue:Float, ?min:Float, ?max:Float,
      ?step:Float):funkin.data.event.SongEventSchema.SongEventSchemaField
  {
    return {
      name: name,
      title: title,
      type: 'float',
      min: min,
      max: max,
      step: step ?? 0.01,
      defaultValue: defaultValue
    };
  }

  /**
   * 角色 id 字段：下拉里列出**当前已注册的角色**（`CharacterData.listCharacterIds()`）。
   *
   * 角色表为空时退回普通文本框 —— 这样在角色还没注册完的时刻打开编辑器也不会得到一个空下拉。
   */
  static function characterField(name:String, title:String):funkin.data.event.SongEventSchema.SongEventSchemaField
  {
    final ids:Array<String> = funkin.data.character.CharacterData.CharacterDataParser.listCharacterIds();

    if (ids.length == 0) return strField(name, title + '（手动输入）');

    ids.sort((a, b) -> a.toLowerCase() < b.toLowerCase() ? -1 : 1);

    final keys:Map<String, Dynamic> = new Map();
    for (id in ids)
      keys.set(id, id);

    return {
      name: name,
      title: title,
      type: 'enum',
      keys: keys,
      defaultValue: ids[0]
    };
  }

  /**
   * 枚举字段（下拉）。
   *
   * @param pairs `[显示名, 实际值]` 的列表。`keys` 用的是「显示名 → 实际值」。
   */  static function enumField(name:String, title:String, pairs:Array<Array<String>>,
      ?defaultValue:String = null):funkin.data.event.SongEventSchema.SongEventSchemaField
  {
    final keys:Map<String, Dynamic> = new Map();

    var first:Null<String> = null;
    for (pair in pairs)
    {
      if (pair == null || pair.length < 2) continue;
      keys.set(pair[0], pair[1]);
      if (first == null) first = pair[1];
    }

    return {
      name: name,
      title: title,
      type: 'enum',
      keys: keys,
      defaultValue: defaultValue ?? first
    };
  }

  /**
   * Psych 事件的表单：只有 `value1` / `value2` 两个字符串。
   *
   * 和导入时写进 `SongEventData.value` 的 `{value1, value2}` 一一对应，
   * 所以「读出来 → 改 → 写回去」不会丢字段，也不会多出引擎不认识的键。
   *
   * 认识的 kind 会走 {@link schemaFor} 拿到更具体的表单；这里是兜底。
   */
  public static function schema():SongEventSchema
  {
    final cached:Null<SongEventSchema> = cachedSchema;
    if (cached != null) return cached;

    final built:SongEventSchema = new SongEventSchema([
      {
        name: 'value1',
        title: '值 1（value1）',
        type: 'string',
        defaultValue: ''
      },
      {
        name: 'value2',
        title: '值 2（value2）',
        type: 'string',
        defaultValue: ''
      }
    ]);

    cachedSchema = built;
    return built;
  }
}
