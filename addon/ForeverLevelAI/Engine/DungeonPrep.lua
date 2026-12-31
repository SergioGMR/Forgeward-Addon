-- ForeverLevelAI Engine/DungeonPrep.lua
-- Dungeon Readiness & Quest-Stack EV Scorer:
-- Tracks active/available/missing prereqs, boss loot EV, group formation overhead,
-- and emits ordered "Prep Dungeon X" prerequisite chain steps.
-- Clean-room GPL-3.0-or-later implementation (Strict WoW Lua 5.1).

local ADDON_NAME, ns = ...
ns = ns or {}
ns.Engine = ns.Engine or {}

local Sanitize = ns.Sanitize
local Graph = ns.Engine.Graph
local GearValue = ns.Engine.GearValue
local DungeonPrep = {}
ns.Engine.DungeonPrep = DungeonPrep

local type = type
local pairs = pairs
local ipairs = ipairs
local math_max = math.max
local math_min = math.min
local table_insert = table.insert

-- Quest titles come from the client (core/Names.lua): a sourced quest carries none and shows "Quest #id" until
-- the client has it; a synthetic one carries none either and always reads "Quest #id" (never asked of the client).
local function questTitle(rec, id)
  local Names = ns.Names
  if Names and Names.ForRecord then
    return (Names.ForRecord("quest", rec, id))
  end
  return (type(rec) == "table" and rec.title) or ("Quest #" .. tostring(id))
end

local ROLE_FORMATION_SECONDS = {
  tank = 180,
  healer = 240,
  dps = 600,
}

-- Boss loot: the drops of the DungeonBosses of a dungeon (DungeonBossRecord in shared-schema:
-- dungeonId, order, drops = { { itemId, dropRate } }). opts.bosses wins; otherwise the loaded compendium
-- is asked. A dungeon record carries no drop list of its own.
local function bossesFor(dungeon, opts)
  local list = opts.bosses
  if type(list) ~= "table" then
    -- the compendium is LoadOnDemand: ask the addon to load it first (a failed load just means no bosses)
    local comp
    if type(ns.LoadCompendium) == "function" then
      local loaded, res = pcall(ns.LoadCompendium)
      if loaded then
        comp = res
      end
    end
    comp = comp or (_G and _G.ForeverLevelAI_Compendium)
    if type(comp) == "table" and type(comp.GetDungeonBosses) == "function" and dungeon and dungeon.id then
      local ok, res = pcall(comp.GetDungeonBosses, comp, dungeon.id)
      if ok and type(res) == "table" then
        list = res
      end
    end
  end
  return type(list) == "table" and list or {}
end

