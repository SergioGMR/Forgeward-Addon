-- Forever Leveling AI - Client-side name resolution (Lua 5.1)
-- Sourced compendium records carry ids and numbers only: titles and names are read from the WoW client at
-- runtime (decision D1, no Blizzard text is distributed). Every lookup returns `name, isLoaded`; while the client
-- has not loaded a name the id label ("Quest #123") is returned, the load is requested once, and the UI is told
-- (one debounced signal, Names.OnUpdate) when a name arrives.
--
-- * Memory only: names are cached for the session and never written to SavedVariables.
-- * Every client API is optional (the target is a 1.60.1 Classic-era client whose API set is unverified): each
--   call is nil-guarded and pcall-wrapped, secret values are rejected, and a failure degrades to the id label.
-- * A record that carries its own text keeps it and the client is not asked: sourced records never carry text
--   (D1). Only a record without text is read from the client, and never a synthetic one (task 2.6c): the seed's
--   ids are invented or unverified, an invented id can collide with a real one, and the UI would then show a
--   real name next to made-up numbers. A synthetic record without text reads "Kind #id".
-- * "noRequest" lookups never ask the client to load a QUEST. Items are different: C_Item.GetItemInfo and
--   GetItemNameByID may themselves query the server for an item that is not cached, even without a load request.
local ADDON_NAME, ns = ...
ns = ns or {}

local Names = {}
ns.Names = Names

local type = type
local tonumber = tonumber
local tostring = tostring
local pcall = pcall
local pairs = pairs
local ipairs = ipairs
local math_floor = math.floor

local DEBOUNCE_SECONDS = 0.25 -- arrivals inside this window signal the UI once
local NPC_RETRY_SECONDS = 1.0 -- unit tooltips fill in without an event of their own
local NPC_MAX_RETRIES = 4 -- per creature: its tooltip is re-read this many times, then the id label stays
local NPC_SEEN_THROTTLE = 2.0 -- seconds: a creature the client shows is re-read at most this often
local MAX_ID = 2147483648 -- ids are below 2^31
local TAXI_CONTINENT_MAP_IDS = { 1414, 1415 }

local LABEL_PREFIX = {
  quest = "Quest #",
  item = "Item #",
  npc = "NPC #",
  map = "Map #",
  flight = "Flight node #",
  dungeon = "Dungeon #",
  spell = "Spell #",
  recipe = "Recipe #",
  crate = "Crate #",
  book = "Book #",
}

-- ForRecord: the field holding a record's own text and the field holding its client id, per kind.
local OWN_TEXT_FIELD = {
  quest = "title", item = "name", npc = "name", dungeon = "name",
  spell = "abilityName", recipe = "name", crate = "name", book = "title",
}
local ID_FIELD = {
  quest = "id", item = "id", npc = "npcId", dungeon = "id",
  spell = "spellId", recipe = "id", crate = "id", book = "id",
}
-- Kinds the client has no lookup for (here): their label is the record's own text, else "Kind #id".
local LABEL_ONLY = { dungeon = true, spell = true, recipe = true, crate = true, book = true }

local cache = { quest = {}, item = {}, map = {}, npc = {}, flight = {} }
local itemQuality = {}
local pending = { quest = {}, item = {}, npc = {} } -- requested, waiting for the client (npc: retries so far)
local failed = { quest = {}, item = {}, npc = {} } -- the client answered "no": not asked again this session
local listeners = {}

local function isSecret(v)
  local check = _G.issecretvalue
  if type(check) == "function" then
    local ok, res = pcall(check, v)
    if ok and res then
      return true
    end
  end
  local checkTbl = _G.issecrettable
  if type(checkTbl) == "function" and type(v) == "table" then
    local ok, res = pcall(checkTbl, v)
    if ok and res then
      return true
    end
  end
  return false
end

-- A usable client string: not secret, a non-empty string.
local function cleanName(v)
  if isSecret(v) or type(v) ~= "string" or v == "" then
    return nil
  end
  return v
end

