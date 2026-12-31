-- Resolve the teaching item independently of the equipment score. The
-- active player's professions and the exact verified crafting spell are
-- required. Never infer a recipe from an item name or a saved wish.
local _, ns = ...
local S, Trades, ref = ns.Sanitize, ns.Trades, ns.RecipeVendors
local Recipes = {}
ns.Engine.GearRecipes = Recipes
local skills = { [1]=171, [2]=164, [3]=333, [4]=202, [8]=165, [11]=197 }

local function read(fn, ...)
  local ok, value = S.SafeCall(fn, ...)
  if ok then return S.Public(value) end
end

-- Bags are already available to Gear. Do not query the bank or the auction
-- house, or interfere with the normal inventory/quest inspection budget.
function Recipes.Prepare(data, inv, comp)
  data.crafting = { cache={}, bags={}, reputation={}, comp=comp }
  for _, item in ipairs(inv.bags or {}) do
    local id = S.SafeNum(item.itemId)
    if id then data.crafting.bags[id] = true end
  end
end

local function standing(ctx, id)
  if not id then return end
  local known = ctx.reputation[id]
  if known then return known end
  local raw = S.SafeTable(read(C_Reputation and C_Reputation.GetFactionDataByID, id))
  local rank, name
  if raw then
    rank, name = S.SafeNum(raw.reaction), S.SafeStr(raw.name)
  else
    local ok, label, _, reaction = S.SafeCall(GetFactionInfoByID, id)
    if ok then rank, name = S.SafeNum(reaction), S.SafeStr(label) end
  end
  known = { name=name, rank=rank }
  ctx.reputation[id] = known
  return known
end

local function addLocation(out, offer, npc, x, y, side)
  local faction = offer.reputation
  if faction == 0 then faction = side == 1 and 2586 or 2587 end
  out[#out+1] = {
    id=offer.npc, fallback=npc[1], kind=npc[6] or offer.gate, specialty=offer.specialty,
    position={ mapId=npc[3], x=x, y=y },
    faction=faction, rank=offer.rank and offer.rank > 0 and offer.rank or nil, favor=offer.favor,
  }
end

local function locations(data, result, offers)
  local out = result.locations
  for _, offer in ipairs(offers or {}) do
    local npc = ref.npcs[offer.npc]
    if npc and (npc[2] == 0 or npc[2] == data.faction) then
      local points = ref.spawnPoints[offer.npc]
      if points then
        for _, xy in ipairs(points) do addLocation(out, offer, npc, xy[1], xy[2], data.faction) end
      else
        addLocation(out, offer, npc, npc[4], npc[5], data.faction)
      end
    end
  end
  -- Favor the standing the player actually has and then their current zone.
  -- Keep the remaining points selectable, including a roaming NPC's spawns.
  local map = S.SafeNum(read(C_Map and C_Map.GetBestMapForUnit, "player"))
  local best
  for i, place in ipairs(out) do
    local info = standing(data.crafting, place.faction)
    place.repName, place.standing = info and info.name, info and info.rank
    if place.favor then
      local currency = S.SafeTable(read(C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo, 3402))
      place.balance = currency and S.SafeNum(currency.quantity)
    end
    local value = place.position.mapId == map and 1 or 0
    if place.rank and place.standing then value = value + (place.standing >= place.rank and 4 or -4) end
    if not best or value > best then best, result.first = value, i end
  end
end

local function find(data, row, profession, spell, line)
  local ctx = data.crafting
  local book = ctx.book
  if not book.owned[line] then return end
  local item = row.item
  local result = { id=item.id, spell=spell, line=line, profession=profession,
    level=book.levels[line], cap=book.caps[line], locations={}, first=1 }
  if item.id == 9718 and spell == 11923 and line == 164 then
    -- This is a use effect of Broken Blade of Heroes, not a learnable spell.
    result.repair, result.required = 9719, 190
    return result
  end
  local meta = ns.Crafting.Recipe(line, spell)
  if not meta or meta.product ~= item.id then return end
  result.meta = meta
  result.required, result.sources, result.pattern = meta.required, meta.sources, meta.pattern
  result.known = Trades.RecipeKnown(book, line, spell, meta.pattern)
  result.scanned = book.known[line] ~= nil
  if result.level and result.required and result.level < result.required then
    result.shortfall = result.required - result.level
  end
  if result.known then return result end
  if meta.pattern and ctx.bags[meta.pattern] then
    result.inBags = true
    return result
  end
  local offers = meta.pattern and ref.patterns[meta.pattern]
  if offers then locations(data, result, offers) end
  if #result.locations == 0 then
    local reward = ref.quests[meta.pattern]
    -- A vendor on the opposite faction is not a route. Some recipes also
    -- have a normal trainer or quest source on this side.
    if meta.pattern == 251460 and data.faction == 2 then
      result.quest = 96026
    elseif reward and (not reward[2] or reward[2] == 0 or reward[2] == data.faction) then
      result.quest, result.choice = reward[1], reward[3]
    elseif ref.teachers[spell] then
      result.trainer = true
      locations(data, result, ref.teachers[spell])
    elseif offers then
      result.otherSide = true
    else
      result.drop = ref.drops[meta.pattern]
    end
    local comp = ctx.comp
    if result.quest and comp and comp.GetQuestInfo then
      local info = S.SafeTable(read(comp.GetQuestInfo, comp, result.quest))
      if info then result.cardId = result.quest end
    end
  end
  return result
end

function Recipes.For(data, row)
  local item = row and row.item
  if not item or not item.id or not row.source or row.unverified or row.verdict == "owned" then return end
  local source = row.source
  local c = item.record
  local profession, spell
  if source.kind == "craft" then
    profession, spell = source.profession, source.spell
  elseif c and (source.kind == "bag" or source.kind == "dungeon" or source.kind == "drop") then
    profession, spell = c.craftId, c.craft
  end
  local line = skills[profession]
  if not line or not spell or not item.known or not item.link
    or tonumber(item.link:match("item:(%d+)")) ~= item.id then return end
  local ctx = data.crafting
  if not ctx then return end
  ctx.book = ctx.book or Trades.CharacterBook()
  if ctx.cache[spell] == nil then
    ctx.cache[spell] = find(data, row, profession, spell, line) or false
  end
  local result = ctx.cache[spell]
  if result and result.id == item.id and result.line == line then return result end
end
