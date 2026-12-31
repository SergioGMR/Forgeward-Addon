-- ForeverLevelAI: read-only pet training. The pet's own spells are distinct
-- from the hunter's training list. Neither one implies a wild beast teaches it.
local _, ns = ...
local Safe, data = ns.Sanitize, ns.PetTrainingData
local Training = { abilities = data.abilities }
ns.PetTraining = Training

local byId, families = {}, {}
for _, skill in ipairs(data.abilities) do
  skill.root = skill.ranks[1][1]
  for rank, pair in ipairs(skill.ranks) do
    byId[pair[1]] = { skill = skill, rank = rank }
  end
  for family in pairs(skill.families or {}) do families[family] = true end
end
-- Some clients return the training spell rather than the learned passive.
byId[24440] = byId[23992]

-- Attack speed is a property of the tamed beast, not a trainable rank.
local innate = {
  [1263099]=true, [1263100]=true, [1263102]=true, [1263104]=true, [1263107]=true,
  [1263109]=true, [1263110]=true, [1263111]=true, [1263113]=true, [1263114]=true,
}

local function number(raw)
  local n = Safe.SafeNum(raw)
  if n and n > 0 and n == math.floor(n) then return n end
end

local function label(raw)
  local name = Safe.SafeStr(raw)
  if name and name ~= "" then return name end
end

local function read(fn, ...)
  local ok, raw = Safe.SafeCall(fn, ...)
  if ok then return Safe.Public(raw) end
end

Training.Spell = ns.Names.SpellInfo

function Training.Family(id)
  local raw = read((_G.C_CreatureInfo or {}).GetCreatureFamilyInfo, id)
  local info = Safe.SafeTable(raw)
  if info then return label(info.name), number(info.iconFile) or number(info.iconFileID) end
  return label(raw)
end

Training.BeastName = ns.Names.LocalNpc

function Training.Location(id)
  if id > 0 then return ns.Names.MapName(id) end
  return label(read(_G.GetRealZoneText, -id))
end

function Training.Lookup(id)
  local ref = byId[number(id)]
  if ref then return ref.skill, ref.rank end
end

function Training.Teachers(id)
  return data.teachers[id]
end

-- Only the player's open Beast Training window can confirm a rank the
-- hunter already knows. Remember positive matches for this UI session.
-- Do not infer the lower ranks or erase anything when a filter hides a row.
local teaching = {}
function Training.ObserveTraining()
  if InCombatLockdown and InCombatLockdown() then return end
  if ns.Collect.Class() ~= "hunter" then return end
  local count = number(read(_G.GetNumCrafts))
  if not count or count > 512 or not _G.GetCraftInfo then return end
  local name = Training.Spell(5149)
  local title = label(read(_G.GetCraftDisplaySkillLine)) or label(read(_G.GetCraftName))
  if name and title and title ~= name then return end
  local byName, changed = {}, false
  for _, skill in ipairs(Training.abilities) do
    local spellName = Training.Spell(skill.root)
    if spellName then
      if byName[spellName] ~= nil then byName[spellName] = false else byName[spellName] = skill end
    end
  end
  for slot = 1, count do
    local success, raw, sub, kind, _, _, cost = Safe.SafeCall(_G.GetCraftInfo, slot)
    local skill = success and byName[label(raw)]
    local identified = (title and title == name) or Safe.SafeNum(cost) ~= nil
    if identified and skill and label(kind) ~= "header" and not Safe.IsSecret(sub) then
      local rank = number((label(sub) or ""):match("%d+"))
      if not rank and #skill.ranks == 1 then rank = 1 end
      local pair = skill.ranks[rank]
      if pair and not teaching[pair[1]] then
        teaching[pair[1]], changed = true, true
      end
    end
  end
  if changed and Training.OnBookChanged then Training.OnBookChanged() end
end

function Training.CanTeach(skill, rank)
  return teaching[skill.ranks[rank][1]] == true
end

-- Returns the highest rank unlocked by the pet's level, or nil if we
-- cannot tell. Training points/loyalty and the hunter's knowledge are separate.
function Training.Target(skill, level, family)
  if not number(level) then return end
  local first = 1
  if skill.families and family then
    first = skill.families[family]
    if not first then return end
  end
  for rank = #skill.ranks, first, -1 do
    if skill.ranks[rank][2] <= level then return rank end
  end
end

-- A pet may meet a spell's level requirement well before its hunter can
-- tame any of the listed teachers. Preserve the reference order within the
-- hunter's reach. If none qualify, show the earliest future teacher.
function Training.Source(skill, rank, playerLevel)
  local sources = Training.Teachers(skill.ranks[rank][1])
  if not sources then return end
  local first = sources[1]
  for _, source in ipairs(sources) do
    if not playerLevel or source[3] <= playerLevel then return source, false end
    if source[3] < first[3] then first = source end
  end
  return first, true
