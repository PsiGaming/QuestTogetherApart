#!/usr/bin/env python3
"""QuestTogetherApart: builds the QuestTogetherApart_Quests companion's data (Quests.lua): quest facts for WoW:
Forever, merged from two databases: chains (prerequisites, lead-ins, either-or quests), class/faction/race
restrictions, quests that are the same step for different classes or factions, copies, levels, profession
quests, where each quest starts (giver, coordinates), names of quests and of what they start from or ask for,
and named chains with stages. QuestTogetherApart reads it instead of QuestieDB (which is only a fallback there,
for quests missing here).

Sources (facts only are taken; neither database's code ships):
  AllTheThings' Forever database (MIT, github.com/ATTWoWAddon/AllTheThings, .contrib/.db/forever): run with a
    catch-all stand-in for ATT's helpers; kept: quests (q(<id>, {...})) with their prerequisites (sourceQuest(s),
    "any one of" with sourceQuestNumRequired), either-or quests (altQuests), lead-ins (isBreadcrumb), class and
    faction (also inherited from enclosing groups and cl(CLASS, ...)), and the quests that unlock each instance.
  QuestieDB's Forever build (a release's QuestieDB folder): its own reader, run offline through its public API.
  The game client's quest list (wago.tools, QuestV2 for product wowf, CSV), optional: quests not in it don't exist
    on Forever and are dropped.
  Evidence, optional: QuestTogetherApart saved files (characters' class and turned-in quests). A claim that a
    character's turned-in quests contradict (B needs A, but B was turned in without A; a quest for one class turned
    in by another) is dropped, except where several quests of one name are turned in (versions get marked together). Only
    counts go into the output, never names.

Merging: both agree -> kept; only one has it -> used; they disagree -> contradicted claims dropped, then the source
with the lower measured error rate wins. Either-or and lead-in flags: either source. Labels: tools/chain-labels.lua
(hand-written) plus automatic names for instance attunements.

  git clone --depth 1 --filter=blob:none --sparse https://github.com/ATTWoWAddon/AllTheThings.git att
  git -C att sparse-checkout set .contrib/.db/forever
  curl -o QuestV2.csv 'https://wago.tools/db2/QuestV2/csv?product=wowf'
  uv run --with lupa --with cbor2 python tools/build-quests.py --att att --questiedb <QuestieDB folder> \
    [--client QuestV2.csv] [--evidence <saved file> ...]              (from the repo root)

Writes QuestTogetherApart_Quests/Quests.lua (generated: never edit it by hand) and prints a summary.
"""
import argparse
import base64
import csv
import os
import re
import subprocess
import zlib

from lupa.luajit21 import LuaRuntime

OUT = os.path.join("QuestTogetherApart_Quests", "Quests.lua")
LABELS = os.path.join("tools", "chain-labels.lua")
SKIP = (".nyi", ".hqt")
CLASS_BITS = {"WARRIOR": 1, "PALADIN": 2, "HUNTER": 4, "ROGUE": 8, "PRIEST": 16, "SHAMAN": 64, "MAGE": 128,
              "WARLOCK": 256, "DRUID": 1024}
ALLIANCE_RACES = {"HUMAN", "DWARF", "NIGHTELF", "NIGHT_ELF", "GNOME"}
HORDE_RACES = {"ORC", "UNDEAD", "SCOURGE", "TAUREN", "TROLL"}
ALLIANCE_MASK, HORDE_MASK = 1 + 4 + 8 + 64, 2 + 16 + 32 + 128

# --------------------------------------------------------------------------------------------------------------
# AllTheThings
# --------------------------------------------------------------------------------------------------------------

ATT_LUA = r"""
local QID, CLS = {}, {}
local quests, calls, instances = {}, {}, {}
local magic = {}
local function Magic(name) return setmetatable({ [magic] = name }, magic) end
local function Plain(v) return type(v) == "table" and getmetatable(v) ~= magic end
magic.__index = function(t, k) return Magic(rawget(t, magic) .. "." .. tostring(k)) end
-- A helper call: its last table argument is the node; without one, another stand-in.
magic.__call = function(_, ...)
  local node
  for i = select("#", ...), 1, -1 do
    local v = select(i, ...)
    if Plain(v) then node = v; break end
  end
  if node then calls[#calls + 1] = node; return node end
  return Magic("call")
end
for _, op in ipairs({ "__add", "__sub", "__mul", "__div", "__mod", "__pow", "__unm", "__concat" }) do
  magic[op] = function() return Magic("value") end
end
magic.__lt = function() return false end
magic.__le = function() return false end

function NAME(v)
  if type(v) == "string" then return v end
  if type(v) == "table" and getmetatable(v) == magic then return rawget(v, magic) end
  return nil
end
local SAFE = { ipairs = ipairs, pairs = pairs, next = next, type = type, tostring = tostring, tonumber = tonumber,
  select = select, unpack = unpack, table = table, string = string, math = math, pcall = pcall, error = error,
  assert = assert, setmetatable = setmetatable, getmetatable = getmetatable, rawget = rawget, rawset = rawset,
  print = function() end }
-- An unknown global becomes a stand-in that's kept, so what the files write into it stays (maps.lua fills ATT's shared
-- MAP table: MAP[name] = uiMapID).
local env = setmetatable({}, { __index = function(t, k)
  if SAFE[k] ~= nil then return SAFE[k] end
  local v = Magic(k)
  rawset(t, k, v)
  return v
end })
env.q = function(id, t)
  local node = Plain(t) and t or {}
  if type(id) == "number" then node[QID] = id; quests[#quests + 1] = node end
  calls[#calls + 1] = node
  return node
end
env.cl = function(class, t)
  local node = Plain(t) and t or {}
  node[CLS] = { class }
  calls[#calls + 1] = node
  return node
end
-- root(ROOTS.HiddenQuestTriggers, {...}): flags the game sets beside a real quest, not quests anyone takes.
local HIDDEN = {}
env.root = function(name, t)
  local node = Plain(t) and t or {}
  if (NAME(name) or ""):find("HiddenQuestTriggers") then node[HIDDEN] = true end
  calls[#calls + 1] = node
  return node
end
env.instanceroot = function(id, t)
  local node = Plain(t) and t or {}
  instances[#instances + 1] = { id = id, node = node }
  calls[#calls + 1] = node
  return node
end

function RUN(source, name)
  local f, err = loadstring(source, name)
  if not f then return "parse: " .. tostring(err) end
  setfenv(f, env)
  local ok, err2 = pcall(f)
  if not ok then return "run: " .. tostring(err2) end
  return nil
end

-- Walk every tree from its root, passing classes and races down; each quest node gets what applies to it.
function WALK()
  local child = {}
  local function Mark(t, seen)
    for _, v in pairs(t) do
      if Plain(v) and not seen[v] then seen[v] = true; child[v] = true; Mark(v, seen) end
    end
  end
  for _, t in ipairs(calls) do Mark(t, {}) end
  local result = {}
  local function Visit(t, classes, races, hidden, seen)
    if seen[t] then return end
    seen[t] = true
    if t[CLS] then classes = t[CLS] end
    if Plain(t.classes) then classes = t.classes end
    if t.races ~= nil then races = t.races end
    if t[HIDDEN] then hidden = true end
    if t[QID] then result[#result + 1] = { id = t[QID], node = t, classes = classes, races = races, hidden = hidden } end
    for k, v in pairs(t) do
      if Plain(v) and k ~= "classes" and k ~= "races" and k ~= "timeline" and k ~= "coord" and k ~= "coords"
        and k ~= "cost" and k ~= "crs" then
        Visit(v, classes, races, hidden, seen)
      end
    end
  end
  local seen = {}
  for _, t in ipairs(calls) do if not child[t] then Visit(t, nil, nil, false, seen) end end
  -- Quests reached by no root (stray nodes): without inherited fields.
  for _, t in ipairs(quests) do
    if not seen[t] then result[#result + 1] = { id = t[QID], node = t } end
  end
  return result, instances
end
"""


