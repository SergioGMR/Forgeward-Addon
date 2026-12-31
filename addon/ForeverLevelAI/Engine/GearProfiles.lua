-- Local leveling estimates, in talent tab order. Role and relative stat
-- priorities informed by WoWSims Forever (ui/specs, 9cb908d2, see NOTICE).
-- The leveling and pet adjustments here are heuristics, not a DPS simulation.
-- "main" and "ranged" apply only to their own weapon slots. Feral forms, for
-- instance, should not get credit for the listed DPS of a staff.
local _, ns = ...
local S = ns.Sanitize
local Profiles = {}
ns.Engine.GearProfiles = Profiles

local function weights(slug, role, armor, main, ranged, stats)
  return { specSlug=slug, role=role, armorWeight=armor, main=main, ranged=ranged, statWeights=stats }
end

local trees = {
  hunter = {
    -- The ranged presets share a base. Give AP, agility and survivability
    -- more relative weight for Bestial pets, direct weapon damage for MM.
    weights("beast-mastery", "pet", .05, 0, 7.7,
      {agility=3.14, attackPower=1.1, stamina=.85, intellect=.7, spirit=.3, mp5=1}),
    weights("marksmanship", "shots", .03, 0, 9.4,
      {agility=2.94, attackPower=1, stamina=.55, intellect=1.05, spirit=.4, mp5=1.45}),
    weights("survival", "survival", .06, 8, 2,
      {agility=2.65, strength=1, attackPower=1, stamina=.93, intellect=.65, spirit=.25, mp5=.5}),
    general=weights("hunter", "shots", .05, 0, 10.5,
      {agility=2.3, attackPower=1, stamina=.9, intellect=.8, spirit=.45, mp5=1}),
  },
  warrior = {
    weights("arms", "melee", .05, 16.7, 0, {strength=2.2, agility=1.76, attackPower=1, stamina=.8}),
    weights("fury", "melee", .05, 12.6, 0, {strength=2.2, agility=1.7, attackPower=1, stamina=.72}),
    weights("protection", "tank", .07, 1.4, 0, {stamina=1.15, strength=.62, agility=.56, attackPower=.27, blockValue=.45}),
  },
  paladin = {
    weights("holy", "healer", .025, 0, 0, {healing=1, intellect=.85, mp5=.87, spirit=.24, stamina=.32}),
    weights("protection", "tank", .08, 1.6, 0, {stamina=1.2, strength=.71, agility=.44, blockValue=.6,
      intellect=.35, spellPower=.45, attackPower=.28, mp5=.5}),
    weights("retribution", "melee", .05, 14.3, 0, {strength=2.4, agility=1.7, attackPower=1,
      intellect=1, spellPower=.65, stamina=.75, mp5=.3}),
    general=3,
  },
  rogue = {
    weights("assassination", "melee", .04, 8.44, 0, {agility=2.06, strength=1.1, attackPower=1, stamina=.55}),
    weights("combat", "melee", .04, 10.57, 0, {agility=1.96, strength=1.1, attackPower=1, stamina=.65}),
    weights("subtlety", "melee", .04, 10.47, 0, {agility=1.93, strength=1.1, attackPower=1, stamina=.7}),
    general=2,
  },
  priest = {
    weights("discipline", "healer", .02, 0, 0, {healing=1, intellect=.4, spirit=.2, stamina=.3, mp5=.4}),
    weights("holy", "healer", .02, 0, 0, {healing=1, intellect=.35, spirit=.3, stamina=.25, mp5=.6}),
    weights("shadow", "caster", .02, 0, 0, {spellPower=1, intellect=.36, spirit=.24, stamina=.27, mp5=.18}),
    general=3,
  },
  shaman = {
    weights("elemental", "caster", .02, 0, 0, {spellPower=1, intellect=.4, spirit=.17, stamina=.32, mp5=.5}),
    weights("enhancement", "melee", .04, 14.4, 0, {strength=2.2, agility=1.54, attackPower=1, intellect=1.7,
      spellPower=.76, spirit=.28, stamina=.74, mp5=.55}),
    weights("restoration", "healer", .025, 0, 0, {healing=1, intellect=.56, mp5=.85, spirit=.25, stamina=.28}),
    general=2,
  },
  mage = {
    weights("arcane", "caster", .02, 0, 0, {spellPower=1, intellect=.68, stamina=.21, spirit=.31, mp5=.39}),
    weights("fire", "caster", .02, 0, 0, {spellPower=1, intellect=.47, stamina=.24, spirit=.2, mp5=.3}),
    weights("frost", "caster", .02, 0, 0, {spellPower=1, intellect=.36, stamina=.26, spirit=.26, mp5=.28}),
    general=3,
  },
  warlock = {
    weights("affliction", "caster", .02, 0, 0, {spellPower=1, intellect=.33, stamina=.5, spirit=.28, mp5=.2}),
    weights("demonology", "caster", .03, 0, 0, {spellPower=1, intellect=.35, stamina=.65, spirit=.18, mp5=.18}),
    weights("destruction", "caster", .02, 0, 0, {spellPower=1, intellect=.53, stamina=.37, spirit=.22, mp5=.24}),
  },
  druid = {
    weights("balance", "caster", .02, 0, 0, {spellPower=1, intellect=.4, spirit=.22, stamina=.29, mp5=.36}),
    weights("feral", "feral", .08, 0, 0, {agility=2.3, strength=2, attackPower=1, stamina=1.1}),
    weights("restoration", "healer", .025, 0, 0, {healing=1, intellect=.45, spirit=.5, stamina=.29, mp5=.74}),
    general=2,
  },
}

