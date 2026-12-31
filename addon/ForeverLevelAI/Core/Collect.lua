-- ForeverLevelAI Core/Collect.lua
-- pcall-isolated Midnight 16001 Character Snapshot Collector & Deterministic CRC32 Delta Engine
-- Clean-room GPL-3.0-or-later implementation.

local ADDON_NAME, ns = ...
ns = ns or {}

local Sanitize = ns.Sanitize
local Collect = {}
ns.Collect = Collect

local type = type
local pcall = pcall
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local math_floor = math.floor
local string_byte = string.byte
local string_format = string.format
local string_find = string.find
local string_lower = string.lower
local tonumber = tonumber
local table_insert = table.insert
local table_sort = table.sort
local table_concat = table.concat

-- Standard IEEE 802.3 CRC32 lookup table (polynomial 0xEDB88320)
local CRC32_TABLE = {}
do
  local band = bit and bit.band
  local bxor = bit and bit.bxor
  local rshift = bit and bit.rshift
  for i = 0, 255 do
    local c = i
    for _ = 1, 8 do
      if band and bxor and rshift then
        if band(c, 1) ~= 0 then
          c = bxor(0xEDB88320, rshift(c, 1))
        else
          c = rshift(c, 1)
        end
      else
        if (c % 2) == 1 then
          local half = math_floor(c / 2)
          -- Fallback pure arithmetic XOR not needed when bit lib exists, kept for safety
          c = half
        else
          c = math_floor(c / 2)
        end
      end
    end
    if c < 0 then
      c = c + 4294967296
    end
    CRC32_TABLE[i] = c
  end
end

function Collect.CRC32(str)
  local s = Sanitize.SafeStr(str, "")
  local band = bit.band
  local bxor = bit.bxor
  local rshift = bit.rshift
  local crc = 0xFFFFFFFF
  for i = 1, #s do
    local b = string_byte(s, i)
    local idx = band(bxor(crc, b), 0xFF)
    if idx < 0 then
      idx = idx + 256
    end
    crc = bxor(CRC32_TABLE[idx], rshift(crc, 8))
  end
  crc = bxor(crc, 0xFFFFFFFF)
  if crc < 0 then
    crc = crc + 4294967296
  end
  local hi = math_floor(crc / 65536)
  local lo = math_floor(crc % 65536)
  return string_format("%04x%04x", hi, lo)
end

local function isContiguousArray(tbl)
  local count = 0
  local maxIdx = 0
  for k, _ in pairs(tbl) do
    if type(k) ~= "number" or k < 1 or k ~= math_floor(k) then
      return false, 0
    end
    count = count + 1
    if k > maxIdx then
      maxIdx = k
    end
  end
  if count == 0 then
    -- an empty Lua table is an empty list here (every empty table of a snapshot is one): the companion hashes [] for it, and
    -- both sides must hash the same text for a delta to apply
    return true, 0
  end
  return count == maxIdx, count
end

local function escapeCanonicalStr(s)
  local out = s
  out = out:gsub("\\", "\\\\")
  out = out:gsub("\"", "\\\"")
  out = out:gsub("\n", "\\n")
  out = out:gsub("\r", "\\r")
  out = out:gsub("\t", "\\t")
  return "\"" .. out .. "\""
end

function Collect.CanonicalSerialize(val)
  if Sanitize.IsSecret(val) then
    return "null"
  end
  local t = type(val)
  if t == "nil" then
    return "null"
  elseif t == "boolean" then
    return val and "true" or "false"
  elseif t == "number" then
    if val ~= val or val == math.huge or val == -math.huge then
      return "null"
    end
    if val == math_floor(val) then
      return string_format("%.0f", val)
    end
    return tostring(val)
  elseif t == "string" then
    return escapeCanonicalStr(val)
  elseif t == "table" then
    local isArr, len = isContiguousArray(val)
    if isArr then
      local parts = {}
      for i = 1, len do
        parts[i] = Collect.CanonicalSerialize(val[i])
      end
      return "[" .. table_concat(parts, ",") .. "]"
    end
    local keys = {}
    for k, v in pairs(val) do
      if not Sanitize.IsSecret(k) and not Sanitize.IsSecret(v) and v ~= nil then
        table_insert(keys, tostring(k))
      end
    end
    table_sort(keys)
    local parts = {}
    for i = 1, #keys do
      local k = keys[i]
      local rawVal = val[k]
      if rawVal == nil then
        local numK = tonumber(k)
        if numK ~= nil then
          rawVal = val[numK]
        end
      end
      parts[i] = escapeCanonicalStr(k) .. ":" .. Collect.CanonicalSerialize(rawVal)
    end
    return "{" .. table_concat(parts, ",") .. "}"
  end
  return "null"
end

local classIds = { warrior=1, paladin=2, hunter=3, rogue=4, priest=5, shaman=7, mage=8, warlock=9, druid=11 }

function Collect.Class()
  local ok, name, token, raw = Sanitize.SafeCall(UnitClass, "player")
  local file = ok and Sanitize.SafeStr(token)
  if not file or Sanitize.IsSecret(raw) then return end
  local slug = string_lower(file)
  local id = classIds[slug]
  if id and (raw == nil or Sanitize.SafeNum(raw) == id) then
    return slug, id, Sanitize.SafeStr(name)
  end
end

local function clampCoord(raw)
  local n = Sanitize.SafeNum(raw)
  if not n then
    return 0
  end
  if n >= 0 and n <= 1 then
    n = n * 100
  end
  if n < 0 then
    n = 0
  elseif n > 100 then
    n = 100
  end
  return math_floor(n * 100 + 0.5) / 100
end

-- A failed slot read is different from an empty slot. The distinction is
-- useful for the optional item scan but must not change snapshot hashes.
local unavailableGear = setmetatable({}, { __mode = "k" })
function Collect:UnavailableSlots(snapshot)
  return unavailableGear[snapshot.equippedGear] or {}
