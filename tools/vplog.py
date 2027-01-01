#!/usr/bin/env python3
"""Compact digest of VibeAITools SavedVariables debug logs (token-saving first step for in-game bugs).

Usage:
  python3 tools/vplog.py                     # latest session of the most recently changed character
  python3 tools/vplog.py Булкодевка          # latest session of that character
  python3 tools/vplog.py path/to/VibeAITools.lua
  python3 tools/vplog.py Булкодевка --since 22:00
  python3 tools/vplog.py Булкодевка --last 10     # last 10 minutes before the last log entry
  python3 tools/vplog.py --chars             # characters by SV modification time, newest first
  python3 tools/vplog.py --all               # whole ring buffer, not only the latest session
"""
import argparse
import datetime
import glob
import os
import re
import sys

WTF = "/media/vasilii/externalssd/WorldOfWarcraft/WTF/Account/*/*/*/SavedVariables/VibeAITools.lua"
GAP_SECONDS = 10 * 60
MAX_LINES = 60

ENTRY = re.compile(r'"((?:[^"\\]|\\.)*)",?\s*--\s*\[\d+\]')
STAMP = re.compile(r"^(\d\d):(\d\d):(\d\d) (.*)$", re.S)


def sv_files():
    return sorted(glob.glob(WTF), key=os.path.getmtime, reverse=True)


def char_name(path):
    return os.path.basename(os.path.dirname(os.path.dirname(path)))


def resolve(arg):
    if arg and os.path.isfile(arg):
        return arg
    files = sv_files()
    if not files:
        sys.exit("VibeAITools SavedVariables not found under " + WTF)
    if not arg:
        return files[0]
    for f in files:
        if char_name(f) == arg:
            return f
    sys.exit("character not found: %s (known: %s)" % (arg, ", ".join(char_name(f) for f in files)))


def lua_unescape(s):
    return s.replace('\\"', '"').replace("\\\\", "\\").replace("\\n", " | ")


def read_debug(path):
    text = open(path, encoding="utf-8", errors="replace").read()
    m = re.search(r'\["debug"\]\s*=\s*\{', text)
    entries = []
    if m:
        i = m.end()
        depth = 1
        j = i
        while j < len(text) and depth:
            c = text[j]
            if c == '"':
                j += 1
                while j < len(text) and text[j] != '"':
                    j += 2 if text[j] == "\\" else 1
            elif c == "{":
                depth += 1
            elif c == "}":
                depth -= 1
                if depth == 0:
                    break
            j += 1
        block = text[i:j]
        for em in re.finditer(r'"((?:[^"\\]|\\.)*)"', block):
            entries.append(lua_unescape(em.group(1)))
    err = re.search(r'\["lastError"\]\s*=\s*"((?:[^"\\]|\\.)*)"', text)
    err_at = re.search(r'\["lastErrorAt"\]\s*=\s*(\d+)', text)
    ver = re.search(r'\["version"\]\s*=\s*"([^"]*)"', text)
    return entries, (lua_unescape(err.group(1)) if err else None), (int(err_at.group(1)) if err_at else None)


def secs(h, m, s):
    return h * 3600 + m * 60 + s


def parse(entries):
    out = []
    for e in entries:
        m = STAMP.match(e)
        if m:
            out.append((secs(int(m.group(1)), int(m.group(2)), int(m.group(3))), e[:8], m.group(4)))
        else:
            out.append((None, "", e))
    return out


def latest_session(rows):
    if not rows:
        return rows
    start = 0
    for i in range(1, len(rows)):
        a, b = rows[i - 1][0], rows[i][0]
        if a is None or b is None:
            continue
        diff = b - a
        if diff < -GAP_SECONDS or diff > GAP_SECONDS:
            start = i
    return rows[start:]


def kind(msg):
    if msg.startswith("ошибка") or "attempt to" in msg or "stack traceback" in msg:
        return "error"
    if msg.startswith("клик"):
        return "click"
    if msg.startswith("сумки"):
        return "bag"
    if "AH" in msg or "запрос" in msg or msg.startswith("sell scan") or msg.startswith("search"):
        return "ah"
    return "other"


