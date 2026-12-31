-- Read-only equipment advice from the current client, independent of the
-- example items in the compendium. The desktop export uses the same item
-- links, class checks and 128-item budget as the in-game Gear page.
local _, ns = ...
local S, Profiles = ns.Sanitize, ns.Engine.GearProfiles
local Advisor = {}
ns.Engine.GearAdvisor = Advisor

local slots = {
  INVTYPE_HEAD=1, INVTYPE_NECK=2, INVTYPE_SHOULDER=3, INVTYPE_BODY=4,
  INVTYPE_CHEST=5, INVTYPE_ROBE=5, INVTYPE_WAIST=6, INVTYPE_LEGS=7, INVTYPE_FEET=8,
  INVTYPE_WRIST=9, INVTYPE_HAND=10, INVTYPE_FINGER=11, INVTYPE_TRINKET=13,
  INVTYPE_CLOAK=15, INVTYPE_WEAPON=16, INVTYPE_WEAPONMAINHAND=16, INVTYPE_2HWEAPON=16,
  INVTYPE_WEAPONOFFHAND=17, INVTYPE_SHIELD=17, INVTYPE_HOLDABLE=17, INVTYPE_RANGED=18,
  INVTYPE_RANGEDRIGHT=18, INVTYPE_THROWN=18, INVTYPE_RELIC=18, INVTYPE_TABARD=19,
}
local armorCap = { mage=1, priest=1, warlock=1, rogue=2, druid=2, hunter=3, shaman=3, warrior=4, paladin=4 }
local armorSlot = { [1]=true, [3]=true, [5]=true, [6]=true, [7]=true, [8]=true, [9]=true, [10]=true }
local LEATHER, MAIL = 2, 3
-- Class masks by weapon subclass, off-hand-only weapons and relic subclass, from the SkillRaceClassInfo and
-- SkillLineAbility tables of build 1.60.1.71346. Forever is not Classic: rogues use axes, druids polearms.
local weaponClasses = { [0]=79, [1]=71, [2]=13, [3]=13, [4]=1115, [5]=1091, [6]=1031, [7]=399, [8]=7,
  [10]=1493, [13]=1101, [15]=1501, [16]=13, [18]=13, [19]=400 }
local OFFHAND_CLASSES = 77
local relicClasses = { [7]=2, [8]=1024, [9]=64 }
-- Fishing poles (weapon subclass 20) and the white profession tools are never gear.
local FISHING_POLE = 20
local tools = { [2901]=true, [5956]=true, [6219]=true, [7005]=true }
local function notGear(item)
  return tools[item.id] or (item.kind == 2 and item.sub == FISHING_POLE)
end
local statKeys = {
  STRENGTH="strength", AGILITY="agility", STAMINA="stamina", INTELLECT="intellect", SPIRIT="spirit",
  ATTACK_POWER="attackPower", SPELL_POWER="spellPower", SPELL_DAMAGE_DONE="spellPower",
  HIT_RATING="hit", CRIT_RATING="crit", HIT_SPELL_RATING="spellHit", CRIT_SPELL_RATING="spellCrit",
  MANA_REGENERATION="mp5", ARMOR="armor", DAMAGE_PER_SECOND="dps",
  SPELL_HEALING_DONE="healing", HEALING_DONE="healing", BLOCK_VALUE="blockValue",
  DEFENSE_SKILL_RATING="defense", DODGE_RATING="dodge", PARRY_RATING="parry", BLOCK_RATING="block",
  HASTE_RATING="haste", EXPERTISE_RATING="expertise",
}

local function api(name)
  return (C_Item and C_Item[name]) or _G[name]
end

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, raw = pcall(fn, ...)
  if ok then return S.Public(raw) end
end

