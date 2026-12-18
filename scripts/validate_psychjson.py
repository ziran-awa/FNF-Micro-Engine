"""Faithful Python port of PsychJson.toStrictJson, used to validate the rewrite rules
against every JSON file shipped by the enabled Psych mods before paying for a Haxe build."""

import json
import os

OPEN_BRACE = ord('{')
CLOSE_BRACE = ord('}')
OPEN_BRACKET = ord('[')
CLOSE_BRACKET = ord(']')
QUOTE = ord('"')
COMMA = ord(',')
COLON = ord(':')
SLASH = ord('/')
STAR = ord('*')
BACKSLASH = ord('\\')
NEWLINE = ord('\n')
CR = ord('\r')

WHITESPACE = {NEWLINE, CR, ord(' '), ord('\t')}


def skip_line_comment(s, i):
    i += 2
    while i < len(s):
        if s[i] in ('\n', '\r'):
            break
        i += 1
    return i


def skip_block_comment(s, i):
    i += 2
    while i + 1 < len(s):
        if s[i] == '*' and s[i + 1] == '/':
            return i + 2
        i += 1
    return len(s)


def is_bare_token_char(c):
    return c.isdigit() or c.isalpha() or c in '-+.'


def next_significant_is_closer(s, i):
    while i < len(s):
        c = s[i]
        if c == '/' and i + 1 < len(s):
            if s[i + 1] == '/':
                i = skip_line_comment(s, i)
                continue
            if s[i + 1] == '*':
                i = skip_block_comment(s, i)
                continue
        if c in (' ', '\t', '\n', '\r'):
            i += 1
            continue
        return c in ('}', ']')
    return False


def to_strict_json(s):
    out = []
    i = 0
    n = len(s)
    in_string = False
    escaped = False
    depth = 0
    at_value_end = False

    while i < n:
        c = s[i]

        if in_string:
            out.append(c)
            if escaped:
                escaped = False
            elif c == '\\':
                escaped = True
            elif c == '"':
                in_string = False
                at_value_end = True
            i += 1
            continue

        if c == '/' and i + 1 < n:
            if s[i + 1] == '/':
                i = skip_line_comment(s, i)
                out.append(' ')
                continue
            if s[i + 1] == '*':
                i = skip_block_comment(s, i)
                out.append(' ')
                continue

        if c in ('{', '['):
            if at_value_end:
                if depth == 0:
                    return ''.join(out)
                out.append(',')
            out.append(c)
            depth += 1
            at_value_end = False
        elif c in ('}', ']'):
            out.append(c)
            if depth > 0:
                depth -= 1
            at_value_end = True
        elif c == ',':
            if next_significant_is_closer(s, i + 1):
                i += 1
                continue
            out.append(',')
            at_value_end = False
        elif c == ':':
            out.append(':')
            at_value_end = False
        elif c == '"':
            if at_value_end:
                if depth == 0:
                    return ''.join(out)
                out.append(',')
            out.append('"')
            in_string = True
            at_value_end = False
        elif c in ('\n', '\r', ' ', '\t'):
            out.append(c)
        else:
            if at_value_end:
                if depth == 0:
                    return ''.join(out)
                out.append(',')
            consumed = False
            while i < n and is_bare_token_char(s[i]):
                out.append(s[i])
                i += 1
                consumed = True
            if not consumed:
                out.append(s[i])
                i += 1
            at_value_end = True
            continue

        i += 1

    return ''.join(out)


def parse(contents):
    if contents is None:
        return None
    cleaned = to_strict_json(contents)
    if len(cleaned.strip()) == 0:
        return None
    return json.loads(cleaned)


MODS = ['Akage Reimagined', 'BF-31world', 'Creepypasta JP', 'hungry']
ROOT = r'D:\funkincn\funkin\export\release\windows\bin\mods'

strict_ok = tolerant_ok = neither = 0
newly_fixed = []
still_bad = []

for mod in MODS:
    for root, dirs, files in os.walk(os.path.join(ROOT, mod)):
        for f in files:
            if not f.lower().endswith('.json'):
                continue
            p = os.path.join(root, f)
            try:
                raw = open(p, encoding='utf-8-sig').read()
            except Exception:
                continue
            rel = os.path.relpath(p, ROOT)

            try:
                json.loads(raw)
                strict = True
            except Exception:
                strict = False

            try:
                v = parse(raw)
                tol = True
            except Exception as e:
                tol = False
                err = str(e)[:70]

            if strict and tol:
                strict_ok += 1
            elif not strict and tol:
                tolerant_ok += 1
                newly_fixed.append(rel)
            else:
                neither += 1
                still_bad.append((rel, err if not tol else 'strict-only'))

print('files strict-parseable AND tolerant-parseable :', strict_ok)
print('files ONLY tolerant-parseable (newly fixed)    :', tolerant_ok)
print('files that FAIL BOTH                           :', neither)
print()
print('--- newly fixed by the tolerant rewrite ---')
for r in newly_fixed:
    print('   OK ', r)
print()
print('--- still failing ---')
for r, e in still_bad:
    print('   BAD', r, '->', e)