def collapse(rows):
    """Group consecutive identical lines, and consecutive identical click/result pairs."""
    msgs = [r[2] for r in rows]
    out = []
    i = 0
    while i < len(rows):
        stamp, msg = rows[i][1], rows[i][2]
        # pair: click line followed by its result line, repeated
        if i + 1 < len(rows) and msg.startswith("клик ") and not msg.startswith("клик результат")                 and rows[i + 1][2].startswith("клик результат"):
            a, b = msg, rows[i + 1][2]
            n = 0
            j = i
            last = stamp
            while j + 1 < len(rows) and rows[j][2] == a and rows[j + 1][2] == b:
                n += 1
                last = rows[j + 1][1]
                j += 2
            if n > 1:
                out.append((stamp, last, n, a + "  =>  " + b[len("клик результат: "):] if b.startswith("клик результат: ") else b))
                i = j
                continue
        n = 1
        j = i + 1
        while j < len(rows) and rows[j][2] == msg:
            n += 1
            j += 1
        out.append((stamp, rows[j - 1][1], n, msg))
        i = j
    return out


def fmt(item):
    first, last, n, msg = item
    span = first if first == last else first + "-" + last
    return "%s %s%s" % (span, msg, (" x%d" % n) if n > 1 else "")


def main():
    ap = argparse.ArgumentParser(description="Compact VibeAITools SavedVariables log digest")
    ap.add_argument("who", nargs="?", help="character name or path to VibeAITools.lua")
    ap.add_argument("--since", help="HH:MM, keep entries at or after this time")
    ap.add_argument("--last", type=int, help="keep the last N minutes before the last entry")
    ap.add_argument("--all", action="store_true", help="whole ring buffer")
    ap.add_argument("--chars", action="store_true", help="list characters by SV mtime")
    ap.add_argument("--lines", type=int, default=MAX_LINES, help="output cap (default 60)")
    a = ap.parse_args()

    if a.chars:
        if not sv_files():
            print('no VibeAITools SavedVariables found (this option looks in the game WTF folder on the user machine)')
        for f in sv_files():
            mt = datetime.datetime.fromtimestamp(os.path.getmtime(f))
            print("%s  %-12s  %s" % (mt.strftime("%Y-%m-%d %H:%M:%S"), char_name(f), f))
        return

    path = resolve(a.who)
    entries, last_err, last_err_at = read_debug(path)
    rows = parse(entries)
    mt = datetime.datetime.fromtimestamp(os.path.getmtime(path)).strftime("%Y-%m-%d %H:%M:%S")
    scope = "latest session"
    if a.since:
        h, m = [int(x) for x in a.since.split(":")[:2]]
        lim = secs(h, m, 0)
        rows = [r for r in rows if r[0] is not None and r[0] >= lim]
        scope = "since " + a.since
    elif a.last:
        timed = [r[0] for r in rows if r[0] is not None]
        if timed:
            lim = timed[-1] - a.last * 60
            rows = [r for r in rows if r[0] is not None and r[0] >= lim]
        scope = "last %d min" % a.last
    elif not a.all:
        rows = latest_session(rows)
    else:
        scope = "whole buffer"

    lines = []
    span = (rows[0][1] + "-" + rows[-1][1]) if rows else "-"
    lines.append("%s | SV saved %s | %s %s | %d entries in buffer, %d shown" % (
        char_name(path) if not os.path.dirname(a.who or "") else path, mt, scope, span, len(entries), len(rows)))
    if last_err:
        when = datetime.datetime.fromtimestamp(last_err_at).strftime("%d.%m %H:%M:%S") if last_err_at else "?"
        lines.append("lastError %s: %s" % (when, last_err[:300]))

    errors = {}
    order = []
    for t, stamp, msg in rows:
        if kind(msg) == "error":
            key = re.sub(r":\d+:", ":N:", msg)[:220]
            if key not in errors:
                errors[key] = [stamp, 0, msg[:220]]
                order.append(key)
            errors[key][1] += 1
    if order:
        lines.append("errors:")
        for k in order:
            st, n, msg = errors[k]
            lines.append("  %s %s%s" % (st, msg, (" x%d" % n) if n > 1 else ""))

    lines.append("timeline:")
    body = [fmt(x) for x in collapse(rows)]
    budget = max(5, a.lines - len(lines) - 1)
    if len(body) > budget:
        head = budget // 3
        tail = budget - head
        body = body[:head] + ["... %d lines skipped (use --since/--last) ..." % (len(body) - head - tail)] + body[-tail:]
    lines.extend(body)
    print("\n".join(lines[:a.lines]))


if __name__ == "__main__":
    main()
