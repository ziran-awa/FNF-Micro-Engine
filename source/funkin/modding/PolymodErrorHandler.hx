package funkin.modding;

import funkin.ui.notifications.NotificationCenter;
import funkin.ui.notifications.NotificationKind;
import funkin.util.logging.ErrorText;
import polymod.Polymod.PolymodError;

/**
 * Turns Polymod's error stream into something a player (and a log reader) can use.
 *
 * Two problems with the old version, both of which this class fixes:
 *
 * 1. **One modal dialog per error.** `WindowUtil.showError` calls `window.alert()`, which blocks
 *    until the player clicks it. A mod folder with a broken `_polymod_meta.json` therefore
 *    produced a chain of dialogs during boot, and on Android the boot screen simply appeared to
 *    hang. Errors are now collected here and summarised **once** in the notification stack
 *    (`reportToUser`), the same way Psych Engine keeps booting and reports mod problems in-game.
 * 2. **Unreadable paths.** Polymod messages embed the real filesystem path
 *    (`mods/<folder>/data/...`), which on Android is an absolute path under
 *    `/storage/emulated/...`. `ModRegistry.toDisplayPath` is applied before the message is stored
 *    (ported from `Mods.toDisplayPath()` in Psych's `general/backend/Mods.hx`), so the toast reads
 *    `(Mod:'folder')data/...`.
 */
@:nullSafety
class PolymodErrorHandler
{
  /**
   * Upper bound on stored issues.
   *
   * A single malformed mod can emit hundreds of messages; keeping all of them would bloat the
   * report shown to the player and the one posted to the notification stack. Everything is still
   * written to the log, this only caps what is kept in memory for the summary.
   */
  public static inline final MAX_RECORDED:Int = 24;

  /**
   * Longest message shown in a toast. The toast wraps text, so a 300 character path would make a
   * card taller than the screen.
   */
  static inline final MAX_TOAST_MESSAGE:Int = 110;

  static var issues:Array<ModIssue> = [];

  /**
   * Every issue collected since the last {@link clearIssues}, oldest first.
   */
  public static function getIssues():Array<ModIssue>
  {
    return issues.copy();
  }

  /**
   * Forget the collected issues. Called before a reload, so a hot reload does not re-report the
   * problems of the previous pass.
   */
  public static function clearIssues():Void
  {
    issues = [];
  }

  /**
   * Store one issue and log it.
   *
   * @param kind    `ERROR`, `WARNING` or `INFO` severity of the message.
   * @param message The raw Polymod message.
   */
  static function record(kind:NotificationKind, message:String):Void
  {
    if (issues.length >= MAX_RECORDED) return;

    issues.push({
      kind: kind,
      // Polymod 的提示是英文拼好的（`Could not find mod metadata file: mods/x/...`），
      // 这条会作为 toast 正文直接给玩家看，所以过一遍中文化；不认识的句式原样保留。
      message: ErrorText.localize(ModRegistry.toDisplayPath(message))
    });
  }

  /**
   * Whether a Polymod message about a missing metadata file refers to a Psych Engine mod.
   *
   * Polymod reports these as `Could not find mod metadata file: mods/<folder>/_polymod_meta.json`,
   * so the folder is extracted from the message and checked against the Psych mod scan.
   *
   * @param message The Polymod error message.
   * @return `true` if the folder is a Psych mod, which should not be reported as an error.
   */
  static function isPsychModMessage(message:String):Bool
  {
    if (message == null) return false;

    var folder:Null<String> = null;
    var marker:String = 'mods/';
    var start:Int = message.indexOf(marker);
    if (start >= 0)
    {
      var rest:String = message.substr(start + marker.length);
      var end:Int = rest.indexOf('/');
      if (end > 0) folder = rest.substr(0, end);
    }

    if (folder == null || folder.length == 0) return false;

    return PsychModHandler.isPsychMod(folder);
  }

