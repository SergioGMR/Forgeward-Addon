-- ForeverLevelAI Engine/Solver.lua
-- Multi-Objective Progression Utility Scorer across all 6 Strategy Presets + Custom Sliders,
-- Lv28-40 Mount Gold Runway Shadow-Price Protector (100g target),
-- Rolling-Horizon PC-PCOP Beam Search (B = 12) + Precedence-Preserving 2-opt Orderer,
-- Coroutine Frame-Budget Slicing (StepBudgetMs <= 1.5ms),
-- and Deterministic "Why this step?" Explanation Builder.
-- Clean-room GPL-3.0-or-later implementation (Strict WoW Lua 5.1).

local ADDON_NAME, ns = ...
ns = ns or {}
ns.Engine = ns.Engine or {}

local Sanitize = ns.Sanitize
local Travel = ns.Travel
local Learner = ns.Engine.Learner
local Solver = {}
ns.Engine.Solver = Solver

local type = type
local unpack = unpack
local pairs = pairs
local ipairs = ipairs
local math_max = math.max
local math_min = math.min
local math_floor = math.floor
local string_format = string.format
local table_insert = table.insert
local table_sort = table.sort
local coroutine_create = coroutine.create
local coroutine_resume = coroutine.resume
local coroutine_yield = coroutine.yield
local coroutine_status = coroutine.status

Solver.DEFAULT_BEAM_WIDTH = 12
Solver.MAX_STEP_BUDGET_MS = 1.5
Solver.MOUNT_TARGET_COPPER = 1000000 -- 100 gold riding + mount target at Lv40
Solver.MOUNT_LEVEL = 40 -- the simulation buys the mount when a branch has this level and MOUNT_TARGET_COPPER
Solver.MAX_LEVEL = 70
-- Plan() is the synchronous entry point: it cuts what it is given so one call stays cheap (beam cost ~ horizon * beam * N).
Solver.MAX_PLAN_EPISODES = 80
Solver.MAX_PLAN_BEAM_WIDTH = 16
Solver.MAX_PLAN_HORIZON = 10
Solver.TOO_HIGH_UTILITY_SCALE = 0.05 -- the gain of a tooHigh episode (a log quest far above the player) counts this much
Solver.FIRST_STEP_RATE_FLOOR = 0.92 -- the first-step shortcut may cost at most 8% of the plan's rate (never utility)
-- plan.offRoute (a quest of the log the plan left out) is "lowValue" when it would pay less than this share of the plan's rate
Solver.OFF_ROUTE_LOW_VALUE_RATIO = 0.5

-- XP needed to go from level N to N+1, indexed by N (levels 1-69). APPROXIMATION of the classic curve (1-59, as shipped
-- in 1.12) continued with a smooth TBC-like ramp for 60-69: the addon does not read the real client value, so a plan that
-- crosses a level is only as exact as this table. A caller that knows the real number can pass state.xpMax (XP needed for
-- the current level) and state.xp (XP already earned in it): the first level-up of the simulation uses them.
local XP_TO_NEXT = {
  400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600, -- 1-10
  8800, 10100, 11400, 12900, 14400, 16000, 17700, 19400, 21300, 23200, -- 11-20
  25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400, -- 21-30
  50800, 54500, 58600, 62800, 67100, 71600, 76100, 80800, 85700, 90700, -- 31-40
  95800, 101000, 106300, 111800, 117500, 123200, 129100, 135100, 141200, 147500, -- 41-50
  153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800, 494000, -- 51-60
  574700, 614400, 650300, 682300, 726800, 755700, 790600, 836700, 879900, -- 61-69
}

-- XP to go from `level` to the next one; 0 at the level cap. A level below 1 reads as 1.
function Solver.XpToNextLevel(level)
  local lvl = math_floor(Sanitize.SafeNum(level, 1))
  if lvl < 1 then
    lvl = 1
  end
  if lvl >= Solver.MAX_LEVEL then
    return 0
  end
  return XP_TO_NEXT[lvl] or 0
end

-- All 6 Strategy Presets matching @flai/shared-schema STRATEGY_PRESETS verbatim
Solver.PRESETS = {
  fastest = {
    xp = 1.0,
    gear = 0.25,
    gold = 0.1,
    prof = 0.05,
    unlock = 0.35,
    rep = 0.05,
    comp = 0.0,
    riskPenalty = 0.2,
  },
  balanced = {
    xp = 0.8,
    gear = 0.45,
    gold = 0.3,
    prof = 0.25,
    unlock = 0.4,
    rep = 0.25,
    comp = 0.2,
    riskPenalty = 0.35,
  },
  hardcore = {
    xp = 0.65,
    gear = 0.65,
    gold = 0.3,
    prof = 0.35,
    unlock = 0.4,
    rep = 0.2,
    comp = 0.1,
    riskPenalty = 1.25,
  },
  economy = {
    xp = 0.55,
    gear = 0.3,
    gold = 1.0,
    prof = 0.85,
    unlock = 0.35,
    rep = 0.35,
    comp = 0.15,
    riskPenalty = 0.3,
  },
  dungeon_gear = {
    xp = 0.7,
    gear = 1.0,
    gold = 0.25,
    prof = 0.2,
    unlock = 0.55,
    rep = 0.35,
    comp = 0.15,
    riskPenalty = 0.4,
  },
  completionist = {
    xp = 0.5,
    gear = 0.4,
    gold = 0.3,
    prof = 0.5,
    unlock = 0.6,
    rep = 0.85,
    comp = 1.0,
    riskPenalty = 0.3,
  },
}

local WEIGHT_KEYS = { "xp", "gear", "gold", "prof", "unlock", "rep", "comp", "riskPenalty" }

function Solver.GetPresetWeights(presetName)
  local preset = Solver.PRESETS[presetName]
  if not preset then
    return nil
  end
  local copy = {}
  for _, k in ipairs(WEIGHT_KEYS) do
    copy[k] = preset[k]
  end
  return copy
end

-- Weights set by SetWeights: the default of CreatePlanJob/PlanRoute/Plan when options carry neither weights nor a preset.
local storedWeights = nil
local storedPreset = nil

function Solver.ResolveWeights(presetOrWeights, customOverrides)
  local base
  if type(presetOrWeights) == "string" then
    base = Solver.GetPresetWeights(presetOrWeights) or Solver.GetPresetWeights("balanced")
  elseif type(presetOrWeights) == "table" then
    base = Solver.GetPresetWeights("balanced")
    for _, k in ipairs(WEIGHT_KEYS) do
      local v = Sanitize.SafeNum(presetOrWeights[k])
      if v and v >= 0 then
        base[k] = v
      end
    end
  else
    base = Solver.GetPresetWeights("balanced")
  end

  if type(customOverrides) == "table" then
    for _, k in ipairs(WEIGHT_KEYS) do
      local v = Sanitize.SafeNum(customOverrides[k])
      if v and v >= 0 then
        base[k] = v
      end
    end
  end

  return base
end

