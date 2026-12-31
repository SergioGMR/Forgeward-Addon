-- Per-character route preferences and the measured session behind the chronicle.
-- The guide travels BESIDE the snapshot: changing a slider or skipping a step
-- must not create another snapshot_sync event or change any of its 11 hashes.
local _, ns = ...
local S = ns.Sanitize
local Guide = { MAX_HISTORY = 40, MAX_ZONES = 64, MAX_STEPS = 12 }
ns.Guide = Guide

local function numberFrom(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, raw = pcall(fn, ...)
  if ok then return S.SafeNum(raw) end
end

local function positiveId(value)
  local n = S.SafeNum(value)
  if n and n >= 1 and n <= 2147483647 and n == math.floor(n) then return n end
end

local function db()
  return S.SafeTable(_G.ForeverLevelAICharDB)
end

local function now()
  return math.floor(numberFrom(time) or 0)
end

local eventKinds = { turnin = true, death = true, level = true, skip = true, block = true, wait = true, resume = true,
  unblock = true, avoid = true, restore = true }

function Guide:Init()
  local char = db()
  if not char then return end
  local history, deathAt = {}, nil
  for _, e in ipairs(S.SafeTable(char.routeHistory) or {}) do
    local kind = S.SafeTable(e) and S.SafeStr(e.kind)
    local at = kind and S.SafeNum(e.at)
    local id = kind and positiveId(e.id)
    if kind and eventKinds[kind] and at and at > 0 and at <= 4102444800 and (id or kind == "death" or kind == "unblock") then
      at = math.floor(at)
      -- Older saves hold each death twice (the client sends PLAYER_DEAD twice).
      if kind ~= "death" or not deathAt or math.abs(deathAt - at) > 2 then
        if kind == "death" then deathAt = at end
        history[#history + 1] = { kind = kind, id = id, at = at }
        if #history == self.MAX_HISTORY then break end
      end
    end
  end
  char.routeHistory = history
  local zones, count = {}, 0
  for k, v in pairs(S.SafeTable(char.avoidedZones) or {}) do
    local id = positiveId(k)
    if id and v == true then
      zones[id] = true
      count = count + 1
      if count == self.MAX_ZONES then break end
    end
  end
  char.avoidedZones = zones
  self.turnedIn = {}
  self.started, self.deaths, self.gained = nil, 0, 0
  self:Sample()
end

function Guide:Record(kind, id)
  local char = db()
  if not char or not eventKinds[kind] then return end
  local clean = positiveId(id)
  if not clean and kind ~= "death" and kind ~= "unblock" then return end
  if kind == "turnin" then self.turnedIn[clean] = true end
  if kind == "death" then self.deaths = self.deaths + 1 end
  local entries = char.routeHistory
  if type(entries) ~= "table" then return end
  table.insert(entries, 1, { kind = kind, id = clean, at = now() })
  entries[self.MAX_HISTORY + 1] = nil
end

function Guide:History()
  local char = db()
  return char and S.SafeTable(char.routeHistory) or {}
end

function Guide:Zones()
  local char = db()
  return char and S.SafeTable(char.avoidedZones) or {}
end

function Guide:CurrentZone()
  local id = positiveId(numberFrom(C_Map and C_Map.GetBestMapForUnit, "player"))
  if id then return ns.Engine.Episodes.ZoneMap(id) end
end

-- Zones filter new offers, never a quest that the player already accepted.
function Guide:ToggleZone(mapId)
  local char, id = db(), positiveId(mapId)
  if not char or not id or not char.avoidedZones then return false end
  local zones = char.avoidedZones
  if zones[id] then
    zones[id] = nil
    self:Record("restore", id)
  else
    local count = 0
    for _ in pairs(zones) do count = count + 1 end
    if count >= self.MAX_ZONES then return false end
    zones[id] = true
    self:Record("avoid", id)
  end
  if ns.Route then ns.Route:MarkDirty() end
  return true
end

-- Accumulate actual gains, including one level rollover. A missing read or
-- the briefly smaller XP value before UnitLevel catches up never subtracts
-- from the session or becomes a fake gain when the client recovers.
function Guide:Sample()
  local xp = numberFrom(UnitXP, "player")
  local cap = numberFrom(UnitXPMax, "player")
  local level = positiveId(numberFrom(UnitLevel, "player"))
  local clock = numberFrom(GetTime)
  if not level or not clock or not xp or not cap or cap <= 0 or xp < 0 or xp > cap then return end
  if not self.started then
    self.started = clock
  elseif level == self.level then
    if xp < self.xp then return end
    self.gained = self.gained + xp - self.xp
  elseif level == self.level + 1 then
    -- Some builds briefly show both the new level and the old XP pair.
    if xp == self.xp and cap == self.cap then return end
    self.gained = self.gained + self.cap - self.xp + xp
  elseif level < self.level then
    return
  else
    -- We missed a whole level. Start a new measured interval.
    self.started, self.gained = clock, 0
  end
  self.level, self.xp, self.cap = level, xp, cap
end

function Guide:Session()
  local clock = numberFrom(GetTime)
  local elapsed = self.started and clock and math.max(0, math.floor(clock - self.started)) or 0
  local gained = math.floor(self.gained or 0)
  local rate
  if elapsed >= 60 then rate = math.floor(gained * 3600.0 / elapsed + 0.5) end
  return { seconds = elapsed, xp = gained, deaths = self.deaths or 0, xpPerHour = rate }
end

-- Only bounded, public scalars are copied, never UI frames, the full solver
-- graph, approximate points, chat, or a reference to a mutable game table.
local function questLevel(value)
  local n = positiveId(value)
  if n and n <= 70 then return n end
end

local function exportStep(step, log)
  local id = positiveId(step.id)
  if not id then return nil end
  local entry = log[id]
  local action = not entry and "accept" or (entry.isComplete and "turnin" or "complete")
  local title = S.SafeStr(step.title)
  if title and (#title > 512 or title:find("[%c|]")) then title = nil end
  local out = { questId = id, action = action, title = title }
  local ep = S.SafeTable(step.episode) or {}
  out.level, out.minLevel = questLevel(ep.level), questLevel(ep.minLevel)
  out.sample = ep.synthetic == true or ep.template == true
  local map, x, y = positiveId(step.mapId), S.SafeNum(step.x), S.SafeNum(step.y)
  if map and x and y and x >= 0 and x <= 100 and y >= 0 and y <= 100
    and not out.sample and not ep.pointApprox and not ep.objectivesUnknown and not step.pointApprox then
    out.mapId, out.x, out.y = map, x, y
  end
  return out
end

function Guide:Export(snapshot)
  local shell = ns.UI and ns.UI.Shell
  if not shell or not shell._initialized then return nil end
  local steps, log = {}, {}
  for _, entry in ipairs(snapshot.questLog or {}) do log[entry.questId] = entry end
  -- The snapshot can be newer than the route while a replan is pending.
  local function available(id)
    return log[id] or not ns.QuestSkills or ns.QuestSkills.Check(id, snapshot.professions)
  end
  local route = ns.Route
  for _, step in ipairs(route and route.steps or {}) do
    local item = exportStep(step, log)
    if item and available(item.questId) and not (self.turnedIn and self.turnedIn[item.questId] and not log[item.questId]) then
      steps[#steps + 1] = item
      if #steps == self.MAX_STEPS then break end
    end
  end
  -- The desktop can price rewards for nearby alternatives, including quests
  -- that did not make the first twelve steps. Only export real quest facts.
  local candidates = {}
  for _, q in ipairs(route and route.candidates or {}) do
    local id = positiveId(q.id)
    if id and not q.synthetic and not q.template and available(id) and not (self.turnedIn and self.turnedIn[id]) then
      candidates[#candidates+1] = { questId = id, level = questLevel(q.level), minLevel = questLevel(q.minLevel) }
      if #candidates >= 40 then break end
    end
  end
  local weights = {}
  for _, key in ipairs(shell.weightOrder) do
    local value = S.SafeNum(shell:GetWeights()[key], 0)
    weights[key] = math.max(0, math.min(value, key == "riskPenalty" and 1.5 or 1))
  end
  return {
    version = 1, steps = steps, candidates = #candidates > 0 and candidates or nil,
    plannedAt = route and route.plannedAt,
    preset = shell:GetStrategyPreset(), weights = weights, session = self:Session(),
  }
end