def lua_ids(L, v):
    if isinstance(v, (int, float)):
        return [int(v)]
    if v is not None and L.eval("type")(v) == "table" and not L.globals().NAME(v):
        return [int(x) for x in v.values() if isinstance(x, (int, float))]
    return []


def lua_names(L, v):
    """Names of stand-ins in a list (classes = { DRUID }) or a single one (races = ALLIANCE_ONLY)."""
    if v is None:
        return []
    name = L.globals().NAME(v)
    if name:
        return [name]
    if L.eval("type")(v) == "table":
        return [n for n in (L.globals().NAME(x) for x in v.values()) if n]
    return []


def faction_of_races(names):
    up = {n.split(".")[-1].upper() for n in names}
    if not up:
        return None
    if up <= {"ALLIANCE_ONLY"} | ALLIANCE_RACES:
        return "A"
    if up <= {"HORDE_ONLY"} | HORDE_RACES:
        return "H"
    return None


def read_att(path):
    root = os.path.join(path, ".contrib", ".db", "forever")
    if not os.path.isdir(root):
        raise SystemExit(f"not an AllTheThings checkout with the Forever data: {root}")
    commit = subprocess.run(["git", "-C", path, "log", "-1", "--format=%h %cs"], capture_output=True,
                            text=True).stdout.strip() or "unknown"
    L = LuaRuntime(unpack_returned_tuples=True)
    L.execute(ATT_LUA)
    files, failed, names, instance_names, npc_names = [], [], {}, {}, {}
    for folder, dirs, fnames in os.walk(root):
        dirs[:] = sorted(d for d in dirs if d not in SKIP)
        if folder == root:
            dirs.sort(key=lambda d: (d != ".config", d))
        files += [os.path.join(folder, n) for n in sorted(fnames) if n.endswith(".lua")]
    for p in files:
        with open(p, encoding="utf-8", errors="replace") as fh:
            src = fh.read()
        for m in re.finditer(r"^[ \t]*[^-\n]*?\bq\((\d+)[,)].*?--[ \t]*(.+?)[ \t]*$", src, re.M):
            names.setdefault(int(m.group(1)), m.group(2))
        for m in re.finditer(r"\bqg\s*=\s*(\d+),?[ \t]*--[ \t]*(.+?)[ \t]*$", src, re.M):
            npc_names.setdefault(int(m.group(1)), re.sub(r"\s*<.*>$", "", m.group(2)))
        for m in re.finditer(r"instanceroot\((\d+),.*?--[ \t]*(.+?)[ \t]*$", src, re.M):
            instance_names[int(m.group(1))] = m.group(2)
        err = L.globals().RUN(src, os.path.relpath(p, root))
        if err:
            failed.append(f"{os.path.relpath(p, root)}: {err}")
    result, instances = L.globals().WALK()
    quests = {}
    for r in result.values():
        q, node = int(r.id), r.node
        e = quests.setdefault(q, {"pre": set(), "any": False, "alt": set(), "crumb": False, "classes": None,
                                  "faction": None, "seen": 0, "removed": 0, "hidden": 0, "name": names.get(q)})
        e["seen"] += 1
        if r.hidden:
            e["hidden"] += 1
        timeline = lua_names(L, node.timeline)
        if (timeline and "REMOVED" in timeline[-1].upper()) or (node.u is not None and "REMOVED" in (
                L.globals().NAME(node.u) or "").upper()):
            e["removed"] += 1
        e["pre"] |= set(lua_ids(L, node.sourceQuest)) | set(lua_ids(L, node.sourceQuests))
        if node.sourceQuestNumRequired is not None:
            e["any"] = True
        e["alt"] |= set(lua_ids(L, node.altQuests))
        if node.isBreadcrumb is True:
            e["crumb"] = True
        classes = {n.split(".")[-1].upper() for n in lua_names(L, r.classes)} & set(CLASS_BITS)
        if classes:
            e["classes"] = (e["classes"] or set()) | classes
        faction = faction_of_races(lua_names(L, r.races))
        if faction:
            e["faction"] = faction
        # Quest giver and where: qg / qgs and coord { x, y, uiMapID } (ATT's MAP constants resolve to IDs).
        givers = lua_ids(L, node.qg) + lua_ids(L, node.qgs)
        if givers and not e.get("giver"):
            e["giver"] = givers[0]
        coord = node.coord
        if coord is None and node.coords is not None and L.eval("type")(node.coords) == "table":
            coord = node.coords[1]
        if coord is not None and L.eval("type")(coord) == "table" and not L.globals().NAME(coord) and not e.get("coord"):
            x, y, m = coord[1], coord[2], coord[3]
            if all(isinstance(v, (int, float)) for v in (x, y, m)):
                e["coord"] = (round(float(x), 1), round(float(y), 1), int(m))
        lvl = node.lvl
        if isinstance(lvl, (int, float)) and lvl > 0:
            e["lvl"] = int(lvl)
        elif lvl is not None and L.eval("type")(lvl) == "table" and isinstance(lvl[1], (int, float)):
            e["lvl"] = int(lvl[1])
        if node.requireSkill is not None:
            e["skill"] = True
    for e in quests.values():
        e["removed"] = e["removed"] > 0 and e["removed"] == e["seen"]
        e["hidden"] = e["hidden"] > 0 and e["hidden"] == e["seen"]
    attune = []
    for inst in instances.values():
        ends = lua_ids(L, inst.node.sourceQuests)
        # attunement = { { "q", <quest> } } names the attunement quest itself.
        att_field = inst.node.attunement
        if att_field is not None and L.eval("type")(att_field) == "table":
            for entry in att_field.values():
                if L.eval("type")(entry) == "table" and entry[1] == "q" and isinstance(entry[2], (int, float)):
                    ends.append(int(entry[2]))
        if ends:
            attune.append({"instance": instance_names.get(int(inst.id), f"Instance {int(inst.id)}"), "ends": ends})
    return {"commit": commit, "files": len(files), "failed": failed, "quests": quests, "attune": attune,
            "npc_names": npc_names}