-- Stores the default weights (sanitised through ResolveWeights: only the preset keys, finite numbers >= 0; anything
-- missing keeps the balanced value). `presetName` is only a label for the result ("custom" from the UI's sliders); with no
-- weights table a valid preset name stands in for them. Returns true when stored, false (nothing changed) when neither a
-- table nor a preset name gives weights. Callable as Solver:SetWeights(w, key) or pcall(Solver.SetWeights, Solver, w, key).
function Solver:SetWeights(weights, presetName)
  local resolved
  if type(weights) == "table" then
    resolved = Solver.ResolveWeights(weights)
  elseif type(presetName) == "string" and Solver.PRESETS[presetName] then
    resolved = Solver.GetPresetWeights(presetName)
  else
    return false
  end
  storedWeights = resolved
  storedPreset = (type(presetName) == "string" and presetName ~= "") and presetName or nil
  return true
end

-- A copy of the stored default weights (the balanced preset when none were stored).
function Solver:GetWeights()
  local src = storedWeights or Solver.GetPresetWeights("balanced")
  local copy = {}
  for _, k in ipairs(WEIGHT_KEYS) do
    copy[k] = src[k]
  end
  return copy
end

-- Lv28-40 Mount Gold Runway Shadow-Price Protector (100g = 1,000,000 copper target)
function Solver:ComputeMountShadowPrice(playerLevel, copper, hasMount)
  local lvl = Sanitize.SafeNum(playerLevel, 1)
  local goldCopper = math_max(0, Sanitize.SafeNum(copper, 0))
  local target = Solver.MOUNT_TARGET_COPPER

  if hasMount == true or lvl < 28 or lvl > 40 or goldCopper >= target then
    return {
      active = false,
      targetCopper = target,
      deficitCopper = math_max(0, target - goldCopper),
      urgency = 0,
      goldMultiplier = 1.0,
      deferNonCoreSpells = false,
    }
  end

  local deficit = target - goldCopper
  local deficitRatio = deficit / target
  local urgency = (lvl - 27) / 13.0 -- scales smoothly from Lv28 (0.077) to Lv40 (1.0)
  local goldMultiplier = 1.0 + (3.0 * deficitRatio * urgency)
  local deferNonCoreSpells = (deficitRatio > 0.15)

  return {
    active = true,
    targetCopper = target,
    deficitCopper = deficit,
    urgency = urgency,
    goldMultiplier = goldMultiplier,
    deferNonCoreSpells = deferNonCoreSpells,
  }
end

local function estimateTravelSeconds(fromPos, episode, state)
  if episode.travelSeconds ~= nil then
    return math_max(0, Sanitize.SafeNum(episode.travelSeconds, 0))
  end
  -- A step with no place (Episodes marks it noPoint), or one that leaves such a step, cannot be measured: the unknown-walk
  -- time of the travel module, never 0.
  if episode.noPoint == true or (type(fromPos) == "table" and fromPos.noPoint == true) then
    -- the same walk the travel module charges for two maps it cannot measure: UNKNOWN_WALK_SECONDS / speed (mount, speedFactor)
    if Travel and Travel.EstimateDirectWalkSeconds then
      return Travel:EstimateDirectWalkSeconds({ mapId = -1 }, { mapId = -2 }, state)
    end
    return 240
  end
  -- Every pair of steps: the point-to-point cost (walk, or walk + known flights + walk) when both ends have a place.
  -- state is the simulated branch state, so walking speed follows its mount and the flights its known nodes.
  if Travel and Travel.PointCost and fromPos then
    local seconds = Travel:PointCost(fromPos, episode, state)
    if seconds then
      return seconds
    end
  end
  if Travel and fromPos and episode.zoneName and fromPos.zoneName and episode.zoneName ~= fromPos.zoneName then
    local route = Travel:Route(fromPos.zoneName, episode.zoneName, state)
    if route and route.reachable and route.totalSeconds < math.huge then
      return route.totalSeconds
    end
  end
  if Travel and fromPos then
    return Travel:EstimateDirectWalkSeconds(fromPos, episode, state)
  end
  return 30
end

-- A ranking preference, not an XP formula. The beam calls it again after a
-- simulated level-up. It must not change actual XP, gold or travel estimates.
function Solver.LevelFit(questLevel, playerLevel)
  local q, p = Sanitize.SafeNum(questLevel), Sanitize.SafeNum(playerLevel)
  if not q or not p or q < 1 or p < 1 then return 1 end
  local d = q - p
  if d >= 4 then return Solver.TOO_HIGH_UTILITY_SCALE end
  if d >= 3 then return 0.65 end
  if d >= 2 then return 0.85 end
  if d >= -2 then return 1 end
  return math_max(0.25, 1 + (d + 2) * 0.10)
end

function Solver:ScoreEpisode(episode, state, weights, context)
  context = context or {}
  local w = weights or Solver.GetPresetWeights("balanced")
  local learnerState = context.learnerState or (state and state.learnerState)
  local mountRunway = context.mountRunway or self:ComputeMountShadowPrice(
    state and state.level or 1,
    state and state.copper or 0,
    state and state.hasMount
  )

  local xpScale = (Learner and learnerState) and Learner:GetQuestXpScale(learnerState) or 1.0
  local killSecs = (Learner and learnerState) and Learner:GetKillSeconds(learnerState) or 18.0

  local questXp = math_max(0, Sanitize.SafeNum(episode.questXp, 0) * xpScale)
  local mobXp = math_max(0, Sanitize.SafeNum(episode.mobXp, 0))
  local gearEqXp = math_max(0, Sanitize.SafeNum(episode.gearEqXp, 0))

  -- Gold conversion: ~1 gold (10,000c) ~= 450 equivalent XP baseline, amplified by Mount Runway shadow price
  local netCopper = Sanitize.SafeNum(episode.goldCopper, 0)
  local goldCostCopper = Sanitize.SafeNum(episode.goldCostCopper, 0)
  local effectiveGoldCopper = netCopper - goldCostCopper
  local goldEqXp = (effectiveGoldCopper / 10000.0) * 450.0 * mountRunway.goldMultiplier

  -- Deferrable trainer spell protection during Mount Gold Runway
  if mountRunway.deferNonCoreSpells and episode.spellTag == "deferrable" then
    goldEqXp = goldEqXp - (1500.0 * mountRunway.urgency)
  end

  local profEqXp = math_max(0, Sanitize.SafeNum(episode.profValue, 0))
  local unlockEqXp = math_max(0, Sanitize.SafeNum(episode.unlockValue or episode.downstreamXp, 0))
  local repEqXp = math_max(0, Sanitize.SafeNum(episode.repValue, 0))
  local compEqXp = math_max(0, Sanitize.SafeNum(episode.compValue, 0))

  local fromPos = context.fromPos or state
  local travelSeconds = estimateTravelSeconds(fromPos, episode, state)
  local expectedKills = math_max(0, Sanitize.SafeNum(episode.expectedKills, 0))
  local combatSeconds = (episode.combatSeconds ~= nil)
    and math_max(0, Sanitize.SafeNum(episode.combatSeconds, 0))
    or (expectedKills * killSecs)
  local overheadSeconds = math_max(0, Sanitize.SafeNum(episode.overheadSeconds, 15))
  local totalSeconds = math_max(15, travelSeconds + combatSeconds + overheadSeconds)
  local totalMinutes = totalSeconds / 60.0

  -- Risk penalty: combines episode intrinsic deathRisk with empirical Learner death-spot risk
  local epRisk = Sanitize.SafeNum(episode.deathRisk, 0)
  local empRisk = 0
  if Learner and learnerState and episode.mapId then
    empRisk = Learner:GetDeathRisk(learnerState, episode.mapId, episode.x or 50, episode.y or 50)
  end
  local combinedRisk = math_max(epRisk, empRisk)
  -- Hardcore / high-riskPenalty dramatically penalizes risky episodes (corpse run / character loss EV)
  local deathPenaltyXp = 9000.0
  local riskPenaltyXp = (w.riskPenalty or 0.35) * combinedRisk * deathPenaltyXp

  local gainUtility = (w.xp * (questXp + mobXp))
    + (w.gear * gearEqXp)
    + (w.gold * goldEqXp)
    + (w.prof * profEqXp)
    + (w.unlock * unlockEqXp)
    + (w.rep * repEqXp)
    + (w.comp * compEqXp)
  local playerLevel = state and Sanitize.SafeNum(state.level)
  local fit = Solver.LevelFit(episode.level, playerLevel)
  if episode.tooHigh == true then
    local level, above = Sanitize.SafeNum(episode.level), Sanitize.SafeNum(episode.levelAbove)
    if not level or not playerLevel or not above or level > playerLevel + above then
      fit = Solver.TOO_HIGH_UTILITY_SCALE
    end
  end
  if episode.readyToTurnIn then fit = 1 end
  if gainUtility > 0 then gainUtility = gainUtility * fit end
  local netUtility = gainUtility - riskPenaltyXp

  local utilityPerMin = netUtility / totalMinutes

  return {
    episodeId = episode.id,
    title = episode.title or tostring(episode.id),
    episode = episode,
    utilityPerMin = utilityPerMin,
    levelFit = fit,
    playerLevel = playerLevel,
    netUtility = netUtility,
    questXp = questXp,
    mobXp = mobXp,
    gearEqXp = gearEqXp,
    goldEqXp = goldEqXp,
    profEqXp = profEqXp,
    unlockEqXp = unlockEqXp,
    repEqXp = repEqXp,
    compEqXp = compEqXp,
    riskPenaltyXp = riskPenaltyXp,
    deathRisk = combinedRisk,
    -- a synthetic or template episode that survived the real-data-first rule (nothing real covers its zone and band)
    placeholder = (episode.synthetic == true or episode.template == true) or nil,
    travelSeconds = travelSeconds,
    combatSeconds = combatSeconds,
    totalSeconds = totalSeconds,
    totalMinutes = totalMinutes,
    mountRunwayActive = mountRunway.active,
    -- the weights this score used and the rewards the data could not price (the "Why this step?" panel shows both)
    weights = w,
    gearUnknown = episode.gearUnknown == true or nil,
    repUnknown = episode.repUnknown == true or nil,
  }
end

-- The reasons of a step as data: the engine names a locale key and the values, the UI (UI/Why.lua, UI/HUD.lua) looks the key
-- up in the language of the client. The English text here is the format a locale file may replace (same placeholders, same
-- order); it is also what explanation.reasons carries, for anything that reads the plain strings.
Solver.REASON_TEXT = {
  REASON_YIELDS_XP = "Yields %.0f XP (%.0f quest + %.0f mob) in %.1f min",
  REASON_GEAR = "Gear upgrade worth ~%.0f eq-XP",
  REASON_LEVEL_FIT = "Quest level %d, character level %d. Priority reduced by %.0f%%",
  REASON_BNET_GEAR = "Possible upgrade from Battle.net, item #%d (+%d item levels)",
  REASON_BNET_XP = "XP estimate informed by Battle.net",
  REASON_GOLD_RUNWAY = "High gold value boosted by Lv28-40 100g Mount Runway (%.0f eq-XP)",
  REASON_GOLD_STRONG = "Strong gold return (%.0f eq-XP)",
  REASON_UNLOCK = "Unlocks downstream chain value (%.0f eq-XP)",
  REASON_PROF = "Advances profession efficiency (%.0f eq-XP)",
  REASON_RISK_LOW = "Low combat hazard risk",
  REASON_RISK = "Includes risk penalty (-%.0f utility for %.0f%% hazard)",
  REASON_PLACEHOLDER = "Placeholder data (synthetic or template): no real data covers this zone and level band",
  REASON_FALLBACK = "Highest utility-per-minute step for strategy %s",
}

-- { key, fmt, args }: string.format(fmt, unpack(args)) is the English reason.
local function makeReason(key, ...)
  return { key = key, fmt = Solver.REASON_TEXT[key], args = { ... } }
end

function Solver:BuildExplanation(scoredStep, runnerUpStep, presetName)
  local items = {}
  local s = scoredStep
  local xpTotal = (s.questXp or 0) + (s.mobXp or 0)
  if xpTotal > 0 then
    table_insert(items, makeReason("REASON_YIELDS_XP", xpTotal, s.questXp or 0, s.mobXp or 0, s.totalMinutes or 1))
  end
  local ep = s.episode or {}
  if (s.levelFit or 1) < 1 and ep.level and s.playerLevel then
    table_insert(items, makeReason("REASON_LEVEL_FIT", ep.level, s.playerLevel, (1 - s.levelFit) * 100))
  end
  if ep.xpFromCompanion then table_insert(items, makeReason("REASON_BNET_XP")) end
  if ep.rewardId and ep.rewardLevels then
    table_insert(items, makeReason("REASON_BNET_GEAR", ep.rewardId, ep.rewardLevels))
  elseif (s.gearEqXp or 0) > 100 then
    table_insert(items, makeReason("REASON_GEAR", s.gearEqXp))
  end
  if (s.goldEqXp or 0) > 200 then
    if s.mountRunwayActive then
      table_insert(items, makeReason("REASON_GOLD_RUNWAY", s.goldEqXp))
    else
      table_insert(items, makeReason("REASON_GOLD_STRONG", s.goldEqXp))
    end
  end
  if (s.unlockEqXp or 0) > 100 then
    table_insert(items, makeReason("REASON_UNLOCK", s.unlockEqXp))
  end
  if (s.profEqXp or 0) > 100 then
    table_insert(items, makeReason("REASON_PROF", s.profEqXp))
  end
  if (s.deathRisk or 0) <= 0.05 then
    table_insert(items, makeReason("REASON_RISK_LOW"))
  else
    table_insert(items, makeReason("REASON_RISK", s.riskPenaltyXp or 0, (s.deathRisk or 0) * 100))
  end
  if s.placeholder then
    table_insert(items, makeReason("REASON_PLACEHOLDER"))
  end
  if #items == 0 then
    table_insert(items, makeReason("REASON_FALLBACK", tostring(presetName or "balanced")))
  end
  local reasons = {}
  for i, item in ipairs(items) do
    reasons[i] = string_format(item.fmt, unpack(item.args))
  end

  local oppCost = 0
  if runnerUpStep and type(runnerUpStep.utilityPerMin) == "number" then
    oppCost = math_max(0, (s.utilityPerMin or 0) - runnerUpStep.utilityPerMin)
  end

  -- every component as a number (the panel draws one bar each). goldEqXp keeps its sign: a purchase is a cost. The weights
  -- are a copy of the ones that scored the step, so the panel can show what the preset asked for.
  local weights = nil
  if type(s.weights) == "table" then
    weights = {}
    for _, k in ipairs(WEIGHT_KEYS) do
      weights[k] = Sanitize.SafeNum(s.weights[k], 0)
    end
  end
  return {
    episodeId = tostring(s.episodeId),
    title = tostring(s.title),
    preset = presetName,
    utilityPerMin = s.utilityPerMin or 0,
    questXp = math_max(0, s.questXp or 0),
    mobXp = math_max(0, s.mobXp or 0),
    gearEqXp = math_max(0, s.gearEqXp or 0),
    goldEqXp = s.goldEqXp or 0,
    profEqXp = math_max(0, s.profEqXp or 0),
    unlockEqXp = math_max(0, s.unlockEqXp or 0),
    repEqXp = math_max(0, s.repEqXp or 0),
    compEqXp = math_max(0, s.compEqXp or 0),
    riskPenaltyXp = math_max(0, s.riskPenaltyXp or 0),
    travelSeconds = math_max(0, s.travelSeconds or 0),
    combatSeconds = math_max(0, s.combatSeconds or 0),
    totalMinutes = math_max(0, s.totalMinutes or 0),
    opportunityCost = oppCost,
    weights = weights,
    gearUnknown = s.gearUnknown == true or nil,
    repUnknown = s.repUnknown == true or nil,
    reasons = reasons,
    reasonItems = items,
  }
end

local function prereqsSatisfied(episode, doneSet, knownEpisodeSet)
  if type(episode.prereqEpisodeIds) ~= "table" then
    return true
  end
  for _, pid in ipairs(episode.prereqEpisodeIds) do
    -- Only block if the prerequisite is part of the current planning universe or explicitly unmet
    if knownEpisodeSet[pid] and not doneSet[pid] then
      return false
    end
  end
  return true
end

-- How many tier inversions a sequence has: the pairs where an episode that is not `priority` (Episodes sets it on the quests of
-- the log and of the player's zone) comes before a priority one. 0 is a sequence that keeps the priority tier first. Episodes
-- without the flag (a hand-built list) are all "not priority", so every order has 0.
-- The refinement steps compare a candidate with the order it replaces and never accept MORE inversions: a priority episode
-- that needs a non-priority one (a priority quest after a tooHigh quest of the log) leaves the beam's order with an
-- inversion nobody can remove, and an absolute test would reject every candidate and switch the refinement off.
local function priorityInversions(order, epById)
  local restSeen = 0
  local inversions = 0
  for _, epId in ipairs(order) do
    local ep = epById[epId]
    if ep and ep.priority == true then
      inversions = inversions + restSeen
    else
      restSeen = restSeen + 1
    end
  end
  return inversions
end

local function isSequencePrecedenceValid(order, epById, knownEpisodeSet)
  local seen = {}
  for _, epId in ipairs(order) do
    local ep = epById[epId]
    if ep and not prereqsSatisfied(ep, seen, knownEpisodeSet) then
      return false
    end
    seen[epId] = true
  end
  return true
end

-- Simulated character state of one branch: { level, xp, xpNeed, copper, hasMount } layered over the real state (a
-- metatable __index, one per job) so Travel and the learner still read everything else (class, speedFactor,
-- learnerState...) from it. A branch step makes at most one small table; a step that changes neither xp nor copper shares
-- its parent's. The mount runway of a sim is computed on first use and kept on it.
local function newBaseSim(state, mt)
  local sim = {}
  local level = math_floor(Sanitize.SafeNum(state and state.level, 1))
  level = math_min(Solver.MAX_LEVEL, math_max(1, level))
  sim.level = level
  sim.xp = math_max(0, Sanitize.SafeNum(state and state.xp, 0))
  local need = Sanitize.SafeNum(state and state.xpMax, 0)
  sim.xpNeed = (need > 0) and need or Solver.XpToNextLevel(level)
  sim.copper = math_max(0, Sanitize.SafeNum(state and state.copper, 0))
  -- the same purchase rule as advanceSim: a character that starts with MOUNT_LEVEL and the mount gold already has it
  sim.hasMount = (state and state.hasMount == true)
    or (level >= Solver.MOUNT_LEVEL and sim.copper >= Solver.MOUNT_TARGET_COPPER)
  return setmetatable(sim, mt)
end

local function simRunway(sim)
  local runway = sim.runway
  if not runway then
    runway = Solver:ComputeMountShadowPrice(sim.level, sim.copper, sim.hasMount)
    sim.runway = runway
  end
  return runway
end

-- The sim after `sc` (a ScoreEpisode result): quest + mob xp (level-ups through XpToNextLevel), gold reward minus cost,
-- and the mount, bought when the branch has MOUNT_LEVEL and MOUNT_TARGET_COPPER (the price is not deducted: once the
-- mount is owned the copper no longer feeds the runway).
local function advanceSim(sim, sc, mt)
  local ep = sc.episode
  local gain = (sc.questXp or 0) + (sc.mobXp or 0)
  local dCopper = Sanitize.SafeNum(ep.goldCopper, 0) - Sanitize.SafeNum(ep.goldCostCopper, 0)
  if gain == 0 and dCopper == 0 then
    return sim
  end
  local level, xp, need = sim.level, sim.xp + gain, sim.xpNeed
  while level < Solver.MAX_LEVEL and need > 0 and xp >= need do
    xp = xp - need
    level = level + 1
    need = Solver.XpToNextLevel(level)
  end
  if level >= Solver.MAX_LEVEL then
    xp, need = 0, 0
  end
  local copper = math_max(0, sim.copper + dCopper)
  return setmetatable({
    level = level,
    xp = xp,
    xpNeed = need,
    copper = copper,
    hasMount = sim.hasMount or (level >= Solver.MOUNT_LEVEL and copper >= Solver.MOUNT_TARGET_COPPER),
  }, mt)
end

local function evaluateOrder(order, epById, state, weights, context)
  local curPos = state
  local totalUtil = 0
  local totalMin = 0
  local scoredSteps = {}
  local sim = context.baseSim
  for _, epId in ipairs(order) do
    local ep = epById[epId]
    local sc = Solver:ScoreEpisode(ep, sim, weights, {
      fromPos = curPos,
      learnerState = context.learnerState,
      mountRunway = simRunway(sim),
    })
    totalUtil = totalUtil + sc.netUtility
    totalMin = totalMin + sc.totalMinutes
    sim = advanceSim(sim, sc, context.simMt)
    sc.levelAfter = sim.level
    sc.copperAfter = sim.copper
    sc.mountAfter = sim.hasMount
    table_insert(scoredSteps, sc)
    curPos = ep
  end
  local rate = (totalMin > 0) and (totalUtil / totalMin) or 0
  return rate, totalUtil, totalMin, scoredSteps
end

local function getClockMs(customClock)
  if type(customClock) == "function" then
    return customClock()
  end
  local dbgStop = _G and _G.debugprofilestop
  if type(dbgStop) == "function" then
    return dbgStop()
  end
  if type(GetTime) == "function" then
    return GetTime() * 1000.0
  end
  return 0
end

function Solver:CreatePlanJob(episodes, state, options)
  options = options or {}
  local epList = episodes or {}
  -- Real data first (Core/RealFirst.lua): a synthetic or template episode is left out when real episodes cover its
  -- zone (episode.zoneId) AND level band (episode.level) together. options.realReference is the pool that says
  -- whether real data exists (default: the episodes themselves); options.preferReal = false switches the rule off.
  local excludedEpisodeIds = {}
  local RealFirst = ns.RealFirst
  if RealFirst and type(options) == "table" and options.preferReal ~= false and type(epList) == "table" then
    local kept, excluded = RealFirst.Prefer(epList, {
      level = function(e) return e.level end,
      zone = function(e) return e.zoneId end,
      reference = options.realReference,
    })
    if #excluded > 0 then
      epList = kept
      for _, e in ipairs(excluded) do
        excludedEpisodeIds[#excludedEpisodeIds + 1] = e.id
      end
    end
  end
  -- weights: options.weights, else an explicit options.preset, else the stored defaults (SetWeights), else balanced
  local presetName
  local weightsSource
  if type(options.weights) == "table" then
    presetName = type(options.preset) == "string" and options.preset or storedPreset or "balanced"
    weightsSource = options.weights
  elseif type(options.preset) == "string" then
    presetName = options.preset
    weightsSource = options.preset
  elseif storedWeights then
    presetName = storedPreset or "balanced"
    weightsSource = storedWeights
  else
    presetName = "balanced"
    weightsSource = "balanced"
  end
  local weights = Solver.ResolveWeights(weightsSource, options.customWeights)
  local beamWidth = math_max(1, math_floor(Sanitize.SafeNum(options.beamWidth, Solver.DEFAULT_BEAM_WIDTH)))
  local horizon = math_min(#epList, math_max(1, math_floor(Sanitize.SafeNum(options.horizon, math_min(8, math_max(1, #epList))))))
  local defaultBudget = math_min(Solver.MAX_STEP_BUDGET_MS, math_max(0.1, Sanitize.SafeNum(options.stepBudgetMs, Solver.MAX_STEP_BUDGET_MS)))
  local clockFn = options.clockMs

  local jobState = {
    yields = 0,
    stepsEvaluated = 0,
    sliceStartMs = 0,
    activeBudgetMs = defaultBudget,
  }

  local function maybeYield()
    jobState.stepsEvaluated = jobState.stepsEvaluated + 1
    local nowMs = getClockMs(clockFn)
    if (nowMs - jobState.sliceStartMs) >= jobState.activeBudgetMs then
      jobState.yields = jobState.yields + 1
      coroutine_yield({
        progress = math_min(0.99, jobState.stepsEvaluated / math_max(1, #epList * beamWidth)),
        stepsEvaluated = jobState.stepsEvaluated,
        yields = jobState.yields,
      })
    end
  end

  local co = coroutine_create(function()
    -- level, xp and gold change along every branch: each node carries a simulated state (see advanceSim)
    local simMt = { __index = state }
    local baseSim = newBaseSim(state, simMt)
    local mountRunway = simRunway(baseSim)
    local ctx = {
      learnerState = options.learnerState or (state and state.learnerState),
      mountRunway = mountRunway,
      baseSim = baseSim,
      simMt = simMt,
    }

    if #epList == 0 then
      return {
        preset = presetName,
        weights = weights,
        mountRunway = mountRunway,
        steps = {},
        explanations = {},
        excludedEpisodeIds = excludedEpisodeIds,
        totalUtility = 0,
        totalMinutes = 0,
        utilityPerMin = 0,
        yields = jobState.yields,
      }
    end

    local epById = {}
    local knownSet = {}
    for _, ep in ipairs(epList) do
      epById[ep.id] = ep
      knownSet[ep.id] = true
    end

    -- Rolling-Horizon PC-PCOP Beam Search (B = 12)
    local beam = {
      {
        order = {},
        done = {},
        pos = state,
        sim = baseSim,
        totalUtil = 0,
        totalMin = 0,
        rate = 0,
      },
    }

    -- Track immediate single-step scores from start for opportunityCost calculation
    local initialScored = {}
    for _, ep in ipairs(epList) do
      if prereqsSatisfied(ep, {}, knownSet) then
        local sc = Solver:ScoreEpisode(ep, baseSim, weights, {
          fromPos = state,
          learnerState = ctx.learnerState,
          mountRunway = mountRunway,
        })
        table_insert(initialScored, sc)
      end
      maybeYield()
    end
    table_sort(initialScored, function(a, b)
      if a.utilityPerMin ~= b.utilityPerMin then
        return a.utilityPerMin > b.utilityPerMin
      end
      return tostring(a.episodeId) < tostring(b.episodeId)
    end)

    for _ = 1, horizon do
      local nextBeam = {}
      for _, node in ipairs(beam) do
        local expandedAny = false
        -- the priority tier first: while a priority episode can still be taken, the rest waits (it is planned after them)
        local priorityOnly = false
        for _, ep in ipairs(epList) do
          if ep.priority == true and not node.done[ep.id] and prereqsSatisfied(ep, node.done, knownSet) then
            priorityOnly = true
            break
          end
        end
        for _, ep in ipairs(epList) do
          if not node.done[ep.id] and prereqsSatisfied(ep, node.done, knownSet)
            and (not priorityOnly or ep.priority == true) then
            expandedAny = true
            local sc = Solver:ScoreEpisode(ep, node.sim, weights, {
              fromPos = node.pos,
              learnerState = ctx.learnerState,
              mountRunway = simRunway(node.sim),
            })
            local nextOrder = {}
            for i = 1, #node.order do nextOrder[i] = node.order[i] end
            table_insert(nextOrder, ep.id)

            local nextDone = {}
            for k, v in pairs(node.done) do nextDone[k] = v end
            nextDone[ep.id] = true

            local nextUtil = node.totalUtil + sc.netUtility
            local nextMin = node.totalMin + sc.totalMinutes
            local nextRate = (nextMin > 0) and (nextUtil / nextMin) or 0
            -- Favor strong immediate first step slightly (discounting future horizon) so greedy top-1 aligns cleanly
            local rankScore = nextRate + ((#nextOrder == 1) and (sc.utilityPerMin * 0.15) or 0)

            table_insert(nextBeam, {
              order = nextOrder,
              done = nextDone,
              pos = ep,
              sim = advanceSim(node.sim, sc, simMt),
              totalUtil = nextUtil,
              totalMin = nextMin,
              rate = nextRate,
              rankScore = rankScore,
            })
            maybeYield()
          end
        end
        if not expandedAny then
          table_insert(nextBeam, node)
        end
      end

      if #nextBeam == 0 then
        break
      end

      table_sort(nextBeam, function(a, b)
        local ra = a.rankScore or a.rate
        local rb = b.rankScore or b.rate
        if ra ~= rb then
          return ra > rb
        end
        return tostring(a.order[1] or "") < tostring(b.order[1] or "")
      end)

      beam = {}
      local keep = math_min(beamWidth, #nextBeam)
      for i = 1, keep do
        beam[i] = nextBeam[i]
      end
    end

    local best = beam[1]
    local bestOrder = {}
    for i = 1, #best.order do
      bestOrder[i] = best.order[i]
    end

    -- Precedence-Preserving 2-opt Local Refinement
    local bestRate, bestUtil, bestMin, bestSteps = evaluateOrder(bestOrder, epById, state, weights, ctx)
    local bestInversions = priorityInversions(bestOrder, epById)
    local improved = true
    local maxPasses = 4
    local pass = 0
    while improved and pass < maxPasses and #bestOrder >= 3 do
      improved = false
      pass = pass + 1
      for i = 1, #bestOrder - 1 do
        for j = i + 1, #bestOrder do
          local cand = {}
          for k = 1, i - 1 do cand[k] = bestOrder[k] end
          local revIdx = j
          for k = i, j do
            cand[k] = bestOrder[revIdx]
            revIdx = revIdx - 1
          end
          for k = j + 1, #bestOrder do cand[k] = bestOrder[k] end

          local candInversions = priorityInversions(cand, epById)
          if candInversions <= bestInversions and isSequencePrecedenceValid(cand, epById, knownSet) then
            local cRate, cUtil, cMin, cSteps = evaluateOrder(cand, epById, state, weights, ctx)
            if cRate > bestRate + 1e-6 then
              bestOrder = cand
              bestInversions = candInversions
              bestRate = cRate
              bestUtil = cUtil
              bestMin = cMin
              bestSteps = cSteps
              improved = true
            end
          end
          maybeYield()
        end
      end
    end

    -- First-step shortcut: put the best single step (by utility per minute) first when that costs the plan nothing that
    -- matters. It only MOVES a step the plan already contains (it never adds a step the search left out), the new order
    -- must respect every prerequisite, the plan's total utility must not drop (utility depends on the order through the
    -- simulated level and gold, e.g. the mount runway price), and the rate may fall at most to FIRST_STEP_RATE_FLOOR.
    if #bestSteps > 0 and #initialScored > 0 then
      -- the best single step of the first tier that can start (the priority one when there is any)
      local hasPriorityStart = false
      for _, sc in ipairs(initialScored) do
        local e = epById[sc.episodeId]
        if e and e.priority == true then
          hasPriorityStart = true
          break
        end
      end
      local topInit = initialScored[1]
      if hasPriorityStart then
        for _, sc in ipairs(initialScored) do
          local e = epById[sc.episodeId]
          if e and e.priority == true then
            topInit = sc
            break
          end
        end
      end
      local inPlan = false
      for _, id in ipairs(bestOrder) do
        if id == topInit.episodeId then
          inPlan = true
          break
        end
      end
      if inPlan and bestOrder[1] ~= topInit.episodeId then
        local reordered = { topInit.episodeId }
        for _, id in ipairs(bestOrder) do
          if id ~= topInit.episodeId then
            table_insert(reordered, id)
          end
        end
        if priorityInversions(reordered, epById) <= priorityInversions(bestOrder, epById)
          and isSequencePrecedenceValid(reordered, epById, knownSet) then
          local rRate, rUtil, rMin, rSteps = evaluateOrder(reordered, epById, state, weights, ctx)
          if rUtil >= bestUtil - 1e-6 and rRate >= bestRate - math.abs(bestRate) * (1 - Solver.FIRST_STEP_RATE_FLOOR) then
            bestOrder = reordered
            bestRate = rRate
            bestUtil = rUtil
            bestMin = rMin
            bestSteps = rSteps
          end
        end
      end
    end

    -- Turn in last (Episodes: waitEpisodeIds and turnInNow, soft: neither is a prerequisite, so the search above ignores them). A
    -- finished quest of the log that waits goes after the pending quests it waits for that the plan holds, and after the priority
    -- tier when one of them got no slot; a finished quest whose NPC is next to the player (turnInNow) goes first, after the near
    -- turn-ins already placed and the planned quests it needs. A turn-in the search left out gets a step: a waiting one takes the
    -- step of the last available quest, a near one also the step of the last waiting turn-in and then of the last pending quest
    -- (D2: it is always in the plan); a step that a planned quest needs is never taken. A waiting turn-in moves WITH the planned
    -- quests that need it (an available follow-up, through prereqEpisodeIds), a near one alone (it only moves earlier), and each
    -- change is accepted on its own only if the order still keeps every real prerequisite. The turn-ins get their slots here and
    -- only here: a rule that gives them priority over the pending quests goes in takeSlot and in the two lists built below.
    do
      local order = {}
      for i, id in ipairs(bestOrder) do order[i] = id end
      local changed = false
      local rank = {}
      for i, sc in ipairs(initialScored) do rank[sc.episodeId] = i end
      local function indexOf(list, id)
        for i, x in ipairs(list) do
          if x == id then return i end
        end
        return nil
      end
      local function prereqsOf(id)
        local e = epById[id]
        return e and type(e.prereqEpisodeIds) == "table" and e.prereqEpisodeIds or {}
      end
      -- the ids that `id` needs, directly or through others, as a set
      local function needs(id)
        local set, stack = {}, { id }
        while #stack > 0 do
          local cur = table.remove(stack)
          for _, pid in ipairs(prereqsOf(cur)) do
            if not set[pid] then
              set[pid] = true
              stack[#stack + 1] = pid
            end
          end
        end
        return set
      end
      -- the solver's own value order (the first step it would take), ties by id
      local function byValue(a, b)
        local ra, rb = rank[a.id] or math.huge, rank[b.id] or math.huge
        if ra ~= rb then return ra < rb end
        return tostring(a.id) < tostring(b.id)
      end
      local function isWaiting(e) return e ~= nil and e.readyToTurnIn == true and type(e.waitEpisodeIds) == "table" end
      local function isAvailable(e) return e ~= nil and e.inLog ~= true end
      local function isPending(e) return e ~= nil and e.inLog == true and e.readyToTurnIn ~= true end
      local function waitingCount()
        local n = 0
        for _, id in ipairs(order) do
          if isWaiting(epById[id]) then n = n + 1 end
        end
        return n
      end
      -- the order without its last step that `pred` accepts and no planned quest needs, or nil
      local function evict(pred)
        for i = #order, 1, -1 do
          if pred(epById[order[i]]) then
            local cut = {}
            for j, id in ipairs(order) do
              if j ~= i then cut[#cut + 1] = id end
            end
            if isSequencePrecedenceValid(cut, epById, knownSet) then return cut end
          end
        end
        return nil
      end
      -- `block` just after position `last` of `rest`, when that keeps every prerequisite
      local function move(block, rest, last)
        local out = {}
        for i = 1, last do out[#out + 1] = rest[i] end
        for _, id in ipairs(block) do out[#out + 1] = id end
        for i = last + 1, #rest do out[#out + 1] = rest[i] end
        if isSequencePrecedenceValid(out, epById, knownSet) then
          order = out
          changed = true
        end
      end
      -- a waiting turn-in: after the pending quests it waits for that are planned, else after the end of the priority tier; it
      -- only ever moves later, with the planned quests that need it
      local function placeWaiting(t)
        local moved, block, rest, at = { [t.id] = true }, { t.id }, {}, {}
        for _, id in ipairs(order) do
          if id ~= t.id then
            local dep = false
            for _, pid in ipairs(prereqsOf(id)) do
              if moved[pid] then dep = true break end
            end
            if dep then
              moved[id] = true
              block[#block + 1] = id
            else
              rest[#rest + 1] = id
              at[id] = #rest
            end
          end
        end
        local last, missing = 0, false
        for _, wid in ipairs(t.waitEpisodeIds) do
          if epById[wid] and wid ~= t.id then
            if at[wid] then
              if at[wid] > last then last = at[wid] end
            else
              missing = true
            end
          end
        end
        if missing then
          for i, id in ipairs(rest) do
            local e = epById[id]
            if e and e.priority == true and i > last then last = i end
          end
        end
        local from = indexOf(order, t.id)
        if from == nil and last == 0 then last = #rest end
        if from == nil or last + 1 > from then move(block, rest, last) end
      end
      -- a turn-in next to the player: first, after the near turn-ins already placed and the planned quests it needs; it only
      -- ever moves earlier, alone (what needs it stays where it was)
      local nearPlaced = {}
      local function placeNear(t)
        local rest, needed, last = {}, needs(t.id), 0
        for _, id in ipairs(order) do
          if id ~= t.id then
            rest[#rest + 1] = id
            if needed[id] or nearPlaced[id] then last = #rest end
          end
        end
        local from = indexOf(order, t.id)
        if from == nil or last + 1 < from then move({ t.id }, rest, last) end
        nearPlaced[t.id] = true
      end
      -- a free step for a turn-in the plan lacks; with `forNear` the last waiting turn-in and then the last pending quest give
      -- theirs when no available quest does
      local function takeSlot(forNear)
        if #order < horizon then return true end
        local cut = evict(isAvailable) or (forNear and (evict(isWaiting) or evict(isPending))) or nil
        if cut then order = cut end
        return cut ~= nil
      end
      local function insertLacking(t, place, forNear)
        local before = order
        if takeSlot(forNear) then
          place(t)
          if indexOf(order, t.id) == nil then order = before end
        end
      end
      -- the turn-ins of the plan (in its order) and then the ones it lacks (by value), for each of the two kinds
      local inPlan = {}
      for _, id in ipairs(bestOrder) do inPlan[id] = true end
      local waitHeld, waitLacking, nearHeld, nearLacking = {}, {}, {}, {}
      for _, id in ipairs(bestOrder) do
        local t = epById[id]
        if t and t.readyToTurnIn == true then
          if isWaiting(t) then
            waitHeld[#waitHeld + 1] = t
          elseif t.turnInNow == true then
            nearHeld[#nearHeld + 1] = t
          end
        end
      end
      for _, t in ipairs(epList) do
        if t.readyToTurnIn == true and not inPlan[t.id] then
          if isWaiting(t) then
            waitLacking[#waitLacking + 1] = t
          elseif t.turnInNow == true then
            nearLacking[#nearLacking + 1] = t
          end
        end
      end
      table.sort(waitLacking, byValue)
      table.sort(nearLacking, byValue)
      for _, t in ipairs(waitHeld) do placeWaiting(t) end
      for _, t in ipairs(waitLacking) do insertLacking(t, placeWaiting, false) end
      for _, t in ipairs(nearHeld) do placeNear(t) end
      for _, t in ipairs(nearLacking) do insertLacking(t, placeNear, true) end
      -- D6, more quests than steps: the pending quests that make a turn-in wait go first, and the waiting turn-ins take the steps
      -- that are left, always at least one. A pending quest of those the plan lacks (the solver's own value order) takes the step
      -- of the last available quest, else the step of the last waiting turn-in that no planned quest needs while more than one
      -- waiting turn-in is planned (a turn-in next to the player keeps its step), and goes where it adds the least travel, after
      -- the first step and the near turn-ins and before the first waiting turn-in. When no waiting turn-in is planned at all, the
      -- best one the plan lacks takes the step of the last pending quest that holds none, else of the last pending quest.
      local holder, anyWaiting = {}, false
      for _, t in ipairs(epList) do
        if isWaiting(t) then
          anyWaiting = true
          for _, wid in ipairs(t.waitEpisodeIds) do
            if isPending(epById[wid]) then holder[wid] = true end
          end
        end
      end
      if anyWaiting and #order >= horizon then
        local function present()
          local set = {}
          for _, id in ipairs(order) do set[id] = true end
          return set
        end
        if waitingCount() == 0 then
          local set, best = present(), nil
          for _, t in ipairs(epList) do
            if isWaiting(t) and not set[t.id] and rank[t.id] and (best == nil or byValue(t, best)) then best = t end
          end
          local freed = best and (evict(function(e) return isPending(e) and not holder[e.id] end) or evict(isPending))
          if freed then
            local before = order
            order = freed
            placeWaiting(best)
            if indexOf(order, best.id) == nil then order = before end
          end
        end
        local set, lacking = present(), {}
        for id in pairs(holder) do
          if not set[id] and rank[id] then lacking[#lacking + 1] = epById[id] end
        end
        table.sort(lacking, byValue)
        for _, h in ipairs(lacking) do
          local freed = evict(isAvailable) or (waitingCount() > 1 and evict(isWaiting)) or nil
          if freed then
            local at, lo = #freed + 1, 2
            for i, id in ipairs(freed) do
              if isWaiting(epById[id]) then
                at = i
                break
              end
            end
            for i = 1, at - 1 do
              if epById[freed[i]].turnInNow == true and i + 1 > lo then lo = i + 1 end
            end
            if lo > at then lo = at end
            -- the place that costs the least minutes, the later one on a tie (a pending quest of the log is a priority step, so
            -- moving it earlier never adds a priority inversion)
            local bestTrial, bestMinutes = nil, nil
            for p = at, lo, -1 do
              local trial = {}
              for i = 1, p - 1 do trial[#trial + 1] = freed[i] end
              trial[#trial + 1] = h.id
              for i = p, #freed do trial[#trial + 1] = freed[i] end
              if isSequencePrecedenceValid(trial, epById, knownSet) then
                local minutes = lo == at and 0 or select(3, evaluateOrder(trial, epById, state, weights, ctx))
                maybeYield()
                if bestMinutes == nil or minutes < bestMinutes then
                  bestTrial, bestMinutes = trial, minutes
                end
              end
            end
            if bestTrial then
              order = bestTrial
              changed = true
            end
          end
        end
      end
      if changed then
        local rRate, rUtil, rMin, rSteps = evaluateOrder(order, epById, state, weights, ctx)
        bestOrder = order
        bestRate = rRate
        bestUtil = rUtil
        bestMin = rMin
        bestSteps = rSteps
      end
    end

    -- A tooHigh episode (a quest of the log far above the player) goes after every other step, in the order it had, as long
    -- as that respects the prerequisites. Its gain is already weighted down, so it only gets a slot when there are free ones.
    do
      local normal, high = {}, {}
      for _, id in ipairs(bestOrder) do
        local ep = epById[id]
        if ep and ep.tooHigh == true then
          high[#high + 1] = id
        else
          normal[#normal + 1] = id
        end
      end
      if #high > 0 and #normal > 0 then
        local reordered = {}
        for _, id in ipairs(normal) do reordered[#reordered + 1] = id end
        for _, id in ipairs(high) do reordered[#reordered + 1] = id end
        local changed = false
        for i = 1, #reordered do
          if reordered[i] ~= bestOrder[i] then
            changed = true
            break
          end
        end
        if changed and isSequencePrecedenceValid(reordered, epById, knownSet) then
          local rRate, rUtil, rMin, rSteps = evaluateOrder(reordered, epById, state, weights, ctx)
          bestOrder = reordered
          bestRate = rRate
          bestUtil = rUtil
          bestMin = rMin
          bestSteps = rSteps
        end
      end
    end

    -- Build deterministic "Why this step?" explanations
    local explanations = {}
    for idx, sc in ipairs(bestSteps) do
      local runnerUp = nil
      if idx == 1 then
        for _, alt in ipairs(initialScored) do
          if alt.episodeId ~= sc.episodeId then
            runnerUp = alt
            break
          end
        end
      else
        runnerUp = bestSteps[idx + 1]
      end
      table_insert(explanations, Solver:BuildExplanation(sc, runnerUp, presetName))
    end

    return {
      preset = presetName,
      weights = weights,
      mountRunway = mountRunway,
      steps = bestSteps,
      explanations = explanations,
      excludedEpisodeIds = excludedEpisodeIds,
      totalUtility = bestUtil,
      totalMinutes = bestMin,
      utilityPerMin = bestRate,
      yields = jobState.yields,
    }
  end)

  local job = {}
  function job:Step(budgetMs)
    if coroutine_status(co) == "dead" then
      return true, nil
    end
    local b = Sanitize.SafeNum(budgetMs, defaultBudget)
    if b > Solver.MAX_STEP_BUDGET_MS then
      b = Solver.MAX_STEP_BUDGET_MS
    elseif b <= 0 then
      b = Solver.MAX_STEP_BUDGET_MS
    end
    jobState.activeBudgetMs = b
    jobState.sliceStartMs = getClockMs(clockFn)
    local ok, payload = coroutine_resume(co)
    if not ok then
      error("Solver coroutine error: " .. tostring(payload))
    end
    if coroutine_status(co) == "dead" then
      return true, payload
    end
    return false, payload
  end

  return job
end

function Solver:PlanRoute(episodes, state, options)
  local syncOpts = {}
  if type(options) == "table" then
    for k, v in pairs(options) do
      syncOpts[k] = v
    end
  end
  -- Run synchronously with a constant clock so it completes in a single resume
  syncOpts.clockMs = function() return 0 end
  local job = self:CreatePlanJob(episodes, state, syncOpts)
  local done, result = job:Step(Solver.MAX_STEP_BUDGET_MS)
  while not done do
    done, result = job:Step(Solver.MAX_STEP_BUDGET_MS)
  end
  return result
end

local currentPlan = nil
local currentRoute = {}

-- Prepares what Plan and CreateRoutePlanJob share: a copy of the options with the beam width and horizon clamped, and
-- the episode list cut to MAX_PLAN_EPISODES (callers pass the best candidates first, as Episodes.Build orders them).
-- Returns list, opts, truncatedCount, fullList (the list before the cut, which offRoute reads).
local function prepareRoutePlan(episodes, options)
  local opts = {}
  if type(options) == "table" then
    for k, v in pairs(options) do
      opts[k] = v
    end
  end
  local list = type(episodes) == "table" and episodes or {}
  local fullList = list
  local truncated = 0
  if #list > Solver.MAX_PLAN_EPISODES then
    local cut = {}
    for i = 1, Solver.MAX_PLAN_EPISODES do
      cut[i] = list[i]
    end
    truncated = #list - Solver.MAX_PLAN_EPISODES
    list = cut
  end
  if opts.beamWidth ~= nil then
    opts.beamWidth = math_min(Solver.MAX_PLAN_BEAM_WIDTH, math_max(1, math_floor(Sanitize.SafeNum(opts.beamWidth, Solver.DEFAULT_BEAM_WIDTH))))
  end
  if opts.horizon ~= nil then
    opts.horizon = math_min(Solver.MAX_PLAN_HORIZON, math_max(1, math_floor(Sanitize.SafeNum(opts.horizon, 8))))
  else
    opts.horizon = math_min(Solver.MAX_PLAN_HORIZON, 8)
  end
  return list, opts, truncated, fullList
end

-- The quests of the log that the plan does not hold: the best beam subsequence has a horizon of a few steps and the cost
-- of travel depends on where the player stands, so a quest the player already accepted can lose its slot. Nothing is
-- changed in the plan (it stays optimal); this only lists what it leaves out, in the order of the episodes (the log's),
-- each as { id, title, mapId, x, y, worldMap, wx, wy, zoneId, distanceYards, reason, episode }. The point is left out for
-- an approximate zone point (nothing to pin or point at); distanceYards is nil when the client cannot measure it.
-- reason, first match wins (deterministic, from data the plan already scored):
--   "tooHigh"   the quest is far above the player's level (planned last, and weighted down)
--   "noPoint"   the quest has no place at all
--   "far"       walking there takes at least as long as doing the quest
--   "lowValue"  it would pay less than OFF_ROUTE_LOW_VALUE_RATIO of the plan's utility per minute
--   "notChosen" none of the above: the plan simply had no slot for it
local function computeOffRoute(plan, episodes, state, options)
  local off = {}
  local inPlan = {}
  for _, step in ipairs(plan.steps or {}) do
    inPlan[step.episodeId] = true
  end
  local excluded = {}
  for _, id in ipairs(plan.excludedEpisodeIds or {}) do
    excluded[id] = true
  end
  local Geo = ns.Geo
  local learnerState = type(options) == "table" and options.learnerState or (state and state.learnerState)
  local planRate = Sanitize.SafeNum(plan.utilityPerMin, 0)
  for _, ep in ipairs(episodes) do
    if type(ep) == "table" and ep.inLog == true and not inPlan[ep.id] and not excluded[ep.id] then
      -- the plan's own runway (the beam's root): the price is not computed again for each quest
      local sc = Solver:ScoreEpisode(ep, state, plan.weights, {
        fromPos = state,
        learnerState = learnerState,
        mountRunway = plan.mountRunway,
      })
      local reason
      if ep.tooHigh == true then
        reason = "tooHigh"
      elseif ep.noPoint == true then
        reason = "noPoint"
      elseif sc.travelSeconds > 0 and sc.travelSeconds >= sc.combatSeconds + (Sanitize.SafeNum(ep.overheadSeconds, 15)) then
        reason = "far"
      elseif planRate > 0 and sc.utilityPerMin < planRate * Solver.OFF_ROUTE_LOW_VALUE_RATIO then
        reason = "lowValue"
      else
        reason = "notChosen"
      end
      local entry = {
        id = ep.id,
        title = ep.title or tostring(ep.id),
        zoneId = ep.zoneId,
        reason = reason,
        episode = ep,
      }
      if ep.pointApprox ~= true then
        entry.mapId, entry.x, entry.y = ep.mapId, ep.x, ep.y
        entry.worldMap, entry.wx, entry.wy = ep.worldMap, ep.wx, ep.wy
        if Geo and type(Geo.DistanceYards) == "function" and type(state) == "table" and state.mapId ~= nil and ep.mapId ~= nil then
          local ok, yards = pcall(Geo.DistanceYards, state, ep)
          if ok and type(yards) == "number" then
            entry.distanceYards = yards
          end
        end
      end
      off[#off + 1] = entry
    end
  end
  return off
end

-- Makes each step of a finished plan HUD-ready (id, mapId, x, y, explanation next to the scored fields; HUD:SetSteps and
-- MapPins:SyncFromSteps read title/mapId/x/y) and stores it as the current plan and route.
local function storeRoutePlan(plan, truncated, fullList, state, options)
  plan.truncatedEpisodes = truncated
  for i, step in ipairs(plan.steps) do
    local ep = step.episode or {}
    step.id = step.episodeId
    step.zoneId = ep.zoneId
    -- an approximate point (the centre of the quest's zone) costs the walk but is no place to pin or point an arrow at
    if ep.pointApprox ~= true then
      step.mapId = ep.mapId
      step.x = ep.x
      step.y = ep.y
    end
    -- where the point comes from ("objective", "ender", "starter", "zone"), and whether the quest is open with objectives
    -- that have no coordinates (Episodes: objectivesUnknown): such a step has no point of its own (only the zone centre,
    -- which the engine alone uses), and the HUD and the arrow say "no location"
    step.pointSource = ep.pointSource
    step.objectivesUnknown = ep.objectivesUnknown
    step.explanation = plan.explanations[i]
  end
  plan.offRoute = computeOffRoute(plan, type(fullList) == "table" and fullList or {}, state, options)
  currentPlan = plan
  currentRoute = plan.steps
  return plan
end

-- The synchronous, bounded planner for callers that want the answer now (the coroutine job below is the time-sliced
-- one; Init.lua uses that). Cuts the list to MAX_PLAN_EPISODES (the cut is reported in plan.truncatedEpisodes) and clamps
-- the beam width and horizon. Runs PlanRoute, makes each step HUD-ready, stores the result as the current plan and returns
-- the plan. An empty list stores an empty route.
function Solver:Plan(episodes, state, options)
  local list, opts, truncated, fullList = prepareRoutePlan(episodes, options)
  return storeRoutePlan(self:PlanRoute(list, state, opts), truncated, fullList, state, opts)
end

-- The time-sliced Plan: the same bounds and the same HUD-ready, stored result, but as a job. job:Step(budgetMs) runs one
-- slice (at most MAX_STEP_BUDGET_MS, by debugprofilestop unless options.clockMs gives another clock) and returns done,
-- plan: false, nil while it works; true, plan once finished (the plan is stored then, not before, so a job that is
-- dropped leaves the stored route alone). Callers run one Step per frame.
function Solver:CreateRoutePlanJob(episodes, state, options)
  local list, opts, truncated, fullList = prepareRoutePlan(episodes, options)
  local inner = self:CreatePlanJob(list, state, opts)
  local job = {}
  local stored = nil
  function job:Step(budgetMs)
    if stored then
      return true, stored
    end
    local done, result = inner:Step(budgetMs)
    if done and type(result) == "table" then
      stored = storeRoutePlan(result, truncated, fullList, state, opts)
      return true, stored
    end
    return done, nil
  end
  return job
end

-- The steps of the last Plan (a list of HUD-ready entries, empty before any plan): a new list each call, the step tables
-- shared. Init.lua hands it to HUD:SetSteps and Shell shows it as vm.steps.
function Solver:GetCurrentRoute()
  local copy = {}
  for i, step in ipairs(currentRoute) do
    copy[i] = step
  end
  return copy
end

-- The whole last plan (preset, weights, steps, explanations, totals), or nil before any plan.
function Solver:GetCurrentPlan()
  return currentPlan
end

-- Convenience aliases directly on ns.Engine for UI callers
ns.Engine.GetPresetWeights = Solver.GetPresetWeights
ns.Engine.ResolveWeights = Solver.ResolveWeights
function ns.Engine:PlanRoute(episodes, state, options)
  return Solver:PlanRoute(episodes, state, options)
end
function ns.Engine:CreatePlanJob(episodes, state, options)
  return Solver:CreatePlanJob(episodes, state, options)
end
function ns.Engine:ScoreEpisode(episode, state, weights, context)
  return Solver:ScoreEpisode(episode, state, weights, context)
end
function ns.Engine:Solve(episodes, state, options)
  return Solver:PlanRoute(episodes, state, options)
end

return Solver
