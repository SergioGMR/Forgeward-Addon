-- ForeverLevelAI Engine/GearValue.lua
-- V_gear Equivalent-XP Valuation (WoWSims stat weights + weapon DPS/speed -> kill-speed gain
-- -> combat time saved over item lifespan) & Interactive Spellbook DPS/HPS/EHP Simulator.
-- Clean-room GPL-3.0-or-later implementation (Strict WoW Lua 5.1).

local ADDON_NAME, ns = ...
ns = ns or {}
ns.Engine = ns.Engine or {}

local Sanitize = ns.Sanitize
local GearValue = {}
ns.Engine.GearValue = GearValue

local type = type
local pairs = pairs
local math_max = math.max
local math_min = math.min

function GearValue:ScoreItem(item, specProfile)
  if type(item) ~= "table" or type(specProfile) ~= "table" then
    return 0
  end
  local score = 0
  local weights = specProfile.statWeights or {}
  local stats = item.stats or {}

  for statKey, statVal in pairs(stats) do
    local w = Sanitize.SafeNum(weights[statKey], 0)
    local v = Sanitize.SafeNum(statVal, 0)
    score = score + (v * w)
  end

  local armor = Sanitize.SafeNum(item.armor, 0)
  local armorW = Sanitize.SafeNum(specProfile.armorWeight, 0)
  score = score + (armor * armorW)

  local minD = Sanitize.SafeNum(item.minDamage, 0)
  local maxD = Sanitize.SafeNum(item.maxDamage, 0)
  local speed = Sanitize.SafeNum(item.weaponSpeed, 0)
  if speed > 0 and (minD > 0 or maxD > 0) then
    local dps = ((minD + maxD) * 0.5) / speed
    local dpsW = Sanitize.SafeNum(specProfile.weaponDpsWeight, 2.0)
    score = score + (dps * dpsW)

    -- Slower weapon bonus for melee instant strikes when configured
    local speedW = Sanitize.SafeNum(specProfile.weaponSpeedWeight, 0)
    if speedW ~= 0 then
      score = score + ((speed - 2.0) * speedW * 4.0)
    end
  end

  return score
end

function GearValue:EvaluateUpgrade(candidateItem, currentItem, specProfile, context)
  context = context or {}
  local candScore = self:ScoreItem(candidateItem, specProfile)
  local curScore = currentItem and self:ScoreItem(currentItem, specProfile) or 0
  local delta = candScore - curScore

  if delta <= 0 then
    return {
      isUpgrade = false,
      candidateScore = candScore,
      currentScore = curScore,
      scoreDelta = delta,
      killSpeedGainPct = 0,
      savedCombatSeconds = 0,
      equivalentXp = 0,
    }
  end

  local level = Sanitize.SafeNum(context.level, 30)
  local baseScore = Sanitize.SafeNum(context.currentTotalScore, math_max(curScore * 6.0, level * 14.0))
  if baseScore < 20 then
    baseScore = 20
  end

  local gainPct = delta / (baseScore + delta)
  if gainPct > 0.5 then
    gainPct = 0.5
  end

  local defaultLifespan = math_max(1, math_min(8, 60 - level))
  local lifespanLevels = Sanitize.SafeNum(context.lifespanLevels, defaultLifespan)
  local combatHoursPerLevel = Sanitize.SafeNum(context.combatHoursPerLevel, 1.25)
  local xpPerHour = Sanitize.SafeNum(context.xpPerHour, 10000 + level * 650)

  local savedCombatHours = lifespanLevels * combatHoursPerLevel * gainPct
  local savedCombatSeconds = savedCombatHours * 3600
  local equivalentXp = savedCombatHours * xpPerHour

  return {
    isUpgrade = true,
    candidateScore = candScore,
    currentScore = curScore,
    scoreDelta = delta,
    killSpeedGainPct = gainPct,
    savedCombatSeconds = savedCombatSeconds,
    equivalentXp = equivalentXp,
  }
end