-- pcall that gives up quietly: nil when `fn` is not a function or raised an error, else its first three results.
local function try(fn, ...)
  if type(fn) ~= "function" then
    return nil
  end
  local ok, a, b, c = pcall(fn, ...)
  if not ok then
    return nil
  end
  return a, b, c
end

local function toId(raw)
  if isSecret(raw) then
    return nil
  end
  local n = tonumber(raw)
  -- NaN fails n == n; infinity and anything from 2^31 up fail n < MAX_ID
  if n and n == n and n >= 1 and n < MAX_ID and n == math_floor(n) then
    return n
  end
  return nil
end

-- "Quest #123"; an id that is not a valid client id (nil, secret, NaN, negative, huge, text) gives "Quest #?".
function Names.Label(kind, id)
  local prefix = LABEL_PREFIX[kind] or "#"
  local n = toId(id)
  if n then
    return prefix .. tostring(n)
  end
  return prefix .. "?"
end

-- ---------------------------------------------------------------------------------------------------------
-- Update signal (debounced)

local notifyScheduled = false

local function flush()
  notifyScheduled = false
  for _, fn in ipairs({ unpack(listeners) }) do
    local ok, err = pcall(fn)
    if not ok and type(ns.ReportError) == "function" then
      ns.ReportError("Names", err)
    end
  end
end

local function notify()
  if notifyScheduled then
    return
  end
  notifyScheduled = true
  local timer = _G.C_Timer
  if type(timer) == "table" and type(timer.After) == "function" then
    local ok = pcall(timer.After, DEBOUNCE_SECONDS, flush)
    if ok then
      return
    end
  end
  flush()
end

