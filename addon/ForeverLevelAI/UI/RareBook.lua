-- Prefer the bundled Polestar points. External additions stay in memory.
local _, ns = ...
local RareBook, Safe = {}, ns.Sanitize
ns.UI.RareBook = RareBook

local function label(value)
  local s = Safe.Public(value)
  if type(s) == "string" and #s <= 128 and s:find("%S") and not s:find("[|%c]") then return s end
end

local function positive(value, limit)
  local n = Safe.SafeNum(value)
  if n and n > 0 and n <= limit and n == math.floor(n) then return n end
end

local function point(value)
  local p = Safe.SafeTable(value)
  if not p then return end
  local map = positive(rawget(p, 1), 100000)
  local x, y = Safe.SafeNum(rawget(p, 2)), Safe.SafeNum(rawget(p, 3))
  if not map or not x or not y or x < 0 or y < 0 or x > 100 or y > 100 or x+y == 0 then return end
  local zone, known = ns.Names.MapName(map)
  if known and label(zone) then return { mapId = map, x = x, y = y, zone = zone } end
end

local function creature(id, record, reaction, localData)
  if not id or not record then return end
  if reaction and Safe.SafeNum(rawget(record, reaction)) == 1 then return end
  local points = Safe.SafeTable(rawget(record, "p"))
  local name = label(ns.Names.CachedNpc(id)) or label(rawget(record, "n"))
  if localData and not name then name = "NPC #" .. id end
  if not points or not name then return end
  local coords, seen, zones = {}, {}, {}
  for i = 1, 128 do
    local value = rawget(points, i)
    if not Safe.IsSecret(value) and value == nil then break end
    local pt = point(value)
    if pt then
      local key = string.format("%d:%.1f:%.1f", pt.mapId, pt.x, pt.y)
      if not seen[key] then coords[#coords+1], seen[key] = pt, true end
      if not seen[pt.mapId] then zones[#zones+1], seen[pt.mapId] = pt.zone, true end
    end
  end
  if #coords == 0 then return end
  local low = positive(rawget(record, "a"), 255)
  local high = positive(rawget(record, "b"), 255)
  return { localData=localData, npcId = id, name = name, coords = coords, level = low or high,
    key = ns.UI.Skin.SearchKey(name), searchZones = " " .. table.concat(zones, " "),
    maxLevel = high and low and high > low and high or nil, isElite = Safe.SafeBool(rawget(record, "e")) }
end

-- Cache the validated, display-only index for this session. Keep the source
-- order intact even when the player changes zones or sorts the view.
local source, faction, index
local function read()
  local data = Safe.SafeTable(_G.WowFRares)
  local records = data and Safe.SafeTable(rawget(data, "r"))
  if not ns.Names then return end
  local ok, team = Safe.SafeCall(_G.UnitFactionGroup, "player")
  local current = ok and Safe.SafeStr(team)
  if index and records == source and faction == current then return index end
  local reaction = current == "Alliance" and "ra" or current == "Horde" and "rh"
  local result, count = {}, 0
  for id, raw in pairs(ns.RareData or {}) do
    local rec = creature(id, raw, nil, true)
    if rec then result[id] = rec end
  end
  for key, raw in next, records or {} do
    count = count + 1
    if count > 1024 then break end
    local rec = creature(positive(key, 10000000), Safe.SafeTable(raw), reaction)
    if rec and not result[rec.npcId] then result[rec.npcId] = rec end
  end
  if not next(result) then return end
  source, faction, index = records, current, result
  return result
end

-- Only offer an explicit destination page. A quick search never starts
-- a guide, even if a single creature at a single point matches.
function RareBook.Search(query, results)
  query = ns.UI.Skin.SearchKey(query)
  local id = tonumber(query:match("^#(%d+)$"))
  if not id and (#query < 3 or query:sub(1,1) == "#") then return end
  local records = read()
  if not records then return end
  local matches = {}
  for _, rec in pairs(records) do
    if rec.npcId == id or (not id and (rec.key:find(query, 1, true) or ns.UI.Skin.SearchKey(rec.searchZones):find(query,1,true))) then matches[#matches+1] = rec end
  end
  table.sort(matches, function(a, b)
    if a.key ~= b.key then
      if a.key == query or b.key == query then return a.key == query end
      return a.key < b.key
    end
    return a.npcId < b.npcId
  end)
  for i = 1, math.min(5, #matches) do
    local rec = matches[i]
    results[#results+1] = { kind = "rareSpawns", id = rec.npcId, name = rec.name,
      subtitle = ((ns.L or {}).VIEW_RARE or "Rare creatures") .. " · " .. rec.coords[1].zone .. (rec.localData and " · Polestar" or " · Forever Guide") }
  end
end

local function resolveName(rec)
  if rec.localData and rec.name == "NPC #" .. rec.npcId then
    local name = label(ns.Names.LocalNpc(rec.npcId, true))
    if name then rec.name, rec.key = name, ns.UI.Skin.SearchKey(name) end
  end
end

local function title(rec, text)
  local name = rec.name
  if rec.level then
    local levels = rec.maxLevel and (rec.level .. "–" .. rec.maxLevel) or rec.level
    name = name .. " · " .. text("LEVEL", levels)
  end
  if rec.isElite then name = name .. " · " .. text("RARE_ELITE") end
  return name
end

local function add(shell, rows, rec, pt, text, multiple)
  local item = { title = title(rec, text), npcId = rec.npcId, level = rec.level,
    detail = text("POINTS", pt.zone, pt.x, pt.y),
    icon = "Interface\\Icons\\" .. (rec.isElite and "INV_Misc_MonsterHead_01" or "Ability_Hunter_SniperShot") }
  if multiple then
    item.action = text("RARE_POINTS", #rec.coords)
    item.click = function() shell:SelectSection("collectibles", { cardKind = "rareSpawns", cardId = rec.npcId }) end
  elseif ns.UI.Arrow and ns.UI.Arrow.GuideRow then
    item.guideKey = "rare:" .. rec.npcId
    ns.UI.Arrow:GuideRow(shell, item, pt, rec.name, text("RARE_POSSIBLE"))
  end
  rows[#rows+1] = item
  return item
end

function RareBook.Fill(shell, rows, vm, selected, snap, text)
  local records = read()
  if not records then return false end
  local map = ns.Guide:CurrentZone() or Safe.SafeNum(snap.mapId)
  local x, y = Safe.SafeNum(snap.x, 0), Safe.SafeNum(snap.y, 0)
  local position = map == Safe.SafeNum(snap.mapId) and x+y > 0
  local function order(pt)
    if pt.mapId ~= map then return math.huge end
    if not position then return 0 end
    return (x - pt.x)^2 + (y - pt.y)^2
  end
  if selected then
    local rec = records[selected]
    if not rec then return false end
    resolveName(rec)
    vm.summary = title(rec, text) .. "\n" .. (rec.localData and "Polestar · " .. text("RARE_POSSIBLE") or text("RARE_SOURCE"))
    local points = {}
    for i, pt in ipairs(rec.coords) do points[i] = pt end
    table.sort(points, function(a, b)
      if order(a) ~= order(b) then return order(a) < order(b) end
      if a.mapId ~= b.mapId then return a.mapId < b.mapId end
      if a.x ~= b.x then return a.x < b.x end
      return a.y < b.y
    end)
    for i, pt in ipairs(points) do
      local item = add(shell, rows, rec, pt, text, false)
      item.title = text("RARE_POSITION", i, pt.x, pt.y)
      item.detail = pt.zone
      if pt.mapId == map then item.value = text("RARE_HERE") end
    end
    return true
  end
  for _, rec in pairs(records) do
    if rec.localData then vm.localRares = true else vm.externalRares = true end
    local best = rec.coords[1]
    for i = 2, #rec.coords do
      if order(rec.coords[i]) < order(best) then best = rec.coords[i] end
    end
    if best.mapId == map then resolveName(rec) end
    local item = add(shell, rows, rec, best, text, #rec.coords > 1)
    item.detail = item.detail .. (rec.localData and " · Polestar" or " · Forever Guide")
    item.searchZones = rec.searchZones
    item.here = best.mapId == map
    if item.here then item.value = text("RARE_HERE") end
  end
  return true
end