local function read(fn, ...)
  if type(fn) ~= "function" then return end
  local ok, a, b, c, d, e, f = pcall(fn, ...)
  if ok then return S.Public(a), S.Public(b), S.Public(c), S.Public(d), S.Public(e), S.Public(f) end
end

local function validName(name)
  if type(name) == "string" and #name > 0 and #name <= 96 and not name:find("[|%c]") then return name end
end

local function points(raw, limit)
  local n = S.SafeNum(raw)
  if n and n >= 0 and n <= limit and n == math.floor(n) then return n end
end

-- Read the active player's committed points only. Some Classic clients
-- return name, icon, points... while others start with id, name, ..., points.
local function tab(i, group)
  local first, name, third, _, fifth
  if group then first, name, third, _, fifth = read(GetTalentTabInfo, i, false, false, group) end
  if first == nil then first, name, third, _, fifth = read(GetTalentTabInfo, i) end
  if type(first) == "string" then return validName(first), points(third, 100) or points(fifth, 100) end
  if type(first) == "number" then return validName(name), points(fifth, 100) end
end

local function talentRanks(i, group, aimName)
  local num = points(read(GetNumTalents, i), 60)
  if not num or num == 0 then return end
  local total, aim, complete = 0, nil, true
  for index=1,num do
    local name, _, _, _, raw, maximum
    if group then name, _, _, _, raw, maximum = read(GetTalentInfo, i, index, false, false, group) end
    if name == nil then name, _, _, _, raw, maximum = read(GetTalentInfo, i, index) end
    local rank = points(raw, 10)
    if not validName(name) or not rank then
      complete = false
    else
      total = total + rank
      if aimName and (name == aimName or name == "Careful Aim") and rank <= 5 and S.SafeNum(maximum, 5) == 5 then
        aim = rank
      end
    end
  end
  return complete and total or nil, aim
end

