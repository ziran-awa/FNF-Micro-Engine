package funkin.modding;

/**
 * One installed mod, as read from disk by {@link ModRegistry}.
 *
 * This is the *data* model shared by both mod systems: the Psych handler no longer walks the
 * folder to decide what exists, and the mods menu no longer merges two independent scans. The
 * enable/disable state deliberately lives in the registry instead of here, because it can change
 * while the game is running.
 *
 * @see ModRegistry
 */
typedef ModInfo =
{
  /**
   * The mod's folder inside `mods/`. Also the value stored in the enabled list.
   */
  var dirName:String;

  /**
   * Which format the folder uses, decided by which metadata file it ships.
   */
  var format:ModFormat;

  /**
   * Display name.
   */
  var title:String;

  var author:String;

  var description:String;

  /**
   * The mod's own version string.
   */
  var version:String;

  /**
   * The modding API version the mod targets. Psych mods do not declare one.
   */
  var apiVersion:String;

  var license:String;

  /**
   * Already formatted, multi-line list of dependencies (may be empty).
   */
  var dependencies:String;

  /**
   * Raw menu artwork, if the mod ships any (`_polymod_icon.png`, or Psych's `pack.png`).
   *
   * **Always `null` now.** Reading every `pack.png` during the boot scan meant pulling megabytes
   * off the SD card before the title screen on a phone with fifty mods installed. The bytes are
   * read on demand by {@link ModRegistry.iconBytesOf}, which caches them per mod.
   */
  var iconBytes:Null<haxe.io.Bytes>;

  /**
   * Whether a Psych mod's `pack.json` sets `runsGlobally`, meaning its scripts run on every song.
   */
  var psychRunsGlobally:Bool;
}
