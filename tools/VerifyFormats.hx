/**
 * Standalone checks for the format translation layer.
 *
 * Run it without building the game:
 *
 * ```
 * haxe -cp source -cp tools -main VerifyFormats --interp
 * ```
 *
 * The modules under test (`modformat.ChartFormats`, `modformat.CodenameCharacterXml`,
 * `modformat.CodenameStageXml`, `modformat.HScriptPreprocess`) deliberately have no engine
 * dependencies, so this compiles in a second and can be run on every change. That is the whole
 * point of keeping them separate from `CodenameModHandler`, which needs the filesystem and flixel.
 */
class VerifyFormats
{
  static var failures:Int = 0;

  public static function main():Void
  {
    checkCodenameChart();
    checkCodenameChartCharacters();
    checkVSliceChart();
    checkLegacyChartPassesThrough();
    checkOpponentSectionFlipsLanes();
    checkCharacterXml();
    checkStageXml();
    checkStageMemoryGroups();
    checkHScriptPreprocess();

    if (failures == 0)
    {
      Sys.println('All format checks passed.');
      return;
    }

    Sys.println('$failures check(s) FAILED.');
    Sys.exit(1);
  }

  /* ===================== charts ===================== */

  /**
   * A Codename chart: two strum lines, notes on both sides, one BPM.
   *
   * BPM 120 with 4 steps per beat gives 125 ms per step and 2000 ms per 4-beat measure, so a note
   * at 1000 ms lands in section 0 and one at 2500 ms in section 1.
   */
  static function checkCodenameChart():Void
  {
    var chart:Dynamic = {
      codenameChart: true,
      meta: {name: 'Test Song', bpm: 120, beatsPerMeasure: 4},
      scrollSpeed: 2.0,
      stage: 'test-stage',
      strumLines: [
        {
          type: 0,
          characters: ['dad'],
          notes: [
            {time: 0.0, id: 0, sLen: 0.0},
            {time: 500.0, id: 3, sLen: 250.0}
          ]
        },
        {
          type: 1,
          characters: ['bf'],
          notes: [
            {time: 900.0, id: 1, sLen: 0.0},
            {time: 1100.0, id: 0, sLen: 0.0},
            {time: 2500.0, id: 2, sLen: 0.0}
          ]
        }
      ],
      events: [{name: 'Camera Zoom', time: 100.0, params: ([1.2, ''] : Array<Dynamic>)}]
    };

    expect('codename format detected', Std.string(modformat.ChartFormats.detect(chart)) == 'Codename');
    expect('codename chart needs conversion', modformat.ChartFormats.needsConversion(chart));

    var legacy:Dynamic = modformat.ChartFormats.toLegacy(chart);
    if (!expect('codename chart converts', legacy != null)) return;

    expect('bpm carried over', legacy.bpm == 120.0);
    expect('speed carried over', legacy.speed == 2.0);
    expect('stage carried over', legacy.stage == 'test-stage');
    expect('song name carried over', legacy.song == 'Test Song');
    expect('two measures emitted', Std.isOfType(legacy.notes, Array) && (legacy.notes:Array<Dynamic>).length == 2);

    var sections:Array<Dynamic> = cast legacy.notes;
    var first:Array<Dynamic> = sections[0].sectionNotes;
    var second:Array<Dynamic> = sections[1].sectionNotes;

    expect('section 0 keeps player side (player 2 vs opponent 2)', sections[0].mustHitSection == true);
    expect('section 0 has 4 notes', first.length == 4);
    expect('section 1 has 1 note', second.length == 1);

    // Lanes: opponent notes sit at 4-7 while the player owns the section.
    expect('opponent lane 0 becomes 4', first[0][1] == 4);
    expect('opponent lane 3 becomes 7', first[1][1] == 7);
    expect('player lane kept at 0-3', first[2][1] == 1);
    expect('player lane 0 stays 0', first[3][1] == 0);
    expect('sustain length in ms', first[1][2] == 250.0);

    var events:Array<Dynamic> = legacy.events;
    expect('event converted', events.length == 1 && events[0][1][0][0] == 'Camera Zoom');
  }

