package funkin.ui.story;

import flixel.addons.transition.FlxTransitionableState;
import flixel.FlxSprite;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.math.FlxMath;
import flixel.util.FlxColor;
import flixel.util.FlxTimer;
import flixel.util.FlxStringUtil;
import funkin.audio.FunkinSound;
import funkin.data.story.level.LevelRegistry;
import funkin.data.song.SongRegistry;
import funkin.graphics.FunkinSprite;
import funkin.modding.ContentSource;
import funkin.modding.ContentSourceUtil;
import funkin.modding.events.ScriptEvent;
import funkin.modding.events.ScriptEventDispatcher;
import funkin.play.PlayStatePlaylist;
import funkin.play.song.Song;
import funkin.save.Save;
import funkin.save.Save.SaveScoreData;
import funkin.ui.ContentSourceTabs;
import funkin.ui.mainmenu.MainMenuState;
import funkin.ui.transition.FlatWipe;
import funkin.ui.transition.FlatExit;
import funkin.ui.transition.FlatExit.ExitSpec;
import funkin.ui.transition.SwitchCurtain;
import funkin.ui.MusicBeatState;
import funkin.ui.transition.LoadingState;
import funkin.ui.transition.stickers.StickerSubState;
import funkin.util.MathUtil;
import funkin.util.SwipeUtil;
import funkin.util.TouchUtil;
import funkin.ui.FullScreenScaleMode;
#if FEATURE_DISCORD_RPC
import funkin.api.discord.DiscordClient;
#end

class StoryMenuState extends MusicBeatState
{
  static final DEFAULT_BACKGROUND_COLOR:FlxColor = FlxColor.fromString('#F9CF51');
  static final BACKGROUND_HEIGHT:Int = 400;

  var currentDifficultyId:String = 'normal';

  var currentLevelId:String = 'tutorial';
  var currentLevel:Level;
  var isLevelUnlocked:Bool;
  var currentLevelTitle:LevelTitle;

  var highScore:Int = 42069420;
  var highScoreLerp:Int = 12345678;

  var exitingMenu:Bool = false;
  /** 扁平退出中：冻结本 State 的 update，位置由 `FlatExit` 接管。 */
  var flatExiting:Bool = false;
  var selectedLevel:Bool = false;

  //
  // RENDER OBJECTS
  //

  /**
   * The title of the level at the top.
   */
  var levelTitleText:FlxText;

  /**
   * The score text at the top.
   */
  var scoreText:FlxText;

  /**
   * The mode text at the top-middle.
   */
  var modeText:FlxText;

  /**
   * The list of songs on the left.
   */
  var tracklistText:FlxText;

  /**
   * The titles of the levels in the middle.
   */
  var levelTitles:FlxTypedGroup<LevelTitle>;

  /**
   * The props in the center.
   */
  var levelProps:FlxTypedGroup<LevelProp>;

  /**
   * The background behind the props.
   */
  var levelBackground:FlxSprite;

  /**
   * The left arrow of the difficulty selector.
   */
  var leftDifficultyArrow:FlxSprite;

  /**
   * The right arrow of the difficulty selector.
   */
  var rightDifficultyArrow:FlxSprite;

  /**
   * The text of the difficulty selector.
   */
  var difficultySprite:FlxSprite;

  /**
   * List of available level IDs (already filtered by the current source page).
   */
  var levelList:Array<String> = [];

  /**
   * 全部可见的周（不受来源分页影响）。切分页时从这里重新筛，而不是从 `levelList` 递推 ——
   * 否则「原版 → Psych」之后再回「全部」就只剩 Psych 的周了。
   */
  var allLevelIds:Array<String> = [];

  /**
   * 顶部「来源分页」：全部 / 原版 / Psych / V-Slice。
   */
  var sourceTabs:Null<ContentSourceTabs>;

  /** 当前来源分页。 */
  var sourceFilter:ContentSource = ContentSource.ALL;

  var difficultySprites:Map<String, FlxSprite>;

  var stickerSubState:StickerSubState;

  public static var rememberedLevelId:Null<String> = null;
  public static var rememberedDifficulty:Null<String> = Constants.DEFAULT_DIFFICULTY;

  public function new(?stickers:StickerSubState = null)
  {
    super();

    if (stickers?.members != null)
    {
      stickerSubState = stickers;
    }
  }

