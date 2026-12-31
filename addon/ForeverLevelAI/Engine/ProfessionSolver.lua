-- ForeverLevelAI Engine/ProfessionSolver.lua
-- 1-300 Cheapest-Expected-Cost Dynamic Programming Skill-Up Planner,
-- Waylaid Crate Copper-per-Favor Ranker, and Disenchant EV Comparator.
-- Clean-room GPL-3.0-or-later implementation (Strict WoW Lua 5.1).

local ADDON_NAME, ns = ...
ns = ns or {}
ns.Engine = ns.Engine or {}

local Sanitize = ns.Sanitize
local ProfessionSolver = {}
ns.Engine.ProfessionSolver = ProfessionSolver

local type = type
local pairs = pairs
local ipairs = ipairs
local math_min = math.min
local math_max = math.max
local math_ceil = math.ceil
local math_floor = math.floor
local math_huge = math.huge
local table_insert = table.insert
local table_sort = table.sort

-- A recipe or crate has no name in the seed (task 2.6c): its own text, else "Recipe #id" / "Crate #id" through the
-- shared name module (Core/Names.lua), else the same label without it.
local function recordLabel(kind, rec, prefix)
  local Names = ns.Names
  if Names and Names.ForRecord then
    return (Names.ForRecord(kind, rec))
  end
  if type(rec.name) == "string" and rec.name ~= "" then
    return rec.name
  end
  return prefix .. tostring(rec.id)
end

-- Classic/Forever skill-up probability at skill s:
-- Orange (s < yellow): 1.0
-- Yellow (yellow <= s < green): 0.90 -> 0.50 linearly
-- Green  (green <= s < gray):   0.45 -> 0.05 linearly
-- Gray   (s >= gray):           0.0
function ProfessionSolver.GetSkillUpProbability(skill, recipe)
  if type(recipe) ~= "table" then
    return 0
  end
  local req = Sanitize.SafeNum(recipe.requiredSkill, 1)
  local yellow = Sanitize.SafeNum(recipe.yellowSkill, req + 15)
  local green = Sanitize.SafeNum(recipe.greenSkill, yellow + 10)
  local gray = Sanitize.SafeNum(recipe.graySkill, green + 10)

  if skill < req or skill >= gray then
    return 0
  end
  if skill < yellow then
    return 1.0
  end
  if skill < green then
    local span = math_max(1, green - yellow)
    return 0.50 + 0.40 * ((green - skill) / span)
  end
  local span = math_max(1, gray - green)
  return math_max(0.05, 0.45 * ((gray - skill) / span))
end

local function getReagentUnitCost(itemId, prices)
  local vendorMap = prices and prices.vendor
  local ahMap = prices and prices.ah
  local vPrice = vendorMap and Sanitize.SafeNum(vendorMap[itemId])
  local aPrice = ahMap and Sanitize.SafeNum(ahMap[itemId])
  if vPrice and aPrice then
    return math_min(vPrice, aPrice)
  end
  return vPrice or aPrice or 0
end

local function getSellbackValue(recipe, prices)
  if not recipe.createsItemId then
    return 0
  end
  local sellMap = prices and prices.sellback
  local unitSell = sellMap and Sanitize.SafeNum(sellMap[recipe.createsItemId], 0) or 0
  local qty = Sanitize.SafeNum(recipe.createsCount, 1)
  return unitSell * qty
end

local function getCraftNetCost(recipe, prices)
  local cost = 0
  if type(recipe.reagents) == "table" then
    for _, r in ipairs(recipe.reagents) do
      local unit = getReagentUnitCost(r.itemId, prices)
      cost = cost + unit * Sanitize.SafeNum(r.count, 1)
    end
  end
  local sellback = getSellbackValue(recipe, prices)
  return math_max(0, cost - sellback)
end

