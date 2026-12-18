#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""把内置资源里「按周才用得上」的角色拆成 AssetsMod 资源包。

用法（在仓库根执行）：

    python tools/assetsmod_build.py plan            # 只打印计划，不动任何文件
    python tools/assetsmod_build.py apply --copy    # 生成包，内置资源保持不动（可先验证）
    python tools/assetsmod_build.py apply           # 生成包并把文件从内置资源里移走（带备份）
    python tools/assetsmod_build.py verify          # 检查内置资源里还有没有悬空引用
    python tools/assetsmod_build.py restore <备份目录>

设计约束（与引擎里的 AssetsModHandler 一致）：

* 每个包只装**角色**：`data/characters/*.json` + `shared/images/characters/**`。
  UI、字体、角色选择、舞台/背景、图标、对话立绘都留在内置资源里。
* `bf` / `dad` / `gf` 以及它们的变体（`bf-pixel`、`gf-car`、`bf-holding-gf`…）算核心角色，
  永远内置。
* 一个角色只进它**第一次登场**的那一周，后面的周通过 `requires` 依赖它（避免 100MB 图集复制多份）。
* 角色 JSON 里的 `assetPath` 一个字都不改：包里的路径与内置资源完全同构，Polymod 合并后
  原来的解析链照常工作。