end

local function collectEquippedGear()
  local gear, unavailable = {}, {}
  local getInvID = _G and _G.GetInventoryItemID
  local getInvLink = _G and _G.GetInventoryItemLink
  if type(getInvID) ~= "function" then
    return gear
  end
  for slotId = 1, 19 do
    local ok, rawId = pcall(getInvID, "player", slotId)
    local itemId = ok and Sanitize.SafeNum(rawId) or nil
    if not ok or Sanitize.IsSecret(rawId) then unavailable[slotId] = true end
    if itemId and itemId > 0 then
      local entry = {
        slotId = slotId,
        itemId = math_floor(itemId),
      }
      if type(getInvLink) == "function" then
        local lok, rawLink = pcall(getInvLink, "player", slotId)
        local link = lok and Sanitize.SafeStr(rawLink) or nil
        if link and link ~= "" then
          entry.itemLink = link
        end
      end
      if type(C_Item) == "table" and type(C_Item.GetItemInfo) == "function" then
        local iok, _, _, _, ilvl = pcall(C_Item.GetItemInfo, itemId)
        local safeIlvl = iok and Sanitize.SafeNum(ilvl) or nil
        if safeIlvl and safeIlvl >= 0 then
          entry.itemLevel = math_floor(safeIlvl)
        end
      end
      table_insert(gear, entry)
    end
  end
  if next(unavailable) then unavailableGear[gear] = unavailable end
  return gear, unavailable
end

local function collectPlayerStats()
  local stats = {}
  local unitStat = _G and _G.UnitStat
  if type(unitStat) == "function" then
    local statNames = { "strength", "agility", "stamina", "intellect", "spirit" }
    for idx, key in ipairs(statNames) do
      local ok, _, effective = pcall(unitStat, "player", idx)
      local val = ok and Sanitize.SafeNum(effective) or nil
      if val then
        stats[key] = val
      end
    end
  end
  local unitAP = _G and _G.UnitAttackPower
  if type(unitAP) == "function" then
    local ok, base, pos, neg = pcall(unitAP, "player")
    if ok then
      local b = Sanitize.SafeNum(base, 0)
      local p = Sanitize.SafeNum(pos, 0)
      local n = Sanitize.SafeNum(neg, 0)
      stats.attackPower = b + p + n
    end
  end
  local getSp = _G and _G.GetSpellBonusDamage
  if type(getSp) == "function" then
    local maxSp = 0
    for school = 2, 7 do
      local ok, raw = pcall(getSp, school)
      local sp = ok and Sanitize.SafeNum(raw, 0) or 0
      if sp > maxSp then
        maxSp = sp
      end
    end
    stats.spellPower = maxSp
  end
  local getCrit = _G and _G.GetCritChance
  if type(getCrit) == "function" then
    local ok, raw = pcall(getCrit)
    local c = ok and Sanitize.SafeNum(raw) or nil
    if c then
      stats.critChance = c
    end
  end
  local unitArmor = _G and _G.UnitArmor
  if type(unitArmor) == "function" then
    local ok, _, eff = pcall(unitArmor, "player")
    local a = ok and Sanitize.SafeNum(eff) or nil
    if a then
      stats.armor = a
    end
  end
  return stats
end

-- The items in some containers, one entry per occupied slot { bagId, slotId, itemId, count, itemLink? }, and whether
-- the container API exists (false: nothing could be read, so an empty list means nothing).
local function scanContainers(bagIds)
  local items = {}
  if type(C_Container) ~= "table" then
    return items, false
  end
  local getNumSlots = C_Container.GetContainerNumSlots
  local getItemInfo = C_Container.GetContainerItemInfo
  if type(getNumSlots) ~= "function" or type(getItemInfo) ~= "function" then
    return items, false
  end
  for _, bagId in ipairs(bagIds) do
    local ok, rawSlots = pcall(getNumSlots, bagId)
    local numSlots = ok and Sanitize.SafeNum(rawSlots, 0) or 0
    numSlots = math_floor(numSlots)
    if numSlots > 0 and numSlots <= 64 then
      for slotId = 1, numSlots do
        local iok, rawInfo = pcall(getItemInfo, bagId, slotId)
        local info = iok and Sanitize.SafeTable(rawInfo) or nil
        if info then
          local itemId = Sanitize.SafeNum(info.itemID or info.itemId)
          local count = Sanitize.SafeNum(info.stackCount or info.count, 1)
          if itemId and itemId > 0 and count and count > 0 then
            local entry = {
              bagId = bagId,
              slotId = slotId,
              itemId = math_floor(itemId),
              count = math_floor(count),
            }
            local link = Sanitize.SafeStr(info.hyperlink or info.itemLink)
            if link and link ~= "" then
              entry.itemLink = link
            end
            table_insert(items, entry)
          end
        end
      end
    end
  end
  return items, true
end

local BAG_IDS = { 0, 1, 2, 3, 4 }
-- the bank's main container is -1; its bag slots are 5..11 (after the four bag slots)
local BANK_BAG_IDS = { -1, 5, 6, 7, 8, 9, 10, 11 }
local BANK_CONTAINER_ID = -1
local MAX_BANK_ENTRIES = 400

local function collectBags()
  return (scanContainers(BAG_IDS))
end

-- Use the numeric type so translations and titles never determine whether
-- a quest needs an instance. A missing, protected or cold tag is unknown.
local tagKinds = { [1] = "group", [81] = "dungeon", [85] = "dungeon",
  [62] = "raid", [88] = "raid", [89] = "raid" }

local function tagKind(raw)
  local tag = Sanitize.SafeTable(raw)
  local id = tag and (Sanitize.SafeNum(tag.tagID) or Sanitize.SafeNum(tag.tagId)) or Sanitize.SafeNum(raw)
  return tagKinds[id]
end