-- equippedBySlot is keyed by the ItemSlot values of the schema (the data's own slot names). A weapon can
-- be filed under any of the weapon names and a shield under the off-hand's, so those slots look in their
-- whole family; every other slot looks under its own key only.
local SLOT_FAMILY = {
  mainhand = { "mainhand", "onehand", "twohand" },
  onehand = { "onehand", "mainhand", "twohand" },
  twohand = { "twohand", "mainhand", "onehand" },
  offhand = { "offhand", "shield" },
  shield = { "shield", "offhand" },
}

local function equippedFor(equippedBySlot, slot)
  local family = SLOT_FAMILY[slot]
  if family then
    for _, key in ipairs(family) do
      if equippedBySlot[key] then
        return equippedBySlot[key]
      end
    end
    return nil
  end
  return equippedBySlot[slot]
end

local function toIdSet(tbl)
  local set = {}
  if type(tbl) ~= "table" then
    return set
  end
  for k, v in pairs(tbl) do
    if type(k) == "number" and v == true then
      set[k] = true
    elseif type(v) == "number" then
      set[v] = true
    elseif type(v) == "table" then
      local qid = v.questId or v.questID or v.id
      if type(qid) == "number" then
        set[qid] = true
      end
    end
  end
  return set
end

local function collectMissingPrereqs(questId, questsById, completedSet, activeSet, visited, acc, accSet)
  if visited[questId] then
    return
  end
  visited[questId] = true
  local q = questsById and questsById[questId]
  if not q then
    return
  end

  if type(q.prereqAll) == "table" then
    for _, pid in ipairs(q.prereqAll) do
      if not completedSet[pid] then
        collectMissingPrereqs(pid, questsById, completedSet, activeSet, visited, acc, accSet)
        if not accSet[pid] then
          accSet[pid] = true
          table_insert(acc, pid)
        end
      end
    end
  end

  if type(q.prereqAny) == "table" and #q.prereqAny > 0 then
    local anyDone = false
    for _, pid in ipairs(q.prereqAny) do
      if completedSet[pid] then
        anyDone = true
        break
      end
    end
    if not anyDone then
      local firstPid = q.prereqAny[1]
      if firstPid then
        collectMissingPrereqs(firstPid, questsById, completedSet, activeSet, visited, acc, accSet)
        if not accSet[firstPid] then
          accSet[firstPid] = true
          table_insert(acc, firstPid)
        end
      end
    end
  end
end

-- opts.completedSet / opts.activeSet (id sets, as toIdSet builds them from state.completedQuests / state.questLog) are
-- used when given: EvaluateAll builds them once for a whole list. Without them they are built here from the state.
function DungeonPrep:EvaluateDungeon(dungeon, state, questsById, itemsById, specProfile, opts)
  opts = opts or {}
  local completedSet = opts.completedSet or toIdSet(state and state.completedQuests)
  local activeSet = opts.activeSet or toIdSet(state and state.questLog)
  local level = Sanitize.SafeNum(state and state.level, 1)

  local activeQuests = {}
  local completedQuests = {}
  local availableQuests = {}
  local blockedQuests = {}
  local missingPrereqs = {}
  local missingPrereqSet = {}
  local prepSteps = {}

  local questStackXp = 0
  local dungeonQuestIds = (dungeon and dungeon.questIds) or {}

  -- Real data first (Core/RealFirst.lua, rule 2): a synthetic or template quest of this dungeon is not offered when
  -- a real quest is linked to the SAME dungeon (it is in dungeon.questIds). Real quests elsewhere never exclude it:
  -- the evidence must be like-for-like. Only AVAILABLE candidates are filtered: a placeholder the player has in the
  -- quest log or has completed exists in game and is always kept. opts.preferReal = false switches it off.
  -- Excluded ids are reported; placeholders that stay are reported in placeholderQuestIds.
  local excludedQuestIds = {}
  local placeholderQuestIds = {}
  local keptByRealFirst = nil
  local RealFirst = ns.RealFirst
  if RealFirst and opts.preferReal ~= false and type(questsById) == "table" then
    local children = {}
    for _, qid in ipairs(dungeonQuestIds) do
      if type(questsById[qid]) == "table" then
        children[#children + 1] = questsById[qid]
      end
    end
    local kept = RealFirst.PreferSiblings(children)
    keptByRealFirst = {}
    for _, q in ipairs(kept) do
      keptByRealFirst[q] = true
    end
  end

  for _, qid in ipairs(dungeonQuestIds) do
    local q = questsById and questsById[qid]
    if q then
      if completedSet[qid] then
        table_insert(completedQuests, qid)
      elseif activeSet[qid] then
        table_insert(activeQuests, qid)
        questStackXp = questStackXp + Sanitize.SafeNum(q.xp, 0)
      elseif keptByRealFirst and not keptByRealFirst[q] then
        excludedQuestIds[#excludedQuestIds + 1] = qid
      else
        if type(q) == "table" and (q.synthetic == true or q.template == true) then
          placeholderQuestIds[#placeholderQuestIds + 1] = qid
        end
        local ok, reason = true, "ok"
        if Graph then
          ok, reason = Graph:IsEligible(q, state, {
            allQuests = questsById,
            exclusiveMembers = opts.exclusiveMembers,
            _completedSet = completedSet,
            _activeSet = activeSet,
          })
        end
        if ok then
          table_insert(availableQuests, qid)
          questStackXp = questStackXp + Sanitize.SafeNum(q.xp, 0)
        elseif reason == "prereq_all" or reason == "prereq_any" then
          table_insert(blockedQuests, qid)
          questStackXp = questStackXp + Sanitize.SafeNum(q.xp, 0)
          collectMissingPrereqs(qid, questsById, completedSet, activeSet, {}, missingPrereqs, missingPrereqSet)
        end
      end
    end
  end

  local dId = dungeon and dungeon.id or 0
  -- a dungeon has no client name lookup: its own name, else "Dungeon #id" (a sourced dungeon carries none)
  local dName = Sanitize.SafeStr(dungeon and dungeon.name)
  if not dName or dName == "" then
    dName = (dungeon and dungeon.id) and ("Dungeon #" .. tostring(dungeon.id)) or "Dungeon"
  end

  -- Emit ordered Prep Dungeon steps: prerequisite chains FIRST, then unpicked available dungeon quests
  for _, pid in ipairs(missingPrereqs) do
    local pq = questsById and questsById[pid]
    local pTitle = questTitle(pq, pid)
    table_insert(prepSteps, {
      type = "prep_dungeon",
      kind = "prereq",
      dungeonId = dId,
      dungeonName = dName,
      questId = pid,
      title = "Prep Dungeon " .. dName .. ": " .. pTitle,
      xp = pq and Sanitize.SafeNum(pq.xp, 0) or 0,
    })
  end

  for _, qid in ipairs(availableQuests) do
    local aq = questsById and questsById[qid]
    local qTitle = questTitle(aq, qid)
    table_insert(prepSteps, {
      type = "prep_dungeon",
      kind = "pickup",
      dungeonId = dId,
      dungeonName = dName,
      questId = qid,
      title = "Prep Dungeon " .. dName .. ": Pick up " .. qTitle,
      xp = aq and Sanitize.SafeNum(aq.xp, 0) or 0,
    })
  end

  -- Boss loot EV calculation
  local bossLootEvXp, unknownRate = 0, false
  local equippedBySlot = (state and state.equippedBySlot) or {}
  if GearValue and specProfile and type(itemsById) == "table" then
    for _, boss in ipairs(bossesFor(dungeon, opts)) do
      if type(boss) == "table" and type(boss.drops) == "table" and tonumber(boss.dungeonId) == tonumber(dId) then
        for _, drop in ipairs(boss.drops) do
          local itemId = type(drop) == "table" and drop.itemId or drop
          local dropRate = type(drop) == "table" and Sanitize.SafeNum(drop.dropRate) or nil
          -- bosses carry no competition figure: the default stays unless a drop states one
          local competition = type(drop) == "table" and math_max(1, Sanitize.SafeNum(drop.competition, 1.5)) or 1.5
          local item = itemsById[itemId]
          if item then
            local current = equippedFor(equippedBySlot, item.slot)
            local up = GearValue:EvaluateUpgrade(item, current, specProfile, {
              level = level,
              xpPerHour = opts.xpPerHour,
            })
            if up.isUpgrade and up.equivalentXp > 0 then
              if dropRate and dropRate >= 0 and dropRate <= 1 then
                bossLootEvXp = bossLootEvXp + (up.equivalentXp * dropRate / competition)
              else
                unknownRate = true
              end
            end
          end
        end
      end
    end
  end

  -- Run time & overhead
  local role = Sanitize.SafeStr(opts.role, "dps")
  local formationSeconds = Sanitize.SafeNum(opts.groupFormationSeconds, ROLE_FORMATION_SECONDS[role] or 600)
  local travelSeconds = Sanitize.SafeNum(opts.travelSeconds, 240)
  local runDurationSeconds = Sanitize.SafeNum(dungeon and dungeon.estimatedDurationMin, 40) * 60
  local totalSeconds = formationSeconds + travelSeconds + runDurationSeconds

  -- Mob XP during dungeon run scaled by level suitability
  local recLevel = Sanitize.SafeNum(dungeon and dungeon.recommendedLevel, level)
  local levelDiff = math.abs(level - recLevel)
  local levelScale = math_max(0.25, 1.0 - levelDiff * 0.08)
  local bossCount = Sanitize.SafeNum(dungeon and dungeon.bossCount, 4)
  local mobRunXp = (bossCount * 650 + 2400) * levelScale

  local totalEvXp = questStackXp + (not unknownRate and bossLootEvXp or 0) + mobRunXp
  local evPerMin = totalEvXp / math_max(1, totalSeconds / 60)

  local totalRemaining = #activeQuests + #availableQuests + #blockedQuests
  local readinessRatio = (totalRemaining > 0) and (#activeQuests / totalRemaining) or 1.0
  local inLevelRange = level >= Sanitize.SafeNum(dungeon and dungeon.minLevel, 1)
    and level <= Sanitize.SafeNum(dungeon and dungeon.maxLevel, 70) + 2
  local readyToRun = inLevelRange and (#missingPrereqs == 0) and (#availableQuests == 0) and (#activeQuests > 0 or totalRemaining == 0)

  return {
    dungeonId = dId,
    dungeonName = dName,
    inLevelRange = inLevelRange,
    activeQuests = activeQuests,
    completedQuests = completedQuests,
    availableQuests = availableQuests,
    blockedQuests = blockedQuests,
    missingPrereqs = missingPrereqs,
    excludedQuestIds = excludedQuestIds,
    placeholderQuestIds = placeholderQuestIds,
    prepSteps = prepSteps,
    readinessRatio = readinessRatio,
    readyToRun = readyToRun,
    questStackXp = questStackXp,
    bossLootEvXp = not unknownRate and bossLootEvXp or nil,
    mobRunXp = mobRunXp,
    groupFormationSeconds = formationSeconds,
    travelSeconds = travelSeconds,
    runDurationSeconds = runDurationSeconds,
    totalSeconds = totalSeconds,
    evPerMin = evPerMin,
  }
end

-- The readiness report of every dungeon of a list (the Shell's dungeons section), in the order given: one
-- EvaluateDungeon report each, all sharing the same state, quests, items, spec profile and options. Entries that
-- are not tables are skipped; the result has one report per dungeon (report.dungeonId says which). The completed and
-- quest-log id sets are built once and handed to every EvaluateDungeon (opts.completedSet / opts.activeSet); the
-- caller's opts is not modified.
function DungeonPrep:EvaluateAll(dungeons, state, questsById, itemsById, specProfile, opts)
  local reports = {}
  if type(dungeons) ~= "table" then
    return reports
  end
  local shared = {}
  if type(opts) == "table" then
    for k, v in pairs(opts) do
      shared[k] = v
    end
  end
  shared.completedSet = shared.completedSet or toIdSet(state and state.completedQuests)
  shared.activeSet = shared.activeSet or toIdSet(state and state.questLog)
  for _, dungeon in ipairs(dungeons) do
    if type(dungeon) == "table" then
      table_insert(reports, self:EvaluateDungeon(dungeon, state, questsById, itemsById, specProfile, shared))
    end
  end
  return reports
end

return DungeonPrep