"""

import argparse
import json
import os
import re
import shutil
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, 'assets')
PRELOAD_DATA = os.path.join(ASSETS, 'preload', 'data')
MODS = os.path.join(ROOT, 'mods')
BACKUP_ROOT = os.path.join(ROOT, '_assetsmod_backup')

CORE_IDS = ('bf', 'dad', 'gf')
CORE_PREFIXES = ('bf-', 'dad-', 'gf-')

# 周的顺序：tutorial 先，week1..week7，然后周末曲，最后 sserafim。
WEEK_ORDER = ['tutorial'] + ['week%d' % i for i in range(1, 8)] + ['weekend1', 'sserafim']


def log(msg):
    print(msg)


def rel(path):
    return os.path.relpath(path, ROOT).replace(os.sep, '/')


def read_json(path):
    with open(path, encoding='utf-8-sig') as fh:
        return json.load(fh)


def is_core(character_id):
    lowered = character_id.lower()
    if lowered in CORE_IDS:
        return True
    return any(lowered.startswith(p) for p in CORE_PREFIXES)


# --------------------------------------------------------------------------
# 数据收集
# --------------------------------------------------------------------------

def week_songs():
    result = {}
    levels_dir = os.path.join(PRELOAD_DATA, 'levels')
    if not os.path.isdir(levels_dir):
        return result
    for name in sorted(os.listdir(levels_dir)):
        if not name.endswith('.json'):
            continue
        week = name[:-5]
        data = read_json(os.path.join(levels_dir, name))
        songs = data.get('songs') or []
        result[week] = [s for s in songs if isinstance(s, str)]
    return result


def ordered_weeks(weeks):
    known = [w for w in WEEK_ORDER if w in weeks]
    rest = sorted(w for w in weeks if w not in WEEK_ORDER)
    return known + rest


def metadata_characters(path):
    data = read_json(path)
    play = data.get('playData') or {}
    cast = play.get('characters') or {}
    result = []
    for key in ('player', 'opponent', 'girlfriend'):
        value = cast.get(key)
        if isinstance(value, str) and value and value not in result:
            result.append(value)
    return result


def song_characters(song):
    """一首歌**基础**谱面用到的角色。分周以它为准（变体谱面复用别周的包）。"""
    meta = os.path.join(PRELOAD_DATA, 'songs', song, '%s-metadata.json' % song)
    if not os.path.exists(meta):
        return []
    return metadata_characters(meta)


def song_variant_characters(song):
    """一首歌所有变体（erect / pico / bf …）用到的角色，只用来给「没在任何基础谱面里出现」的角色兜底定位。"""
    song_dir = os.path.join(PRELOAD_DATA, 'songs', song)
    result = []
    if not os.path.isdir(song_dir):
        return result
    for name in sorted(os.listdir(song_dir)):
        # 变体文件叫 `<歌>-metadata-<变体>.json`（erect / pico / bf …），所以只能看
        # `-metadata` 是否出现在名字里，不能要求以 `-metadata.json` 结尾。
        if '-metadata' not in name or not name.endswith('.json'):
            continue
        if name == '%s-metadata.json' % song:
            continue
        for character in metadata_characters(os.path.join(song_dir, name)):
            if character not in result:
                result.append(character)
    return result


WEEK_LABELS = {
    'tutorial': '教学 · 扩展角色',
    'weekend1': '周末曲 · 扩展角色',
    'sserafim': 'SSERAFIM · 扩展角色',
}


def week_label(week):
    if week in WEEK_LABELS:
        return WEEK_LABELS[week]
    if week.startswith('week') and week[4:].isdigit():
        return '第 %s 周 · 扩展角色' % week[4:]
    return '%s · 扩展角色' % week


def family_key(character_id):
    """`pico-pixel` → `pico`；没有 `-` 时就是自己。用来把变体归到本体所在的周。"""
    lowered = character_id.lower()
    return lowered.split('-')[0]


def collect_character_asset_paths(raw):
    """角色 JSON 里所有的 `assetPath`（含 MultiAnimateAtlas 的子动画）。"""
    found = []

    def walk(node):
        if isinstance(node, dict):
            for key, value in node.items():
                if key == 'assetPath' and isinstance(value, str) and value:
                    if value not in found:
                        found.append(value)
                else:
                    walk(value)
        elif isinstance(node, list):
            for item in node:
                walk(item)

    walk(raw)
    return found


def split_library(asset_path):
    """`week7:erect/cutscene/x` → ('week7', 'erect/cutscene/x')；没有前缀则 ('', path)。"""
    colon = asset_path.find(':')
    if colon <= 0 or colon > 32:
        return '', asset_path
    library = asset_path[:colon]
    if '/' in library or chr(92) in library:
        return '', asset_path
    return library, asset_path[colon + 1:]


def library_roots(asset_path):
    """assetPath → 该路径可能落在的资源根目录（按查找优先级）。

    带 `lib:` 前缀的（`shared:`、`week7:`…）只在该库里找；没有前缀时按引擎的查找顺序
    shared → preload → 项目根。
    """
    library, _relative = split_library(asset_path)
    if library == 'shared':
        return [os.path.join(ASSETS, 'shared')]
    if library != '' and library != 'preload' and library != 'default':
        # `week7:...` 这种是整周的独立资源库（project.hxp 里 addAssetLibrary 注册的）。
        return [os.path.join(ASSETS, library)]
    return [
        os.path.join(ASSETS, 'shared'),
        os.path.join(ASSETS, 'preload'),
        ASSETS,
    ]


def resolve_asset(asset_path):
    """把 assetPath 解析成实际存在的文件/目录列表。

    返回 [(绝对路径, 相对 assets 的路径)]。空列表表示找不到（要么是纯色矩形、要么已经拆走）。
    """
    _library, relative = split_library(asset_path)
    base = 'images/' + relative.lstrip('/')

    results = []
    for root in library_roots(asset_path):
        for suffix in ('.png', '.xml', '.txt'):
            candidate = os.path.join(root, base + suffix)
            if os.path.isfile(candidate):
                results.append(candidate)
        directory = os.path.join(root, base)
        if os.path.isdir(directory):
            results.append(directory)

    if not results:
        return []

    # 去重（同一个文件可能被两个根目录同时命中）。
    unique = []
    seen = set()
    for path in results:
        key = os.path.realpath(path).lower()
        if key in seen:
            continue
        seen.add(key)
        unique.append(path)
    return unique


def existing_packs():
    """已经生成过的包：角色 → 所在的周。断点续跑时，内置资源里已经没有这些角色的 JSON 了。"""
    result = {}
    if not os.path.isdir(MODS):
        return result
    for name in sorted(os.listdir(MODS)):
        manifest_path = os.path.join(MODS, name, 'assetsmod.json')
        if not os.path.exists(manifest_path):
            continue
        try:
            manifest = read_json(manifest_path)
        except Exception:
            continue
        week = manifest.get('week') or name[len('assetsmod-'):] if name.startswith('assetsmod-') else manifest.get('week')
        for character in manifest.get('characters') or []:
            result[character.lower()] = week
    return result


def build_plan():
    weeks = week_songs()
    order = ordered_weeks(weeks)
    packed = existing_packs()

    char_week = {}          # 角色 → 首次登场的周
    char_source = {}        # 角色 → 出现的 (周, 曲目)

    # 第一轮：基础谱面。谁在哪一周第一次登场，就归哪一周。
    for week in order:
        for song in weeks.get(week, []):
            for character in song_characters(song):
                if is_core(character):
                    continue
                if character not in char_week:
                    char_week[character] = week
                    char_source[character] = (week, song)

    # 家族表：`pico` → week3，于是 `pico-pixel` / `pico-christmas` 这些没在基础谱面里出现的
    # 变体也跟着本体走，不会留在内置资源里变成「孤立角色」。
    family_week = {}
    for character, week in char_week.items():
        family_week.setdefault(family_key(character), week)

    # 变体谱面里出现的周，用来给 `otis-speaker` 这种没有本体的角色定位。
    variant_weeks = {}
    for week in order:
        for song in weeks.get(week, []):
            for character in song_variant_characters(song):
                if is_core(character):
                    continue
                variant_weeks.setdefault(character, week)

    # 第二轮：内置里剩下的非核心角色，按家族 → 变体引用周 的顺序归位。
    chars_dir = os.path.join(PRELOAD_DATA, 'characters')
    unassigned = []
    for name in sorted(os.listdir(chars_dir)):
        if not name.endswith('.json'):
            continue
        character = name[:-5]
        if is_core(character) or character in char_week or character.lower() in packed:
            continue
        # 变体谱面明确点名的角色优先（`stress` 的 `pico-holding-nene` 虽然长得像 `pico`，
        # 但只有周末曲用得到），家族前缀只做兜底。
        week = variant_weeks.get(character) or family_week.get(family_key(character))
        if week is None:
            unassigned.append(character)
            continue
        char_week[character] = week
        char_source[character] = (week, '')

    packs = {}
    for week in order:
        packs[week] = {'week': week, 'characters': [], 'assets': [], 'requires': set()}

    asset_owner = {}        # 相对 assets 路径 → 拥有它的包
    char_missing = []       # 找不到 JSON 的角色

    for character, week in char_week.items():
        json_path = os.path.join(PRELOAD_DATA, 'characters', character + '.json')
        if not os.path.exists(json_path):
            # 断点续跑：这个角色的 JSON 已经在某个包里了，就别再当成缺失。
            packed_week = packed.get(character.lower())
            if packed_week in packs:
                packs[packed_week]['characters'].append(character)
                continue
            char_missing.append(character)
            continue

        packs[week]['characters'].append(character)
        raw = read_json(json_path)
        for asset_path in collect_character_asset_paths(raw):
            for path in resolve_asset(asset_path):
                asset_rel = os.path.relpath(path, ASSETS).replace(os.sep, '/')
                if asset_rel in asset_owner:
                    owner = asset_owner[asset_rel]
                    if owner != week:
                        packs[week]['requires'].add(owner)
                    continue
                asset_owner[asset_rel] = week
                packs[week]['assets'].append(asset_rel)

    return {
        'order': order,
        'packs': packs,
        'char_missing': char_missing,
        'asset_owner': asset_owner,
        'unassigned': unassigned,
    }


def plan_size(plan):
    total = 0
    for pack in plan['packs'].values():
        for asset_rel in pack['assets']:
            path = os.path.join(ASSETS, asset_rel)
            if os.path.isfile(path):
                total += os.path.getsize(path)
            elif os.path.isdir(path):
                for dirpath, _dirnames, filenames in os.walk(path):
                    for name in filenames:
                        total += os.path.getsize(os.path.join(dirpath, name))
    return total


def print_plan(plan):
    log('周 → 扩展角色')
    log('-' * 70)
    for week in plan['order']:
        pack = plan['packs'][week]
        if not pack['characters'] and not pack['assets']:
            continue
        log('%-12s 角色: %s' % (week, ', '.join(pack['characters']) or '（无）'))
        if pack['requires']:
            log('%-12s 依赖: %s' % ('', ', '.join(sorted(pack['requires']))))
        files = 0
        for asset_rel in pack['assets']:
            path = os.path.join(ASSETS, asset_rel)
            if os.path.isfile(path):
                files += 1
            else:
                files += sum(len(f) for _r, _d, f in os.walk(path))
        log('%-12s 资源: %d 个文件（%d 个顶层条目）' % ('', files, len(pack['assets'])))

    if plan['char_missing']:
        log('')
        log('缺少角色 JSON（会被跳过）：%s' % ', '.join(plan['char_missing']))

    if plan['unassigned']:
        log('')
        log('无法归到任何一周、继续留在内置资源的角色：%s' % ', '.join(plan['unassigned']))

    log('')
    log('合计要移走的体积：%.1f MB' % (plan_size(plan) / (1024 * 1024)))


# --------------------------------------------------------------------------
# 写盘
# --------------------------------------------------------------------------

def manifest_for(plan, week):
    pack = plan['packs'][week]
    characters = pack['characters']
    title = week_label(week)
    return {
        'format': 'assetsmod',
        'formatVersion': 1,
        'id': week,
        'week': week,
        'name': title,
        'author': 'Micro Engine',
        'version': '1.0.0',
        'description': '按周拆分的角色资源包，提供：%s。不含 UI / 角色选择 / 舞台等必需资源。' % ('、'.join(characters) or '（空）'),
        'essential': False,
        'characters': characters,
        'requires': sorted(pack['requires']),
    }


def polymod_meta_for(manifest):
    return {
        'id': manifest['id'],
        'title': manifest['name'],
        'description': manifest['description'],
        'author': manifest['author'],
        'mod_version': manifest['version'],
        'api_version': '0.8.0',
        # 引擎生成的标记：`ModRegistry.readMod()` 读回 `funkin_generated_for` 就直接采信，
        # 不会在启动时重新探测内容。
        'funkin_generated': True,
        'funkin_generated_for': 'AssetsMod',
    }


def copy_entry(src, dst):
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    if os.path.isdir(src):
        shutil.copytree(src, dst, dirs_exist_ok=True)
    else:
        shutil.copy2(src, dst)


def move_entry(src, dst, backup_dir):
    # 先备份到 `_assetsmod_backup/<时间戳>/assets/...`，再移动。
    backup_path = os.path.join(backup_dir, 'assets', os.path.relpath(src, ASSETS))
    copy_entry(src, backup_path)
    copy_entry(src, dst)
    if os.path.isdir(src):
        shutil.rmtree(src)
    else:
        os.remove(src)


def merge_manifest(plan, week, pack_dir):
    """把这次算出来的清单与已有清单合并。

    断点续跑时（角色已经从内置资源移走、只剩在包里），这一次算出来的 `characters` 会比
    上一次少 —— 直接用会把已经分出去的角色从清单里抹掉，引擎就会认为「包声明不了这些角色」。
    """
    manifest = manifest_for(plan, week)

    existing_path = os.path.join(pack_dir, 'assetsmod.json')
    if not os.path.exists(existing_path):
        return manifest

    try:
        existing = read_json(existing_path)
    except Exception:
        return manifest

    merged = list(existing.get('characters') or [])
    for character in manifest['characters']:
        if character not in merged:
            merged.append(character)

    manifest['characters'] = merged
    manifest['requires'] = sorted(set(existing.get('requires') or []) | set(manifest['requires']))
    manifest['description'] = '按周拆分的角色资源包，提供：%s。不含 UI / 角色选择 / 舞台等必需资源。' % ('、'.join(merged) or '（空）')
    return manifest


def apply_plan(plan, copy_only):
    stamp = time.strftime('%Y%m%d-%H%M%S')
    backup_dir = os.path.join(BACKUP_ROOT, stamp)
    os.makedirs(backup_dir, exist_ok=True)

    # 第一遍：把「要搬哪些文件」全部算出来，并**先写备份清单**。
    # 上一次就是因为清单在最后才写，中途断掉之后备份目录不可还原。
    planned = []
    manifests = []

    for week in plan['order']:
        pack = plan['packs'][week]
        if not pack['characters'] and not pack['assets']:
            continue

        pack_dir = os.path.join(MODS, 'assetsmod-' + week)
        os.makedirs(pack_dir, exist_ok=True)
        manifest = merge_manifest(plan, week, pack_dir)
        manifests.append((week, pack_dir, manifest))

        for character in manifest['characters']:
            src = os.path.join(PRELOAD_DATA, 'characters', character + '.json')
            dst = os.path.join(pack_dir, 'data', 'characters', character + '.json')
            if os.path.exists(src) and not os.path.exists(dst):
                planned.append((src, dst))

        # 图集 → 与内置资源同构的 shared/images/...
        for asset_rel in pack['assets']:
            src = os.path.join(ASSETS, asset_rel)
            if not os.path.exists(src):
                continue
            # 统一落到包的 shared/ 下：`Paths.getPath()` 先查 shared 库，再查 preload，
            # 所以原来在 preload/images 的图集也能被同一套 assetPath 解析到。
            stripped = asset_rel[len('preload/'):] if asset_rel.startswith('preload/') else asset_rel
            if stripped.startswith('shared/'):
                stripped = stripped[len('shared/'):]
            dst = os.path.join(pack_dir, 'shared', stripped)
            if os.path.exists(dst):
                continue
            planned.append((src, dst))

    entries = [rel(src) for src, _dst in planned]
    with open(os.path.join(backup_dir, 'manifest.json'), 'w', encoding='utf-8', newline='\n') as fh:
        json.dump({'created': stamp, 'copyOnly': copy_only, 'entries': entries}, fh, ensure_ascii=False, indent=2)

    # 第二遍：写清单 + 搬文件。
    log('')
    for _week, pack_dir, manifest in manifests:
        with open(os.path.join(pack_dir, 'assetsmod.json'), 'w', encoding='utf-8', newline='\n') as fh:
            json.dump(manifest, fh, ensure_ascii=False, indent=2)
            fh.write('\n')
        with open(os.path.join(pack_dir, '_polymod_meta.json'), 'w', encoding='utf-8', newline='\n') as fh:
            json.dump(polymod_meta_for(manifest), fh, ensure_ascii=False, indent=2)
            fh.write('\n')
        log('  %-24s %d 个角色' % (rel(pack_dir) + '/', len(manifest['characters'])))

    for src, dst in planned:
        if copy_only:
            copy_entry(src, dst)
        else:
            move_entry(src, dst, backup_dir)

    return backup_dir, len(planned)


def write_index(plan):
    """把「哪一周由哪个包提供哪些角色」写进内置资源。

    这份索引是给「包没装 / 被关掉」时用的：角色本身不在内置资源里，但「本该有谁」必须在，
    否则引擎没有任何依据告诉玩家缺了什么。
    """
    entries = []
    for week in plan['order']:
        pack = plan['packs'][week]
        if not pack['characters']:
            continue

        # 索引以已写好的包清单为准（`apply` 里合并过，断点续跑才不会漏角色）。
        manifest_path = os.path.join(MODS, 'assetsmod-' + week, 'assetsmod.json')
        characters = pack['characters']
        requires = sorted(pack['requires'])
        name = week_label(week)
        if os.path.exists(manifest_path):
            try:
                manifest = read_json(manifest_path)
                characters = manifest.get('characters') or characters
                requires = manifest.get('requires') or requires
                name = manifest.get('name') or name
            except Exception:
                pass

        entries.append({
            'id': week,
            'dir': 'assetsmod-' + week,
            'week': week,
            'name': name,
            'essential': False,
            'characters': characters,
            'requires': requires,
        })

    index = {
        'version': 1,
        'note': '按周拆分的角色资源包索引。包本身在 mods/assetsmod-<周>/，必需资源（UI / 角色选择 / 舞台 / 图标 / 字体）永远内置。',
        'packs': entries,
    }
    path = os.path.join(PRELOAD_DATA, 'assetsmods.json')
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8', newline=chr(10)) as fh:
        json.dump(index, fh, ensure_ascii=False, indent=2)
        fh.write(chr(10))
    log('索引已写入 %s（%d 个包）' % (rel(path), len(entries)))


# --------------------------------------------------------------------------
# 还原 / 校验
# --------------------------------------------------------------------------

def restore(backup_dir):
    manifest_path = os.path.join(backup_dir, 'manifest.json')
    if not os.path.exists(manifest_path):
        log('找不到备份清单：%s' % manifest_path)
        return 1

    entries = read_json(manifest_path).get('entries') or []
    restored = 0
    for entry in entries:
        src = os.path.join(backup_dir, entry)
        dst = os.path.join(ROOT, entry)
        if not os.path.exists(src):
            log('备份里没有：%s' % entry)
            continue
        if os.path.exists(dst):
            log('目标已存在，跳过：%s' % entry)
            continue
        copy_entry(src, dst)
        restored += 1

    log('已还原 %d 个条目。' % restored)
    return 0


def all_asset_roots():
    """能解析 assetPath 的资源根，按查找优先级排列。

    内置两份（`shared` / `preload`），然后是每个包的 `shared/` 与包根（后者对应默认库 `images/`）。
    """
    roots = [
        os.path.join(ASSETS, 'shared'),
        os.path.join(ASSETS, 'preload'),
        ASSETS,
    ]
    pack_dirs = []
    if os.path.isdir(MODS):
        for name in sorted(os.listdir(MODS)):
            pack_dir = os.path.join(MODS, name)
            if os.path.exists(os.path.join(pack_dir, 'assetsmod.json')):
                pack_dirs.append(pack_dir)
                roots.append(os.path.join(pack_dir, 'shared'))
                roots.append(pack_dir)
    return roots, pack_dirs


def resolve_asset_with(asset_path, roots):
    library, relative = split_library(asset_path)
    if library != '' and library not in ('shared', 'preload', 'default'):
        # 整周独立资源库（`week7:` 之类）：只在内置资源里找，包不参与。
        roots = [os.path.join(ASSETS, library)]
    base = 'images/' + relative.lstrip('/')
    for root in roots:
        for suffix in ('.png', '.xml', '.txt'):
            candidate = os.path.join(root, base + suffix)
            if os.path.isfile(candidate):
                return candidate
        directory = os.path.join(root, base)
        if os.path.isdir(directory):
            return directory
    return None


def verify():
    problems = []
    roots, pack_dirs = all_asset_roots()

    # 1) 每一份角色 JSON（内置 + 包）的 assetPath 都要能解析到文件/目录。
    character_jsons = []
    chars_dir = os.path.join(PRELOAD_DATA, 'characters')
    if os.path.isdir(chars_dir):
        for name in sorted(os.listdir(chars_dir)):
            if name.endswith('.json'):
                character_jsons.append((os.path.join(chars_dir, name), '内置'))
    for pack_dir in pack_dirs:
        pack_chars = os.path.join(pack_dir, 'data', 'characters')
        if not os.path.isdir(pack_chars):
            continue
        for name in sorted(os.listdir(pack_chars)):
            if name.endswith('.json'):
                character_jsons.append((os.path.join(pack_chars, name), os.path.basename(pack_dir)))

    for path, owner in character_jsons:
        raw = read_json(path)
        for asset_path in collect_character_asset_paths(raw):
            if not asset_path or asset_path.startswith('#'):
                continue
            if resolve_asset_with(asset_path, roots) is None:
                problems.append('%s（%s）：assetPath "%s" 在资源和包里都找不到' % (os.path.basename(path), owner, asset_path))

    # 2) 包清单 / 索引 / 实际文件三者一致。
    packed_chars = {}
    index_path = os.path.join(PRELOAD_DATA, 'assetsmods.json')
    index_chars = {}
    if os.path.exists(index_path):
        for entry in read_json(index_path).get('packs') or []:
            for character in entry.get('characters') or []:
                index_chars[character.lower()] = entry.get('week')
    else:
        problems.append('缺少内置索引 assets/preload/data/assetsmods.json')

    for pack_dir in pack_dirs:
        manifest = read_json(os.path.join(pack_dir, 'assetsmod.json'))
        if manifest.get('format') != 'assetsmod':
            problems.append('%s：assetsmod.json 的 format 不是 assetsmod' % os.path.basename(pack_dir))
        if manifest.get('essential'):
            problems.append('%s：essential 必须是 false（必需资源不进包）' % os.path.basename(pack_dir))
        declared = manifest.get('characters') or []
        present = []
        pack_chars = os.path.join(pack_dir, 'data', 'characters')
        if os.path.isdir(pack_chars):
            present = [n[:-5] for n in os.listdir(pack_chars) if n.endswith('.json')]
        for character in declared:
            if character not in present:
                problems.append('%s：清单声明了 %s，但包里没有 data/characters/%s.json' % (os.path.basename(pack_dir), character, character))
            if character.lower() in packed_chars:
                problems.append('%s：角色 %s 同时在 %s 里' % (os.path.basename(pack_dir), character, packed_chars[character.lower()]))
            packed_chars[character.lower()] = os.path.basename(pack_dir)
            if index_chars.get(character.lower()) != manifest.get('week'):
                problems.append('%s：索引里 %s 的周和包清单不一致' % (os.path.basename(pack_dir), character))
        for character in present:
            if character not in declared:
                problems.append('%s：有 %s.json 但清单没声明它' % (os.path.basename(pack_dir), character))

    # 3) 所有谱面引用的角色都要能找到（内置或包）。
    available = set()
    if os.path.isdir(chars_dir):
        for name in os.listdir(chars_dir):
            if name.endswith('.json'):
                available.add(name[:-5].lower())
    available |= set(packed_chars)

    for week, songs in week_songs().items():
        for song in songs:
            for character in song_characters(song):
                if character.lower() not in available:
                    problems.append('%s/%s 引用的角色 "%s" 既不在内置资源也不在任何资源包里' % (week, song, character))

    # 4) 内置资源里不该再留下已经分出去的角色。
    for character in packed_chars:
        if os.path.exists(os.path.join(chars_dir, character + '.json')):
            problems.append('内置资源里还留着已拆分的角色 %s.json' % character)

    if problems:
        log('发现 %d 个问题：' % len(problems))
        for item in problems:
            log('  - ' + item)
        return 1

    log('OK：%d 个角色的资源都能解析，%d 个包与索引一致。' % (len(character_jsons), len(pack_dirs)))
    return 0



SCRIPT_REF_PATTERN = re.compile(r"""['"](characters/[A-Za-z0-9_\-/\.]+)['"]""")


