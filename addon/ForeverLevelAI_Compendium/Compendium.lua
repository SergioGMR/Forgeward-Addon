-- Forever Leveling AI - LoadOnDemand Compendium Search & Query API (Lua 5.1)
-- Query layer over ForeverLevelAI_CompendiumData (GPL-3.0-or-later). Data is MIXED (see Meta.dataStatus): sourced records
-- carry no title (Blizzard text is not distributed): their labels are read from the client through the main addon's
-- name module (Core/Names.lua, reached as _G.ForeverLevelAI.Names) and read "Quest #<id>" until the client has the
-- title. Records marked synthetic=true are placeholders of the seed: they carry no text either (task 2.6c) and are
-- never looked up in the client (an invented id may collide with a real one), so they read "Kind #<id>" for good.
-- Quest lists prefer real records: a synthetic or template quest is left out when a real quest has the same zone id AND
-- the same level band (the main addon's Core/RealFirst.lua, rule 1), unless the caller passes includePlaceholders =
-- true; an exact id query always finds it. A dungeon quest (listed in a dungeon's questIds, or isDungeon) and a
-- class-chain quest (a class quest row points at it) are never left out, nor are their prerequisites (the closure over
-- prereqAll, prereqAny and breadcrumbs): an open-world quest does not replace them.
-- Items and dungeons are never excluded.
--
-- Quest bodies are LoadOnDemand, split by level band (task 2.8). The core addon (this one) holds QuestIndex[id] =
-- { band, level, zoneId, synthetic, template, isDungeon, isGroup, exclusiveGroup, prereq } for EVERY quest and QuestBands[band]
-- = { addon, count, minLevel, maxLevel }; the bodies sit in ForeverLevelAI_Compendium_Q<NN> sub-addons that write into
-- ForeverLevelAI_CompendiumData.Quests. GetQuest(id) loads the band of the id (once; a band that fails to load is
-- remembered and the quest reads as missing). Nothing here requires a band at load time. Every scan over "all quests"
-- walks the index, never the loaded part of the Quests table, and loads a band only for a quest it returns. Data without
-- QuestIndex (hand-built tables) keeps working: every body in Quests is then its own index entry.
local ADDON_NAME, ns = ...
ns = ns or {}

ForeverLevelAI_CompendiumData = ForeverLevelAI_CompendiumData or {}

-- Linked development installs share the ETL fixtures. Apply the same boundary
-- as the release packer before indexing, including later lazy band loads.
local excluded = {}
local function publish(data)
  if not data.Meta or data.Meta.dataStatus ~= "mixed" or _G.FLAI_TestMixedCatalog then return end
  for _, records in pairs(data) do
    if type(records) == "table" then
      for key, rec in pairs(records) do
        if type(rec) == "table" and rec.synthetic == true then
          if records == data.QuestIndex then
            local band = data.QuestBands[rec.band]
            band.count = band.count - 1
            excluded[key] = true
          end
          records[key] = nil
        end
      end
    end
  end
  data.SpecWeightsByClass = {}
  local meta = data.Meta
  meta.dataStatus, meta.datasetVersion = "sourced", "1.60.1-sourced.1"
  meta.dungeonCount, meta.raidCount, meta.questCount = 0, 0, 6047
  meta.recordCounts.synthetic = 0
end
publish(ForeverLevelAI_CompendiumData)
local function includeLibrary(data, main)
  if data.Meta and data.Meta.dataStatus == "sourced" and main and main.Catalog and main.Catalog.books then
    data.LibraryBooks = main.Catalog.books
  end
end
includeLibrary(ForeverLevelAI_CompendiumData, _G.ForeverLevelAI)

local Compendium = {
  _indexedDataRef = nil,
  _itemsById = {},
  _itemTrigrams = {},
  _itemLowerNames = {},
  _questsById = {},
  _questIndex = {},
  _hasIndex = false,
  _bandInfo = {},
  _bandState = {},
  _bandReason = {},
  _bandIds = nil,
  _zoneBands = nil,
  _exclusiveGroups = nil,
  _lazyMeta = nil,
  _dungeonsById = {},
  _dungeonsList = {},
  _recipesList = {},
  _raresList = {},
  _booksList = {},
  _cratesList = {},
  _specWeightsList = {},
  _inventedMaps = {},
  _zonesKnown = false,
  _questEvidence = nil,
  _exemptQuestIds = {},
}

local function isSecret(v)
  return issecretvalue and issecretvalue(v) or false
end

local function isSecretTbl(v)
  return issecrettable and issecrettable(v) or false
end

-- The main addon's name module, reached through its global namespace (set once the main addon has loaded; this
-- addon is load-on-demand, so it is looked up on every call). Without it labels degrade to a record's own text,
-- then to the id.
local function mainNames()
  local main = _G.ForeverLevelAI
  if type(main) == "table" and type(main.Names) == "table" then
    return main.Names
  end
  return nil
end

-- The main addon's real-data-first module (Core/RealFirst.lua); nil when the main addon is not loaded.
local function realFirst()
  local main = _G.ForeverLevelAI
  if type(main) == "table" and type(main.RealFirst) == "table" then
    return main.RealFirst
  end
  return nil
end

local OWN_TEXT_FIELD = {
  quest = "title", item = "name", npc = "name", dungeon = "name",
  recipe = "name", crate = "name", book = "title", spell = "abilityName",
}
local LABEL_PREFIX = {
  quest = "Quest #", item = "Item #", npc = "NPC #", dungeon = "Dungeon #",
  recipe = "Recipe #", crate = "Crate #", book = "Book #", spell = "Spell #",
}
local ID_FIELD = {
  quest = "id", item = "id", npc = "npcId", dungeon = "id",
  recipe = "id", crate = "id", book = "id", spell = "spellId",
}

-- The label of a record of kind quest / item / npc, and whether it is final (the client name or synthetic text).
-- opts.noRequest: look at what is available without requesting any load (used while matching a search over every
-- record, so a search never floods the client with requests). That holds for quests; for items the client's own
-- GetItemInfo / GetItemNameByID may still query the server for an item that is not cached.
local function recordName(kind, rec, opts)
  local Names = mainNames()
  if kind == "book" and rec.questId and Names and Names.QuestTitle then
    return Names.QuestTitle(rec.questId, opts)
  end
  if Names and type(Names.ForRecord) == "function" then
    return Names.ForRecord(kind, rec, nil, opts)
  end
  local own = rec[OWN_TEXT_FIELD[kind]]
  if type(own) == "string" and own ~= "" then
    return own, rec.synthetic == true
  end
  return LABEL_PREFIX[kind] .. tostring(rec[ID_FIELD[kind]] or "?"), false
end

local function questLabel(quest, opts)
  return (recordName("quest", quest, opts))
end

-- The place label of a map id. A real UiMap id is named by the client (through Names.MapName); the id of a Forever
-- isle (a zone the Zones table flags isForeverNew: its UiMap id is invented) is "Map #id" and never asked, and so is
-- every id when the Zones table is not loaded (nothing says which ids are real).
function Compendium:PlaceLabel(mapId)
  local id = tonumber(mapId)
  if not id or isSecret(mapId) then
    return ""
  end
  local Names = mainNames()
  if not Names then
    return "Map #" .. tostring(id)
  end
  if not self._zonesKnown or self._inventedMaps[id] or type(Names.MapName) ~= "function" then
    return Names.Label("map", id)
  end
  return (Names.MapName(id))
end

-- A record's zone text: its own zoneName if it has one, else the label of the map it stands on.
local function zoneLabel(self, rec, mapId)
  if type(rec.zoneName) == "string" and rec.zoneName ~= "" then
    return rec.zoneName
  end
  return self:PlaceLabel(mapId)
end

local function entranceMap(d)
  return type(d.entranceCoords) == "table" and d.entranceCoords.mapId or nil
end

-- A placeholder quest that a real quest of the SAME zone AND level band covers is left out of lists (RealFirst rule 1).
-- Only quests have a zone: items and dungeons are never excluded (nothing real is like-for-like with them today).
local function levelOfQuest(q) return tonumber(q.level) end
local function zoneOfQuest(q) return tonumber(q.zoneId) end

-- A dungeon quest or a class-chain quest is never covered by an open-world quest (RealFirst exemption). `q` is a quest
-- body or an index entry (an entry carries no id, so the id is passed).
local function isExemptQuest(self, q, id)
  return q.isDungeon == true or self._exemptQuestIds[tonumber(id) or tonumber(q.id) or -1] == true
end

-- The zones and level bands that real quests cover (RealFirst.Evidence over the index: every quest, loaded or not).
-- Built on the first use, not when the compendium loads: it walks every quest (about 100 ms in the test VM), and only a
-- quest list or a search needs it. nil without the main addon's RealFirst module.
local function questEvidence(self)
  if self._questEvidence == nil then
    local RF = realFirst()
    if not RF then
      return nil
    end
    local pool = {}
    for _, entry in pairs(self._questIndex) do
      if type(entry) == "table" then
        pool[#pool + 1] = entry
      end
    end
    self._questEvidence = RF.Evidence(pool, levelOfQuest, zoneOfQuest)
  end
  return self._questEvidence
end

local function isQuestCovered(self, rec, id)
  local RF = realFirst()
  local evidence = RF and questEvidence(self)
  if not evidence then
    return false
  end
  return RF.Covered(evidence, rec, levelOfQuest, zoneOfQuest, function(q)
    return isExemptQuest(self, q, id)
  end)
end

-- LoadOnDemand sub-addons ---------------------------------------------------------------------------------------------

local function addOnLoader()
  if type(C_AddOns) == "table" and type(C_AddOns.LoadAddOn) == "function" then
    return C_AddOns.LoadAddOn
  end
  if type(_G.LoadAddOn) == "function" then
    return _G.LoadAddOn
  end
  return nil
end

local function addOnIsLoaded(name)
  local fn = (type(C_AddOns) == "table" and C_AddOns.IsAddOnLoaded) or _G.IsAddOnLoaded
  if type(fn) ~= "function" then
    return false
  end
  local ok, loaded = pcall(fn, name)
  return ok and loaded == true
end

-- Loads one sub-addon, synchronously. True when it is loaded afterwards; otherwise false and a reason. Never raises.
local function loadAddOnNamed(name)
  local fn = addOnLoader()
  if not fn then
    return false, "NO_LOADER"
  end
  local ok, loaded, reason = pcall(fn, name)
  if not ok then
    return false, tostring(loaded)
  end
  if loaded == true or addOnIsLoaded(name) then
    return true, nil
  end
  return false, reason ~= nil and tostring(reason) or "LOAD_FAILED"
end

local function inCombat()
  if type(InCombatLockdown) ~= "function" then
    return false
  end
  local ok, res = pcall(InCombatLockdown)
  return ok and res == true
end

local function playerLevel()
  if type(UnitLevel) ~= "function" then
    return nil
  end
  local ok, level = pcall(UnitLevel, "player")
  if ok and not isSecret(level) then
    return tonumber(level)
  end
  return nil
end

-- A quest body of the merged Quests table, loading its band when the id is in the index and the band is not loaded.
local function lazyQuest(self, id)
  -- only a number is a quest id: a string key (Quests["301"]) is no quest and loads nothing, as in a plain table
  local n = type(id) == "number" and id or nil
  if not n or self._hasIndex ~= true then
    return nil
  end
  local body = rawget(self._questsById, n)
  if body ~= nil then
    return body
  end
  local entry = self._questIndex[n]
  if type(entry) ~= "table" then
    return nil
  end
  if not self:LoadBand(tonumber(entry.band) or 0) then
    return nil
  end
  return rawget(self._questsById, n)
end

local function safeLower(s)
  if isSecret(s) or type(s) ~= "string" then
    return ""
  end
  return strlower(s)
end

local function iterRecords(tbl)
  local list = {}
  if type(tbl) ~= "table" or isSecretTbl(tbl) then
    return list
  end
  for _, v in pairs(tbl) do
    if type(v) == "table" then
      tinsert(list, v)
    end
  end
  return list
end

local function addTrigrams(indexMap, id, lowerName)
  local n = strlen(lowerName)
  if n < 3 then
    if n > 0 then
      local bucket = indexMap[lowerName]
      if not bucket then
        bucket = {}
        indexMap[lowerName] = bucket
      end
      bucket[id] = true
    end
    return
  end
  local seen = {}
  for i = 1, n - 2 do
    local tri = strsub(lowerName, i, i + 2)
    if not seen[tri] then
      seen[tri] = true
      local bucket = indexMap[tri]
      if not bucket then
        bucket = {}
        indexMap[tri] = bucket
      end
      bucket[id] = true
    end
  end
end

function Compendium:RebuildIndex()
  local data = ForeverLevelAI_CompendiumData or {}
  self._indexedDataRef = data
  self._itemsById = {}
  self._itemTrigrams = {}
  self._itemLowerNames = {}
  self._questsById = {}
  self._questIndex = {}
  self._hasIndex = false
  self._bandInfo = {}
  self._bandState = {}
  self._bandReason = {}
  self._bandIds = nil
  self._zoneBands = nil
  self._exclusiveGroups = nil
  self._dungeonsById = {}
  self._dungeonsList = {}
  self._recipesList = {}
  self._raresList = {}
  self._booksList = {}
  self._cratesList = {}
  self._specWeightsList = {}
  self._inventedMaps = {}
  self._zonesKnown = false
  self._questEvidence = nil
  self._exemptQuestIds = {}

  -- Zones: the UiMap ids of the Forever isles are invented (isForeverNew); only with the table loaded can a map id
  -- be told apart from a real one.
  local zonesSrc = data.zones or data.Zones
  if type(zonesSrc) == "table" and not isSecretTbl(zonesSrc) then
    self._zonesKnown = true
    for _, zone in pairs(zonesSrc) do
      if type(zone) == "table" and zone.isForeverNew == true and tonumber(zone.mapId) then
        self._inventedMaps[tonumber(zone.mapId)] = true
      end
    end
  end

  -- Index Items (22k-scalable trigram index + O(1) ID lookup). The name index covers records that carry their own
  -- name (the synthetic seed); a sourced item has none and is found by id (a client name cannot be indexed ahead).
  local itemsSrc = data.items or data.Items
  if type(itemsSrc) == "table" then
    for k, item in pairs(itemsSrc) do
      if type(item) == "table" then
        local id = tonumber(item.id) or tonumber(k)
        if id then
          self._itemsById[id] = item
          local lname = safeLower(item.name or "")
          self._itemLowerNames[id] = lname
          addTrigrams(self._itemTrigrams, id, lname)
        end
      end
    end
  end

  -- Quests. Generated data: the core holds QuestIndex (every quest) and QuestBands (the sub-addons); the bodies arrive
  -- band by band into data.Quests, which is used as it is (a live view, not a copy) and completes itself on a lookup.
  -- Hand-built data without an index: every body in the table is indexed here, and is its own index entry.
  local questsSrc = data.quests or data.Quests
  local indexSrc = data.QuestIndex
  if type(indexSrc) == "table" and not isSecretTbl(indexSrc) then
    self._hasIndex = true
    self._questIndex = indexSrc
    if type(data.Quests) ~= "table" then
      data.Quests = {}
    end
    self._questsById = data.Quests
    if type(data.QuestBands) == "table" then
      for band, info in pairs(data.QuestBands) do
        if type(info) == "table" and type(info.addon) == "string" and tonumber(band) then
          self._bandInfo[tonumber(band)] = info
        end
      end
    end
    if getmetatable(self._questsById) == nil then
      self._lazyMeta = {
        __index = function(_, id)
          return lazyQuest(Compendium, id)
        end,
      }
      setmetatable(self._questsById, self._lazyMeta)
    end
  elseif type(questsSrc) == "table" then
    for k, quest in pairs(questsSrc) do
      if type(quest) == "table" then
        local id = tonumber(quest.id) or tonumber(k)
        if id then
          self._questsById[id] = quest
          self._questIndex[id] = quest
        end
      end
    end
  end

  -- Index Dungeons (35 WoW Forever dungeons + raids)
  local function indexDungeonTable(tbl)
    if type(tbl) ~= "table" then return end
    for k, dng in pairs(tbl) do
      if type(dng) == "table" then
        local id = tonumber(dng.id) or tonumber(k)
        if id then
          self._dungeonsById[id] = dng
        end
        tinsert(self._dungeonsList, dng)
      end
    end
  end
  indexDungeonTable(data.dungeons or data.Dungeons)
  indexDungeonTable(data.raids or data.Raids)
  if #self._dungeonsList > 0 then
    table.sort(self._dungeonsList, function(a, b)
      local la = tonumber(a.minLevel) or 0
      local lb = tonumber(b.minLevel) or 0
      if la ~= lb then
        return la < lb
      end
      local na, nb = safeLower(a.name or ""), safeLower(b.name or "")
      if na ~= nb then
        return na < nb
      end
      return (tonumber(a.id) or 0) < (tonumber(b.id) or 0)
    end)
  end

  -- Quests rule 1 must not leave out: those a dungeon or raid lists, those a class quest row points at and those
  -- flagged isDungeon (the seeds), and everything they need (their prerequisites, below).
  local exemptSeeds = {}
  for _, dng in ipairs(self._dungeonsList) do
    if type(dng.questIds) == "table" then
      for _, qid in ipairs(dng.questIds) do
        if tonumber(qid) then
          exemptSeeds[#exemptSeeds + 1] = tonumber(qid)
        end
      end
    end
  end
  for _, cq in ipairs(iterRecords(data.classQuests or data.ClassQuests)) do
    if tonumber(cq.questId) then
      exemptSeeds[#exemptSeeds + 1] = tonumber(cq.questId)
    end
  end
  -- one pass over the index: the quests flagged isDungeon are seeds, and the quests with a prereq list (kept only on the
  -- quests the exemption closure can reach) are the closure's nodes
  local closureNodes = {}
  for id, entry in pairs(self._questIndex) do
    if type(entry) == "table" then
      if entry.isDungeon == true then
        exemptSeeds[#exemptSeeds + 1] = id
      end
      if self._hasIndex and type(entry.prereq) == "table" then
        closureNodes[#closureNodes + 1] = { id = id, prereqAll = entry.prereq }
      end
    end
  end
  for _, id in ipairs(exemptSeeds) do
    self._exemptQuestIds[id] = true
  end

  -- The exemption closure: the prerequisites of an exempt quest are exempt too (a dungeon's key chain is part of the
  -- dungeon). With the generated index it is exact for the GENERATED data only: the ETL keeps `prereq` on the quests
  -- its own closure reaches (seeds: dungeon and raid questIds, class quests, isDungeon), so a seed added at runtime
  -- (a questId a caller puts into a dungeon after the data loaded) is exempt but its prerequisites are not followed. It follows the prereq list of an index entry (kept only on the quests the closure can reach), or, for
  -- hand-built data without an index, the prerequisite fields of the bodies. (The evidence for "real data first" is
  -- built on first use, see questEvidence.)
  local RF = realFirst()
  if RF then
    if not self._hasIndex then
      for _, body in pairs(self._questsById) do
        closureNodes[#closureNodes + 1] = body
      end
    end
    self._exemptQuestIds = RF.ExemptClosure(closureNodes, exemptSeeds)
  end

  -- Index DungeonBosses by dungeonId (for ETL-normalized boss records)
  self._bossesByDungeonId = {}
  local bossesSrc = data.dungeonBosses or data.DungeonBosses
  if type(bossesSrc) == "table" then
    for _, boss in pairs(bossesSrc) do
      if type(boss) == "table" and boss.dungeonId then
        local did = tonumber(boss.dungeonId)
        if did then
          self._bossesByDungeonId[did] = self._bossesByDungeonId[did] or {}
          tinsert(self._bossesByDungeonId[did], boss)
        end
      end
    end
    for _, list in pairs(self._bossesByDungeonId) do
      table.sort(list, function(a, b)
        return (tonumber(a.order) or 0) < (tonumber(b.order) or 0)
      end)
    end
  end

  -- Index Profession Recipes (supports flat data.recipes/data.Recipes or nested data.professions)
  local recipesSrc = data.recipes or data.Recipes
  local profsSrc = data.professions or data.Professions
  if type(recipesSrc) == "table" then
    for _, rec in ipairs(iterRecords(recipesSrc)) do
      tinsert(self._recipesList, rec)
    end
  elseif type(profsSrc) == "table" then
    if type(profsSrc.recipes) == "table" then
      for _, rec in ipairs(iterRecords(profsSrc.recipes)) do
        tinsert(self._recipesList, rec)
      end
    else
      for profName, profTbl in pairs(profsSrc) do
        if type(profTbl) == "table" then
          local list = type(profTbl.recipes) == "table" and profTbl.recipes or profTbl
          for _, rec in ipairs(iterRecords(list)) do
            if not rec.profession and type(profName) == "string" then
              rec.profession = profName
            end
            tinsert(self._recipesList, rec)
          end
        end
      end
    end
  end

  -- Index Rares & Library Books
  local raresSrc = data.rares or data.RareMobs or (type(data.booksAndRares) == "table" and data.booksAndRares.rares)
  self._raresList = iterRecords(raresSrc)

  local booksSrc = data.books
    or data.libraryBooks
    or data.LibraryBooks
    or (type(data.booksAndRares) == "table" and (data.booksAndRares.books or data.booksAndRares.libraryBooks))
  self._booksList = iterRecords(booksSrc)
  table.sort(self._booksList, function(a,b) return a.id < b.id end)

  -- Index Waylaid Crates
  local cratesSrc = data.waylaidCrates
    or data.WaylaidCrates
    or data.crates
    or (type(data.economy) == "table" and (data.economy.waylaidCrates or data.economy.crates))
  self._cratesList = iterRecords(cratesSrc)

  -- Index Spec Weights
  local weightsSrc = data.specWeights or data.SpecWeights
  self._specWeightsList = iterRecords(weightsSrc)
end

function Compendium:EnsureIndexed()
  if self._indexedDataRef ~= ForeverLevelAI_CompendiumData then
    self:RebuildIndex()
  end
end

function Compendium:GetItem(itemId)
  self:EnsureIndexed()
  local id = tonumber(itemId)
  if not id then return nil end
  return self._itemsById[id]
end

function Compendium:SearchItems(query, opts)
  self:EnsureIndexed()
  opts = opts or {}
  local q = safeLower(strtrim(query or ""))
  local limit = tonumber(opts.limit) or 50
  local minQuality = tonumber(opts.minQuality)
  local slotFilter = opts.slot and safeLower(opts.slot) or nil
  local minLevel = tonumber(opts.minLevel)
  local maxLevel = tonumber(opts.maxLevel)

  local results = {}

  local function matchesFilter(item, lname, byId)
    if not byId and q ~= "" and not strfind(lname, q, 1, true) then
      return false
    end
    if minQuality and (tonumber(item.quality) or 0) < minQuality then
      return false
    end
    if slotFilter and safeLower(item.slot or "") ~= slotFilter then
      return false
    end
    local req = tonumber(item.requiredLevel) or 0
    if minLevel and req < minLevel then
      return false
    end
    if maxLevel and req > maxLevel then
      return false
    end
    return true
  end

  -- Fast path: numeric ID lookup ("123" or "#123"). A sourced item has no name to match, so an id match skips the name test.
  local numQ = tonumber(strmatch(q, "^#?(%d+)$") or "")
  if numQ and self._itemsById[numQ] then
    local item = self._itemsById[numQ]
    if matchesFilter(item, self._itemLowerNames[numQ] or "", true) then
      tinsert(results, item)
      return results
    end
  end

  -- Trigram intersection for 3+ char queries (scales cleanly to 22k+ items)
  if strlen(q) >= 3 then
    local smallestBucket = nil
    local smallestCount = nil
    local tris = {}
    for i = 1, strlen(q) - 2 do
      local tri = strsub(q, i, i + 2)
      local bucket = self._itemTrigrams[tri]
      if not bucket then
        return results
      end
      tinsert(tris, bucket)
      local cnt = 0
      for _ in pairs(bucket) do
        cnt = cnt + 1
        if smallestCount and cnt >= smallestCount then
          break
        end
      end
      if not smallestCount or cnt < smallestCount then
        smallestCount = cnt
        smallestBucket = bucket
      end
    end

    if smallestBucket then
      for id in pairs(smallestBucket) do
        local inAll = true
        for _, b in ipairs(tris) do
          if not b[id] then
            inAll = false
            break
          end
        end
        if inAll then
          local item = self._itemsById[id]
          local lname = self._itemLowerNames[id] or ""
          if item and matchesFilter(item, lname) then
            tinsert(results, item)
            if #results >= limit then
              break
            end
          end
        end
      end
    end
  else
    for id, item in pairs(self._itemsById) do
      local lname = self._itemLowerNames[id] or ""
      if matchesFilter(item, lname) then
        tinsert(results, item)
        if #results >= limit then
          break
        end
      end
    end
  end

  table.sort(results, function(a, b)
    local qa = tonumber(a.quality) or 0
    local qb = tonumber(b.quality) or 0
    if qa ~= qb then
      return qa > qb
    end
    return (tonumber(a.id) or 0) < (tonumber(b.id) or 0)
  end)

  return results
end

-- A dungeon by id (a number or a numeric string) or by its label ("Dungeon #1", or its own name). There is no slug:
-- a slug spells a Blizzard name and the data carries none.
function Compendium:GetDungeon(idOrLabel)
  self:EnsureIndexed()
  local idOrSlug = idOrLabel
  if type(idOrSlug) == "number" then
    return self._dungeonsById[idOrSlug]
  end
  if type(idOrSlug) == "string" then
    local num = tonumber(idOrSlug)
    if num and self._dungeonsById[num] then
      return self._dungeonsById[num]
    end
    local key = safeLower(idOrSlug)
    for _, d in ipairs(self._dungeonsList) do
      if safeLower((recordName("dungeon", d))) == key then
        return d
      end
    end
  end
  return nil
end

function Compendium:ListDungeons(opts)
  self:EnsureIndexed()
  opts = opts or {}
  local out = {}
  local q = opts.query and safeLower(opts.query) or nil
  local lvl = tonumber(opts.level)
  for _, d in ipairs(self._dungeonsList) do
    local ok = true
    if opts.isForeverNew ~= nil and (not not d.isForeverNew) ~= opts.isForeverNew then
      ok = false
    end
    if ok and opts.partySize and (tonumber(d.partySize) or 5) ~= opts.partySize then
      ok = false
    end
    if ok and lvl then
      local minL = tonumber(d.minLevel) or 1
      local maxL = tonumber(d.maxLevel) or 60
      if lvl < minL or lvl > maxL then
        ok = false
      end
    end
    if ok and q and q ~= "" then
      local nameL = safeLower((recordName("dungeon", d)))
      local zoneL = safeLower(zoneLabel(self, d, entranceMap(d)))
      if not strfind(nameL, q, 1, true) and not strfind(zoneL, q, 1, true) then
        ok = false
      end
    end
    if ok then
      tinsert(out, d)
    end
  end
  return out
end

function Compendium:GetDungeonBossLoot(idOrSlug)
  self:EnsureIndexed()
  local dng = self:GetDungeon(idOrSlug)
  if not dng then return {} end
  local entries = {}
  local bossList = type(dng.bosses) == "table" and dng.bosses
    or (self._bossesByDungeonId and dng.id and self._bossesByDungeonId[tonumber(dng.id)])
  if type(bossList) == "table" then
    for _, boss in ipairs(bossList) do
      if type(boss) == "table" then
        local drops = {}
        if type(boss.drops) == "table" then
          for _, dropEntry in ipairs(boss.drops) do
            local itemId = type(dropEntry) == "table" and dropEntry.itemId or dropEntry
            if itemId then
              local item = self:GetItem(itemId)
              -- an item the data lacks: a synthetic dungeon's id is never asked of the client
              tinsert(drops, item or { id = itemId, name = (recordName("item", { id = itemId, synthetic = dng.synthetic })) })
            end
          end
        end
        tinsert(entries, {
          boss = (boss.name == nil and boss.npcId == nil) and "Unknown Boss" or (recordName("npc", boss)),
          drops = drops,
        })
      end
    end
  end
  return entries
end

-- The DungeonBosses of a dungeon (DungeonBossRecord: dungeonId, order, drops = { { itemId, dropRate } }),
-- in kill order. This is where boss loot lives; a dungeon record carries no drop list of its own.
function Compendium:GetDungeonBosses(idOrSlug)
  self:EnsureIndexed()
  local dng = self:GetDungeon(idOrSlug)
  local id = dng and tonumber(dng.id)
  local list = id and self._bossesByDungeonId and self._bossesByDungeonId[id]
  local out = {}
  if type(list) == "table" then
    for _, boss in ipairs(list) do
      tinsert(out, boss)
    end
  end
  return out
end

-- A quest body by id. With the generated data the band that holds it is loaded first (once; see LoadBand). nil for an
-- id the data does not know, and for a quest whose band did not load.
function Compendium:GetQuest(questId)
  self:EnsureIndexed()
  local id = tonumber(questId)
  if not id then return nil end
  local body = rawget(self._questsById, id)
  if body ~= nil or not self._hasIndex then
    return body
  end
  return lazyQuest(self, id) -- id is a number here (tonumber above)
end

-- What the index says of a quest, without loading its band: { band, level, zoneId, synthetic, template, isDungeon, isGroup,
-- exclusiveGroup, prereq }, fields absent when they do not apply. The entry has no id (it is the key) and no body field;
-- for hand-built data without an index it is the body itself. Do not modify it.
function Compendium:GetQuestInfo(questId)
  self:EnsureIndexed()
  local id = tonumber(questId)
  if not id then return nil end
  local entry = self._questIndex[id]
  if type(entry) == "table" then
    return entry
  end
  return nil
end

-- The real-first evidence (set of "zone:band" keys of the real quests), built on first use. For tests and tools.
function Compendium:QuestEvidence()
  self:EnsureIndexed()
  return questEvidence(self)
end

-- True when the quest is exempt from the real-first rule (a dungeon quest, or one a dungeon or a class chain needs: see
-- isExemptQuest). For a caller that applies RealFirst.Covered to quests itself (Engine/Episodes.lua), so it agrees with
-- SearchQuests. Never loads a band.
function Compendium:IsQuestExempt(questId)
  self:EnsureIndexed()
  local id = tonumber(questId)
  if not id then return false end
  if self._exemptQuestIds[id] == true then return true end
  local entry = self._questIndex[id]
  return type(entry) == "table" and entry.isDungeon == true
end

-- True when the data holds the quest (the index knows it, or it is loaded). Never loads a band.
function Compendium:HasQuest(questId)
  return self:GetQuestInfo(questId) ~= nil
end

-- Quest bands ---------------------------------------------------------------------------------------------------------

-- The band a level falls in (from the generated QuestBands), clamped to the first and last band; nil without bands or
-- for a level that is not a number.
function Compendium:BandForLevel(level)
  self:EnsureIndexed()
  local lvl = tonumber(level)
  if not lvl or isSecret(level) then
    return nil
  end
  local lowBand, lowMin, highBand, highMax
  for band, info in pairs(self._bandInfo) do
    local lo, hi = tonumber(info.minLevel), tonumber(info.maxLevel)
    if lo and hi then
      if lvl >= lo and lvl <= hi then
        return band
      end
      if not lowMin or lo < lowMin then
        lowBand, lowMin = band, lo
      end
      if not highMax or hi > highMax then
        highBand, highMax = band, hi
      end
    end
  end
  if lowMin and lvl < lowMin then
    return lowBand
  end
  if highMax and lvl > highMax then
    return highBand
  end
  return nil
end

function Compendium:IsBandLoaded(band)
  self:EnsureIndexed()
  return self._bandState[tonumber(band)] == "loaded"
end

-- { [band] = "loaded" | "failed" | "loading" } for the bands asked for so far; a band not in the table was never asked.
function Compendium:GetBandStatus()
  self:EnsureIndexed()
  local out = {}
  for band, state in pairs(self._bandState) do
    out[band] = state
  end
  return out
end

-- Loads the sub-addon of a band, synchronously, once. True when the band is loaded afterwards. A failure (the client
-- refused, the addon is disabled or missing) is remembered for the session and not retried by itself: the quests of
-- that band read as missing. ResetBandFailures() allows a new attempt.
function Compendium:LoadBand(band)
  self:EnsureIndexed()
  local b = tonumber(band)
  local info = b and self._bandInfo[b]
  if not info then
    return false
  end
  local state = self._bandState[b]
  if state == "loaded" then
    return true
  end
  if state == "loading" or state == "failed" then
    return false
  end
  self._bandState[b] = "loading"
  local ok, reason = loadAddOnNamed(info.addon)
  if ok then
    for id in pairs(excluded) do self._questsById[id] = nil end
  end
  self._bandState[b] = ok and "loaded" or "failed"
  self._bandReason[b] = reason
  return ok
end

-- The bands that failed to load: { { band, addon, minLevel, maxLevel, reason } }, in band order. The reason is what the
-- client answered (DISABLED, MISSING, ...) or the error text.
function Compendium:GetBandFailures()
  self:EnsureIndexed()
  local out = {}
  for band, state in pairs(self._bandState) do
    if state == "failed" then
      local info = self._bandInfo[band] or {}
      out[#out + 1] = {
        band = band,
        addon = info.addon,
        minLevel = info.minLevel,
        maxLevel = info.maxLevel,
        reason = self._bandReason[band],
      }
    end
  end
  table.sort(out, function(a, b)
    return a.band < b.band
  end)
  return out
end

function Compendium:ResetBandFailures()
  self:EnsureIndexed()
  for band, state in pairs(self._bandState) do
    if state == "failed" then
      self._bandState[band] = nil
      self._bandReason[band] = nil
    end
  end
end

-- Loads the level bands 1..n from `first` to `last` (band numbers; the misc band 0 is never part of a range). Returns
-- ok (every band that exists is loaded) and the list of bands that did not load.
local function ensureBandRange(self, first, last)
  local failed = {}
  for band = math.max(1, first), last do
    if self._bandInfo[band] and not self:LoadBand(band) then
      failed[#failed + 1] = band
    end
  end
  return #failed == 0, failed
end

-- Loads the bands that cover the levels minLevel..maxLevel (maxLevel defaults to minLevel). Returns ok and the failed bands.
function Compendium:EnsureBands(minLevel, maxLevel)
  self:EnsureIndexed()
  local lo = tonumber(minLevel)
  if not lo then
    return true, {}
  end
  local hi = tonumber(maxLevel) or lo
  if hi < lo then
    lo, hi = hi, lo
  end
  local first, last = self:BandForLevel(lo), self:BandForLevel(hi)
  if not first or not last then
    return true, {}
  end
  return ensureBandRange(self, first, last)
end

-- Loads the bands that hold quests of a zone (by the index). Returns ok and the failed bands.
function Compendium:EnsureQuestsForZone(zoneId)
  self:EnsureIndexed()
  local zone = tonumber(zoneId)
  if not zone or not self._hasIndex then
    return true, {}
  end
  if not self._zoneBands then
    local byZone = {}
    for _, entry in pairs(self._questIndex) do
      local z = type(entry) == "table" and tonumber(entry.zoneId)
      if z then
        local set = byZone[z]
        if not set then
          set = {}
          byZone[z] = set
        end
        set[tonumber(entry.band) or 0] = true
      end
    end
    self._zoneBands = byZone
  end
  local wanted = {}
  for band in pairs(self._zoneBands[zone] or {}) do
    wanted[#wanted + 1] = band
  end
  table.sort(wanted)
  local failed = {}
  for _, band in ipairs(wanted) do
    if not self:LoadBand(band) then
      failed[#failed + 1] = band
    end
  end
  return #failed == 0, failed
end

-- Loads every band, the misc one included: for a caller that really needs the whole quest table.
function Compendium:EnsureAllBands()
  self:EnsureIndexed()
  local bands = {}
  for band in pairs(self._bandInfo) do
    bands[#bands + 1] = band
  end
  table.sort(bands)
  local failed = {}
  for _, band in ipairs(bands) do
    if not self:LoadBand(band) then
      failed[#failed + 1] = band
    end
  end
  return #failed == 0, failed
end

-- The default preload: the player's band and the one above it (a character moves up, not down). At the last band
-- that is only the last band. Never in combat (a band is a few hundred KB of Lua to
-- parse: a hitch the player would feel); returns false, {}, "combat" then, so the caller can try again later. GetQuest
-- is not subject to this: a quest somebody asked for is loaded whenever it is asked for.
function Compendium:PreloadForPlayer(level)
  self:EnsureIndexed()
  if inCombat() then
    return false, {}, "combat"
  end
  local band = self:BandForLevel(level or playerLevel())
  if not band then
    return true, {}
  end
  return ensureBandRange(self, band, band + 1)
end

-- The quest bodies of an exclusive group, from the index: only the bands that hold a member are loaded (and only when
-- a quest of that group is being evaluated: Engine/Graph.lua, IsEligible, asks through opts.exclusiveMembers). Without
-- this the check would scan the quest table, which sees only the loaded bands.
function Compendium:GetExclusiveGroupMembers(group)
  self:EnsureIndexed()
  local out = {}
  local g = tonumber(group)
  if not g then
    return out
  end
  if not self._exclusiveGroups then
    local byGroup = {}
    for id, entry in pairs(self._questIndex) do
      local eg = type(entry) == "table" and tonumber(entry.exclusiveGroup)
      if eg then
        local list = byGroup[eg]
        if not list then
          list = {}
          byGroup[eg] = list
        end
        list[#list + 1] = id
      end
    end
    for _, list in pairs(byGroup) do
      table.sort(list)
    end
    self._exclusiveGroups = byGroup
  end
  for _, id in ipairs(self._exclusiveGroups[g] or {}) do
    local quest = self:GetQuest(id)
    if quest then
      out[#out + 1] = quest
    end
  end
  return out
end

-- The merged quest table (id -> body) for a consumer that reads it as a table: a lookup of an id of an unloaded band
-- loads the band. It loads nothing by itself, and a scan over it (pairs, next) sees only the bands loaded so far: a
-- consumer that really needs every quest calls EnsureAllBands() first (a static test checks that nothing iterates it
-- without), and the one scan the addon needs, the exclusive-group check, uses GetExclusiveGroupMembers.
function Compendium:QuestTable()
  self:EnsureIndexed()
  local data = ForeverLevelAI_CompendiumData or {}
  if self._hasIndex then
    return self._questsById
  end
  return data.quests or data.Quests or {}
end

function Compendium:GetDungeonQuests(idOrSlug)
  self:EnsureIndexed()
  local dng = self:GetDungeon(idOrSlug)
  if not dng or type(dng.questIds) ~= "table" then return {} end
  local out = {}
  for _, qid in ipairs(dng.questIds) do
    local q = self:GetQuest(qid)
    if q then
      tinsert(out, q)
    else
      tinsert(out, { id = qid, title = (recordName("quest", { id = qid, synthetic = dng.synthetic })) })
    end
  end
  return out
end

-- The band numbers present in the index, nearest the player's band first (ties: the lower band), the misc band 0 last.
local function bandVisitOrder(self)
  if not self._bandIds then
    local lists = {}
    for id, entry in pairs(self._questIndex) do
      local band = (type(entry) == "table" and tonumber(entry.band)) or 0
      local list = lists[band]
      if not list then
        list = {}
        lists[band] = list
      end
      list[#list + 1] = id
    end
    for _, list in pairs(lists) do
      table.sort(list)
    end
    self._bandIds = lists
  end
  local bands = {}
  for band in pairs(self._bandIds) do
    bands[#bands + 1] = band
  end
  local near = Compendium:BandForLevel(playerLevel())
  table.sort(bands, function(a, b)
    if a == 0 or b == 0 then
      return a ~= 0
    end
    if near then
      local da, db = math.abs(a - near), math.abs(b - near)
      if da ~= db then
        return da < db
      end
    end
    return a < b
  end)
  return bands
end

function Compendium:SearchQuests(query, opts)
  self:EnsureIndexed()
  opts = opts or {}
  local q = safeLower(strtrim(query or ""))
  local limit = tonumber(opts.limit) or 50
  local out = {}
  -- An id ("#123" or "123") matches that quest exactly, whether or not its name has loaded; GetQuest loads its band.
  local idQ = strmatch(q, "^#?(%d+)$")
  if idQ then
    local byId = self:GetQuest(tonumber(idQ))
    if byId then
      tinsert(out, byId)
      return out
    end
  end
  -- A name match can only see a title that is already synthetic text, cached or readable from the client right
  -- now (noRequest: a search does not ask the client to load thousands of titles). A sourced quest whose title
  -- the client has not loaded yet is findable by id only; "Quest #<id>" text still matches its id label.
  -- The scan walks the INDEX (every quest, whichever bands are loaded), the bands nearest the player first, and loads
  -- a band only for a quest it returns, so a query that fills its limit from one band loads one band.
  local scratch = {}
  for _, band in ipairs(bandVisitOrder(self)) do
    for _, id in ipairs(self._bandIds[band]) do
      local entry = self._questIndex[id]
      if opts.includePlaceholders or not isQuestCovered(self, entry, id) then
        local rec = rawget(self._questsById, id)
        if rec == nil then
          rec = entry
          if self._hasIndex then
            -- an index entry has no id (it is the key) and no text: the label needs the id and the synthetic flag
            scratch.id, scratch.synthetic, scratch.template = id, entry.synthetic, entry.template
            rec = scratch
          end
        end
        local titleL = safeLower(questLabel(rec, { noRequest = true }))
        if q == "" or strfind(titleL, q, 1, true) then
          local quest = self:GetQuest(id)
          if quest then
            tinsert(out, quest)
            if #out >= limit then
              return out
            end
          end
        end
      end
    end
  end
  return out
end

function Compendium:GetProfessionRecipes(profession, opts)
  self:EnsureIndexed()
  opts = opts or {}
  local profL = profession and safeLower(profession) or nil
  local q = opts.query and safeLower(opts.query) or nil
  local minSkill = tonumber(opts.minSkill)
  local maxSkill = tonumber(opts.maxSkill)
  local limit = tonumber(opts.limit) or 100
  local out = {}
  for _, rec in ipairs(self._recipesList) do
    local ok = true
    if profL and profL ~= "" and safeLower(rec.profession or "") ~= profL then
      ok = false
    end
    if ok and q and q ~= "" and not strfind(safeLower((recordName("recipe", rec))), q, 1, true) then
      ok = false
    end
    local req = tonumber(rec.requiredSkill) or 0
    if ok and minSkill and req < minSkill then ok = false end
    if ok and maxSkill and req > maxSkill then ok = false end
    if ok then
      tinsert(out, rec)
      if #out >= limit then break end
    end
  end
  return out
end

function Compendium:SearchRecipes(query, opts)
  opts = opts or {}
  opts.query = query
  return self:GetProfessionRecipes(opts.profession, opts)
end

function Compendium:GetClassQuests(classSlug)
  self:EnsureIndexed()
  local data = ForeverLevelAI_CompendiumData or {}
  local key = safeLower(classSlug or "")
  if type(data.classes) == "table" and type(data.classes[key]) == "table" then
    return iterRecords(data.classes[key].quests)
  end
  local cqSrc = data.classQuests or data.ClassQuests
  if type(cqSrc) == "table" then
    local out = {}
    for _, q in ipairs(iterRecords(cqSrc)) do
      if key == "" or safeLower(q.classSlug or "") == key then
        tinsert(out, q)
      end
    end
    return out
  end
  return {}
end

function Compendium:GetClassTrainers(classSlug)
  self:EnsureIndexed()
  local data = ForeverLevelAI_CompendiumData or {}
  local key = safeLower(classSlug or "")
  if type(data.classes) == "table" and type(data.classes[key]) == "table" then
    return iterRecords(data.classes[key].trainers)
  end
  local trSrc = data.trainers or data.TrainerSpells
  if type(trSrc) == "table" then
    local out = {}
    for _, tr in ipairs(iterRecords(trSrc)) do
      if key == "" or safeLower(tr.classSlug or "") == key then
        tinsert(out, tr)
      end
    end
    return out
  end
  return {}
end

-- Hunter pet abilities: the HunterPetAbilities table of the generated data (HunterPetAbilityRecord in
-- shared-schema). A record names its ability in abilityName and the beast that teaches it in beastName.
function Compendium:GetPetAbilities(query)
  self:EnsureIndexed()
  local data = ForeverLevelAI_CompendiumData or {}
  local q = safeLower(strtrim(query or ""))
  local out = {}
  for _, ab in ipairs(iterRecords(data.HunterPetAbilities)) do
    -- no spell or beast text on the seed: "Spell #<spellId>" and "NPC #<beastNpcId>" (never asked of the client)
    local nL = safeLower((recordName("spell", ab)))
    local bL = safeLower((recordName("npc", { name = ab.beastName, npcId = ab.beastNpcId, synthetic = ab.synthetic })))
    if q == "" or strfind(nL, q, 1, true) or strfind(bL, q, 1, true) then
      tinsert(out, ab)
    end
  end
  table.sort(out, function(a, b)
    return (tonumber(a.id) or 0) < (tonumber(b.id) or 0)
  end)
  return out
end

function Compendium:GetRares(opts)
  self:EnsureIndexed()
  opts = opts or {}
  local zoneQ = opts.zone and safeLower(opts.zone) or nil
  local mapId = tonumber(opts.mapId)
  local q = opts.query and safeLower(opts.query) or nil
  local out = {}
  for _, rare in ipairs(self._raresList) do
    local ok = true
    if zoneQ and zoneQ ~= "" and not strfind(safeLower(zoneLabel(self, rare, rare.mapId)), zoneQ, 1, true) then
      ok = false
    end
    if ok and mapId and tonumber(rare.mapId) ~= mapId then
      ok = false
    end
    if ok and q and q ~= "" and not strfind(safeLower((recordName("npc", rare, { noRequest = true }))), q, 1, true) then
      ok = false
    end
    if ok then
      tinsert(out, rare)
    end
  end
  return out
end

function Compendium:GetLibraryBooks(opts)
  self:EnsureIndexed()
  opts = opts or {}
  local zoneQ = opts.zone and safeLower(opts.zone) or nil
  local q = opts.query and safeLower(opts.query) or nil
  local out = {}
  for _, book in ipairs(self._booksList) do
    local ok = true
    local coordsMap = type(book.coords) == "table" and book.coords.mapId or nil
    if zoneQ and zoneQ ~= "" and not strfind(safeLower(zoneLabel(self, book, coordsMap)), zoneQ, 1, true) then
      ok = false
    end
    if ok and q and q ~= "" and q ~= "#" .. tostring(book.id) and q ~= "#" .. tostring(book.itemId)
      and not strfind(safeLower((recordName("book", book, {noRequest=true}))), q, 1, true) then
      ok = false
    end
    if ok then
      tinsert(out, book)
    end
  end
  return out
end

function Compendium:GetWaylaidCrates(opts)
  self:EnsureIndexed()
  opts = opts or {}
  local facL = opts.faction and safeLower(opts.faction) or nil
  local tier = tonumber(opts.tier)
  local q = opts.query and safeLower(opts.query) or nil
  local out = {}
  for _, crate in ipairs(self._cratesList) do
    local ok = true
    if facL and facL ~= "" and safeLower(crate.turnInFaction or "") ~= facL then
      ok = false
    end
    if ok and tier and tonumber(crate.tier) ~= tier then
      ok = false
    end
    if ok and q and q ~= "" and not strfind(safeLower((recordName("crate", crate))), q, 1, true) then
      ok = false
    end
    if ok then
      tinsert(out, crate)
    end
  end
  return out
end

function Compendium:GetSpecWeights(classSlug, specSlug, level)
  self:EnsureIndexed()
  local cL = safeLower(classSlug or "")
  local sL = specSlug and safeLower(specSlug) or nil
  local lvl = tonumber(level)
  for _, profile in ipairs(self._specWeightsList) do
    if safeLower(profile.classSlug or "") == cL then
      local specOk = (not sL) or sL == "" or safeLower(profile.specSlug or "") == sL
      local bracket = profile.levelBracket
      local lvlOk = true
      if lvl and type(bracket) == "table" then
        lvlOk = lvl >= (tonumber(bracket.min) or 1) and lvl <= (tonumber(bracket.max) or 70)
      end
      if specOk and lvlOk then
        return profile
      end
    end
  end
  return nil
end

function Compendium:VerifyEntity(kind, id)
  self:EnsureIndexed()
  if isSecret(kind) or isSecret(id) then
    return false
  end
  local k = safeLower(tostring(kind or ""))
  local numId = tonumber(id)
  if k == "item" then
    return numId ~= nil and self._itemsById[numId] ~= nil
  elseif k == "quest" then
    return numId ~= nil and self:HasQuest(numId)
  elseif k == "dungeon" then
    return self:GetDungeon(id) ~= nil
  elseif k == "rare" or k == "npc" then
    for _, rare in ipairs(self._raresList) do
      if numId and (tonumber(rare.id) == numId or tonumber(rare.npcId) == numId) then
        return true
      end
    end
    return false
  elseif k == "book" then
    for _, book in ipairs(self._booksList) do
      if numId and tonumber(book.id) == numId then return true end
    end
    return false
  elseif k == "recipe" then
    for _, rec in ipairs(self._recipesList) do
      if numId and tonumber(rec.id) == numId then return true end
    end
    return false
  elseif k == "crate" then
    for _, crate in ipairs(self._cratesList) do
      if numId and (tonumber(crate.id) == numId or tonumber(crate.itemId) == numId) then
        return true
      end
    end
    return false
  end
  return false
end

function Compendium:SearchAll(query, limit)
  self:EnsureIndexed()
  local maxResults = tonumber(limit) or 25
  local q = safeLower(strtrim(query or ""))
  local results = {}
  if q == "" then return results end

  local function pushResult(kind, id, name, subtitle, record)
    if #results < maxResults then
      tinsert(results, {
        kind = kind,
        id = id,
        name = name,
        subtitle = subtitle or "",
        record = record,
      })
    end
  end

  for _, d in ipairs(self:ListDungeons({ query = q })) do
    pushResult("dungeon", d.id, (recordName("dungeon", d)), zoneLabel(self, d, entranceMap(d)), d)
  end
  for _, quest in ipairs(self:SearchQuests(q, { limit = maxResults })) do
    pushResult("quest", quest.id, questLabel(quest), "Lv " .. tostring(quest.level or "?"), quest)
  end
  for _, item in ipairs(self:SearchItems(q, { limit = maxResults })) do
    pushResult("item", item.id, (recordName("item", item)), item.slot or "", item)
  end
  for _, rec in ipairs(self:SearchRecipes(q, { limit = maxResults })) do
    pushResult("recipe", rec.id, (recordName("recipe", rec)), rec.profession or "", rec)
  end
  for _, rare in ipairs(self:GetRares({ query = q })) do
    pushResult("rare", rare.id, (recordName("npc", rare)), zoneLabel(self, rare, rare.mapId), rare)
  end
  for _, book in ipairs(self:GetLibraryBooks({ query = q })) do
    pushResult("book", book.id, (recordName("book", book)), zoneLabel(self, book, type(book.coords) == "table" and book.coords.mapId or nil), book)
  end
  for _, crate in ipairs(self:GetWaylaidCrates({ query = q })) do
    pushResult("crate", crate.id, (recordName("crate", crate)), crate.turnInFaction or "", crate)
  end

  return results
end

-- Build initial index on load
Compendium:RebuildIndex()

ForeverLevelAI_Compendium = Compendium
ns.Compendium = Compendium
if _G.ForeverLevelAI and type(_G.ForeverLevelAI) == "table" then
  _G.ForeverLevelAI.Compendium = Compendium
end
