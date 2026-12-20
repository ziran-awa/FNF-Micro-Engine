/******************************************************************************
 * Spine Runtimes Software License
 * Version 2.1
 * 
 * Copyright (c) 2013, Esoteric Software
 * All rights reserved.
 * 
 * You are granted a perpetual, non-exclusive, non-sublicensable and
 * non-transferable license to install, execute and perform the Spine Runtimes
 * Software (the "Software") solely for internal use. Without the written
 * permission of Esoteric Software (typically granted by licensing Spine), you
 * may not (a) modify, translate, adapt or otherwise create derivative works,
 * improvements of the Software or develop new applications using the Software
 * or (b) remove, delete, alter or obscure any trademarks or any copyright,
 * trademark, patent or other intellectual property or proprietary rights
 * notices on or in the Software, including any copy thereof. Redistributions
 * in binary or source form must include this license and terms.
 * 
 * THIS SOFTWARE IS PROVIDED BY ESOTERIC SOFTWARE "AS IS" AND ANY EXPRESS OR
 * IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF
 * MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO
 * EVENT SHALL ESOTERIC SOFTARE BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
 * SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO,
 * PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS;
 * OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY,
 * WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR
 * OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF
 * ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
 *****************************************************************************/

package spinehaxe.atlas;

import spinehaxe.atlas.Format;
import spinehaxe.Exception.IllegalArgumentException;
import haxe.ds.Vector;


class Atlas {
	var pages:Array<AtlasPage> = new Array<AtlasPage>();
	var regions:Array<AtlasRegion> = new Array<AtlasRegion>();
	var textureLoader:TextureLoader;

	/** @param object A String or ByteArray. */
	public function new (object:String, textureLoader:TextureLoader) {
		load(object, textureLoader);
	}

	function load (atlasText:String, textureLoader:TextureLoader):Void {
		if (textureLoader == null)
			throw new IllegalArgumentException("textureLoader cannot be null.");
		this.textureLoader = textureLoader;

		var reader:Reader = new Reader(atlasText);
		var entry:Array<String> = new Array();
		var page:AtlasPage = null;
		var region:AtlasRegion = null;
		var line:String = reader.readLine();

		while (line != null && line.length == 0)
			line = reader.readLine();

		// Silently ignore optional atlas header fields.
		while (line != null && line.length > 0 && reader.readEntry(entry, line) > 0)
			line = reader.readLine();

		while (true) {
			if (line == null)
				break;

			if (line.length == 0) {
				page = null;
				line = reader.readLine();
			} else if (page == null) {
				page = new AtlasPage();
				page.name = line;
				page.format = Format.Rgba8888;
				page.minFilter = TextureFilter.Nearest;
				page.magFilter = TextureFilter.Nearest;
				page.uWrap = TextureWrap.ClampToEdge;
				page.vWrap = TextureWrap.ClampToEdge;

				while (true) {
					var count:Int = reader.readEntry(entry, line = reader.readLine());
					if (count == 0)
						break;

					switch (entry[0]) {
						case "size":
							page.width = Std.parseInt(entry[1]);
							page.height = Std.parseInt(entry[2]);
						case "format":
							page.format = cast enumName(entry[1]);
						case "filter":
							page.minFilter = cast enumName(entry[1]);
							page.magFilter = cast enumName(entry[2]);
						case "repeat":
							var direction:String = entry[1];
							if (direction.indexOf("x") != -1)
								page.uWrap = TextureWrap.Repeat;
							if (direction.indexOf("y") != -1)
								page.vWrap = TextureWrap.Repeat;
						default:
							// `pma`, `scale`, and future page metadata do not
							// affect the old renderer's atlas coordinates.
					}
				}

				textureLoader.loadPage(page, page.name);

				pages.push(page);
			} else {
				region = new AtlasRegion();
				region.name = line;
				region.page = page;
				region.index = -1;

				while (true) {
					var count:Int = reader.readEntry(entry, line = reader.readLine());
					if (count == 0)
						break;

					switch (entry[0]) {
						case "xy":
							region.x = Std.parseInt(entry[1]);
							region.y = Std.parseInt(entry[2]);
						case "size":
							region.width = Std.parseInt(entry[1]);
							region.height = Std.parseInt(entry[2]);
						case "bounds":
							region.x = Std.parseInt(entry[1]);
							region.y = Std.parseInt(entry[2]);
							region.width = Std.parseInt(entry[3]);
							region.height = Std.parseInt(entry[4]);
						case "offset":
							region.offsetX = Std.parseInt(entry[1]);
							region.offsetY = Std.parseInt(entry[2]);
						case "orig":
							region.originalWidth = Std.parseInt(entry[1]);
							region.originalHeight = Std.parseInt(entry[2]);
						case "offsets":
							region.offsetX = Std.parseInt(entry[1]);
							region.offsetY = Std.parseInt(entry[2]);
							region.originalWidth = Std.parseInt(entry[3]);
							region.originalHeight = Std.parseInt(entry[4]);
						case "rotate":
							region.rotate = entry[1] == "true" || (entry[1] != "false" && Std.parseInt(entry[1]) != 0);
						case "index":
							region.index = Std.parseInt(entry[1]);
						case "split", "splits":
							region.splits = [
								Std.parseInt(entry[1]), Std.parseInt(entry[2]),
								Std.parseInt(entry[3]), Std.parseInt(entry[4])
							];
						case "pad", "pads":
							region.pads = [
								Std.parseInt(entry[1]), Std.parseInt(entry[2]),
								Std.parseInt(entry[3]), Std.parseInt(entry[4])
							];
						default:
							// Ignore custom atlas metadata unsupported by the
							// legacy spinehaxe renderer.
					}
				}

				if (region.originalWidth == 0 && region.originalHeight == 0) {
					region.originalWidth = region.width;
					region.originalHeight = region.height;
				}

				region.width = Std.int(Math.abs(region.width));
				region.height = Std.int(Math.abs(region.height));
				region.u = region.x / page.width;
				region.v = region.y / page.height;
				if (region.rotate) {
					region.u2 = (region.x + region.height) / page.width;
					region.v2 = (region.y + region.width) / page.height;
				} else {
					region.u2 = (region.x + region.width) / page.width;
					region.v2 = (region.y + region.height) / page.height;
				}

				textureLoader.loadRegion(region);
				regions.push(region);
			}
		}
	}