# --------------------------------------------------------------------------------------------------------------
# QuestieDB
# --------------------------------------------------------------------------------------------------------------

QDB_STUBS = rb"""
C_EncodingUtil = { DecodeBase64 = function(s) return PY_B64(s) end,
  DecompressString = function(s, m) return PY_DECOMP(s, m) end,
  DeserializeCBOR = function(s) return PY_CBOR(s) end }
C_AddOns = { GetAddOnMetadata = function(_, key) return META[key] end, IsAddOnLoaded = function() return false end }
GetAddOnMetadata = C_AddOns.GetAddOnMetadata
function GetBuildInfo() return "1.60.1", "71542", "Dec 1 2026", 16001 end
WOW_PROJECT_ID = 18
function UnitFactionGroup() return "Alliance" end
function UnitRace() return "Human", "Human", 1 end
function UnitClass() return "Priest", "PRIEST", 5 end
function UnitClassBase() return "PRIEST", 5 end
function UnitName() return "Builder" end
function UnitLevel() return 60 end
function IsInGroup() return false end
function GetRealmName() return "Realm" end
function GetLocale() return "enUS" end
function GetTime() return 0 end
function GetServerTime() return 0 end
function time() return 0 end
function date() return "" end
function debugprofilestop() return 0 end
function CreateFrame() return setmetatable({}, { __index = function() return function() end end }) end
C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end }
print = function() end
"""

QDB_FIELDS = ["name", "requiredClasses", "requiredRaces", "preQuestGroup", "preQuestSingle", "nextQuestInChain",
              "exclusiveTo", "breadcrumbForQuestId", "questLevel", "requiredLevel", "requiredSkill", "zoneOrSort",
              "objectives", "startedBy", "questFlags", "finishedBy", "triggerEnd", "objectivesText"]
# Quests one player starts for the whole party (escorts, staged fights): the others nearby are asked to join, if they
# can take it. QuestieDB's quest flag, plus Forever's own escorts, which have no flags there (their text says
# "Escort ...").
PARTY_ACCEPT = 2
MORE_TOGETHER = {87491, 91696, 93125, 93585, 94556, 94969, 95056, 96811, 97331}
# Which of those are escorts (or protecting someone) or staged fights: by their text. The flag is also on quests to
# listen to someone, to explore or to wait for something to be made, and on battlegrounds: those can all be shared with the
# party (flag SHARABLE), escorts and staged fights can't. MORE_ESCORTS: ones whose text says it in other words (Tooga's Quest: "Show Tooga the way back";
# Questioning Reethe: "Go with Ogron").
SHARABLE = 8
ESCORT_TEXT = re.compile(r"\b(escort(ed|ing)?|protect|defend|help|safe|safely|escape)\b", re.I)
FIGHT_TEXT = re.compile(r"\b(defeat|slay|kill|subdue|beat|face)\b", re.I)
MORE_ESCORTS = {1273, 1560}
# Forever's quest categories (zoneOrSort as a negative number; wago.tools QuestSort, wowf 1.60.1): professions
# (Camping, Forever's own, counted with them).
PROFESSION_SORT = {24, 101, 121, 181, 182, 201, 264, 304, 324, 666}