  public static function onPolymodError(error:PolymodError):Void
  {
    // Perform an action based on the error code.
    switch (error.code)
    {
      //
      // Mod Metadata Parsing Errors
      //

      case MOD_MISSING_DIRECTORY:
        // A mod directory was included in the list of mods to load, but it isn't installed.
        // This is non-fatal: a mod may have been deleted or renamed since it was enabled, so we
        // just skip it and keep booting instead of popping a blocking error dialog.
        trace(' WARNING '.warning() + 'Skipping mod with missing directory (it was enabled but is not installed): ${error.message}');

      case MOD_MISSING_ID:
        // A mod ID was included in the list of mods to load, but it isn't installed.
        // Same as above: non-fatal, skip and keep booting.
        trace(' WARNING '.warning() + 'Skipping mod with missing id (it was enabled but is not installed): ${error.message}');

      case MOD_MISSING_METADATA:
        // A mod folder has no `_polymod_meta.json`.
        //
        // This is expected for Psych Engine mods: they carry a `pack.json` instead and are read
        // by `PsychModHandler` rather than by Polymod, so warning the player about them is noise.
        if (isPsychModMessage(error.message))
        {
          trace(' INFO '.info() + 'Skipping mod without V-Slice metadata (read as a Psych mod): ${error.message}');
          return;
        }

        trace(' ERROR '.error() + ' Tried to load a mod with no metadata: ${error.message}');
        record(NotificationKind.ERROR, error.message);

      case MOD_METADATA_PARSE_FAILED:
        // Polymod tries to load the mod's metadata, but it could not be parsed.
        trace(' ERROR '.error() + ' Failed to parse mod metadata: ${error.message}');
        record(NotificationKind.ERROR, error.message);

      case MOD_VERSION_PARSE_FAILED:
        // Polymod tries to load the mod's version, but it could not be parsed.
        trace(' ERROR '.error() + ' Failed to parse mod version: ${error.message}');
        record(NotificationKind.ERROR, error.message);

      case MOD_API_VERSION_PARSE_FAILED:
        // Polymod tries to load the mod's API version, but it could not be parsed.
        trace(' ERROR '.error() + ' Failed to parse mod API version: ${error.message}');
        record(NotificationKind.ERROR, error.message);

      case MOD_MISSING_ICON:
        // A mod is missing an icon. Cosmetic, so it stays out of the player-facing summary.
        trace(' WARNING '.warning() + ' A mod is missing an icon: ${error.message}');

      //
      // Mod Loading Errors
      //

      case MOD_API_VERSION_MISMATCH:
        // Polymod tried to load a mod but failed because it has the wrong API version.
        // This is an important issue that requires user attention so it can be resolved by the mod developer.
        trace(' WARNING '.warning() + ' Failed to load mod - ${error.message}');
        record(NotificationKind.WARNING, error.message);

      case MOD_LOAD_FAILED:
        // Polymod failed to load a mod. A different error would have already been logged.
        trace(' WARNING '.warning() + ' Failed to load mod - ${error.message}');
        record(NotificationKind.WARNING, error.message);

      case MOD_LOAD_DONE:
        trace(' INFO '.info() + ' Loaded mod - ${error.message}');

      //
      // Mod Dependency Errors
      //

      case MOD_OPTIONAL_DEPENDENCY_UNMET:
        // Polymod looked at the list of available mods, and one of them was missing an optional dependency.
        trace(' INFO '.info() + ' Installed mod is missing an optional dependency: ${error.message}');

      case MOD_DEPENDENCY_UNMET:
        switch (error.origin)
        {
          case SCAN:
            // Polymod looked at the list of available mods, and one of them was missing a dependency.
            // This is an important warning that should be shown to the user.
            trace(' WARNING '.warning() + ' Installed mod is missing a dependency: ${error.message}');
            record(NotificationKind.WARNING, error.message);
          default:
            // Polymod tried to load a mod, but failed because it has a dependency that wasn't met.
            // This is a major error that should be shown to the user.
            trace(' ERROR '.error() + ' Failed to load mod due to missing dependency: ${error.message}');
            record(NotificationKind.ERROR, error.message);
        }

      case MOD_DEPENDENCY_VERSION_MISMATCH:
        switch (error.origin)
        {
          case SCAN:
            // Polymod looked at the list of available mods, and one of them has a dependency on a different mod,
            // but the mod has the wrong version.
            // This is an important warning that should be shown to the user.
            trace(' WARNING '.warning() + ' Installed mod has a mismatched dependency: ${error.message}');
            record(NotificationKind.WARNING, error.message);
          default:
            // Polymod tried to load a mod, but failed because one of its dependencies was the wrong version.
            // This is a major error that should be shown to the user.
            trace(' ERROR '.error() + ' Failed to load mod due to mismatched dependency: ${error.message}');
            record(NotificationKind.ERROR, error.message);
        }

      case MOD_DEPENDENCY_CYCLICAL:
        // Polymod tried to load a mod, but failed because one of its dependencies depends on that mod.
        // This is a major error that should be shown to the user.
        trace(' ERROR '.error() + ' Failed to load mod due to cyclical dependency: ${error.message}');
        record(NotificationKind.ERROR, error.message);

      //
      // Script Parsing Errors
      //

      case SCRIPT_PARSE_FAILED:
        // A syntax error when parsing a script.
        trace(' ERROR '.error() + ' ' + error.message);
        record(NotificationKind.ERROR, error.message);

      case SCRIPT_RUNTIME_EXCEPTION:
        // A runtime error when running a script.
        trace(' ERROR '.error() + ' ' + error.message);
        record(NotificationKind.ERROR, error.message);

      case SCRIPTED_CLASS_NOT_REGISTERED:
        // Polymod attempted to initialize a scripted class, but it wasn't registered.
        trace(' ERROR '.error() + ' ' + error.message);
        record(NotificationKind.ERROR, error.message);

      case SCRIPTED_CLASS_ALREADY_REGISTERED:
        // Polymod attempted to register a scripted class, but one with the same name and package already exists.
        trace(' ERROR '.error() + ' ' + error.message);
        record(NotificationKind.ERROR, error.message);

      case SCRIPTED_CLASS_REDUNDANT_IMPORT:
        // A scripted class imported a module that's already imported.
        trace(' WARNING '.warning() + ' ' + error.message);

      case SCRIPTED_CLASS_UNRESOLVED_IMPORT:
        // A scripted class tried to import a module that doesn't exist.
        trace(' ERROR '.error() + ' ' + error.message);
        record(NotificationKind.ERROR, error.message);

      case SCRIPTED_CLASS_BLACKLISTED_MODULE:
        // A scripted class tried to import a module that's blacklisted.
        trace(' ERROR '.error() + ' ' + error.message);
        record(NotificationKind.ERROR, error.message);

      case SCRIPTED_CLASS_BLACKLISTED_FIELD:
        // A scripted class tried to access a field that's blacklisted.
        trace(' ERROR '.error() + ' ' + error.message);
        record(NotificationKind.ERROR, error.message);

      //
      // Other Errors
      //

      case FRAMEWORK_INIT, MOD_DEPENDENCY_CHECK_SKIPPED, SCRIPT_PARSE_START, SCRIPT_PARSE_DONE:
        // Unimportant messages that we don't need to log.
        return;

      default:
        // Log the message based on its severity.
        switch (error.severity)
        {
          case ERROR:
            trace(' ERROR '.error() + ' ' + error.message);
            record(NotificationKind.ERROR, error.message);
          case WARNING:
            trace(' WARNING '.warning() + ' ' + error.message);
            record(NotificationKind.WARNING, error.message);
          case INFO:
            trace(' INFO '.info() + ' ' + error.message);
          case DEBUG:
            // trace(' DEBUG '.debug() + error.message);
        }
    }
  }