-- Keep random suffixes and enchants on the link. A cache miss or an
-- unrecognized stat cannot silently turn the current piece into a zero.
local function readStats(item, class)
  local raw = S.SafeTable(call(api("GetItemStats"), item.link))
  if not raw then return end
  local any, ranged, damage, power = false
  for k, v in pairs(raw) do
    local suffix = S.SafeStr(k, ""):match("^ITEM_MOD_(.+)_SHORT$")
    local stat = statKeys[suffix]
    if S.SafeStr(k) == "RESISTANCE0_NAME" then stat = "armor" end
    if suffix == "RANGED_ATTACK_POWER" and class == "hunter" then stat = "attackPower" end
    local value = S.SafeNum(v)
    if not value then
      item.partial, item.incompleteStats = true, true
    elseif value ~= 0 and stat then
      any = true
      if stat == "armor" or stat == "dps" then
        item[stat] = value
      elseif suffix == "RANGED_ATTACK_POWER" then
        ranged = value
      elseif suffix == "SPELL_DAMAGE_DONE" then
        damage = value
      elseif suffix == "SPELL_POWER" then
        power = value
      else
        item.stats[stat] = (item.stats[stat] or 0) + value
      end
    elseif value ~= 0 then
      -- A readable extra effect (e.g. resistance) prevents automatic
      -- scoring. The ordinary attributes are still comparable. A protected
      -- key or value, on the other hand, could be one of those attributes.
      item.partial = true
      if not S.SafeStr(k) then item.incompleteStats = true end
    end
  end
  if ranged then item.stats.attackPower = math.max(item.stats.attackPower or 0, ranged) end
  if power or damage then
    item.stats.spellPower = math.max(power or 0, damage or 0)
    item.damageOnly = damage and not power
  end
  item.known = any
end

-- Match WoWSims' normalized families to WoW's inventory type and subclass.
-- A currently equipped weapon is evidence for its own proficiency only.
local weapons = { [0]=1, [1]=1, [15]=2, [13]=3, [4]=4, [5]=4, [6]=6, [10]=8, [7]=9, [8]=9 }
local ranged = { [2]=1, [18]=2, [3]=3, [16]=4, [19]=5 }
local hands = { INVTYPE_WEAPONMAINHAND=1, INVTYPE_WEAPON=2, INVTYPE_WEAPONOFFHAND=3, INVTYPE_2HWEAPON=4,
  INVTYPE_HOLDABLE=3, INVTYPE_SHIELD=3 }
local function family(item)
  if item.loc == "INVTYPE_HOLDABLE" then return 5 end
  if item.loc == "INVTYPE_SHIELD" then return 7 end
  if item.kind == 2 then return (item.slot == 18 and ranged or weapons)[item.sub] end
end

local function sameWeapon(item, c)
  return item and c.family and family(item) == c.family and hands[item.loc] == c.hand
end

local function matchesRecord(item, c, required)
  return item.slot == c.slot and item.known and item.name and item.link and tonumber(item.link:match("item:(%d+)")) == c.id
    and item.level == c.level and item.required == required and item.material == (armorSlot[c.slot] and c.material or nil)
    and (c.slot < 16 or sameWeapon(item, c))
end

local function recordFor(item)
  local record = ns.GearSourcesByID and ns.GearSourcesByID[item.id]
  if record and matchesRecord(item, record, record.required) then return record end
  -- Alternate indexes can be keyed by required level alone.
  if not record and ns.GearSources and item.required then
    for _, c in ipairs(ns.GearSources[item.required] or {}) do
      if c.id == item.id and matchesRecord(item, c, item.required) then return c end
    end
  end
end

local function allowedRecord(data, c)
  if c.faction and c.faction ~= data.faction then return false end
  if not S.MatchesClassMask(c.mask, data.classId) then return false end
  if c.vendorA or c.vendorH then
    return (data.faction == 1 and c.vendorA) or (data.faction == 2 and c.vendorH)
  end
  return true
end

local function recordSource(data, c)
  if c.quests or not allowedRecord(data, c) then return end
  local pilot = ns.Catalog and ns.Catalog.zulFarrak
  if pilot and c.dungeon and c.zone == pilot.area then
    local verified = false
    for _, id in ipairs(pilot.loot[c.dungeon] or {}) do
      if id == c.id then verified = true break end
    end
    if not verified then return end
  end
  if c.vendor or c.vendorA or c.vendorH then
    local horde = data.faction == 2
    return { kind="vendor", npc=c.vendor or (horde and c.vendorH or c.vendorA),
      zone=c.zone or (horde and c.zoneH or c.zoneA) }
  end
  return { kind=c.dungeon and "dungeon" or (c.craft and not c.drop and "craft" or "drop"),
    profession=c.craftId, npc=c.dungeon or c.drop, zone=c.zone, spell=c.craft }
