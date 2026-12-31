-- ForeverLevelAI Engine/Learner.lua
-- Online Bayesian/EMA Shrinkage Updater for personal killPace (kappa=5, decay=0.96),
-- questXpScale, and empirical death-spot risk.
-- Clean-room GPL-3.0-or-later implementation (Strict WoW Lua 5.1).

local ADDON_NAME, ns = ...
ns = ns or {}
ns.Engine = ns.Engine or {}

local Sanitize = ns.Sanitize
local Learner = {}
ns.Engine.Learner = Learner

local type = type
local pairs = pairs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local tostring = tostring
local string_find = string.find
local table_sort = table.sort

Learner.DEFAULT_KAPPA = 5
Learner.DEFAULT_DECAY = 0.96
Learner.DEFAULT_KILL_SECONDS = 18.0
Learner.DEFAULT_DEATH_PRIOR_ALPHA = 0.5
Learner.DEFAULT_DEATH_PRIOR_BETA = 9.5

-- Ranges of what a tracker can hold: ObserveKill clamps its observations to [1, 180] seconds, ObserveQuestXp to
-- [0.1, 3.0]; the saved sums of a tracker are checked against them when restored.
Learner.KILL_SECONDS_MIN = 1.0
Learner.KILL_SECONDS_MAX = 180
Learner.XP_SCALE_MIN = 0.1
Learner.XP_SCALE_MAX = 3.0
-- Death cells kept in a save (those with deaths first, then the most visited), so the saved variables stay small.
Learner.MAX_DEATH_CELLS = 1500
Learner.SAVE_VERSION = 1

local EPSILON = 1e-6

local function makeCellKey(mapId, x, y)
  local m = math_floor(Sanitize.SafeNum(mapId, 0))
  local gx = math_floor(Sanitize.SafeNum(x, 0) / 5)
  local gy = math_floor(Sanitize.SafeNum(y, 0) / 5)
  return tostring(m) .. ":" .. tostring(gx) .. ":" .. tostring(gy)
end

-- A number inside [lo, hi], else the default.
local function inRange(v, lo, hi, default)
  local n = Sanitize.SafeNum(v)
  if n and n >= lo and n <= hi then
    return n
  end
  return default
end

local function newTracker(priorMean, kappa, decay)
  return {
    priorMean = priorMean,
    kappa = kappa,
    decay = decay,
    effWeight = 0,
    weightedSum = 0,
    samples = 0,
    estimate = priorMean,
  }
end

-- Restores the sums of a saved tracker into a fresh one. A save that cannot have come from the updater (not finite,
-- negative, more weight than the decay allows, a mean outside what an observation can be) is ignored whole: the tracker
-- stays at its prior. Without this, kappa + effWeight could reach 0 and the estimate become NaN.
local function restoreTracker(tracker, saved, lo, hi)
  if type(saved) ~= "table" then return end
  local eff = Sanitize.SafeNum(saved.effWeight)
  local sum = Sanitize.SafeNum(saved.weightedSum)
  if not eff or not sum or eff < 0 or sum < 0 then return end
  if eff > (1.0 / (1.0 - tracker.decay)) + EPSILON then return end
  if eff == 0 then
    if sum ~= 0 then return end
  else
    local mean = sum / eff
    if mean < lo - EPSILON or mean > hi + EPSILON then return end
  end
  tracker.effWeight = eff
  tracker.weightedSum = sum
  tracker.samples = math_floor(inRange(saved.samples, 0, 1e9, 0))
  tracker.estimate = (tracker.kappa * tracker.priorMean + sum) / (tracker.kappa + eff)
end

