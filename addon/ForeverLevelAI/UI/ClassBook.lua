-- Class-specific lists for the active character. All guide data are read-only.
-- Only quest and spell IDs from the sourced class index reach the client.
local _, ns = ...
local ClassBook, Safe = {}, ns.Sanitize
ns.UI.ClassBook = ClassBook
local labels = {
  QUEST_TITLE = { "CLASS_QUEST_TITLE", "%s · Level %d · Class quests" },
  QUEST_STATS = { "CLASS_QUEST_STATS", "In log %d · Check %d · Blocked %d\nFuture %d · Done %d" },
  QUEST_EMPTY = { "CLASS_QUEST_EMPTY", "No more quests in this class list." },
  QUEST_DONE = { "CLASS_QUEST_DONE", "Show completed quests" },
  SKILL_DONE = { "CLASS_SKILL_DONE", "Show learned spells" },
  KNOWN = { "CLASS_KNOWN", "Learned" },
  REPLACED = { "CLASS_REPLACED", "Superseded" },
  REVIEW = { "CLASS_REVIEW", "Check" },
  READY = { "CLASS_READY", "Turn in" },
  ACTIVE = { "CLASS_ACTIVE", "In progress" },
  FUTURE = { "CLASS_FUTURE", "Level %d+" },
  DELIVERED = { "CLASS_DELIVERED", "Completed" },
  CHAIN = { "CLASS_CHAIN", "Step %d/%d" },
  REQUIRE = { "CLASS_REQUIRE", "Requires %s" },
  REWARD = { "CLASS_REWARD", "Spell known" },
  REWARD_COUNT = { "CLASS_REWARD_COUNT", "Known spell %d" },
  QUEST_ALL = { "CLASS_QUEST_ALL", "Show all quests" },
  INTRO = { "CLASS_INTRO", "Optional intro" },
  PREREQ = { "CLASS_PREREQ", "Blocked" },
  TRAIN_TITLE = { "CLASS_TRAIN_TITLE", "%s · Trainer · Level %d" },
  TRAIN_STATS = { "CLASS_TRAIN_STATS", "Check %d · Missing req. %d · Future %d · Learned %d" },
  TRAIN_EMPTY = { "CLASS_TRAIN_EMPTY", "No further lessons in this list." },
  OPEN_TRAINERS = { "CLASS_OPEN_TRAINERS", "Find trainers" },
  TRAINER_MAP = { "CLASS_TRAINER_MAP", "%s trainers · %d locations" },
  MAP_HINT = { "CLASS_MAP_HINT", "Pick a trainer to mark it on the map. Resume your plan in Route." },
  OPEN = { "CLASS_OPEN", "View quest" },
  UNKNOWN = { "CLASS_UNKNOWN", "Not checked" },
  BY_LEVEL = { "CLASS_BY_LEVEL", "Level %d" },
  PRICE = { "CLASS_PRICE", "Base price" },
  RANK = { "CLASS_RANK", "Rank %d" },
  POISON = { "CLASS_POISON", "Poisons %d" },
  CAPITAL = { "CLASS_CAPITAL", "Capital city" },
  HERE = { "CLASS_HERE", "Here" },
  TRAINER_PRICE = { "CLASS_TRAINER_PRICE", "Trainer price" },
  LATER = { "CLASS_LATER", "Later" },
}

local function text(key, ...)
  local pair = labels[key]
  local s = (ns.L or {})[pair[1]] or pair[2]
  if select("#", ...) == 0 then return s end
  return string.format(s, ...)
end

local function tbl(value)
  return Safe.SafeTable(value) or {}
end

local function read(fn, ...)
  local ok, value = Safe.SafeCall(fn, ...)
  if ok then return Safe.Public(value) end
end

local function word(raw)
  local s = Safe.SafeStr(raw)
  if s and s ~= "" and #s <= 180 then return s end
end

local function inCombat()
  return InCombatLockdown and InCombatLockdown()
end

local function player(vm, snap)
  local ok, _, _, raw = Safe.SafeCall(_G.UnitRace, "player")
  local race = ok and Safe.SafeNum(raw) or Safe.SafeNum(snap.raceId)
  local side = word(read(_G.UnitFactionGroup, "player")) or word(snap.faction)
  local map = Safe.SafeNum(read((_G.C_Map or {}).GetBestMapForUnit, "player")) or Safe.SafeNum(snap.mapId)
  -- Spell lists use the game's own number; the compendium masks use the bit.
  local bit = Safe.RaceId(race)
  local code = side == "Alliance" and 1 or side == "Horde" and 2 or nil
  local slug = vm and vm.classSlug
  return { slug = slug, token = slug and slug:upper(), level = vm and vm.playerLevel, map = map,
    race = race, bit = bit, faction = code, side = code == 1 and "A" or code == 2 and "H" or nil }