def read_questiedb(path):
    import cbor2
    tocs = [n for n in os.listdir(path) if re.match(r"QuestieDB_Forever\.toc$", n)]
    if not tocs:
        raise SystemExit(f"no QuestieDB_Forever.toc in {path} (unpack a release's QuestieDB-<v>-Forever.zip)")
    meta, files, ids = {}, [], set()
    for line in open(os.path.join(path, tocs[0]), encoding="utf-8", errors="replace"):
        line = line.rstrip("\n")
        m = re.match(r"^## ([^:]+):\s?(.*)$", line)
        if m:
            meta[m.group(1).encode()] = m.group(2).encode()
            qm = re.match(r"X-Quest-(\d+)-", m.group(1))
            if qm:
                ids.add(int(qm.group(1)))
        elif line and not line.startswith("#"):
            files.append(line.replace("\\", "/"))
    version = meta.get(b"Version", b"?").decode()
    L = LuaRuntime(unpack_returned_tuples=True, encoding=None)

    def to_lua(v):
        if isinstance(v, cbor2.CBORTag):
            return to_lua(v.value)
        if isinstance(v, list):
            t = L.table()
            for i, x in enumerate(v, 1):
                t[i] = to_lua(x)
            return t
        if isinstance(v, dict):
            t = L.table()
            for k, x in v.items():
                t[k.encode() if isinstance(k, str) else k] = to_lua(x)
            return t
        return v.encode() if isinstance(v, str) else v

    def decompress(s, _method=None):
        for wbits in (15, -15, 31):
            try:
                return zlib.decompress(s, wbits)
            except zlib.error:
                pass
        raise ValueError("decompress failed")

    g = L.globals()
    g.META, g.PY_B64, g.PY_DECOMP = L.table_from(meta), base64.b64decode, decompress
    g.PY_CBOR = lambda s: to_lua(cbor2.loads(s))
    L.execute(QDB_STUBS)
    loader = L.eval(b"function(src, name, ns) local f, e = loadstring(src, name); if not f then error(e) end;"
                    b" return f('QuestieDB', ns) end")
    ns = L.table()
    for f in files:
        with open(os.path.join(path, f), "rb") as fh:
            loader(fh.read(), f.encode(), ns)
    db = L.eval(b"GetLibQuestieDB(6, 'QuestTogetherApart build')")
    getall = L.eval(b"function(db, q, fields) local ok, r = pcall(db.Quest.GetAll, q, fields) if ok then return r end end")
    fields = L.table_from([f.encode() for f in QDB_FIELDS])

    def ids_of(v):
        if v is None or isinstance(v, (int, float)):
            return [int(v)] if v else []
        return [int(x) for x in v.values() if isinstance(x, (int, float)) and x]

    def is_table(v):
        return v is not None and not isinstance(v, (int, float, bytes, str, bool))

    def objective_ids(obj):
        """Creatures, objects and items a quest's objectives name (QuestieDB: {creatures, objects, items, rep,
        killCredit}; each entry starts with the ID)."""
        out = {"n": set(), "o": set(), "i": set()}
        if not is_table(obj):
            return out
        for slot, kind in ((1, "n"), (2, "o"), (3, "i")):
            entries = obj[slot]
            if is_table(entries):
                for e in entries.values():
                    if is_table(e) and isinstance(e[1], (int, float)) and e[1] > 0:
                        out[kind].add(int(e[1]))
        credit = obj[5]
        if is_table(credit):
            for e in credit.values():
                if is_table(e):
                    out["n"].update(ids_of(e[1]) if is_table(e[1]) else [])
                    if isinstance(e[2], (int, float)) and e[2] > 0:
                        out["n"].add(int(e[2]))
        return out

    def objectives_key(obj):
        """A comparable text of the objectives, to tell copies of a quest from parts of a chain with its name."""
        if not is_table(obj):
            return str(obj)
        keys = sorted(obj.keys(), key=str)
        return "{" + ",".join(f"{k}={objectives_key(obj[k])}" for k in keys) + "}"

    spawns = L.eval(b"function(db, kind, id) local ok, s = pcall(db[kind].spawns, id)"
                    b" if ok and type(s) == 'table' then return s end end")

    def spawn_of(kind, entity, zone):
        """Where a creature or object stands: (x, y, area ID), in the quest's own zone when it's there too. x and y
        None inside instances (QuestieDB: -1)."""
        table = spawns(db, {"n": b"Npc", "o": b"Object"}[kind], entity) if kind != "i" else None
        areas = sorted(int(a) for a in table.keys()) if table is not None else []
        areas = [a for a in areas if is_table(table[a]) and is_table(table[a][1])]
        if not areas:
            return None
        area = zone if zone in areas else areas[0]
        x, y = table[area][1][1], table[area][1][2]
        return (round(x, 2), round(y, 2), area) if x > 0 and y > 0 else (None, None, area)

    quests = {}
    for q in sorted(ids):
        r = getall(db, q, fields)
        if r is None:
            continue
        name, classes, races = r[1], r[2] or 0, r[3] or 0
        sort = int(r[12] or 0)
        starters = r[14]
        start = {"n": [], "o": [], "i": []}
        if is_table(starters):
            start = {"n": ids_of(starters[1]), "o": ids_of(starters[2]), "i": ids_of(starters[3])}
        texts = [r[17][1]] if is_table(r[17]) else []
        texts += list(r[18].values()) if is_table(r[18]) else []
        text = " ".join(t.decode("utf-8", "replace") for t in texts if isinstance(t, bytes))
        extra = {"level": int(r[9] or 0), "req": int(r[10] or 0),
                 "escort": q in MORE_ESCORTS or (not int(r[15] or 0) & SHARABLE and bool(ESCORT_TEXT.search(text))),
                 "fight": not int(r[15] or 0) & SHARABLE and bool(FIGHT_TEXT.search(text)),
                 "prof": is_table(r[11]) or (sort < 0 and -sort in PROFESSION_SORT),
                 "zone": sort if sort > 0 else None, "races": int(races or 0), "start": start,
                 "objectives": objective_ids(r[13]), "objkey": objectives_key(r[13]),
                 "together": bool(int(r[15] or 0) & PARTY_ACCEPT),
                 "crumbFor": int(r[8]) if isinstance(r[8], (int, float)) and r[8] > 0 else None}
        first = next(((k, start[k][0]) for k in ("n", "o", "i") if start[k]), None)
        extra["spawn"] = spawn_of(*first, extra["zone"]) if first else None
        # Where it's turned in: (kind, ID, x, y, area ID).
        enders = r[16]
        last = next(((k, ids_of(enders[slot])[0]) for slot, k in ((1, "n"), (2, "o")) if ids_of(enders[slot])),
                    None) if is_table(enders) else None
        extra["finish"] = (*last, *(spawn_of(*last, extra["zone"]) or (None, None, None))) if last else None
        cls = {c for c, bit in CLASS_BITS.items() if int(classes) & bit} if classes else None
        races = int(races)
        faction = None
        if races and races & ALLIANCE_MASK and not races & HORDE_MASK:
            faction = "A"
        elif races and races & HORDE_MASK and not races & ALLIANCE_MASK:
            faction = "H"
        # "Any one of" a single quest is that quest (QuestieDB stores most single prerequisites so).
        single, group = set(ids_of(r[5])), set(ids_of(r[4]))
        if len(single) == 1:
            group, single = group | single, set()
        quests[q] = {"name": name.decode("utf-8", "replace") if isinstance(name, bytes) else name,
                     "pre": group, "single": single, "next": ids_of(r[6]),
                     "alt": set(ids_of(r[7])), "crumb": bool(r[8]), "classes": cls or None, "faction": faction,
                     **extra}
    # nextQuestInChain as a prerequisite of that next quest, where it has none of its own.
    for q, e in list(quests.items()):
        for n in e["next"]:
            target = quests.get(n)
            if target is not None and not target["pre"] and not target["single"]:
                target["pre"].add(q)
    # Names of the creatures, objects and items quests start from or ask for.
    wanted = {"n": set(), "o": set(), "i": set()}
    for e in quests.values():
        for kind in wanted:
            wanted[kind].update(e["start"][kind])
            if e["finish"] and e["finish"][0] == kind:
                wanted[kind].add(e["finish"][1])
            wanted[kind].update(e["objectives"][kind])
    lookup = L.eval(b"function(db, kind, id) local t = db[kind] local f = t and t.name if not f then return nil end"
                    b" local ok, v = pcall(f, id) if ok then return v end end")
    names = {}
    for kind, entity in (("n", b"Npc"), ("o", b"Object"), ("i", b"Item")):
        names[kind] = {}
        for i in sorted(wanted[kind]):
            v = lookup(db, entity, i)
            if isinstance(v, bytes) and v:
                names[kind][i] = v.decode("utf-8", "replace")
    return {"version": version, "quests": quests, "names": names}