-- The valid cells of a death map ("map:gx:gy" keys; deaths never above visits; visits within what the decay allows),
-- at most MAX_DEATH_CELLS of them (cells with deaths first, then most visits, key order breaking ties), as fresh tables.
local function cleanCells(spots, decay)
  local out = {}
  if type(spots) ~= "table" then return out end
  local maxVisits = (1.0 / (1.0 - decay)) + EPSILON
  local list = {}
  for key, cell in pairs(spots) do
    if type(key) == "string" and type(cell) == "table" and string_find(key, "^%-?%d+:%-?%d+:%-?%d+$") then
      local visits = inRange(cell.weightedVisits, 0, maxVisits, nil)
      local deaths = inRange(cell.weightedDeaths, 0, maxVisits, nil)
      if visits and deaths and deaths <= visits + EPSILON then
        list[#list + 1] = {
          key = key,
          weightedDeaths = deaths,
          weightedVisits = visits,
          samples = math_floor(inRange(cell.samples, 0, 1e9, 0)),
        }
      end
    end
  end
  if #list > Learner.MAX_DEATH_CELLS then
    table_sort(list, function(a, b)
      local ad, bd = a.weightedDeaths > 0, b.weightedDeaths > 0
      if ad ~= bd then return ad end
      if a.weightedVisits ~= b.weightedVisits then return a.weightedVisits > b.weightedVisits end
      return a.key < b.key
    end)
  end
  for i = 1, math_min(#list, Learner.MAX_DEATH_CELLS) do
    local c = list[i]
    out[c.key] = { weightedDeaths = c.weightedDeaths, weightedVisits = c.weightedVisits, samples = c.samples }
  end
  return out
end

-- opts: priors (priorKillSeconds, kappa, decay, travelSpeedFactor, uptimeRatio) and/or a saved state (Learner:Serialize,
-- or a live state). Every value is validated: what is out of range or corrupt is replaced by its default / ignored.
function Learner.NewState(opts)
  opts = Sanitize.SafeTable(opts) or {}
  local priorKill = inRange(opts.priorKillSeconds, Learner.KILL_SECONDS_MIN, Learner.KILL_SECONDS_MAX, Learner.DEFAULT_KILL_SECONDS)
  local kappa = inRange(opts.kappa, EPSILON, 1e6, Learner.DEFAULT_KAPPA)
  local decay = Sanitize.SafeNum(opts.decay)
  if not decay or decay <= 0 or decay >= 1 then
    decay = Learner.DEFAULT_DECAY
  end

  local state = {
    killPace = newTracker(priorKill, kappa, decay),
    questXpScale = newTracker(1.0, kappa, decay),
    deathSpots = {},
    travelSpeedFactor = inRange(opts.travelSpeedFactor, 0.1, 10, 1.0),
    uptimeRatio = inRange(opts.uptimeRatio, 0.05, 1.0, 0.85),
  }

  restoreTracker(state.killPace, opts.killPace, Learner.KILL_SECONDS_MIN, Learner.KILL_SECONDS_MAX)
  restoreTracker(state.questXpScale, opts.questXpScale, Learner.XP_SCALE_MIN, Learner.XP_SCALE_MAX)
  state.deathSpots = cleanCells(opts.deathSpots, decay)

  return state
end

local function updateShrinkage(tracker, observedValue)
  local decay = tracker.decay or Learner.DEFAULT_DECAY
  local kappa = tracker.kappa or Learner.DEFAULT_KAPPA
  tracker.effWeight = (tracker.effWeight * decay) + 1.0
  tracker.weightedSum = (tracker.weightedSum * decay) + observedValue
  tracker.samples = (tracker.samples or 0) + 1
  tracker.estimate = ((kappa * tracker.priorMean) + tracker.weightedSum) / (kappa + tracker.effWeight)
  return tracker.estimate
end

function Learner:ObserveKill(state, killSeconds)
  if type(state) ~= "table" or type(state.killPace) ~= "table" then
    return Learner.DEFAULT_KILL_SECONDS
  end
  local obs = Sanitize.SafeNum(killSeconds)
  if not obs or obs <= 0 then
    return state.killPace.estimate
  end
  -- Clamp extreme AFK outliers softly while preserving signal
  obs = math_min(180, math_max(1.0, obs))
  return updateShrinkage(state.killPace, obs)
end

function Learner:ObserveQuestXp(state, observedXp, expectedXp)
  if type(state) ~= "table" or type(state.questXpScale) ~= "table" then
    return 1.0
  end
  local obs = Sanitize.SafeNum(observedXp)
  local exp = Sanitize.SafeNum(expectedXp)
  if not obs or not exp or obs <= 0 or exp <= 0 then
    return state.questXpScale.estimate
  end
  local ratio = math_min(3.0, math_max(0.1, obs / exp))
  return updateShrinkage(state.questXpScale, ratio)
end

function Learner:ObserveVisit(state, mapId, x, y, died)
  if type(state) ~= "table" then
    return 0.05
  end
  state.deathSpots = state.deathSpots or {}
  local key = makeCellKey(mapId, x, y)
  local cell = state.deathSpots[key]
  if not cell then
    cell = { weightedDeaths = 0, weightedVisits = 0, samples = 0 }
    state.deathSpots[key] = cell
  end
  local decay = (state.killPace and state.killPace.decay) or Learner.DEFAULT_DECAY
  cell.weightedVisits = (cell.weightedVisits * decay) + 1.0
  cell.weightedDeaths = (cell.weightedDeaths * decay) + (died and 1.0 or 0.0)
  cell.samples = cell.samples + 1
  return self:GetDeathRisk(state, mapId, x, y)
end

function Learner:GetKillSeconds(state)
  if type(state) == "table" and type(state.killPace) == "table" then
    return Sanitize.SafeNum(state.killPace.estimate, Learner.DEFAULT_KILL_SECONDS)
  end
  return Learner.DEFAULT_KILL_SECONDS
end

function Learner:GetQuestXpScale(state)
  if type(state) == "table" and type(state.questXpScale) == "table" then
    return Sanitize.SafeNum(state.questXpScale.estimate, 1.0)
  end
  return 1.0
end

function Learner:GetDeathRisk(state, mapId, x, y)
  local alpha = Learner.DEFAULT_DEATH_PRIOR_ALPHA
  local beta = Learner.DEFAULT_DEATH_PRIOR_BETA
  if type(state) ~= "table" or type(state.deathSpots) ~= "table" then
    return alpha / (alpha + beta)
  end
  local key = makeCellKey(mapId, x, y)
  local cell = state.deathSpots[key]
  if not cell then
    return alpha / (alpha + beta)
  end
  return (alpha + cell.weightedDeaths) / (alpha + beta + cell.weightedVisits)
end

function Learner:Export(state)
  local avgKill = self:GetKillSeconds(state)
  local kpm = (avgKill > 0) and (60.0 / avgKill) or 3.0
  local samples = (type(state) == "table" and state.killPace and state.killPace.samples) or 0
  return {
    killsPerMinute = kpm,
    avgKillSeconds = avgKill,
    travelSpeedFactor = (type(state) == "table" and Sanitize.SafeNum(state.travelSpeedFactor, 1.0)) or 1.0,
    uptimeRatio = (type(state) == "table" and Sanitize.SafeNum(state.uptimeRatio, 0.85)) or 0.85,
    sampleCount = samples,
    questXpScale = self:GetQuestXpScale(state),
  }
end

-- What is persisted (ForeverLevelAICharDB.learner): the sums of both trackers, the death cells and the two factors, as
-- plain numbers in a new table. Export is only a summary (no sums, no cells), so it cannot be saved and restored; this
-- is what NewState reads back. A missing or broken state saves as an empty one.
function Learner:Serialize(state)
  if type(state) ~= "table" then
    state = Learner.NewState()
  end
  local function tracker(t)
    t = type(t) == "table" and t or {}
    return {
      effWeight = Sanitize.SafeNum(t.effWeight, 0),
      weightedSum = Sanitize.SafeNum(t.weightedSum, 0),
      samples = math_floor(Sanitize.SafeNum(t.samples, 0)),
    }
  end
  local decay = type(state.killPace) == "table" and Sanitize.SafeNum(state.killPace.decay) or nil
  if not decay or decay <= 0 or decay >= 1 then
    decay = Learner.DEFAULT_DECAY
  end
  return {
    version = Learner.SAVE_VERSION,
    killPace = tracker(state.killPace),
    questXpScale = tracker(state.questXpScale),
    deathSpots = cleanCells(state.deathSpots, decay),
    travelSpeedFactor = Sanitize.SafeNum(state.travelSpeedFactor, 1.0),
    uptimeRatio = Sanitize.SafeNum(state.uptimeRatio, 0.85),
  }
end

-- The state the addon is learning into (Init.lua sets it at login); GetStats and the route plan read it.
function Learner:SetActive(state)
  Learner.active = type(state) == "table" and state or nil
end

function Learner:GetActive()
  return Learner.active
end

-- The Export summary plus the counters a view may want: questXpSamples, deathCells (cells with a visit) and deaths (the
-- decayed number of deaths over all cells). Called as GetStats(state), or the way the Shell does, pcall(Learner.GetStats,
-- Learner) / Learner:GetStats(): then the active state. Always a table (the defaults without a state).
function Learner.GetStats(selfOrState, state)
  if selfOrState == Learner then
    state = state or Learner.active
  elseif state == nil then
    state = selfOrState
  end
  if type(state) ~= "table" then
    state = nil
  end
  local stats = Learner:Export(state)
  local cells, deaths = 0, 0
  if state and type(state.deathSpots) == "table" then
    for _, cell in pairs(state.deathSpots) do
      if type(cell) == "table" then
        cells = cells + 1
        deaths = deaths + Sanitize.SafeNum(cell.weightedDeaths, 0)
      end
    end
  end
  stats.questXpSamples = (state and type(state.questXpScale) == "table" and math_floor(Sanitize.SafeNum(state.questXpScale.samples, 0))) or 0
  stats.deathCells = cells
  stats.deaths = deaths
  return stats
end

return Learner