end

local function inspect(data, entry, worn)
  local id = entry.itemId
  local ref = entry.itemLink or id
  if data.cache[ref] then return data.cache[ref] end
  local item = { id = id, level = entry.itemLevel, stats = {}, link = entry.itemLink }
  data.cache[ref] = item
  local read = api("GetItemInfo")
  if type(read) == "function" then
    local ok, name, link, quality, level, required, _, _, _, loc, icon, _, kind, sub, _, _, setId = pcall(read, ref)
    if ok then
      item.name = S.SafeStr(name)
      item.link = item.link or S.SafeStr(link)
      item.quality, item.icon = S.SafeNum(quality), S.SafeNum(icon)
      item.level = S.SafeNum(level) or item.level
      item.required, item.loc = S.SafeNum(required), S.SafeStr(loc)
      item.kind, item.sub = S.SafeNum(kind), S.SafeNum(sub)
      item.setBonus = S.SafeNum(setId, 0) > 0
      item.partial = item.setBonus
      item.slot = slots[item.loc]
    end
  end
  -- Some clients return the numeric class only on the instant query.
  if item.slot and (not item.kind or not item.sub) then
    local fast = api("GetItemInfoInstant")
    if type(fast) == "function" then
      local ok, _, _, _, _, _, kind, sub = pcall(fast, ref)
      if ok then
        item.kind = item.kind or S.SafeNum(kind)
        item.sub = item.sub or S.SafeNum(sub)
      end
    end
  end
  if armorSlot[item.slot] and item.kind == 4 then item.material = item.sub end
  if not item.name or not item.loc then
    data.missing[id] = true
    if ns.Names then item.name = ns.Names.ItemName(id) end
  end
  if worn then
    item.icon = item.icon or S.SafeNum(call(GetInventoryItemTexture, "player", entry.slotId))
  end
  if item.slot and item.link then
    readStats(item, data.class)
    item.record = recordFor(item)
    if item.record and item.record.special then item.special = true end
    local enchant = tonumber(item.link:match("item:%d+:(%d+)"))
    if enchant and enchant > 0 then item.partial, item.enchanted = true, true end
  end
  return item
end

-- Whether the character has learned a spell; nil when no API says it.
local function learned(spell)
  local known = call(IsPlayerSpell, spell)
  if known == nil then known = call(C_SpellBook and C_SpellBook.IsSpellKnown, spell) end
  if known == nil then known = call(IsSpellKnown, spell) end
  if known == nil then return nil end
  return known ~= false and known ~= 0
end

-- Being allowed to wear cloth does not make it hunter gear. Only the eight
-- armour slots use this rule: cloaks often have the same subclass as cloth.
local function hunterMail(data)
  if data.level < 40 then return false end
  for _, worn in pairs(data.worn) do
    if worn.material == MAIL then return true end
  end
  local known = learned(8737)
  -- With no spell API rely on level and the client's per-item check.
  if known == nil then data.mailUncertain = true end
  return known ~= false
end