# --------------------------------------------------------------------------------------------------------------
# Evidence (saved files) and the game's quest list
# --------------------------------------------------------------------------------------------------------------

def decode_ids(text):
    out, prev = set(), 0
    for part in (text or "").split("."):
        if part:
            prev += int(part, 36)
            out.add(prev)
    return out


def read_evidence(paths):
    """Characters (class, turned-in quests) from QuestTogetherApart saved files; the newest copy of each."""
    chars = {}
    for p in paths:
        L = LuaRuntime(unpack_returned_tuples=True)
        with open(p, encoding="utf-8", errors="replace") as fh:
            L.execute(fh.read())
        db = L.globals().QuestTogetherApartDB
        if db is None:
            continue
        snaps = []
        for name, s in (db.mine or {}).items():
            snaps.append((name, s))
        for person in (db.people or {}).values():
            for name, s in (person.characters or {}).items():
                snaps.append((name, s))
        for name, s in snaps:
            if s is None or not s.completed or not s["class"]:
                continue
            at = s.syncedAt or 0
            if name not in chars or at > chars[name]["at"]:
                chars[name] = {"at": at, "class": str(s["class"]).upper(), "done": decode_ids(s.completed)}
    return list(chars.values())


def read_client(path):
    with open(path, newline="", encoding="utf-8") as fh:
        return {int(row["ID"]) for row in csv.DictReader(fh) if row.get("ID", "").isdigit()}


# --------------------------------------------------------------------------------------------------------------
# Merging
# --------------------------------------------------------------------------------------------------------------

def infer_factions(chars, agreed_faction):
    for c in chars:
        votes = {"A": 0, "H": 0}
        for q in c["done"]:
            f = agreed_faction.get(q)
            if f:
                votes[f] += 1
        c["faction"] = "A" if votes["A"] > 3 * votes["H"] and votes["A"] >= 5 else (
            "H" if votes["H"] > 3 * votes["A"] and votes["H"] >= 5 else None)


def mark_certain(chars, names):
    """c["certain"]: the turned-in quests that prove the character took that very quest. Turning in one class's or
    faction's version can mark the others as turned in too, so of several with the same name none does."""
    for c in chars:
        count = {}
        for q in c["done"]:
            count[names.get(q)] = count.get(names.get(q), 0) + 1
        c["certain"] = {q for q in c["done"] if names.get(q) and count[names[q]] == 1}


def contradicted_pre(chars, q, p):
    """Someone turned in q without p."""
    return any(q in c["certain"] and p not in c["done"] for c in chars)


def contradicted_any(chars, q, ps):
    return any(q in c["certain"] and not (c["done"] & ps) for c in chars)


def contradicted_class(chars, q, classes):
    return any(q in c["certain"] and c["class"] not in classes for c in chars)


def contradicted_faction(chars, q, faction):
    return any(q in c["certain"] and c.get("faction") and c["faction"] != faction for c in chars)


def error_rates(att, qdb, chars):
    stats = {"att": [0, 0], "qdb": [0, 0]}
    for key, src in (("att", att), ("qdb", qdb)):
        for q, e in src.items():
            done_by = [c for c in chars if q in c["certain"]]
            if not done_by:
                continue
            anyof = e["pre"] if key == "att" and e["any"] else e.get("single", set())
            for p in (e["pre"] if not (key == "att" and e["any"]) else set()):
                stats[key][0] += 1
                stats[key][1] += contradicted_pre(chars, q, p)
            if len(anyof) > 1:
                stats[key][0] += 1
                stats[key][1] += contradicted_any(chars, q, anyof)
            if e["classes"]:
                stats[key][0] += 1
                stats[key][1] += contradicted_class(chars, q, e["classes"])
    return {k: (v[1] / v[0] if v[0] else 0.0, v[0], v[1]) for k, v in stats.items()}