local function logActivity(id, info)
  local read = C_QuestLog.GetQuestTagInfo or _G.GetQuestTagInfo
  local kind
  if type(read) == "function" then
    local ok, raw = pcall(read, id)
    if ok then kind = tagKind(raw) end
  end
  kind = kind or tagKind(info.questTagInfo) or tagKind(info.questTagID)
  if kind then return kind end
  if Sanitize.SafeBool(info.isDungeon) then return "dungeon" end
  if Sanitize.SafeBool(info.isGroup) or Sanitize.SafeNum(info.suggestedGroup, 0) > 1 then return "group" end
end

-- idsOnly: just { questId } per entry, without the objectives (the readiness state only needs to know what is in the log)
local function collectQuestLog(idsOnly)
  local log = {}
  if type(C_QuestLog) ~= "table" then
    return log
  end
  local getNum = C_QuestLog.GetNumQuestLogEntries
  local getInfo = C_QuestLog.GetInfo
  local getObjs = C_QuestLog.GetQuestObjectives
  if type(getNum) ~= "function" or type(getInfo) ~= "function" then
    return log
  end
  local ok, rawCount = pcall(getNum)
  local count = ok and Sanitize.SafeNum(rawCount, 0) or 0
  count = math_floor(count)
  if count <= 0 or count > 200 then
    return log
  end
  for i = 1, count do
    local iok, rawEntry = pcall(getInfo, i)
    local info = iok and Sanitize.SafeTable(rawEntry) or nil
    if info then
      local isHeader = Sanitize.SafeBool(info.isHeader, false)
      local qid = Sanitize.SafeNum(info.questID or info.questId)
      if not isHeader and qid and qid > 0 then
        if idsOnly then
          table_insert(log, { questId = math_floor(qid) })
        else
          local title = Sanitize.SafeStr(info.title, "Quest " .. tostring(math_floor(qid)))
          local difficulty = Sanitize.SafeNum(info.difficultyLevel)
          if not difficulty or difficulty < 1 or difficulty > 70 then
            difficulty = nil
            if type(C_QuestLog.GetQuestDifficultyLevel) == "function" then
              local dok, raw = pcall(C_QuestLog.GetQuestDifficultyLevel, qid)
              local n = dok and Sanitize.SafeNum(raw)
              if n and n >= 1 and n <= 70 then difficulty = n end
            end
          end
          local level = difficulty or Sanitize.SafeNum(info.level, 1)
          if level < 1 then level = 1 elseif level > 70 then level = 70 end
          local isComplete = Sanitize.SafeBool(info.isComplete, false)
          local objectives = {}

          local rawObjs = Sanitize.SafeTable(info.objectives)
          if (not rawObjs) and type(getObjs) == "function" then
            local ook, fetched = pcall(getObjs, qid)
            if ook then
              rawObjs = Sanitize.SafeTable(fetched)
            end
          end
          if rawObjs then
            for _, rawObj in ipairs(rawObjs) do
              local obj = Sanitize.SafeTable(rawObj)
              if obj then
                local oText = Sanitize.SafeStr(obj.text, "")
                local oType = Sanitize.SafeStr(obj.type, "other")
                if oType == "" then oType = "other" end
                local fulfilled = math_floor(Sanitize.SafeNum(obj.numFulfilled or obj.fulfilled, 0))
                local required = math_floor(Sanitize.SafeNum(obj.numRequired or obj.required, 1))
                if fulfilled < 0 then fulfilled = 0 end
                if required < 0 then required = 0 end
                local finished = Sanitize.SafeBool(obj.finished, fulfilled >= required and required > 0)
                table_insert(objectives, {
                  text = oText,
                  type = oType,
                  fulfilled = fulfilled,
                  required = required,
                  finished = finished,
                })
              end
            end
          end

          table_insert(log, {
            questId = math_floor(qid),
            title = title,
            level = math_floor(level),
            difficultyLevel = difficulty and math_floor(difficulty) or nil,
            activity = logActivity(qid, info),
            isComplete = isComplete,
            objectives = objectives,
          })
        end
      end
    end
  end
  return log
end

local function collectCompletedQuests(opts)
  local completed = {}
  local seen = {}
  if type(C_QuestLog) ~= "table" then
    return completed
  end

  if type(C_QuestLog.GetAllCompletedQuestIDs) == "function" then
    local ok, rawList = pcall(C_QuestLog.GetAllCompletedQuestIDs)
    local list = ok and Sanitize.SafeTable(rawList) or nil
    if list then
      for _, rawId in ipairs(list) do
        local qid = Sanitize.SafeNum(rawId)
        if qid and qid > 0 then
          qid = math_floor(qid)
          if not seen[qid] then
            seen[qid] = true
            table_insert(completed, qid)
          end
        end
      end
    end
  end

  local tracked = opts and Sanitize.SafeTable(opts.trackedQuests) or nil
  local isDoneFn = C_QuestLog.IsQuestFlaggedCompleted
  if tracked and type(isDoneFn) == "function" then
    for _, rawId in ipairs(tracked) do
      local qid = Sanitize.SafeNum(rawId)
      if qid and qid > 0 then
        qid = math_floor(qid)
        if not seen[qid] then
          local ok, flagged = pcall(isDoneFn, qid)
          if ok and Sanitize.SafeBool(flagged, false) then
            seen[qid] = true
            table_insert(completed, qid)
          end
        end
      end
    end
  end

  table_sort(completed)
  return completed
end

