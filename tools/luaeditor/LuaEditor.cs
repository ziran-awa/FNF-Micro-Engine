// Micro Lua 编辑器 —— 给 Psych 模组的 .lua 脚本用的独立编辑器。
//
// 为什么是独立程序而不是塞进游戏：游戏里的编辑器（PsychLuaEditorState）受 flixel 文本区限制，
// 一次只能显示一屏、没有行号/查找/高亮。写谱面脚本时这些是刚需，而游戏是个全屏 State，
// 在里面塞一个真正的代码编辑器不划算。
//
// 与游戏的约定（改这里之前先看 source/funkin/ui/debug/lua/ExternalLuaEditor.hx）：
//   1. 命令行第一个参数 = 要打开的文件（游戏会传当前脚本的绝对路径）；
//   2. 退出游戏侧会重新读盘并载入，所以这里**不要**留未保存的修改问「要不要保存」——
//      关闭时如果有修改，弹一次确认，用户选「是」就保存；
//   3. 保存前写一份 .bak，和游戏内编辑器一致（都是「改坏了能退一步」）。
//
// 目标框架：C# 5 / .NET Framework 4.x（Windows 自带）。所以：
//   · 不用字符串插值、不用 ?. 、不用表达式体成员、不用 nameof、不用自动属性初始化器；
//   · 这些写法在 Roslyn 上也能编译，build.bat 会优先用 Roslyn（更快、报错更清楚）。

using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Forms;

namespace MicroLuaEditor
{
    internal static class Program
    {
        [STAThread]
        private static void Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            string path = null;
            if (args.Length > 0)
            {
                path = args[0];
            }