  override function create():Void
  {
    funkin.data.song.ChartEngine.reset();
    super.create();

    // 故事模式：bump 减半 + 音乐压低（菜单音乐由主菜单 persist 过来）。
    menuBumpEnabled = true;
    menuBumpScale = 0.5;

    // `listAllLevelIds()` includes the weeks declared by Psych Engine mods, which are not files
    // under `data/levels/` and so are invisible to the base registry.
    levelList = LevelRegistry.instance.listAllLevelIds();

    var psychCount:Int = 0;
    levelList = levelList.filter(function(id)
    {
      var levelData = LevelRegistry.instance.fetchEntry(id);
      if (levelData == null)
      {
        trace('[StoryMenu] Could not load level "$id", skipping.');
        return false;
      }

      if (levelData.isPsychWeek) psychCount++;

      return levelData.isVisible();
    });

    trace('[StoryMenu] ${levelList.length} visible week(s), of which $psychCount from Psych Engine mods: ${levelList.join(", ")}');
    if (levelList.length == 0) levelList = ['tutorial']; // Make sure there's at least one level to display.

    // 来源分页从这份完整清单里筛（`rebuildLevelSelection()`），不能直接从 `levelList` 递推。
    allLevelIds = levelList.copy();

    difficultySprites = new Map<String, FlxSprite>();

    transIn = FlxTransitionableState.defaultTransIn;
    transOut = FlxTransitionableState.defaultTransOut;

    playMenuMusic();

    if (stickerSubState != null)
    {
      this.persistentUpdate = true;
      this.persistentDraw = true;

      openSubState(stickerSubState);
      stickerSubState.degenStickers();
    }

    persistentUpdate = persistentDraw = true;

    rememberSelection();

    updateData();

    levelTitles = new FlxTypedGroup<LevelTitle>();
    levelTitles.zIndex = 15;
    add(levelTitles);

    updateBackground();

    var black:FunkinSprite = new FunkinSprite(levelBackground.x, 0).makeSolidColor(FlxG.width, Std.int(400 + levelBackground.y), FlxColor.BLACK);
    black.zIndex = levelBackground.zIndex - 1;
    add(black);

    levelProps = new FlxTypedGroup<LevelProp>();
    levelProps.zIndex = 1000;
    add(levelProps);

    updateProps();

    // x on tracklistText is set/updated later, we dont need to init it
    tracklistText = new FlxText(0, levelBackground.x + levelBackground.height + 100, 0, "曲目", 32);
    tracklistText.setFormat(Paths.UI_FONT_PATH, 32);
    tracklistText.alignment = CENTER;
    tracklistText.color = 0xFFE55777;
    add(tracklistText);

    scoreText = new FlxText(Math.max(FullScreenScaleMode.gameNotchSize.x, 10), 10, 0, '最高分: 42069420');
    scoreText.setFormat(Paths.UI_FONT_PATH, 32);
    scoreText.zIndex = 1000;
    add(scoreText);

    levelTitleText = new FlxText(Math.max((FlxG.width * 0.7), FlxG.width - FullScreenScaleMode.gameNotchSize.x), 10, 0, '第一关');
    levelTitleText.setFormat(Paths.UI_FONT_PATH, 32, FlxColor.WHITE, RIGHT);
    levelTitleText.alpha = 0.7;
    levelTitleText.zIndex = 1000;
    add(levelTitleText);

    buildLevelTitles();

    final useNotch:Bool = Math.max(35, FullScreenScaleMode.gameNotchSize.x) != 35;
    leftDifficultyArrow = new FlxSprite(FlxG.width - (useNotch ? (FullScreenScaleMode.gameNotchSize.x) + 410 : 410), 480);
    leftDifficultyArrow.frames = Paths.getSparrowAtlas('storymenu/ui/arrows');
    leftDifficultyArrow.animation.addByPrefix('idle', 'leftIdle0');
    leftDifficultyArrow.animation.addByPrefix('press', 'leftConfirm0');
    leftDifficultyArrow.animation.play('idle');
    add(leftDifficultyArrow);

    buildDifficultySprite(Constants.DEFAULT_DIFFICULTY);
    buildDifficultySprite();

    rightDifficultyArrow = new FlxSprite(FlxG.width - (useNotch ? FullScreenScaleMode.gameNotchSize.x * 1.5 : 35), leftDifficultyArrow.y);
    rightDifficultyArrow.frames = leftDifficultyArrow.frames;
    rightDifficultyArrow.animation.addByPrefix('idle', 'rightIdle0');
    rightDifficultyArrow.animation.addByPrefix('press', 'rightConfirm0');
    rightDifficultyArrow.animation.play('idle');
    add(rightDifficultyArrow);

    add(difficultySprite);

    updateText();
    changeDifficulty();
    changeLevel();
    refresh();

    createSourceTabs();

    // 扁平控件飞入转场已经把周标题、难度选择器等主体控件飞到落位：这里直接钉到 targetY，
    // 跳过 LevelTitle 从列表初始位置缓动过来的那一段，也取消难度贴图的小跳变，保证交叉淡化不跳位。
    if (funkin.ui.transition.FlatFlyIn.consumeHandoff('story'))
    {
      // 分数与周标题直接给稳定值，免得接棒后高分数字从 12345678 再滚一次。
      highScoreLerp = highScore;
      scoreText.text = '关卡分数: ${flixel.util.FlxStringUtil.formatMoney(highScoreLerp, false, true)}';
      levelTitleText.text = currentLevel != null ? currentLevel.getTitle() : '这个来源下没有周';
      levelTitleText.updateHitbox();
      levelTitleText.x = FlxG.width - (levelTitleText.width + Math.max(10, FullScreenScaleMode.gameNotchSize.x));

      for (item in levelTitles.members)
      {
        if (item != null) item.y = item.targetY;
      }
      if (difficultySprite != null)
      {
        FlxTween.cancelTweensOf(difficultySprite);
        difficultySprite.alpha = 1;
        var ref:Null<FlxSprite> = difficultySprites.get(Constants.DEFAULT_DIFFICULTY);
        if (ref == null) ref = difficultySprite;
        difficultySprite.y = leftDifficultyArrow.y + 10 - (difficultySprite.height - ref.height) * 0.5;
      }
    }

    #if FEATURE_DISCORD_RPC
    // Updating Discord Rich Presence
    DiscordClient.instance.setPresence({state: 'In the Menus', details: null});
    #end

    #if mobile
    addBackButton(FlxG.width - 230, FlxG.height - 170, FlxColor.WHITE, goBack, 0.7);
    #end

    #if FEATURE_TOUCH_CONTROLS
    FlxG.touches.swipeThreshold.y = 100;
    #end
  }