def character_script_refs(character):
    """角色脚本（`assets/preload/scripts/characters/<id>.hxc`）里硬编码引用的图集。

    有些角色的额外图集（`NeneKnifeToss`、`otisSpeaker`…）不在角色 JSON 的 `assetPath` 里，
    而是脚本里 `Paths.getSparrowAtlas('characters/...')` 直接加载的 —— 这些也算角色资源。
    """
    path = os.path.join(ASSETS, 'preload', 'scripts', 'characters', character + '.hxc')
    if not os.path.isfile(path):
        return []
    try:
        text = open(path, encoding='utf-8', errors='ignore').read()
    except Exception:
        return []
    refs = []
    for match in SCRIPT_REF_PATTERN.finditer(text):
        ref = match.group(1)
        if ref not in refs:
            refs.append(ref)
    return refs


def builtin_protected_stems():
    """被**内置功能**引用的图集名字：源码、舞台脚本、谱面、玩家数据、周数据。

    这些哪怕有角色脚本在用也不能搬 —— 比如 `abot` / `abotPixel` 是音频可视化器
    （`ABotVis.hx`）的素材，搬进包之后关掉包可视化器就白屏。
    """
    protected = set()
    roots = [
        os.path.join(ROOT, 'source'),
        os.path.join(ASSETS, 'preload', 'scripts', 'stages'),
        os.path.join(ASSETS, 'preload', 'data', 'songs'),
        os.path.join(ASSETS, 'preload', 'data', 'players'),
        os.path.join(ASSETS, 'shared', 'data'),
        os.path.join(ASSETS, 'preload', 'images'),
        os.path.join(ASSETS, 'shared', 'images', 'stages'),
        os.path.join(ASSETS, 'exclude'),
    ]
    for root in roots:
        for dirpath, _dirs, files in os.walk(root):
            for name in files:
                if not name.endswith(('.hx', '.hxc', '.lua', '.json', '.xml', '.txt')):
                    continue
                try:
                    text = open(os.path.join(dirpath, name), encoding='utf-8', errors='ignore').read().lower()
                except Exception:
                    continue
                for match in SCRIPT_REF_PATTERN.finditer(text):
                    protected.add(match.group(1).lower())
                for match in re.finditer(r'characters/([a-z0-9_\-/]+)', text):
                    protected.add('characters/' + match.group(1))
    return protected


