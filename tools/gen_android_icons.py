"""从 art/icons/iconOG.png 生成 Android 自适应图标 / 传统图标。

用法（仓库根目录）：
    python tools/gen_android_icons.py

产出（覆盖 art/icons/android/）：
    mipmap-*/ic_launcher.png            传统方形图标（48/72/96/144/192）
    mipmap-*/ic_launcher_round.png      传统圆形图标
    mipmap-*/ic_launcher_foreground.png 自适应前景（108dp 画布，内容缩到 86%）
    mipmap-*/ic_launcher_monochrome.png 主题图标（白色剪影，系统负责着色）
    values/ic_launcher_background.xml   自适应底层纯色（取自原图四角底色）

注意：`values/ic_launcher_background.xml` 里的颜色必须和原图底色一致，
否则自适应图标四周会有一圈色差；改图后请重跑本脚本并同步该颜色。
"""

import os
import math

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ICON_SRC = os.path.join(ROOT, "art", "icons", "iconOG.png")
OUT_DIR = os.path.join(ROOT, "art", "icons", "android")

# 各密度对应的传统图标边长（dp 48），自适应画布是 108dp
DENSITIES = {
    "mipmap-mdpi": (1.0, 48, 108),
    "mipmap-hdpi": (1.5, 72, 162),
    "mipmap-xhdpi": (2.0, 96, 216),
    "mipmap-xxhdpi": (3.0, 144, 324),
    "mipmap-xxxhdpi": (4.0, 192, 432),
}

# 自适应图标前景里内容的占比：108dp 画布上有 72dp 的安全区，
# 留一点余量（86%）既不会被圆形遮罩切到主体，也不会显得太小。
CONTENT_RATIO = 0.86

# 剪影的判定阈值：和底色的欧氏距离超过它就算「主体」。
MONO_THRESHOLD = 60


def load_source():
    src = Image.open(ICON_SRC).convert("RGBA")
    bg = src.getpixel((2, 2))[:3]
    return src, bg


def fit_square(img, size, ratio=1.0, background=None):
    """把图整体缩放后居中贴到 size×size 画布上。"""
    canvas = Image.new("RGBA", (size, size), background or (0, 0, 0, 0))
    inner = int(round(size * ratio))
    scaled = img.resize((inner, inner), Image.LANCZOS)
    offset = (size - inner) // 2
    canvas.paste(scaled, (offset, offset))
    return canvas


def round_mask(img):
    """圆形遮罩（原图是方形，裁成圆）。"""
    size = img.width
    mask = Image.new("L", (size, size), 0)
    draw = ImageDraw.Draw(mask)
    draw.ellipse((0, 0, size - 1, size - 1), fill=255)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    return out


def rounded_mask(img, radius_ratio=0.22):
    """圆角方形遮罩：桌面启动器不强制裁切旧式图标时也不至于是一块硬方角。"""
    size = img.width
    radius = int(round(size * radius_ratio))
    mask = Image.new("L", (size, size), 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle((0, 0, size - 1, size - 1), radius=radius, fill=255)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    return out


def monochrome(img, size, bg, ratio):
    """把彩色原图压成白色剪影：离底色越远越不透明。"""
    inner = int(round(size * ratio))
    scaled = img.resize((inner, inner), Image.LANCZOS).convert("RGBA")
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))

    pixels = scaled.load()
    out = Image.new("RGBA", (inner, inner), (0, 0, 0, 0))
    out_pixels = out.load()

    for y in range(inner):
        for x in range(inner):
            r, g, b, _a = pixels[x, y]
            dist = math.sqrt((r - bg[0]) ** 2 + (g - bg[1]) ** 2 + (b - bg[2]) ** 2)
            alpha = 0 if dist < MONO_THRESHOLD else min(255, int((dist - MONO_THRESHOLD) * 4))
            out_pixels[x, y] = (255, 255, 255, alpha)

    offset = (size - inner) // 2
    canvas.paste(out, (offset, offset))
    return canvas


def main():
    src, bg = load_source()
    hex_bg = "#{:02X}{:02X}{:02X}".format(*bg)

    for folder, (_scale, legacy, adaptive) in DENSITIES.items():
        target = os.path.join(OUT_DIR, folder)
        os.makedirs(target, exist_ok=True)

        square = fit_square(src, legacy)
        rounded_mask(square).save(os.path.join(target, "ic_launcher.png"))
        round_mask(square).save(os.path.join(target, "ic_launcher_round.png"))

        fit_square(src, adaptive, CONTENT_RATIO).save(os.path.join(target, "ic_launcher_foreground.png"))
        monochrome(src, adaptive, bg, CONTENT_RATIO).save(os.path.join(target, "ic_launcher_monochrome.png"))

        print(f"{folder}: legacy={legacy} adaptive={adaptive}")

    values_dir = os.path.join(OUT_DIR, "values")
    os.makedirs(values_dir, exist_ok=True)
    with open(os.path.join(values_dir, "ic_launcher_background.xml"), "w", encoding="utf-8", newline="\n") as fp:
        fp.write('<?xml version="1.0" encoding="utf-8"?>\n')
        fp.write("<resources>\n")
        fp.write(f'    <color name="ic_launcher_background">{hex_bg}</color>\n')
        fp.write("</resources>\n")

    print(f"background: {hex_bg}")


if __name__ == "__main__":
    main()