local function wearable(data, item)
  if not item.slot or item.slot == 4 or item.slot == 19 then return false end
  if item.record and not allowedRecord(data, item.record) then return false end
  if not item.required or item.required > data.level then return false end
  if not item.kind or not item.sub then item.partial = true end
  if armorSlot[item.slot] and data.class == "hunter" then
    if item.material ~= LEATHER and not (item.material == MAIL and data.mail) then return false end
  elseif armorSlot[item.slot] and item.kind == 4 then
    local cap = armorCap[data.class] or 0
    if cap >= 3 and data.level < 40 then cap = cap - 1 end
    if not item.sub or item.sub > cap then return false end
  end
  if item.loc == "INVTYPE_SHIELD" and data.class ~= "paladin" and data.class ~= "warrior"
    and data.class ~= "shaman" then return false end
  if notGear(item) then return false end
  -- IsEquippableItem also accepts weapons the class can never use.
  if data.classId then
    local mask
    if item.kind == 2 then
      mask = weaponClasses[item.sub]
    elseif item.kind == 4 and item.loc == "INVTYPE_RELIC" then
      mask = relicClasses[item.sub]
    end
    if mask and not S.MatchesClassMask(mask, data.classId) then return false end
    if item.loc == "INVTYPE_WEAPONOFFHAND" and not S.MatchesClassMask(OFFHAND_CLASSES, data.classId) then
      return false
    end
  end
  local allowed = call(api("IsEquippableItem"), item.link or item.id)
  if allowed == false then return false end
  if allowed ~= true and allowed ~= 1 then item.partial = true end
  return true
end

-- Rating points and percentages are different units. Even a readable raw
-- change can cross a hit cap. Leave the verdict to the player in that case.
local ratings = { crit=true, hit=true, spellCrit=true, spellHit=true, haste=true, expertise=true,
  defense=true, dodge=true, parry=true, block=true }
local score = Profiles.Score

local function chooseSlot(data, item)
  local slot = item.slot
  if slot == 11 or slot == 13 then
    local left, right = data.worn[slot], data.worn[slot + 1]
    local blockedLeft = data.unavailable[slot] or (left and (not left.known or left.incompleteStats))
    local blockedRight = data.unavailable[slot+1] or (right and (not right.known or right.incompleteStats))
    if blockedLeft and not blockedRight then return slot+1 end
    if not left or blockedRight then return slot end
    if not right or score(right, data.profile) < score(left, data.profile) then return slot + 1 end
  end
  return slot
end

-- A weapon of another type that loses on everything needs no review. A one-hander
-- still does against a two-hander: it frees the other hand.
local function plainlyWorse(item, old)
  if not old or notGear(old) or not item.dps or not old.dps or item.dps >= old.dps or (item.armor or 0) > (old.armor or 0)
    or item.special or old.special
    or (old.loc == "INVTYPE_2HWEAPON" and item.loc ~= "INVTYPE_2HWEAPON") then return false end
  for stat, value in pairs(item.stats) do
    if value > (old.stats[stat] or 0) then return false end
  end
  for stat, value in pairs(old.stats) do
    if (item.stats[stat] or 0) > value then return false end
  end
  return true
end

-- With the off-hand free, a weaker one-hander still helps a character that fights with two weapons.
local DUAL_WIELD = 674
local function secondWeapon(data, row)
  local item, old = row.item, row.old
  if item.loc ~= "INVTYPE_WEAPON" or data.worn[17] or (old and old.id == item.id) or not data.classId
    or not S.MatchesClassMask(OFFHAND_CLASSES, data.classId) then return false end
  -- The off-hand may hold something that cannot be read: do not call it free.
  if data.unavailable[17] then return true end
  row.second = learned(DUAL_WIELD) ~= false
  return row.second
end