  /**
   * A Codename chart's cast lives in its strum lines, never in `meta.json`.
   *
   * Mirrors the layout `qt rewired cne` actually ships: the opponent and player lines carry a
   * `characters` array, the Girlfriend line is marked `type: 2` (ADDITIONAL) together with an extra
   * all-CPU line, so `type` alone cannot tell Girlfriend from a fourth character - only `position`
   * can. A chart without `position` at all still has to resolve by `type` and then by line order.
   */
  static function checkCodenameChartCharacters():Void
  {
    var notes:Array<Dynamic> = [{time: 0.0, id: 0, sLen: 0.0}];

    var withPositions:Dynamic = {
      codenameChart: true,
      meta: {name: 'Cast', bpm: 120, beatsPerMeasure: 4},
      strumLines: [
        {type: 0, position: 'dad', characters: ['QT'], notes: notes},
        {type: 1, position: 'boyfriend', characters: ['BF-QT', 'BF'], notes: notes},
        {type: 2, position: 'girlfriend', characters: ['GF'], notes: notes},
        {type: 2, position: 'dad', characters: ['NENE'], notes: notes}
      ]
    };

    var legacy:Dynamic = modformat.ChartFormats.toLegacy(withPositions);
    if (!expect('codename cast converts', legacy != null)) return;

    expect('opponent from its strum line', legacy.player2 == 'QT');
    expect('player takes the first of several characters', legacy.player1 == 'BF-QT');
    expect('girlfriend found by position, not by type 2', legacy.gfVersion == 'GF');

    var noPositions:Dynamic = {
      codenameChart: true,
      meta: {name: 'Cast', bpm: 120, beatsPerMeasure: 4},
      strumLines: [
        {type: 0, characters: ['dad-alt'], notes: notes},
        {type: 1, characters: ['bf-alt'], notes: notes}
      ]
    };

    var fallback:Dynamic = modformat.ChartFormats.toLegacy(noPositions);
    if (!expect('codename cast without position converts', fallback != null)) return;

    expect('opponent by type', fallback.player2 == 'dad-alt');
    expect('player by type', fallback.player1 == 'bf-alt');
    expect('unnamed girlfriend keeps the default', fallback.gfVersion == 'gf');
  }

  /**
   * V-Slice chart: no BPM in the file, so it has to come from the song's `meta.json`.
   */
  static function checkVSliceChart():Void
  {
    var chart:Dynamic = {
      version: '2.0.0',
      scrollSpeed: 1.6,
      notes: [
        {t: 0.0, d: 0, l: 0.0},
        {t: 1000.0, d: 5, l: 100.0},
        {t: 3000.0, d: 2, l: 0.0}
      ],
      events: []
    };

    var meta:Dynamic = {
      name: 'V-Slice Song',
      bpm: 100,
      playData: {
        stage: 'meta-stage',
        characters: {player: 'bf-pixel', opponent: 'dad-pixel', girlfriend: 'gf'}
      }
    };

    expect('vslice format detected', Std.string(modformat.ChartFormats.detect(chart)) == 'VSlice');

    var legacy:Dynamic = modformat.ChartFormats.toLegacy(chart, meta);
    if (!expect('vslice chart converts', legacy != null)) return;

    expect('bpm taken from meta', legacy.bpm == 100.0);
    expect('stage taken from meta', legacy.stage == 'meta-stage');
    expect('player taken from meta', legacy.player1 == 'bf-pixel');
    expect('opponent taken from meta', legacy.player2 == 'dad-pixel');
    expect('song name taken from meta', legacy.song == 'V-Slice Song');
    expect('player lane 0 stays 0', (legacy.notes:Array<Dynamic>)[0].sectionNotes[0][1] == 0);
    expect('opponent lane 5 stays 5', (legacy.notes:Array<Dynamic>)[0].sectionNotes[1][1] == 5);
  }

  /**
   * Legacy charts must be left completely alone - the importer reads them natively.
   */
  static function checkLegacyChartPassesThrough():Void
  {
    var chart:Dynamic = {song: {notes: [], bpm: 150.0, speed: 2.0, song: 'Old'}};
    expect('legacy format detected', Std.string(modformat.ChartFormats.detect(chart)) == 'Legacy');
    expect('legacy chart left alone', modformat.ChartFormats.needsConversion(chart) == false);

    var psychV1:Dynamic = {
      song: {
        format: 'psych_v1',
        notes: [],
        bpm: 150.0
      }
    };
    expect('psych_v1 format detected', Std.string(modformat.ChartFormats.detect(psychV1)) == 'PsychV1');
    expect('psych_v1 chart left alone', modformat.ChartFormats.needsConversion(psychV1) == false);
  }