-- 1-300 Dynamic Programming Cheapest-Expected-Cost Skill-Up Planner
function ProfessionSolver:SolveSkillPlan(currentSkill, targetSkill, recipes, prices, inventory)
  local cur = math_floor(Sanitize.SafeNum(currentSkill, 1))
  local tgt = math_floor(Sanitize.SafeNum(targetSkill, 300))
  if cur >= tgt then
    return {
      reachable = true,
      fromSkill = cur,
      toSkill = tgt,
      steps = {},
      shoppingList = {},
      grossCostCopper = 0,
      inventorySavingsCopper = 0,
      netOutOfPocketCopper = 0,
    }
  end

  recipes = recipes or {}
  prices = prices or {}

  -- Precompute craft net cost for each recipe
  local craftCosts = {}
  for i, r in ipairs(recipes) do
    craftCosts[i] = getCraftNetCost(r, prices)
  end

  -- Backward/Forward DP: dp[s] = min expected copper to reach skill s from cur
  local dp = {}
  local choice = {}
  dp[cur] = 0

  for s = cur, tgt - 1 do
    local baseCost = dp[s]
    if baseCost ~= nil then
      local bestRecipeIdx = nil
      local bestStepCost = math_huge
      local bestProb = 0
      local bestGain = 1

      for idx, r in ipairs(recipes) do
        local prob = ProfessionSolver.GetSkillUpProbability(s, r)
        if prob > 0 then
          local expectedCrafts = 1.0 / prob
          local stepCost = craftCosts[idx] * expectedCrafts
          if stepCost < bestStepCost then
            bestStepCost = stepCost
            bestRecipeIdx = idx
            bestProb = prob
            bestGain = math_max(1, math_floor(Sanitize.SafeNum(r.skillUpGain, 1)))
          end
        end
      end

      if bestRecipeIdx ~= nil then
        local nextS = math_min(tgt, s + bestGain)
        local cand = baseCost + bestStepCost
        if dp[nextS] == nil or cand < dp[nextS] then
          dp[nextS] = cand
          choice[nextS] = {
            fromSkill = s,
            toSkill = nextS,
            recipe = recipes[bestRecipeIdx],
            prob = bestProb,
            expectedCrafts = 1.0 / bestProb,
            stepCost = bestStepCost,
          }
        end
      end
    end
  end

  if dp[tgt] == nil then
    return {
      reachable = false,
      fromSkill = cur,
      toSkill = tgt,
      steps = {},
      shoppingList = {},
      grossCostCopper = math_huge,
      inventorySavingsCopper = 0,
      netOutOfPocketCopper = math_huge,
    }
  end

  -- Reconstruct path backwards from tgt to cur
  local rawSteps = {}
  local s = tgt
  while s > cur do
    local ch = choice[s]
    if not ch then
      break
    end
    table_insert(rawSteps, ch)
    s = ch.fromSkill
  end

  -- Reverse and merge consecutive identical recipes into clean brackets
  local steps = {}
  local totalReagents = {}
  for i = #rawSteps, 1, -1 do
    local st = rawSteps[i]
    local r = st.recipe
    local last = steps[#steps]
    if last and last.recipeId == r.id then
      last.toSkill = st.toSkill
      last.expectedCrafts = last.expectedCrafts + st.expectedCrafts
      last.expectedCostCopper = last.expectedCostCopper + st.stepCost
      last._probSum = last._probSum + st.prob
      last._points = last._points + 1
      last.skillUpProbAvg = last._probSum / last._points
    else
      table_insert(steps, {
        fromSkill = st.fromSkill,
        toSkill = st.toSkill,
        recipeId = r.id,
        recipeName = recordLabel("recipe", r, "Recipe #"),
        expectedCrafts = st.expectedCrafts,
        expectedCostCopper = st.stepCost,
        skillUpProbAvg = st.prob,
        _probSum = st.prob,
        _points = 1,
      })
    end

    if type(r.reagents) == "table" then
      for _, rg in ipairs(r.reagents) do
        local needed = st.expectedCrafts * Sanitize.SafeNum(rg.count, 1)
        totalReagents[rg.itemId] = (totalReagents[rg.itemId] or 0) + needed
      end
    end
  end

  for _, st in ipairs(steps) do
    st._probSum = nil
    st._points = nil
  end

  -- Deduct owned bags + bank inventory to compute real out-of-pocket gold needed
  local owned = Sanitize.SafeTable(inventory) or {}
  local savings = 0
  local shoppingList = {}
  for itemId, rawQty in pairs(totalReagents) do
    local neededQty = math_ceil(rawQty)
    local haveQty = math_floor(Sanitize.SafeNum(owned[itemId], 0))
    local usedOwned = math_min(neededQty, math_max(0, haveQty))
    local buyQty = neededQty - usedOwned
    local unitCost = getReagentUnitCost(itemId, prices)
    savings = savings + (usedOwned * unitCost)
    if buyQty > 0 then
      table_insert(shoppingList, {
        itemId = itemId,
        count = buyQty,
        unitCostCopper = unitCost,
        totalCostCopper = buyQty * unitCost,
      })
    end
  end

  table_sort(shoppingList, function(a, b) return a.itemId < b.itemId end)

  local grossCost = dp[tgt]
  local netOutOfPocket = math_max(0, grossCost - savings)

  return {
    reachable = true,
    fromSkill = cur,
    toSkill = tgt,
    steps = steps,
    shoppingList = shoppingList,
    grossCostCopper = grossCost,
    inventorySavingsCopper = savings,
    netOutOfPocketCopper = netOutOfPocket,
  }
end

-- Each option starts with the same inventory. Aggregate repeated reagents
-- before discounting the bag quantity and rounding partial-stack prices.
function ProfessionSolver:CrateOptions(crate, owned, quote)
  local options, best = {}, nil
  for i, option in ipairs(crate.alternatives or {}) do
    local totals, ids = {}, {}
    for _, mat in ipairs(option.materials) do
      if not totals[mat.itemId] then ids[#ids+1] = mat.itemId end
      totals[mat.itemId] = (totals[mat.itemId] or 0) + mat.count
    end
    local row = { index=i, cost=0, missing=0, materials={} }
    for _, id in ipairs(ids) do
      local count = totals[id]
      local need = math_max(0, count - math_max(0, Sanitize.SafeNum(owned[id],0)))
      local price = need > 0 and Sanitize.SafeNum(quote(id))
      row.materials[#row.materials+1] = {id=id, count=count, need=need}
      row.missing = row.missing + need
      if need > 0 then
        if not price or price <= 0 then row.cost = nil
        elseif row.cost then row.cost = row.cost + math_ceil(need * price) end
      end
    end
    if row.cost and #ids > 0 and (not best or row.cost < best.cost) then best = row end
    options[i] = row
  end
  return options, best
end

-- Forever Waylaid Crate Copper-per-Favor Ranker
function ProfessionSolver:RankWaylaidCrates(crates, prices, inventory, playerLevel, faction)
  crates = crates or {}
  prices = prices or {}
  local owned = Sanitize.SafeTable(inventory) or {}
  local lvl = Sanitize.SafeNum(playerLevel, 60)

  local ranked = {}
  for _, c in ipairs(crates) do
    if type(c) == "table" then
      local reqId = c.requiredItemId
      local reqCount = Sanitize.SafeNum(c.requiredCount, 1)
      local have = math_max(0, math_floor(Sanitize.SafeNum(owned[reqId], 0)))
      local missing = math_max(0, reqCount - have)
      local unitCost = getReagentUnitCost(reqId, prices)
      local acqCost = missing == 0 and 0 or unitCost > 0 and missing * unitCost or nil
      if c.alternatives then
        local _, best = self:CrateOptions(c,owned,function(id) return getReagentUnitCost(id,prices) end)
        acqCost, missing = best and best.cost, best and best.missing
      end
      local rewardCopper = Sanitize.SafeNum(c.copperReward, 0)
      local netCost = acqCost and acqCost - rewardCopper
      local favor = Sanitize.SafeNum(c.favorReward)
      if not c.alternatives and not favor then favor = Sanitize.SafeNum(c.reputationReward) end
      local cpf = netCost and favor and favor > 0 and netCost / favor or nil
      local canTurnIn = lvl >= Sanitize.SafeNum(c.minLevel, 1)
        and (not c.turnInFaction or c.turnInFaction == "Neutral" or c.turnInFaction == faction)

      table_insert(ranked, {
        crateId = c.id,
        name = recordLabel("crate", c, "Crate #"),
        requiredItemId = reqId,
        missingCount = missing,
        netCostCopper = netCost,
        favor = favor,
        copperPerFavor = cpf,
        xpReward = Sanitize.SafeNum(c.xpReward, 0),
        canTurnIn = canTurnIn,
      })
    end
  end

  table_sort(ranked, function(a, b)
    if a.copperPerFavor ~= b.copperPerFavor then
      return (a.copperPerFavor or math_huge) < (b.copperPerFavor or math_huge)
    end
    return (a.crateId or 0) < (b.crateId or 0)
  end)

  return ranked
end

-- Disenchant EV vs Vendor vs AH Comparator
function ProfessionSolver:CompareDisenchantVsVendor(item, dustPrices, disenchantTable)
  item = Sanitize.SafeTable(item) or {}
  dustPrices = Sanitize.SafeTable(dustPrices) or {}
  disenchantTable = Sanitize.SafeTable(disenchantTable) or {}

  local deEv = 0
  for _, outcome in ipairs(disenchantTable) do
    if type(outcome) == "table" then
      local chance = Sanitize.SafeNum(outcome.chance, 0)
      local minQ = Sanitize.SafeNum(outcome.minQty, 1)
      local maxQ = Sanitize.SafeNum(outcome.maxQty, minQ)
      local avgQty = (minQ + maxQ) * 0.5
      local price = Sanitize.SafeNum(dustPrices[outcome.itemId], 0)
      deEv = deEv + (chance * avgQty * price)
    end
  end

  local vendorCopper = Sanitize.SafeNum(item.sellCopper, 0)
  local ahRaw = item.id and Sanitize.SafeNum(dustPrices[item.id], 0) or 0
  local ahNetCopper = ahRaw * 0.95 -- 5% AH cut

  local rec = "vendor"
  local best = vendorCopper
  if deEv > best then
    rec = "disenchant"
    best = deEv
  end
  if ahNetCopper > best and item.bindType ~= "bop" then
    rec = "auction"
    best = ahNetCopper
  end

  return {
    recommendation = rec,
    deEvCopper = deEv,
    vendorCopper = vendorCopper,
    ahNetCopper = ahNetCopper,
    profitDeltaCopper = deEv - vendorCopper,
  }
end

return ProfessionSolver