def merge(att, qdb, chars, client):
    exists = (lambda q: q in client) if client else (lambda q: True)
    agreed_faction = {q: e["faction"] for q, e in att.items() if e["faction"] and qdb.get(q, {}).get("faction")
                      == e["faction"]}
    infer_factions(chars, agreed_faction)
    mark_certain(chars, {**{q: e["name"] for q, e in att.items() if e["name"]},
                         **{q: e["name"] for q, e in qdb.items() if e["name"]}})
    rates = error_rates(att, qdb, chars)
    better = "att" if rates["att"][0] <= rates["qdb"][0] else "qdb"
    out = {"pre": {}, "any": {}, "alt": {}, "crumb": set(), "classes": {}, "faction": {}, "names": {},
           "crumbFor": {}, "level": {}, "req": {}, "prof": set(), "races": {}, "start": {}, "finish": {},
           "objkey": {}, "together": set(), "escort": set(), "fight": set(),
           "entities": {"n": set(), "o": set(), "i": set()}}
    counts = {"agree": 0, "one": 0, "settled": 0, "rate": 0, "dropped": 0}
    # Removed from the game, or a hidden flag (not a quest anyone takes): left out.
    removed = {q for q, e in att.items() if e["removed"] or e["hidden"]}
    every = (set(att) | set(qdb)) - removed
    every = {q for q in every if exists(q)}
    for q in sorted(every):
        a, b = att.get(q), qdb.get(q)
        out["names"][q] = (b or {}).get("name") or (a or {}).get("name")

        def clean(ps):
            return {p for p in ps if p in every and p != q}

        # All-of prerequisites, and any-of groups.
        a_all = clean(a["pre"]) if a and not a["any"] else set()
        a_any = clean(a["pre"]) if a and a["any"] else set()
        b_all, b_any = (clean(b["pre"]), clean(b["single"])) if b else (set(), set())
        if a_all == b_all and a_any == b_any:
            pre, anyof = a_all, a_any
            counts["agree"] += bool(pre or anyof)
        elif not (a_all or a_any) or not (b_all or b_any):
            pre, anyof = a_all | b_all, a_any | b_any
            counts["one"] += 1
        else:
            fa = {p for p in a_all if not contradicted_pre(chars, q, p)}
            fb = {p for p in b_all if not contradicted_pre(chars, q, p)}
            ga = a_any if a_any and not contradicted_any(chars, q, a_any) else set()
            gb = b_any if b_any and not contradicted_any(chars, q, b_any) else set()
            counts["dropped"] += len(a_all - fa) + len(b_all - fb)
            if fa == fb and ga == gb:
                pre, anyof = fa, ga
                counts["settled"] += 1
            else:
                pre, anyof = (fa, ga) if better == "att" else (fb, gb)
                counts["rate"] += 1
        pre = {p for p in pre if not contradicted_pre(chars, q, p)}
        if pre:
            out["pre"][q] = pre
        if len(anyof) > 1:
            out["any"][q] = anyof
        elif len(anyof) == 1:
            out["pre"].setdefault(q, set()).update(anyof)
        # Class and faction.
        ca, cb = (a or {}).get("classes"), (b or {}).get("classes")
        classes = ca if ca == cb else (ca or cb) if not (ca and cb) else (ca if better == "att" else cb)
        if classes and not contradicted_class(chars, q, classes):
            out["classes"][q] = classes
        fa_, fb_ = (a or {}).get("faction"), (b or {}).get("faction")
        faction = fa_ if fa_ == fb_ else (fa_ or fb_) if not (fa_ and fb_) else (fa_ if better == "att" else fb_)
        if faction and not contradicted_faction(chars, q, faction):
            out["faction"][q] = faction
        # Either-or (minus same-step versions, below) and lead-ins: either source.
        out["alt"][q] = clean((a or {}).get("alt", set()) | (b or {}).get("alt", set()))
        if (a and a["crumb"]) or (b and b["crumb"]):
            out["crumb"].add(q)
            if b and b.get("crumbFor") in every:
                out["crumbFor"][q] = b["crumbFor"]
        # Levels: QuestieDB's quest level; the required level from QuestieDB, else ATT's.
        if b and b.get("level"):
            out["level"][q] = b["level"]
        req = (b or {}).get("req") or (a or {}).get("lvl")
        if req and req > 1:
            out["req"][q] = req
        if (a and a.get("skill")) or (b and b.get("prof")):
            out["prof"].add(q)
        # Race restrictions narrower than a whole faction (e.g. one race): QuestieDB's mask.
        races = (b or {}).get("races") or 0
        low = races & 0xFFFFFFFF
        if low and low not in (ALLIANCE_MASK, HORDE_MASK, ALLIANCE_MASK | HORDE_MASK) and \
                not contradicted_faction(chars, q, "A" if low & ALLIANCE_MASK else "H"):
            out["races"][q] = low
        if q in MORE_TOGETHER or (b and b["together"]):
            out["together"].add(q)
            if q in MORE_TOGETHER or b["escort"]:
                out["escort"].add(q)
            elif b["fight"]:
                out["escort"].add(q)
                out["fight"].add(q)
        # Where it starts: ATT's quest giver with coordinates, else QuestieDB's starter and where it stands.
        if a and a.get("giver") and a.get("coord"):
            x, y, m = a["coord"]
            out["start"][q] = ("n", a["giver"], m, x, y)
        elif b:
            s = b["start"]
            kind = "n" if s["n"] else "o" if s["o"] else "i" if s["i"] else None
            if kind:
                x, y, area = b["spawn"] or (None, None, b.get("zone"))
                out["start"][q] = (kind, s[kind][0], None, x, y, area)
            elif a and a.get("giver"):
                out["start"][q] = ("n", a["giver"], None, None, None, b.get("zone"))
        if b and b["finish"]:
            kind, entity, x, y, area = b["finish"]
            s = out["start"].get(q)
            # The quest giver themselves: their place as it is.
            out["finish"][q] = s if s and s[:2] == (kind, entity) else (kind, entity, None, x, y, area)
        if b:
            out["objkey"][q] = b["objkey"]
            for kind in ("n", "o", "i"):
                out["entities"][kind].update(b["objectives"][kind])
    for s in (*out["start"].values(), *out["finish"].values()):
        out["entities"][s[0]].add(s[1])
    return out, rates, better, counts


def same_steps(merged):
    """Groups of quests that are one step for different classes/factions: same name, each restricted, no two with
    the same class and faction."""
    by_name = {}
    for q, name in merged["names"].items():
        if not name:
            continue
        base = re.sub(r"\s*\[(A|H)\]\s*$|\s*\((Alliance|Horde)\)\s*$", "", name).strip()
        if q in merged["classes"] or q in merged["faction"]:
            by_name.setdefault(base, []).append(q)
    groups = []
    for qs in by_name.values():
        if len(qs) < 2:
            continue
        keys = [(tuple(sorted(merged["classes"].get(q, ()))), merged["faction"].get(q)) for q in qs]
        if len(set(keys)) == len(keys):
            groups.append(sorted(qs))
    return groups


# --------------------------------------------------------------------------------------------------------------
# Labels
# --------------------------------------------------------------------------------------------------------------

def ancestors(pre, anyof, end):
    """The chain leading to `end` (end included), prerequisites first."""
    order, seen = [], set()

    def visit(q):
        if q in seen:
            return
        seen.add(q)
        for p in sorted(pre.get(q, set()) | anyof.get(q, set())):
            visit(p)
        order.append(q)
    visit(end)
    return order