def locate_asset_files(asset_path):
    """在**所有**资源根（内置 + 各包的 shared）里找出这个 assetPath 的实际文件/目录。

    返回绝对路径列表。空列表表示真的找不到。
    """
    results = []
    seen = set()
    roots, _pack_dirs = all_asset_roots()

    library, relative = split_library(asset_path)
    base = 'images/' + relative.lstrip('/')
    search = [os.path.join(ASSETS, library)] if library not in ('', 'shared', 'preload', 'default') else roots

    for root in search:
        for suffix in ('.png', '.xml', '.txt'):
            candidate = os.path.join(root, base + suffix)
            if os.path.isfile(candidate):
                key = os.path.realpath(candidate).lower()
                if key not in seen:
                    seen.add(key)
                    results.append(candidate)
        directory = os.path.join(root, base)
        if os.path.isdir(directory):
            key = os.path.realpath(directory).lower()
            if key not in seen:
                seen.add(key)
                results.append(directory)
    return results


def rebalance(dry=False, with_scripts=False):
    """把「角色在用、但文件还在内置资源 / 别的包里」的图集挪到它该在的包里。

    断点续跑留下的后遗症：角色 JSON 已经在包里了，`apply` 就 `continue` 跳过了它的资源
    解析，于是 `otis`、`tankman/bloody`、`nene-*`、`sserafim/*` 这些图集还留在内置资源里
    —— 包本身能跑（内置图集仍在），但「角色资源独立成包」没做到。这个命令按**实际文件位置**
    从头对一遍，该搬的搬、该记依赖的记依赖，跑多少遍结果都一样。
    """
    packs = []
    if os.path.isdir(MODS):
        for name in sorted(os.listdir(MODS)):
            pack_dir = os.path.join(MODS, name)
            manifest_path = os.path.join(pack_dir, 'assetsmod.json')
            if not os.path.exists(manifest_path):
                continue
            manifest = read_json(manifest_path)
            packs.append((manifest.get('week') or name[len('assetsmod-'):], pack_dir, manifest))

    if not packs:
        log('还没有资源包。')
        return 1

    packs.sort(key=lambda item: (WEEK_ORDER.index(item[0]) if item[0] in WEEK_ORDER else 99, item[0]))

    stamp = time.strftime('%Y%m%d-%H%M%S')
    backup_dir = os.path.join(BACKUP_ROOT, stamp, 'rebalance')
    owner = {}        # assetPath（归一化）→ 周
    requires = {week: set() for week, _d, _m in packs}
    moves = []        # (src, dst)
    problems = []
    notes = []

    for week, pack_dir, manifest in packs:
        chars_dir = os.path.join(pack_dir, 'data', 'characters')
        names = []
        if os.path.isdir(chars_dir):
            names = [n for n in sorted(os.listdir(chars_dir)) if n.endswith('.json')]

        for name in names:
            raw = read_json(os.path.join(chars_dir, name))
            for asset_path in collect_character_asset_paths(raw):
                if not asset_path or asset_path.startswith('#'):
                    continue
                library, relative = split_library(asset_path)
                if library not in ('', 'shared', 'preload', 'default'):
                    continue  # 整周独立资源库永远内置

                key = (library if library in ('shared', 'preload') else '') + '/' + relative.lstrip('/').lower()
                if key in owner:
                    if owner[key] != week:
                        requires[week].add(owner[key])
                    continue

                found = locate_asset_files(asset_path)
                if not found:
                    problems.append('%s/%s：assetPath "%s" 在包里和内置资源都找不到' % (week, name[:-5], asset_path))
                    continue

                owner[key] = week
                for src in found:
                    # 统一落到包的 `shared/images/<相对路径>`：没前缀的 assetPath 也会先查
                    # shared 库，所以搬过去之后原 assetPath 一个字都不用改。
                    suffix = os.path.splitext(src)[1] if os.path.isfile(src) else ''
                    dst = os.path.join(pack_dir, 'shared', 'images', relative.lstrip('/')) + suffix
                    if os.path.realpath(src).lower() == os.path.realpath(dst).lower():
                        continue
                    moves.append((src, dst))
                    notes.append('%s ← %s' % (rel(dst), rel(src)))

    # 第二遍（默认关闭）：角色脚本里硬编码的图集（`NeneKnifeToss`、`otisSpeaker`…）。
    # 默认不跑：这些素材经常被两周共用（`pico-dark.hxc` 和 `pico-playable.hxc` 都引用
    # `NeneKnifeToss`），硬搬会把同一个目录拆到两个包里 —— 在大小写敏感的 Android 上
    # 直接解析不到。要试就加 `--with-scripts`，先 `--dry` 看清楚。
    pack_by_week = {week: pack_dir for week, pack_dir, _m in packs}
    script_users = {}
    for week, _pack_dir, manifest in packs:
        for character in manifest.get('characters') or []:
            for ref in character_script_refs(character):
                users = script_users.setdefault(ref.lower(), [])
                if week not in users:
                    users.append(week)

    protected = builtin_protected_stems() if with_scripts else set()
    # 按**目录前缀**保护：源码引用的是 `characters/abot/aBotViz`，但角色脚本会引用
    # `characters/abot/dark/...` —— 同一套素材不能拆到两个包里，所以整目录一起留。
    protected_prefixes = set()
    for item in protected:
        parts = item.split('/')
        if len(parts) >= 2:
            protected_prefixes.add('/'.join(parts[:2]))

    for ref, weeks in (sorted(script_users.items()) if with_scripts else []):
        if ref in protected or '/'.join(ref.split('/')[:2]) in protected_prefixes:
            notes.append('跳过（内置功能/谱面/舞台在用）：%s' % ref)
            continue
        if len(weeks) != 1:
            # 两周共用同一套素材时，谁先谁后都会让另一周多一个依赖，收益抵不过风险。
            notes.append('跳过（多周共用）：%s ← %s' % (ref, ', '.join(weeks)))
            continue

        # 已经在某个包里了：只补依赖，不搬。
        found = locate_asset_files(ref)
        if not found:
            continue
        holder = None
        for src in found:
            real = os.path.realpath(src).lower()
            for week, pack_dir in pack_by_week.items():
                if real.startswith(os.path.realpath(pack_dir).lower() + os.sep):
                    holder = week
        if holder is not None:
            for other in weeks:
                if other != holder:
                    requires[other].add(holder)
            continue

        target = weeks[0]
        pack_dir = pack_by_week.get(target)
        if pack_dir is None:
            continue
        for other in weeks:
            if other != target:
                requires[other].add(target)
        for src in found:
            suffix = os.path.splitext(src)[1] if os.path.isfile(src) else ''
            dst = os.path.join(pack_dir, 'shared', 'images', ref) + suffix
            if os.path.realpath(src).lower() == os.path.realpath(dst).lower():
                continue
            moves.append((src, dst))
            notes.append('%s ← %s' % (rel(dst), rel(src)))

    if moves and not dry:
        os.makedirs(backup_dir, exist_ok=True)
        with open(os.path.join(backup_dir, 'manifest.json'), 'w', encoding='utf-8', newline=chr(10)) as fh:
            json.dump({'created': stamp, 'entries': [rel(src) for src, _d in moves]}, fh, ensure_ascii=False, indent=2)
        for src, dst in moves:
            move_entry(src, dst, backup_dir)

    for week, pack_dir, manifest in packs:
        manifest['requires'] = sorted(requires[week])
        if dry:
            continue
        with open(os.path.join(pack_dir, 'assetsmod.json'), 'w', encoding='utf-8', newline=chr(10)) as fh:
            json.dump(manifest, fh, ensure_ascii=False, indent=2)
            fh.write(chr(10))

    index_path = os.path.join(PRELOAD_DATA, 'assetsmods.json')
    if os.path.exists(index_path) and not dry:
        index = read_json(index_path)
        by_week = {week: sorted(requires[week]) for week, _d, _m in packs}
        for entry in index.get('packs') or []:
            if entry.get('week') in by_week:
                entry['requires'] = by_week[entry['week']]
        with open(index_path, 'w', encoding='utf-8', newline=chr(10)) as fh:
            json.dump(index, fh, ensure_ascii=False, indent=2)
            fh.write(chr(10))

    if dry:
        log('（dry-run）计划归位 %d 个图集条目：' % len(moves))
        for line in notes:
            log('  ' + line)
    else:
        log('归位 %d 个图集条目' % len(moves))
    for week, _d, _m in packs:
        log('%-12s requires: %s' % (week, ', '.join(sorted(requires[week])) or '（无）'))
    if moves:
        log('备份：%s' % rel(os.path.join(backup_dir, 'manifest.json')))
    if problems:
        log('发现 %d 个无法解析的资源引用：' % len(problems))
        for item in problems:
            log('  - ' + item)
        return 1
    return 0