  function rememberSelection():Void
  {
    if (rememberedLevelId != null)
    {
      currentLevelId = rememberedLevelId;
    }
    if (rememberedDifficulty != null)
    {
      currentDifficultyId = rememberedDifficulty;
    }
  }

  /**
   * 顶部的来源分页条：全部 / 原版 / Psych / V-Slice。
   *
   * 摆放：屏幕上方正中。左边是最高分、右边是周标题（两者各占一侧），中间那条约 300px
   * 的空档正好够四个分页。`zIndex` 要压过背景（`levelBackground` 是 100）。
   */
  function createSourceTabs():Void
  {
    final tabs:ContentSourceTabs = new ContentSourceTabs(0, 8, sourceFilter);
    tabs.x = (FlxG.width - tabs.totalWidth) * 0.5;
    tabs.onSelect = applySourceFilter;
    tabs.zIndex = 1001;
    // 分页条画在主相机上（故事模式没有第二台相机），命中判定也用它。
    tabs.assignedCamera = FlxG.camera;
    sourceTabs = tabs;
    add(tabs);
    refresh();
  }

  /**
   * 切换来源分页：按新分页重算周列表并重建标题列。
   */
  function applySourceFilter(source:ContentSource):Void
  {
    if (source == sourceFilter) return;

    sourceFilter = source;
    rebuildLevelSelection();

    FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);
  }

  /** 键盘左右翻来源分页（Q / E）。 */
  function cycleSourceTab(step:Int):Void
  {
    final tabs:Null<ContentSourceTabs> = sourceTabs;
    if (tabs == null) return;
    applySourceFilter(tabs.cycle(step));
  }

  /**
   * 按 {@link sourceFilter} 重新筛 `allLevelIds` → `levelList`，并重建标题列。
   *
   * 尽量停在原来那一周（它还在新分页里的话），否则落到新分页的第一周。
   * 这个分页一首都没有时（比如没装 Psych 模组）给一句提示，别把界面清成一块看不懂的空板。
   */
  function rebuildLevelSelection():Void
  {
    final previousLevelId:String = currentLevelId;

    var filtered:Array<String> = [];
    for (id in allLevelIds)
    {
      if (sourceFilter == ContentSource.ALL || ContentSourceUtil.weekSource(id) == sourceFilter) filtered.push(id);
    }

    // 旧标题要真的销毁：`FlxTypedGroup.clear()` 只把成员摘出去，不 destroy。
    final oldTitles:Array<LevelTitle> = levelTitles.members.copy();
    levelTitles.clear();
    for (title in oldTitles)
    {
      title.destroy();
    }
    currentLevelTitle = null;

    levelList = filtered;

    if (levelList.length == 0)
    {
      currentLevel = null;
      tracklistText.text = '';
      levelTitleText.text = '这个来源下没有周';
      highScore = 0;
      highScoreLerp = 0;
      scoreText.text = '最高分: 0';
      if (levelBackground != null) levelBackground.visible = false;
      for (prop in levelProps.members)
      {
        prop.visible = false;
      }
      return;
    }

    if (levelBackground != null) levelBackground.visible = true;
    for (prop in levelProps.members)
    {
      prop.visible = true;
    }

    if (!levelList.contains(currentLevelId)) currentLevelId = levelList[0];
    rememberedLevelId = currentLevelId;

    updateData();

    if (levelBackground != null) updateBackground(previousLevelId);

    buildLevelTitles();

    // 高亮 + 文本 + 标题位置：照 `changeLevel()` 的后半段做，但不重新切周、
    // 也不再调 `updateBackground()`（上面刚做过，重复调会起两条补间抢同一个背景）。
    final index:Int = levelList.indexOf(currentLevelId);
    for (i in 0...levelTitles.members.length)
    {
      final item:LevelTitle = levelTitles.members[i];
      if (i == index)
      {
        currentLevelTitle = item;
        item.alpha = 1.0;
      }
      else
      {
        item.alpha = 0.6;
      }
    }

    repositionTitles();
    updateText();
    updateProps();
    refresh();
  }

  function playMenuMusic():Void
  {
    FunkinSound.playMusic('freakyMenu', {
      overrideExisting: true,
      restartTrack: false,
      // Continue playing this music between states, until a different music track gets played.
      persist: true
    });
  }

  function updateData():Void
  {
    currentLevel = LevelRegistry.instance.fetchEntry(currentLevelId);
    if (currentLevel == null) throw 'Could not fetch data for level: ${currentLevelId}';
    isLevelUnlocked = currentLevel == null ? false : currentLevel.isUnlocked();
  }

  function buildDifficultySprite(?diff:String):Void
  {
    if (diff == null) diff = currentDifficultyId;
    remove(difficultySprite);
    difficultySprite = difficultySprites.get(diff);
    if (difficultySprite == null)
    {
      difficultySprite = new FlxSprite(leftDifficultyArrow.x + leftDifficultyArrow.width + 10, leftDifficultyArrow.y);

      if (Assets.exists(Paths.file('images/storymenu/difficulties/${diff}.xml')))
      {
        difficultySprite.frames = Paths.getSparrowAtlas('storymenu/difficulties/${diff}');
        difficultySprite.animation.addByPrefix('idle', 'idle0', 24, true);
        if (Preferences.flashingLights) difficultySprite.animation.play('idle');
      }
      else if (Assets.exists(Paths.image('storymenu/difficulties/${diff}')))
      {
        difficultySprite.loadGraphic(Paths.image('storymenu/difficulties/${diff}'));
      }
      else
      {
        // Psych Engine mods may declare custom difficulty names which ship no graphic at all;
        // render the name as text so the selector never shows a blank, zero-width sprite.
        var label:FlxText = new FlxText(difficultySprite.x, difficultySprite.y, 0, diff.toUpperCase(), 24);
        label.setFormat(Paths.UI_FONT_PATH, 24, FlxColor.WHITE, CENTER, FlxColor.BLACK);
        label.updateHitbox();
        difficultySprite = label;
      }

      difficultySprites.set(diff, difficultySprite);

      var ref:Null<FlxSprite> = difficultySprites.get(Constants.DEFAULT_DIFFICULTY);
      if (ref == null) ref = difficultySprite;
      difficultySprite.x += (ref.width - difficultySprite.width) / 2;
    }
    difficultySprite.alpha = 0;

    difficultySprite.y = leftDifficultyArrow.y - 15;
    var targetY:Float = leftDifficultyArrow.y + 10;
    var ref:Null<FlxSprite> = difficultySprites.get(Constants.DEFAULT_DIFFICULTY);
    if (ref == null) ref = difficultySprite;
    targetY -= (difficultySprite.height - ref.height) / 2;
    FlxTween.tween(difficultySprite, {y: targetY, alpha: 1}, 0.07);

    add(difficultySprite);
  }

  function buildLevelTitles():Void
  {
    levelTitles.clear();

    for (levelIndex in 0...levelList.length)
    {
      var levelId:String = levelList[levelIndex];
      var level:Level = LevelRegistry.instance.fetchEntry(levelId);
      if (level == null || !level.isVisible()) continue;

      // TODO: Readd lock icon if unlocked is false.

      var levelTitleItem:LevelTitle = new LevelTitle(0, Std.int(levelBackground.y + levelBackground.height + 10), level);
      levelTitleItem.targetY = ((levelTitleItem.height + 20) * levelIndex);
      levelTitleItem.screenCenter(X);
      levelTitles.add(levelTitleItem);
    }
  }

  override function beatHit():Bool
  {
    // super.beatHit() returns false if a module cancelled the event.
    if (!super.beatHit()) return false;

    menuBumpBeat();
    return true;
  }

  override function update(elapsed:Float):Void
  {
    if (flatExiting) return;
    super.update(elapsed);

    Conductor.instance.update(FlxG.sound?.music?.time ?? 0.0);

    updateMenuBump(elapsed);

    highScoreLerp = Std.int(MathUtil.snap(MathUtil.smoothLerpPrecision(highScoreLerp, highScore, elapsed, 0.307), highScore, 1));

    var commaSeparated:Bool = true;
    scoreText.text = '关卡分数: ${FlxStringUtil.formatMoney(highScoreLerp, false, commaSeparated)}';

    // 当前来源分页一首都没有时 `currentLevel` 为 null（见 `rebuildLevelSelection()`）。
    levelTitleText.text = currentLevel != null ? currentLevel.getTitle() : '这个来源下没有周';

    levelTitleText.x = FlxG.width - (levelTitleText.width + Math.max(10, FullScreenScaleMode.gameNotchSize.x)); // Right align.

    if (sourceTabs != null)
    {
      sourceTabs.inputEnabled = !exitingMenu && !selectedLevel;
    }

    handleKeyPresses();

    // 故事模式音乐目标音量更低（0.5），高了往下压、低了往上抬；回主菜单后由 MainMenuState 恢复到 0.8。
    if (FlxG.sound.music != null)
    {
      final targetVolume:Float = 0.5;
      if (FlxG.sound.music.volume > targetVolume)
      {
        FlxG.sound.music.volume = Math.max(targetVolume, FlxG.sound.music.volume - 0.5 * elapsed);
      }
      else if (FlxG.sound.music.volume < targetVolume)
      {
        FlxG.sound.music.volume = Math.min(targetVolume, FlxG.sound.music.volume + 0.5 * elapsed);
      }
    }
  }

  function handleKeyPresses():Void
  {
    @:privateAccess
    if ((stickerSubState?.switchingState ?? false)) return;

    if (!exitingMenu)
    {
      if (!selectedLevel)
      {
        // 来源分页（全部 / 原版 / Psych / V-Slice）：Q / E 左右翻页，和点击顶部分页条等价。
        if (FlxG.keys.justPressed.Q)
        {
          cycleSourceTab(-1);
        }
        else if (FlxG.keys.justPressed.E)
        {
          cycleSourceTab(1);
        }

        if (controls.UI_UP_P || SwipeUtil.swipeUp)
        {
          changeLevel(-1);
          changeDifficulty(0);
        }

        if (controls.UI_DOWN_P || SwipeUtil.swipeDown)
        {
          changeLevel(1);
          changeDifficulty(0);
        }

        if (controls.FREEPLAY_JUMP_TO_TOP)
        {
          changeLevel(levelList.length);
          changeDifficulty(0);
        }

        if (controls.FREEPLAY_JUMP_TO_BOTTOM)
        {
          changeLevel(-levelList.length);
          changeDifficulty(0);
        }

        final wheelAmount:Int = Std.int(FlxMath.bound(FlxG.mouse.wheel, -1, 1));

        if (wheelAmount != 0)
        {
          changeLevel(-wheelAmount);
        }

        // TODO: Querying UI_RIGHT_P (justPressed) after UI_RIGHT always returns false. Fix it!
        if (controls.UI_RIGHT_P #if FEATURE_TOUCH_CONTROLS
          || (SwipeUtil.swipeRight && TouchUtil.touch != null && TouchUtil.touch.deltaViewY < 10 && TouchUtil.touch.deltaViewY > -10)
          || (TouchUtil.pressAction(rightDifficultyArrow, null, false)) #end)
        {
          #if FEATURE_TOUCH_CONTROLS
          @:privateAccess
          if (TouchUtil.touch != null
            && !TouchUtil.pressAction(rightDifficultyArrow, null, false)) TouchUtil.touch._startY = TouchUtil.touch.viewY;
          #end
          changeDifficulty(1);
        }

        if (controls.UI_LEFT_P #if FEATURE_TOUCH_CONTROLS
          || (SwipeUtil.swipeLeft && TouchUtil.touch != null && TouchUtil.touch.deltaViewY < 10 && TouchUtil.touch.deltaViewY > -10)
          || (TouchUtil.pressAction(leftDifficultyArrow, null, false)) #end)
        {
          #if FEATURE_TOUCH_CONTROLS
          @:privateAccess
          if (TouchUtil.touch != null
            && !TouchUtil.pressAction(leftDifficultyArrow, null, false)) TouchUtil.touch._startY = TouchUtil.touch.viewY;
          #end
          changeDifficulty(-1);
        }

        if (controls.UI_RIGHT #if FEATURE_TOUCH_CONTROLS || TouchUtil.overlaps(rightDifficultyArrow) #end)
        {
          rightDifficultyArrow.animation.play('press');
        }
        else
        {
          rightDifficultyArrow.animation.play('idle');
        }

        if (controls.UI_LEFT #if FEATURE_TOUCH_CONTROLS || TouchUtil.overlaps(leftDifficultyArrow) #end)
        {
          leftDifficultyArrow.animation.play('press');
        }
        else
        {
          leftDifficultyArrow.animation.play('idle');
        }
      }

      if (controls.ACCEPT_P)
      {
        selectLevel();
      }

      #if FEATURE_TOUCH_CONTROLS
      if (!selectedLevel && TouchUtil.justReleased && !TouchUtil.overlaps(leftDifficultyArrow) && !SwipeUtil.justSwipedAny)
      {
        for (i in 0...levelTitles.members.length)
        {
          final item = levelTitles.members[i];
          final selectedItem = levelTitles.members[levelList.indexOf(currentLevelId)];

          if (!TouchUtil.pressAction(item, null, false)) continue;

          (item == selectedItem) ? selectLevel() : changeLevel(i - levelList.indexOf(currentLevelId));
        }
      }
      #end
    }

    if (controls.BACK_P) goBack();
  }

  /**
   * Changes the selected level.
   * @param change +1 (down), -1 (up)
   */
  function changeLevel(change:Int = 0):Void
  {
    // 空分页（`levelList.length == 0`）下没有可切的周，直接不响应。
    if (levelList.length == 0 || currentLevel == null) return;

    var currentIndex:Int = levelList.indexOf(currentLevelId);
    var prevIndex:Int = currentIndex;

    currentIndex += change;

    #if FEATURE_TOUCH_CONTROLS
    // Dont wrap around w/ touch.
    if (currentIndex < 0) currentIndex = 0;
    if (currentIndex >= levelList.length) currentIndex = levelList.length - 1;
    #else
    // Wrap around
    if (currentIndex < 0) currentIndex = levelList.length - 1;
    if (currentIndex >= levelList.length) currentIndex = 0;
    #end

    var previousLevelId:String = currentLevelId;
    currentLevelId = levelList[currentIndex];
    rememberedLevelId = currentLevelId;

    updateData();

    for (index in 0...levelTitles.members.length)
    {
      var item:LevelTitle = levelTitles.members[index];

      if (index == currentIndex)
      {
        currentLevelTitle = item;
        item.alpha = 1.0;
      }
      else
      {
        item.alpha = 0.6;
      }
    }

    if (currentIndex != prevIndex) FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);

    repositionTitles();
    updateText();
    updateBackground(previousLevelId);
    updateProps();
    refresh();
  }

  /**
   * Changes the selected difficulty.
   * @param change +1 (right) to increase difficulty, -1 (left) to decrease difficulty
   */
  function changeDifficulty(change:Int = 0):Void
  {
    // "For now, NO erect in story mode" -Dave

    // Story mode exposes every difficulty the level actually ships, including custom names
    // declared by Psych Engine mod weeks (which never pass the stock `easy/normal/hard` filter).
    var difficultyList:Array<String> = currentLevel.getDifficulties();
    var currentIndex:Int = difficultyList.indexOf(currentDifficultyId);

    currentIndex += change;

    // Wrap around
    if (currentIndex < 0) currentIndex = difficultyList.length - 1;
    if (currentIndex >= difficultyList.length) currentIndex = 0;

    var hasChanged:Bool = currentDifficultyId != difficultyList[currentIndex];
    currentDifficultyId = difficultyList[currentIndex];
    rememberedDifficulty = currentDifficultyId;

    if (difficultyList.length <= 1)
    {
      leftDifficultyArrow.visible = false;
      rightDifficultyArrow.visible = false;
    }
    else
    {
      leftDifficultyArrow.visible = true;
      rightDifficultyArrow.visible = true;
    }

    if (hasChanged)
    {
      buildDifficultySprite();
      FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);
      // Disable the funny music thing for now.
      // funnyMusicThing();
    }

    updateText();
    refresh();
  }

  final FADE_OUT_TIME:Float = 1.5;

  function funnyMusicThing():Void
  {
    if (currentDifficultyId == "nightmare")
    {
      FlxG.sound.music.fadeOut(FADE_OUT_TIME, 0.0);
    }
    else
    {
      FlxG.sound.music.fadeOut(FADE_OUT_TIME, 1.0);
    }
  }

  public override function dispatchEvent(event:ScriptEvent):Void
  {
    // super.dispatchEvent(event) dispatches event to module scripts.
    super.dispatchEvent(event);

    if (levelProps?.members != null && levelProps.members.length > 0)
    {
      // Dispatch event to props.
      for (prop in levelProps.members)
      {
        ScriptEventDispatcher.callEvent(prop, event);
      }
    }
  }

  function selectLevel():Void
  {
    // 当前分页没有任何周时（见 `rebuildLevelSelection()` 的空状态），这里什么都点不动。
    if (currentLevel == null || currentLevelTitle == null) return;

    if (!currentLevel.isUnlocked())
    {
      FunkinSound.playOnce(Paths.sound('cancelMenu'));
      return;
    }

    if (selectedLevel) return;

    selectedLevel = true;

    FunkinSound.playOnce(Paths.sound('confirmMenu'));

    currentLevelTitle.isFlashing = true;

    for (prop in levelProps.members)
    {
      prop.playConfirm();
    }

    Paths.setCurrentLevel(currentLevel.id);

    PlayStatePlaylist.playlistSongIds = currentLevel.getSongs();
    PlayStatePlaylist.isStoryMode = true;
    PlayStatePlaylist.campaignScore = 0;

    var targetSongId:String = PlayStatePlaylist.playlistSongIds.shift();

    var targetSong:Song = SongRegistry.instance.fetchEntry(targetSongId, {variation: Constants.DEFAULT_VARIATION});

    PlayStatePlaylist.campaignId = currentLevel.id;
    PlayStatePlaylist.campaignTitle = currentLevel.getTitle();
    PlayStatePlaylist.campaignDifficulty = currentDifficultyId;

    Highscore.talliesLevel = new funkin.Highscore.Tallies();

    new FlxTimer().start(1, function(tmr:FlxTimer)
    {
      #if mobile
      FlxTween.tween(backButton, {alpha: 0}, 0.2, {ease: FlxEase.quadOut});
      #end

      FlxTransitionableState.skipNextTransIn = false;
      FlxTransitionableState.skipNextTransOut = false;

      var targetVariation:String = targetSong.getFirstValidVariation(PlayStatePlaylist.campaignDifficulty);

      FlxG.camera.fade(FlxColor.BLACK, 0.2, false, function()
      {
        LoadingState.loadPlayState({
          targetSong: targetSong,
          targetDifficulty: PlayStatePlaylist.campaignDifficulty,
          targetVariation: targetVariation
        }, true);
      });
    });
  }

  function updateBackground(?previousLevelId:String = ''):Void
  {
    // 上一周可能已经被卸掉的模组带走了：那样就没有「从哪来」可言，按直接换背景处理。
    final previousLevel:Null<Level> = (previousLevelId != null && previousLevelId != '') ? LevelRegistry.instance.fetchEntry(previousLevelId) : null;

    if (levelBackground == null || previousLevelId == '' || previousLevel == null)
    {
      // Build a new background and display it immediately.
      if (levelBackground != null) remove(levelBackground);
      levelBackground = currentLevel.buildBackground();
      levelBackground.x = 0;
      levelBackground.y = 56;
      levelBackground.zIndex = 100;
      levelBackground.alpha = 1.0; // Not hidden.
      add(levelBackground);
    }
    else
    {
      if (currentLevel.isBackgroundSimple() && previousLevel.isBackgroundSimple())
      {
        var previousColor:FlxColor = previousLevel.getBackgroundColor();
        var currentColor:FlxColor = currentLevel.getBackgroundColor();
        if (previousColor != currentColor)
        {
          // Both the previous and current level were simple backgrounds.
          // Fade between colors directly, rather than fading one background out and another in.
          // cancels potential tween in progress, and tweens from there
          FlxTween.cancelTweensOf(levelBackground);
          FlxTween.color(levelBackground, 0.9, levelBackground.color, currentColor, {ease: FlxEase.quartOut});
        }
        else
        {
          // Do no fade at all if the colors aren't different.
        }
      }
      else
      {
        // Either the previous or current level has a complex background.
        // We need to fade the old background out and the new one in.

        // Reference the old background and fade it out.
        var oldBackground:FlxSprite = levelBackground;
        FlxTween.tween(oldBackground, {alpha: 0.0}, 0.6, {
          ease: FlxEase.linear,
          onComplete: function(_)
          {
            remove(oldBackground);
          }
        });

        // Build a new background and fade it in.
        levelBackground = currentLevel.buildBackground();
        levelBackground.x = 0;
        levelBackground.y = 56;
        levelBackground.alpha = 0.0; // Hidden to start.
        levelBackground.zIndex = 100;
        add(levelBackground);

        FlxTween.tween(levelBackground, {alpha: 1.0}, 0.6, {
          ease: FlxEase.linear
        });
      }
    }
  }

  function updateProps():Void
  {
    for (ind => prop in currentLevel.buildProps(levelProps.members))
    {
      prop.x += (FullScreenScaleMode.gameCutoutSize.x / 4);
      prop.zIndex = 1000;
      if (levelProps.members[ind] != prop) levelProps.replace(levelProps.members[ind], prop) ?? levelProps.add(prop);
    }

    refresh();
  }

  function updateText():Void
  {
    tracklistText.text = '曲目\n';
    tracklistText.text += currentLevel.getSongDisplayNames(currentDifficultyId).join('\n');

    tracklistText.screenCenter(X);
    tracklistText.x -= (FlxG.width * 0.33);

    var levelScore:Null<SaveScoreData> = Save.instance.getLevelScore(currentLevelId, currentDifficultyId);
    highScore = levelScore?.score ?? 0;
    // levelScore.accuracy
  }

  function goBack():Void
  {
    @:privateAccess
    if (exitingMenu || selectedLevel || (stickerSubState?.switchingState ?? false)) return;

    exitingMenu = true;
    FlxG.keys.enabled = false;
    FunkinSound.playOnce(Paths.sound('cancelMenu'));

    // 扁平退出：Story 主体控件按进入的反方向加速滑出，全部滑完再切回主菜单（不播文字面板/光效）。
    final exitSpecs:Array<ExitSpec> = [];
    if (sourceTabs != null) exitSpecs.push({root: sourceTabs, dx: 0, dy: -64, delay: 0.0, dur: 0.22});
    if (scoreText != null) exitSpecs.push({root: scoreText, dx: 0, dy: -56, delay: 0.0, dur: 0.22});
    if (levelTitleText != null) exitSpecs.push({root: levelTitleText, dx: 0, dy: -56, delay: 0.0, dur: 0.22});
    if (tracklistText != null) exitSpecs.push({root: tracklistText, dx: -110, dy: 0, delay: 0.02, dur: 0.24});
    if (levelTitles != null)
    {
      for (item in levelTitles.members)
      {
        if (item != null) exitSpecs.push({root: item, dx: 0, dy: 100, delay: 0.02, dur: 0.26});
      }
    }
    if (leftDifficultyArrow != null && leftDifficultyArrow.visible)
      exitSpecs.push({root: leftDifficultyArrow, dx: 90, dy: 0, delay: 0.02, dur: 0.24});
    if (rightDifficultyArrow != null && rightDifficultyArrow.visible)
      exitSpecs.push({root: rightDifficultyArrow, dx: 90, dy: 0, delay: 0.02, dur: 0.24});
    if (difficultySprite != null)
      exitSpecs.push({root: difficultySprite, dx: 90, dy: 0, delay: 0.02, dur: 0.24});

    flatExiting = true;

    FlatExit.run(exitSpecs, () ->
    {
      SwitchCurtain.switchStateClean(() -> new MainMenuState());
    }, 0.27);
  }

  /**
   * Reposition titles based on the currently selected one.
   */
  function repositionTitles()
  {
    var currentIndex:Int = levelList.indexOf(currentLevelId);

    // 切到空分页（`currentLevel == null`）时这里可能被调到，`members[-1]` 会直接崩。
    if (currentIndex < 0 || currentIndex >= levelTitles.members.length) return;

    // The current item should be at y 480.
    levelTitles.members[currentIndex].targetY = 480;

    // Every item above it should be positioned in relation to the next item.
    if (currentIndex > 0)
    {
      for (i in 0...currentIndex)
      {
        var itemIndex:Int = currentIndex - 1 - i;
        var nextItem:LevelTitle = levelTitles.members[itemIndex + 1];
        levelTitles.members[itemIndex].targetY = nextItem.targetY - Math.max(levelTitles.members[itemIndex].height + 20, 125);
      }
    }

    // Every item below it should be positioned in relation to the previous item.
    if (currentIndex < levelTitles.members.length - 1)
    {
      for (i in (currentIndex + 1)...levelTitles.members.length)
      {
        var previousItem:LevelTitle = levelTitles.members[i - 1];
        levelTitles.members[i].targetY = previousItem.targetY + (previousItem.height + 20);
      }
    }
  }
}