local function classify(data, row)
  local slot, item, old = row.slot, row.item, row.old
  if data.count == 0 or data.unavailable[slot] or not data.profile or not item.known or item.partial or (old and (not old.known or old.partial))
    or slot == 13 or slot == 14 then return "inspect" end
  -- Never treat a two-slot swap or a different proficiency as a single gain.
  if slot >= 16 then
    if not old or old.loc ~= item.loc or old.sub ~= item.sub then
      if not plainlyWorse(item, old) then return "inspect" end
      -- A one-hander fits either hand: it must lose to the off-hand weapon too (shields are kind 4).
      if item.loc == "INVTYPE_WEAPON" then
        local off = data.worn[17]
        if data.unavailable[17] or secondWeapon(data, row) or (off and off.kind ~= 4 and not plainlyWorse(item, off)) then
          return "inspect"
        end
      end
      row.delta = score(item, data.profile) - score(old, data.profile)
      return "keep"
    end
    if item.kind == 2 and (not item.dps or not old.dps) then return "inspect" end
    if slot == 16 and data.worn[17] then return "inspect" end
  end
  local before = old and old.stats or {}
  for stat in pairs(ratings) do
    if (item.stats[stat] or 0) ~= (before[stat] or 0) then
      row.ratingChange = true
      return "inspect"
    end
  end
  row.delta = score(item, data.profile) - score(old, data.profile)
  if item.special or (old and old.special) then return "inspect" end
  if data.class == "hunter" and data.profile.main == 0 and (slot == 16 or slot == 17)
    and old and item.dps ~= old.dps then
    row.meleeChange = true
  end
  if row.delta < 0.05 then
    if not secondWeapon(data, row) then return "keep" end
    -- The points compare it with the weapon in the main hand, which stays.
    row.delta = nil
    return "inspect"
  end
  if not Profiles.Relevant(data.profile, item, old) then
    row.offRole = true
    return "trade"
  end
  if old and old.material and item.material and old.material > item.material
    and (not old.armor or not item.armor) then return "trade" end
  for k, v in pairs(before) do
    if (item.stats[k] or 0) < v then return "trade" end
  end
  if old and ((item.armor or 0) < (old.armor or 0) or (item.dps or 0) < (old.dps or 0)) then return "trade" end
  return "upgrade"
end

-- Apply the inventory eligibility checks before the dungeon comparison.
function Advisor.DungeonOption(data, id, npc, area)
  local item = inspect(data, { itemId=id })
  if not data.profile or not item.loc or not item.required or not item.link
    or tonumber(item.link:match("item:(%d+)")) ~= id then return nil, "WAIT" end
  if not wearable(data, item) then return nil, "BLOCK" end
  local slot = chooseSlot(data, item)
  local dungeon = ns.Engine.InstanceGuide.ForBoss(npc)
  local row = { item=item, slot=slot, old=data.worn[slot], source={kind="dungeon",npc=npc,zone=area or dungeon and dungeon.area} }
  row.verdict = classify(data, row)
  return row
end

-- Compare the exact slot picked by the player, including the other ring.
function Advisor.ForSlot(data, entry, slot)
  if not slot or entry.slot == slot then return entry end
  local base = entry.item.slot
  if (base ~= 11 and base ~= 13) or (slot ~= base and slot ~= base + 1) then return end
  local row = { item=entry.item, slot=slot, old=data.worn[slot], source=entry.source }
  row.verdict = classify(data, row)
  return row
end

