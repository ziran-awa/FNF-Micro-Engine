package codename.funkin.backend.utils;

#if (target.threaded)
import sys.thread.Thread;
import sys.thread.Mutex;
#else
private typedef Thread = Dynamic;
#end

#if !macro
import codename.funkin.backend.system.Logs;
#end

final class ThreadUtil {
	inline static function error(text:String) {
		#if macro
		trace(text);
		#else
		FlxG.signals.preUpdate.addOnce(Logs.error.bind(text));
		#end
	}

	/**
	 * Creates a new Thread with an error handler.
	 * @param func Function to execute
	 * @param autoRestart Whenever the thread should auto restart itself after crashing.
	 */
	public static function createSafe(func:Void->Void, autoRestart:Bool = false):Thread {
		#if (target.threaded)
		try {
			return if (autoRestart) Thread.create(() -> {
				var restart = true;
				while (restart) try {
					func();
					restart = false;
				}
				catch (e) error(e.details());
			})
			else Thread.create(() -> {
				try {func();}
				catch (e) error(e.details());
			});
		}
		catch (e) error("Failed to safely create a thread: " + e.details());
		#end
		return null;
	}

	#if ALLOW_MULTITHREADING
	public static var maxThreads:Int = 4;

	static var __threads:Array<Thread> = [];
	// Haxe 的 `sys.thread.Deque` 在 cpp 上不可用（`sys/thread/Deque.hx` 直接 #error），
	// 用一个普通数组当队列：空队列时工作线程自行退出，`execAsync` 再按需补线程。
	static var __pendingExecs:Array<Void->Void> = [];
	static var __threadMutex:Mutex = new Mutex();
	static var __threadUsed:Int = 0;

	static function __threadExecAsync() {
		while (__pendingExecs.length > 0) {
			var callback:Void->Void = __pendingExecs.shift();
			if (callback == null) continue;
			__threadMutex.acquire();
			__threadUsed++;
			__threadMutex.release();

			callback();

			__threadMutex.acquire();
			__threadUsed--;
			__threadMutex.release();
		}
		__threadMutex.acquire();
		__threads.remove(Thread.current());
		__threadMutex.release();
	}
	#end

	public static function execAsync(func:Void->Void) {
		if (func == null) return;

		#if (ALLOW_MULTITHREADING && !macro)
		__pendingExecs.push(func);
		if (__threadUsed >= __threads.length) {
			if (__threads.length == maxThreads) return;

			__threadMutex.acquire();
			try {
				var thread = Thread.create(__threadExecAsync);
				__threads.push(thread);
			}
			catch (e) Logs.warn(e.details());
			__threadMutex.release();
		}
		#else
		func();
		#end
	}
}