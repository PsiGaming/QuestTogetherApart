#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Turn an upstream QuestTogether tree into QuestTogether Apart.

Run from anywhere: python3 apart/rename.py [repo root]
Deterministic and idempotent: run it again after every upstream merge.

Renamed: the addon's global table and saved variables, the .toc files, frame
and settings-category names, slash commands, key bindings, media paths and
chat-link types, so the fork and the original can be installed side by side.
Never renamed: anything on the wire (the "QuestTogether3" addon prefix and the
chat-channel names), translated UI text (strings passed to L()), local variables.
"""
import os
import re
import subprocess
import sys

ROOT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), ".."))
VERSION = open(os.path.join(ROOT, "apart", "VERSION")).read().strip()

# Loaded right after Localization.lua, before anything translates text.
EARLY_FILE = "ApartTranslate.lua"
# Our own Lua files, loaded last by the main .toc (after every upstream file).
APART_FILES = [
    "ApartDefaults.lua",
    "ApartDevData.lua",
    "ApartQuestie.lua",
    "ApartSync.lua",
    "ApartAlts.lua",
    "ApartCompare.lua",
    "ApartOptions.lua",
    "ApartWindow.lua",
    "ApartTheme.lua",
]

GLOBALS = {"QuestTogether", "QuestTogetherDB", "QuestTogetherVIP"}
SKIP_DIRS = {".git", "QuestTogether_Tests", "locales", "apart", "node_modules"}
# Translation catalogues and release-note history are keyed by display text.
SKIP_FILES = {"Locales.lua", "LocalizedReleaseNotes.lua", "ReleaseNotesHistory.lua"}


def lex(src):
    """Yield (kind, text, start, end) for a Lua source; comments are dropped."""
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        if c.isspace():
            i += 1
            continue
        if src.startswith("--", i):
            m = re.match(r"--\[(=*)\[", src[i:])
            if m:
                end = src.find("]" + m.group(1) + "]", i)
                i = n if end < 0 else end + len(m.group(1)) + 2
            else:
                end = src.find("\n", i)
                i = n if end < 0 else end
            continue
        m = re.match(r"\[(=*)\[", src[i:])
        if m:
            end = src.find("]" + m.group(1) + "]", i)
            end = n if end < 0 else end + len(m.group(1)) + 2
            yield ("str", src[i:end], i, end)
            i = end
            continue
        if c in "\"'":
            j = i + 1
            while j < n and src[j] != c:
                j += 2 if src[j] == "\\" else 1
            yield ("str", src[i:j + 1], i, j + 1)
            i = j + 1
            continue
        m = re.match(r"[A-Za-z_][A-Za-z0-9_]*", src[i:])
        if m:
            yield ("id", m.group(0), i, i + len(m.group(0)))
            i += len(m.group(0))
            continue
        m = re.match(r"\d[\w.]*|\.\.\.|\.\.|==|~=|<=|>=|::", src[i:])
        tok = m.group(0) if m else c
        yield ("op", tok, i, i + len(tok))
        i += len(tok)


def declared_locals(toks):
    names = set()
    for k, t in enumerate(toks):
        if t[0] == "id" and t[1] == "local":
            j = k + 1
            if j < len(toks) and toks[j][1] == "function":
                j += 1
            while j < len(toks) and toks[j][0] == "id":
                names.add(toks[j][1])
                j += 1
                if j < len(toks) and toks[j][1] == ",":
                    j += 1
                else:
                    break
    return names


FRAME_NAME = re.compile(r'^(["\'])QuestTogether(?!Apart)((?:\w+Panel)|MinimapButton|PersonalBubbleAnchor|NameplateScanTooltip)\1$')
MEDIA_PATH = re.compile(r"(?i)(addons(?:\\\\|/))QuestTogether(?=\\\\|/)")
LINK_TYPE = re.compile(r"questtogether(log|quest|coord|tip)")


# "QuestTogether" is also a chat-channel name (the original's announcement
# channel); lines about channels, prefixes or received messages keep it as is.
WIRE_LINE = re.compile(r"(?i)channel|director|prefix|commreceived|receivecommunication|"
                       r"you_joined|not_allowed|refused|questtogether3|announce1|swapchat")

SLASH_COMMANDS = {"/qt": "/qta", "/questtogether": "/questtogetherapart",
                  "/questogether": "/questogetherapart", "/qtd": "/qtad"}


# Upstream's tests use the bare name both for channels and for the addon; there
# only lines that load or identify the addon by name are renamed.
TEST_ADDON_LINE = re.compile(r'LoadManifest|loadfile|_Tests"|ADDON_ACTION|opened\[2\]|return "QuestTogether", 18|registry\.QuestTogether'
                             r'|Equal\(name, "QuestTogether"\)')  # the addon name given to QuestieDB


def rename_string(text, line, is_test):
    if "SLASH_" in line and text[1:-1] in SLASH_COMMANDS:
        return text[0] + SLASH_COMMANDS[text[1:-1]] + text[-1]
    # Commands shown to or typed for the player (help, a macro body), as ApartTranslate.lua does at runtime.
    text = re.sub(r"/qtd(?![A-Za-z0-9])", "/qtad", text)
    text = re.sub(r"/qt(?![A-Za-z0-9])", "/qta", text)
    allowed = TEST_ADDON_LINE.search(line) if is_test else not WIRE_LINE.search(line)
    if text[1:-1] == "QuestTogether" and allowed:
        return text[0] + "QuestTogetherApart" + text[-1]
    text = FRAME_NAME.sub(lambda m: m.group(1) + "QuestTogetherApart" + m.group(2) + m.group(1), text)
    text = text.replace("QuestTogether_Tests", "QuestTogetherApart_Tests")
    text = text.replace("QuestTogether.toc", "QuestTogetherApart.toc")
    text = MEDIA_PATH.sub(r"\1QuestTogetherApart", text)
    text = LINK_TYPE.sub(r"questtogetherapart\1", text)
    return text


def rename_identifier(name, prev, prevprev, local_names):
    if re.match(r"^(SLASH_|BINDING_HEADER_|BINDING_NAME_)?QUESTTOGETHER(?!APART)", name):
        return name.replace("QUESTTOGETHER", "QUESTTOGETHERAPART", 1)
    if name == "QuestTogether_Tests":
        return "QuestTogetherApart_Tests"
    if name in GLOBALS:
        if prev == "." and prevprev == "_G":
            return name.replace("QuestTogether", "QuestTogetherApart", 1)
        if prev not in (".", ":") and name not in local_names:
            return name.replace("QuestTogether", "QuestTogetherApart", 1)
    return name


def rename_lua(path):
    src = open(path, encoding="utf-8").read()
    rel = os.path.relpath(path, ROOT)
    is_test = rel.startswith("scripts" + os.sep) or rel == "Tests.lua"
    toks = list(lex(src))
    local_names = declared_locals(toks)
    out, last = [], 0
    for k, (kind, text, start, end) in enumerate(toks):
        if kind == "str":
            inside_l = k >= 2 and toks[k - 1][1] == "(" and toks[k - 2][1] in ("L", "Translate")
            if inside_l:
                continue
            line_start = src.rfind("\n", 0, start) + 1
            line_end = src.find("\n", end)
            new = rename_string(text, src[line_start:line_end if line_end >= 0 else len(src)], is_test)
        elif kind == "id":
            prev = toks[k - 1][1] if k else ""
            prevprev = toks[k - 2][1] if k > 1 else ""
            following = toks[k + 1][1] if k + 1 < len(toks) else ""
            if prev in ("{", ",", ";") and following == "=":
                continue  # a table-constructor key, never a global
            if is_test and text == "QuestTogether" and prev == "." and prevprev == "registry":
                new = "QuestTogetherApart"  # the test's Data Broker registry, keyed by our object name
            else:
                new = rename_identifier(text, prev, prevprev, local_names)
        else:
            continue
        if new != text:
            out.append(src[last:start])
            out.append(new)
            last = end
    if out:
        out.append(src[last:])
        open(path, "w", encoding="utf-8").write("".join(out))
        return True
    return False


def rename_bindings(path):
    src = open(path, encoding="utf-8").read()
    new = re.sub(r"QUESTTOGETHER(?!APART)", "QUESTTOGETHERAPART", src)
    new = re.sub(r"\bQuestTogether:", "QuestTogetherApart:", new)
    if new != src:
        open(path, "w", encoding="utf-8").write(new)
        return True
    return False


def git_mv(old, new):
    if os.path.exists(os.path.join(ROOT, old)) and not os.path.exists(os.path.join(ROOT, new)):
        subprocess.run(["git", "-C", ROOT, "mv", old, new], check=True)


TOC_FIELDS = {
    "Title": "QuestTogether Apart",
    "Version": VERSION,
    "Notes": "Unofficial fork of QuestTogether for a small group of friends: party-only by default, plus offline friend sync.",
    "Author": "Chev (QuestTogether), Psipherious (Apart fork)",
    "X-Website": "https://github.com/PsiGaming/QuestTogetherApart",
}


def rewrite_main_toc(path):
    lines = open(path, encoding="utf-8").read().split("\n")
    out = []
    for line in lines:
        m = re.match(r"^## ([^:]+):\s*(.*)$", line)
        if m and m.group(1) in TOC_FIELDS:
            line = "## %s: %s" % (m.group(1), TOC_FIELDS[m.group(1)])
        elif m and m.group(1).startswith("Notes-"):
            continue  # the translated upstream notes describe the original addon
        elif m and m.group(1) == "SavedVariables":
            line = "## SavedVariables: QuestTogetherApartDB, QuestTogetherApartVIP"
        out.append(line)
    while out and out[-1] == "":
        out.pop()
    if EARLY_FILE not in out:
        out.insert(out.index("Localization.lua") + 1, EARLY_FILE)
    for name in APART_FILES:
        if name not in out:
            out.append(name)
    out.append("")
    new = "\n".join(out)
    if new != open(path, encoding="utf-8").read():
        open(path, "w", encoding="utf-8").write(new)


def rewrite_tests_toc(path):
    src = open(path, encoding="utf-8").read()
    new = re.sub(r"^## RequiredDeps: QuestTogether\s*$", "## RequiredDeps: QuestTogetherApart", src, flags=re.M)
    new = re.sub(r"^## Version: .*$", "## Version: " + VERSION, new, flags=re.M)
    new = re.sub(r"^## Title: QuestTogether Tests\s*$", "## Title: QuestTogether Apart Tests", new, flags=re.M)
    if new != src:
        open(path, "w", encoding="utf-8").write(new)


def main():
    git_mv("QuestTogether.toc", "QuestTogetherApart.toc")
    git_mv("QuestTogether_Tests.toc", "QuestTogetherApart_Tests.toc")
    rewrite_main_toc(os.path.join(ROOT, "QuestTogetherApart.toc"))
    rewrite_tests_toc(os.path.join(ROOT, "QuestTogetherApart_Tests.toc"))
    rename_bindings(os.path.join(ROOT, "Bindings.xml"))
    changed = 0
    for dirpath, dirnames, filenames in os.walk(ROOT):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for name in filenames:
            if name.endswith(".lua") and name not in SKIP_FILES and not name.startswith("Apart"):
                if rename_lua(os.path.join(dirpath, name)):
                    changed += 1
    print("rename.py: %d Lua files changed, version %s" % (changed, VERSION))


if __name__ == "__main__":
    main()