	static inline function enumName(value:String):String {
		return value == null || value.length == 0
			? value
			: value.charAt(0).toLowerCase() + value.substr(1);
	}

	/** Returns the first region found with the specified name. This method uses string comparison to find the region, so the result
	 * should be cached rather than calling this method multiple times.
	 * @return The region, or null. */
	public function findRegion (name:String):AtlasRegion {
		for (i in 0 ... regions.length)
			if (regions[i].name == name)
				return regions[i];
		return null;
	}

	public function dispose ():Void {
		for (i in 0 ... pages.length)
			textureLoader.unloadPage(pages[i]);
	}
}

class Reader {
	var lines:Array<String>;
	var index:Int = 0;

	public function new(text:String) {
		var regex:EReg = new EReg("[ \t]*((\r\n)|\r|\n)[ \t]*", "g");
		lines = regex.split(text);
	}

	public function trim(value:String):String {
		return StringTools.trim(value);
	}

	public function readLine():String {
		if (index >= lines.length)
			return null;
		return lines[index++];
	}

	/** Reads `key:value[,value...]`. Returns zero for names and blank lines. */
	public function readEntry(entry:Array<String>, line:String):Int {
		if (line == null || line.length == 0)
			return 0;
		var colon:Int = line.indexOf(":");
		if (colon == -1)
			return 0;

		entry[0] = trim(line.substr(0, colon));
		var i:Int = 1;
		var lastMatch:Int = colon + 1;
		while (true) {
			var comma:Int = line.indexOf(",", lastMatch);
			if (comma == -1) {
				entry[i] = trim(line.substr(lastMatch));
				return i;
			}
			entry[i] = trim(line.substr(lastMatch, comma - lastMatch));
			lastMatch = comma + 1;
			if (i == 4)
				return 4;
			i++;
		}
	}

	public function readValue():String {
		var line:String = readLine();
		var colon:Int = line.indexOf(":");
		if (colon == -1)
			throw "Invalid line: " + line;
		return trim(line.substring(colon + 1));
	}

	/** Returns the number of tuple values read (1, 2 or 4). */
	public function readTuple(tuple:Array<String>):Int {
		var line:String = readLine();
		var colon:Int = line.indexOf(":");
		if (colon == -1)
			throw "Invalid line: " + line;
		var i:Int = 0, lastMatch:Int = colon + 1;
		while (i < 3) {
			var comma:Int = line.indexOf(",", lastMatch);
			if (comma == -1) break;
			tuple[i] = trim(line.substr(lastMatch, comma - lastMatch));
			lastMatch = comma + 1;
			i++;
		}
		tuple[i] = trim(line.substring(lastMatch));
		return i + 1;
	}
}