local function collectProfessions()
  local profs = {}
  local getProfs = _G and _G.GetProfessions
  local getProfInfo = _G and _G.GetProfessionInfo
  if type(getProfs) == "function" and type(getProfInfo) == "function" then
    local ok, p1, p2, arch, fish, cook, fa = pcall(getProfs)
    if ok then
      local indices = { p1, p2, arch, fish, cook, fa }
      -- By place, never ipairs: an empty place is nil (archaeology does not exist in this client), and ipairs would stop there
      -- and lose fishing, cooking and first aid.
      for place = 1, 6 do
        local idx = Sanitize.SafeNum(indices[place])
        if idx then
          local iok, name, _, rank, maxRank, _, _, skillLine = pcall(getProfInfo, idx)
          if iok then
            local safeName = Sanitize.SafeStr(name)
            local safeRank = Sanitize.SafeNum(rank, 0)
            local safeMax = Sanitize.SafeNum(maxRank, 75)
            local safeLine = Sanitize.SafeNum(skillLine)
            if safeName and safeName ~= "" then
              local entry = {
                name = safeName,
                rank = math_floor(safeRank),
                maxRank = math_floor(safeMax > 0 and safeMax or 75),
              }
              if safeLine and safeLine > 0 then
                entry.skillLineId = math_floor(safeLine)
              end
              table_insert(profs, entry)
            end
          end
        end
      end
    end
  end
  return profs
end

function Collect:Professions()
  return collectProfessions()
end

-- A small independent read for the class panel. Calling it never refreshes
-- bags or the route, nor writes the result back to a snapshot.
function Collect:PetState()
  local unitExists = _G and _G.UnitExists
  if type(unitExists) ~= "function" then
    return { hasPet = false }
  end
  local ok, rawExists = pcall(unitExists, "pet")
  if not ok or not Sanitize.SafeBool(rawExists, false) then
    return { hasPet = false }
  end
  local pet = { hasPet = true }
  if type(UnitName) == "function" then
    local nok, rawName = pcall(UnitName, "pet")
    local n = nok and Sanitize.SafeStr(rawName) or nil
    if n and n ~= "" then pet.name = n end
  end
  local unitFam = _G and _G.UnitCreatureFamily
  if type(unitFam) == "function" then
    local fok, rawFam = pcall(unitFam, "pet")
    local f = fok and Sanitize.SafeStr(rawFam) or nil
    if f and f ~= "" then pet.family = f end
  end
  if type(UnitLevel) == "function" then
    local lok, rawLvl = pcall(UnitLevel, "pet")
    local lvl = lok and Sanitize.SafeNum(rawLvl) or nil
    if lvl and lvl >= 1 and lvl <= 70 then pet.level = math_floor(lvl) end
  end
  local getHap = _G and _G.GetPetHappiness
  if type(getHap) == "function" then
    local hok, rawHap = pcall(getHap)
    local h = hok and Sanitize.SafeNum(rawHap) or nil
    if h and h >= 1 and h <= 3 then pet.happiness = math_floor(h) end
  end
  return pet
end