  /**
   * A section where the opponent sings must have `mustHitSection: false` **and** its notes moved
   * into lanes 0-3, otherwise both charts swap sides.
   */
  static function checkOpponentSectionFlipsLanes():Void
  {
    var chart:Dynamic = {
      codenameChart: true,
      meta: {bpm: 120, beatsPerMeasure: 4},
      strumLines: [
        {
          type: 0,
          notes: [{time: 100.0, id: 1, sLen: 0.0}]
        },
        {type: 1, notes: []}
      ]
    };

    var legacy:Dynamic = modformat.ChartFormats.toLegacy(chart);
    if (!expect('opponent-only chart converts', legacy != null)) return;

    var section:Dynamic = (legacy.notes:Array<Dynamic>)[0];
    expect('opponent-only section is not must-hit', section.mustHitSection == false);
    expect('opponent note moved to lane 1', section.sectionNotes[0][1] == 1);
  }

  /* ===================== characters ===================== */

  static function checkCharacterXml():Void
  {
    var xml:String = '<char name="test" sprite="TEST_assets" icon="test-icon" scale="1.5" flipX="false" isPlayer="true" x="10" y="-20" camx="5" camy="7" holdTime="3">'
      + '<anim name="idle" anim="Test idle" x="0" y="5" fps="24" loop="true"/>'
      + '<anim name="singLEFT" x="-10" y="0" fps="12"/>'
      + '<anim name="singRIGHT" anim="Test right" indices="0..2"/>'
      + '</char>';

    var root:Xml = Xml.parse(xml).firstElement();
    var data:Dynamic = modformat.CodenameCharacterXml.toPsychJson(root, 'test');

    if (!expect('character xml converts', data != null)) return;

    expect('sprite becomes image path', data.image == 'characters/TEST_assets');
    expect('icon becomes healthicon', data.healthicon == 'test-icon');
    expect('scale carried over', data.scale == 1.5);
    expect('position carried over', data.position[0] == 10 && data.position[1] == -20);
    expect('camera offset carried over', data.camera_position[0] == 5 && data.camera_position[1] == 7);
    expect('hold time becomes sing_duration', data.sing_duration == 3);
    // `isPlayer="true"` flips the authored `flipX` - Codename flips player sprites once more.
    expect('flip inverted for player', data.flip_x == true);
    expect('three animations read', (data.animations:Array<Dynamic>).length == 3);

    var idle:Dynamic = (data.animations:Array<Dynamic>)[0];
    expect('anim name kept', idle.anim == 'idle');
    expect('anim prefix kept', idle.name == 'Test idle');
    expect('anim fps kept', idle.fps == 24);
    expect('anim loop kept', idle.loop == true);
    expect('anim offsets kept', idle.offsets[1] == 5);

    var single:Dynamic = (data.animations:Array<Dynamic>)[1];
    expect('missing prefix falls back to name', single.name == 'singLEFT');
    expect('missing fps keeps 12', single.fps == 12);

    var ranged:Dynamic = (data.animations:Array<Dynamic>)[2];
    expect('indices range expanded', (ranged.indices:Array<Int>).length == 3 && (ranged.indices:Array<Int>)[2] == 2);
  }

  /* ===================== stages ===================== */

