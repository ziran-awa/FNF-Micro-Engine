package funkin.ui.options;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxSubState;
import flixel.text.FlxInputText;
import flixel.text.FlxText;
import flixel.ui.FlxButton;
import flixel.util.FlxColor;
import funkin.util.Messages;
import funkin.ui.options.CheatCodes.AllPerfectJob;
import lime.app.Application;
import funkin.audio.FunkinSound;

class NumberCodeSubState
{
  public static var currentUID:String = "";
  public static var currentUserName:String = "";
  public static var lastInputNumber:Int = 0;

  public static function openLinkUI():Void
  {
    FlxG.state.openSubState(new NumberCodeDialog());
  }

  public static function triggerEffect(code:Int):Void
  {
    lastInputNumber = code;
    currentUID = Std.string(code);
    currentUserName = "数字：" + Std.string(code);

    switch (code)
    {
      case 1225:
        // 1) 停掉当前背景音乐
        if (FlxG.sound.music != null)
        {
          FlxG.sound.music.stop();
        }

        // 2) 停掉其他正在播放的音效
        for (sound in FlxG.sound.list)
        {
          if (sound != null && sound.active) sound.stop();
        }

        // 3) 只播放 lostgirl
        FunkinSound.playOnce(Paths.sound("lostgirl"), 1.0, false);
        Messages.show("*你找不到", "*你的手了......");
        Application.current.window.alert("Null Object Reference\n not found 'HANDS'", "ERROR");
    }
  }
}

private class NumberCodeDialog extends FlxSubState
{
  var inputText:FlxInputText;
  var resultText:FlxText;
  var confirmBtn:FlxButton;
  var closeBtn:FlxButton;

  /**
   * The running "allperfect" job, if any. Ticked from `update()` so the dialog keeps drawing.
   */
  var job:Null<AllPerfectJob> = null;

  override function create():Void
  {
    super.create();

    FlxG.mouse.visible = true;

    var bg = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.BLACK);
    bg.alpha = 0.6;
    add(bg);

    var panel = new FlxSprite(0, 0);
    panel.makeGraphic(Std.int(FlxG.width * 0.7), Std.int(FlxG.height * 0.5), FlxColor.fromRGB(30, 30, 40));
    panel.screenCenter();
    panel.alpha = 0.95;
    add(panel);

    var title = new FlxText(0, panel.y + 20, FlxG.width, "???", 32);
    title.setFormat(Paths.uiFont(), 32, FlxColor.CYAN, CENTER);
    title.screenCenter(X);
    add(title);

    var label = new FlxText(panel.x + 40, panel.y + 80, 0, "请输入：", 24);
    label.setFormat(Paths.uiFont(), 24, FlxColor.WHITE);
    add(label);

    inputText = new FlxInputText(panel.x + 40, panel.y + 120, Std.int(panel.width - 80), "", 24);
    inputText.setFormat(Paths.uiFont(), 24, FlxColor.WHITE, CENTER);
    inputText.background = true;
    inputText.backgroundColor = FlxColor.GRAY;
    inputText.borderStyle = FlxTextBorderStyle.OUTLINE;
    inputText.borderColor = FlxColor.BLACK;
    inputText.borderSize = 2;
    inputText.textField.maxChars = 12;
    add(inputText);

    confirmBtn = new FlxButton(panel.x + panel.width / 2 - 60, panel.y + panel.height - 70, "确认", submit);
    confirmBtn.makeGraphic(120, 40, FlxColor.fromRGB(80, 80, 200));
    confirmBtn.label.setFormat(Paths.uiFont(), 24, FlxColor.WHITE, CENTER);
    confirmBtn.label.borderStyle = OUTLINE;
    confirmBtn.label.borderColor = FlxColor.BLACK;
    confirmBtn.label.borderSize = 1;
    add(confirmBtn);

    resultText = new FlxText(panel.x + 40, panel.y + 180, Std.int(panel.width - 80), "", 22);
    resultText.setFormat(Paths.uiFont(), 22, FlxColor.YELLOW, CENTER);
    // 口令的反馈（比如"已解锁 N 个周目…"）比一行长，折行显示而不是溢出面板外。
    resultText.wordWrap = true;
    resultText.screenCenter(X);
    add(resultText);

    closeBtn = new FlxButton(panel.x + panel.width - 50, panel.y + 10, "✕", function()
    {
      FlxG.state.closeSubState();
    });
    closeBtn.makeGraphic(30, 30, FlxColor.RED);
    closeBtn.label.setFormat(Paths.uiFont(), 24, FlxColor.WHITE, CENTER);
    add(closeBtn);
  }

  /**
   * Handle whatever the player typed.
   *
   * The box accepts digits (the numeric codes handled by `NumberCodeSubState.triggerEffect()`)
   * and the text cheats from `CheatCodes`.
   */
  function submit():Void
  {
    // The perfect-score job writes the save file in chunks; starting a second one on top would
    // interleave two writers.
    if (job != null) return;

    var raw:String = inputText.text.trim();
    if (raw == "")
    {
      resultText.text = "请输入";
      return;
    }

    var code:String = raw.toLowerCase();

    if (code == CheatCodes.ALL_WEEK)
    {
      resultText.text = CheatCodes.unlockAllWeeks();
      return;
    }

    if (code == CheatCodes.ALL_PERFECT)
    {
      job = CheatCodes.createAllPerfectJob();
      resultText.text = job.progress;
      return;
    }

    var value:Null<Int> = Std.parseInt(raw);
    if (value == null)
    {
      resultText.text = "无效的口令";
      return;
    }

    NumberCodeSubState.triggerEffect(value);
    resultText.text = "已输入：" + value;
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (job != null)
    {
      job.step();

      // 只差一两帧就写完，期间不接受任何输入：半路关掉界面会让人以为成绩已经写进去了。
      resultText.text = job.done ? job.summary : job.progress;
      if (job.done) job = null;
      return;
    }

    if (FlxG.keys.justPressed.ENTER) submit();
    if (FlxG.keys.justPressed.ESCAPE) FlxG.state.closeSubState();
  }
}
