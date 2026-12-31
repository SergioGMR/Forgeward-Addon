-- Hunter class pages. No cast handlers, waypoints, or changes to pet state.
local _, ns = ...
ns.UI = ns.UI or {}
local PetBook = {}
ns.UI.PetBook = PetBook
local Safe, Training = ns.Sanitize, ns.PetTraining
local labels = {
  TEACH_NOW = { "TRAIN_TEACH_NOW", "You know R%d · Check points in Beast Training" },
  TEACHABLE = { "TRAIN_TEACHABLE", "You know it" },
  LIMIT = { "TRAIN_LIMIT", "R%d of R%d" },
  HUNTER = { "TRAIN_HUNTER", "Hunter %d+" },
  REACH = { "TRAIN_REACH", "Within reach" },
  FUTURE = { "TRAIN_FUTURE", "Later" },
  UNLISTED = { "TRAIN_UNLISTED", "No known source" },
  MAP = { "TRAIN_MAP", "Classic map" },
  NEXT_GOAL = { "TRAIN_NEXT_GOAL", "Pet cap R%d" },
  INNATE = { "TRAIN_INNATE", "Innate" },
  NATIVE = { "TRAIN_NATIVE", "This trait comes with the beast and cannot be trained." },
  ACTIVE = { "TRAIN_ACTIVE", "Active %d" },
  PASSIVE = { "TRAIN_PASSIVE", "Passive %d" },
  BROWSE = { "TRAIN_BROWSE", "Catalogue" },
  IMPROVE = { "TRAIN_IMPROVE", "%d possible upgrades" },
  IMPROVE_ONE = { "TRAIN_IMPROVE_ONE", "1 possible upgrade" },
  NO_UPGRADE = { "TRAIN_NO_UPGRADE", "No known upgrades" },
  SPELL = { "TRAIN_SPELL", "Spell #%d" },
  RANK = { "TRAIN_RANK", "Rank %d" },
  LEVEL = { "TRAIN_LEVEL", "Level %d" },
  RANGE = { "TRAIN_RANGE", "Level %d–%d" },
  BEST = { "TRAIN_BEST", "Max · R%d" },
  UPGRADE = { "TRAIN_UPGRADE", "R%d to R%d" },
  MAX = { "TRAIN_MAX", "Highest rank for this level" },
  KNOWN = { "TRAIN_KNOWN", "Learned" },
  SHOW_LEARNED = { "TRAIN_SHOW_LEARNED", "Show learned ranks" },
  COVERED = { "TRAIN_COVERED", "Superseded" },
  CURRENT = { "TRAIN_CURRENT", "Current rank %d" },
  FINISHED = { "TRAIN_FINISHED", "Your pet already knows the last rank. Show learned ranks to see its sources." },
  AVAILABLE = { "TRAIN_AVAILABLE", "Best by level" },
  RANKS = { "TRAIN_RANKS", "View ranks" },
  ANIMALS = { "TRAIN_ANIMALS", "Beasts (%d)" },
  TRAINERS = { "TRAIN_TRAINERS", "Trainers" },
  TRAINER = { "TRAIN_TRAINER", "Pet trainer" },
  NEAR = { "TRAIN_NEAR", "In a capital near the hunter trainer" },
  UNKNOWN = { "TRAIN_UNKNOWN", "Unverified rank" },
  NO_SOURCE = { "TRAIN_NO_SOURCE", "No known beast" },
  ANIMAL = { "TRAIN_ANIMAL", "Beast #%d" },
  OTHER = { "TRAIN_OTHER", "Other family" },
  GUIDE = { "TRAIN_GUIDE", "Pet ability catalogue" },
  PRIORITY = { "TRAIN_PRIORITY", "Your pet's family first. Choose a rank to see where to learn it." },
  GENERIC = { "TRAIN_GENERIC", "Browse by ability and rank to find beasts and trainers." },
  TEACH = { "TRAIN_TEACH", "Check Beast Training first. You can only tame beasts up to your own level." },
  TAME = { "TRAIN_TAME", "Tame a beast at or below your level. Use the ability until you learn it." },
  LESSON = { "TRAIN_LESSON", "Learn the rank from a pet trainer and teach it using Beast Training." },
  CITIES = { "TRAIN_CITIES", "Pet trainers in capital cities · Approximate locations" },
  CLASSIC = { "TRAIN_CLASSIC", "Classic reference" },
  REPORT = { "TRAIN_REPORT", "Reported in Forever" },
  SEEN = { "TRAIN_SEEN", "Tamed in Forever" },
  LOCATION = { "TRAIN_LOCATION", "Classic location" },
  DUNGEON = { "TRAIN_DUNGEON", "Dungeon #%d" },
  PET_LEVEL = { "TRAIN_PET_LEVEL", "Pet level %d" },
  NEXT = { "TRAIN_NEXT", "Next rank at level %d" },
  AUTO = { "TRAIN_AUTO", "Autocast" },
  MANUAL = { "TRAIN_MANUAL", "Manual cast" },
}
local function txt(key, ...)
  local pair = labels[key]
  local label = (ns.L or {})[pair[1]] or pair[2]
  if select("#", ...) == 0 then return label end
  return string.format(label, ...)
