-- ForeverLevelAI Core/Trades.lua
-- Passive notes for the companion's profession route: what a profession trainer teaches (skill, level, cost), which
-- recipes the character knows, and what merchants sell (price per unit, unlimited stock or not).
-- Read only: it never changes a filter or a window, never buys, learns or crafts, and prints nothing.
-- Clean-room GPL-3.0-or-later implementation (Strict WoW Lua 5.1).
--
-- Saved shape:
--   ForeverLevelAIDB.trades (account wide, accumulates across sessions)
--     = { version = 2,
--         trainer  = { ["<line or 0>:s<spell>" | ":i<item>:<name>" | ":n<name>"] = { line?, profession, name, spell?, item?,
--                                                                          skill?, level?, cost?, seen } },
--                      (under line 0 a name key reads "0:n<profession>:<name>")
--         merchant = { [itemId] = { price, unlimited, seen } } }
--     Spell and item ids are different number spaces, so their keys carry a prefix. A file with a newer version is left
--     alone; the trainer rows of version 1 are dropped (they filed some item ids as spells).
--   ForeverLevelAIDB.characters[key].recipeScan (per character; written by Sync:WriteSavedVariables, outside the hashed
--     snapshot sections like gearScan)
--     = { version = 1, lines = { [skillLineId] = { seen, spells = { sorted spell ids } } } }
-- A missing value is nil, never 0: a price of 0 is not stored, and a trainer cost of 0 (free) is a real cost that stays
-- distinguishable from an unknown one.

local ADDON_NAME, ns = ...
ns = ns or {}

local Sanitize = ns.Sanitize
local Trades = {}
ns.Trades = Trades

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local math_floor = math.floor
local string_match = string.match
local table_remove = table.remove
local table_sort = table.sort

Trades.VERSION = 2
Trades.SCAN_VERSION = 1
Trades.MAX_TRAINER_ROWS = 4000
Trades.MAX_MERCHANT_ROWS = 4000
Trades.MAX_RECIPES_PER_LINE = 1000
Trades.MAX_NAME_BYTES = 256
-- At most one read of each window per this many seconds: the lists fill in shortly after a window opens.
Trades.READ_DELAY = 0.5
-- A window that is not ready is read again this many times (READ_DELAY apart) while it stays open.
Trades.MAX_RETRIES = 6

local MAX_LINES = 16
local MAX_ID = 2147483647
local MAX_AMOUNT = 1e12
local MAX_SCAN_SLOTS = 5000

-- The child skill lines some clients report, mapped to their base profession line.
local CHILD_LINES = {
  [2937] = 171, [2938] = 164, [2939] = 185, [2940] = 333, [2941] = 202, [2942] = 129,
  [2943] = 356, [2944] = 182, [2945] = 165, [2946] = 186, [2947] = 393, [2948] = 197,
}

-- ----------------------------------------------------------------------------
-- Reading values (every one of them can be secret, nil or the wrong type)
-- ----------------------------------------------------------------------------
local function wholeId(raw)
  local n = Sanitize.SafeNum(raw)
  if n and n >= 1 and n <= MAX_ID and n == math_floor(n) then
    return math_floor(n)
  end
  return nil
end

-- A whole number of at least 0 (a copper cost, a skill, a level, a time): 0 is a value, nil means unknown.
local function wholeAmount(raw)
  local n = Sanitize.SafeNum(raw)
  if n and n >= 0 and n <= MAX_AMOUNT then
    return math_floor(n)
  end
  return nil
end

local function positiveNumber(raw)
  local n = Sanitize.SafeNum(raw)
  if n and n > 0 and n <= MAX_AMOUNT then
    return n
  end
  return nil
end

local function text(raw)
  if Sanitize.IsSecret(raw) or type(raw) ~= "string" then
    return nil
  end
  if raw == "" or #raw > Trades.MAX_NAME_BYTES then
    return nil
  end
  return raw
end

-- A client flag: true / false, or nil when it is secret.
local function flag(raw)
  if Sanitize.IsSecret(raw) then
    return nil
  end
  return raw == true or raw == 1
end

local function lineId(raw)
  local n = wholeId(raw)
  if n and n < 100000 then
    return CHILD_LINES[n] or n
  end
  return nil
end

local function inCombat()
  local fn = _G.InCombatLockdown
  if type(fn) ~= "function" then
    return false
  end
  local ok, raw = pcall(fn)
  return not ok or flag(raw) ~= false
end

local function serverTime()
  local fn = _G.GetServerTime
  if type(fn) ~= "function" then
    fn = _G.time
  end
  if type(fn) == "function" then
    local ok, raw = pcall(fn)
    local n = ok and wholeAmount(raw) or nil
    if n then
      return n
    end
  end
  return 0
end

local function linkId(raw, kind)
  local link = Sanitize.IsSecret(raw) == false and type(raw) == "string" and raw or nil
  if not link or #link > 1024 then
    return nil
  end
  return wholeId(string_match(link, kind .. ":(%d+)"))
end

-- The profession names of the player's own professions (the only way to learn a localized name's skill line), and the
-- skill lines they stand for.
local function ownProfessions()
  local byName, owned, any, levels, caps = {}, {}, false, {}, {}
  local getProfs, getInfo = _G.GetProfessions, _G.GetProfessionInfo
  if type(getProfs) == "function" and type(getInfo) == "function" then
    local ok, p1, p2, p3, p4, p5, p6 = pcall(getProfs)
    if ok then
      local indices = { p1, p2, p3, p4, p5, p6 }
      for i = 1, 6 do
        local idx = wholeId(indices[i])
        if idx then
          local iok, name, _, rank, cap, _, _, skillLine = pcall(getInfo, idx)
          local safeName = iok and text(name) or nil
          if safeName then
            any = true
            local line = lineId(skillLine)
            byName[safeName] = line
            if line then
              owned[line] = true
              levels[line] = wholeId(rank)
              caps[line] = wholeId(cap)
            end
          end
        end
      end
    end
  end
  return { byName = byName, owned = owned, any = any, levels = levels, caps = caps }
end

