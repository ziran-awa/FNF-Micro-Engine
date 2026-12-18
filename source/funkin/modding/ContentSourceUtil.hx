package funkin.modding;

import funkin.data.story.level.LevelRegistry;

/**
 * {@link ContentSource} 的判定与文案。
 *
 * 判定不需要任何文件系统扫描：周 / 曲目都由 `LevelRegistry` 统一提供，
 * Psych 周在 `Level.isPsychWeek` 上就有标记，原版周是硬编码的基础周列表，
 * 其余全是模组提供的（也就是 V-Slice）。
 */
class ContentSourceUtil
{
  /**
   * 曲目 id → 来源。懒建一次，之后整局复用。
   *
   * 映射来自「这首歌出现在哪个周里」：`LevelRegistry` 已经把 Psych 周、V-Slice 周、原版周
   * 全部合并进同一张表，所以不需要再自己扫 `mods/`。
   * 同一首歌出现在多个周里时 **Psych 优先**（Psych 模组重打包原版曲目的情况很常见）。
   */
  static var _songSources:Null<Map<String, ContentSource>> = null;

  /**
   * 这首歌来自哪个引擎。
   *
   * 不属于任何周的歌（极少见：只写了 `data/songs/xxx.json` 而没有周）按 V-Slice 处理。
   */
  public static function songSource(songId:String):ContentSource
  {
    final map:Map<String, ContentSource> = songSourceMap();
    return map.get(songId) ?? ContentSource.VSLICE;
  }

  /** 这个周来自哪个引擎。 */
  public static function weekSource(levelId:String):ContentSource
  {
    #if sys
    if (LevelRegistry.instance.isPsychWeek(levelId)) return ContentSource.PSYCH;
    #end

    // 基础周的 id 是硬编码的（`tutorial`、`week1`…），不随内容包位置变化。
    if (LevelRegistry.instance.listBaseGameEntryIds().contains(levelId)) return ContentSource.VANILLA;

    return ContentSource.VSLICE;
  }

  /** 给分页按钮用的短标签。 */
  public static function label(source:ContentSource):String
  {
    if (source == ContentSource.ALL) return '全部';
    if (source == ContentSource.VANILLA) return '原版';
    if (source == ContentSource.PSYCH) return 'Psych';
    return 'V-Slice';
  }

  /** 分页顺序（Freeplay / 故事模式共用）。 */
  public static function tabs():Array<ContentSource>
  {
    return [ContentSource.ALL, ContentSource.VANILLA, ContentSource.PSYCH, ContentSource.VSLICE];
  }

  /** 模组装了 / 卸了之后让缓存失效。挂进 `ModRegistry.refresh()` 那条链。 */
  public static function refresh():Void
  {
    _songSources = null;
  }

  static function songSourceMap():Map<String, ContentSource>
  {
    final cached:Null<Map<String, ContentSource>> = _songSources;
    if (cached != null) return cached;

    final map:Map<String, ContentSource> = [];

    for (levelId in LevelRegistry.instance.listAllLevelIds())
    {
      final source:ContentSource = weekSource(levelId);

      var level:Null<funkin.ui.story.Level> = null;
      try
      {
        level = LevelRegistry.instance.fetchEntry(levelId);
      }
      catch (e:Dynamic)
      {
        continue;
      }

      if (level == null) continue;

      for (songId in level.getSongs())
      {
        final existing:Null<ContentSource> = map.get(songId);
        // Psych 覆盖原版（同一个曲目 id 被 Psych 模组重打包），其余按先到先得。
        if (existing == null || (existing == ContentSource.VANILLA && source == ContentSource.PSYCH))
        {
          map.set(songId, source);
        }
      }
    }

    _songSources = map;
    return map;
  }
}