def recompute_dependencies():
    """按**实际文件位置**重算各包的 `requires`。

    `apply` 算出来的 `requires` 只看「这次搬了哪些文件」，一旦断点续跑（角色 JSON 已经在
    包里、内置里没有）就会算错方向 —— 曾经出现过 `week3` 依赖 `weekend1` 这种把主周挂到
    扩展包上的记录。这里改成事后实测：某个包里的角色用到的 assetPath，只有去**别的包**里
    才找得到，那就是真依赖。
    """
    packs = []
    if os.path.isdir(MODS):
        for name in sorted(os.listdir(MODS)):
            pack_dir = os.path.join(MODS, name)
            manifest_path = os.path.join(pack_dir, 'assetsmod.json')
            if not os.path.exists(manifest_path):
                continue
            try:
                manifest = read_json(manifest_path)
            except Exception:
                continue
            packs.append((manifest.get('week') or name[len('assetsmod-'):], pack_dir, manifest))

    if not packs:
        log('还没有资源包。')
        return 1

    builtin_roots = [os.path.join(ASSETS, 'shared'), os.path.join(ASSETS, 'preload'), ASSETS]
    problems = []

    for week, pack_dir, manifest in packs:
        own_roots = [os.path.join(pack_dir, 'shared'), pack_dir]
        requires = set()
        chars_dir = os.path.join(pack_dir, 'data', 'characters')
        names = []
        if os.path.isdir(chars_dir):
            names = [n for n in sorted(os.listdir(chars_dir)) if n.endswith('.json')]

        for name in names:
            raw = read_json(os.path.join(chars_dir, name))
            for asset_path in collect_character_asset_paths(raw):
                if not asset_path or asset_path.startswith('#'):
                    continue
                library, _relative = split_library(asset_path)
                if library not in ('', 'shared', 'preload', 'default'):
                    continue  # 整周独立资源库（week7: 等）永远内置，跟包无关
                if resolve_asset_with(asset_path, own_roots) is not None:
                    continue
                if resolve_asset_with(asset_path, builtin_roots) is not None:
                    continue
                owners = [other_week for other_week, other_dir, _m in packs
                          if other_week != week and resolve_asset_with(asset_path, [os.path.join(other_dir, 'shared'), other_dir]) is not None]
                if owners:
                    requires.update(owners)
                else:
                    problems.append('%s/%s：assetPath "%s" 在包里和内置资源都找不到' % (week, name[:-5], asset_path))

        manifest['requires'] = sorted(requires)
        manifest_path = os.path.join(pack_dir, 'assetsmod.json')
        with open(manifest_path, 'w', encoding='utf-8', newline=chr(10)) as fh:
            json.dump(manifest, fh, ensure_ascii=False, indent=2)
            fh.write(chr(10))
        log('%-12s requires: %s' % (week, ', '.join(sorted(requires)) or '（无）'))

    # 索引里的 requires 也跟着对齐（引擎读的是索引，包清单只给做包的人看）。
    index_path = os.path.join(PRELOAD_DATA, 'assetsmods.json')
    if os.path.exists(index_path):
        index = read_json(index_path)
        by_week = {week: manifest.get('requires') or [] for week, _d, manifest in packs}
        for entry in index.get('packs') or []:
            if entry.get('week') in by_week:
                entry['requires'] = by_week[entry['week']]
        with open(index_path, 'w', encoding='utf-8', newline=chr(10)) as fh:
            json.dump(index, fh, ensure_ascii=False, indent=2)
            fh.write(chr(10))
        log('索引已同步 %s' % rel(index_path))

    if problems:
        log('发现 %d 个无法解析的资源引用：' % len(problems))
        for item in problems:
            log('  - ' + item)
        return 1
    return 0