-- ----------------------------------------------------------------------------
-- Saved data: validation and repair (the file may hold anything)
-- ----------------------------------------------------------------------------
-- The best id a row has gives its key; spell and item ids are different number spaces, hence the prefixes. An item can be
-- made by several recipes (transmutes), so its key carries the recipe's name; a name key under line 0 carries the profession.
local function trainerKey(row)
  local id
  if row.spell then
    id = "s" .. row.spell
  elseif row.item then
    id = "i" .. row.item .. ":" .. row.name
  elseif row.line then
    id = "n" .. row.name
  else
    id = "n" .. row.profession .. ":" .. row.name
  end
  return (row.line or 0) .. ":" .. id
end

-- Same profession and name: the keys of the rows that may be the same recipe (a name can be shared by several recipes).
local function indexKey(profession, name)
  return profession .. "\n" .. name
end

local function indexAdd(index, ik, key)
  local list = index[ik]
  if not list then
    index[ik] = { key }
    return
  end
  for _, k in ipairs(list) do
    if k == key then
      return
    end
  end
  list[#list + 1] = key
end

local function indexRemove(index, ik, key)
  local list = index[ik]
  if not list then
    return
  end
  for i = #list, 1, -1 do
    if list[i] == key then
      table_remove(list, i)
    end
  end
  if #list == 0 then
    index[ik] = nil
  end
end

local function cleanTrainerRow(raw)
  if type(raw) ~= "table" or Sanitize.IsSecret(raw) then
    return nil
  end
  local profession = text(raw.profession)
  local name = text(raw.name)
  if not profession or not name then
    return nil
  end
  return {
    line = lineId(raw.line),
    profession = profession,
    name = name,
    spell = wholeId(raw.spell),
    item = wholeId(raw.item),
    skill = wholeAmount(raw.skill),
    level = wholeAmount(raw.level),
    cost = wholeAmount(raw.cost),
    seen = wholeAmount(raw.seen) or 0,
  }
end

local function cleanMerchantRow(raw)
  if type(raw) ~= "table" or Sanitize.IsSecret(raw) then
    return nil
  end
  local price = positiveNumber(raw.price)
  if not price then
    return nil
  end
  return { price = price, unlimited = raw.unlimited == true, seen = wholeAmount(raw.seen) or 0 }
end

local function sortedKeys(tbl)
  local keys = {}
  for k in pairs(tbl) do
    keys[#keys + 1] = k
  end
  table_sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  return keys
end

-- A clean copy of saved trades: bad rows are dropped, rows are filed under their canonical key (the newer of two rows for
-- one key wins), and a full table keeps the first rows in key order. The trainer rows of a file older than this version are
-- not carried over. Returns the table and its state: row counts, the (profession, name) index (every key of that name) and
-- the line of each profession.
local function repairTrades(raw)
  local clean = { version = Trades.VERSION, trainer = {}, merchant = {} }
  local state = { counts = { trainer = 0, merchant = 0 }, index = {}, lineOf = {} }
  if type(raw) == "table" and not Sanitize.IsSecret(raw) then
    local savedTrainer = type(raw.trainer) == "table" and not Sanitize.IsSecret(raw.trainer) and raw.trainer or nil
    if savedTrainer and Sanitize.SafeNum(raw.version) == Trades.VERSION then
      for _, k in ipairs(sortedKeys(savedTrainer)) do
        local row = cleanTrainerRow(savedTrainer[k])
        if row then
          local key = trainerKey(row)
          local old = clean.trainer[key]
          if old then
            if row.seen > old.seen then
              clean.trainer[key] = row
            end
          elseif state.counts.trainer < Trades.MAX_TRAINER_ROWS then
            clean.trainer[key] = row
            state.counts.trainer = state.counts.trainer + 1
          end
          if clean.trainer[key] == row then
            indexAdd(state.index, indexKey(row.profession, row.name), key)
            if row.line then
              state.lineOf[row.profession] = row.line
            end
          end
        end
      end
    end
    local savedMerchant = type(raw.merchant) == "table" and not Sanitize.IsSecret(raw.merchant) and raw.merchant or nil
    if savedMerchant then
      for _, k in ipairs(sortedKeys(savedMerchant)) do
        local id = type(k) == "number" and wholeId(k) or nil
        local row = id and cleanMerchantRow(savedMerchant[k]) or nil
        if row and state.counts.merchant < Trades.MAX_MERCHANT_ROWS then
          clean.merchant[id] = row
          state.counts.merchant = state.counts.merchant + 1
        end
      end
    end
  end
  return clean, state
end

local function sortedUniqueIds(raw, limit)
  local list, seen = {}, {}
  if type(raw) == "table" and not Sanitize.IsSecret(raw) then
    for _, v in pairs(raw) do
      local id = wholeId(v)
      if id and not seen[id] then
        seen[id] = true
        list[#list + 1] = id
      end
    end
  end
  table_sort(list)
  while #list > limit do
    list[#list] = nil
  end
  return list
end

-- A clean copy of a saved recipeScan (lines with at least one spell), or an empty one.
local function repairScan(raw)
  local clean = { version = Trades.SCAN_VERSION, lines = {} }
  local lines = type(raw) == "table" and not Sanitize.IsSecret(raw) and type(raw.lines) == "table" and raw.lines or nil
  if lines and not Sanitize.IsSecret(lines) then
    local ids = {}
    for k in pairs(lines) do
      local id = type(k) == "number" and lineId(k) or nil
      if id and id == k then
        ids[#ids + 1] = id
      end
    end
    table_sort(ids)
    local kept = 0
    for _, id in ipairs(ids) do
      local rec = lines[id]
      if kept < MAX_LINES and type(rec) == "table" and not Sanitize.IsSecret(rec) then
        local spells = sortedUniqueIds(rec.spells, Trades.MAX_RECIPES_PER_LINE)
        if #spells > 0 then
          clean.lines[id] = { seen = wholeAmount(rec.seen) or 0, spells = spells }
          kept = kept + 1
        end
      end
    end
  end
  return clean
end

-- What Sync writes as a character's recipeScan: the previous saved one (repaired), with the lines scanned this session
-- laid over it. nil when there is nothing to keep.
function Trades.MergeRecipeScan(previous, charKey)
  -- a scan written by a newer addon is carried over untouched
  if type(previous) == "table" and not Sanitize.IsSecret(previous) then
    local version = Sanitize.SafeNum(previous.version)
    if version and version > Trades.SCAN_VERSION then
      return previous
    end
  end
  local merged = repairScan(previous)
  local session = Trades._recipes[charKey]
  if session then
    for line, rec in pairs(session) do
      local spells = {}
      for i, id in ipairs(rec.spells) do spells[i] = id end
      merged.lines[line] = { seen = rec.seen, spells = spells }
    end
  end
  if next(merged.lines) == nil then
    return nil
  end
  return merged
end

-- Keep explicit learned=false flags only in memory. MergeRecipeScan copies
-- the learned spell list and timestamp only, so negatives never survive a reload.
Trades._recipes = {}
Trades._counts = { trainer = 0, merchant = 0 }
Trades._index = {}
Trades._lineOf = {}
Trades._open = {}
Trades._queued = {}
Trades._tries = {}

-- The account's trades table. It is repaired once per session (per SavedVariables table); a file with a newer version is
-- left alone, not read and not rewritten, and nothing is recorded.
function Trades:Store()
  local db = _G.ForeverLevelAIDB
  if type(db) ~= "table" or Sanitize.IsSecret(db) then
    return nil
  end
  if self._db ~= db then
    self._db = db
    self._attached = nil
    local raw = db.trades
    local version = type(raw) == "table" and not Sanitize.IsSecret(raw) and Sanitize.SafeNum(raw.version) or nil
    if version and version > Trades.VERSION then
      self._locked = true
    else
      self._locked = false
      local clean, state = repairTrades(raw)
      db.trades = clean
      self._attached = clean
      self._counts, self._index, self._lineOf = state.counts, state.index, state.lineOf
    end
  end
  if self._locked then
    return nil
  end
  if db.trades ~= self._attached then
    db.trades = self._attached
  end
  return self._attached
end

-- ----------------------------------------------------------------------------
-- Trainer
-- ----------------------------------------------------------------------------
local function compatible(a, b)
  return (a == nil or b == nil or a == b)
end

-- The stored rows of a profession and name (the index key can be shared by an odd profession and name, so both are checked).
function Trades:_stored(store, profession, name)
  local found = {}
  local list = self._index[indexKey(profession, name)]
  if list then
    for _, k in ipairs(list) do
      local r = store.trainer[k]
      if r and r.profession == profession and r.name == name then
        found[#found + 1] = { key = k, row = r }
      end
    end
  end
  return found
end

-- The stored row this read row is: key and row; nil when it is a new recipe; false when it cannot be said and the row is
-- left out (storing no cost beats storing another recipe's).
--  * With an id the row is the one under its own key, else the only stored row of that name whose ids and skill do not
--    contradict it (a recipe first seen with fewer ids, or under line 0).
--  * Without an id it is the only stored row of that name, and only when the name is not repeated in this read and the
--    skill does not contradict: two recipes can share profession and name.
function Trades:_findTrainer(store, row, repeated)
  local hasId = row.spell ~= nil or row.item ~= nil
  local exact = store.trainer[trainerKey(row)]
  if hasId and exact then
    return trainerKey(row), exact
  end
  local stored = self:_stored(store, row.profession, row.name)
  local fits, found = 0, nil
  for _, s in ipairs(stored) do
    local r = s.row
    if compatible(r.spell, row.spell) and compatible(r.item, row.item) and compatible(r.skill, row.skill) then
      fits = fits + 1
      found = s
    end
  end
  if hasId then
    if fits == 1 then
      return found.key, found.row
    end
    return nil, nil
  end
  if repeated then
    return false
  end
  if #stored == 0 then
    return nil, nil
  end
  if #stored == 1 and fits == 1 then
    return found.key, found.row
  end
  return false
end

-- The fresh row over the old one: a value the read did not give (missing or secret) keeps what was known.
local function mergeRows(old, new)
  return {
    line = new.line or old.line,
    profession = new.profession,
    name = new.name,
    spell = new.spell or old.spell,
    item = new.item or old.item,
    skill = new.skill or old.skill,
    level = new.level or old.level,
    cost = new.cost or old.cost,
    seen = new.seen,
  }
end

function Trades:_putTrainer(store, row, repeated)
  local trainer = store.trainer
  local oldKey, old = self:_findTrainer(store, row, repeated)
  if oldKey == false then
    return false
  end
  if old then
    row = mergeRows(old, row)
  end
  local key = trainerKey(row)
  local ik = indexKey(row.profession, row.name)
  -- a row that moved to a better key frees its old slot
  if oldKey and oldKey ~= key then
    trainer[oldKey] = nil
    indexRemove(self._index, ik, oldKey)
    self._counts.trainer = self._counts.trainer - 1
  end
  if trainer[key] == nil then
    if self._counts.trainer >= Trades.MAX_TRAINER_ROWS then
      return false
    end
    self._counts.trainer = self._counts.trainer + 1
  end
  trainer[key] = row
  indexAdd(self._index, ik, key)
  if row.line then
    self._lineOf[row.profession] = row.line
  end
  return true
end

-- What a service's typed tooltip says it is: the spell it teaches or the item it makes. Any other type, or one that cannot
-- be read, gives no id.
local function trainerIdsFromTooltip(i)
  local info = _G.C_TooltipInfo
  if type(info) ~= "table" or type(info.GetTrainerService) ~= "function" then
    return nil, nil
  end
  local ok, data = pcall(info.GetTrainerService, i)
  data = ok and Sanitize.SafeTable(data) or nil
  local types = _G.Enum and Sanitize.SafeTable(_G.Enum.TooltipDataType) or nil
  if not data or not types then
    return nil, nil
  end
  local kind, id = Sanitize.SafeNum(data.type), wholeId(data.id)
  if not kind or not id then
    return nil, nil
  end
  if kind == Sanitize.SafeNum(types.Spell) then
    return id, nil
  end
  if kind == Sanitize.SafeNum(types.Item) then
    return nil, id
  end
  return nil, nil
end

local SERVICE_TYPES = { available = true, unavailable = true, used = true, header = true }

-- name, service type and level of a service. Forever answers name, type, texture, level, rank; older clients name, rank,
-- type: the type is whichever of the 2nd and 3rd values is one of the known words.
local function serviceInfo(getInfo, i)
  local ok, name, v2, v3, v4 = pcall(getInfo, i)
  if not ok then
    return nil
  end
  local t2, t3 = Sanitize.SafeStr(v2), Sanitize.SafeStr(v3)
  if t2 and SERVICE_TYPES[t2] then
    return text(name), t2, wholeAmount(v4)
  elseif t3 and SERVICE_TYPES[t3] then
    return text(name), t3, nil
  end
  return text(name), nil, nil
end

-- Is the open trainer a profession trainer? Forever: C_Trainer.GetTrainerType() (0 general, 2 tradeskills, 3 pet);
-- IsTradeskillTrainer only where that does not exist. The second result is false when neither can be asked.
local TRADESKILL_TRAINER = 2

local function professionTrainer()
  local c = _G.C_Trainer
  if type(c) == "table" and type(c.GetTrainerType) == "function" then
    local ok, raw = pcall(c.GetTrainerType)
    local n = ok and Sanitize.SafeNum(raw) or nil
    return n == TRADESKILL_TRAINER, true
  end
  if type(_G.IsTradeskillTrainer) == "function" then
    local ok, raw = pcall(_G.IsTradeskillTrainer)
    return ok and flag(raw) == true, true
  end
  return false, false
end

-- Returns how many rows were stored or refreshed.
function Trades:ReadTrainer()
  local store = self:Store()
  if not store or inCombat() then
    return 0
  end
  local getNum, getInfo = _G.GetNumTrainerServices, _G.GetTrainerServiceInfo
  if type(getNum) ~= "function" or type(getInfo) ~= "function" then
    return 0
  end
  -- class, riding, weapon and pet trainers are not professions
  local isProf, known = professionTrainer()
  if known and not isProf then
    return 0
  end
  local nok, rawCount = pcall(getNum)
  local total = nok and wholeAmount(rawCount) or 0
  if total > MAX_SCAN_SLOTS then
    total = MAX_SCAN_SLOTS
  end

  local reqFn, costFn, levelFn, linkFn = _G.GetTrainerServiceSkillReq, _G.GetTrainerServiceCost,
    _G.GetTrainerServiceLevelReq, _G.GetTrainerServiceItemLink
  local rows, votes = {}, {}
  local bestName, bestVotes = nil, 0
  for i = 1, total do
    local name, kind, infoLevel = serviceInfo(getInfo, i)
    if name and kind ~= "header" then
      local row = { name = name, index = i, level = infoLevel }
      if type(reqFn) == "function" then
        local rok, skillName, rank = pcall(reqFn, i)
        if rok then
          row.profession = text(skillName)
          row.skill = wholeAmount(rank)
        end
      end
      if type(costFn) == "function" then
        local cok, cost = pcall(costFn, i)
        row.cost = cok and wholeAmount(cost) or nil
      end
      if type(levelFn) == "function" then
        local lok, level = pcall(levelFn, i)
        row.level = lok and wholeAmount(level) or row.level
      end
      -- a service the player knows has no cost to learn, and the client answers level 0 whatever it requires
      if kind == "used" then
        row.cost = nil
        if row.level == 0 then
          row.level = nil
        end
      end
      if row.profession then
        local n = (votes[row.profession] or 0) + 1
        votes[row.profession] = n
        if n > bestVotes then
          bestName, bestVotes = row.profession, n
        end
      end
      rows[#rows + 1] = row
    end
  end

  local own = ownProfessions()
  local stored = 0
  local seen = serverTime()
  -- a recipe with no skill requirement belongs to the profession the other rows of this trainer name
  local repeats = {}
  for _, row in ipairs(rows) do
    row.profession = row.profession or (isProf and bestName or nil)
    if row.profession then
      local ik = indexKey(row.profession, row.name)
      repeats[ik] = (repeats[ik] or 0) + 1
    end
  end
  for _, row in ipairs(rows) do
    local profession = row.profession
    if profession then
      -- the line: the character's own profession, else the one already stored for that profession's name
      local line = own.byName[profession] or self._lineOf[profession]
      local repeated = repeats[indexKey(profession, row.name)] > 1
      local spell, item
      if type(linkFn) == "function" then
        local kok, link = pcall(linkFn, row.index)
        if kok then
          item = linkId(link, "item")
          spell = linkId(link, "enchant") or linkId(link, "spell")
        end
      end
      if not spell and not item then
        -- a tooltip is costly to build: not for a name that is alone in this read and in the store, whose stored row has an
        -- id and the same skill (any other name, or a new skill, may be another recipe, which only an id can tell)
        local only = self:_stored(store, profession, row.name)
        local skip = false
        if not repeated and #only == 1 then
          local r = only[1].row
          skip = (r.spell ~= nil or r.item ~= nil) and compatible(r.skill, row.skill)
        end
        if not skip then
          spell, item = trainerIdsFromTooltip(row.index)
        end
      end
      local clean = cleanTrainerRow({
        line = line, profession = profession, name = row.name, spell = spell, item = item,
        skill = row.skill, level = row.level, cost = row.cost, seen = seen,
      })
      if clean and self:_putTrainer(store, clean, repeated) then
        stored = stored + 1
      end
    end
  end
  return stored
end

-- ----------------------------------------------------------------------------
-- Merchant
-- ----------------------------------------------------------------------------
-- One merchant slot: item id, price in copper, stack size, stock (-1 unlimited), extended cost?
local function merchantSlot(i)
  local itemId, price, stack, stock, extended
  local c = _G.C_MerchantFrame
  if type(c) == "table" and type(c.GetItemInfo) == "function" then
    local ok, info = pcall(c.GetItemInfo, i)
    info = ok and Sanitize.SafeTable(info) or nil
    if info then
      price, stack, stock = info.price, info.stackCount, info.numAvailable
      extended = info.hasExtendedCost
      itemId = wholeId(info.itemID)
    end
  end
  if price == nil and type(_G.GetMerchantItemInfo) == "function" then
    -- name, texture, price, quantity, numAvailable, isPurchasable, isUsable, hasExtendedCost
    local ok, _, _, rawPrice, rawStack, rawStock, _, _, rawExtended = pcall(_G.GetMerchantItemInfo, i)
    if ok then
      price, stack, stock, extended = rawPrice, rawStack, rawStock, rawExtended
    end
  end
  if price == nil then
    return nil
  end
  -- the cost list itself, when the client has it: any item or currency in it makes the price not a gold price
  if type(_G.GetMerchantItemCostInfo) == "function" then
    local ok, count = pcall(_G.GetMerchantItemCostInfo, i)
    local n = ok and Sanitize.SafeNum(count) or nil
    if ok and (Sanitize.IsSecret(count) or (n and n > 0)) then
      extended = true
    end
  end
  if not itemId and type(_G.GetMerchantItemID) == "function" then
    local ok, raw = pcall(_G.GetMerchantItemID, i)
    itemId = ok and wholeId(raw) or nil
  end
  if not itemId and type(_G.GetMerchantItemLink) == "function" then
    local ok, link = pcall(_G.GetMerchantItemLink, i)
    itemId = ok and linkId(link, "item") or nil
  end
  return itemId, price, stack, stock, extended
end

-- Returns how many items were stored or refreshed. Items paid with currencies are skipped.
function Trades:ReadMerchant()
  local store = self:Store()
  if not store or inCombat() then
    return 0
  end
  local getNum = _G.GetMerchantNumItems
  if type(getNum) ~= "function" then
    return 0
  end
  local nok, rawCount = pcall(getNum)
  local total = nok and wholeAmount(rawCount) or 0
  if total > MAX_SCAN_SLOTS then
    total = MAX_SCAN_SLOTS
  end
  local merchant = store.merchant
  local seen = serverTime()
  local stored = 0
  for i = 1, total do
    local itemId, rawPrice, rawStack, rawStock, rawExtended = merchantSlot(i)
    local price = positiveNumber(rawPrice)
    local stack = wholeId(rawStack) or 1
    local stock = Sanitize.SafeNum(rawStock)
    -- an unreadable extended cost counts as one: only a price paid in gold alone is a price
    local extended = rawExtended ~= nil and flag(rawExtended) ~= false
    if itemId and price and stock and not extended then
      local row = { price = price / stack, unlimited = stock == -1, seen = seen }
      if ns.Prices then ns.Prices.Vendor(itemId, row) end
      local old = merchant[itemId]
      if old then
        -- a vendor that always has it beats one that has a few
        if not (old.unlimited and not row.unlimited) then
          merchant[itemId] = row
          stored = stored + 1
        end
      elseif self._counts.merchant < Trades.MAX_MERCHANT_ROWS then
        merchant[itemId] = row
        self._counts.merchant = self._counts.merchant + 1
        stored = stored + 1
      end
    end
  end
  return stored
end

-- ----------------------------------------------------------------------------
-- Known recipes
-- ----------------------------------------------------------------------------
-- Somebody else's window (linked, guild, an NPC crafting) shows recipes the character does not know.
local function foreignWindow()
  local checks = {}
  local c = _G.C_TradeSkillUI
  if type(c) == "table" then
    checks[#checks + 1] = c.IsTradeSkillLinked
    checks[#checks + 1] = c.IsTradeSkillGuild
    checks[#checks + 1] = c.IsTradeSkillGuildMember
    checks[#checks + 1] = c.IsNPCCrafting
  end
  checks[#checks + 1] = _G.IsTradeSkillLinked
  checks[#checks + 1] = _G.IsTradeSkillGuild
  for i = 1, #checks do
    local fn = checks[i]
    if type(fn) == "function" then
      local ok, raw = pcall(fn)
      if not ok or flag(raw) ~= false then
        return true
      end
    end
  end
  return false
end

-- The window is ready and its data source is not changing (when the client can say so): anything else is a list that is
-- still loading or about to be replaced.
local function windowSettled()
  local c = _G.C_TradeSkillUI
  if type(c) ~= "table" then
    return true
  end
  if type(c.IsTradeSkillReady) == "function" then
    local ok, raw = pcall(c.IsTradeSkillReady)
    if not ok or flag(raw) ~= true then
      return false
    end
  end
  if type(c.IsDataSourceChanging) == "function" then
    local ok, raw = pcall(c.IsDataSourceChanging)
    if not ok or flag(raw) ~= false then
      return false
    end
  end
  return true
end

-- The skill line (and localized name) of the open trade skill window, or of the craft window.
local function windowLine(kind, own)
  local name
  if kind == "craft" then
    local fn = _G.GetCraftDisplaySkillLine
    if type(fn) == "function" then
      local ok, raw = pcall(fn)
      name = ok and text(raw) or nil
    end
    return name and own.byName[name] or nil
  end
  local c = _G.C_TradeSkillUI
  if type(c) == "table" and type(c.GetBaseProfessionInfo) == "function" then
    local ok, info = pcall(c.GetBaseProfessionInfo)
    info = ok and Sanitize.SafeTable(info) or nil
    if info then
      local line = lineId(info.parentProfessionID) or lineId(info.professionID)
      if line then
        return line
      end
      name = text(info.professionName)
    end
  end
  if not name and type(_G.GetTradeSkillLine) == "function" then
    local ok, raw = pcall(_G.GetTradeSkillLine)
    name = ok and text(raw) or nil
  end
  return name and own.byName[name] or nil
end

-- Recipe navigation and scans must agree about whose window is open.
-- A tab switch can briefly report the old profession with the new list.
function Trades.ActiveProfession(book)
  if inCombat() or foreignWindow() then return nil, "blocked" end
  if not windowSettled() then return nil, "loading" end
  return windowLine("tradeskill", book)
end

-- Gear and Professions share the same current-character evidence. A scan
-- records learned spells only. A filtered or unopened book proves no negatives.
function Trades.RecordedBooks()
  local key = ns.Sync and ns.Sync.PlayerKey and ns.Sync.PlayerKey()
  if not key then return {} end
  local db = Sanitize.SafeTable(_G.ForeverLevelAIDB)
  local chars = db and Sanitize.SafeTable(db.characters)
  local char = chars and Sanitize.SafeTable(chars[key])
  local saved = char and Sanitize.SafeTable(char.recipeScan)
  local scan = Trades.MergeRecipeScan(saved, key)
  if scan and Sanitize.SafeNum(scan.version) == Trades.SCAN_VERSION then return scan.lines end
  return {}
end

function Trades.CharacterBook()
  local own = ownProfessions()
  own.known, own.spells, own.unlearned = {}, {}, {}
  if not own.any then return own end
  local key = ns.Sync and ns.Sync.PlayerKey and ns.Sync.PlayerKey()
  local session = key and Trades._recipes[key]
  for line, rec in pairs(Trades.RecordedBooks()) do
    if own.owned[line] then
      local spells = {}
      for _, spell in ipairs(rec.spells) do spells[spell] = true end
      own.known[line] = spells
      local current = session and session[line]
      if current then own.unlearned[line] = current.unlearned end
    end
  end
  return own
end

local function learnedSpell(fn, spell)
  if type(fn) ~= "function" then return false end
  local ok, value = pcall(fn, spell)
  return ok and flag(value) == true
end

local function hasSpell(spell)
  return learnedSpell(_G.IsPlayerSpell, spell) or learnedSpell(_G.IsSpellKnown, spell)
    or learnedSpell(_G.C_SpellBook and C_SpellBook.IsSpellKnown, spell)
end

-- Profession gates apply to new offers. Journal entries and completed quests
-- are handled by the callers before this check, even after dropping a trade.
local Skills = {}
ns.QuestSkills = Skills
local keys = {
  [129]="FIRST_AID", [164]="BLACKSMITHING", [165]="LEATHERWORKING", [171]="ALCHEMY",
  [182]="HERBALISM", [185]="COOKING", [186]="MINING", [197]="TAILORING",
  [202]="ENGINEERING", [333]="ENCHANTING", [356]="FISHING", [393]="SKINNING",
}

function Skills.Rule(id)
  local rules = ns.Catalog and ns.Catalog.questSkills
  return rules and rules[id]
end

local function professionLine(prof)
  local line = lineId(prof.skillLineId)
  if line then return line end
  -- Some builds omit the line ID. Match only a full, localized name.
  local name = text(prof.name)
  if not name then return end
  if name == "Desuello" then return 393 end
  for id, key in pairs(keys) do
    if name == (ns.L or {})["PROF_" .. key] or name:upper() == key:gsub("_", " ") then return id end
  end
end

local function skillRank(professions, line)
  local rank, found = 0, false
  local list = Sanitize.SafeTable(professions)
  if not list then return 0, "unknown" end
  for _, raw in ipairs(list) do
    local prof = Sanitize.SafeTable(raw)
    if prof and professionLine(prof) == line then
      found = true
      rank = math.max(rank, wholeAmount(prof.rank) or 0)
    end
  end
  if rank == 0 and (found or not list[1]) then return 0, "unknown" end
  return rank
end

-- First two fields are the base skill line and minimum actual rank.
-- Missing skill data cannot unlock an offer. Never use maxRank or a recipe
-- scan from a trade this character may have dropped.
function Skills.Check(id, professions)
  local rule = Skills.Rule(id)
  if not rule then return true end
  local guide = ns.Engine and ns.Engine.InstanceGuide
  local observed = guide and guide.offers and guide.offers[id] == true
  if rule.offerOnly then return observed == true, rule end
  local rank, reason = skillRank(professions, rule[1])
  if rank < rule[2] then return false, rule, rank, reason end
  if rule.specialty and not observed and not hasSpell(rule.specialty) then
    return false, rule, rank, "specialty"
  end
  if rule.untrained and (hasSpell(20219) or hasSpell(20222)) then
    return false, rule, rank, "specialized"
  end
  if rule.unlessKnown and hasSpell(rule.unlessKnown) then
    return false, rule, rank, "learned"
  end
  return true, rule, rank
end

-- Keep the reference searchable even when the planner skips it.
function Skills.Describe(id, professions)
  if professions == nil and Skills.Rule(id) and ns.Collect and ns.Collect.Professions then
    professions = ns.Collect:Professions()
  end
  local allowed, rule, rank, reason = Skills.Check(id, professions)
  if not rule then return end
  local L = ns.L or {}
  if rule.offerOnly then
    if not allowed then return L.QUEST_WAIT_STATE or "Waiting for an offer", false end
    return
  end
  local key = keys[rule[1]]
  local name = L["PROF_" .. key] or key:gsub("_", " ")
  local label = name .. (rule[2] > 1 and " " .. rule[2] or "")
  if allowed then return label, true, rule[1], L.QUEST_SKILL_MET end
  local note, detail
  if reason == "unknown" then
    note = L.QUEST_SKILL_UNKNOWN or "Skill unconfirmed"
  elseif reason == "specialty" then
    note = L["QUEST_SPEC_" .. rule.specialty] or L.QUEST_WAIT_STATE
  elseif reason == "specialized" then
    note = L.QUEST_SPEC_CHOSEN or "Already specialized"
  elseif reason == "learned" then
    note = L.QUEST_RECIPE_KNOWN or "Recipe already known"
  elseif rank > 0 then
    note = string.format(L.QUEST_SKILL_RANK or "Current skill %d", rank)
    local missing = rule[2] - rank
    if missing == 1 and L.GEAR_RECIPE_SKILL_ONE then
      detail = string.format(L.GEAR_RECIPE_SKILL_ONE, rank, rule[2])
    elseif L.GEAR_RECIPE_SKILL then
      detail = string.format(L.GEAR_RECIPE_SKILL, missing, rank, rule[2])
    end
  else
    note = L.QUEST_SKILL_MISSING or "Profession not detected"
    detail = L.QUEST_SKILL_REQUIRED
  end
  return label .. " · " .. note, false, rule[1], detail
end

-- SKILL_LINES_CHANGED also fires on weapon gains. Compare only professions
-- and the few spells that can change eligibility, never rebuild the quest log
-- or run the solver from this event.
local tracked, previous
local function relevantSkills(professions)
  if not tracked then
    tracked = { [20219]=202, [20222]=202 }
    for _, rule in pairs(ns.Catalog.questSkills) do
      local spell = rule.specialty or rule.unlessKnown
      if spell then tracked[spell] = rule[1] end
    end
  end
  local known = {}
  for _, prof in ipairs(professions) do
    local line = professionLine(prof)
    if keys[line] then known[line] = math.max(known[line] or 0, prof.rank) end
  end
  for spell, line in pairs(tracked) do
    if known[line] and hasSpell(spell) then known[spell] = true end
  end
  return known
end

local function refreshSkills()
  if not (ns.Catalog and ns.Catalog.questSkills and ns.Collect and ns.Collect.Professions) then return end
  local old = previous
  previous = relevantSkills(ns.Collect:Professions())
  if not old then return end
  local changed, reset = false, false
  for line in pairs(keys) do
    if old[line] ~= previous[line] then
      changed = true
      if not previous[line] or not old[line] or previous[line] < old[line] then reset = true end
    end
  end
  for spell in pairs(tracked) do
    if old[spell] ~= previous[spell] then changed, reset = true, true end
  end
  if not changed then return end
  -- A former profession or specialization cannot vouch for a new offer.
  local guide = ns.Engine and ns.Engine.InstanceGuide
  if reset and guide and guide.offers then
    for id in pairs(guide.offers) do
      if Skills.Rule(id) then guide.offers[id] = nil end
    end
  end
  local shell = ns.UI and ns.UI.Shell
  if shell and shell.InvalidateReadiness then shell:InvalidateReadiness() end
  if ns.Journey and ns.Journey.RecheckSkills then ns.Journey.RecheckSkills() end
  if ns.Route and ns.Route.MarkDirty then ns.Route:MarkDirty() end
end

-- GetRecipeInfo can report learned=false outside the active profession.
-- Accept a negative only from an identified book for the line being read.
local function recipeFlag(api, spell, sameLine)
  local ok, raw = pcall(api.GetRecipeInfo, spell)
  local info = ok and Sanitize.SafeTable(raw)
  if not info or Sanitize.IsSecret(info.recipeID) then return end
  if info.recipeID == nil then
    if not sameLine then return end
  elseif wholeId(info.recipeID) ~= spell then return end
  local learned = Sanitize.SafeBool(info.learned)
  if learned or sameLine then return learned end
end

-- Some builds expose only a subset of profession spells. A matching ID
-- confirms a learned recipe. A missing ID cannot disprove a recorded one.
local function professionSpells(book, line, api)
  if not book.spells[line] then
    local out = {}
    local ok, raw = Sanitize.SafeCall(api.GetProfessionSpells, line)
    local ids = ok and Sanitize.SafeTable(raw)
    if ids then
      for i=1,MAX_SCAN_SLOTS do
        local id = wholeId(ids[i])
        if id then out[id] = true elseif not Sanitize.IsSecret(ids[i]) and ids[i] == nil then break end
      end
    end
    book.spells[line] = out
  end
  return book.spells[line]
end

-- Use only the client's own localized "Already known" marker on this
-- exact pattern. A cache miss or a partial tooltip proves nothing.
local function knownPattern(pattern)
  local marker, api = text(_G.ITEM_SPELL_KNOWN), _G.C_TooltipInfo
  if not pattern or not marker or type(api) ~= "table" then return end
  local ok, raw = Sanitize.SafeCall(api.GetItemByID, pattern)
  local tip = ok and Sanitize.SafeTable(raw)
  if not tip or Sanitize.IsSecret(tip.id) or (tip.id ~= nil and wholeId(tip.id) ~= pattern) then return end
  local lines = Sanitize.SafeTable(tip.lines)
  if lines then
    for i=1,math.min(40, #lines) do
      local row = Sanitize.SafeTable(lines[i])
      if row and text(row.leftText) == marker then return true end
    end
  end
end

function Trades.RecipeKnown(book, line, spell, pattern)
  if not book.owned[line] or not wholeId(spell) then return end
  if hasSpell(spell) then return true end
  local api = _G.C_TradeSkillUI
  local saved = book.known[line] and book.known[line][spell]
  if not inCombat() then
    if type(api) == "table" and not foreignWindow() then
      if professionSpells(book, line, api)[spell] then return true end
      if type(api.GetRecipeInfo) == "function" and windowSettled() then
        local learned = recipeFlag(api, spell, windowLine("tradeskill", book) == line)
        if learned ~= nil then return learned end
      end
    end
    if not saved and knownPattern(pattern) then return true end
  end
  if saved then return true end
  if book.unlearned[line] and book.unlearned[line][spell] then return false end
end

local function addSpell(set, list, raw)
  local id = wholeId(raw)
  if id and not set[id] and #list < Trades.MAX_RECIPES_PER_LINE then
    set[id] = true
    list[#list + 1] = id
  end
end

-- The learned recipes of the open window: spell ids.
local function windowSpells(kind, line)
  local set, list, unlearned = {}, {}, {}
  local function noteSlot(link, slot)
    local spell = linkId(link, "enchant") or linkId(link, "spell")
    if not spell or set[spell] or #list >= Trades.MAX_RECIPES_PER_LINE then return end
    addSpell(set, list, spell)
    if ns.Crafting then pcall(ns.Crafting.Observe, line, spell, kind, slot) end
  end
  if kind == "tradeskill" then
    local c = _G.C_TradeSkillUI
    if type(c) == "table" and type(c.GetRecipeInfo) == "function" then
      local ok, raw = Sanitize.SafeCall(c.GetAllRecipeIDs)
      local ids = ok and Sanitize.SafeTable(raw)
      local filtered = not ids or #ids == 0
      if filtered then
        -- Forever's profession window uses the filtered list. Do not
        -- change the player's search, categories, or show-unlearned flag.
        ok, raw = Sanitize.SafeCall(c.GetFilteredRecipeIDs)
        ids = ok and Sanitize.SafeTable(raw)
      end
      if ids and #ids > 0 then
        local checked = {}
        for i = 1, math.min(MAX_SCAN_SLOTS, #ids) do
          local id = wholeId(ids[i])
          if id and not checked[id] then
            local known = recipeFlag(c, id, true)
            checked[id] = known ~= nil
            if known then addSpell(set, list, id)
            elseif known == false then unlearned[id] = true end
          end
        end
        if filtered and #list > 0 then
          -- A filter may hide learned recipes. Only the matching open
          -- profession can explicitly contradict an earlier observation.
          local previous = Trades.RecordedBooks()[line]
          for _, id in ipairs(previous and previous.spells or {}) do
            if not checked[id] then
              if recipeFlag(c, id, true) == false then unlearned[id] = true
              else addSpell(set, list, id) end
            end
          end
        end
      end
    end
    if #list == 0 and type(_G.GetNumTradeSkills) == "function" and type(_G.GetTradeSkillRecipeLink) == "function" then
      local ok, rawCount = pcall(_G.GetNumTradeSkills)
      local total = ok and wholeAmount(rawCount) or 0
      if total > MAX_SCAN_SLOTS then total = MAX_SCAN_SLOTS end
      for i = 1, total do
        local lok, link = pcall(_G.GetTradeSkillRecipeLink, i)
        if lok then
          noteSlot(link, i)
        end
      end
    end
  elseif type(_G.GetNumCrafts) == "function" and type(_G.GetCraftRecipeLink) == "function" then
    local ok, rawCount = pcall(_G.GetNumCrafts)
    local total = ok and wholeAmount(rawCount) or 0
    if total > MAX_SCAN_SLOTS then total = MAX_SCAN_SLOTS end
    for i = 1, total do
      local lok, link = pcall(_G.GetCraftRecipeLink, i)
      if lok then
        noteSlot(link, i)
      end
    end
  end
  table_sort(list)
  return list, unlearned
end

-- Notes the recipes the open profession window of the character shows. kind is "tradeskill" or "craft".
-- Returns how many spells were kept (0 when the window is somebody else's, in combat, or not readable yet).
function Trades:ReadRecipes(kind)
  kind = kind or "tradeskill"
  if inCombat() then
    return 0
  end
  local charKey = ns.Sync and ns.Sync.PlayerKey and ns.Sync.PlayerKey() or nil
  if not charKey then
    return 0
  end
  if kind == "tradeskill" and foreignWindow() then
    return 0
  end
  -- not ready or changing: the second result asks to be read again
  if kind == "tradeskill" and not windowSettled() then
    return 0, true
  end
  local own = ownProfessions()
  local line = windowLine(kind, own)
  -- The legacy craft window is shared by Enchanting and Beast Training.
  -- Pet ranks never belong in the character's profession scan.
  if kind == "craft" and not line and ns.PetTraining then
    ns.PetTraining.ObserveTraining()
    return 0
  end
  if not line or (own.any and not own.owned[line]) then
    return 0
  end
  local spells, unlearned = windowSpells(kind, line)
  -- a list that is still loading must not wipe what an earlier read found
  if #spells == 0 then
    return 0
  end
  local session = self._recipes[charKey]
  if not session then
    session = {}
    self._recipes[charKey] = session
  end
  session[line] = { seen = serverTime(), spells = spells, unlearned = unlearned }
  return #spells
end

-- ----------------------------------------------------------------------------
-- Events
-- ----------------------------------------------------------------------------
local EVENTS = {
  TRAINER_SHOW = { "trainer", true },
  TRAINER_UPDATE = { "trainer", true },
  TRAINER_SERVICE_INFO_NAME_UPDATE = { "trainer", true },
  TRAINER_CLOSED = { "trainer", false },
  MERCHANT_SHOW = { "merchant", true },
  MERCHANT_UPDATE = { "merchant", true },
  MERCHANT_FILTER_ITEM_UPDATE = { "merchant", true },
  MERCHANT_CLOSED = { "merchant", false },
  TRADE_SKILL_SHOW = { "tradeskill", true },
  TRADE_SKILL_LIST_UPDATE = { "tradeskill", true },
  TRADE_SKILL_DATA_SOURCE_CHANGED = { "tradeskill", true },
  TRADE_SKILL_UPDATE = { "tradeskill", true },
  TRADE_SKILL_CLOSE = { "tradeskill", false },
  CRAFT_SHOW = { "craft", true },
  CRAFT_UPDATE = { "craft", true },
  CRAFT_CLOSE = { "craft", false },
  NEW_RECIPE_LEARNED = { "learning" },
  LEARNED_SPELL_IN_SKILL_LINE = { "learning" },
  SKILL_LINES_CHANGED = { "learning" },
  SPELLS_CHANGED = { "abilities" },
  PLAYER_REGEN_ENABLED = { "regen" },
}

local WINDOWS = { "trainer", "merchant", "tradeskill", "craft" }

function Trades:_run(kind)
  self._queued[kind] = false
  if not self._open[kind] then
    return
  end
  local ok, err, wait
  if kind == "trainer" then
    ok, err = pcall(self.ReadTrainer, self)
  elseif kind == "merchant" then
    ok, err = pcall(self.ReadMerchant, self)
  else
    ok, err, wait = pcall(self.ReadRecipes, self, kind)
  end
  -- never an error for the player, and nothing in the chat
  self.lastError = (not ok) and tostring(err) or nil
  -- a window that was not ready is tried again a few times while it stays open
  local tries = self._tries[kind] or 0
  if ok and wait and tries < Trades.MAX_RETRIES then
    self._tries[kind] = tries + 1
    self:_schedule(kind)
  end
end

function Trades:_schedule(kind)
  if self._queued[kind] then
    return
  end
  self._queued[kind] = true
  local timer = _G.C_Timer
  if type(timer) == "table" and type(timer.After) == "function" then
    local ok = pcall(timer.After, Trades.READ_DELAY, function() Trades:_run(kind) end)
    if ok then
      return
    end
  end
  self:_run(kind)
end

function Trades:OnEvent(event)
  local spec = EVENTS[event]
  if not spec then
    return
  end
  local kind, opens = spec[1], spec[2]
  if kind == "abilities" then
    refreshSkills()
    return
  end
  if kind == "learning" then
    refreshSkills()
    -- A recipe may have been learned while its profession was closed.
    -- Drop old negatives immediately, even before a fresh list arrives.
    for _, session in pairs(self._recipes) do
      for _, rec in pairs(session) do rec.unlearned = nil end
    end
    return
  end
  if kind == "regen" then
    -- what was open when combat started (and so was not read) is read now, once
    for _, window in ipairs(WINDOWS) do
      if self._open[window] then
        self._tries[window] = 0
        self:_schedule(window)
      end
    end
    return
  end
  self._open[kind] = opens
  if opens then
    self._tries[kind] = 0
    self:_schedule(kind)
  end
end

-- Registers the window events (once). No window is touched: only these events are listened to.
function Trades:Init()
  if self.frame or type(_G.CreateFrame) ~= "function" then
    return
  end
  local ok, frame = pcall(_G.CreateFrame, "Frame")
  if not ok or type(frame) ~= "table" then
    return
  end
  for event in pairs(EVENTS) do
    pcall(frame.RegisterEvent, frame, event)
  end
  frame:SetScript("OnEvent", function(_, event) Trades:OnEvent(event) end)
  self.frame = frame
  refreshSkills()
end

return Trades