  /**
   * A Codename stage: scenery, a bopping banner, a colour box, the three characters, and a
   * foreground sprite *after* the characters so the layering has to follow document order.
   */
  static function checkStageXml():Void
  {
    var xml:String = '<stage name="School" folder="stages/school" zoom="0.9" startCamPosX="200" startCamPosY="-20">'
      + '<sprite name="bg" sprite="bg" x="0" y="-50" scroll="0.9"/>'
      + '<sprite name="banner" sprite="banner" type="beat" beatInterval="4">'
      + '<anim name="bop" anim="Banner" fps="12" indices="0..2"/>'
      + '</sprite>'
      + '<box name="shadow" width="1280" height="120" color="0x000000" alpha="0.5"/>'
      + '<dad x="150" y="120" camxoffset="30" camyoffset="-10"/>'
      + '<girlfriend x="400" y="130" scroll="0.8"/>'
      + '<sprite name="fg" sprite="fg" x="0" y="400"/>'
      + '<character name="sixth"/>'
      + '<ratings x="10" y="10"/>'
      + '</stage>';

    var data:Dynamic = modformat.CodenameStageXml.toStageJson(Xml.parse(xml).firstElement(), 'school');

    if (!expect('stage xml converts', data != null)) return;

    expect('stage name kept', data.name == 'School');
    expect('zoom carried over', data.cameraZoom == 0.9);
    expect('folder becomes directory', data.directory == 'stages/school');
    expect('start cam carried over', data.startCam[0] == 200 && data.startCam[1] == -20);

    var props:Array<Dynamic> = cast data.props;
    expect('unsupported nodes dropped', props.length == 4);

    var bg:Dynamic = props[0];
    expect('folder prefixes the sprite', bg.assetPath == 'stages/school/bg');
    expect('prop position kept', bg.position[1] == -50);
    expect('scroll becomes a pair', bg.scroll[0] == 0.9 && bg.scroll[1] == 0.9);
    expect('static sprite has no animations', (bg.animations:Array<Dynamic>).length == 0);
    expect('static sprite does not bop', bg.danceEvery == 0.0);
    expect('first node is layer 0', bg.zIndex == 0);

    var banner:Dynamic = props[1];
    // One `<anim type="beat">` plus the `idle` alias the Bopper needs.
    expect('beat anim gets an idle alias', (banner.animations:Array<Dynamic>).length == 2);
    expect('alias points at the same frames', (banner.animations:Array<Dynamic>)[1].name == 'idle');
    expect('alias keeps the prefix', (banner.animations:Array<Dynamic>)[1].prefix == 'Banner');
    expect('beatInterval becomes danceEvery', banner.danceEvery == 4.0);

    var box:Dynamic = props[2];
    expect('box becomes a solid colour path', box.assetPath == '#000000');
    expect('box size becomes scale', box.scale[0] == 1280 && box.scale[1] == 120);
    expect('box alpha kept', box.alpha == 0.5);

    var fg:Dynamic = props[3];
    // `dad` (3), `girlfriend` (4) sit between the box and this sprite, so it must not be layer 3.
    expect('layer follows document order', fg.zIndex == 5);

    expect('dad position kept', data.characters.dad.position[0] == 150 && data.characters.dad.position[1] == 120);
    expect('dad camera offsets kept', data.characters.dad.cameraOffsets[0] == 30 && data.characters.dad.cameraOffsets[1] == -10);
    expect('girlfriend scroll kept', data.characters.gf.scroll[0] == 0.8);
    expect('dad layered before girlfriend', data.characters.dad.zIndex == 3 && data.characters.gf.zIndex == 4);

    // The stage never mentions the player, so Codename's default (`getDefaultPos`) has to apply,
    // and the slot is appended after every node the stage *did* declare.
    expect('missing boyfriend gets the default position', data.characters.bf.position[0] == 770 && data.characters.bf.position[1] == 100);
    expect('missing boyfriend goes on top', data.characters.bf.zIndex == 6);
  }

  /**
   * `<high-memory>` always loads and `<low-memory>` never does: we do not track Codename's
   * `Options.lowMemoryMode`, and the normal-mode set is the one that keeps the stage intact.
   */
  static function checkStageMemoryGroups():Void
  {
    var xml:String = '<stage name="Split" folder="stages/split">'
      + '<high-memory><sprite name="hq" sprite="hq"/></high-memory>'
      + '<low-memory><sprite name="lq" sprite="lq"/></low-memory>'
      + '<sprite name="always" sprite="always">'
      + '<anim name="a" type="beat"/><anim name="b" type="beat"/>'
      + '</sprite>'
      + '</stage>';

    var data:Dynamic = modformat.CodenameStageXml.toStageJson(Xml.parse(xml).firstElement(), 'split');
    var props:Array<Dynamic> = cast data.props;

    expect('high-memory contents loaded', props.length == 2 && props[0].name == 'hq');
    expect('low-memory contents skipped', props[1].name == 'always');

    // Two beat animations cannot both be `idle`, so they become the dance pair.
    var names:Array<String> = [];
    for (entry in (props[1].animations:Array<Dynamic>))
      names.push(entry.name);
    expect('two beat anims become a dance pair', names.indexOf('danceLeft') >= 0 && names.indexOf('danceRight') >= 0);
    expect('default beatInterval bops every 2 beats', props[1].danceEvery == 2.0);
  }

