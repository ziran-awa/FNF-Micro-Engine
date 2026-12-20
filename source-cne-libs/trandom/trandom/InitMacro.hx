package trandom;

import haxe.macro.Compiler;
import haxe.macro.Context;

class InitMacro {
    public static function checkWindows() {
        // This macro describes the generated target, not the machine hosting
        // the compiler. NovaGC intentionally runs its generator in a Linux
        // container while emitting a Windows program.
        if (!Context.defined("trandom_no_auto_ffi") && Context.defined("windows")) {
            Compiler.define("trandom_windows");
        }
    }
}