def read_labels():
    if not os.path.exists(LABELS):
        return []
    L = LuaRuntime(unpack_returned_tuples=True)
    with open(LABELS, encoding="utf-8") as fh:
        t = L.execute(fh.read())
    out = []
    for e in (t or {}).values():
        stages = [{"name": s.name, "last": int(s.last), "part": s.part} for s in (e.stages or {}).values()]
        out.append({"name": e.name, "last": int(e.last), "stages": stages})
    return out


def build_labels(merged, att_attune, hand):
    """Named chains by their last quest (and stages by theirs). QuestTogetherApart works out the quests for whoever
    looks (their class's and faction's versions), so one label serves every version of a chain."""
    pre, anyof, faction = merged["pre"], merged["any"], merged["faction"]
    labels, used = [], set()
    for h in hand:
        if h["last"] not in merged["names"]:
            print(f"  label {h['name']!r}: quest {h['last']} unknown, skipped")
            continue
        labels.append({"name": h["name"], "last": h["last"], "stages": h["stages"]})
        used.add(h["last"])
    for a in att_attune:
        for end in a["ends"]:
            if end in used or end not in merged["names"] or len(ancestors(pre, anyof, end)) < 2:
                continue
            side = {"A": " (Alliance)", "H": " (Horde)"}.get(faction.get(end), "")
            labels.append({"name": a["instance"] + " attunement" + side, "last": end, "stages": []})
            used.add(end)
    return labels


# --------------------------------------------------------------------------------------------------------------
# Output
# --------------------------------------------------------------------------------------------------------------

def lua_list(ids):
    return "{ " + ", ".join(str(i) for i in sorted(ids)) + " }"


def encode_ids(ids):
    """Ascending quest IDs, each the base-36 difference from the one before, joined by "." (QuestTogetherApart's
    U.EncodeIDs format)."""
    digits = "0123456789abcdefghijklmnopqrstuvwxyz"

    def b36(n):
        s = ""
        while True:
            n, r = divmod(n, 36)
            s = digits[r] + s
            if n == 0:
                return s
    out, prev = [], 0
    for q in sorted(ids):
        out.append(b36(q - prev))
        prev = q
    return ".".join(out)


def lua_str(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "") + '"'


def copies(merged):
    """Groups of quests that are copies of one another: the same name and the same objectives (QuestieDB's)."""
    by = {}
    for q, key in merged["objkey"].items():
        name = merged["names"].get(q)
        if name and key and key != "None":
            by.setdefault((name, key), []).append(q)
    return [sorted(qs) for qs in by.values() if len(qs) > 1]


def write(merged, groups, labels, att_info, qdb_info, rates, entity_names):
    same = {q for g in groups for q in g}
    lines = [
        # Public game data can contain words that are also private terms of a repo's scanner: this marker asks
        # opsec scanners to check only this file's comments (nothing private goes into the data).
        "-- opsec-scan: comments only (generated from public game data)",
        "-- QuestTogetherApart Quests: quest facts for WoW: Forever (read by QuestTogetherApart's Quests.lua).",
        "-- GENERATED by tools/build-quests.py; never edit by hand. Facts from AllTheThings' Forever database",
        f"-- (commit {att_info}; MIT, Copyright (c) 2026 AllTheThings WoW Addon, see LICENSE-ATT.txt) and QuestieDB's",
        f"-- Forever build ({qdb_info}), merged and checked against players' turned-in quests.",
        "--   known     every quest here, ascending (an ID list: base-36 differences joined by \".\", as",
        "--             QuestTogetherApart's U.EncodeIDs; so are the class, faction, prof and entity ID lists)",
        "--   Per quest, in the order of `known`:",
        "--     name    titles, joined by newlines (empty: none)",
        "--     level / req  quest level / required level, one character each (32 + level; a space: none)",
        "--     start   where it starts: an index into `places` in base 36, joined by \".\" (empty: not known)",
        "--     finish  where it's turned in, the same way",
        "--   places    \"kind,id,uiMapID,x,y,areaID\" joined by \";\" (kind \"n\" creature, \"o\" object, \"i\" item;",
        "--             empty fields: not known)",
        "--   npc / object / item  { ids = ID list, names = joined by newlines }: quest givers and objective targets",
        "--   pre[q]    quests q needs first (all of them)        any[q]  q needs any one of these",
        "--   alt[q]    quests that close q when done (either-or)  crumb[q]  a lead-in (crumbFor[q]: to that quest)",
        "--   class[CLASS]  the quests for that class   faction.A / faction.H  the quests for that faction",
        "--   races[q]  a race mask narrower than a faction        prof  profession quests",
        "--   together  quests one player starts for the whole party (an ID list); escort  the escorts and staged",
        "--             fights among them; fight  only the staged fights",
        "--   same      groups of quests that are one step for different classes or factions",
        "--   copies    groups of quests that are copies of one another (same name, same objectives)",
        "--   labels    named chains by their last quest; stages by their last quest (any class's or faction's",
        "--             version: QuestTogetherApart maps them to the version of whoever looks)",
        "",
        "QuestTogetherApartQuestsData = {",
        f'  source = {lua_str("AllTheThings " + att_info + ", QuestieDB " + qdb_info)},',
    ]
    known = sorted(merged["names"])
    lines.append(f'  known = "{encode_ids(known)}",')
    lines.append(f'  name = {lua_str(chr(10).join((merged["names"].get(q) or "").replace(chr(10), " ") for q in known))},')

    def levels(table):
        return "".join(chr(32 + v) if 0 < v < 95 else " " for v in (table.get(q, 0) for q in known))
    lines.append(f"  level = {lua_str(levels(merged['level']))},")
    lines.append(f"  req = {lua_str(levels(merged['req']))},")
    places, index = [], {}

    def refs(table):
        """An index into `places` per known quest, in base 36."""
        out = []
        for q in known:
            s = table.get(q)
            if not s:
                out.append("")
                continue
            text = ",".join("" if v is None else str(v) for v in (list(s) + [None] * 6)[:6])
            if text not in index:
                places.append(text)
                index[text] = len(places)
            n, b36 = index[text], ""
            while True:
                n, r = divmod(n, 36)
                b36 = "0123456789abcdefghijklmnopqrstuvwxyz"[r] + b36
                if n == 0:
                    break
            out.append(b36)
        return ".".join(out)
    lines.append(f'  start = "{refs(merged["start"])}",')
    lines.append(f'  finish = "{refs(merged["finish"])}",')
    lines.append(f"  places = {lua_str(';'.join(places))},")
    for kind, key in (("n", "npc"), ("o", "object"), ("i", "item")):
        ids = sorted(i for i in entity_names[kind] if i in merged["entities"][kind])
        names = chr(10).join(entity_names[kind][i].replace(chr(10), " ") for i in ids)
        lines.append(f'  {key} = {{ ids = "{encode_ids(ids)}", names = {lua_str(names)} }},')
    lines.append(f'  prof = "{encode_ids(merged["prof"])}",')
    lines.append(f'  together = "{encode_ids(merged["together"])}",')
    lines.append(f'  escort = "{encode_ids(merged["escort"])}",')
    lines.append(f'  fight = "{encode_ids(merged["fight"])}",')
    lines.append("  races = {")
    lines += [f"    [{q}] = {v}," for q, v in sorted(merged["races"].items())]
    lines += ["  },", "  crumbFor = {"]
    lines += [f"    [{q}] = {v}," for q, v in sorted(merged["crumbFor"].items())]
    lines += ["  },", "  pre = {"]
    lines += [f"    [{q}] = {lua_list(p)}," for q, p in sorted(merged["pre"].items())]
    lines += ["  },", "  any = {"]
    lines += [f"    [{q}] = {lua_list(p)}," for q, p in sorted(merged["any"].items())]
    lines += ["  },", "  alt = {"]
    for q, a in sorted(merged["alt"].items()):
        a = {x for x in a if not (q in same and x in same and any(q in g and x in g for g in groups))}
        if a:
            lines.append(f"    [{q}] = {lua_list(a)},")
    lines += ["  },", "  crumb = {"]
    lines += [f"    [{q}] = true," for q in sorted(merged["crumb"])]
    lines += ["  },", "  class = {"]
    for cls in sorted(CLASS_BITS):
        ids = [q for q, cs in merged["classes"].items() if cls in cs]
        if ids:
            lines.append(f'    {cls} = "{encode_ids(ids)}",')
    lines += ["  },", "  faction = {"]
    for f in ("A", "H"):
        lines.append(f'    {f} = "{encode_ids([q for q, x in merged["faction"].items() if x == f])}",')
    lines += ["  },", "  same = {"]
    lines += [f"    {lua_list(g)}," for g in groups]
    lines += ["  },", "  copies = {"]
    lines += [f"    {lua_list(g)}," for g in copies(merged)]
    lines += ["  },", "  labels = {"]
    for lb in labels:
        stages = ", ".join(f"{{ name = {lua_str(s['name'])}, last = {s['last']}"
                           + (f", part = {lua_str(s['part'])}" if s.get("part") else "") + " }" for s in lb["stages"])
        lines.append(f"    {{ name = {lua_str(lb['name'])}, last = {lb['last']}, stages = {{ {stages} }} }},")
    lines += ["  },", "}", ""]
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(lines))