  /**
   * Summarise everything that went wrong during a load pass in **one** notification.
   *
   * Silent when the pass was clean, because a toast saying "everything is fine" on every boot is
   * noise. Warnings only get a toast when a mod actually failed to load; otherwise they are
   * log-only, since they are usually cosmetic (missing icon, redundant import).
   *
   * @param loaded    How many mods Polymod actually loaded.
   * @param attempted How many were requested.
   */
  public static function reportToUser(loaded:Int, attempted:Int):Void
  {
    var collected:Array<ModIssue> = issues;
    if (collected.length == 0 && loaded >= attempted) return;

    var errors:Int = 0;
    var warnings:Int = 0;
    var firstError:Null<String> = null;
    var firstWarning:Null<String> = null;

    for (issue in collected)
    {
      if (issue.kind == NotificationKind.ERROR)
      {
        errors++;
        if (firstError == null) firstError = issue.message;
      }
      else if (issue.kind == NotificationKind.WARNING)
      {
        warnings++;
        if (firstWarning == null) firstWarning = issue.message;
      }
    }

    var failed:Int = attempted - loaded;
    if (failed < 0) failed = 0;

    if (errors == 0 && warnings == 0 && failed == 0) return;

    var kind:NotificationKind = NotificationKind.WARNING;
    var title:String = '';

    if (errors > 0)
    {
      kind = NotificationKind.ERROR;
      title = '模组加载出错';
    }
    else if (failed > 0)
    {
      kind = NotificationKind.WARNING;
      title = '部分模组未能加载';
    }
    else if (warnings > 0)
    {
      // Only warnings, everything still loaded: keep it to one quiet toast, and only when a mod
      // was actually skipped. A pass where every mod loaded is not worth interrupting the player.
      if (loaded >= attempted) return;
      title = '模组提示';
    }

    var lines:Array<String> = [];

    if (attempted > 0)
    {
      lines.push('已加载 $loaded / $attempted 个模组。');
    }

    var detail:Null<String> = firstError != null ? firstError : firstWarning;
    if (detail != null && detail.length > 0)
    {
      lines.push(shorten(detail));
    }

    var remaining:Int = errors + warnings - 1;
    if (remaining > 0)
    {
      lines.push('另有 $remaining 条问题，详见 logs/current.log。');
    }

    NotificationCenter.show(title, lines.join('\n'), kind, 9.0);
  }

  /**
   * Trim a message so it fits in a toast without covering the screen.
   */
  static function shorten(message:String):String
  {
    var trimmed:String = StringTools.trim(message);
    if (trimmed.length <= MAX_TOAST_MESSAGE) return trimmed;
    return trimmed.substr(0, MAX_TOAST_MESSAGE - 1) + '…';
  }
}