end

-- Keep this separate from Target. The hunter may already know a rank in
-- Beast Training, even if its wild source is unknown or out of reach.
function Training.Suggest(skill, state, target, current)
  if not target or (current and current >= target) then return end
  if skill.trainer then return target end
  local first = skill.families and skill.families[state.family] or 1
  for rank = target, math.max(first, (current or 0) + 1), -1 do
    local source, locked = Training.Source(skill, rank, state.playerLevel)
    if Training.CanTeach(skill, rank) or (source and not locked) then return rank end
  end
end

function Training.Pet(snapshot)
  if _G.UnitExists and ns.Collect and ns.Collect.PetState and not (InCombatLockdown and InCombatLockdown()) then
    return ns.Collect:PetState()
  end
  return Safe.SafeTable(snapshot) or {}
end

local function familyId(pet)
  local ok, _, raw = Safe.SafeCall(_G.UnitCreatureFamily, "pet")
  local id = ok and number(raw)
  if id and families[id] then return id end
  local name = label(pet.family)
  if name then
    for family in pairs(families) do
      if Training.Family(family) == name then return family end
    end
  end
end

local function spellbook(add)
  local book = _G.C_SpellBook or {}
  local bank = ((_G.Enum or {}).SpellBookSpellBank or {}).Pet
  local count = bank and number(read(book.HasPetSpells))
  local found = false
  if count and book.GetSpellBookItemInfo then
    for i = 1, math.min(100, count) do
      local item = Safe.SafeTable(read(book.GetSpellBookItemInfo, i, bank))
      if item then
        -- Pet commands and stances also occupy slots. Their actionIDs
        -- are not spell IDs. Only use an actionID for an indexed spell.
        local id, action = number(item.spellID), number(item.actionID)
        if not byId[id] and not innate[id] and (byId[action] or innate[action]) then id = action end
        if id then add(id); found = true end
      end
    end
  end
  if found or not _G.GetSpellBookItemInfo then return end
  for i = 1, math.min(100, number(read(_G.HasPetSpells)) or 0) do
    local ok, _, info = Safe.SafeCall(_G.GetSpellBookItemInfo, i, "pet")
    local id = ok and number(info)
    if id then add(id) end
  end
end

function Training.Inspect(pet, hunter)
  local state = { list = {}, known = {}, hunter = hunter }
  if hunter and not (InCombatLockdown and InCombatLockdown()) then
    state.playerLevel = number(read(_G.UnitLevel, "player"))
  end
  if not Safe.SafeBool(pet.hasPet) then return state end
  state.level = number(pet.level)
  if InCombatLockdown and InCombatLockdown() then return state end
  if hunter then state.family = familyId(pet) end

  -- A spell can appear in both APIs or in more than one bar slot.
  -- Keep the best ID-backed rank and retain the bar's autocast setting.
  local seen, unranked = {}, {}
  local function add(id, name, icon, auto)
    local skill, rank
    if hunter and id then skill, rank = Training.Lookup(id) end
    local key = skill and skill.root or id or name
    local entry = seen[key] or (name and unranked[name])
    if not entry then
      entry = {}
      state.list[#state.list + 1] = entry
    end
    seen[key] = entry
    if not id then unranked[name] = entry end
    if not entry.rank or (rank and rank >= entry.rank) then
      entry.id, entry.skill, entry.rank = id, skill, rank
      entry.innate = innate[id]
      entry.passive = entry.innate or (skill and skill.trainer and skill.root ~= 2649)
      entry.name, entry.icon = entry.name or name, entry.icon or icon
    end
    if auto ~= nil then entry.auto = auto end
    if skill then state.known[skill.root] = entry end
  end

  if _G.GetPetActionInfo then
    for i = 1, 10 do
      local ok, raw, texture, token, _, allowed, auto, spell = Safe.SafeCall(_G.GetPetActionInfo, i)
      local name = ok and label(raw)
      if name and not Safe.IsSecret(token) and not Safe.SafeBool(token) and not name:match("^PET_") then
        local enabled
        if Safe.SafeBool(allowed) then enabled = Safe.SafeBool(auto) end
        add(number(spell), name, number(texture) or label(texture), enabled)
      end
    end
  end
  if hunter then
    spellbook(function(id)
      if not byId[id] and not innate[id] then return end
      if next(unranked) then
        local name, icon = Training.Spell(id)
        add(id, name, icon)
      else
        add(id)
      end
    end)
  end
  return state
end