def copy_att_licence(att_path):
    src = os.path.join(att_path, "LICENSE")
    with open(src, encoding="utf-8") as fh:
        text = fh.read()
    with open(os.path.join(os.path.dirname(OUT), "LICENSE-ATT.txt"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write("Quest facts in Quests.lua come in part from AllTheThings (github.com/ATTWoWAddon/AllTheThings),\n"
                 "under this licence:\n\n" + text)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--att", required=True, help="AllTheThings checkout (with .contrib/.db/forever)")
    ap.add_argument("--questiedb", required=True, help="QuestieDB folder from a release's Forever zip")
    ap.add_argument("--client", help="wago.tools QuestV2 CSV for product wowf")
    ap.add_argument("--evidence", nargs="*", default=[], help="QuestTogetherApart saved files")
    args = ap.parse_args()
    att = read_att(args.att)
    qdb = read_questiedb(args.questiedb)
    chars = read_evidence(args.evidence)
    client = read_client(args.client) if args.client else None
    merged, rates, better, counts = merge(att["quests"], qdb["quests"], chars, client)
    groups = same_steps(merged)
    labels = build_labels(merged, att["attune"], read_labels())
    entity_names = {"n": {**att["npc_names"], **qdb["names"]["n"]}, "o": qdb["names"]["o"], "i": qdb["names"]["i"]}
    write(merged, groups, labels, att["commit"], qdb["version"], rates, entity_names)
    copy_att_licence(args.att)

    print(f"AllTheThings {att['commit']}: {att['files']} files ({len(att['failed'])} failed), "
          f"{len(att['quests'])} quests")
    for f in att["failed"]:
        print("  failed:", f)
    print(f"QuestieDB {qdb['version']}: {len(qdb['quests'])} quests")
    if client:
        print(f"client quest list: {len(client)} quests; ATT quests not in it: "
              f"{len(set(att['quests']) - client)}, QuestieDB quests not in it: {len(set(qdb['quests']) - client)}")
    print(f"evidence: {len(chars)} characters, {sum(len(c['done']) for c in chars)} turned-in quests, factions "
          f"inferred for {sum(1 for c in chars if c.get('faction'))}")
    for k, (rate, tested, bad) in rates.items():
        print(f"  {k}: {tested} testable claims, {bad} contradicted ({rate:.1%})")
    print(f"merge: {counts['agree']} agreeing, {counts['one']} from one source, {counts['settled']} settled by "
          f"evidence, {counts['rate']} by error rate ({better} wins), {counts['dropped']} claims dropped")
    print(f"result: {len(merged['pre'])} quests with prerequisites, {len(merged['any'])} any-one-of, "
          f"{len(merged['classes'])} class quests, {len(merged['faction'])} faction quests, {len(groups)} same-step "
          f"groups, {len(labels)} labelled chains")
    gated = [q for q in merged["together"] if q in merged["pre"] or q in merged["any"]]
    placed = sum(1 for s in merged["start"].values() if s[3] is not None)
    print(f"  {len(merged['together'])} quests started for the party, {len(gated)} of them behind another quest, "
          f"{len(merged['escort'])} escorts; "
          f"{placed} of {len(merged['names'])} quests start at known coordinates, "
          f"{len(merged['finish'])} have a turn-in")
    print(f"wrote {OUT}: {os.path.getsize(OUT)} bytes")


if __name__ == "__main__":
    main()
