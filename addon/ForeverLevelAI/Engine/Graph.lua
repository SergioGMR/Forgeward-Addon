-- ForeverLevelAI Engine/Graph.lua
-- Quest DAG Eligibility Evaluator (64-bit raceMask, classMask, prereqs, exclusive groups,
-- skill & rep gates) and Discounted Downstream Chain Value (beta = 0.65).
-- Clean-room GPL-3.0-or-later implementation (Strict WoW Lua 5.1).

local ADDON_NAME, ns = ...
ns = ns or {}
ns.Engine = ns.Engine or {}

local Sanitize = ns.Sanitize
local Graph = {}
ns.Engine.Graph = Graph

local type = type
local pairs = pairs
local ipairs = ipairs
local string_lower = string.lower
local table_insert = table.insert
local table_sort = table.sort

Graph.DEFAULT_BETA = 0.65

local function normalizeIdSet(tbl)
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

local function hasSkillRequirement(skillReq, state)
  if type(skillReq) ~= "table" then
    return true
  end
  local minRank = Sanitize.SafeNum(skillReq.minRank or skillReq.rank, 0)
  if minRank <= 0 then
    return true
  end
  local reqName = Sanitize.SafeStr(skillReq.skill or skillReq.name)
  local reqLineId = Sanitize.SafeNum(skillReq.skillLineId)
  local profs = state and state.professions
  if type(profs) ~= "table" then
    return false
  end
  local targetLower = reqName and string_lower(reqName) or nil
  for _, p in ipairs(profs) do
    if type(p) == "table" then
      local rank = Sanitize.SafeNum(p.rank, 0)
      local pLine = Sanitize.SafeNum(p.skillLineId)
      local pName = Sanitize.SafeStr(p.name)
      local matched = false
      if reqLineId and pLine and reqLineId == pLine then
        matched = true
      elseif targetLower and pName and string_lower(pName) == targetLower then
        matched = true
      end
      if matched and rank >= minRank then
        return true
      end
    end
  end
  return false
end

local function hasRepGate(repGate, state)
  if type(repGate) ~= "table" then
    return true
  end
  local minRep = Sanitize.SafeNum(repGate.minRep or repGate.minStanding, 0)
  if minRep <= 0 then
    return true
  end
  local reps = state and state.reputations
  if type(reps) ~= "table" then
    return false
  end
  local fid = repGate.factionId or repGate.faction
  if fid == nil then
    return true
  end
  local current = Sanitize.SafeNum(reps[fid], -999999)
  return current >= minRep
end