local function computeSpellMetrics(stats, spellModel)
  local level = Sanitize.SafeNum(stats.level, 30)
  local stamina = Sanitize.SafeNum(stats.stamina, 0)
  local intellect = Sanitize.SafeNum(stats.intellect, 0)
  local agility = Sanitize.SafeNum(stats.agility, 0)
  local spellPower = Sanitize.SafeNum(stats.spellPower, 0)
  local healingPower = Sanitize.SafeNum(stats.healingPower, spellPower)
  local attackPower = Sanitize.SafeNum(stats.attackPower, 0)
  local armor = Sanitize.SafeNum(stats.armor, 0)
  local baseHealth = Sanitize.SafeNum(stats.baseHealth, 300 + level * 20)
  local baseMana = Sanitize.SafeNum(stats.baseMana, 200 + level * 25)
  local hastePct = Sanitize.SafeNum(stats.hastePct, 0)

  -- Effective Health Pool (Classic/Forever armor DR formula capped at 75%)
  local maxHealth = baseHealth + (stamina * 10)
  local attackerLevel = Sanitize.SafeNum(spellModel.attackerLevel, level)
  local armorDenom = armor + 400 + (85 * attackerLevel)
  local armorDr = (armorDenom > 0) and (armor / armorDenom) or 0
  if armorDr > 0.75 then
    armorDr = 0.75
  end
  local avoidance = math_min(0.5, Sanitize.SafeNum(stats.dodge, 0) + Sanitize.SafeNum(stats.parry, 0))
  local ehp = maxHealth / math_max(0.25, 1.0 - armorDr)
  local ehpWithAvoidance = ehp / math_max(0.25, 1.0 - avoidance)

  local kind = spellModel.kind or "damage"
  local gcd = Sanitize.SafeNum(spellModel.gcd, 1.5)
  local rawCast = Sanitize.SafeNum(spellModel.castTime, gcd)
  local effCast = math_max(gcd, rawCast / (1.0 + math_max(0, hastePct)))
  local manaCost = Sanitize.SafeNum(spellModel.manaCost, 0)
  local maxMana = baseMana + (intellect * 15)

  local coeff = Sanitize.SafeNum(spellModel.coefficient, math_min(1.0, rawCast / 3.5))
  local apCoeff = Sanitize.SafeNum(spellModel.apCoefficient, 0)
  local critMult = Sanitize.SafeNum(spellModel.critMultiplier, kind == "melee" and 2.0 or 1.5)
  local baseCrit = Sanitize.SafeNum(stats.critChance, 0.05) + (intellect / 6000) + (kind == "melee" and (agility / 2000) or 0)
  local critChance = math_min(0.95, math_max(0, baseCrit))

  if kind == "heal" then
    local baseAvg = (Sanitize.SafeNum(spellModel.minHeal, 0) + Sanitize.SafeNum(spellModel.maxHeal, 0)) * 0.5
    local rawHeal = baseAvg + (healingPower * coeff)
    local expectedHeal = rawHeal * (1.0 + critChance * (critMult - 1.0))
    local hps = expectedHeal / effCast
    local hpm = (manaCost > 0) and (expectedHeal / manaCost) or 0
    local oomSeconds = (manaCost > 0) and ((maxMana / manaCost) * effCast) or math.huge
    return {
      kind = "heal",
      expectedHit = 0,
      expectedHeal = expectedHeal,
      dps = 0,
      hps = hps,
      hpm = hpm,
      dpm = 0,
      oomSeconds = oomSeconds,
      ehp = ehp,
      ehpWithAvoidance = ehpWithAvoidance,
      armorDr = armorDr,
      maxHealth = maxHealth,
    }
  end

  local baseAvg = (Sanitize.SafeNum(spellModel.minDamage, 0) + Sanitize.SafeNum(spellModel.maxDamage, 0)) * 0.5
  local hitChance = math_min(0.99, math_max(0.5, Sanitize.SafeNum(spellModel.baseHit, 0.96) + Sanitize.SafeNum(stats.hitChance, 0)))
  local scaledDmg = baseAvg + (spellPower * coeff) + (attackPower * apCoeff)
  local expectedHit = scaledDmg * hitChance * (1.0 + critChance * (critMult - 1.0))
  local dps = expectedHit / effCast
  local dpm = (manaCost > 0) and (expectedHit / manaCost) or 0
  local oomSeconds = (manaCost > 0) and ((maxMana / manaCost) * effCast) or math.huge

  return {
    kind = kind,
    expectedHit = expectedHit,
    expectedHeal = 0,
    dps = dps,
    hps = 0,
    dpm = dpm,
    hpm = 0,
    oomSeconds = oomSeconds,
    ehp = ehp,
    ehpWithAvoidance = ehpWithAvoidance,
    armorDr = armorDr,
    maxHealth = maxHealth,
  }
end

function GearValue:SimulateSpell(stats, spellModel, deltaStats)
  local baseStats = Sanitize.SafeTable(stats) or {}
  local model = Sanitize.SafeTable(spellModel) or {}
  local baseRes = computeSpellMetrics(baseStats, model)

  if type(deltaStats) ~= "table" then
    return baseRes
  end

  local merged = {}
  for k, v in pairs(baseStats) do
    merged[k] = v
  end
  for k, dv in pairs(deltaStats) do
    local d = Sanitize.SafeNum(dv, 0)
    merged[k] = Sanitize.SafeNum(merged[k], 0) + d
  end

  local nextRes = computeSpellMetrics(merged, model)
  nextRes.delta = {
    dpsDelta = nextRes.dps - baseRes.dps,
    dpsPctDelta = (baseRes.dps > 0) and ((nextRes.dps - baseRes.dps) / baseRes.dps) or 0,
    hpsDelta = nextRes.hps - baseRes.hps,
    hpsPctDelta = (baseRes.hps > 0) and ((nextRes.hps - baseRes.hps) / baseRes.hps) or 0,
    ehpDelta = nextRes.ehp - baseRes.ehp,
    ehpPctDelta = (baseRes.ehp > 0) and ((nextRes.ehp - baseRes.ehp) / baseRes.ehp) or 0,
  }
  return nextRes
end

return GearValue
