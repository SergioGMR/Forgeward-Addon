-- Display-only comparisons. Nothing here participates in the route, the
-- export, chat sync or any action on a character's real equipment.
local _, ns = ...
local S, Advisor = ns.Sanitize, ns.Engine.GearAdvisor
local Review = { LEVEL_GAP=10, MAX_WISHES=100 }
ns.Engine.GearReview = Review

local function integer(v, low, high)
  v = S.SafeNum(v)
  if v and v >= low and v <= high and v == math.floor(v) then return v end
end

-- Preserve the identity of random suffix variants without saving hyperlinks,
-- coach prose, item names, stats, or a stale recommendation.
local function suffix(item)
  local link = item and item.link or ""
  local v = tonumber(link:match("item:%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%-?%d+)"))
  if v and v ~= 0 then return integer(v, -2147483647, 2147483647) end
end

local function key(id, variant)
  return id and (id .. "/" .. (variant or 0))
end

local function itemKey(item)
  if item then return key(item.id, suffix(item)) end
end

local function record(raw)
  if not S.SafeTable(raw) then return end
  local id = integer(raw.id, 1, 2147483647)
  local slot = integer(raw.slot, 1, 18)
  local variant = integer(raw.suffix, -2147483647, 2147483647)
  if not id or not slot or slot == 4 or (raw.suffix ~= nil and not variant) then return end
  return { id=id, slot=slot, suffix=variant ~= 0 and variant or nil,
    quest=integer(raw.quest, 1, 2147483647), craft=integer(raw.craft, 1, 11) }
end

local function readWishes(data)
  local db = S.SafeTable(_G.ForeverLevelAICharDB)
  local list = db and S.SafeTable(db.gearWishes)
  data.wishes, data.saved = {}, {}
  if not list then return end
  for i=1,Review.MAX_WISHES do
    local entry = record(list[i])
    if entry then
      local k = key(entry.id, entry.suffix)
      if not data.saved[k] then
        data.wishes[#data.wishes+1] = entry
        data.saved[k] = entry
      end
    end
  end
end

function Review.OptionKey(row)
  if row.wish then return key(row.wish.id, row.wish.suffix) end
  return itemKey(row.item)
end

function Review.Saved(data, row)
  return data.saved[Review.OptionKey(row)]
end

function Review.CanSave(row)
  local item = row and row.item
  if not item or not row.source or not item.id or not item.loc or not item.slot or not item.name then return false end
  if item.link and tonumber(item.link:match("item:(%d+)")) ~= item.id then return false end
  return row.slot == item.slot or ((item.slot == 11 or item.slot == 13) and row.slot == item.slot + 1)
end

function Review.Toggle(data, row)
  local db = S.SafeTable(_G.ForeverLevelAICharDB)
  if not db or not row then return false end
  local saved = Review.Saved(data, row)
  if saved then
    for i, wish in ipairs(data.wishes) do
      if wish == saved then table.remove(data.wishes, i); break end
    end
  else
    if not Review.CanSave(row) or #data.wishes >= Review.MAX_WISHES then return false end
    local wish = record({ id=row.item.id, slot=row.slot, suffix=suffix(row.item),
      quest=row.source.questId, craft=row.source.profession })
    if not wish then return false end
    table.insert(data.wishes, 1, wish)
  end
  db.gearWishes = data.wishes
  readWishes(data)
  return true
end

-- Resolve only the page the player is reading. Use an observed piece before
-- an item-ID lookup, and keep an acquired wish until the player removes it.
function Review.WishRow(data, wish)
  local k = key(wish.id, wish.suffix)
  for slot, worn in pairs(data.worn) do
    if itemKey(worn) == k then
      return { item=worn, slot=slot, source={kind="worn"}, verdict="owned", wish=wish }
    end
  end
  for _, option in ipairs(data.bySlot[wish.slot]) do
    if itemKey(option.item) == k then
      local row = {}
      for field, value in pairs(option) do row[field] = value end
      row.wish = wish
      return row
    end
  end
  local row = Advisor.SavedOption(data, wish)
  row.wish = wish
  return row
end

-- Positions change as the client cache fills. Keep an explicitly selected
-- item and its variant pinned, even when only its wish remains.
function Review.Locate(data, slot, selected)
  for index, option in ipairs(data.bySlot[slot]) do
    if itemKey(option.item) == selected then return index end
  end
  local wish = data.saved[selected]
  if wish and wish.slot == slot then
    local row = Review.WishRow(data, wish)
    if row.verdict ~= "owned" then return 1, row end
  end
end

local rank = { upgrade=1, trade=2, inspect=3, keep=4 }
local function better(a, b)
  if a.verdict ~= b.verdict then return rank[a.verdict] < rank[b.verdict] end
  if (a.delta or 0) ~= (b.delta or 0) then return (a.delta or 0) > (b.delta or 0) end
  if (a.item.known == true) ~= (b.item.known == true) then return a.item.known == true end
  if a.slot ~= b.slot then return a.slot < b.slot end
  if a.item.id ~= b.item.id then return (a.item.id or math.huge) < (b.item.id or math.huge) end
  if a.item.name ~= b.item.name then return (a.item.name or "") < (b.item.name or "") end
  return (a.item.link or "") < (b.item.link or "")
end

local function priority(a, b)
  if a.gap ~= b.gap then return (a.gap or 0) > (b.gap or 0) end
  return a.slot < b.slot
end

function Review.Prepare(data)
  data.bySlot, data.current, data.below, data.lowCount = {}, {}, {}, 0
  data.twoHanded = data.worn[16] and data.worn[16].loc == "INVTYPE_2HWEAPON" and not data.worn[17]
  for slot=1,19 do
    data.bySlot[slot] = {}
    local item = data.worn[slot]
    if item then
      -- This is a level warning, never an equipment score. Required player
      -- level, shirt, tabard, unreadable items and empty slots do not count.
      local gap
      if slot ~= 4 and slot ~= 19 and not data.unavailable[slot] and item.level and item.level > 0 then
        local difference = data.level - item.level
        if difference >= Review.LEVEL_GAP then
          gap = difference
          data.lowCount = data.lowCount + 1
          data.below[slot] = gap
        end
      end
      data.current[#data.current+1] = { slot=slot, item=item, gap=gap }
    end
  end
  table.sort(data.current, priority)
  data.comparisons, data.gains = {}, {}
  for _, row in ipairs(data.options) do
    data.comparisons[#data.comparisons+1] = row
    if row.verdict == "upgrade" then data.gains[#data.gains+1] = row end
    local function add(slot)
      local list = data.bySlot[slot]
      list[#list+1] = Advisor.ForSlot(data, row, slot)
    end
    add(row.slot)
    local base = row.item.slot
    if base == 11 or base == 13 then add(row.slot == base and base+1 or base) end
  end
  table.sort(data.gains, better)
  table.sort(data.comparisons, better)
  for _, list in ipairs(data.bySlot) do table.sort(list, better) end
  data.groups = { all=data.comparisons, low={}, trade={}, inspect={}, keep={} }
  for _, row in ipairs(data.current) do
    if row.gap then table.insert(data.groups.low, row) end
  end
  for _, row in ipairs(data.comparisons) do
    local group = data.groups[row.verdict]
    if group then table.insert(group, row) end
  end
  readWishes(data)
end

return Review