-- Known flight points, by TaxiNodes id (the `nodeID` of the client's C_TaxiMap entries; the same id EG
-- Link's flight tables and the compendium's flight nodes use). Names are never recorded: they come from
-- the client when shown.
--
-- Two kinds of source, and only one of them is remembered:
--   * PERSISTED, in ForeverLevelAICharDB.knownFlightNodeIds (sorted, de-duplicated, whole numbers 1..9999),
--     so a node is still known after the player moves: only Collect:RecordTaxiMap(), run on TAXIMAP_OPENED,
--     writes it, from the nodes C_TaxiMap.GetAllTaxiNodes lists with a state of Current or Reachable
--     (Enum.FlightPathState). Without GetAllTaxiNodes or that enum it records nothing; a snapshot never adds
--     to the persisted set, so a wrong id can never become permanent. Names or bad numbers found in old
--     SavedVariables are dropped.
--   * PER SNAPSHOT, merged into the list a snapshot returns but not persisted: opts.knownFlightNodes (ids the
--     caller already knows) and C_TaxiMap.GetTaxiNodesForMap for the continent maps and the player's map,
--     for entries that explicitly say isUndiscovered == false (an entry without the field is not known).
-- Fail closed on faction: a node is skipped when the client marks it isUndiscovered or when its faction is
-- the opposite one; a node that states a non-neutral faction is not trusted when the player's faction cannot
-- be determined (UnitFactionGroup fails or says Neutral) or the stated faction cannot be read
-- (Enum.FlightPathFaction missing for a number).
-- The legacy API (NumTaxiNodes / TaxiNodeGetType / TaxiNodeName) is index based and exposes no node id, so
-- it cannot feed either source.
local TAXI_CONTINENT_MAP_IDS = { 1414, 1415 }
local FLIGHT_NODE_ID_LIMIT = 10000 -- ids are below this (the compendium's id scheme)

local function toNodeId(raw)
  local v = Sanitize.Public(raw)
  if type(v) == "string" and string_find(v, "^%d+$") then
    v = tonumber(v)
  end
  if type(v) == "number" and v >= 1 and v < FLIGHT_NODE_ID_LIMIT and v == math_floor(v) then
    return v
  end
  return nil
end

local function newIdSet()
  return { seen = {}, list = {} }
end

local function addNodeId(set, raw)
  local id = toNodeId(raw)
  if id and not set.seen[id] then
    set.seen[id] = true
    table_insert(set.list, id)
    return true
  end
  return false
end

local function sortedIds(set)
  table_sort(set.list)
  return set.list
end

local function charDb()
  local db = _G and _G.ForeverLevelAICharDB
  if type(db) == "table" and not Sanitize.IsSecret(db) then
    return db
  end
  return nil
end

local function readPersistedIds(set)
  local db = charDb()
  local saved = db and Sanitize.SafeTable(db.knownFlightNodeIds)
  if saved then
    for _, v in ipairs(saved) do
      addNodeId(set, v)
    end
  end
end

local function writePersistedIds(set)
  local db = charDb()
  if db then
    local copy = {}
    for i, id in ipairs(sortedIds(set)) do
      copy[i] = id
    end
    db.knownFlightNodeIds = copy
  end
end

local function playerFaction()
  if type(UnitFactionGroup) == "function" then
    local ok, rawFaction = pcall(UnitFactionGroup, "player")
    local f = ok and Sanitize.SafeStr(rawFaction) or nil
    if f == "Alliance" or f == "Horde" or f == "Neutral" then
      return f
    end
  end
  return "Neutral"
end

-- "Alliance" / "Horde" / "Neutral" for a node's faction field (Enum.FlightPathFaction value or a name), or nil
local function nodeFaction(raw)
  local v = Sanitize.Public(raw)
  if v == "Alliance" or v == "Horde" or v == "Neutral" then
    return v
  end
  local enum = _G and _G.Enum and _G.Enum.FlightPathFaction
  if type(v) == "number" and type(enum) == "table" then
    if v == enum.Alliance then return "Alliance" end
    if v == enum.Horde then return "Horde" end
    if v == enum.Neutral then return "Neutral" end
  end
  return nil
end

-- false for an undiscovered node and for a node whose faction is not trusted (see the note above)
local function nodeUsable(node, faction)
  if Sanitize.Public(node.isUndiscovered) == true then
    return false
  end
  local raw = Sanitize.Public(node.faction)
  if raw == nil then
    return true
  end
  local nf = nodeFaction(raw)
  if nf == "Neutral" then
    return true
  end
  if nf == nil then
    return false -- a faction that cannot be read
  end
  return (faction == "Alliance" or faction == "Horde") and nf == faction
end

local function currentMapId()
  if type(C_Map) == "table" and type(C_Map.GetBestMapForUnit) == "function" then
    local ok, rawMap = pcall(C_Map.GetBestMapForUnit, "player")
    local m = ok and Sanitize.SafeNum(rawMap) or nil
    if m and m > 0 then
      return math_floor(m)
    end
  end
  return nil
end

-- The maps whose nodes are asked for: the continents, the map the player stands on and the taxi map.
local function taxiMapIds()
  local maps, seen = {}, {}
  local function add(m)
    if type(m) == "number" and m > 0 and not seen[m] then
      seen[m] = true
      table_insert(maps, m)
    end
  end
  for _, m in ipairs(TAXI_CONTINENT_MAP_IDS) do
    add(m)
  end
  add(currentMapId())
  if type(GetTaxiMapID) == "function" then
    local ok, rawMap = pcall(GetTaxiMapID)
    add(ok and Sanitize.SafeNum(rawMap) or nil)
  end
  return maps
end

-- Adds the usable node ids of `fetch(uiMapID)` (a C_TaxiMap call) for every asked map; `accept(node)` may
-- veto an entry. Every call is pcall-guarded.
local function addTaxiNodes(set, fetch, accept)
  local faction = playerFaction()
  local added = 0
  for _, m in ipairs(taxiMapIds()) do
    local ok, nodes = pcall(fetch, m)
    local list = ok and Sanitize.SafeTable(nodes) or nil
    if list then
      for _, entry in ipairs(list) do
        local node = Sanitize.SafeTable(entry)
        if node and nodeUsable(node, faction) and (not accept or accept(node)) and addNodeId(set, node.nodeID) then
          added = added + 1
        end
      end
    end
  end
  return added
end

local function collectKnownFlightNodes(opts)
  -- the persisted set is only read (and rewritten clean); nothing below is added to it
  local persisted = newIdSet()
  readPersistedIds(persisted)
  writePersistedIds(persisted)

  local set = newIdSet()
  for _, id in ipairs(persisted.list) do
    addNodeId(set, id)
  end

  if type(opts.knownFlightNodes) == "table" then
    for _, node in ipairs(opts.knownFlightNodes) do
      addNodeId(set, node)
    end
  end

  local taxi = _G and _G.C_TaxiMap
  if type(taxi) == "table" and type(taxi.GetTaxiNodesForMap) == "function" then
    addTaxiNodes(set, taxi.GetTaxiNodesForMap, function(node)
      return Sanitize.Public(node.isUndiscovered) == false
    end)
  end

  return sortedIds(set)
end

-- Run on TAXIMAP_OPENED. Records, into ForeverLevelAICharDB.knownFlightNodeIds, the nodes the open taxi map
-- reports as discovered: state Current or Reachable (Unreachable is not known). Returns how many ids were new.
-- Needs ForeverLevelAICharDB (nothing to persist into otherwise), C_TaxiMap.GetAllTaxiNodes and
-- Enum.FlightPathState: without any of them it records nothing (there is no fallback that could tell a
-- discovered node from a listed one).
function Collect:RecordTaxiMap()
  if not charDb() then
    return 0
  end
  local taxi = _G and _G.C_TaxiMap
  if type(taxi) ~= "table" then
    return 0
  end
  local set = newIdSet()
  readPersistedIds(set)
  local before = #set.list
  local states = _G and _G.Enum and _G.Enum.FlightPathState
  if type(taxi.GetAllTaxiNodes) ~= "function" or type(states) ~= "table" then
    return 0
  end
  local origin, offered, conflict = nil, {}, false
  addTaxiNodes(set, taxi.GetAllTaxiNodes, function(node)
    local state = Sanitize.Public(node.state)
    local id = toNodeId(node.nodeID)
    if id and state ~= nil and not Sanitize.IsSecret(node.faction) then
      if state == states.Current then
        if origin and origin ~= id then conflict = true end
        origin = id
      elseif state == states.Reachable then
        offered[id] = Sanitize.SafeNum(node.cost) or true
      end
    end
    return state ~= nil and (state == states.Current or state == states.Reachable)
  end)
  writePersistedIds(set)
  if origin and not conflict and ns.Journey then ns.Journey.RecordFlights(origin, offered) end
  return #set.list - before
end

-- The bank as it was when it was last open: ForeverLevelAICharDB.bank, a list of { bagId (-1..11), slotId, itemId, count,
-- itemLink? }. Only well-formed entries are returned (the SavedVariables may hold anything), at most MAX_BANK_ENTRIES.
local function collectBank()
  local db = charDb()
  local saved = db and Sanitize.SafeTable(db.bank)
  local items = {}
  if not saved then
    return items
  end
  for _, raw in ipairs(saved) do
    local entry = Sanitize.SafeTable(raw)
    if entry and #items < MAX_BANK_ENTRIES then
      local bagId = Sanitize.SafeNum(entry.bagId)
      local slotId = Sanitize.SafeNum(entry.slotId)
      local itemId = Sanitize.SafeNum(entry.itemId)
      local count = Sanitize.SafeNum(entry.count)
      if bagId and slotId and itemId and count
        and bagId == math_floor(bagId) and bagId >= -1 and bagId <= 11
        and slotId == math_floor(slotId) and slotId >= 1
        and itemId == math_floor(itemId) and itemId >= 1
        and count == math_floor(count) and count >= 1 then
        local clean = { bagId = bagId, slotId = slotId, itemId = itemId, count = count }
        local link = Sanitize.SafeStr(entry.itemLink)
        if link and link ~= "" then
          clean.itemLink = link
        end
        table_insert(items, clean)
      end
    end
  end
  return items
end

-- Run on BANKFRAME_OPENED (Init.lua must call it; the bank can only be read while it is open). Scans the bank
-- container and its bag slots and stores the result in ForeverLevelAICharDB.bank, which the next snapshot reports.
-- Returns how many items were recorded. Records nothing (and keeps the last record) without ForeverLevelAICharDB,
-- without the container API, or when the bank container reports no slots (the bank is not open, so an empty scan
-- would wipe a good record).
function Collect:RecordBank()
  local db = charDb()
  if not db then
    return 0
  end
  if type(C_Container) ~= "table" or type(C_Container.GetContainerNumSlots) ~= "function" then
    return 0
  end
  local ok, rawSlots = pcall(C_Container.GetContainerNumSlots, BANK_CONTAINER_ID)
  local slots = ok and Sanitize.SafeNum(rawSlots, 0) or 0
  if slots <= 0 then
    return 0
  end
  local items, readable = scanContainers(BANK_BAG_IDS)
  if not readable then
    return 0
  end
  db.bank = items
  db.bankSeen = time and Sanitize.SafeNum(time()) or nil
  return #items
end

-- The bind location (GetBindLocation, the zone name the hearthstone returns to) and the hearthstone's cooldown left in
-- seconds (0 when ready; GetItemCooldown(6948) or C_Container.GetItemCooldown). Each is nil when the API is missing,
-- fails or answers nothing usable. The bind position itself is not available: the client gives the zone's name only.
local HEARTHSTONE_ITEM_ID = 6948

local function collectHearth()
  local zone = nil
  local getBind = _G and _G.GetBindLocation
  if type(getBind) == "function" then
    local ok, raw = pcall(getBind)
    local name = ok and Sanitize.SafeStr(raw) or nil
    if name and name ~= "" then
      zone = name
    end
  end

  local cooldown = nil
  local getCd = _G and _G.GetItemCooldown
  if type(getCd) ~= "function" and type(C_Container) == "table" then
    getCd = C_Container.GetItemCooldown
  end
  if type(getCd) == "function" then
    local ok, rawStart, rawDuration = pcall(getCd, HEARTHSTONE_ITEM_ID)
    local start = ok and Sanitize.SafeNum(rawStart) or nil
    local duration = ok and Sanitize.SafeNum(rawDuration) or nil
    if start and duration then
      if start > 0 and duration > 0 and type(GetTime) == "function" then
        local tok, rawNow = pcall(GetTime)
        local now = tok and Sanitize.SafeNum(rawNow) or nil
        if now then
          cooldown = math.max(0, start + duration - now)
        end
      elseif start <= 0 or duration <= 0 then
        cooldown = 0
      end
    end
  end
  return zone, cooldown
end

-- Who the character is: level, race, class and faction, each clamped to what the schema accepts.
local function collectIdentity()
  local level = 1
  if type(UnitLevel) == "function" then
    local ok, rawLvl = pcall(UnitLevel, "player")
    local n = ok and Sanitize.SafeNum(rawLvl) or nil
    if n and n >= 1 and n <= 70 then
      level = math_floor(n)
    end
  end

  local raceId = 1
  if type(UnitRace) == "function" then
    local ok, _, _, rawRaceId = pcall(UnitRace, "player")
    raceId = ok and Sanitize.RaceId(rawRaceId) or 1
  end

  local classSlug, classId = Collect.Class()

  local faction = playerFaction()
  return { level = level, raceId = raceId, classSlug = classSlug, classId = classId, faction = faction }
end

-- The localized name of the map the player is on (C_Map.GetMapInfo), recorded next to mapId so the companion can say
-- "Elwynn Forest" instead of "Map 1429". Nil when the client gives none (no API, an error, a secret or empty answer, or an
-- id that is not a map): the "#id" placeholder Names.MapName returns is never stored. A local reader, not Names: this file
-- must not depend on Names (it only needs the one call, and Names also caches and notifies). Capped at MAP_NAME_MAX bytes
-- (the shared schema allows 80 characters, and a string's character count, and its UTF-16 unit count, is never above its byte
-- count), cut on a UTF-8 boundary.
local MAP_NAME_MAX = 80

local function collectMapName(mapId)
  if type(mapId) ~= "number" or mapId < 1 or type(C_Map) ~= "table" or type(C_Map.GetMapInfo) ~= "function" then
    return nil
  end
  local ok, rawInfo = pcall(C_Map.GetMapInfo, mapId)
  local info = ok and Sanitize.SafeTable(rawInfo) or nil
  if not info then
    return nil
  end
  local nok, rawName = pcall(function()
    return info.name
  end)
  local name = nok and Sanitize.Public(rawName) or nil
  if type(name) ~= "string" or name == "" then
    return nil
  end
  if #name > MAP_NAME_MAX then
    local cut = MAP_NAME_MAX
    -- a continuation byte (10xxxxxx) at the cut means the character began earlier: drop the whole character
    while cut > 0 do
      local b = string_byte(name, cut + 1)
      if b and b >= 128 and b < 192 then
        cut = cut - 1
      else
        break
      end
    end
    name = string.sub(name, 1, cut)
    if name == "" then
      return nil
    end
  end
  return name
end

function Collect:Snapshot(opts)
  opts = Sanitize.SafeTable(opts) or {}

  -- Identity
  local playerName = "Unknown"
  local unitRealm = nil
  if type(UnitName) == "function" then
    local ok, rawName, rawRealm = pcall(UnitName, "player")
    if ok then
      local sName = Sanitize.SafeStr(rawName)
      if sName and sName ~= "" then playerName = sName end
      unitRealm = Sanitize.SafeStr(rawRealm)
    end
  end

  local realm = unitRealm
  if (not realm or realm == "") and type(GetRealmName) == "function" then
    local ok, rawRealm = pcall(GetRealmName)
    if ok then
      realm = Sanitize.SafeStr(rawRealm)
    end
  end
  if not realm or realm == "" then
    realm = "UnknownRealm"
  end

  local identity = collectIdentity()
  local level, raceId, classSlug, classId, faction =
    identity.level, identity.raceId, identity.classSlug, identity.classId, identity.faction

  -- Position via C_Map
  local mapId, posX, posY = 0, 0, 0
  if type(C_Map) == "table" and type(C_Map.GetBestMapForUnit) == "function" then
    local ok, rawMap = pcall(C_Map.GetBestMapForUnit, "player")
    local m = ok and Sanitize.SafeNum(rawMap) or nil
    if m and m >= 0 then
      mapId = math_floor(m)
      if type(C_Map.GetPlayerMapPosition) == "function" then
        local pok, rawPos = pcall(C_Map.GetPlayerMapPosition, mapId, "player")
        local posTbl = pok and Sanitize.SafeTable(rawPos) or nil
        if posTbl then
          if type(posTbl.GetXY) == "function" then
            local xyOk, rx, ry = pcall(posTbl.GetXY, posTbl)
            if xyOk then
              posX = clampCoord(rx)
              posY = clampCoord(ry)
            end
          else
            posX = clampCoord(posTbl.x)
            posY = clampCoord(posTbl.y)
          end
        end
      end
    end
  end

  -- Economy
  local copper = 0
  if type(GetMoney) == "function" then
    local ok, rawMoney = pcall(GetMoney)
    local c = ok and Sanitize.SafeNum(rawMoney) or nil
    if c and c >= 0 then
      copper = math_floor(c)
    end
  end

  local restedXp = 0
  local getRested = _G and _G.GetXPExhaustion
  if type(getRested) == "function" then
    local ok, rawRested = pcall(getRested)
    local r = ok and Sanitize.SafeNum(rawRested) or nil
    if r and r >= 0 then
      restedXp = math_floor(r)
    end
  end

  -- Experience in the current level (UnitXP / UnitXPMax): the route simulation starts its level-ups from here. 0 when the
  -- client gives no value (xpMax 0 makes the solver use its own curve). hasMount is left out on purpose: no mount-ownership
  -- API is verified for client 1.60.1 and a wrong true would stop the solver saving gold for the mount.
  local function readUnitNumber(fnName)
    local fn = _G and _G[fnName]
    if type(fn) ~= "function" then return 0 end
    local ok, raw = pcall(fn, "player")
    local n = ok and Sanitize.SafeNum(raw) or nil
    if n and n >= 0 then return math_floor(n) end
    return 0
  end
  local xp = readUnitNumber("UnitXP")
  local xpMax = readUnitNumber("UnitXPMax")

  -- Client Build
  local clientBuild = {
    version = "1.60.1",
    build = "0",
    date = "Unknown",
    interfaceNumber = 16001,
  }
  if type(GetBuildInfo) == "function" then
    local ok, ver, bld, dt, iface = pcall(GetBuildInfo)
    if ok then
      local sv = Sanitize.SafeStr(ver)
      local sb = Sanitize.SafeStr(bld)
      local sd = Sanitize.SafeStr(dt)
      local si = Sanitize.SafeNum(iface)
      if sv and sv ~= "" then clientBuild.version = sv end
      if sb and sb ~= "" then clientBuild.build = sb end
      if sd and sd ~= "" then clientBuild.date = sd end
      if si and si > 0 then clientBuild.interfaceNumber = math_floor(si) end
    end
  end

  local capturedAt = 0
  if type(time) == "function" then
    local ok, t = pcall(time)
    local n = ok and Sanitize.SafeNum(t) or nil
    if n and n >= 0 then capturedAt = math_floor(n) end
  end

  local knownFlightNodes = collectKnownFlightNodes(opts)
  local hearthZone, hearthCooldown = collectHearth()

  local canonicalName = Sanitize.CanonicalName(playerName, realm) or (playerName .. "-" .. realm)

  return {
    schemaVersion = 1,
    capturedAt = capturedAt,
    level = level,
    raceId = raceId,
    classId = classId,
    classSlug = classSlug,
    faction = faction,
    name = playerName,
    realm = realm,
    canonicalName = canonicalName,
    mapId = mapId,
    mapName = collectMapName(mapId),
    x = posX,
    y = posY,
    copper = copper,
    restedXp = restedXp,
    xp = xp,
    xpMax = xpMax,
    stats = collectPlayerStats(),
    equippedGear = collectEquippedGear(),
    bags = collectBags(),
    bank = collectBank(),
    hearthZone = hearthZone,
    hearthCooldown = hearthCooldown,
    questLog = collectQuestLog(),
    completedQuests = collectCompletedQuests(opts),
    knownFlightNodes = knownFlightNodes,
    professions = collectProfessions(),
    petState = self:PetState(),
    clientBuild = clientBuild,
  }
end

-- Equipment is inspected when the player opens Gear or changes an item.
-- Avoid re-reading hundreds of completed quests on inventory events.
function Collect:Inventory()
  local data = collectIdentity()
  data.equippedGear, data.unavailableSlots = collectEquippedGear()
  data.bags = collectBags()
  data.questLog = collectQuestLog()
  data.professions = collectProfessions()
  return data
end

-- Some clients have already released the world and inventory at logout.
-- Keep a whole, timestamped capture from this session rather than merging
-- old stats with a new journal. A naked character on a valid map is valid.
local function unloaded(snapshot)
  return not snapshot or ((snapshot.mapId or 0) == 0 and #(snapshot.equippedGear or {}) == 0
    and #(snapshot.bags or {}) == 0 and #(snapshot.completedQuests or {}) == 0)
end

function Collect:BeforeLeaving()
  local snap = self:Snapshot()
  if not unloaded(snap) then
    self.beforeLeave = snap
    self.beforeLeaveGear = nil
    local advisor = ns.Engine and ns.Engine.GearAdvisor
    if advisor and advisor.Export then
      local ok, scan = pcall(advisor.Export, snap)
      if ok then self.beforeLeaveGear = scan end
    end
  end
end

function Collect:AtLogout(lastPlan)
  local snap = self:Snapshot()
  if not unloaded(snap) then return snap end
  local best
  local function consider(prev)
    if unloaded(prev) or not prev.canonicalName or prev.canonicalName ~= snap.canonicalName
      or prev.level ~= snap.level or not prev.capturedAt or prev.capturedAt > snap.capturedAt then return end
    if not best or prev.capturedAt > best.capturedAt then best = prev end
  end
  consider(self.beforeLeave)
  consider(lastPlan)
  return best or snap
end

-- The part of a snapshot the planner needs to judge quests (who the character is, the ids in the quest log, the
-- completed quests): the same values Snapshot returns for those fields, without position, bags, gear, professions,
-- pet, flight nodes or quest objectives. The Shell's readiness report is built from this.
function Collect:Progress(opts)
  local identity = collectIdentity()
  return {
    level = identity.level,
    faction = identity.faction,
    raceId = identity.raceId,
    classId = identity.classId,
    classSlug = identity.classSlug,
    questLog = collectQuestLog(true),
    completedQuests = collectCompletedQuests(Sanitize.SafeTable(opts)),
  }
end

Collect.SECTION_KEYS = {
  "identity",
  "location",
  "economy",
  "gear",
  "bags",
  "bank",
  "quests",
  "travel",
  "professions",
  "pet",
  "pace",
}

-- What a section hash covers. A snapshot field is hashed only if a section carries it, and the sections carry only what
-- changes when the character does. The VOLATILE fields below change on every capture (the clock, the xp bar, the
-- hearthstone cooldown) or at nearly every kill; hashing them would make a delta of every capture, so they stay out of
-- every section (and out of the identity hash in particular) and travel in the delta's `volatile` table instead.
-- packages/shared-schema/src/character.ts keeps the same rule: a change there needs the same change here.
Collect.VOLATILE_FIELDS = { "capturedAt", "xp", "xpMax", "hearthZone", "hearthCooldown" }

function Collect.ExtractSections(snapshot)
  return {
    identity = {
      schemaVersion = snapshot.schemaVersion,
      name = snapshot.name,
      realm = snapshot.realm,
      level = snapshot.level,
      raceId = snapshot.raceId,
      classSlug = snapshot.classSlug,
      faction = snapshot.faction,
      clientBuild = snapshot.clientBuild,
    },
    -- mapName (the zone's localized name) is hashed with mapId: it changes only when the map does, so it is not volatile; and a
    -- delta that moves the character carries the new name with the new id (absent when the client gave none)
    location = {
      mapId = snapshot.mapId,
      mapName = snapshot.mapName,
      x = snapshot.x,
      y = snapshot.y,
    },
    economy = {
      copper = snapshot.copper,
      restedXp = snapshot.restedXp,
    },
    gear = snapshot.equippedGear or {},
    bags = snapshot.bags or {},
    bank = snapshot.bank or {},
    quests = {
      questLog = snapshot.questLog or {},
      completedQuests = snapshot.completedQuests or {},
    },
    travel = snapshot.knownFlightNodes or {},
    professions = snapshot.professions or {},
    pet = snapshot.petState,
    pace = snapshot.learnedPace,
  }
end

function Collect:ComputeSectionHashes(snapshot)
  local sections = Collect.ExtractSections(snapshot)
  local hashes = {}
  for _, key in ipairs(Collect.SECTION_KEYS) do
    local val = sections[key]
    if val == nil then
      hashes[key] = Collect.CRC32("undefined")
    else
      hashes[key] = Collect.CRC32(Collect.CanonicalSerialize(val))
    end
  end
  return hashes
end

function Collect:DeltaSnapshot(prevHashes, snapshot, opts)
  local snap = snapshot or self:Snapshot(opts)
  local base = Sanitize.SafeTable(prevHashes) or {}
  local nextHashes = self:ComputeSectionHashes(snap)
  local sections = Collect.ExtractSections(snap)
  local changedSections = {}
  local changedCount = 0
  local unchangedCount = 0

  for _, key in ipairs(Collect.SECTION_KEYS) do
    if base[key] ~= nextHashes[key] then
      changedSections[key] = sections[key]
      changedCount = changedCount + 1
    else
      unchangedCount = unchangedCount + 1
    end
  end

  local volatile = {}
  for _, key in ipairs(Collect.VOLATILE_FIELDS) do
    volatile[key] = snap[key]
  end

  return {
    baseHashes = base,
    nextHashes = nextHashes,
    changedSections = changedSections,
    changedCount = changedCount,
    unchangedCount = unchangedCount,
    volatile = volatile,
  }
end

return Collect