function Graph:IsEligible(quest, state, opts)
  if type(quest) ~= "table" or type(state) ~= "table" then
    return false, "invalid_input"
  end
  opts = opts or {}

  local completed = opts._completedSet or normalizeIdSet(state.completedQuests)
  local active = opts._activeSet or normalizeIdSet(state.questLog)

  if completed[quest.id] then
    return false, "already_completed"
  end
  if not opts.includeActive and active[quest.id] then
    return false, "already_in_log"
  end

  local level = Sanitize.SafeNum(state.level, 1)
  local minLevel = Sanitize.SafeNum(quest.minLevel, 1)
  if level < minLevel then
    return false, "min_level"
  end

  if quest.faction and quest.faction ~= "Neutral" and state.faction and quest.faction ~= state.faction then
    return false, "faction"
  end

  if quest.raceMask and quest.raceMask > 0 then
    if not Sanitize.MatchesRaceMask(quest.raceMask, state.raceId) then
      return false, "race_mask"
    end
  end

  if quest.classMask and quest.classMask > 0 then
    if not Sanitize.MatchesClassMask(quest.classMask, state.classId) then
      return false, "class_mask"
    end
  end

  -- Check before prerequisites so an inaccessible reward never generates
  -- a trip to pick up its predecessors in dungeon preparation.
  if not active[quest.id] and not quest.synthetic and not quest.template and ns.QuestSkills
    and not ns.QuestSkills.Check(quest.id, state.professions) then
    return false, "skill_req"
  end

  -- A prerequisite was lost at ingestion (it names a quest the compendium does not hold): never assume it is met.
  if quest.prereqUnknown == true then
    return false, "prereq_unknown"
  end

  if type(quest.prereqAll) == "table" then
    for _, reqId in ipairs(quest.prereqAll) do
      if not completed[reqId] then
        return false, "prereq_all"
      end
    end
  end

  if type(quest.prereqAny) == "table" and #quest.prereqAny > 0 then
    local anyMet = false
    for _, reqId in ipairs(quest.prereqAny) do
      if completed[reqId] then
        anyMet = true
        break
      end
    end
    if not anyMet then
      return false, "prereq_any"
    end
  end

  if quest.exclusiveGroup and quest.exclusiveGroup ~= 0 then
    local group = quest.exclusiveGroup
    if state.completedExclusiveGroups and state.completedExclusiveGroups[group] then
      return false, "exclusive_group"
    end
    -- The other quests of the group: opts.exclusiveMembers(group) (a list of quest records) when the caller has one, which is
    -- how the compendium hands them out without every quest band being loaded; otherwise a scan of opts.allQuests, which
    -- sees only the quests that table holds (all of them for data the caller built, only the loaded bands for the
    -- compendium's quest table: that caller gives exclusiveMembers).
    local others = nil
    if type(opts.exclusiveMembers) == "function" then
      local ok, list = pcall(opts.exclusiveMembers, group)
      if ok and type(list) == "table" then
        others = list
      end
    end
    if others == nil and type(opts.allQuests) == "table" then
      others = {}
      for _, other in pairs(opts.allQuests) do
        others[#others + 1] = other
      end
    end
    for _, other in ipairs(others or {}) do
      if type(other) == "table" and other.id ~= quest.id and other.exclusiveGroup == group then
        if completed[other.id] or active[other.id] then
          return false, "exclusive_group"
        end
      end
    end
  end

  if not hasSkillRequirement(quest.skillReq, state) then
    return false, "skill_req"
  end

  if not hasRepGate(quest.repGate, state) then
    return false, "rep_gate"
  end

  return true, "ok"
end

-- NOTE: this walks EVERY quest of questsById (pairs). Handed the compendium's quest table (QuestTable()), that is only the
-- quest bands loaded so far, silently: a caller that wants the children of the whole compendium must call
-- ForeverLevelAI_Compendium:EnsureAllBands() first (about the old full load: all seven bands). Nothing in the addon
-- does that today (the Solver gets its quests from the character snapshot); a static test fails if code starts to
-- iterate the compendium's quests without it.
function Graph:BuildChildrenIndex(questsById)
  local children = {}
  if type(questsById) ~= "table" then
    return children
  end
  for _, q in pairs(questsById) do
    if type(q) == "table" and q.id then
      local parents = {}
      if type(q.prereqAll) == "table" then
        for _, pid in ipairs(q.prereqAll) do
          parents[pid] = true
        end
      end
      if type(q.prereqAny) == "table" then
        for _, pid in ipairs(q.prereqAny) do
          parents[pid] = true
        end
      end
      for pid, _ in pairs(parents) do
        children[pid] = children[pid] or {}
        table_insert(children[pid], q.id)
      end
    end
  end
  for _, list in pairs(children) do
    table_sort(list)
  end
  return children
end

local function isStaticallyCompatible(quest, state, completedSet)
  if completedSet[quest.id] then
    return false
  end
  if quest.faction and quest.faction ~= "Neutral" and state and state.faction and quest.faction ~= state.faction then
    return false
  end
  if quest.raceMask and quest.raceMask > 0 and state and state.raceId then
    if not Sanitize.MatchesRaceMask(quest.raceMask, state.raceId) then
      return false
    end
  end
  if quest.classMask and quest.classMask > 0 and state then
    if not Sanitize.MatchesClassMask(quest.classMask, state.classId) then
      return false
    end
  end
  return true
end

function Graph:ComputeChainValue(questId, questsById, state, beta, visited, childrenIdx, valueFn)
  local discount = Sanitize.SafeNum(beta, Graph.DEFAULT_BETA)
  local q = questsById and questsById[questId]
  if not q then
    return { totalValue = 0, immediateValue = 0, downstreamValue = 0, unlockedCount = 0, unlockedIds = {} }
  end

  visited = visited or {}
  if visited[questId] then
    return { totalValue = 0, immediateValue = 0, downstreamValue = 0, unlockedCount = 0, unlockedIds = {} }
  end
  visited[questId] = true

  childrenIdx = childrenIdx or self:BuildChildrenIndex(questsById)
  local completedSet = state and normalizeIdSet(state.completedQuests) or {}

  local immediate = 0
  if type(valueFn) == "function" then
    immediate = Sanitize.SafeNum(valueFn(q), 0)
  else
    immediate = Sanitize.SafeNum(q.xp, 0) + Sanitize.SafeNum(q.gearEqXp, 0)
  end

  local downstream = 0
  local unlockedIds = {}
  local unlockedSet = {}
  local childList = childrenIdx[questId]

  if childList then
    local exclusiveBuckets = {}
    local normalChildren = {}
    for _, cid in ipairs(childList) do
      local cq = questsById[cid]
      if cq and not visited[cid] and isStaticallyCompatible(cq, state, completedSet) then
        if cq.exclusiveGroup and cq.exclusiveGroup ~= 0 then
          local g = cq.exclusiveGroup
          exclusiveBuckets[g] = exclusiveBuckets[g] or {}
          table_insert(exclusiveBuckets[g], cid)
        else
          table_insert(normalChildren, cid)
        end
      end
    end

    for _, cid in ipairs(normalChildren) do
      local sub = self:ComputeChainValue(cid, questsById, state, discount, visited, childrenIdx, valueFn)
      downstream = downstream + discount * sub.totalValue
      if not unlockedSet[cid] then
        unlockedSet[cid] = true
        table_insert(unlockedIds, cid)
      end
      for _, uid in ipairs(sub.unlockedIds) do
        if not unlockedSet[uid] then
          unlockedSet[uid] = true
          table_insert(unlockedIds, uid)
        end
      end
    end

    -- For mutually exclusive sibling branches, pick the single highest-value branch
    for _, groupIds in pairs(exclusiveBuckets) do
      local bestSub = nil
      local bestCid = nil
      for _, cid in ipairs(groupIds) do
        local sub = self:ComputeChainValue(cid, questsById, state, discount, visited, childrenIdx, valueFn)
        if not bestSub or sub.totalValue > bestSub.totalValue then
          bestSub = sub
          bestCid = cid
        end
      end
      if bestSub and bestCid then
        downstream = downstream + discount * bestSub.totalValue
        if not unlockedSet[bestCid] then
          unlockedSet[bestCid] = true
          table_insert(unlockedIds, bestCid)
        end
        for _, uid in ipairs(bestSub.unlockedIds) do
          if not unlockedSet[uid] then
            unlockedSet[uid] = true
            table_insert(unlockedIds, uid)
          end
        end
      end
    end
  end

  visited[questId] = nil
  table_sort(unlockedIds)

  return {
    totalValue = immediate + downstream,
    immediateValue = immediate,
    downstreamValue = downstream,
    unlockedCount = #unlockedIds,
    unlockedIds = unlockedIds,
  }
end

return Graph