-- A paired slot can have the higher score and still be the only one with
-- a loss-free replacement. Prefer that swap for the shared list. Each slot
-- continues to display its own exact comparison in GearReview.
local function addComparison(data, item, source)
  local slot = chooseSlot(data, item)
  local row = { item=item, slot=slot, old=data.worn[slot], source=source }
  row.verdict = classify(data, row)
  if item.slot == 11 or item.slot == 13 then
    local other = Advisor.ForSlot(data, row, slot == item.slot and slot+1 or slot-1)
    if other.verdict == "upgrade" then data.improved[other.slot] = true end
    if row.verdict ~= "upgrade" and (other.verdict == "upgrade" or
        (row.verdict == "inspect" and other.verdict == "trade")) then
      row = other
    end
  end
  data.options[#data.options+1] = row
  if row.verdict == "upgrade" then
    data.upgrades = data.upgrades + 1
    data.improved[row.slot] = true
  end
end

-- The same reward can occur in the log, the selected route and the pool.
-- Prefer an item in the bags, then an accepted quest, then a new offer.
local function addCandidate(data, entry, source)
  local key = entry.itemLink or entry.itemId
  if data.seen[key] or data.equippedIds[entry.itemId] or data.inspected >= 128 then return end
  data.seen[key] = true
  local quick = api("GetItemInfoInstant")
  if type(quick) == "function" then
    local ok, _, _, _, loc = pcall(quick, key)
    if ok and S.SafeStr(loc) == "" then return end
  end
  data.inspected = data.inspected + 1
  local item = inspect(data, entry)
  if not wearable(data, item) then
    if item.loc and item.required then data.excluded[item.id] = true end
    return
  end
  data.seen[item.id] = true
  addComparison(data, item, source)
end

local rank = { upgrade=1, trade=2, keep=3, inspect=4 }
local function byGain(a, b)
  if a.verdict ~= b.verdict then return rank[a.verdict] < rank[b.verdict] end
  if a.delta ~= b.delta then return (a.delta or 0) > (b.delta or 0) end
  if a.slot ~= b.slot then return a.slot < b.slot end
  return a.item.id < b.item.id
end

-- Only used while a saved item is visible. Re-read its facts from the client,
-- even if it is no longer in the bags or quest log. Never add
-- it to the scan, eligible rewards or route.
function Advisor.SavedOption(data, wish)
  local slot = wish.slot
  local item = inspect(data, { itemId=wish.id })
  local row = { item=item, slot=slot, old=data.worn[slot], source={kind="saved"}, verdict="inspect" }
  -- A base item cannot stand in for the particular random enchantment the
  -- player saved. The exact link is only available in a live observation.
  local exact = item.link and tonumber(item.link:match("item:(%d+)")) == wish.id
  local fits = item.slot == slot or ((item.slot == 11 or item.slot == 13) and slot == item.slot + 1)
  if wish.suffix or not exact or not fits then
    row.item = { id=wish.id, name=exact and fits and item.name or nil, icon=exact and fits and item.icon or nil, stats={} }
    row.unverified = true
    return row
  end
  -- Old wishes might have come from pasted text. Verify every source afresh.
  if item.record then row.source = recordSource(data, item.record) or row.source end
  if wish.quest then
    for _, reward in ipairs((ns.QuestRewards and ns.QuestRewards(wish.quest)) or ns.ItemRewards()[wish.quest] or {}) do
      if math.abs(reward) == item.id then
        row.source = {kind="reward", questId=wish.quest, choice=reward < 0}
        break
      end
    end
  end
  if wearable(data, item) then row.verdict = classify(data, row) end
  return row
end

function Advisor.Review(inv, comp, pool)
  local profile = Profiles.For(inv)
  local data = { level=inv.level, class=inv.classSlug, classId=inv.classId, raceId=inv.raceId,
    faction=inv.faction == "Alliance" and 1 or inv.faction == "Horde" and 2 or nil,
    professions=inv.professions, profile=profile, worn={}, equippedIds={}, cache={},
    unavailable=inv.unavailableSlots or {}, seen={}, missing={}, excluded={}, inspected=0, options={}, improved={}, upgrades=0, count=0 }
  for _, eq in ipairs(inv.equippedGear) do
    data.worn[eq.slotId] = inspect(data, eq, true)
    data.equippedIds[eq.itemId] = true
    data.count = data.count + 1
  end
  if data.class == "hunter" then data.mail = hunterMail(data) end
  for _, entry in ipairs(inv.bags) do
    addCandidate(data, entry, { kind="bag", bagId=entry.bagId, slotId=entry.slotId })
  end
  local rewards = ns.ItemRewards()
  local seenQuests = {}
  data.seenQuests, data.completed = seenQuests, {}
  local function quest(id, title, logged, q)
    if not id or seenQuests[id] then return end
    if not logged and ns.QuestSkills and not ns.QuestSkills.Check(id, data.professions) then return end
    seenQuests[id] = true
    local choices = rewards[id] or (ns.QuestRewards and ns.QuestRewards(id))
    if not choices then return end
    local activity = ns.Engine.Episodes.QuestActivity(id, q, comp, q)
    for _, reward in ipairs(choices) do
      addCandidate(data, { itemId = math.abs(reward) }, {
        kind=logged and "log" or "offer", questId=id, title=title,
        choice=reward < 0, activity=activity,
      })
    end
  end
  for _, q in ipairs(inv.questLog) do quest(q.questId, q.title, true, q) end
  for _, q in ipairs(pool or {}) do
    if not q.synthetic and not q.template and not q.inLog and not q.tooHigh and not q.prereqEpisodeIds
      and (q.minLevel or 1) <= inv.level and not (ns.Guide and ns.Guide.turnedIn and ns.Guide.turnedIn[q.id]) then
      quest(q.id, q.title, false, q)
    end
  end
  table.sort(data.options, byGain)
  return data
end

-- The player can obtain useful rewards outside the active route. Require
-- known quest eligibility and positive confirmation of every prerequisite.
-- A protected or unavailable completion flag is not an uncompleted quest.
local function completed(data, id)
  if ns.Guide and ns.Guide.turnedIn and ns.Guide.turnedIn[id] then return true end
  if data.completed[id] == nil then
    local fn = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted or IsQuestFlaggedCompleted
    data.completed[id] = S.SafeBool(call(fn, id), "unknown")
  end
  return data.completed[id]
end

local function eligibleReward(data, id, rule)
  if not rule or data.seenQuests[id] or rule.min > data.level or rule.level > data.level
    or (rule.faction and rule.faction ~= data.faction)
    or not S.MatchesClassMask(rule.mask, data.classId) or not S.MatchesRaceMask(rule.race, data.raceId)
    or (ns.QuestSkills and not ns.QuestSkills.Check(id, data.professions))
    or completed(data, id) ~= false then return false end
  for _, required in ipairs(rule.all or {}) do
    if completed(data, required) ~= true then return false end
  end
  if rule.any then
    for _, required in ipairs(rule.any) do
      if completed(data, required) == true then return true end
    end
    return false
  end
  return true
end

local function questSource(data, c)
  for _, signed in ipairs(c.quests) do
    local id = math.abs(signed)
    local rule = ns.GearRewardRules and ns.GearRewardRules[id]
    if eligibleReward(data, id, rule) then
      local activity = rule.activity == 1 and "dungeon" or rule.activity == 2 and "group" or nil
      return { kind="reward", questId=id, activity=activity, choice=signed < 0 }
    end
  end
end

-- Select a few promising alternatives per slot before asking the client for
-- any item. A clear gain is useful even if a trade-off scores higher. Use
-- round-robin passes so a busy quest log cannot exhaust the budget on hats.
local function priority(a, b)
  if a.tier ~= b.tier then return a.tier < b.tier end
  if a.gain ~= b.gain then return a.gain > b.gain end
  return a.base.id < b.base.id
end

local function shortList(data)
  local cap = armorCap[data.class] or 0
  if cap >= MAIL and data.level < 40 then cap = cap - 1 end
  if data.class == "hunter" and not data.mail then cap = LEATHER end
  local known, top = {}, {}
  for _, row in ipairs(data.options) do known[row.item.id] = true end
  local function consider(c, required)
    local id = c.id
    if known[id] or data.equippedIds[id] or data.excluded[id] or data.seen[id] or not allowedRecord(data, c) then return end
    local slot = chooseSlot(data, c)
    local old = data.worn[slot]
    if data.unavailable[slot] or (old and (not old.known or old.incompleteStats)) then return end
    if armorSlot[slot] and (not c.material or c.material > cap or (data.class == "hunter" and c.material < LEATHER)) then return end
    if slot >= 16 and (not sameWeapon(old, c) or (slot == 16 and data.worn[17] and c.hand == 4)) then return end
    if not Profiles.Relevant(data.profile, c, old) then return end
    local gain = score(c, data.profile) - score(old, data.profile)
    if gain < .05 then return end
    local source = c.quests and questSource(data, c) or recordSource(data, c)
    if not source then return end
    local clean = (c.armor or 0) >= (old and old.armor or 0) and (c.dps or 0) >= (old and old.dps or 0)
    local manual = c.special or slot == 13 or slot == 14
    if old then
      for stat, v in pairs(old.stats) do
        if (c.stats[stat] or 0) < v then clean = false; break end
      end
    end
    for stat in pairs(ratings) do
      if (c.stats[stat] or 0) ~= (old and old.stats[stat] or 0) then manual = true; break end
    end
    local tier = manual and 3 or clean and 1 or 2
    local list = top[slot] or {}
    top[slot] = list
    list[#list+1] = { base=c, required=required, gain=gain, tier=tier, source=source }
  end
  local floor = math.max(1, data.level-15)
  for level=data.level,floor,-1 do
    for _, candidate in ipairs(ns.GearSources[level] or {}) do consider(candidate, level) end
  end
  -- Most quests and some other items have no explicit item level requirement.
  for _, c in ipairs(ns.GearSources[0] or {}) do
    if c.level >= floor and c.level <= data.level + 5 then consider(c, 0) end
  end
  for _, list in pairs(top) do table.sort(list, priority) end
  return top
end

function Advisor.AddSources(data)
  local quick = api("GetItemInfoInstant")
  if not ns.GearSources or not data.profile or data.count == 0 or data.inspected >= 128
    or type(quick) ~= "function" or (InCombatLockdown and InCombatLockdown()) then return end
  local options = shortList(data)
  local budget = math.min(48, 128 - data.inspected)
  for pass=1,4 do
    for slot=1,18 do
      local choice = options[slot] and options[slot][pass]
      if choice and budget > 0 then
        local c = choice.base
        budget = budget - 1
        data.inspected = data.inspected + 1
        local ok, raw, _, _, loc = pcall(quick, c.id)
        if ok and S.SafeNum(raw) == c.id and slots[S.SafeStr(loc)] == c.slot then
          local item = inspect(data, { itemId=c.id })
          -- Never turn unverified index numbers into a displayed stat.
          if matchesRecord(item, c, choice.required) and wearable(data, item) then
            addComparison(data, item, choice.source)
          end
        end
      end
    end
  end
end

-- Write plain item facts beside the snapshot. No cached links, models,
-- computed verdicts or unrecognized client fields travel in this table.
local function cleanName(value)
  local text = S.SafeStr(value)
  if text and #text > 0 and #text <= 256 and not text:find("[%c|]") then return text end
end

-- gearScan v1 has a closed set of keys. Extra in-game fields stay local.
local exported = {strength=true, agility=true, stamina=true, intellect=true, spirit=true, attackPower=true,
  spellPower=true, crit=true, hit=true, spellCrit=true, spellHit=true, mp5=true}

local function observation(item, slot)
  local stats, partial = nil, item.partial
  if item.known then
    stats = { armor = item.armor, dps = item.dps }
    for key, value in pairs(item.stats) do
      if exported[key] then stats[key] = value else partial = true end
    end
  end
  return { id=item.id, slot=slot, name=cleanName(item.name), quality=item.quality,
    level=item.level, required=item.required, material=item.material, stats=stats, partial=partial or nil }
end

function Advisor.Export(snapshot)
  if not snapshot.equippedGear or #snapshot.equippedGear == 0 then return end
  local data = Advisor.Review(snapshot, _G.ForeverLevelAI_Compendium, ns.Route and ns.Route.candidates)
  local scan = { version=1, items={}, excluded={}, unavailable={}, blocked={} }
  if not data.mailUncertain then scan.mail = data.mail end
  for _, eq in ipairs(snapshot.equippedGear) do
    local row = observation(data.worn[eq.slotId], eq.slotId)
    row.worn = true
    scan.items[#scan.items+1] = row
  end
  for _, option in ipairs(data.options) do
    local source = option.source
    local row = observation(option.item, option.item.slot)
    row.bag, row.position = source.bagId, source.slotId
    row.quest, row.title = source.questId, cleanName(source.title)
    scan.items[#scan.items+1] = row
  end
  for id in pairs(data.excluded) do scan.excluded[#scan.excluded+1] = id end
  for slot in pairs(ns.Collect:UnavailableSlots(snapshot)) do scan.unavailable[#scan.unavailable+1] = slot end
  for id, blocked in pairs(ns.RouteBlock and ns.RouteBlock.Get() or {}) do
    if blocked == true and type(id) == "number" then scan.blocked[#scan.blocked+1] = id end
  end
  table.sort(scan.excluded)
  table.sort(scan.unavailable)
  table.sort(scan.blocked)
  return scan
end

return Advisor