            Application.Run(new EditorForm(path));
        }
    }

    /// <summary>Lua 语法着色规则。全部用一条正则的命名分组一次扫完。</summary>
    internal static class LuaSyntax
    {
        public static readonly Color Background = Color.FromArgb(0x1E, 0x1E, 0x1E);
        public static readonly Color Foreground = Color.FromArgb(0xD4, 0xD4, 0xD4);
        public static readonly Color GutterBackground = Color.FromArgb(0x25, 0x25, 0x26);
        public static readonly Color GutterForeground = Color.FromArgb(0x85, 0x85, 0x85);
        public static readonly Color GutterCurrent = Color.FromArgb(0xC6, 0xC6, 0xC6);
        public static readonly Color Comment = Color.FromArgb(0x6A, 0x99, 0x55);
        public static readonly Color Str = Color.FromArgb(0xCE, 0x91, 0x78);
        public static readonly Color Number = Color.FromArgb(0xB5, 0xCE, 0xA8);
        public static readonly Color Keyword = Color.FromArgb(0x56, 0x9C, 0xD6);
        public static readonly Color Api = Color.FromArgb(0xDC, 0xDC, 0xAA);
        public static readonly Color Global = Color.FromArgb(0x9C, 0xDC, 0xFE);

        // Psych 引擎里最常用的 API 名。只为着色服务，漏几个不影响任何功能。
        private const string ApiNames =
            "luaSpriteExists|luaTextExists|addLuaScript|addHScript|addLuaSprite|addLuaText|removeLuaSprite|removeLuaText|" +
            "makeLuaSprite|makeLuaText|makeAnimatedLuaSprite|makeGraphic|setProperty|getProperty|setObjectOrder|" +
            "setObjectCamera|getObjectOrder|getPropertyFromGroup|setPropertyFromGroup|doTweenX|doTweenY|doTweenAngle|" +
            "doTweenAlpha|doTweenZoom|doTweenColor|doTweenShake|doTweenHealth|doTweenFloat|cancelTween|" +
            "scaleObject|screenCenter|setScrollFactor|setLuaSpriteScrollFactor|updateHitbox|objectPlayAnimation|" +
            "playAnim|setGraphicSize|setTextString|setTextSize|setTextWidth|setTextFont|setTextColor|setTextBorder|" +
            "setTextAlignment|setTextAutoSize|setObjectShader|cameraSetTarget|cameraShake|cameraFlash|" +
            "triggerEvent|runHaxeCode|runHaxeFunction|startTween|addAnimationByPrefix|addAnimation|" +
            "getRandomInt|getRandomFloat|getRandomBool|randomInt|randomFloat|debugPrint|close|" +
            "playSound|stopSound|playMusic|pauseSound|resumeSound|setSoundVolume|soundFadeIn|soundFadeOut|" +
            "setHealth|addHealth|setScore|addScore|setObjectOpacity|setSpriteShader|initLuaShader|" +
            "setOnScripts|runTimer|setShaderFloat|setShaderBool|setBlendMode|getColorFromHex|getTextWidth|" +
            "getObjectX|getObjectY|setObjectX|setObjectY|noteTweenX|noteTweenY|noteTweenAlpha|noteTweenAngle|" +
            "noteTweenDirection|setCharacterX|setCharacterY|getMidpointX|getMidpointY|addCharacterToList|" +
            "setObjectScale|setObjectColor|setObjectAlpha|setObjectVisible|loopSound|stopSound";

        // 每帧由引擎灌进来的全局变量（见 PsychLuaManager.publishGlobals）。
        private const string GlobalNames =
            "curStep|curBeat|curStepHit|curBeatHit|curSection|curDecStep|curDecBeat|mustHitSection|" +
            "score|misses|hits|health|songName|songPath|bpm|scrollSpeed|stepCrochet|crochet|" +
            "screenWidth|screenHeight|playbackRate|cameraZoom|camZoom|camHUD|boyfriend|dad|gf|" +
            "boyfriendName|dadName|gfName|inGameOver|inPause|startedCountdown|isStoryMode|" +
            "difficulty|difficultyName|weekName|songLength|curBpm|maxScore|hitNotes|totalNotesPlayed";

        private static Regex _regex;

        public static Regex Tokenizer
        {
            get
            {
                if (_regex == null)
                {
                    string pattern =
                        // Lua 长注释 --[[ ... ]] 要在普通注释之前，否则 -- 先吃掉它。
                        @"(?<comment>--\[\[[\s\S]*?\]\]|--[^\n]*)" +
                        @"|(?<string>""(?:[^""\\\n]|\\.)*""|'(?:[^'\\\n]|\\.)*'|\[\[[\s\S]*?\]\])" +
                        @"|(?<number>\b(?:0[xX][0-9a-fA-F]+|\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)\b)" +
                        @"|(?<keyword>\b(?:and|break|do|else|elseif|end|false|for|function|goto|if|in|local|nil|not|or|repeat|return|then|true|until|while)\b)" +
                        @"|(?<call>\b(?:" + ApiNames + @")\b)" +
                        @"|(?<global>\b(?:" + GlobalNames + @")\b)";

                    _regex = new Regex(pattern, RegexOptions.Compiled | RegexOptions.ExplicitCapture);
                }

                return _regex;
            }
        }

        public static Color ColorFor(string group)
        {
            if (group == "comment") return Comment;
            if (group == "string") return Str;
            if (group == "number") return Number;
            if (group == "keyword") return Keyword;
            if (group == "call") return Api;
            if (group == "global") return Global;
            return Foreground;
        }

        /// <summary>返回 (起点, 长度, 颜色) 列表，按位置升序。</summary>
        public static List<Token> Scan(string text)
        {
            List<Token> result = new List<Token>();
            Match match = Tokenizer.Match(text);
            while (match.Success)
            {
                string groupName = null;
                Color color = Foreground;

                if (match.Groups["comment"].Success)
                {
                    groupName = "comment";
                }
                else if (match.Groups["string"].Success)
                {
                    groupName = "string";
                }
                else if (match.Groups["number"].Success)
                {
                    groupName = "number";
                }
                else if (match.Groups["keyword"].Success)
                {
                    groupName = "keyword";
                }
                else if (match.Groups["call"].Success)
                {
                    groupName = "call";
                }
                else if (match.Groups["global"].Success)
                {
                    groupName = "global";
                }

                if (groupName != null)
                {
                    color = ColorFor(groupName);
                    result.Add(new Token(match.Index, match.Length, color));
                }

                match = match.NextMatch();
            }

            return result;
        }
    }

    internal struct Token
    {
        public readonly int Index;
        public readonly int Length;
        public readonly Color Color;

        public Token(int index, int length, Color color)
        {
            Index = index;
            Length = length;
            Color = color;
        }
    }

    /// <summary>左侧行号槽。跟着 RichTextBox 的滚动/换行实时重画。</summary>
    internal sealed class LineNumberStrip : Control
    {
        private readonly RichTextBox _editor;

        public LineNumberStrip(RichTextBox editor)
        {
            _editor = editor;
            SetStyle(ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.AllPaintingInWmPaint
                | ControlStyles.UserPaint, true);
            BackColor = LuaSyntax.GutterBackground;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.Clear(LuaSyntax.GutterBackground);
            if (_editor == null || _editor.TextLength == 0)
            {
                return;
            }

            using (SolidBrush brush = new SolidBrush(LuaSyntax.GutterForeground))
            using (SolidBrush current = new SolidBrush(LuaSyntax.GutterCurrent))
            using (Font font = new Font("Consolas", 9.5f))
            {
                int firstChar = _editor.GetCharIndexFromPosition(new Point(1, 1));
                int firstLine = _editor.GetLineFromCharIndex(firstChar);
                int lastChar = _editor.GetCharIndexFromPosition(new Point(1, Math.Max(1, _editor.ClientSize.Height - 2)));
                int lastLine = _editor.GetLineFromCharIndex(lastChar);
                int caretLine = _editor.GetLineFromCharIndex(_editor.SelectionStart);

                for (int line = firstLine; line <= lastLine + 1; line++)
                {
                    int start = _editor.GetFirstCharIndexFromLine(line);
                    if (start < 0)
                    {
                        continue;
                    }

                    Point position = _editor.GetPositionFromCharIndex(start);
                    string label = (line + 1).ToString();
                    SizeF size = e.Graphics.MeasureString(label, font);
                    float x = Width - size.Width - 8;

                    e.Graphics.DrawString(label, font, line == caretLine ? current : brush, x, position.Y);
                }
            }
        }
    }

    /// <summary>“转到行”用的小输入框。</summary>
    internal sealed class PromptForm : Form
    {
        public string Value
        {
            get { return _box.Text; }
        }

        private readonly TextBox _box;

        public PromptForm(string title, string label, string initial)
        {
            Text = title;
            FormBorderStyle = FormBorderStyle.FixedDialog;
            StartPosition = FormStartPosition.CenterParent;
            MaximizeBox = false;
            MinimizeBox = false;
            ShowInTaskbar = false;
            ClientSize = new Size(320, 116);

            Label caption = new Label();
            caption.Text = label;
            caption.AutoSize = true;
            caption.Location = new Point(14, 14);
            Controls.Add(caption);

            _box = new TextBox();
            _box.Text = initial;
            _box.Location = new Point(14, 40);
            _box.Width = 292;
            Controls.Add(_box);

            Button ok = new Button();
            ok.Text = "确定";
            ok.DialogResult = DialogResult.OK;
            ok.Location = new Point(146, 76);
            ok.Width = 76;
            Controls.Add(ok);

            Button cancel = new Button();
            cancel.Text = "取消";
            cancel.DialogResult = DialogResult.Cancel;
            cancel.Location = new Point(230, 76);
            cancel.Width = 76;
            Controls.Add(cancel);

            AcceptButton = ok;
            CancelButton = cancel;
        }

        protected override void OnShown(EventArgs e)
        {
            base.OnShown(e);
            _box.Focus();
            _box.SelectAll();
        }
    }

    internal sealed class EditorForm : Form
    {
        private const string AppName = "Micro Lua 编辑器";

        // 原文件的换行风格与 BOM 在打开时探测，保存时按原样还原（否则一次保存就会把
        // 整个文件重写成另一种换行，版本管理里看着像「整文件改动」）。
        private string _newline;
        private bool _hadBom;

        private RichTextBox _editor;
        private LineNumberStrip _gutter;
        private Panel _editorHost;
        private StatusStrip _status;
        private ToolStripStatusLabel _statusPosition;
        private ToolStripStatusLabel _statusInfo;
        private ToolStripStatusLabel _statusMessage;
        private ToolStripStatusLabel _statusPath;
        private ToolStrip _toolbar;
        private Panel _findPanel;
        private TextBox _findBox;
        private CheckBox _findCase;
        private Timer _gutterTimer;
        private Timer _highlightTimer;

        private string _filePath;
        private bool _modified;
        private bool _highlighting;

        public EditorForm(string filePath)
        {
            _newline = "\r\n";
            _hadBom = false;

            Text = AppName;
            MinimumSize = new Size(640, 420);
            StartPosition = FormStartPosition.CenterScreen;
            Size = new Size(1040, 720);
            KeyPreview = true;
            BackColor = LuaSyntax.Background;
            ForeColor = LuaSyntax.Foreground;

            BuildUi();
            Hooks();

            if (!string.IsNullOrEmpty(filePath) && File.Exists(filePath))
            {
                LoadFile(filePath);
            }
        }

        // ------------------------------------------------------------------ UI

        private void BuildUi()
        {
            _toolbar = new ToolStrip();
            _toolbar.GripStyle = ToolStripGripStyle.Hidden;
            _toolbar.RenderMode = ToolStripRenderMode.System;
            _toolbar.Padding = new Padding(4, 2, 4, 2);

            AddTool("保存 (Ctrl+S)", delegate { SaveFile(false); });
            AddTool("另存为", delegate { SaveFile(true); });
            AddTool("重新载入 (Ctrl+R)", delegate { ReloadFile(); });
            _toolbar.Items.Add(new ToolStripSeparator());
            AddTool("查找 (Ctrl+F)", delegate { ShowFind(); });
            AddTool("转到行 (Ctrl+G)", delegate { GoToLine(); });

            _editor = new RichTextBox();
            _editor.Dock = DockStyle.Fill;
            _editor.BorderStyle = BorderStyle.None;
            _editor.BackColor = LuaSyntax.Background;
            _editor.ForeColor = LuaSyntax.Foreground;
            _editor.Font = new Font("Consolas", 11f);
            _editor.WordWrap = false;
            _editor.AcceptsTab = true;
            _editor.DetectUrls = false;
            _editor.HideSelection = false;
            _editor.ScrollBars = RichTextBoxScrollBars.ForcedBoth;
            _editor.ShowSelectionMargin = false;

            _gutter = new LineNumberStrip(_editor);
            _gutter.Dock = DockStyle.Fill;

            // 用 TableLayoutPanel 而不是两个 Dock：Dock 的先后顺序在 WinForms 里反直觉，
            // 行号槽要么被覆盖、要么把编辑区挤成 0 宽。
            TableLayoutPanel layout = new TableLayoutPanel();
            layout.Dock = DockStyle.Fill;
            layout.ColumnCount = 2;
            layout.RowCount = 1;
            layout.Margin = new Padding(0);
            layout.Padding = new Padding(0);
            layout.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 56f));
            layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f));
            layout.Controls.Add(_gutter, 0, 0);
            layout.Controls.Add(_editor, 1, 0);

            _editorHost = new Panel();
            _editorHost.Dock = DockStyle.Fill;
            _editorHost.Padding = new Padding(0);
            _editorHost.Controls.Add(layout);

            _findPanel = BuildFindPanel();

            _statusPosition = new ToolStripStatusLabel();
            _statusPosition.Text = "行 1, 列 1";
            _statusPosition.BorderSides = ToolStripStatusLabelBorderSides.Right;
            _statusPosition.BorderStyle = Border3DStyle.Etched;

            _statusInfo = new ToolStripStatusLabel();
            _statusInfo.Text = "";
            _statusInfo.BorderSides = ToolStripStatusLabelBorderSides.Right;
            _statusInfo.BorderStyle = Border3DStyle.Etched;

            _statusMessage = new ToolStripStatusLabel();
            _statusMessage.Text = "就绪";
            _statusMessage.BorderSides = ToolStripStatusLabelBorderSides.Right;
            _statusMessage.BorderStyle = Border3DStyle.Etched;

            _statusPath = new ToolStripStatusLabel();
            _statusPath.Text = "";
            _statusPath.Spring = true;
            _statusPath.TextAlign = ContentAlignment.MiddleLeft;

            _status = new StatusStrip();
            _status.SizingGrip = true;
            _status.Items.Add(_statusPosition);
            _status.Items.Add(_statusInfo);
            _status.Items.Add(_statusMessage);
            _status.Items.Add(_statusPath);

            Controls.Add(_editorHost);
            Controls.Add(_findPanel);
            Controls.Add(_status);
            Controls.Add(_toolbar);
        }

        private void AddTool(string text, EventHandler handler)
        {
            ToolStripButton button = new ToolStripButton();
            button.Text = text;
            button.DisplayStyle = ToolStripItemDisplayStyle.Text;
            button.Click += handler;
            _toolbar.Items.Add(button);
        }

        private Panel BuildFindPanel()
        {
            Panel panel = new Panel();
            panel.Dock = DockStyle.Top;
            panel.Height = 36;
            panel.Visible = false;
            panel.BackColor = LuaSyntax.GutterBackground;

            Label label = new Label();
            label.Text = "查找：";
            label.AutoSize = true;
            label.Location = new Point(10, 10);
            label.ForeColor = LuaSyntax.Foreground;
            panel.Controls.Add(label);

            _findBox = new TextBox();
            _findBox.Location = new Point(58, 6);
            _findBox.Width = 260;
            panel.Controls.Add(_findBox);

            _findCase = new CheckBox();
            _findCase.Text = "区分大小写";
            _findCase.AutoSize = true;
            _findCase.Location = new Point(330, 8);
            _findCase.ForeColor = LuaSyntax.Foreground;
            panel.Controls.Add(_findCase);

            Button next = new Button();
            next.Text = "下一个";
            next.Location = new Point(430, 5);
            next.Width = 78;
            next.Click += delegate { FindNext(true); };
            panel.Controls.Add(next);

            Button previous = new Button();
            previous.Text = "上一个";
            previous.Location = new Point(514, 5);
            previous.Width = 78;
            previous.Click += delegate { FindNext(false); };
            panel.Controls.Add(previous);

            Button close = new Button();
            close.Text = "关闭";
            close.Location = new Point(598, 5);
            close.Width = 70;
            close.Click += delegate { HideFind(); };
            panel.Controls.Add(close);

            return panel;
        }

        private void Hooks()
        {
            _editor.TextChanged += delegate
            {
                if (_highlighting)
                {
                    return;
                }

                if (!_modified)
                {
                    _modified = true;
                    UpdateTitle();
                }

                // 不立刻着色：连续打字时每条按键都重排全文会把光标吃掉，
                // 攒 140ms 之后一次性重画（见 _highlightTimer）。
                ScheduleHighlight();
            };

            _editor.SelectionChanged += delegate
            {
                UpdatePosition();
                if (_gutter != null)
                {
                    _gutter.Invalidate();
                }
            };

            _editor.VScroll += delegate { if (_gutter != null) _gutter.Invalidate(); };
            _editor.HScroll += delegate { if (_gutter != null) _gutter.Invalidate(); };
            _editor.Resize += delegate { if (_gutter != null) _gutter.Invalidate(); };
            _editor.KeyDown += OnEditorKeyDown;
            _editor.MouseUp += delegate { ScheduleHighlight(); };

            _findBox.KeyDown += delegate(object sender, KeyEventArgs e)
            {
                if (e.KeyCode == Keys.Enter)
                {
                    e.SuppressKeyPress = true;
                    FindNext(!e.Shift);
                }
                else if (e.KeyCode == Keys.Escape)
                {
                    e.SuppressKeyPress = true;
                    HideFind();
                }
            };

            _gutterTimer = new Timer();
            _gutterTimer.Interval = 40;
            _gutterTimer.Tick += delegate
            {
                if (_gutter != null && _gutter.Visible)
                {
                    _gutter.Invalidate();
                }
            };
            _gutterTimer.Start();

            _highlightTimer = new Timer();
            _highlightTimer.Interval = 140;
            _highlightTimer.Tick += delegate
            {
                _highlightTimer.Stop();
                ApplyHighlight();
            };

            FormClosing += OnFormClosing;
        }

        // ------------------------------------------------------------- 文件读写

        private void LoadFile(string path)
        {
            try
            {
                byte[] raw = File.ReadAllBytes(path);
                bool bom = raw.Length >= 3 && raw[0] == 0xEF && raw[1] == 0xBB && raw[2] == 0xBF;
                string text = new UTF8Encoding(false).GetString(raw, bom ? 3 : 0, raw.Length - (bom ? 3 : 0));

                // RichTextBox 只认 \n，保存时再按原文件的换行风格还原。
                string newline = "\n";
                if (text.IndexOf("\r\n") >= 0)
                {
                    newline = "\r\n";
                }
                else if (text.IndexOf('\r') >= 0)
                {
                    newline = "\r";
                }

                _newline = newline;
                _hadBom = bom;

                _filePath = Path.GetFullPath(path);
                _editor.Text = text.Replace("\r\n", "\n").Replace("\r", "\n");
                _editor.SelectionStart = 0;
                _editor.SelectionLength = 0;
                _modified = false;

                UpdateTitle();
                UpdatePathLabel();
                UpdatePosition();
                ApplyHighlight();
                _editor.Focus();
            }
            catch (Exception error)
            {
                MessageBox.Show(this, "读取失败：" + error.Message, AppName, MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
        }

        private void SaveFile(bool forceDialog)
        {
            string target = _filePath;

            if (forceDialog || string.IsNullOrEmpty(target))
            {
                using (SaveFileDialog dialog = new SaveFileDialog())
                {
                    dialog.Filter = "Lua 脚本 (*.lua)|*.lua|所有文件 (*.*)|*.*";
                    dialog.FileName = target ?? "script.lua";
                    if (dialog.ShowDialog(this) != DialogResult.OK)
                    {
                        return;
                    }

                    target = dialog.FileName;
                }
            }

            try
            {
                if (File.Exists(target))
                {
                    File.Copy(target, target + ".bak", true);
                }

                string text = _editor.Text.Replace("\r\n", "\n").Replace("\r", "\n");
                if (_newline == "\r\n")
                {
                    text = text.Replace("\n", "\r\n");
                }
                else if (_newline == "\r")
                {
                    text = text.Replace("\n", "\r");
                }

                Encoding encoding = new UTF8Encoding(_hadBom);
                File.WriteAllText(target, text, encoding);

                _filePath = Path.GetFullPath(target);
                _modified = false;
                UpdateTitle();
                UpdatePathLabel();
                SetInfo("已保存（备份 .bak 已更新）", Color.FromArgb(0x4E, 0xC9, 0x8B));
            }
            catch (Exception error)
            {
                MessageBox.Show(this, "保存失败：" + error.Message, AppName, MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
        }

        private void ReloadFile()
        {
            if (string.IsNullOrEmpty(_filePath) || !File.Exists(_filePath))
            {
                return;
            }

            if (_modified)
            {
                DialogResult answer = MessageBox.Show(this, "放弃当前修改并重新载入？", AppName,
                    MessageBoxButtons.YesNo, MessageBoxIcon.Question);
                if (answer != DialogResult.Yes)
                {
                    return;
                }
            }

            LoadFile(_filePath);
            SetInfo("已重新载入", Color.FromArgb(0x9C, 0xDC, 0xFE));
        }

        private void OnFormClosing(object sender, FormClosingEventArgs e)
        {
            if (!_modified)
            {
                return;
            }

            DialogResult answer = MessageBox.Show(this, "文件已修改，保存后关闭？", AppName,
                MessageBoxButtons.YesNoCancel, MessageBoxIcon.Question);

            if (answer == DialogResult.Cancel)
            {
                e.Cancel = true;
                return;
            }

            if (answer == DialogResult.Yes)
            {
                SaveFile(false);
                if (_modified)
                {
                    e.Cancel = true;
                }
            }
        }

        // ---------------------------------------------------------------- 编辑

        private void OnEditorKeyDown(object sender, KeyEventArgs e)
        {
            if (e.Control && e.KeyCode == Keys.S)
            {
                e.SuppressKeyPress = true;
                SaveFile(false);
                return;
            }

            if (e.KeyCode == Keys.Tab)
            {
                e.SuppressKeyPress = true;

                if (e.Shift)
                {
                    DedentSelection();
                }
                else
                {
                    _editor.SelectedText = "    ";
                }

                return;
            }

            if (e.KeyCode == Keys.Enter)
            {
                e.SuppressKeyPress = true;
                InsertNewlineWithIndent();
                return;
            }

            if (e.KeyCode == Keys.Escape && _findPanel.Visible)
            {
                e.SuppressKeyPress = true;
                HideFind();
            }
        }

        private void InsertNewlineWithIndent()
        {
            int caret = _editor.SelectionStart;
            string text = _editor.Text;

            int lineStart = text.LastIndexOf('\n', Math.Max(0, caret - 1));
            lineStart = lineStart < 0 ? 0 : lineStart + 1;

            string prefix = text.Substring(lineStart, caret - lineStart);
            StringBuilder indent = new StringBuilder();
            for (int i = 0; i < prefix.Length; i++)
            {
                if (prefix[i] == ' ' || prefix[i] == '\t')
                {
                    indent.Append(prefix[i]);
                }
                else
                {
                    break;
                }
            }

            string trimmed = prefix.TrimEnd();
            bool opensBlock =
                trimmed.EndsWith("then", StringComparison.Ordinal)
                || trimmed.EndsWith("do", StringComparison.Ordinal)
                || trimmed.EndsWith("else", StringComparison.Ordinal)
                || trimmed.EndsWith("repeat", StringComparison.Ordinal)
                || trimmed.EndsWith("function", StringComparison.Ordinal)
                || (trimmed.EndsWith(")", StringComparison.Ordinal) && trimmed.IndexOf("function") >= 0);

            string insert = "\n" + indent;
            if (opensBlock)
            {
                insert += "    ";
            }

            _editor.SelectedText = insert;
            _editor.ScrollToCaret();
        }

        private void DedentSelection()
        {
            int start = _editor.SelectionStart;
            int length = _editor.SelectionLength;
            if (length == 0)
            {
                // 单光标：删掉光标前最多 4 个空格。
                int remove = 0;
                while (remove < 4 && start - remove - 1 >= 0 && _editor.Text[start - remove - 1] == ' ')
                {
                    remove++;
                }

                if (remove > 0)
                {
                    _editor.Select(start - remove, remove);
                    _editor.SelectedText = "";
                }

                return;
            }

            int firstLine = _editor.GetLineFromCharIndex(start);
            int lastLine = _editor.GetLineFromCharIndex(start + length);
            for (int line = lastLine; line >= firstLine; line--)
            {
                int lineStart = _editor.GetFirstCharIndexFromLine(line);
                if (lineStart < 0)
                {
                    continue;
                }

                int remove = 0;
                while (remove < 4 && lineStart + remove < _editor.TextLength && _editor.Text[lineStart + remove] == ' ')
                {
                    remove++;
                }

                if (remove > 0)
                {
                    _editor.Select(lineStart, remove);
                    _editor.SelectedText = "";
                }
            }

            int newStart = _editor.GetFirstCharIndexFromLine(firstLine);
            int newEnd = _editor.GetFirstCharIndexFromLine(lastLine + 1);
            if (newEnd < 0)
            {
                newEnd = _editor.TextLength;
            }

            _editor.Select(Math.Max(0, newStart), Math.Max(0, newEnd - newStart - 1));
        }

        // ------------------------------------------------------------ 查找/定位

        private void ShowFind()
        {
            _findPanel.Visible = true;
            string selected = _editor.SelectedText;
            if (!string.IsNullOrEmpty(selected) && selected.IndexOf('\n') < 0)
            {
                _findBox.Text = selected;
            }

            _findBox.Focus();
            _findBox.SelectAll();
        }

        private void HideFind()
        {
            _findPanel.Visible = false;
            _editor.Focus();
        }

        private void FindNext(bool forward)
        {
            string needle = _findBox.Text;
            if (string.IsNullOrEmpty(needle))
            {
                return;
            }

            RichTextBoxFinds options = _findCase.Checked ? RichTextBoxFinds.MatchCase : RichTextBoxFinds.None;

            int start;
            if (forward)
            {
                start = _editor.SelectionStart + Math.Max(1, _editor.SelectionLength);
                if (start >= _editor.TextLength)
                {
                    start = 0;
                }
            }
            else
            {
                start = _editor.SelectionStart - 1;
                if (start < 0)
                {
                    start = _editor.TextLength;
                }

                options |= RichTextBoxFinds.Reverse;
            }

            int found = _editor.Find(needle, start, options);
            if (found < 0)
            {
                SetInfo("没有找到：" + needle, Color.FromArgb(0xF5, 0x9E, 0x0B));
                return;
            }

            _editor.Select(found, needle.Length);
            _editor.ScrollToCaret();
            _editor.Focus();
            SetInfo("找到 @" + (_editor.GetLineFromCharIndex(found) + 1) + " 行", Color.FromArgb(0x9C, 0xDC, 0xFE));
        }

        private void GoToLine()
        {
            using (PromptForm prompt = new PromptForm("转到行", "行号：", (_editor.GetLineFromCharIndex(_editor.SelectionStart) + 1).ToString()))
            {
                if (prompt.ShowDialog(this) != DialogResult.OK)
                {
                    return;
                }

                int line;
                if (!int.TryParse(prompt.Value.Trim(), out line))
                {
                    return;
                }

                line = Math.Max(1, Math.Min(line, _editor.Lines.Length));
                int index = _editor.GetFirstCharIndexFromLine(line - 1);
                if (index < 0)
                {
                    return;
                }

                _editor.Select(index, 0);
                _editor.ScrollToCaret();
                _editor.Focus();
            }
        }

        // -------------------------------------------------------------- 着色/状态

        private void ScheduleHighlight()
        {
            _highlightTimer.Stop();
            _highlightTimer.Start();
        }

        [DllImport("user32.dll", CharSet = CharSet.Auto)]
        private static extern IntPtr SendMessage(IntPtr hWnd, int msg, int wParam, int lParam);

        private const int WM_SETREDRAW = 0x000B;

        private void ApplyHighlight()
        {
            if (_editor == null || _editor.TextLength == 0 || _highlighting)
            {
                return;
            }

            if (_editor.TextLength > 400000)
            {
                // 超大文件（几 MB 的生成脚本）不做全量着色，保命要紧。
                SetInfo("文件过大，已跳过语法着色", Color.FromArgb(0xF5, 0x9E, 0x0B));
                return;
            }

            _highlighting = true;
            int caret = _editor.SelectionStart;
            int selectionLength = _editor.SelectionLength;

            SendMessage(_editor.Handle, WM_SETREDRAW, 0, 0);
            _editor.SuspendLayout();

            try
            {
                string text = _editor.Text;

                _editor.SelectAll();
                _editor.SelectionColor = LuaSyntax.Foreground;

                List<Token> tokens = LuaSyntax.Scan(text);
                for (int i = 0; i < tokens.Count; i++)
                {
                    _editor.Select(tokens[i].Index, tokens[i].Length);
                    _editor.SelectionColor = tokens[i].Color;
                }

                _editor.Select(Math.Min(caret, _editor.TextLength), 0);
                if (selectionLength > 0)
                {
                    _editor.Select(Math.Min(caret, _editor.TextLength),
                        Math.Min(selectionLength, _editor.TextLength - Math.Min(caret, _editor.TextLength)));
                }
            }
            finally
            {
                _editor.ResumeLayout();
                SendMessage(_editor.Handle, WM_SETREDRAW, 1, 0);
                _editor.Invalidate();
                _highlighting = false;
            }
        }

        private void UpdateTitle()
        {
            string name = string.IsNullOrEmpty(_filePath) ? "未命名" : Path.GetFileName(_filePath);
            Text = (_modified ? "*" : "") + name + " — " + AppName;
        }

        private void UpdatePathLabel()
        {
            if (_statusPath != null)
            {
                _statusPath.Text = _filePath ?? "";
            }
        }

        private void SetInfo(string text, Color color)
        {
            if (_statusMessage != null)
            {
                _statusMessage.Text = text;
                _statusMessage.ForeColor = color;
            }
        }

        private void UpdatePosition()
        {
            if (_statusPosition == null || _editor == null)
            {
                return;
            }

            int caret = _editor.SelectionStart;
            int line = _editor.GetLineFromCharIndex(caret) + 1;
            int lineStart = _editor.GetFirstCharIndexFromLine(line - 1);
            int column = caret - (lineStart < 0 ? 0 : lineStart) + 1;

            _statusPosition.Text = "行 " + line + ", 列 " + column;

            if (_statusInfo != null)
            {
                int totalLines = _editor.GetLineFromCharIndex(_editor.TextLength) + 1;
                _statusInfo.Text = totalLines + " 行 / " + _editor.TextLength + " 字符";
            }
        }
    }
}