  /* ===================== hscript preprocessing ===================== */

  static function checkHScriptPreprocess():Void
  {
    // `import` is not part of the hscript grammar: the parser dies with `EUnexpected(flixel)`.
    var withImport:String = "import flixel.FlxG;\nimport funkin.Paths as P;\npackage foo;\n\nfunction onCreate() {}\n";
    var prepared = modformat.HScriptPreprocess.prepare(withImport);
    expect('import flixel.FlxG is collected', prepared.imports.indexOf('flixel.FlxG') >= 0);
    expect('import ... as X keeps the class path', prepared.imports.indexOf('funkin.Paths') >= 0);
    expect('import is removed from the body', prepared.code.indexOf('import') < 0);
    expect('package is removed from the body', prepared.code.indexOf('package') < 0);
    expect('function survives preprocessing', prepared.code.indexOf('function onCreate()') >= 0);

    // A top-level `var` lands in `locals`, which `Interp.execute` discards; dropping the keyword
    // turns it into an assignment that goes to `Interp.variables` and therefore survives.
    var topVar = modformat.HScriptPreprocess.prepare("var hp = 100;\nfunction damage(n) { hp = hp - n; }");
    expect('top-level var is hoisted', topVar.code.indexOf('hp = 100;') >= 0);
    expect('top-level var loses its keyword', topVar.code.indexOf('var hp') < 0);
    expect('hoisted name is reported', topVar.globals.indexOf('hp') >= 0);

    // Only brace depth 0 is touched: a local inside a function must stay local.
    var nested = modformat.HScriptPreprocess.prepare("function f() {\n  var i = 0;\n  return i;\n}");
    expect('local var inside a function is untouched', nested.code.indexOf('var i = 0;') >= 0);
    expect('local var is not reported as global', nested.globals.length == 0);

    // `var cb = function() { var x = 1; };` - outer hoisted, inner kept.
    var fnVar = modformat.HScriptPreprocess.prepare("var cb = function() { var x = 1; return x; };");
    expect('var holding a function is hoisted', fnVar.code.indexOf('cb = function()') >= 0);
    expect('the closure body keeps its own var', fnVar.code.indexOf('var x = 1;') >= 0);

    // Type annotations are stripped together with the keyword.
    var typed = modformat.HScriptPreprocess.prepare("var names:Array<String> = [];");
    expect('typed top-level var is hoisted', typed.code.indexOf('names = [];') >= 0);

    // A comma would turn into a comma expression once the keyword is gone, so it is left alone.
    var multi = modformat.HScriptPreprocess.prepare("var a = 1, b = 2;");
    expect('multi-declarator var is left alone', multi.code.indexOf('var a = 1, b = 2;') >= 0);
    expect('multi-declarator is not reported', multi.globals.length == 0);

    // Braces and `var` inside strings/comments must not be counted.
    var quoted = modformat.HScriptPreprocess.prepare("var s = 'var x = 1; {';\n// var y = 2;\nvar z = 3;");
    expect('var inside a string is untouched', quoted.code.indexOf("'var x = 1; {'") >= 0);
    expect('var inside a line comment is untouched', quoted.code.indexOf('// var y = 2;') >= 0);
    expect('var after a string is still hoisted', quoted.code.indexOf('z = 3;') >= 0);

    // `a.var` is a field access, not a declaration.
    var field = modformat.HScriptPreprocess.prepare("obj.var = 4;");
    expect('field named var is not a declaration', field.code.indexOf('obj.var = 4;') >= 0);
    expect('field named var is not reported', field.globals.length == 0);

    // A string with a brace must not throw off the depth counter.
    var brace = modformat.HScriptPreprocess.prepare("var s = '}';\nvar after = 1;");
    expect('brace inside a string does not break depth', brace.code.indexOf('after = 1;') >= 0);
  }

  /* ===================== helpers ===================== */

  static function expect(what:String, condition:Bool):Bool
  {
    if (condition) return true;

    failures++;
    Sys.println('FAIL: $what');
    return false;
  }
}