end

-- Build step numbers from prerequisite links. Guide lists can also
-- contain mutually exclusive introductions, which are not required steps.
local series = {}
for _, chain in ipairs(ns.ClassGuideData.series) do
  for i, id in ipairs(chain) do
    series[id] = { root = chain[1], order = i, total = #chain }
  end
end

-- Some quests (e.g. The Hunter's Charm) are offered in both factions'
-- capitals. The compendium's first coordinate alone can be hostile.
local capitals = { [1453]=1, [1454]=2, [1455]=1, [1456]=2, [1457]=1, [1458]=2 }
local homes = { [1]=1453, [2]=1454, [3]=1455, [4]=1457, [5]=1458, [6]=1456, [7]=1455, [8]=1454 }
local regions = { [1411]=2, [1412]=2, [1420]=2, [1426]=1, [1429]=1, [1438]=1 }
local cityPoints = {}
for _, roster in pairs(ns.ClassGuideData.cities) do
  for _, ref in ipairs(roster) do
    cityPoints[ref[1]] = { mapId = ref[2], x = ref[3], y = ref[4] }
  end
end

local function starter(id, who, fallback)
  local choices = ns.ClassGuideData.starts[id]
  if not choices or not who.faction then
    local point = cityPoints[fallback]
    if point and capitals[point.mapId] ~= who.faction then point = nil end
    return nil, fallback, point and point.mapId, point
  end
  local index, score
  for i, entry in ipairs(choices) do
    local point = cityPoints[entry[1]]
    local map = point and point.mapId or entry[2]
    local side = capitals[map] or regions[map]
    if not side or side == who.faction then
      local weight = (map == who.map and 8 or 0) + (map == homes[who.race] and 4 or 0)
        + (capitals[map] and 2 or 0) + (side and 1 or 0)
      if not score or weight > score then index, score = i, weight end
    end
  end
  if index then
    local entry = choices[index]
    local point = cityPoints[entry[1]]
    return index, entry[1], point and point.mapId or entry[2], point
  end
end

function ClassBook.QuestStart(rec, snap)
  if not rec or rec.synthetic or rec.template or not rec.classMask or rec.classMask == 0 then return end
  local idx, npc, _, point = starter(rec.id, player(nil, snap), rec.starterNpcId)
  if npc and npc > 0 then return point or tbl(rec.starterCoords)[idx or 1], ns.Names.LocalNpc(npc) end
end

-- Parse only the current class. Do not load all quest bands to count a tab.
local parsed = {}
local function index(slug)
  if parsed[slug] then return parsed[slug] end
  local guide = ns.ClassGuideData
  local refs = { quests = {}, spells = {}, bySpell = {} }
  for raw in (guide.quests[slug] or ""):gmatch("[^\r\n]+") do
    local id, races, side, min, level, map, npc, previous = raw:match("^(%d+) (%d+) (%d+) (%d+) (%d+) (%d+) (%d+) ?(%d*)$")
    if id then
      refs.quests[#refs.quests + 1] = {
        id = tonumber(id), races = tonumber(races), side = tonumber(side), min = tonumber(min),
        level = tonumber(level), map = tonumber(map), npc = tonumber(npc), previous = tonumber(previous),
      }
    end
  end
  for raw in (guide.lessons[slug] or ""):gmatch("[^\r\n]+") do
    local n = {}
    for value in raw:gmatch("%d+") do n[#n + 1] = tonumber(value) end
    local pet = n[2] and slug == "hunter" and ns.PetTraining.Lookup(n[2])
    if n[3] and not (pet and pet.trainer) then
      local row = { level = n[1], id = n[2], cost = n[3], previous = n[4], other = n[5],
        talent = n[6], race = n[7], side = n[8], poison = n[9] }
      refs.spells[#refs.spells + 1] = row
      refs.bySpell[row.id] = row
    end
  end
  parsed[slug] = refs
  return refs
end

-- Three values: known, unknown to this character, or no usable API.
local function known(id)
  if not id or id < 1 or inCombat() then return end
  local api = _G.C_SpellBook or {}
  local bank = ((_G.Enum or {}).SpellBookSpellBank or {}).Player
  local found = Safe.SafeBool(read(api.IsSpellKnown, id, bank))
  if found then return true end
  local old = Safe.SafeBool(read(_G.IsPlayerSpell, id))
  if old then return true end
  local legacy = Safe.SafeBool(read(_G.IsSpellKnown, id))
  if legacy then return true end
  if found == false or old == false or legacy == false then return false end
end

local function zone(id)
  if id and id > 0 then return ns.Names.MapName(id) end
end

local function eligible(race, side, who)
  if side and side > 0 and side ~= who.faction then return false end
  return not race or race == 0 or race == who.race or race == who.bit
end

-- These optional local tables are read-only. They identify race variants
-- and spell rewards. Knowing a reward is not quest completion evidence.
local function guideSteps(who)
  local steps = {}
  local data = tbl(tbl(_G.WowFMisClase).c)
  for _, raw in ipairs(tbl(data[who.token])) do
    local chain = tbl(raw)
    local side, races = word(chain.f), tbl(chain.r)
    local matches = #races == 0 or not who.race
    for _, race in ipairs(races) do
      if Safe.SafeNum(race) == who.race then matches = true end
    end
    local applies = matches and (not side or not who.side or who.side == side)
    local rewards = tbl(chain.sp)
    local reward = #rewards == 1 and Safe.SafeNum(rewards[1]) or nil
    for _, step in ipairs(tbl(chain.p)) do
      local id = Safe.SafeNum(tbl(step).i)
      if id and id > 0 then
        if applies then
          steps[id] = { reward = reward }
        elseif not steps[id] then steps[id] = false end
      end
    end
  end
  return steps
end

local function questTitle(id, logged)
  local title = logged and word(logged.title)
  if title then return title end
  local label, ready = ns.Names.QuestTitle(id, { noRequest = true })
  if ready then return label end
  local q = tbl(tbl(_G.LibQuestieDB).Quest)
  if Safe.SafeBool(read(q.Exists, id)) then
    title = word(read(q.Get, id, "name"))
    if title then return title end
  end
  return label
end

local function openQuest(shell, id)
  return function() shell:SelectSection("chains", { cardKind = "quest", cardId = id }) end
end

local function order(a, b)
  if a.priority ~= b.priority then return a.priority < b.priority end
  if a.level ~= b.level then return a.level < b.level end
  if a.series ~= b.series then return (a.series or a.id) < (b.series or b.id) end
  if a.sequence ~= b.sequence then return a.sequence < b.sequence end
  if a.title ~= b.title then return a.title < b.title end
  return a.id < b.id
end

-- The default view puts actionable quests first. When expanding past
-- steps, group each chain by its most useful remaining step and read it
-- in sequence. Turn-ins and quests already in the log always stay on top.
local function sortQuests(entries)
  local view = ns.UI.Nav and ns.UI.Nav:Current()
  if not (view and view.showCovered) then return table.sort(entries, order) end
  local first = {}
  for _, q in ipairs(entries) do
    local best = first[q.series]
    if q.priority > 2 and (not best or order(q, best)) then first[q.series] = q end
  end
  table.sort(entries, function(a, b)
    if a.priority <= 2 or b.priority <= 2 then return order(a, b) end
    if a.series ~= b.series then return order(first[a.series], first[b.series]) end
    if a.sequence ~= b.sequence then return a.sequence < b.sequence end
    return order(a, b)
  end)
end

-- The first three steps lead to Tame Beast. The separate fourth step
-- teaches Beast Training. Knowing how to tame does not cover that visit.
local taming = { [6061]=true, [6062]=true, [6063]=true, [6064]=true, [94792]=true, [94978]=true }

local function questReward(part, chain)
  if part and taming[part.root] then return part.order == 4 and 5149 or 1515 end
  return chain and chain.reward
end

local function questDetail(q, who, info, intro, missing)
  local about = {}
  local _, npc, map = starter(q.id, who, q.npc)
  local place = zone(map or q.map)
  local high = q.min > who.level
  if not high or q.level ~= q.min or not place then
    local min = not high and q.min or nil
    about[#about + 1] = ns.UI.Skin.QuestLevelText(q.level, min, who.level) or text("BY_LEVEL", q.min)
  end
  if intro then
    about[#about + 1] = text("INTRO")
  elseif info then
    about[#about + 1] = text("CHAIN", info.order, info.total)
  end
  if missing then
    about[#about + 1] = text("REQUIRE", questTitle(missing) or ("#" .. missing))
  else
    if place then about[#about + 1] = place end
    local actor = npc and npc > 0 and ns.Names.LocalNpc(npc)
    if actor then about[#about + 1] = actor end
  end
  return table.concat(about, " · ")
end

local function questRows(shell, entries, who, snap, refs, visible)
  local journal, done, steps = {}, {}, guideSteps(who)
  for _, raw in ipairs(tbl(snap.questLog)) do
    local q = tbl(raw)
    local id = Safe.SafeNum(q.questId)
    if id then journal[id] = q end
  end
  if visible then
    for _, n in ipairs(tbl(snap.completedQuests)) do
      local id = Safe.SafeNum(n)
      if id then done[id] = true end
    end
  end
  local accepted, complete, future, rewarded, blocked = 0, 0, 0, 0, 0
  local api = _G.C_QuestLog or {}
  local function completed(id)
    if done[id] == nil then done[id] = Safe.SafeBool(read(api.IsQuestFlaggedCompleted, id)) end
    return done[id]
  end
  for _, q in ipairs(refs.quests) do
    local id, chain, log = q.id, steps[q.id], journal[q.id]
    local eligibleRace = q.races == 0 or (who.bit and Safe.MatchesRaceMask(q.races, who.bit))
    if log or (eligibleRace and eligible(nil, q.side, who) and chain ~= false) then
      if not visible then
        entries[#entries + 1] = q
      else
        local active = log or Safe.SafeBool(read(api.IsOnQuest, id))
        local ready = active and ns.UI.HUD.LogReady(id, log and Safe.SafeBool(log.isComplete))
        local intro = ns.ClassGuideData.introductions[id]
        local part = series[intro or id]
        local reward = questReward(part, chain)
        local missing, covered
        local label, tone, priority = text("REVIEW"), "positive", 3
        if active then
          accepted = accepted + 1
          label, tone, priority = text(ready and "READY" or "ACTIVE"), ready and "successFg" or "accent", ready and 1 or 2
        elseif completed(id) then
          complete = complete + 1
          label, tone, priority, covered = text("DELIVERED"), "muted", 7, true
        elseif q.min > who.level then
          future = future + 1
          label, tone, priority = text("FUTURE", q.min), "label", 5
        elseif reward and known(reward) then
          rewarded = rewarded + 1
          label, tone, priority, covered = text("REWARD"), "muted", 6, true
        elseif q.previous and completed(q.previous) == false then
          missing = q.previous
          blocked = blocked + 1
          label, tone, priority = text("PREREQ"), "label", 4
        end
        entries[#entries + 1] = {
          id = id, questId = id, title = questTitle(id, log), detail = questDetail(q, who, part, intro, missing),
          action = text("OPEN"), click = openQuest(shell, id), value = label, tone = tone,
          icon = ready and "Interface\\Icons\\INV_Misc_Note_01" or "Interface\\Icons\\INV_Scroll_03",
          priority = priority, level = q.min, series = part and part.root or intro or id,
          sequence = (not intro and part) and part.order or 0, covered = covered, dim = covered,
        }
      end
    end
  end
  if visible then sortQuests(entries) end
  return accepted, complete, future, rewarded, blocked
end

-- Only match a trainer offer by exact spell ID and class. No service is
-- bought, selected, opened or filtered. Observations last for this session.
local prices = {}
local function observe()
  if inCombat() then return end
  local slug = ns.Collect.Class()
  if not slug then return end
  local kind = Safe.SafeNum(read((_G.C_Trainer or {}).GetTrainerType))
  if kind and kind ~= 0 then return end
  local count = Safe.SafeNum(read(_G.GetNumTrainerServices))
  if not count or count < 1 or count > 512 then return end
  local spells = index(slug:lower()).bySpell
  for i = 1, count do
    local link = word(read(_G.GetTrainerServiceItemLink, i))
    local id = link and tonumber(link:match("spell:(%d+)"))
    if not id then
      local tip = tbl(read((_G.C_TooltipInfo or {}).GetTrainerService, i))
      local spell = Safe.SafeNum(((_G.Enum or {}).TooltipDataType or {}).Spell)
      if spell and Safe.SafeNum(tip.type) == spell then id = Safe.SafeNum(tip.id) end
    end
    if id and spells[id] then
      local cost = Safe.SafeNum(read(_G.GetTrainerServiceCost, i))
      if cost and cost >= 0 and cost <= 1000000000 then prices[id] = math.floor(cost) end
    end
  end
end

local function spellRank(id, supplement)
  local sub = word(read((_G.C_Spell or {}).GetSpellSubtext or _G.GetSpellSubtext, id))
  local rank = sub and tonumber(sub:match("%d+"))
  if not rank then rank = Safe.SafeNum(tbl(supplement[id])[4]) end
  if rank and rank >= 1 and rank <= 100 then return rank end
end

local function lessonRows(entries, who, refs, visible, coin)
  local review, learned, future, blocked = 0, 0, 0, 0
  local seen, higher, names = {}, {}, {}
  local costs = tbl(tbl(_G.WowFCostosEntrenador)[who.token])
  local function knows(id)
    if not id or id == 0 then return end
    if seen[id] == nil then seen[id] = known(id) end
    return seen[id]
  end
  local function spell(id)
    if not names[id] then
      local label, icon = ns.Names.SpellInfo(id)
      names[id] = { label, icon }
    end
    return names[id][1], names[id][2]
  end
  if visible then
    -- Some spellbooks show only the highest rank. Only collapse an older
    -- prerequisite if the two names also match, never a different spell.
    for _, row in ipairs(refs.spells) do
      if eligible(row.race, row.side, who) and knows(row.id) then
        local prev, title = row.previous, spell(row.id)
        while prev and prev > 0 and title and not higher[prev] and spell(prev) == title do
          higher[prev] = true
          local other = refs.bySpell[prev]
          prev = other and other.previous
        end
      end
    end
  end
  for _, row in ipairs(refs.spells) do
    if eligible(row.race, row.side, who) then
      if not visible then
        entries[#entries + 1] = row
      else
        local id = row.id
        local name, icon = spell(id)
        local rank = spellRank(id, costs)
        local have = knows(id)
        local summary = { text("BY_LEVEL", row.level) }
        if rank then summary[#summary + 1] = text("RANK", rank) end
        local value, priority = text("REVIEW"), 1
        local covered = have or higher[id]
        local needed
        if not covered then
          for _, dep in ipairs({ row.talent or 0, row.previous or 0, row.other or 0 }) do
            if dep > 0 and not higher[dep] and knows(dep) == false then needed = dep; break end
          end
        end
        if covered then
          value, priority = text(have and "KNOWN" or "REPLACED"), 5
          learned = learned + 1
        elseif row.level > who.level then
          value, priority = text("LATER"), 3
          future = future + 1
        elseif needed then
          value, priority = text("REQUIRE", spell(needed) or ("#" .. needed)), 4
          blocked = blocked + 1
        else
          review = review + 1
          if have == nil then value, priority = text("UNKNOWN"), 2 end
        end
        summary[#summary + 1] = value
        if row.poison and row.poison > 0 then summary[#summary + 1] = text("POISON", row.poison) end
        local price = prices[id] or row.cost
        summary[#summary + 1] = text(prices[id] and "TRAINER_PRICE" or "PRICE")
        entries[#entries + 1] = {
          id = id, spellRef = id, icon = icon or "Interface\\Icons\\INV_Misc_Book_07",
          title = name or string.format((ns.L or {}).TRAIN_SPELL or "Spell #%d", id),
          detail = table.concat(summary, " · "), value = coin(price),
          priority = priority, level = row.level, sequence = 0, cost = price,
          covered = covered, dim = covered, tone = covered and "muted" or priority == 1 and "positive" or "label",
        }
      end
    end
  end
  if visible then table.sort(entries, order) end
  return review, blocked, future, learned
end

local function locations(shell, entries, who)
  local instructor = tbl(tbl(_G.WowFDatos).entrenadoresClase)
  local current = who.map
  local function add(label, map, x, y, npc)
    if not label or not map or map < 1 or map % 1 ~= 0 or not x or not y or x < 0 or y < 0
      or x > 100 or y > 100 or x + y == 0 then return end
    local here = current == map
    local entry = {
      title = label, npcId = npc, icon = "Interface\\Icons\\INV_Misc_Book_07",
      detail = string.format("%s  ~ %.1f, %.1f", zone(map), x, y),
      value = here and text("HERE") or capitals[map] and text("CAPITAL") or nil,
      priority = here and 1 or capitals[map] and 2 or 3, tone = here and "accent" or "label",
    }
    local arrow = ns.UI.Arrow
    if arrow and arrow.GuideRow then
      arrow:GuideRow(shell, entry, { mapId = map, x = x, y = y }, label, (ns.L or {}).NAV_TRAINER or "Trainer")
    end
    entries[#entries + 1] = entry
  end
  for _, ref in ipairs(ns.ClassGuideData.cities[who.token] or {}) do
    if capitals[ref[2]] == who.faction then
      local label = ns.Names.LocalNpc(ref[1], true) or ns.Names.Label("npc", ref[1])
      add(label, ref[2], ref[3], ref[4], ref[1])
    end
  end
  -- Forever Leveling Guide supplies additional teachers in starting zones
  -- and towns, never replacing the localised city roster above.
  for _, raw in ipairs(tbl(instructor[who.token])) do
    local ref = tbl(raw)
    local map, side = Safe.SafeNum(ref[2]), word(ref[5])
    if not capitals[map] and (side == "N" or (who.side and side == who.side)) then
      add(word(ref[1]), map, Safe.SafeNum(ref[3]), Safe.SafeNum(ref[4]))
    end
  end
  table.sort(entries, function(a, b)
    if a.priority ~= b.priority then return a.priority < b.priority end
    if a.detail ~= b.detail then return a.detail < b.detail end
    return a.title < b.title
  end)
end

function ClassBook.Locations(shell, entries, vm, snap)
  locations(shell, entries, player(vm, snap))
  vm.classBook = true
  vm.summary = text("TRAINER_MAP", vm.className, #entries) .. "\n" .. text("MAP_HINT")
end

function ClassBook.Fill(shell, vm, snap, quests, trainer, kind, coin, defaultQuest)
  local who = player(vm, snap)
  local refs = index(who.slug)
  local showQuests = kind == "view:quest" or defaultQuest
  local active, completed, later, rewarded, locked = questRows(shell, quests.entries, who, snap, refs, showQuests)
  quests.heading = text("QUEST_TITLE", vm.className, who.level)
  local review = #quests.entries - active - completed - later - rewarded - locked
  quests.hint = text("QUEST_STATS", active, review, locked, later, completed)
  if rewarded > 0 then quests.hint = quests.hint .. " · " .. text("REWARD_COUNT", rewarded) end
  quests.empty = text("QUEST_EMPTY")
  if completed + rewarded > 0 then
    quests.option = { label = text(rewarded > 0 and "QUEST_ALL" or "QUEST_DONE"), empty = quests.empty }
  end
  local showSpells = kind == "view:trainer" or (defaultQuest and #quests.entries == 0)
  local check, blocked, future, have = lessonRows(trainer.entries, who, refs, showSpells, coin)
  trainer.heading = text("TRAIN_TITLE", vm.className, who.level)
  trainer.hint = text("TRAIN_STATS", check, blocked, future, have)
  trainer.empty = text("TRAIN_EMPTY")
  if have > 0 then trainer.option = { label = text("SKILL_DONE"), empty = trainer.empty } end
  if showSpells then
    if who.faction or tbl(tbl(_G.WowFDatos).entrenadoresClase)[who.token] then
      trainer.shortcut = { label = text("OPEN_TRAINERS"), click = function()
        shell:SelectSection("classes", { cardKind = "classtrainers", cardId = who.slug })
      end }
    end
  end
  vm.classQuests, vm.trainers = quests.entries, trainer.entries
end

function ClassBook.Watch(shell, panel)
  local f = CreateFrame("Frame", nil, panel.card)
  for _, name in ipairs({ "TRAINER_SHOW", "TRAINER_UPDATE", "SPELLS_CHANGED", "PLAYER_REGEN_ENABLED" }) do
    pcall(f.RegisterEvent, f, name)
  end
  local redraw
  local function refresh()
    redraw = nil
    local vm = panel.vm
    if vm and vm.section == "classes" and vm.group and vm.group.id == "trainer" and shell:IsShown() and not inCombat() then
      shell:RefreshRoute()
    end
  end
  f:SetScript("OnEvent", function(_, event)
    if inCombat() then return end
    if event == "TRAINER_SHOW" or event == "TRAINER_UPDATE" then observe() end
    if redraw or not shell:IsShown() then return end
    redraw = true
    if not Safe.SafeCall((_G.C_Timer or {}).After, 0.15, refresh) then refresh() end
  end)
end