-- Forever 1.60 uses the active traits configuration. Read only purchased
-- ranks. Trees can arrive out of order or share a single treeID, so map
-- learned entries by definition / spell ID, not by their position or text.
local function activeTalents(class)
  local traits = C_Traits
  local index = ns.GearTalentIDs and ns.GearTalentIDs[class]
  if not (index and traits and C_ClassTalents) then return end
  local config = S.SafeNum(read(C_ClassTalents.GetActiveConfigID))
  if not config or config <= 0 or read(traits.ConfigHasStagedChanges, config) then return end
  local info = S.SafeTable(read(traits.GetConfigInfo, config))
  local ids = info and S.SafeTable(info.treeIDs)
  if not ids or #ids == 0 then return end
  local tabs, seen, aim = {0,0,0}, {}, nil
  for _, raw in ipairs(ids) do
    local treeID = S.SafeNum(raw)
    local nodes = treeID and S.SafeTable(read(traits.GetTreeNodes, treeID))
    if not nodes then return end
    for _, key in ipairs(nodes) do
      local id = S.SafeNum(key)
      if not id then return end
      if not seen[id] then
        seen[id] = true
        local node = S.SafeTable(read(traits.GetNodeInfo, config, id))
        if not node then return end
        local rank = points(node.ranksPurchased, 10)
        if rank == nil and not S.IsSecret(node.ranksPurchased) then
          rank = points(node.currentRank, 10) or points(node.activeRank, 10)
        end
        if not rank then return end
        if rank > 0 then
          local committed = S.SafeTable(node.entryIDsWithCommittedRanks)
          local active = S.SafeTable(node.activeEntry)
          local entries = S.SafeTable(node.entryIDs)
          local entryID = (committed and S.SafeNum(committed[1])) or (active and S.SafeNum(active.entryID))
            or (entries and #entries == 1 and S.SafeNum(entries[1]))
          local entry = entryID and S.SafeTable(read(traits.GetEntryInfo, config, entryID))
          local defID = entry and S.SafeNum(entry.definitionID)
          local tree = defID and index[defID]
          local spell
          if defID and not tree then
            local def = S.SafeTable(read(traits.GetDefinitionInfo, defID))
            spell = def and (S.SafeNum(def.spellID) or S.SafeNum(def.overriddenSpellID))
            tree = spell and index[spell]
          end
          if not tree then return end
          tabs[tree] = tabs[tree] + rank
          if class == "hunter" and (defID == 134473 or spell == 1223984) and rank <= 5 then aim = rank end
        end
      end
    end
  end
  if next(seen) then return tabs, aim end
end

local function leading(tabs)
  local best, highest = nil, 0
  for i, total in ipairs(tabs) do
    if total > highest then
      best, highest = i, total
    elseif total == highest then
      best = nil
    end
  end
  return best
end

local function talents(class)
  local active, careful = activeTalents(class)
  if active then return leading(active), nil, active, careful end
  local count = points(read(GetNumTalentTabs), 10)
  if count and count ~= 3 then return end
  local group = points(read(GetActiveTalentGroup), 10)
  if group == 0 then group = nil end
  local tabs, names, aim = {}, {}, nil
  for i=1,3 do
    local name, total = tab(i, group)
    local hunter = class == "hunter" and i == 2 and total ~= 0
    if not total or hunter then
      local spell
      if hunter then
        spell = validName(read(C_Spell and C_Spell.GetSpellName, 1223984))
          or validName(read(GetSpellInfo, 1223984)) or "Careful Aim"
      end
      local sum, rank = talentRanks(i, group, spell)
      total = total or sum
      if rank and total and rank <= total then aim = rank end
    end
    if not total then return end
    names[i], tabs[i] = name, total
  end
  local best = leading(tabs)
  return best, names[best], tabs, aim
end

function Profiles.For(inv,previewTree,form)
  local class = inv.classSlug
  local byClass = trees[class]
  if not byClass then return end
  local tree, name, tabs, aim = talents(class)
  if previewTree and byClass[previewTree] then tree,name,aim=previewTree,nil,nil end
  local base = byClass[tree] or byClass[byClass.general or 1] or byClass.general
  local profile = { classSlug=class, tree=tree, name=name, points=tabs,
    specSlug=tree and base.specSlug or class, role=base.role, carefulAim=aim,
    armorWeight=base.armorWeight, main=base.main, ranged=base.ranged, statWeights={} }
  for k, v in pairs(base.statWeights) do profile.statWeights[k] = v end
  if class=="druid" and tree==2 then
    local bear=form=="bear"
    if not form and not previewTree then
      local ok,id=S.SafeCall(GetShapeshiftFormID)
      id=ok and S.SafeNum(id)
      bear=id==5 or id==8
    end
    if bear then
      profile.form,profile.armorWeight="bear",.18
      profile.statWeights.stamina=2.4
      profile.statWeights.agility=2
    elseif form=="cat" then profile.form="cat" end
  end
  -- Forever spell 1223984 converts 20% intellect to AP per learned rank.
  -- This can apply to *any* Hunter build with points in the second tree.
  if aim and aim > 0 then
    profile.statWeights.intellect = profile.statWeights.intellect + .2 * aim * profile.statWeights.attackPower
  end
  return profile
end

function Profiles.WeaponWeight(profile, slot)
  if slot == 18 then return profile.ranged end
  if slot == 16 then return profile.main end
  if slot == 17 then return profile.main * .5 end
  return 0
end

-- Some items list the same bonus for ranged and general attack power,
-- or for spell damage and healing. Count one effective value per role.
function Profiles.StatPoints(item, profile, field, slot)
  if not item or not profile then return 0 end
  if field == "armor" then return (item.armor or 0) * profile.armorWeight end
  if field == "dps" then
    local dps = item.dps
    if not dps and item.minDamage and item.maxDamage and (item.weaponSpeed or 0) > 0 then
      dps = (item.minDamage + item.maxDamage) / (2 * item.weaponSpeed)
    end
    return (dps or 0) * Profiles.WeaponWeight(profile, slot or item.slot)
  end
  local stats, weights = item.stats or {}, profile.statWeights
  if field == "rangedPower" and profile.classSlug == "hunter" then
    return math.max(0, (stats.rangedPower or 0) - (stats.attackPower or 0)) * weights.attackPower
  end
  if field == "spellPower" and weights.healing and not stats.healing and not item.damageOnly then
    return (stats.spellPower or 0) * weights.healing
  end
  return (stats[field] or 0) * (weights[field] or 0)
end

-- The comparison's point column follows precisely the same rules as sorting.
function Profiles.Score(item, profile, slot)
  if not item or not profile then return 0 end
  local value = Profiles.StatPoints(item, profile, "armor", slot) + Profiles.StatPoints(item, profile, "dps", slot)
  for stat in pairs(item.stats or {}) do
    if stat ~= "armor" and stat ~= "dps" then
      value = value + Profiles.StatPoints(item, profile, stat, slot)
    end
  end
  return value
end

local function positive(stats, a, b, c)
  return (stats[a] or 0) > 0 or (stats[b] or 0) > 0 or (stats[c] or 0) > 0
end

-- Reject off-role gear from the shortlist. Local bag and quest options
-- stay visible for comparison even if only a secondary attribute improves.
function Profiles.Relevant(profile, item, old)
  local role, stats = profile.role, item.stats
  if item.dps and Profiles.WeaponWeight(profile, item.slot) > 0 and item.dps > (old and old.dps or 0) then return true end
  if role == "shots" or role == "pet" or role == "survival" then
    return positive(stats, "agility", "attackPower", "rangedPower")
      or (role == "survival" and (stats.strength or 0) > 0)
      or ((profile.carefulAim or 0) > 0 and (stats.intellect or 0) > 0 and (stats.spellPower or 0) == 0 and not stats.healing)
  elseif role == "caster" then
    return positive(stats, "intellect", "spellPower", "mp5")
  elseif role == "healer" then
    return positive(stats, "intellect", "healing", "mp5") or (not item.damageOnly and (stats.spellPower or 0) > 0)
      or (stats.spirit or 0) > 0
  elseif role == "tank" then
    return positive(stats, "strength", "agility", "blockValue") or (stats.stamina or 0) > 0
  end
  return positive(stats, "agility", "strength", "attackPower")
end

return Profiles