end

local fallback = "Interface\\Icons\\Ability_Hunter_BeastCall"
local function open(shell, kind, id)
  return function() shell:SelectSection("classes", { cardKind = kind, cardId = id }) end
end

local function spellRow(rows, id, learned)
  local name, icon = Training.Spell(id)
  local item = {
    title = learned and learned.name or name or txt("SPELL", id),
    icon = learned and learned.icon or icon or fallback,
    petSpell = id, detail = "",
  }
  rows[#rows + 1] = item
  return item
end

-- NPC and UI map IDs, rounded map coordinates. Sources in NOTICE.txt.
local cities = {
  Alliance = { {2879, 1453, 67, 37}, {10090, 1455, 71, 85}, {10089, 1457, 43, 9} },
  Horde = { {10088, 1454, 67, 15}, {10086, 1456, 54, 84} },
}
local function trainers()
  local ok, raw = Safe.SafeCall(_G.UnitFactionGroup, "player")
  local faction = ok and Safe.SafeStr(raw)
  if cities[faction] then return cities[faction] end
  local all = {}
  for _, side in ipairs({ cities.Alliance, cities.Horde }) do
    for _, city in ipairs(side) do all[#all + 1] = city end
  end
  return all
end

local function cityName(id)
  local name, loaded = Training.Location(id)
  if loaded then return name end
end

local function sourceText(source)
  local name = Training.BeastName(source[1])
  local family = Training.Family(source[2])
  local place = Training.Location(source[5]) or txt("DUNGEON", -source[5])
  return name or (family and family .. " #" .. source[1]) or txt("ANIMAL", source[1]), place, family
end

local function evidence(source)
  return txt(source[8] == 2 and "SEEN" or source[8] == 1 and "REPORT" or "CLASSIC")
end

local function origin(skill, rank, state)
  if skill.trainer then
    local first = trainers()[1]
    local place = cityName(first[2])
    return txt("TRAINER") .. (place and " · " .. place or "")
  end
  local first, locked = Training.Source(skill, rank, state.playerLevel)
  if first then
    local name, place = sourceText(first)
    local flag = first[8] == 0 and " (Classic)" or first[9] == 0 and " (" .. txt("MAP") .. ")" or ""
    local prefix = locked and txt("HUNTER", first[3]) .. " · " or ""
    return prefix .. name .. (locked and "" or " (" .. first[3] .. ")") .. " · " .. place .. flag
  end
  local family
  if skill.families then
    local first = next(skill.families)
    if first and not next(skill.families, first) then family = Training.Family(first) end
  end
  return (family and family .. " · " or "") .. txt("NO_SOURCE")
end

local function ability(shell, rows, state, skill, learned, catalogue)
  local incompatible = state.family and skill.families and not skill.families[state.family]
  local target = Training.Target(skill, state.level, state.family)
  local current = learned and learned.rank
  local first = skill.families and skill.families[state.family] or 1
  local suggestion = Training.Suggest(skill, state, target, current)
  local rank = suggestion or target or current or first
  if not target and not current and not skill.trainer then
    for i = first, #skill.ranks do
      if Training.Teachers(skill.ranks[i][1]) then rank = i; break end
    end
  end
  local item = spellRow(rows, current and learned.id or skill.ranks[rank][1], learned)
  item.action, item.click = txt("RANKS"), open(shell, "petspell", skill.root)
  item.targetRank, item.currentRank, item.suggestedRank = target, current, suggestion
  item.detail = origin(skill, rank, state)
  if suggestion and suggestion < target then
    item.detail = txt("NEXT_GOAL", target) .. " · " .. item.detail
  end
  if suggestion and not catalogue and Training.CanTeach(skill, suggestion) then
    item.detail = txt("TEACH_NOW", suggestion)
  end
  if current and target and current == target then
    item.value, item.tone = txt("BEST", current), "successFg"
    if not catalogue then
      local upcoming = skill.ranks[current + 1]
      item.detail = upcoming and txt("NEXT", upcoming[2]) or txt("MAX")
      if learned.auto ~= nil then item.detail = item.detail .. " · " .. txt(learned.auto and "AUTO" or "MANUAL") end
    end
  elseif current and suggestion then
    item.value, item.tone = txt("UPGRADE", current, suggestion), "positive"
  elseif current and target and current < target then
    item.value, item.tone = txt("LIMIT", current, target), "label"
  elseif current then
    item.value = txt("RANK", current)
  elseif incompatible then
    item.value, item.tone = txt("OTHER"), "label"
  elseif not target and state.level then
    item.value, item.tone = txt("LEVEL", skill.ranks[rank][2]), "label"
  else
    item.value = txt("RANK", rank)
  end
  item.order = incompatible and 4 or current and 1 or skill.trainer and 3 or 2
  return item
end

function PetBook.Known(shell, rows, state, passives)
  for _, learned in ipairs(state.list) do
    local dest = learned.passive and passives or rows
    if learned.skill then
      ability(shell, dest, state, learned.skill, learned, false)
    elseif learned.innate then
      local item = spellRow(dest, learned.id, learned)
      item.value, item.tone = txt("INNATE"), "label"
      item.detail = txt("NATIVE")
    else
      local item = spellRow(dest, learned.id, learned)
      if state.hunter then item.value = txt("UNKNOWN") end
      if learned.auto ~= nil then item.detail = txt(learned.auto and "AUTO" or "MANUAL") end
    end
  end
end

-- Keep the pet and the three controls in view when the list is paged.
-- The active/passive choice belongs to the same history entry as its filter.
function PetBook.Attach(shell, group, title, about, active, passive)
  local nav = ns.UI.Nav:Current()
  local passives = #active == 0 and #passive > 0 or (#passive > 0 and nav and nav.petPassives)
  group.entries = passives and passive or active
  local pending = 0
  for _, item in ipairs(group.entries) do
    if item.suggestedRank then pending = pending + 1 end
  end
  if #group.entries > 0 then
    local text = pending > 1 and txt("IMPROVE", pending) or txt(pending == 1 and "IMPROVE_ONE" or "NO_UPGRADE")
    about = about .. " · " .. text
  end
  group.pet = {
    title = title, detail = about, active = #active, passive = #passive, passives = not not passives,
    catalogue = open(shell, "petguide", "petguide"),
    switch = function(showPassives)
      if not nav or nav ~= ns.UI.Nav:Current() then return end
      nav.petPassives = showPassives
      shell:RefreshRoute()
    end,
  }
end

local function buildHeader(info)
  local Skin = ns.UI.Skin
  local bar = CreateFrame("Frame", nil, info)
  bar:SetAllPoints(info)
  bar.portrait = bar:CreateTexture(nil, "ARTWORK")
  bar.portrait:SetSize(48, 48)
  bar.portrait:SetPoint("LEFT", bar, "LEFT", 10, 0)
  local function line(y, size, weight, tone)
    local f = Skin.Text(bar, size, weight, tone)
    f:SetPoint("TOPLEFT", bar, "TOPLEFT", 68, y)
    f:SetSize(info:GetWidth() - 382, size + 6)
    f:SetWordWrap(false)
    return f
  end
  bar.title = line(-9, 15, "semibold", "value")
  bar.detail = line(-32, 11, "regular", "text")
  bar.catalogue = Skin.Button(bar, txt("BROWSE"), 100, 28, "secondary")
  bar.catalogue:SetPoint("RIGHT", bar, "RIGHT", -10, 0)
  local function mode(passive, x)
    local button = CreateFrame("Button", nil, bar)
    button:SetSize(92, 30)
    button:SetPoint("RIGHT", bar, "RIGHT", x, 0)
    button.label = Skin.Text(button, 12, "semibold", "text")
    button.label:SetPoint("CENTER", button, "CENTER", 0, 0)
    local fill = button:CreateTexture(nil, "HIGHLIGHT")
    fill:SetAllPoints(button)
    fill:SetColorTexture(0.7, 0.8, 1, 0.1)
    button.line = button:CreateTexture(nil, "ARTWORK")
    button.line:SetSize(80, 2)
    button.line:SetPoint("BOTTOM", button, "BOTTOM", 0, 0)
    Skin.PaintTexture(button.line, "accent")
    button:SetScript("OnClick", function()
      if bar.current and bar.current.passives ~= passive then bar.current.switch(passive) end
    end)
    return button
  end
  bar.active, bar.passive = mode(false, -210), mode(true, -118)
  info.pet = bar
  return bar
end

function PetBook.Header(info, pet)
  if not pet then
    if info.pet then info.pet.current = nil; info.pet:Hide() end
    info.heading:Show()
    info.hint:Show()
    return
  end
  info.heading:Hide()
  info.hint:Hide()
  info.alt:Hide()
  info.icon:Hide()
  local bar = info.pet or buildHeader(info)
  bar.current = pet
  bar:Show()
  bar.portrait:SetTexture(fallback)
  if not (InCombatLockdown and InCombatLockdown()) then
    Safe.SafeCall(_G.SetPortraitTexture, bar.portrait, "pet")
  end
  bar.title:SetText(pet.title)
  bar.detail:SetText(pet.detail)
  bar.catalogue:SetScript("OnClick", pet.catalogue)
  local function mode(button, key, count, selected)
    button.label:SetText(txt(key, count))
    local color = ns.UI.Skin.Color(selected and "accent" or "text")
    button.label:SetTextColor(color[1], color[2], color[3])
    if selected then button.line:Show() else button.line:Hide() end
    if count > 0 then button:Show() else button:Hide() end
  end
  mode(bar.active, "ACTIVE", pet.active, not pet.passives)
  mode(bar.passive, "PASSIVE", pet.passive, pet.passives)
end

local function catalogue(shell, rows, vm, state)
  vm.summary = txt("GUIDE") .. "\n" .. txt(state.family and "PRIORITY" or "GENERIC")
  for _, skill in ipairs(Training.abilities) do
    ability(shell, rows, state, skill, state.known[skill.root], true)
  end
  table.sort(rows, function(a, b)
    if a.order ~= b.order then return a.order < b.order end
    if a.title ~= b.title then return a.title < b.title end
    return a.petSpell < b.petSpell
  end)
end

local function ranks(shell, rows, vm, state, skill)
  local learned = state.known[skill.root]
  local target = Training.Target(skill, state.level, state.family)
  local suggestion = Training.Suggest(skill, state, target, learned and learned.rank)
  local name = Training.Spell(skill.root) or txt("SPELL", skill.root)
  local current = learned and learned.rank
  vm.summary = name .. (state.level and " · " .. txt("PET_LEVEL", state.level) or "")
    .. (current and " · " .. txt("CURRENT", current) or "") .. "\n" .. txt(skill.trainer and "LESSON" or "TEACH")
  if current then
    vm.option = { label = txt("SHOW_LEARNED"), empty = txt("FINISHED") }
  end
  for rank, pair in ipairs(skill.ranks) do
    local id = pair[1]
    local item = spellRow(rows, id)
    item.title = txt("RANK", rank) .. "  ·  " .. txt("LEVEL", pair[2])
    item.detail = origin(skill, rank, state)
    local sources = Training.Teachers(id)
    if skill.trainer or sources then
      item.action = skill.trainer and txt("TRAINERS") or txt("ANIMALS", #sources)
      item.click = open(shell, "petteachers", id)
    end
    -- A higher pet rank replaces the previous ranks. It doesn't prove that
    -- the hunter knows how to teach any of those individual ranks.
    if current and rank <= current then
      item.covered, item.dim, item.tone = true, true, "muted"
      item.value = rank == current and txt("KNOWN") or txt("COVERED")
    elseif Training.CanTeach(skill, rank) then
      item.value, item.tone = txt("TEACHABLE"), "positive"
    elseif rank == target then
      item.value, item.tone = txt("AVAILABLE"), "accent"
    elseif rank == suggestion then
      item.value, item.tone = txt("REACH"), "positive"
    elseif state.family and skill.families and (not skill.families[state.family] or rank < skill.families[state.family]) then
      item.value, item.tone = txt("OTHER"), "label"
    elseif state.level and pair[2] > state.level then
      item.value, item.tone = txt("FUTURE"), "label"
    elseif not skill.trainer and not sources then
      item.value, item.tone = txt("UNLISTED"), "label"
    end
    item.rank = rank
  end
end

local function teachers(shell, rows, vm, skill, rank, state)
  local id = skill.ranks[rank][1]
  local name, icon = Training.Spell(id)
  vm.summary = (name or txt("SPELL", id)) .. " · " .. txt("RANK", rank) .. "\n"
    .. txt(skill.trainer and "CITIES" or "TAME")
  if skill.trainer then
    for _, city in ipairs(trainers()) do
      local place = cityName(city[2])
      rows[#rows + 1] = {
        title = Training.BeastName(city[1]) or txt("TRAINER"),
        detail = place and (place .. string.format("  ~ %d, %d", city[3], city[4])) or txt("NEAR"),
        icon = icon or fallback, petSpell = id, npcId = city[1],
      }
      local row, arrow = rows[#rows], ns.UI.Arrow
      if arrow and arrow.GuideRow then
        arrow:GuideRow(shell, row, { mapId = city[2], x = city[3], y = city[4] }, row.title, (ns.L or {}).NAV_TRAINER or "Trainer")
      end
    end
    return
  end
  local later = {}
  for _, source in ipairs(Training.Teachers(id) or {}) do
    local beast, place, family = sourceText(source)
    local _, familyIcon = Training.Family(source[2])
    local levels = source[3] == source[4] and txt("LEVEL", source[3]) or txt("RANGE", source[3], source[4])
    if source[5] > 0 then place = place .. string.format("  ~ %.1f, %.1f", source[6], source[7]) end
    local tag = evidence(source)
    if source[8] > 0 and source[9] == 0 then
      tag = (source[8] == 1 and "Forever" or tag) .. " · " .. txt("LOCATION")
    end
    local locked = state.playerLevel and source[3] > state.playerLevel
    local list = locked and later or rows
    list[#list + 1] = {
      title = beast .. (family and " · " .. family or ""),
      value = levels, tone = locked and "label" or nil,
      detail = (locked and txt("HUNTER", source[3]) .. " · " or "") .. place .. " · " .. tag,
      icon = familyIcon or icon or fallback, petSpell = id, npcId = source[1],
    }
    local arrow = ns.UI.Arrow
    if arrow and arrow.GuideRow and source[5] > 0 then
      arrow:GuideRow(shell, list[#list], { mapId = source[5], x = source[6], y = source[7] }, beast, (ns.L or {}).NAV_TAME or "Taming")
    end
  end
  for _, row in ipairs(later) do rows[#rows + 1] = row end
end

function PetBook.Details(shell, rows, vm, state, kind, id)
  vm.petBook = true
  local skill, rank = Training.Lookup(id)
  if kind == "petspell" and skill then
    ranks(shell, rows, vm, state, skill)
  elseif kind == "petteachers" and skill then
    teachers(shell, rows, vm, skill, rank, state)
  else
    catalogue(shell, rows, vm, state)
  end
end

-- A dismissal or a level/skill change can happen without a new route plan.
-- Coalesce the bar and unit events. A closed panel does no collection.
function PetBook.Watch(shell, panel)
  local function visible()
    local vm = panel.vm
    return vm and vm.section == "classes" and shell:IsShown()
      and (vm.petBook or (vm.group and vm.group.id == "pet"))
  end
  local pending
  local function refresh()
    pending = nil
    if visible() and not (InCombatLockdown and InCombatLockdown()) then shell:RefreshRoute() end
  end
  local frame = CreateFrame("Frame", nil, panel.card)
  Training.OnBookChanged = refresh
  for _, event in ipairs({ "UNIT_PET", "UNIT_LEVEL", "PET_BAR_UPDATE", "PLAYER_REGEN_ENABLED" }) do
    pcall(frame.RegisterEvent, frame, event)
  end
  frame:SetScript("OnEvent", function(_, event, unit)
    if pending or not visible() then return end
    if event == "UNIT_PET" and Safe.SafeStr(unit) ~= "player" then return end
    if event == "UNIT_LEVEL" and Safe.SafeStr(unit) ~= "pet" and Safe.SafeStr(unit) ~= "player" then return end
    if InCombatLockdown and InCombatLockdown() then return end
    pending = true
    if not Safe.SafeCall((_G.C_Timer or {}).After, 0.15, refresh) then refresh() end
  end)
end