def deploy(targets):
    """把 `mods/assetsmod-*` 复制到**运行时**的 mods 目录。

    release 构建读的是 `<exe 同目录>/mods/`，debug 构建因为 `REDIRECT_ASSETS_FOLDER`
    读的是仓库根的 `example_mods/` —— 两处都不是仓库根的 `mods/`，所以必须显式复制。
    """
    source_dirs = []
    if os.path.isdir(MODS):
        for name in sorted(os.listdir(MODS)):
            if name.startswith('assetsmod-') and os.path.isdir(os.path.join(MODS, name)):
                source_dirs.append(name)

    if not source_dirs:
        log('还没有生成任何资源包，先跑 apply。')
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
        for name in source_dirs:
            src = os.path.join(MODS, name)
            dst = os.path.join(target, name)
            copy_entry(src, dst)
        log('已部署 %d 个资源包 → %s' % (len(source_dirs), rel(target)))

    return 0


# --------------------------------------------------------------------------

def main():
    parser = argparse.ArgumentParser(description='把按周才用到的角色拆成 AssetsMod 资源包')
    parser.add_argument('command', choices=['plan', 'apply', 'verify', 'restore', 'deploy', 'deps', 'rebalance'])
    parser.add_argument('target', nargs='?', help='restore 时的备份目录')
    parser.add_argument('--copy', action='store_true', help='apply 时只复制，不从内置资源里移走')
    parser.add_argument('--force', action='store_true', help='允许覆盖已存在的资源包')
    parser.add_argument('--dry', action='store_true', help='rebalance 时只列出要搬什么，不动文件')
    parser.add_argument('--with-scripts', dest='with_scripts', action='store_true',
                        help='rebalance 时连角色脚本里硬编码的图集一起搬（会拆开多周共用的目录，慎用）')
    parser.add_argument('--to', action='append', default=[],
                        help='deploy 的目标 mods 目录（可多次指定；默认 release/debug 两个运行时目录）')
    args = parser.parse_args()

    if args.command == 'restore':
        if not args.target:
            log('用法：assetsmod_build.py restore <备份目录>')
            return 2
        return restore(args.target)

    if args.command == 'verify':
        return verify()

    if args.command == 'deps':
        return recompute_dependencies()

    if args.command == 'rebalance':
        return rebalance(dry=args.dry, with_scripts=args.with_scripts)

    if args.command == 'deploy':
        return deploy(args.to)

    plan = build_plan()
    print_plan(plan)

    if args.command == 'plan':
        return 0

    if not args.force:
        existing = [os.path.join(MODS, 'assetsmod-' + w) for w in plan['order']
                    if os.path.isdir(os.path.join(MODS, 'assetsmod-' + w))]
        if existing:
            log('')
            log('已存在资源包目录（加 --force 覆盖）：%s' % ', '.join(rel(p) for p in existing))
            return 3

    backup_dir, count = apply_plan(plan, args.copy)
    write_index(plan)
    log('')
    log('完成：处理 %d 个条目，备份在 %s' % (count, rel(backup_dir)))
    log('下一步：python tools/assetsmod_build.py verify')
    return 0


if __name__ == '__main__':
    sys.exit(main())
