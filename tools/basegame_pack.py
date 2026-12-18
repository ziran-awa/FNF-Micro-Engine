#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""把「整个游戏的内容层」打成一个基础内容包 `mods/basegame/`（BaseGame 格式）。

用法（在仓库根执行）：

    python tools/basegame_pack.py plan            # 只算：搬哪些目录、多少体积、留下什么
    python tools/basegame_pack.py apply --dry     # 同 plan，但按真实搬运顺序列出
    python tools/basegame_pack.py apply           # 生成包并迁移（可 restore 撤回）
    python tools/basegame_pack.py verify          # 一致性检查
    python tools/basegame_pack.py restore <备份目录>
    python tools/basegame_pack.py deploy [--link] # 复制/链接到运行时 mods 目录

## 划分原则

* **引擎侧永远留在 `assets/`**：UI、字体、原版图标、音符皮肤、HaxeUI 皮肤、shader、
  游戏脚本（`preload/scripts`）、主菜单素材、设置/成就数据。理由：卸载内容包之后游戏必须
  还能启动到主菜单，而这些东西一旦跟着包走，「卸载 = 打不开」就成了合法状态。
* **内容侧全部进包**：周（`data/levels`）、曲目（`data/songs` + 音频 `songs/`）、角色
  （`data/characters` + `shared/images/characters`）、舞台（`data/stages` 与 `weekN/images`）、
  过场视频（`videos/`）。

## 包内布局