-- fn() is called (once per debounce window) after one or more pending names arrived: refresh visible labels.
function Names.OnUpdate(fn)
  if type(fn) ~= "function" then
    return nil
  end
  for _, existing in ipairs(listeners) do
    if existing == fn then
      return fn
    end
  end
  listeners[#listeners + 1] = fn
  return fn
end

function Names.RemoveOnUpdate(fn)
  for i = #listeners, 1, -1 do
    if listeners[i] == fn then
      table.remove(listeners, i)
      return true
    end
  end
  return false
end

-- ---------------------------------------------------------------------------------------------------------
-- Client readers: each returns the name (and for items the quality) or nil

local function readQuestTitle(id)
  local api = _G.C_QuestLog
  if type(api) ~= "table" then
    return nil
  end
  return cleanName(try(api.GetTitleForQuestID, id))
end

local function readItem(id)
  local api = _G.C_Item
  local byId = type(api) == "table" and cleanName(try(api.GetItemNameByID, id)) or nil
  local getInfo = (type(api) == "table" and api.GetItemInfo) or _G.GetItemInfo
  local infoName, _, quality = try(getInfo, id)
  local name = byId or cleanName(infoName)
  if name and not isSecret(quality) and type(quality) == "number" then
    return name, quality
  end
  return name, nil
end

local function readMapName(id)
  local api = _G.C_Map
  if type(api) ~= "table" then
    return nil
  end
  local info = try(api.GetMapInfo, id)
  if isSecret(info) or type(info) ~= "table" then
    return nil
  end
  return cleanName(info.name)
end

-- First line of the unit tooltip of a creature hyperlink. The line text is either a plain field or, on clients
-- that keep the tooltip arguments unsurfaced, an entry of `args`.
local function lineText(line)
  if isSecret(line) or type(line) ~= "table" then
    return nil
  end
  local text = cleanName(line.leftText)
  if text then
    return text
  end
  if type(line.args) == "table" and not isSecret(line.args) then
    for _, arg in ipairs(line.args) do
      if type(arg) == "table" and not isSecret(arg) and arg.field == "leftText" then
        return cleanName(arg.stringVal)
      end
    end
  end
  return nil
end

-- What a tooltip shows while the creature is not known yet: the client's own strings (localized globals), and the
-- English literals for a client that does not define them.
local PLACEHOLDER_GLOBALS = { "UNKNOWNOBJECT", "UNKNOWN", "RETRIEVING_DATA", "RETRIEVING_ITEM_INFO" }
local PLACEHOLDER_LITERALS = { ["Unknown"] = true, ["Retrieving..."] = true }

local function isPlaceholder(text)
  if PLACEHOLDER_LITERALS[text] then
    return true
  end
  for _, key in ipairs(PLACEHOLDER_GLOBALS) do
    local v = _G[key]
    if type(v) == "string" and not isSecret(v) and v == text then
      return true
    end
  end
  return false
end

local function readNpcName(id)
  local api = _G.C_TooltipInfo
  if type(api) ~= "table" then
    return nil
  end
  local data = try(api.GetHyperlink, "unit:Creature-0-0-0-0-" .. tostring(id) .. "-0000000000")
  if isSecret(data) or type(data) ~= "table" or isSecret(data.lines) or type(data.lines) ~= "table" then
    return nil
  end
  local text = lineText(data.lines[1])
  if text and isPlaceholder(text) then
    return nil
  end
  return text
end

-- ---------------------------------------------------------------------------------------------------------
-- Pending requests and the events that answer them

local frame
local retryScheduled = false

local function settle(kind, id)
  pending[kind][id] = nil
end

-- A pending name that now reads: cache it and report that something changed.
local function tryResolve(kind, id)
  local name, quality
  if kind == "quest" then
    name = readQuestTitle(id)
  elseif kind == "item" then
    name, quality = readItem(id)
  elseif kind == "npc" then
    name = readNpcName(id)
  end
  if not name then
    return false
  end
  cache[kind][id] = name
  if kind == "item" and quality then
    itemQuality[id] = quality
  end
  settle(kind, id)
  return true
end

local EVENT_KIND = {
  QUEST_DATA_LOAD_RESULT = "quest",
  ITEM_DATA_LOAD_RESULT = "item",
  GET_ITEM_INFO_RECEIVED = "item",
}

-- Events that mean "the client is showing a unit now". A creature the client has not seen gives an empty tooltip;
-- once it is in sight the tooltip fills in, and no other event says so. The unit token is the first event argument
-- for the nameplate and fixed for the others. These events are unverified on the 1.60.1 client: each is registered
-- on its own (see ensureFrame).
local UNIT_EVENT_TOKEN = {
  NAME_PLATE_UNIT_ADDED = false,
  UPDATE_MOUSEOVER_UNIT = "mouseover",
  PLAYER_TARGET_CHANGED = "target",
}

local lastSeenRetry = {} -- npc id -> GetTime() of the last retry caused by a unit event

-- The npc id of a Creature or Vehicle GUID ("Creature-0-server-instance-zone-npcId-spawn"), or nil.
local function npcIdFromGuid(guid)
  if isSecret(guid) or type(guid) ~= "string" then
    return nil
  end
  local kind, rawId = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
  if kind ~= "Creature" and kind ~= "Vehicle" then
    return nil
  end
  return toId(rawId)
end

-- A creature somebody asked for (pending or failed) came into the client's sight: read its tooltip once more.
-- Ids nobody asked for are ignored, so the cache does not grow with every nameplate.
local function onUnitSeen(unit)
  if isSecret(unit) or type(unit) ~= "string" or unit == "" then
    return
  end
  local id = npcIdFromGuid(try(_G.UnitGUID, unit))
  if not id or not (failed.npc[id] or pending.npc[id]) then
    return
  end
  local now = try(_G.GetTime)
  if type(now) ~= "number" or isSecret(now) then
    return -- no clock, no throttle: skip rather than retry on every event
  end
  local last = lastSeenRetry[id]
  if last and now - last < NPC_SEEN_THROTTLE then
    return
  end
  lastSeenRetry[id] = now
  local wasFailed = failed.npc[id]
  failed.npc[id] = nil
  if tryResolve("npc", id) then
    notify()
  elseif wasFailed then
    failed.npc[id] = true
  end
end

local function onEvent(_, event, id, success)
  local token = UNIT_EVENT_TOKEN[event]
  if token ~= nil then
    onUnitSeen(token or id)
    return
  end
  local kind = EVENT_KIND[event]
  if not kind or isSecret(id) then
    return
  end
  local n = toId(id)
  if not n or not pending[kind][n] then
    return
  end
  if isSecret(success) or success == false then
    settle(kind, n)
    failed[kind][n] = true
    return
  end
  if tryResolve(kind, n) then
    notify()
  else
    -- the client says it loaded but still reads nothing: do not ask again
    settle(kind, n)
    failed[kind][n] = true
  end
end

local function ensureFrame()
  if frame ~= nil then
    return frame
  end
  frame = false
  if type(CreateFrame) ~= "function" then
    return false
  end
  local ok, f = pcall(CreateFrame, "Frame")
  if not ok or type(f) ~= "table" then
    return false
  end
  -- a client without one of these events raises on RegisterEvent: each is registered on its own
  for _, event in ipairs({
    "QUEST_DATA_LOAD_RESULT",
    "ITEM_DATA_LOAD_RESULT",
    "GET_ITEM_INFO_RECEIVED",
    "NAME_PLATE_UNIT_ADDED",
    "UPDATE_MOUSEOVER_UNIT",
    "PLAYER_TARGET_CHANGED",
  }) do
    pcall(f.RegisterEvent, f, event)
  end
  pcall(f.SetScript, f, "OnEvent", onEvent)
  frame = f
  return f
end

-- Unit tooltips have no load event: the pending creatures are re-read on a timer, and only on it (not on every
-- tooltip event, which fires constantly). Each creature has its own attempt count; one that reaches
-- NPC_MAX_RETRIES keeps the id label for the rest of the session.
local scheduleNpcRetry

local function runNpcRetry()
  retryScheduled = false
  local ids = {}
  for id in pairs(pending.npc) do
    ids[#ids + 1] = id
  end
  local arrived = false
  for _, id in ipairs(ids) do
    if tryResolve("npc", id) then
      arrived = true
    else
      local attempts = (pending.npc[id] or 0) + 1
      if attempts >= NPC_MAX_RETRIES then
        pending.npc[id] = nil
        failed.npc[id] = true
      else
        pending.npc[id] = attempts
      end
    end
  end
  if arrived then
    notify()
  end
  if next(pending.npc) ~= nil then
    scheduleNpcRetry()
  end
end

function scheduleNpcRetry()
  if retryScheduled then
    return
  end
  local timer = _G.C_Timer
  if type(timer) ~= "table" or type(timer.After) ~= "function" then
    return
  end
  retryScheduled = true
  if not pcall(timer.After, NPC_RETRY_SECONDS, runNpcRetry) then
    retryScheduled = false
  end
end

local function request(kind, id)
  if pending[kind][id] or failed[kind][id] then
    return
  end
  if kind == "quest" then
    local api = _G.C_QuestLog
    if type(api) ~= "table" or type(api.RequestLoadQuestByID) ~= "function" then
      return
    end
    ensureFrame()
    pending.quest[id] = true
    if not pcall(api.RequestLoadQuestByID, id) then
      pending.quest[id] = nil
      failed.quest[id] = true
    end
  elseif kind == "item" then
    local api = _G.C_Item
    if type(api) ~= "table" or type(api.RequestLoadItemDataByID) ~= "function" then
      return
    end
    ensureFrame()
    pending.item[id] = true
    if not pcall(api.RequestLoadItemDataByID, id) then
      pending.item[id] = nil
      failed.item[id] = true
    end
  elseif kind == "npc" then
    if type(_G.C_TooltipInfo) ~= "table" or type(_G.C_TooltipInfo.GetHyperlink) ~= "function" then
      return
    end
    -- the unit events (nameplate, mouseover, target) can fill this name in later, even after the timed retries
    ensureFrame()
    -- the caller has just read the tooltip once; without a timer there is no way to read it again, so a miss is final
    pending.npc[id] = 0
    scheduleNpcRetry()
    if not retryScheduled then
      pending.npc[id] = nil
      failed.npc[id] = true
    end
  end
end

-- ---------------------------------------------------------------------------------------------------------
-- Public lookups: name, isLoaded (opts.noRequest: look only, never ask the client to load anything)

local function lookup(kind, rawId, opts, read)
  local id = toId(rawId)
  if not id then
    return Names.Label(kind, rawId), false
  end
  local cached = cache[kind][id]
  if cached then
    return cached, true, kind == "item" and itemQuality[id] or nil
  end
  local name, quality = read(id)
  if name then
    cache[kind][id] = name
    if kind == "item" and quality then
      itemQuality[id] = quality
    end
    settle(kind, id)
    return name, true, kind == "item" and quality or nil
  end
  if not (type(opts) == "table" and opts.noRequest) then
    request(kind, id)
  end
  return Names.Label(kind, id), false
end

-- Uncached spell names are still resolved by ID, never by a sample label.
function Names.SpellInfo(id)
  local Safe = ns.Sanitize
  local function iconId(raw)
    local n = Safe.SafeNum(raw)
    if n and n > 0 then return n end
  end
  local function label(raw)
    local s = Safe.SafeStr(raw)
    if s and s ~= "" then return s end
  end
  local function read(fn, key)
    local ok, value = Safe.SafeCall(fn, key)
    if ok then return Safe.Public(value) end
  end
  if not id then return end
  local api = _G.C_Spell or {}
  local info = Safe.SafeTable(read(api.GetSpellInfo, id)) or {}
  local name = label(info.name) or label(read(api.GetSpellName, id))
  local icon = iconId(info.iconID) or iconId(read(api.GetSpellTexture, id))
  if not name or not icon then
    local ok, raw, _, texture = Safe.SafeCall(_G.GetSpellInfo, id)
    if ok then name, icon = name or label(raw), icon or iconId(texture) or label(texture) end
  end
  return name, icon
end

function Names.QuestTitle(id, opts)
  return lookup("quest", id, opts, readQuestTitle)
end

-- name, isLoaded, quality (nil when the client did not say)
function Names.ItemName(id, opts)
  return lookup("item", id, opts, readItem)
end

-- A failed or unsupported request must not leave the Gear row spinning.
function Names.ItemPending(id)
  return pending.item[toId(id)] == true
end

-- A list can contain hundreds of creatures. Do not create a unit tooltip
-- for each one just to localize its name.
function Names.CachedNpc(npc)
  local Safe = ns.Sanitize
  npc = toId(npc)
  if not npc then return end
  if cache.npc[npc] then return cache.npc[npc] end
  local db = Safe.SafeTable(_G.LibQuestieDB)
  local lib = db and Safe.SafeTable(db.Npc)
  if lib then
    local ok, exists = Safe.SafeCall(lib.Exists, npc)
    if ok and Safe.SafeBool(exists) then
      local got, raw = Safe.SafeCall(lib.Get, npc, "name")
      local value = got and Safe.SafeStr(raw)
      if value and value ~= "" then return value end
    end
  end
end

function Names.LocalNpc(npc, request)
  local name, loaded = Names.NpcName(npc, { noRequest = true })
  if loaded then return name end
  local value = Names.CachedNpc(npc)
  if value then return value end
  if request then
    local result, known = Names.NpcName(npc)
    if known then return result end
  end
end

function Names.NpcName(id, opts)
  return lookup("npc", id, opts, readNpcName)
end

-- Maps have no asynchronous load: a missing name is simply retried on the next call.
function Names.MapName(id)
  local n = toId(id)
  if not n then
    return Names.Label("map", id), false
  end
  local cached = cache.map[n]
  if cached then
    return cached, true
  end
  local name = readMapName(n)
  if name then
    cache.map[n] = name
    return name, true
  end
  return Names.Label("map", n), false
end

-- Flight node names come from the taxi nodes the client lists for the continents (and `uiMapId` when given).
function Names.FlightNodeName(nodeId, uiMapId)
  local n = toId(nodeId)
  if not n then
    return Names.Label("flight", nodeId), false
  end
  local cached = cache.flight[n]
  if cached then
    return cached, true
  end
  local api = _G.C_TaxiMap
  if type(api) == "table" then
    local maps = {}
    local extra = toId(uiMapId)
    if extra then
      maps[#maps + 1] = extra
    end
    for _, m in ipairs(TAXI_CONTINENT_MAP_IDS) do
      maps[#maps + 1] = m
    end
    for _, m in ipairs(maps) do
      local list = try(api.GetAllTaxiNodes, m)
      if type(list) ~= "table" or isSecret(list) then
        list = try(api.GetTaxiNodesForMap, m)
      end
      if type(list) == "table" and not isSecret(list) then
        for _, node in ipairs(list) do
          if type(node) == "table" and not isSecret(node) then
            local nid, name = toId(node.nodeID), cleanName(node.name)
            if nid and name then
              cache.flight[nid] = name
            end
          end
        end
      end
    end
  end
  local name = cache.flight[n]
  if name then
    return name, true
  end
  return Names.Label("flight", n), false
end

-- True for a record flagged synthetic or template: a placeholder of the seed, not data ingested from a source.
function Names.IsPlaceholder(rec)
  if isSecret(rec) or type(rec) ~= "table" then
    return false
  end
  return rec.synthetic == true or rec.template == true
end

-- The label of a compendium record. `kind` is quest, item, npc, dungeon, spell, recipe, crate or book; `rec` the
-- record (nil is tolerated); `idOverride` replaces the record's own id (e.g. a hunter beast's `beastNpcId`).
--   1. A record with own text (title / name / abilityName) -> that text, and the client is never asked.
--   2. A synthetic record without text -> the id label, isLoaded false, and the client is NEVER asked (its id is
--      invented or unverified and may collide with a real one).
--   3. Otherwise (a sourced record) the client name when loaded; 4. otherwise the id label (isLoaded false).
-- Dungeons, spells, recipes, crates and books have no client lookup here: their own text, else "Kind #id".
function Names.ForRecord(kind, rec, idOverride, opts)
  if isSecret(rec) or type(rec) ~= "table" then
    if idOverride == nil then
      return "Unknown", false
    end
    rec = {}
  end
  local own = cleanName(rec[OWN_TEXT_FIELD[kind] or "name"])
  if own then
    return own, true
  end
  local id = idOverride
  if id == nil then
    id = rec[ID_FIELD[kind] or "id"]
  end
  if LABEL_ONLY[kind] or rec.synthetic == true then
    if id == nil or not LABEL_PREFIX[kind] then
      return "Unknown", false
    end
    return Names.Label(kind, id), false
  end
  local name, loaded
  if kind == "quest" then
    name, loaded = Names.QuestTitle(id, opts)
  elseif kind == "item" then
    name, loaded = Names.ItemName(id, opts)
  elseif kind == "npc" then
    name, loaded = Names.NpcName(id, opts)
  else
    return "Unknown", false
  end
  if loaded then
    return name, true
  end
  if id == nil then
    return "Unknown", false
  end
  return name, false
end

-- The name of a zone record. Its own text first; a Forever isle (isForeverNew: invented zone id and invented UiMap
-- id) is "Map #id" and the client is not asked; any other zone is read from the client by its UiMap id.
function Names.ForZone(zone)
  if isSecret(zone) or type(zone) ~= "table" then
    return "Unknown", false
  end
  local own = cleanName(zone.name)
  if own then
    return own, true
  end
  if zone.isForeverNew == true then
    return Names.Label("map", zone.mapId), false
  end
  return Names.MapName(zone.mapId)
end

-- The name of a flight node of a zone record ({ id, name?, unverified?, coords }). Own text first; a node flagged
-- unverified (no sourced flight master confirms its TaxiNodes id: the seed's ids were recalled) and any node of a
-- Forever isle (invented ids) is "Flight node #id" without asking; a confirmed node is read from the taxi map (the
-- zone's UiMap id is searched first).
function Names.ForFlightNode(node, zone)
  if isSecret(node) or type(node) ~= "table" then
    return "Unknown", false
  end
  local own = cleanName(node.name)
  if own then
    return own, true
  end
  if node.unverified == true then
    return Names.Label("flight", node.id), false
  end
  if type(zone) == "table" and not isSecret(zone) and zone.isForeverNew == true then
    return Names.Label("flight", node.id), false
  end
  local mapId = type(zone) == "table" and not isSecret(zone) and zone.mapId or nil
  return Names.FlightNodeName(node.id, mapId)
end