**包内相对路径 = 资源 id 去掉 `assets/` 前缀**，与内置资源同构：

    data/songs/**      → assets/data/songs/**
    shared/images/**   → assets/shared/images/**
    songs/<id>/Inst.ogg → 音频（引擎走磁盘扫描，见 PsychModHandler.findSongAudioPath）
    videos/*.mp4       → assets/videos/*.mp4（`Paths.getLibraryPath` 的合并池兜底）
    week7/**           → assets/week7/**（整周独立库的兜底）
"""

import argparse
import json
import os
import shutil
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, 'assets')
PRELOAD = os.path.join(ASSETS, 'preload')
MODS = os.path.join(ROOT, 'mods')
PACK_NAME = 'basegame'
PACK_DIR = os.path.join(MODS, PACK_NAME)
BACKUP_ROOT = os.path.join(ROOT, '_basegame_backup')

MANIFEST_FILE = 'basegame.json'
FORMAT_ID = 'basegame'

# 内容包在模组菜单里显示的图标。
# `ModRegistry.iconBytesOf()` 对**非 Psych** 格式只认 `_polymod_icon.png`（Psych 用 `pack.png`），
# 所以内容包也只放这一个文件名，别加第二个名字让人猜。
ICON_SOURCE = os.path.join(ROOT, 'art', 'icons', 'bf-iOS-Default-60x60@2x.png')
ICON_TARGET = '_polymod_icon.png'

# ---------------------------------------------------------------------------
# 内容层 / 引擎层的划分
# ---------------------------------------------------------------------------

# `assets/preload/data/` 下属于内容的子项（搬走）。
PRELOAD_DATA_CONTENT = [
    'songs',
    'levels',
    'characters',
    'stages',
    'players',
    'notestyles',
    'dialogue',
    'stickerpacks',
]

# `assets/preload/data/` 下必须留下的（引擎侧 / 存档 / 界面）。
PRELOAD_DATA_KEEP = [
    'ui',
    'assetsmods.json',
    'medals.json',
    'announcements.json',
    'introText.txt',
]

# `assets/shared/images/` 下属于内容的子项。
SHARED_IMAGE_CONTENT = ['characters']

# `assets/` 顶层的整目录内容项。
ASSETS_CONTENT_DIRS = ['songs', 'videos']

# `project.hxp` 里 `EMBED_SONGS_AUDIO` 列的歌，音频是**编进可执行文件**的，
# 挪走之后 `addAssetPath` 会指向不存在的目录，构建直接报错。这几首的音频因此留在内置。
EMBED_SONGS_AUDIO = ['spaghetti']

# 整周独立资源库（`week7:` 这种前缀的兜底目录），按名字识别。
WEEK_LIBRARY_NAMES = ['tutorial', 'weekend1', 'sserafim']


def log(message):
    print(message, flush=True)


def rel(path):
    return os.path.relpath(path, ROOT).replace(os.sep, '/')


def read_json(path):
    with open(path, encoding='utf-8') as fh:
        return json.load(fh)


def write_json(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8', newline=chr(10)) as fh:
        json.dump(data, fh, ensure_ascii=False, indent=2)
        fh.write(chr(10))


def is_week_library(name):
    if name in WEEK_LIBRARY_NAMES:
        return True
    if not name.startswith('week'):
        return False
    rest = name[4:]
    return rest.isdigit()


def tree_size(path):
    if os.path.isfile(path):
        return os.path.getsize(path)
    total = 0
    for dirpath, _dirs, files in os.walk(path):
        for name in files:
            try:
                total += os.path.getsize(os.path.join(dirpath, name))
            except OSError:
                pass
    return total


# ---------------------------------------------------------------------------
# 计划
# ---------------------------------------------------------------------------

def content_moves():
    """要搬进包里的条目：[(源绝对路径, 包内相对路径, 还原到)]。"""
    moves = []

    for name in PRELOAD_DATA_CONTENT:
        src = os.path.join(PRELOAD, 'data', name)
        if not os.path.exists(src):
            continue
        if name == 'characters':
            # 角色 JSON 逐个搬：已经拆进 assetsmod-* 包里的角色不再单独出现在这里。
            for entry in sorted(os.listdir(src)):
                if not entry.endswith('.json'):
                    continue
                moves.append((
                    os.path.join(src, entry),
                    'data/characters/' + entry,
                    'assets/preload/data/characters/' + entry,
                ))
            continue
        moves.append((src, 'data/' + name, 'assets/preload/data/' + name))

    for name in SHARED_IMAGE_CONTENT:
        src = os.path.join(ASSETS, 'shared', 'images', name)
        if os.path.exists(src):
            moves.append((src, 'shared/images/' + name, 'assets/shared/images/' + name))

    for name in ASSETS_CONTENT_DIRS:
        src = os.path.join(ASSETS, name)
        if not os.path.exists(src):
            continue
        if name != 'songs':
            moves.append((src, name, 'assets/' + name))
            continue
        # 音频按歌手目录逐个搬，跳过编进 exe 的那几首。
        for entry in sorted(os.listdir(src)):
            if entry in EMBED_SONGS_AUDIO:
                continue
            song_dir = os.path.join(src, entry)
            if os.path.isdir(song_dir):
                moves.append((song_dir, 'songs/' + entry, 'assets/songs/' + entry))

    for entry in sorted(os.listdir(ASSETS)):
        if not is_week_library(entry):
            continue
        src = os.path.join(ASSETS, entry)
        if os.path.isdir(src):
            moves.append((src, entry, 'assets/' + entry))

    return moves


def asset_mod_moves():
    """`mods/assetsmod-*` 里的角色资源（上一轮按周拆的包），还原到内置路径。"""
    moves = []
    if not os.path.isdir(MODS):
        return moves

    for name in sorted(os.listdir(MODS)):
        if not name.startswith('assetsmod-'):
            continue
        pack_dir = os.path.join(MODS, name)
        if not os.path.isdir(pack_dir) or not os.path.exists(os.path.join(pack_dir, 'assetsmod.json')):
            continue

        chars = os.path.join(pack_dir, 'data', 'characters')
        if os.path.isdir(chars):
            for entry in sorted(os.listdir(chars)):
                if not entry.endswith('.json'):
                    continue
                moves.append((
                    os.path.join(chars, entry),
                    'data/characters/' + entry,
                    'assets/preload/data/characters/' + entry,
                ))

        shared = os.path.join(pack_dir, 'shared', 'images')
        if os.path.isdir(shared):
            for dirpath, _dirs, files in os.walk(shared):
                for name_ in files:
                    src = os.path.join(dirpath, name_)
                    inside = os.path.relpath(src, shared).replace(os.sep, '/')
                    moves.append((
                        src,
                        'shared/images/' + inside,
                        'assets/shared/images/' + inside,
                    ))

    return moves


def print_plan(moves, merged):
    log('包内布局（mods/%s/）' % PACK_NAME)
    log('-' * 74)

    total = 0
    for src, inside, _restore in moves:
        size = tree_size(src)
        total += size
        log('  %-46s %8.1f MB  ← %s' % (inside, size / 1048576, rel(src)))

    if merged:
        merged_size = sum(tree_size(src) for src, _i, _r in merged)
        total += merged_size
        log('  %-46s %8.1f MB  ← 8 个 assetsmod-* 包（合并进来）' % ('data/characters + shared/images', merged_size / 1048576))

    log('')
    log('合计进包：%.1f MB' % (total / 1048576))

    log('')
    log('留在内置 assets/ 的引擎侧资源')
    log('-' * 74)
    for name in ['fonts', 'preload/images', 'preload/scripts', 'preload/shaders', 'preload/music', 'preload/sounds',
                 'shared/images/ui', 'shared/music', 'shared/sounds', 'menuExtendHide', 'exclude', 'art']:
        path = os.path.join(ASSETS, name)
        if os.path.exists(path):
            log('  %-46s %8.1f MB' % ('assets/' + name, tree_size(path) / 1048576))
    for name in PRELOAD_DATA_KEEP:
        path = os.path.join(PRELOAD, 'data', name)
        if os.path.exists(path):
            log('  %-46s %8.1f MB' % ('assets/preload/data/' + name, tree_size(path) / 1048576))


# ---------------------------------------------------------------------------
# 迁移
# ---------------------------------------------------------------------------

def manifest_payload(version='1.0.0'):
    return {
        'format': FORMAT_ID,
        'formatVersion': 1,
        'id': PACK_NAME,
        'name': 'Friday Night Funkin\' · 基础内容',
        'author': 'Micro Engine',
        'version': version,
        'contentVersion': version,
        'contentDescription': '整个游戏的内容层：所有周、曲目、角色、舞台、贴图与过场视频。'
                              '引擎与 UI 内置，缺这个包时游戏照样启动，只是没有歌可玩。',
        'essential': False,
    }


def polymod_meta():
    return {
        'id': PACK_NAME,
        'title': 'Friday Night Funkin\' · 基础内容',
        'description': '基础内容包（BaseGame）。',
        'author': 'Micro Engine',
        'mod_version': '1.0.0',
        'api_version': '0.8.0',
        'funkin_generated': True,
        'funkin_generated_for': 'BaseGame',
    }


def move_entry(src, dst, copy_backup, backup_dir):
    """把 `src` 搬到 `dst`。

    同盘时 `shutil.move` 走 rename，几乎是瞬时的 —— 1.2GB 内容如果照「先复制再删」做，
    光是复制就要几分钟并且临时占双倍空间。所以默认只写清单、不复制备份；
    需要真备份时加 `--copy-backup`。
    """
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    if copy_backup:
        backup_path = os.path.join(backup_dir, 'files', os.path.relpath(src, ROOT))
        os.makedirs(os.path.dirname(backup_path), exist_ok=True)
        if os.path.isdir(src):
            shutil.copytree(src, backup_path, dirs_exist_ok=True)
        else:
            shutil.copy2(src, backup_path)

    if os.path.isdir(dst):
        shutil.rmtree(dst)
    elif os.path.exists(dst):
        os.remove(dst)
    shutil.move(src, dst)


def ensure_icon():
    """把模组图标放进包根。

    与 `basegame.json` / `_polymod_meta.json` 同级，**不在** `data/` 或 `shared/` 里 ——
    它不参与 Polymod 的资源合并，只是给模组菜单读的。
    """
    if not os.path.isfile(ICON_SOURCE):
        log('提示：找不到图标 %s，内容包在模组菜单里会显示成默认方块。' % rel(ICON_SOURCE))
        return

    os.makedirs(PACK_DIR, exist_ok=True)
    dst = os.path.join(PACK_DIR, ICON_TARGET)
    shutil.copyfile(ICON_SOURCE, dst)
    log('图标 → %s' % rel(dst))


def apply_plan(dry=False, copy_backup=False):
    moves = content_moves()
    merged = asset_mod_moves()

    if not moves and not merged:
        log('没有可迁移的内容（assets/ 里已经是空的，或者已经迁移过了）。')
        return 1

    stamp = time.strftime('%Y%m%d-%H%M%S')
    backup_dir = os.path.join(BACKUP_ROOT, stamp)

    # **先写清单再动文件**：中途断掉的备份也必须可还原。
    if not dry:
        os.makedirs(backup_dir, exist_ok=True)
        entries = [{'src': rel(src), 'dst': '%s/%s' % (PACK_NAME, inside), 'restoreTo': restore}
                   for src, inside, restore in moves]
        entries += [{'src': rel(src), 'dst': '%s/%s' % (PACK_NAME, inside), 'restoreTo': restore}
                    for src, inside, restore in merged]
        write_json(os.path.join(backup_dir, 'manifest.json'), {
            'created': stamp,
            'copyBackup': copy_backup,
            'pack': PACK_NAME,
            'entries': entries,
            'deleted': ['assets/preload/data/assetsmods.json'],
        })

    if dry:
        print_plan(moves, merged)
        log('')
        log('（dry-run）不会写入任何文件。')
        return 0

    os.makedirs(PACK_DIR, exist_ok=True)
    write_json(os.path.join(PACK_DIR, MANIFEST_FILE), manifest_payload())
    write_json(os.path.join(PACK_DIR, '_polymod_meta.json'), polymod_meta())
    ensure_icon()

    moved = 0
    for src, inside, _restore in moves + merged:
        if not os.path.exists(src):
            continue
        dst = os.path.join(PACK_DIR, inside.replace('/', os.sep))
        move_entry(src, dst, copy_backup, backup_dir)
        moved += 1

    # 角色包已经并进内容包，索引没有意义了（留着会让引擎以为「有 8 个包没装」）。
    index_path = os.path.join(PRELOAD, 'data', 'assetsmods.json')
    if os.path.exists(index_path):
        if copy_backup:
            shutil.copy2(index_path, os.path.join(backup_dir, 'files', os.path.relpath(index_path, ROOT)))
        os.remove(index_path)

    # 清掉已经空掉的 assetsmod-* 目录（内容已被 move 走）。
    for name in sorted(os.listdir(MODS)):
        if not name.startswith('assetsmod-'):
            continue
        pack_dir = os.path.join(MODS, name)
        if os.path.isdir(pack_dir):
            shutil.rmtree(pack_dir)

    log('')
    log('完成：迁移 %d 个条目 → %s' % (moved, rel(PACK_DIR)))
    log('备份清单：%s' % rel(os.path.join(backup_dir, 'manifest.json')))
    log('下一步：python tools/basegame_pack.py verify')
    return 0


# ---------------------------------------------------------------------------
# 还原
# ---------------------------------------------------------------------------

def restore(backup_dir):
    manifest_path = os.path.join(backup_dir, 'manifest.json')
    if not os.path.exists(manifest_path):
        log('找不到备份清单：%s' % manifest_path)
        return 1

    data = read_json(manifest_path)
    restored = 0
    for entry in data.get('entries') or []:
        src = os.path.join(ROOT, entry['dst'])
        dst = os.path.join(ROOT, entry['restoreTo'])
        if not os.path.exists(src):
            log('包里没有（可能已被还原过）：%s' % entry['dst'])
            continue
        if os.path.exists(dst):
            log('目标已存在，跳过：%s' % entry['restoreTo'])
            continue
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.move(src, dst)
        restored += 1

    for name in data.get('deleted') or []:
        backup_file = os.path.join(backup_dir, 'files', name)
        if os.path.exists(backup_file):
            target = os.path.join(ROOT, name)
            os.makedirs(os.path.dirname(target), exist_ok=True)
            shutil.copy2(backup_file, target)
            log('已恢复 %s' % name)

    log('已还原 %d 个条目（内容包目录里的清单文件保留，可手动删除 mods/%s/）。' % (restored, PACK_NAME))
    return 0


# ---------------------------------------------------------------------------
# 校验
# ---------------------------------------------------------------------------

# 引擎侧必须一直存在的路径（卸载内容包之后游戏要能启动到主菜单）。
ESSENTIAL_PATHS = [
    'assets/fonts',
    'assets/preload/images',
    'assets/preload/scripts',
    'assets/preload/data/ui',
    'assets/shared/images/ui',
    'assets/shared/images/notes.png',
]


def pack_file(inside):
    return os.path.join(PACK_DIR, inside.replace('/', os.sep))


def list_pack_songs():
    """包里的曲目 id（`data/songs/<id>/<id>-metadata.json`）。"""
    songs_root = pack_file('data/songs')
    result = []
    if not os.path.isdir(songs_root):
        return result
    for name in sorted(os.listdir(songs_root)):
        if os.path.isdir(os.path.join(songs_root, name)):
            result.append(name)
    return result


def resolve_asset_path(asset_path):
    """把角色/舞台 JSON 里的 assetPath 解析成实际路径（包内或内置）。"""
    rel_path = asset_path
    library = ''
    if ':' in asset_path:
        library, rel_path = asset_path.split(':', 1)

    bases = []
    if library and library not in ('shared', 'preload', 'default'):
        bases.append(os.path.join(PACK_DIR, library, 'images'))
        bases.append(os.path.join(ASSETS, library, 'images'))
    else:
        bases.append(os.path.join(PACK_DIR, 'shared', 'images'))
        bases.append(os.path.join(PACK_DIR, 'images'))
        bases.append(os.path.join(ASSETS, 'shared', 'images'))
        bases.append(os.path.join(ASSETS, 'preload', 'images'))

    for base in bases:
        for suffix in ('', '.png', '.xml', '.txt', '.json'):
            candidate = os.path.join(base, rel_path + suffix)
            if os.path.exists(candidate):
                return candidate
    return None


def verify():
    problems = []
    warnings = []

    manifest_path = os.path.join(PACK_DIR, MANIFEST_FILE)
    if not os.path.exists(manifest_path):
        log('还没有生成内容包：%s' % rel(manifest_path))
        return 1

    manifest = read_json(manifest_path)
    if manifest.get('format') != FORMAT_ID:
        problems.append('%s 的 format 不是 %s' % (MANIFEST_FILE, FORMAT_ID))
    if manifest.get('essential'):
        problems.append('%s 的 essential 必须是 false（内容包是内容层，不是必需品）' % MANIFEST_FILE)

    # 1) 结构
    for inside in ['data/levels', 'data/songs', 'data/characters', 'shared/images/characters', 'songs', 'videos']:
        if not os.path.exists(pack_file(inside)):
            problems.append('包里缺少 %s' % inside)

    if not os.path.isfile(os.path.join(PACK_DIR, ICON_TARGET)):
        warnings.append('包里没有 %s，模组菜单里会显示成默认方块（跑 apply 或手动从 %s 复制）'
                        % (ICON_TARGET, rel(ICON_SOURCE)))

    songs = list_pack_songs()
    levels_root = pack_file('data/levels')
    levels = []
    if os.path.isdir(levels_root):
        levels = [n[:-5] for n in sorted(os.listdir(levels_root)) if n.endswith('.json')]
    if not levels:
        problems.append('包里没有周数据（data/levels/*.json）')
    if not songs:
        problems.append('包里没有曲目（data/songs/<id>/）')

    # 2) 周 → 曲目 → 谱面 / 音频
    for level in levels:
        data = read_json(os.path.join(levels_root, level + '.json'))
        for song_id in data.get('songs') or []:
            if song_id not in songs:
                problems.append('第 %s 周引用的曲目 "%s" 不在包内 data/songs/ 里' % (level, song_id))
                continue
            chart = pack_file('data/songs/%s/%s-chart.json' % (song_id, song_id))
            if not os.path.exists(chart):
                problems.append('曲目 "%s" 缺少默认难度谱面 %s-chart.json' % (song_id, song_id))
            audio_dir = pack_file('songs/%s' % song_id)
            if not os.path.isdir(audio_dir) and song_id not in EMBED_SONGS_AUDIO:
                warnings.append('曲目 "%s" 没有音频目录 songs/%s/（会静音）' % (song_id, song_id))

    # 3) 角色 assetPath
    chars_root = pack_file('data/characters')
    character_count = 0
    if os.path.isdir(chars_root):
        for name in sorted(os.listdir(chars_root)):
            if not name.endswith('.json'):
                continue
            character_count += 1
            data = read_json(os.path.join(chars_root, name))
            for key in ('assetPath', 'assetpath'):
                if key in data and isinstance(data[key], str):
                    if resolve_asset_path(data[key]) is None:
                        problems.append('角色 %s 的 assetPath "%s" 在包内和内置资源里都找不到' % (name, data[key]))

    # 4) 引擎侧必须还在内置资源里
    for path in ESSENTIAL_PATHS:
        if not os.path.exists(os.path.join(ROOT, path)):
            problems.append('引擎侧资源不见了：%s（卸载内容包后游戏会缺 UI / 字体）' % path)

    # 5) 内置资源里不该残留内容层
    leftovers = [
        'assets/preload/data/songs',
        'assets/preload/data/levels',
        'assets/preload/data/characters',
        'assets/songs',
        'assets/videos',
        'assets/shared/images/characters',
    ]
    for path in leftovers:
        if not os.path.exists(os.path.join(ROOT, path)):
            continue
        if path == 'assets/preload/data/characters':
            # 目录里只剩说明文件是正常的（角色 JSON 都在包里）。
            rest = [n for n in os.listdir(os.path.join(ROOT, path))
                    if n.endswith('.json') and n != 'README.md']
            if not rest:
                continue
            problems.append('内置资源里还留着角色 JSON：%s' % ', '.join(rest[:3]))
            continue
        if path == 'assets/songs':
            # 编进 exe 的那几首是故意留下的（见 EMBED_SONGS_AUDIO）。
            rest = [n for n in os.listdir(os.path.join(ROOT, path)) if n not in EMBED_SONGS_AUDIO]
            if not rest:
                continue
            problems.append('内置资源里还留着内容层目录：%s（除 %s 外还有 %s）' % (path, ', '.join(EMBED_SONGS_AUDIO), ', '.join(rest[:3])))
            continue
        problems.append('内置资源里还留着内容层目录：%s' % path)
    for name in sorted(os.listdir(ASSETS)):
        if is_week_library(name):
            problems.append('内置资源里还留着整周资源库：assets/%s' % name)

    log('包：%s' % rel(PACK_DIR))
    video_count = 0
    videos_root = pack_file('videos')
    if os.path.isdir(videos_root):
        for _dirpath, _dirs, files in os.walk(videos_root):
            video_count += len([f for f in files if f.endswith(('.mp4', '.webm', '.mov', '.mkv'))])
    log('  周 %d · 曲目 %d · 角色 %d · 视频 %d' % (len(levels), len(songs), character_count, video_count))
    log('  体积 %.1f MB' % (tree_size(PACK_DIR) / 1048576))

    for item in warnings:
        log('  提示：' + item)

    if problems:
        log('')
        log('发现 %d 个问题：' % len(problems))
        for item in problems:
            log('  - ' + item)
        return 1

    log('OK：内容包自洽，内置资源里只剩引擎侧。')
    return 0


# ---------------------------------------------------------------------------
# 部署
# ---------------------------------------------------------------------------

def deploy(targets, link=False):
    if not os.path.exists(os.path.join(PACK_DIR, MANIFEST_FILE)):
        log('还没有生成内容包，先跑 apply。')
        return 1

    if not targets:
        targets = [
            os.path.join(ROOT, 'export', 'release', 'windows', 'bin', 'mods'),
            os.path.join(ROOT, 'example_mods'),
        ]

    for target in targets:
        if not os.path.isdir(target):
            log('跳过（目录不存在）：%s' % rel(target))
            continue

        dst = os.path.join(target, PACK_NAME)
        if link and os.name == 'nt':
            # 内容包有 1GB+，开发期复制一份等于白占空间；junction 不占空间、也不需要管理员权限。
            if os.path.exists(dst):
                if os.path.isdir(dst) and not os.path.islink(dst):
                    shutil.rmtree(dst)
                else:
                    os.remove(dst)
            # Windows 的 mklink 用系统代码页输出，直接按 utf-8 解码会抛 UnicodeDecodeError。
            result = subprocess.run(['cmd', '/c', 'mklink', '/J', dst, PACK_DIR],
                                    capture_output=True, text=True, errors='replace')
            if result.returncode != 0:
                log('创建 junction 失败（%s），改为复制。' % result.stderr.strip())
                link = False
            else:
                log('已链接 %s → %s' % (rel(dst), rel(PACK_DIR)))
                continue

        if os.path.exists(dst):
            shutil.rmtree(dst)
        shutil.copytree(PACK_DIR, dst)
        log('已复制 %s → %s（%.1f MB）' % (rel(PACK_DIR), rel(dst), tree_size(PACK_DIR) / 1048576))

    return 0


# ---------------------------------------------------------------------------

def main():
    parser = argparse.ArgumentParser(description='把整个游戏的内容层打成一个基础内容包（BaseGame）')
    parser.add_argument('command', choices=['plan', 'apply', 'verify', 'restore', 'deploy'])
    parser.add_argument('target', nargs='?', help='restore 时的备份目录')
    parser.add_argument('--dry', action='store_true', help='apply 时只打印计划，不动文件')
    parser.add_argument('--copy-backup', dest='copy_backup', action='store_true',
                        help='apply 时把每个条目再复制一份到备份目录（1GB+ 内容会很慢、占双倍空间）')
    parser.add_argument('--link', action='store_true', help='deploy 时用 junction 链接而不是复制（仅 Windows）')
    parser.add_argument('--to', action='append', default=[], help='deploy 的目标 mods 目录（可多次指定）')
    args = parser.parse_args()

    if args.command == 'plan':
        print_plan(content_moves(), asset_mod_moves())
        return 0

    if args.command == 'apply':
        return apply_plan(dry=args.dry, copy_backup=args.copy_backup)

    if args.command == 'verify':
        return verify()

    if args.command == 'restore':
        if not args.target:
            log('用法：basegame_pack.py restore <备份目录>')
            return 2
        return restore(args.target)

    if args.command == 'deploy':
        return deploy(args.to, link=args.link)

    return 2


if __name__ == '__main__':
    sys.exit(main())
