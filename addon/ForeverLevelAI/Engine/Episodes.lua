-- ForeverLevelAI Engine/Episodes.lua
-- Turns the character's state (a Collect:Snapshot) and the compendium into the episode list that
-- Solver:PlanRoute plans over: the quests in the log plus the best available quests nearby, cut to a few dozen so
-- the beam search stays cheap (it costs about horizon * beam * N copies: all ~2000 loaded quests would be ~2e8).
-- Clean-room GPL-3.0-or-later implementation (Strict WoW Lua 5.1).

local ADDON_NAME, ns = ...
ns = ns or {}
ns.Engine = ns.Engine or {}

local Sanitize = ns.Sanitize
local Graph = ns.Engine.Graph
local Geo = ns.Geo
local RealFirst = ns.RealFirst

local Episodes = {}
ns.Engine.Episodes = Episodes

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local math_floor = math.floor
local math_sqrt = math.sqrt
local math_max = math.max
local math_min = math.min
local table_sort = table.sort

Episodes.DEFAULT_MAX_CANDIDATES = 60
-- A quest whose level is more than this far below the player is grey: not worth a step.
Episodes.DEFAULT_LEVEL_MARGIN = 6
-- A quest this many levels above the player or less is a candidate. A quest of the log above the band stays in the
-- plan marked `tooHigh`: the solver weights it down and plans it after every other step.
Episodes.DEFAULT_LEVEL_ABOVE = 3

-- Dungeon and raid quests never go into the solo route (a group, an instance and a lockout are needed). Real quest
-- records carry isDungeon/isGroup only when the source gives the quest a dungeon, raid or group type (many have no
-- type) and the Dungeons table is synthetic with no zone, so the zone id of the quest tells as well: these are the
-- numeric zone (AreaTable) ids of the instances, 718 Wailing Caverns, 719 Blackfathom Deeps, 1717 Razorfen Kraul,
-- 133 Gnomeregan and so on. Plain numbers, no game text. They are quest-category ids, not map ids: a few open-world
-- quests filed under an instance category are dropped with them (accepted, e.g. 2926 under 133). Every id is used by a
-- real quest of the data (a test guards that; 1337 and 1477 are used by none and are left out). The record's own flags
-- (isDungeon, isGroup, suggestedGroup above 1) and the compendium's Dungeons (questIds, zoneId) count as well.
Episodes.DUNGEON_ZONE_IDS = {
  [2437] = true, -- Ragefire Chasm
  [718] = true, -- Wailing Caverns
  [1581] = true, -- The Deadmines
  [209] = true, -- Shadowfang Keep
  [717] = true, -- The Stockade
  [719] = true, -- Blackfathom Deeps
  [133] = true, -- Gnomeregan
  [721] = true, -- Gnomeregan (interior)
  [1717] = true, -- Razorfen Kraul
  [722] = true, -- Razorfen Downs
  [796] = true, -- Scarlet Monastery
  [1517] = true, -- Uldaman
  [978] = true, -- Zul'Farrak
  [1176] = true, -- Zul'Farrak
  [2100] = true, -- Maraudon
  [1417] = true, -- Sunken Temple
  [1584] = true, -- Blackrock Depths
  [1583] = true, -- Blackrock Spire
  [2557] = true, -- Dire Maul
  [2017] = true, -- Stratholme
  [2057] = true, -- Scholomance
  [2717] = true, -- Molten Core
  [2677] = true, -- Blackwing Lair
  [2159] = true, -- Onyxia's Lair
  [3428] = true, -- Temple of Ahn'Qiraj
  [3429] = true, -- Ruins of Ahn'Qiraj
  [3456] = true, -- Naxxramas
  [1977] = true, -- Zul'Gurub
  -- Forever's own instance areas: 16732 confirmed in game, 16611 and 16919 deduced from the dungeon type of most of
  -- their quests. Their quests with no type in the data would otherwise slip into the route.
  [16732] = true,
  [16611] = true,
  [16919] = true,
  [16544] = true, -- City of Dalaran
  [16550] = true, -- The Drowned City
  [16842] = true, -- Krol'dok Stronghold
  [16620] = true, -- Alcaz Prison
  [16554] = true, -- Blackmaw Hold
  [16985] = true, -- Shaper's Terrace
}

-- Battleground quests are no solo route either (stats.excludedPvp): Alterac Valley, Warsong Gulch, Arathi Basin.
Episodes.PVP_ZONE_IDS = {
  [2597] = true, -- Alterac Valley
  [3277] = true, -- Warsong Gulch
  [3358] = true, -- Arathi Basin
}

-- Quests that are never a routed step, whoever has them in the log: 81730-81747 are the 18 "Duskwood Mission I-XVIII"
-- quests, Emerald Dream incursion missions. They are a repeatable pool (not a quest line) started and ended by one NPC in
-- Twilight Grove, and their targets live in a phased area entered through a portal: the open-world coordinates of the
-- data are not reachable, so a step (and an arrow) to them leads nowhere. Reported in stats.excludedPhased.
Episodes.EXCLUDED_QUEST_IDS = {}
for id = 81730, 81747 do
  Episodes.EXCLUDED_QUEST_IDS[id] = true
end

-- The most quests the "not available" list keeps (it is a hand-fed list; a corrupt save cannot grow it without bound).
Episodes.MAX_BLOCKED = 1000

-- The "not available" list of a character, validated: a fresh table { [questId] = true } holding only the positive whole
-- ids set to true (keys may be numeric strings, as a hand-edited file has them), at most MAX_BLOCKED of them (the lowest
-- ids), plus how many entries were dropped. Anything that is not a table gives an empty list.
function Episodes.SanitizeBlocked(raw)
  local clean, dropped = {}, 0
  if type(raw) ~= "table" then
    return clean, dropped
  end
  local ids = {}
  for key, value in pairs(raw) do
    local id = Sanitize.SafeNum(key)
    if id == nil and type(key) == "string" then
      id = tonumber(key)
    end
    if value == true and id and id >= 1 and id == math_floor(id) and id <= 2147483647 and clean[id] == nil then
      clean[id] = true
      ids[#ids + 1] = id
    else
      dropped = dropped + 1
    end
  end
  if #ids > Episodes.MAX_BLOCKED then
    table_sort(ids)
    for i = Episodes.MAX_BLOCKED + 1, #ids do
      clean[ids[i]] = nil
      dropped = dropped + 1
    end
  end
  return clean, dropped
end

-- How long a quest takes, from its objectives (the solver adds the travel). Kill objectives go to `expectedKills`, which
-- the solver prices at the learner's kill seconds (KILL_SECONDS_PRIOR until it has learned any); the rest goes to
-- `overheadSeconds`. Counts are capped so one odd record is not an hour. No objectives known: UNKNOWN_QUEST_SECONDS;
-- objectives known but trivial: MIN_QUEST_SECONDS; a finished quest of the log is only its turn-in.
Episodes.KILL_SECONDS_PRIOR = 18
Episodes.COLLECT_ITEM_SECONDS = 30
Episodes.OTHER_OBJECTIVE_SECONDS = 60
Episodes.KILL_COUNT_CAP = 40
Episodes.COLLECT_COUNT_CAP = 20
Episodes.QUEST_BASE_SECONDS = 15
Episodes.MIN_QUEST_SECONDS = 90
Episodes.UNKNOWN_QUEST_SECONDS = 180
Episodes.TURN_IN_SECONDS = 30

-- Closeness factor of a quest point to the player: 1 next to the player, falling off with the map-percent distance;
-- another map and a quest with no point are discounted flat.
local FACTOR_OTHER_MAP = 0.3
local FACTOR_NO_POINT = 0.5
local DISTANCE_SCALE = 30
-- 1 gold (10,000 copper) is worth about 450 xp to the solver; the same ratio ranks the copper reward.
local XP_PER_COPPER = 450 / 10000

-- Reward value beyond the quest's own xp (what makes a preset reorder the route: without these every episode would be
-- xp alone and the weights would scale every step alike).
-- unlockValue: the xp of the quests this one opens (its direct successors, the quests whose prereqAll or prereqAny holds it)
-- plus UNLOCK_DEPTH_DISCOUNT times the xp of theirs, two levels at most. Only a successor the player could take counts: not
-- completed, not in the log, no solo blocker (dungeon, PvP), and no more than levelAbove + UNLOCK_LEVEL_SLACK levels above
-- the player. A quest counts once, at its shallowest level, and never for itself.
Episodes.UNLOCK_DEPTH_DISCOUNT = 0.5
Episodes.UNLOCK_LEVEL_SLACK = 5
-- unlockValue = min(unlockRaw, UNLOCK_CAP_RATIO * the quest's own xp): what a quest opens never weighs more than the quest
-- itself, so the route does not chase long chains at the cost of real xp per hour. unlockRaw keeps the uncapped value (the
-- "Why this step?" panel shows it).
Episodes.UNLOCK_CAP_RATIO = 1.0
-- repValue: equivalent xp of one reputation point (a quest of 250 reputation is worth 50 eq-xp; a loss is no reward).
Episodes.REP_XP_PER_POINT = 0.2
-- How many times the reverse-prerequisite index was built (a cache hit does not count): a debug counter, read by tests.
Episodes.indexBuilds = 0

local function numOr(v, default)
  return Sanitize.SafeNum(v, default)
end

-- { [id] = true } of the ids of a list of numbers (entries that are not positive numbers are skipped).
local function idSet(list)
  local set = {}
  if type(list) == "table" then
    for _, v in ipairs(list) do
      local n = Sanitize.SafeNum(v)
      if n and n > 0 then
        set[n] = true
      end
    end
  end
  return set
end

local function logSetOf(questLog)
  local set = {}
  if type(questLog) == "table" then
    for _, entry in ipairs(questLog) do
      local id = type(entry) == "table" and Sanitize.SafeNum(entry.questId) or nil
      if id and id > 0 then
        set[id] = true
      end
    end
  end
  return set
end

-- Keeps the nearest point (map percent distance from the player) of `list` against the best so far. A point on the
-- player's map always beats one on another map; the first of equals wins. Returns best, bestDistance.
local function nearest(best, bestDist, list, player)
  if type(list) ~= "table" then
    return best, bestDist
  end
  for _, pt in ipairs(list) do
    if type(pt) == "table" and Sanitize.SafeNum(pt.mapId) and Sanitize.SafeNum(pt.x) and Sanitize.SafeNum(pt.y) then
      local d
      if player.mapId ~= nil and pt.mapId == player.mapId then
        local dx, dy = pt.x - player.x, pt.y - player.y
        d = math_sqrt(dx * dx + dy * dy)
      else
        d = 1000
      end
      if best == nil or d < bestDist then
        best, bestDist = pt, d
      end
    end
  end
  return best, bestDist
end

-- The nearest point among the objectives of the quest that are still open. The log's objectives say which are
-- finished, but they are matched to the record's by position, and the two lists need not describe the same
-- objectives (the client may list fewer or more): the position match is used only when both have the same count,
-- otherwise every objective of the record counts as open (a finished quest never gets here: it goes to the ender).
local function nearestObjectivePoint(rec, logEntry, player)
  local best, bestDist = nil, nil
  if type(rec.objectives) ~= "table" then
    return nil
  end
  local logObjectives = logEntry and type(logEntry.objectives) == "table" and logEntry.objectives or nil
  if logObjectives and #logObjectives ~= #rec.objectives then
    logObjectives = nil
  end
  for i, objective in ipairs(rec.objectives) do
    local done = logObjectives and type(logObjectives[i]) == "table" and logObjectives[i].finished == true
    if type(objective) == "table" and not done then
      best, bestDist = nearest(best, bestDist, objective.coords, player)
    end
  end
  return best
end

-- The quest is finished when the client says so, or when every objective of the log is finished and the log lists as
-- many objectives as the record (the same count guard as nearestObjectivePoint: a shorter log proves nothing).
local function logQuestIsFinished(logEntry, rec)
  if logEntry.isComplete == true then
    return true
  end
  local objectives = logEntry.objectives
  if type(objectives) ~= "table" or #objectives == 0 then
    return false
  end
  if type(rec.objectives) == "table" and #rec.objectives ~= #objectives then
    return false
  end
  for _, o in ipairs(objectives) do
    if type(o) ~= "table" or o.finished ~= true then
      return false
    end
  end
  return true
end

-- Client hints are useful for objectives with no sourced coordinates, notably
-- collection quests. Never query for unaccepted quests or placeholder ids.
-- Some clients return a starter/turn-in as the next waypoint even while the
-- objectives are open. Ignore those hints (allowing for coordinate rounding).
local function clientObjective(id, rec)
  local getter = C_QuestLog and C_QuestLog.GetNextWaypoint
  if type(getter) ~= "function" or rec.synthetic or rec.template then return nil end
  local ok, map, x, y = pcall(getter, id)
  if not ok then return nil end
  map, x, y = Sanitize.SafeNum(map), Sanitize.SafeNum(x), Sanitize.SafeNum(y)
  if not map or map < 1 or map ~= math.floor(map) or map > 2147483647 or not x or not y
    or x < 0 or x > 1 or y < 0 or y > 1 or (x == 0 and y == 0) then return nil end
  x, y = x * 100, y * 100
  for _, field in ipairs({ "starterCoords", "enderCoords" }) do
    for _, pt in ipairs(type(rec[field]) == "table" and rec[field] or {}) do
      if type(pt) == "table" and pt.mapId == map and type(pt.x) == "number" and type(pt.y) == "number"
        and math.abs(pt.x - x) <= 0.15 and math.abs(pt.y - y) <= 0.15 then return nil end
    end
  end
  return { mapId = map, x = x, y = y }
end

-- Where the next step of the quest happens, as a stored point { mapId, x, y, ... } or nil, and where that point came
-- from ("objective", "client", "ender" or "starter"), and a third value, true when the objectives have NO place: the quest is in
-- the log, not finished, the record lists objectives, and none of the open ones has coordinates. Then there is no point
-- at all (never the ender or the giver: the turn-in is not where a half-done quest goes) and the caller falls back to
-- the centre of the quest's zone, which only the plan's walk cost sees; the HUD and the arrow say the place is unknown.
-- A quest with no objectives at all (a delivery, a "talk to") goes to its ender for real: nothing is unknown there.
--   in the log, finished          -> the ender; else the starter
--   in the log, objectives open   -> the nearest open objective, then a client hint; else no point (third value true)
--   in the log, no objectives     -> the ender, else the starter
--   not in the log                -> the nearest starter only (a target cannot offer the quest)
local function targetPoint(rec, logEntry, player)
  if logEntry then
    if logQuestIsFinished(logEntry, rec) then
      local pt = nearest(nil, nil, rec.enderCoords, player)
      if pt then
        return pt, "ender"
      end
      pt = nearest(nil, nil, rec.starterCoords, player)
      return pt, pt and "starter" or nil
    end
    local pt = nearestObjectivePoint(rec, logEntry, player)
    if pt then
      return pt, "objective"
    end
    if type(rec.objectives) == "table" and #rec.objectives > 0 then
      pt = clientObjective(logEntry.questId, rec)
      if pt then return pt, "client" end
      return nil, nil, true
    end
    pt = nearest(nil, nil, rec.enderCoords, player)
    if pt then
      return pt, "ender"
    end
    pt = nearest(nil, nil, rec.starterCoords, player)
    return pt, pt and "starter" or nil
  end
  local pt = nearest(nil, nil, rec.starterCoords, player)
  return pt, pt and "starter" or nil
end

-- Rank of an available quest: its xp (and copper, at the solver's exchange rate) times how close it is. Never 0, so
-- a quest without xp still orders by distance.
-- `pt` is the quest's target point (targetPoint), already worked out by the caller.
local function scoreOf(rec, player, pt, hint)
  local copper = type(rec.rewards) == "table" and numOr(rec.rewards.copper, 0) or 0
  local value = 1 + ((hint and hint.xp) or numOr(rec.xp, 0)) + copper * XP_PER_COPPER
  if hint and hint.levels then value = value + hint.levels * 20 end
  local factor = FACTOR_NO_POINT
  if pt then
    if player.mapId ~= nil and pt.mapId == player.mapId then
      local dx, dy = pt.x - player.x, pt.y - player.y
      factor = 1 / (1 + math_sqrt(dx * dx + dy * dy) / DISTANCE_SCALE)
    else
      factor = FACTOR_OTHER_MAP
    end
  end
  local solver = ns.Engine.Solver
  if solver and solver.LevelFit then factor = factor * solver.LevelFit(rec.level, player.level) end
  return value * factor
end

-- What the compendium's Dungeons say: { quests = { [questId] = true }, zones = { [zoneId] = true } } (empty when it has
-- no ListDungeons, e.g. a hand-built compendium).
local function dungeonLookup(compendium)
  local lookup = { quests = {}, zones = {} }
  if type(compendium) ~= "table" or type(compendium.ListDungeons) ~= "function" then
    return lookup
  end
  local ok, list = pcall(compendium.ListDungeons, compendium)
  if not ok or type(list) ~= "table" then
    return lookup
  end
  for _, dungeon in ipairs(list) do
    if type(dungeon) == "table" then
      if type(dungeon.questIds) == "table" then
        for _, qid in ipairs(dungeon.questIds) do
          local n = Sanitize.SafeNum(qid)
          if n then
            lookup.quests[n] = true
          end
        end
      end
      local zone = Sanitize.SafeNum(dungeon.zoneId)
      if zone then
        lookup.zones[zone] = true
      end
    end
  end
  return lookup
end

-- The planner and all quest lists use the same classification. An instance
-- is more specific than an open-world group suggestion. Keep raid tags
-- separate when the game supplies them.
function Episodes.QuestActivity(id, rec, compendium, entry, dungeons)
  local info
  if type(compendium) == "table" and type(compendium.GetQuestInfo) == "function" then
    local ok, res = pcall(compendium.GetQuestInfo, compendium, id)
    if ok and type(res) == "table" then info = res end
  end
  local zone = Sanitize.SafeNum(rec and rec.zoneId) or Sanitize.SafeNum(info and info.zoneId)
  local live = entry and entry.activity
  if live == "raid" then return live end
  -- Some dungeon categories also contain an outdoor delivery started by
  -- a dropped item (Krol'dok Moulding, for example). Once carried, the
  -- delivery itself needs no new run. Explicit group/instance tags still win.
  local starter = rec and rec.starters and rec.starters[1]
  local ender = rec and rec.enderCoords and rec.enderCoords[1]
  local delivery = starter and starter.kind=="item" and not (rec.objectives and rec.objectives[1])
    and ender and Sanitize.SafeNum(ender.mapId,0)>0
  if live == "dungeon" or (entry and entry.isDungeon) or (rec and rec.isDungeon) or (info and info.isDungeon)
    or (Episodes.DUNGEON_ZONE_IDS[zone] and not delivery) or (dungeons and (dungeons.quests[id] or dungeons.zones[zone])) then
    return "dungeon"
  end
  if live == "group" or (entry and entry.isGroup) or (info and info.isGroup)
    or (rec and (rec.isGroup or rec.suggestedGroup == true or Sanitize.SafeNum(rec.suggestedGroup, 0) > 1)) then
    return "group"
  end
  if Episodes.PVP_ZONE_IDS[zone] then return "pvp" end
end

local function soloBlocker(id, rec, compendium, dungeons, blocked, entry)
  if Episodes.EXCLUDED_QUEST_IDS[id] == true then return "phased" end
  if blocked and blocked[id] == true then return "blocked" end
  local kind = Episodes.QuestActivity(id, rec, compendium, entry, dungeons)
  if kind == "pvp" then return "pvp" end
  if kind then return "dungeon", kind end
end

-- The Zones record of a zone id: opts.zones (a map id -> record), else the compendium's GetZone, else the loaded
-- Zones table. nil when none holds it.
local function zoneRecord(compendium, opts, zoneId)
  if zoneId == nil then
    return nil
  end
  if type(opts.zones) == "table" then
    local rec = opts.zones[zoneId]
    return type(rec) == "table" and rec or nil
  end
  if type(compendium) == "table" and type(compendium.GetZone) == "function" then
    local ok, rec = pcall(compendium.GetZone, compendium, zoneId)
    if ok and type(rec) == "table" then
      return rec
    end
  end
  local data = _G.ForeverLevelAI_CompendiumData
  local zones = type(data) == "table" and data.Zones or nil
  local rec = type(zones) == "table" and zones[zoneId] or nil
  return type(rec) == "table" and rec or nil
end

-- The zone-level map of a map id: a Micro or Dungeon map (a cave, a mine, a building) is climbed to its parent
-- (C_Map.GetMapInfo().parentMapID) until a map of another type is reached, so standing inside a cave of a zone still counts as
-- being in that zone. A map the client cannot describe (no API, an error, a secret, no type, no parent) is its own zone.
-- Answers are cached on `cache` for one Build.
local MAP_CLIMB_LIMIT = 6

local function zoneLevelMap(mapId, cache)
  if type(mapId) ~= "number" or mapId < 1 then
    return nil
  end
  local hit = cache[mapId]
  if hit ~= nil then
    return hit
  end
  local api = _G.C_Map
  local enum = _G.Enum
  local types = type(enum) == "table" and type(enum.UIMapType) == "table" and enum.UIMapType or nil
  local current = mapId
  if types and type(api) == "table" and type(api.GetMapInfo) == "function"
    and type(types.Micro) == "number" and type(types.Dungeon) == "number" then
    for _ = 1, MAP_CLIMB_LIMIT do
      local ok, raw = pcall(api.GetMapInfo, current)
      local info = ok and Sanitize.SafeTable(raw) or nil
      if not info then
        break
      end
      local tok, rawType, rawParent = pcall(function()
        return info.mapType, info.parentMapID
      end)
      local mapType = tok and Sanitize.SafeNum(rawType) or nil
      local parent = tok and Sanitize.SafeNum(rawParent) or nil
      if (mapType ~= types.Micro and mapType ~= types.Dungeon) or not parent or parent < 1 then
        break
      end
      current = parent
    end
  end
  cache[mapId] = current
  return current
end

function Episodes.ZoneMap(mapId)
  return zoneLevelMap(Sanitize.SafeNum(mapId), {})
end

-- The map a quest's next step leads to, for the zone test: the stored point's map, else (a quest with no point) the map of
-- its zone's record. nil when the quest has neither.
local function questMapId(rec, pt, ctx)
  local ptMap = type(pt) == "table" and Sanitize.SafeNum(pt.mapId) or nil
  if ptMap then
    return ptMap
  end
  local zone = zoneRecord(ctx.compendium, ctx.opts, Sanitize.SafeNum(rec.zoneId))
  return zone and Sanitize.SafeNum(zone.mapId) or nil
end

-- D4: an available quest outside the current zone is priority too when a flight node the player KNOWS lies within this many
-- yards of its point (the flight takes him there, so the zone he stands in no longer says where to go first). No limit in
-- minutes. The yards are the world ones (Geo.DistanceYards, the transform Travel:PointCost uses): any two maps of one continent
-- compare; where no world frame is known only two points of the same map do, with the default zone size.
Episodes.FLIGHT_NODE_YARDS = 300

-- The positions of the nodes the player knows, { { id, point }, ... } (Travel:GetFlightContext: the known TaxiNodes ids of the
-- data, a node of the other faction and a synthetic id left out, as the router does), worked out once per Build. Empty without
-- known nodes, without the Travel module (a bare Engine) or without flight data.
local function knownFlightPoints(snapshot, opts)
  local points = {}
  local known = snapshot.knownFlightNodes
  local travel = ns.Travel
  if type(known) ~= "table" or #known == 0 or type(travel) ~= "table" or type(travel.GetFlightContext) ~= "function" then
    return points
  end
  local ok, fctx = pcall(travel.GetFlightContext, travel,
    { knownFlightNodes = known, faction = snapshot.faction, flightData = opts.flightData })
  if not ok or type(fctx) ~= "table" or type(fctx.nodes) ~= "table" then
    return points
  end
  for id, node in pairs(fctx.nodes) do
    if type(node) == "table" and type(node.point) == "table" then
      points[#points + 1] = { id = id, point = node.point }
    end
  end
  table_sort(points, function(a, b) return a.id < b.id end)
  return points
end

-- Whether a known flight node lies within FLIGHT_NODE_YARDS of `pt` (a real point of the quest: none for a quest without
-- one, whose zone centre is no place). Answered once per place (a Build asks twice: the candidate ranking and the episode).
local function nearKnownFlightNode(pt, ctx)
  local nodes = ctx.flightPoints
  if type(pt) ~= "table" or nodes == nil or #nodes == 0 or Geo == nil or type(Geo.DistanceYards) ~= "function" then
    return false
  end
  local key = tostring(pt.mapId) .. ":" .. tostring(pt.x) .. ":" .. tostring(pt.y) .. ":" .. tostring(pt.worldMap) .. ":"
    .. tostring(pt.wx) .. ":" .. tostring(pt.wy)
  local cached = ctx.flightNear[key]
  if cached ~= nil then
    return cached
  end
  local near = false
  for _, n in ipairs(nodes) do
    local ok, yards = pcall(Geo.DistanceYards, pt, n.point)
    if ok and type(yards) == "number" and yards <= Episodes.FLIGHT_NODE_YARDS then
      near = true
      break
    end
  end
  ctx.flightNear[key] = near
  return near
end

-- Whether an episode goes in the first tier of the route (ep.priority): the Solver plans every priority episode before the
-- rest. THE one predicate of the priority, so the next rules extend it here: a quest of the log, from any zone, unless it is
-- tooHigh (far above the player, planned last); an available quest whose giver is in the zone the player stands in, unless
-- that zone is mostly grey; an available quest with a known flight node next to its point `pt` (D4). The flight rule applies
-- to every available quest the zone rule does not take, a quest of a mostly grey zone included: the flight is the reason to
-- be there, whatever the levels of the zone. A quest of the log is never touched by it.
local function isPriority(inLog, tooHigh, mapId, ctx, pt)
  if inLog then
    return not tooHigh
  end
  -- a zone made mostly of grey quests (ctx.zoneIsGrey, see zoneIsMostlyGrey) is no longer first
  if ctx.zoneMapId ~= nil and not ctx.zoneIsGrey and mapId ~= nil and zoneLevelMap(mapId, ctx.mapCache) == ctx.zoneMapId then
    return true
  end
  return nearKnownFlightNode(pt, ctx)
end

-- A zone loses its priority when MORE than this share of its available quests is grey (trivial for the player): strictly more
-- than half, so an even split keeps it.
Episodes.ZONE_GREY_SHARE = 0.5

-- Whether an available quest is grey for the player: the rule of the quest level colour (UI/Skin.lua, G1: the client's
-- GetQuestDifficultyColor, else the game's table with GetQuestGreenRange), asked at the player's level of the snapshot.
-- The skin is loaded after the Engine, so it is looked up at call time; without it (a bare Engine) no quest is grey. A quest
-- without a level is never grey.
local function isTrivialQuest(rec, level)
  local skin = type(ns.UI) == "table" and ns.UI.Skin or nil
  if type(skin) ~= "table" or type(skin.QuestIsTrivial) ~= "function" then
    return false
  end
  local qlevel = Sanitize.SafeNum(rec.level) or Sanitize.SafeNum(rec.minLevel)
  if not qlevel then
    return false
  end
  local ok, trivial = pcall(skin.QuestIsTrivial, qlevel, level)
  return ok and trivial == true
end

-- Whether the player's zone is mostly grey: of `entries` (the pool's available quests, each { mapId, grey }), those whose giver is
-- in the zone-level map of the player's zone are counted, plus `lowInZone` quests of the zone that the level margin already
-- dropped (see lowQuestCountsInZone), `lowGreyInZone` of which are grey by the same colour rule (isTrivialQuest: the margin is
-- not the game's grey range, which can be wider); the zone is grey when strictly more than ZONE_GREY_SHARE of the total are grey. Counted from the quest levels (never the Zones records, which are synthetic) before any grey quest is left out.
local function zoneIsMostlyGrey(entries, lowInZone, lowGreyInZone, ctx)
  if ctx.zoneMapId == nil then
    return false
  end
  local total, greyCount = lowInZone, lowGreyInZone
  for _, e in ipairs(entries) do
    if e.mapId ~= nil and zoneLevelMap(e.mapId, ctx.mapCache) == ctx.zoneMapId then
      total = total + 1
      if e.grey then
        greyCount = greyCount + 1
      end
    end
  end
  return total > 0 and greyCount > total * Episodes.ZONE_GREY_SHARE
end

-- The ids of the items in the character's bags, { [itemId] = true } (snapshot.bags: entries { itemId, count, ... }).
local function bagItemSet(bags)
  local set = {}
  if type(bags) == "table" then
    for _, entry in ipairs(bags) do
      local id = type(entry) == "table" and Sanitize.SafeNum(entry.itemId) or nil
      if id and id > 0 then
        set[id] = true
      end
    end
  end
  return set
end

-- The character can use a carried starting item wherever they are.
local function carriedStarter(rec, ctx)
  if type(rec.starters) == "table" then
    for _, giver in ipairs(rec.starters) do
      local itemId = type(giver) == "table" and giver.kind == "item" and Sanitize.SafeNum(giver.id) or nil
      if itemId and ctx.bagItems[itemId] then
        return itemId
      end
    end
  end
  return nil
end

-- An objective, turn-in or zone centre cannot locate a quest giver.
local function giverCanBeFound(rec, player, ctx)
  return targetPoint(rec, nil, player) ~= nil or carriedStarter(rec, ctx) ~= nil
end

-- The open objectives of a quest as { kind, count } with kind "kill", "collect" or "other", and whether any objective is
-- known. The compendium's objectives are preferred (done ones, by the log, are left out under the same count guard as
-- nearestObjectivePoint); a quest the compendium lacks falls back to the log's own (monster / item / the rest, count =
-- required - fulfilled).
local function openObjectives(rec, logEntry)
  local list = {}
  local logObjectives = logEntry and type(logEntry.objectives) == "table" and logEntry.objectives or nil
  if rec and type(rec.objectives) == "table" and #rec.objectives > 0 then
    if logObjectives and #logObjectives ~= #rec.objectives then
      logObjectives = nil
    end
    for i, objective in ipairs(rec.objectives) do
      local done = logObjectives and type(logObjectives[i]) == "table" and logObjectives[i].finished == true
      if type(objective) == "table" and not done then
        local kind = objective.type == "kill" and "kill" or (objective.type == "collect" and "collect" or "other")
        list[#list + 1] = { kind = kind, count = math_floor(math_max(1, numOr(objective.count, 1))) }
      end
    end
    return list, true
  end
  if logObjectives and #logObjectives > 0 then
    for _, objective in ipairs(logObjectives) do
      if type(objective) == "table" and objective.finished ~= true then
        local t = type(objective.type) == "string" and objective.type or ""
        local kind = (t == "monster" or t == "kill") and "kill" or ((t == "item" or t == "collect") and "collect" or "other")
        local left = numOr(objective.required, 1) - numOr(objective.fulfilled, 0)
        list[#list + 1] = { kind = kind, count = math_floor(math_max(1, left)) }
      end
    end
    return list, true
  end
  return list, false
end

-- Sets expectedKills and overheadSeconds of the episode (see the constants at the top). `finished` is a quest of the log
-- that only waits to be turned in.
local function setDuration(ep, rec, logEntry, finished)
  local base = Episodes.QUEST_BASE_SECONDS
  if finished then
    ep.overheadSeconds = Episodes.TURN_IN_SECONDS
    return
  end
  local objectives, known = openObjectives(rec, logEntry)
  if not known then
    ep.overheadSeconds = Episodes.UNKNOWN_QUEST_SECONDS
    return
  end
  local kills, extra = 0, 0
  for _, o in ipairs(objectives) do
    if o.kind == "kill" then
      kills = kills + math_min(o.count, Episodes.KILL_COUNT_CAP)
    elseif o.kind == "collect" then
      extra = extra + math_min(o.count, Episodes.COLLECT_COUNT_CAP) * Episodes.COLLECT_ITEM_SECONDS
    else
      extra = extra + Episodes.OTHER_OBJECTIVE_SECONDS
    end
  end
  local Learner = ns.Engine.Learner
  local killSecs = Learner and numOr(Learner.DEFAULT_KILL_SECONDS, Episodes.KILL_SECONDS_PRIOR) or Episodes.KILL_SECONDS_PRIOR
  local work = base + extra + kills * killSecs
  local overhead = base + extra
  if work < Episodes.MIN_QUEST_SECONDS then
    overhead = overhead + (Episodes.MIN_QUEST_SECONDS - work)
  end
  if kills > 0 then
    ep.expectedKills = kills
  end
  ep.overheadSeconds = overhead
end

-- Items and reputation of the quest's rewards. An item cannot be priced here (GearValue needs the character's spec profile
-- and the item it replaces, which the episode list does not have): gearEqXp stays 0 and the episode is flagged gearUnknown.
-- Reputation is priced at REP_XP_PER_POINT per positive point (repValue); a reputation reward with no readable amount is
-- flagged repUnknown. A quest with neither reward gets no flag: nothing is missing.
local function setRewardValues(ep, rewards)
  if type(rewards) ~= "table" then
    return
  end
  if type(rewards.items) == "table" and #rewards.items > 0 then
    ep.gearUnknown = true
  end
  if type(rewards.reputation) == "table" and #rewards.reputation > 0 then
    local points, readable = 0, false
    for _, entry in ipairs(rewards.reputation) do
      local amount = type(entry) == "table" and Sanitize.SafeNum(entry.amount) or nil
      if amount then
        readable = true
        if amount > 0 then
          points = points + amount
        end
      end
    end
    if points > 0 then
      ep.repValue = points * Episodes.REP_XP_PER_POINT
    elseif not readable then
      ep.repUnknown = true
    end
  end
end

-- Prefer a valid difficulty from the game to the generic journal level.
-- In partial exports the client can report every difficulty as one, even
-- for quests whose catalogued level is well above that placeholder.
function Episodes.QuestLevel(rec, logEntry)
  local level = rec and Sanitize.SafeNum(rec.level)
  local live = logEntry and Sanitize.SafeNum(logEntry.difficultyLevel)
  if live and live >= 1 and live <= 70 and not (live == 1 and level and level > 1) then return live end
  return level or (logEntry and Sanitize.SafeNum(logEntry.level))
end

-- The episode of a quest. `rec` is the compendium body (nil for a quest it does not hold), `logEntry` the quest-log
-- entry when the quest is in the log. Only the fields the solver reads are set; the rest default to 0 there.
local function makeEpisode(id, rec, logEntry, player, ctx)
  local ep = { id = id }
  -- the quest is in the log: the plan reports it when it leaves it out (Solver, plan.offRoute)
  if logEntry then
    ep.inLog = true
  end
  if logEntry and type(logEntry.title) == "string" and logEntry.title ~= "" then
    ep.title = logEntry.title
  end
  local level = Episodes.QuestLevel(rec, logEntry)
  ep.level = level
  -- the lowest level that can take the quest (informational for the UI: the filter above already uses it)
  ep.minLevel = rec and Sanitize.SafeNum(rec.minLevel) or nil
  -- a quest of the log above the level band stays in the plan, weighted down and planned last (Solver)
  local finished = logEntry and logQuestIsFinished(logEntry, rec or {}) or false
  if finished then ep.readyToTurnIn = true end
  if logEntry and not finished and level and level > ctx.level + ctx.levelAbove then
    ep.tooHigh = true
    ep.levelAbove = ctx.levelAbove
  end
  -- the map the step leads to (the stored point's, else the zone record's), for the priority below
  local stepMapId, stepPoint = nil, nil
  if rec then
    ep.questXp = numOr(rec.xp, 0)
    local copper = type(rec.rewards) == "table" and Sanitize.SafeNum(rec.rewards.copper) or nil
    if copper and copper > 0 then
      ep.goldCopper = copper
    end
    setRewardValues(ep, rec.rewards)
    ep.zoneId = Sanitize.SafeNum(rec.zoneId)
    if rec.synthetic == true then
      ep.synthetic = true
    end
    if rec.template == true then
      ep.template = true
    end
    local pt, source, unknown = targetPoint(rec, logEntry, player)
    if not logEntry and not pt then ep.startItemId = carriedStarter(rec, ctx) end
    stepMapId = questMapId(rec, pt, ctx)
    stepPoint = pt
    -- the objectives of this quest have no coordinates, so it has no point of its own (below: the zone centre): the HUD says so
    if unknown then
      ep.objectivesUnknown = true
    end
    if pt then
      ep.pointSource = source
      local resolved = nil
      if Geo and type(Geo.ResolvePoint) == "function" then
        local ok, res = pcall(Geo.ResolvePoint, pt)
        if ok and type(res) == "table" then
          resolved = res
        end
      end
      resolved = resolved or pt
      ep.mapId, ep.x, ep.y = resolved.mapId, resolved.x, resolved.y
      -- the stored point's world position (when it has one) rides along: travel measures with it and knows the instance
      local worldMap, wx, wy = Sanitize.SafeNum(pt.worldMap), Sanitize.SafeNum(pt.wx), Sanitize.SafeNum(pt.wy)
      if worldMap and wx and wy then
        ep.worldMap, ep.wx, ep.wy = worldMap, wx, wy
      end
    end

    -- Quests of the log that this one waits for: a quest that is a candidate is an episode of the plan.
    local deps = nil
    local active = ctx.soloLog or ctx.logSet
    if type(rec.prereqAll) == "table" then
      for _, pid in ipairs(rec.prereqAll) do
        if active[pid] and not ctx.completedSet[pid] then
          deps = deps or {}
          deps[#deps + 1] = pid
        end
      end
    end
    if type(rec.prereqAny) == "table" and #rec.prereqAny > 0 then
      local met = false
      for _, pid in ipairs(rec.prereqAny) do
        if ctx.completedSet[pid] then
          met = true
          break
        end
      end
      if not met then
        for _, pid in ipairs(rec.prereqAny) do
          if active[pid] then
            deps = deps or {}
            deps[#deps + 1] = pid
            break
          end
        end
      end
    end
    if deps and id ~= nil then
      local clean = {}
      for _, pid in ipairs(deps) do
        if pid ~= id then
          clean[#clean + 1] = pid
        end
      end
      if #clean > 0 then
        ep.prereqEpisodeIds = clean
      end
    end
  elseif logEntry and type(logEntry.objectives) == "table" and #logEntry.objectives > 0
    and not logQuestIsFinished(logEntry, {}) then
    local pt = clientObjective(id, {})
    if pt then
      stepMapId, stepPoint = pt.mapId, pt
      ep.mapId, ep.x, ep.y = pt.mapId, pt.x, pt.y
      ep.pointSource = "client"
    else
      ep.objectivesUnknown = true
    end
  end

  -- No point resolved (including a quest of the log whose open objectives have none: objectivesUnknown): the
  -- representative point of the quest's zone (the centre of the map of its Zones record, flagged approximate: the plan
  -- can cost the walk, the pins and the arrow ignore it), else noPoint, and the solver charges the unknown-walk time
  -- instead of treating the step as free.
  if ep.mapId == nil and ep.wx == nil then
    local zone = not ep.startItemId and zoneRecord(ctx.compendium, ctx.opts, ep.zoneId)
    local zoneMap = zone and Sanitize.SafeNum(zone.mapId) or nil
    if zoneMap then
      ep.mapId, ep.x, ep.y = zoneMap, 50, 50
      ep.pointApprox = true
      ep.pointSource = "zone"
    else
      ep.noPoint = true
    end
  end

  -- first tier of the route: the Solver plans these before the rest (see isPriority)
  if isPriority(logEntry ~= nil, ep.tooHigh == true, stepMapId, ctx, stepPoint) then
    ep.priority = true
  end

  local hint = ctx.hints and ctx.hints[id]
  if hint and not ep.synthetic and not ep.template then
    if hint.xp then ep.questXp, ep.xpFromCompanion = hint.xp, true end
    if hint.levels then
      ep.rewardId, ep.rewardLevels = hint.rewardId, hint.levels
      -- A modest tie-breaker, bounded even when the previous item is very old.
      ep.gearEqXp = math_min(20 * hint.levels, math_max(50, (ep.questXp or 0) * 0.15))
    end
  end
  setDuration(ep, rec, logEntry, finished)
  return ep
end

-- One pass over the LOADED quest bodies (`questsById`, the compendium's quest table: only the quest bands loaded so
-- far, the player's band and the next, which is exactly the set a plan wants, so EnsureAllBands is deliberately not
-- called). Returns the eligible quests that are not in the log. The cheap tests run first; Graph:IsEligible, the
-- shared eligibility check (faction, race and class masks, minimum level, prerequisites, exclusive groups), only on
-- what is left. The quest table is never walked again: ranking and cutting work on the survivors.
-- Whether a quest the level margin drops (more than `margin` levels below the player: grey for him) would be one of the player's
-- zone's available quests otherwise: no solo blocker, its giver is found and stands in the player's zone, and the player passes
-- the shared eligibility test (faction, race, class, prerequisites, exclusive groups). Only these count in the zone's grey
-- tally (zoneIsMostlyGrey): never something the player could not take. The cheap tests run first.
local function lowQuestCountsInZone(q, qid, eligState, eligOpts, ctx)
  if soloBlocker(qid, q, ctx.compendium, ctx.dungeons, ctx.blocked) ~= nil then
    return false
  end
  local pt = (targetPoint(q, nil, ctx.player))
  if not pt and not giverCanBeFound(q, ctx.player, ctx) then
    return false
  end
  local mapId = questMapId(q, pt, ctx)
  if mapId == nil or zoneLevelMap(mapId, ctx.mapCache) ~= ctx.zoneMapId then
    return false
  end
  return Graph:IsEligible(q, eligState, eligOpts)
end

-- Besides the pool, the same pass counts `excluded.lowInZone`: the quests the margin drops that lowQuestCountsInZone accepts,
-- and `excluded.lowGreyInZone` of them that are grey by the colour rule (the pool itself is unchanged).
local function collectAvailable(questsById, eligState, eligOpts, ctx)
  local pool = {}
  local excluded = { dungeon = {}, pvp = {}, phased = {}, blocked = {}, lowInZone = 0, lowGreyInZone = 0 }
  local level, margin, above = ctx.level, ctx.margin, ctx.levelAbove
  for id, q in pairs(questsById) do
    if type(q) == "table" then
      local qid = Sanitize.SafeNum(q.id) or Sanitize.SafeNum(id)
      local qlevel = Sanitize.SafeNum(q.level) or Sanitize.SafeNum(q.minLevel)
      if qid and qlevel and not ctx.logSet[qid] and not ctx.completedSet[qid] then
        if level <= qlevel + margin then
          local hint = ctx.hints and ctx.hints[qid]
          if qlevel <= level + above and numOr(q.minLevel, 1) <= level and not (hint and hint.defer) then
            local blocker = soloBlocker(qid, q, ctx.compendium, ctx.dungeons, ctx.blocked)
            if blocker then
              local list = excluded[blocker]
              list[#list + 1] = qid
            elseif Graph:IsEligible(q, eligState, eligOpts) then
              pool[#pool + 1] = q
            end
          end
        elseif ctx.zoneMapId ~= nil and lowQuestCountsInZone(q, qid, eligState, eligOpts, ctx) then
          excluded.lowInZone = excluded.lowInZone + 1
          if isTrivialQuest(q, level) then
            excluded.lowGreyInZone = excluded.lowGreyInZone + 1
          end
        end
      end
    end
  end
  table_sort(excluded.dungeon)
  table_sort(excluded.pvp)
  table_sort(excluded.phased)
  table_sort(excluded.blocked)
  return pool, excluded
end

local function levelOf(q)
  return q.level
end

local function zoneOf(q)
  return q.zoneId
end

-- Real data first (Core/RealFirst.lua): drops the placeholders (synthetic or template quests) that real data covers,
-- real data being the zones and level bands of the compendium's real quests (its index evidence: every quest, loaded
-- or not; without it, the real quests of the pool itself). Does nothing when the pool holds no placeholder.
local function preferReal(pool, compendium)
  if not RealFirst then
    return pool
  end
  local any = false
  for _, q in ipairs(pool) do
    if RealFirst.IsPlaceholder(q) then
      any = true
      break
    end
  end
  if not any then
    return pool
  end
  local evidence = nil
  if type(compendium) == "table" and type(compendium.QuestEvidence) == "function" then
    local ok, ev = pcall(compendium.QuestEvidence, compendium)
    if ok and type(ev) == "table" then
      evidence = ev
    end
  end
  evidence = evidence or RealFirst.Evidence(pool, levelOf, zoneOf)
  -- a dungeon quest or a class / key chain quest is never covered: the compendium knows which (the same rule its own
  -- lists apply), and the quest's own isDungeon flag counts without it
  local function exempt(q)
    if q.isDungeon == true then
      return true
    end
    if type(compendium) == "table" and type(compendium.IsQuestExempt) == "function" then
      local ok, res = pcall(compendium.IsQuestExempt, compendium, q.id)
      return ok and res == true
    end
    return false
  end
  local kept = {}
  for _, q in ipairs(pool) do
    if not RealFirst.Covered(evidence, q, levelOf, zoneOf, exempt) then
      kept[#kept + 1] = q
    end
  end
  return kept
end

local function loadedQuestTable(compendium, opts)
  if type(opts.quests) == "table" then
    return opts.quests
  end
  if type(compendium) == "table" and type(compendium.QuestTable) == "function" then
    local ok, quests = pcall(compendium.QuestTable, compendium)
    if ok and type(quests) == "table" then
      return quests
    end
  end
  return nil
end

local function lookupQuest(compendium, quests, id)
  if type(compendium) == "table" and type(compendium.GetQuest) == "function" then
    local ok, rec = pcall(compendium.GetQuest, compendium, id)
    if ok and type(rec) == "table" then
      return rec
    end
    return nil
  end
  local rec = quests and quests[id]
  return type(rec) == "table" and rec or nil
end

-- The reverse prerequisite index of the loaded quests: { [questId] = { successor record, ... } }, the records whose prereqAll
-- or prereqAny holds that quest (a record once per prerequisite, even when listed twice). One walk over the loaded quest
-- table (the compendium's: only the bands loaded so far are walked, and EnsureAllBands is deliberately not called, the same
-- set collectAvailable reads); built again only when the compendium, its quest table or its set of loaded bands changes.
local function buildSuccessorIndex(questsById)
  Episodes.indexBuilds = Episodes.indexBuilds + 1
  local index = {}
  for key, q in pairs(questsById) do
    if type(q) == "table" then
      local qid = Sanitize.SafeNum(q.id) or Sanitize.SafeNum(key)
      if qid then
        local lists = { q.prereqAll, q.prereqAny }
        for l = 1, 2 do
          local list = lists[l]
          if type(list) == "table" then
            for _, pid in ipairs(list) do
              local pre = Sanitize.SafeNum(pid)
              if pre and pre ~= qid then
                local succ = index[pre]
                if not succ then
                  succ = {}
                  index[pre] = succ
                end
                -- the same record can be listed twice (in both lists, or repeated in one)
                local dup = false
                for i = #succ, 1, -1 do
                  if succ[i] == q then
                    dup = true
                    break
                  end
                end
                if not dup then
                  succ[#succ + 1] = q
                end
              end
            end
          end
        end
      end
    end
  end
  return index
end

-- The index kept per compendium (weak keys): { quests = the quest table, signature = loaded bands, index }. The signature is
-- the compendium's band status (GetBandStatus); a compendium that cannot tell (or a caller's own quest table, opts.quests)
-- is never cached, so a table that changes between two Builds is always read fresh.
local indexCache = setmetatable({}, { __mode = "k" })

local function bandSignature(compendium)
  if type(compendium) ~= "table" or type(compendium.GetBandStatus) ~= "function" then
    return nil
  end
  local ok, status = pcall(compendium.GetBandStatus, compendium)
  if not ok or type(status) ~= "table" then
    return nil
  end
  local bands = {}
  for band, state in pairs(status) do
    bands[#bands + 1] = tostring(band) .. "=" .. tostring(state)
  end
  table_sort(bands)
  return table.concat(bands, ",")
end

local function successorIndex(compendium, quests, opts)
  local signature = (opts.quests == nil) and bandSignature(compendium) or nil
  if signature == nil then
    return buildSuccessorIndex(quests)
  end
  local cached = indexCache[compendium]
  if cached and cached.quests == quests and cached.signature == signature then
    return cached.index
  end
  local index = buildSuccessorIndex(quests)
  indexCache[compendium] = { quests = quests, signature = signature, index = index }
  return index
end

-- Sets episode.unlockRaw (the uncapped chain value, see UNLOCK_DEPTH_DISCOUNT) and episode.unlockValue (capped at
-- UNLOCK_CAP_RATIO times the quest's own xp) on every episode: 0 when it opens nothing the player could take.
-- A successor counts when the player could take it (not completed, not in the log, no solo blocker, level in reach, a giver
-- the route can find (giverCanBeFound: the quest would be left out of the route otherwise), and the
-- faction, race and class tests of Graph:IsEligible), when finishing this quest is what opens it (a prereqAny already met
-- through another completed or logged quest opens nothing new) and, within an exclusive group, only for the member worth the
-- most (the player takes one).
local function assignUnlockValues(episodes, questsById, ctx)
  if not questsById then
    for _, ep in ipairs(episodes) do
      ep.unlockRaw = 0
      ep.unlockValue = 0
    end
    return
  end
  local index = successorIndex(ctx.compendium, questsById, ctx.opts)
  local maxLevel = ctx.level + ctx.levelAbove + Episodes.UNLOCK_LEVEL_SLACK
  local verdict = {} -- [successor record] = true when the player could take it, whatever else is done
  local function counts(q)
    local ok = verdict[q]
    if ok == nil then
      local qid = Sanitize.SafeNum(q.id)
      local qlevel = Sanitize.SafeNum(q.level) or Sanitize.SafeNum(q.minLevel)
      ok = qid ~= nil and not ctx.completedSet[qid] and not ctx.logSet[qid]
        and (qlevel == nil or qlevel <= maxLevel)
        and not (q.faction and q.faction ~= "Neutral" and ctx.faction and q.faction ~= ctx.faction)
        and not (q.raceMask and q.raceMask > 0 and not Sanitize.MatchesRaceMask(q.raceMask, ctx.raceId))
        and not (q.classMask and q.classMask > 0 and not Sanitize.MatchesClassMask(q.classMask, ctx.classId))
        and (not ns.QuestSkills or q.synthetic or q.template or ns.QuestSkills.Check(qid, ctx.professions))
        and soloBlocker(qid, q, ctx.compendium, ctx.dungeons, ctx.blocked) == nil
        and giverCanBeFound(q, ctx.player, ctx)
      verdict[q] = ok
    end
    return ok
  end
  -- true when a prereqAny of the quest is already met by a completed or logged quest other than the two given
  local function openElsewhere(q, exceptA, exceptB)
    if type(q.prereqAny) ~= "table" then
      return false
    end
    for _, pid in ipairs(q.prereqAny) do
      local n = Sanitize.SafeNum(pid)
      if n and n ~= exceptA and n ~= exceptB and (ctx.completedSet[n] or ctx.soloLog[n]) then
        return true
      end
    end
    return false
  end
  for _, ep in ipairs(episodes) do
    local raw = 0
    local direct = index[ep.id]
    if direct then
      local seen = {}
      local firstLevel = {}
      local groupBest = {} -- [exclusiveGroup] = the best weighted xp of a member counted
      local function add(q, weight)
        local worth = weight * numOr(q.xp, 0)
        local group = Sanitize.SafeNum(q.exclusiveGroup)
        if group and group ~= 0 then
          if worth > (groupBest[group] or 0) then
            raw = raw + worth - (groupBest[group] or 0)
            groupBest[group] = worth
          end
        else
          raw = raw + worth
        end
      end
      for _, q in ipairs(direct) do
        if not seen[q] and counts(q) and not openElsewhere(q, ep.id, nil) then
          seen[q] = true
          firstLevel[#firstLevel + 1] = q
          add(q, 1)
        end
      end
      for _, q in ipairs(firstLevel) do
        local qid = Sanitize.SafeNum(q.id)
        local next2 = qid and index[qid]
        if next2 then
          for _, t in ipairs(next2) do
            if not seen[t] and Sanitize.SafeNum(t.id) ~= ep.id and counts(t) and not openElsewhere(t, qid, ep.id) then
              seen[t] = true
              add(t, Episodes.UNLOCK_DEPTH_DISCOUNT)
            end
          end
        end
      end
    end
    ep.unlockRaw = raw
    ep.unlockValue = math_min(raw, Episodes.UNLOCK_CAP_RATIO * numOr(ep.questXp, 0))
  end
end

-- Turn in last: a finished quest of the log (readyToTurnIn) waits for the quests of the log that are still to do, so the
-- route does them all first and hands them in afterwards (a turn-in is worth its whole reward for TURN_IN_SECONDS of work,
-- so the solver would otherwise take it as soon as the NPC is as near as the objectives). The wait is SOFT: it is the list
-- episode.waitEpisodeIds, apart from prereqEpisodeIds (the hard prerequisites of the compendium, which the Solver's search
-- enforces). The Solver puts the turn-in after the pending quests of the list that are in the plan, never leaves it out of the
-- plan because one of them got no slot, and never takes a slot from a pending quest for it (see Solver, "Turn in last"). The
-- pending quests that count are
-- the ones in the zone the player stands in or in the zone of the turn-in (zone-level maps, as isPriority reads them); the
-- ones in other zones would send the player there and back.
-- Within this many yards of the NPC the turn-in does not wait: it costs a few seconds and the quest is closed, so it is marked
-- turnInNow and the Solver plans it first (and in the plan, whatever the available quests). A distance the
-- client cannot measure (no answer, an approximate zone-centre point, no point) is no reason to skip the wait.
Episodes.TURN_IN_NEAR_YARDS = 60
-- The switch of the whole rule (on): with it off Build sets no waitEpisodeIds and no turnInNow and the route is the one it was before the rule.
Episodes.TURN_IN_WAITS = true

-- The ids of the episodes that depend on `targetId`, directly or through others, by prereqEpisodeIds or waitEpisodeIds (a set; the
-- target itself is not in it unless a cycle already leads back to it). One walk over the reverse edges, so a cycle that is already
-- there ends.
local function dependentsOf(targetId, episodes)
  local reverse = {}
  for _, ep in ipairs(episodes) do
    for _, list in ipairs({ ep.prereqEpisodeIds or {}, ep.waitEpisodeIds or {} }) do
      for _, pid in ipairs(list) do
        local r = reverse[pid]
        if r == nil then
          r = {}
          reverse[pid] = r
        end
        r[#r + 1] = ep.id
      end
    end
  end
  local found, queue = {}, { targetId }
  local head = 1
  while head <= #queue do
    local id = queue[head]
    head = head + 1
    for _, dep in ipairs(reverse[id] or {}) do
      if not found[dep] then
        found[dep] = true
        queue[#queue + 1] = dep
      end
    end
  end
  return found
end

-- Whether the NPC of a turn-in episode is within TURN_IN_NEAR_YARDS of the player. false when the distance cannot be told.
local function turnInIsNear(ep, snapshot)
  if ep.pointApprox == true or ep.noPoint == true or ep.mapId == nil or snapshot.mapId == nil
    or Geo == nil or type(Geo.DistanceYards) ~= "function" then
    return false
  end
  local ok, yards = pcall(Geo.DistanceYards, snapshot, ep)
  return ok and type(yards) == "number" and yards <= Episodes.TURN_IN_NEAR_YARDS
end

-- A quest of the log that is still to do and whose place is known: not a turn-in, not tooHigh (planned last anyway), with a
-- real point (no objectivesUnknown, no zone-centre approximation, no noPoint).
local function blocksTurnIn(ep)
  return ep.inLog == true and ep.readyToTurnIn ~= true and ep.tooHigh ~= true and ep.objectivesUnknown ~= true
    and ep.pointApprox ~= true and ep.noPoint ~= true and ep.mapId ~= nil
end

-- Whether a pending quest can ever be planned: none of the episodes it needs (through prereqEpisodeIds, any depth) is a pending
-- quest that never holds a turn-in (tooHigh, no known place: planned last or not at all) and none of them is in a cycle of the
-- data (a cycle is never expanded by the Solver). A quest that cannot be planned would starve the turn-in, so it is not waited
-- for, as the quests that never hold a turn-in themselves (D3 holds through the chain). `state`: [id] = 1 on the path, 2 checked
-- and fine.
local function canBePlanned(id, byId, state)
  local mark = state[id]
  if mark == 2 then
    return true
  elseif mark == 1 then
    return false
  end
  local ep = byId[id]
  if ep == nil then
    return true
  end
  state[id] = 1
  if type(ep.prereqEpisodeIds) == "table" then
    for _, pid in ipairs(ep.prereqEpisodeIds) do
      local need = byId[pid]
      if need and need.inLog == true and need.readyToTurnIn ~= true and not blocksTurnIn(need) then
        return false
      end
      if not canBePlanned(pid, byId, state) then
        return false
      end
    end
  end
  state[id] = 2
  return true
end

-- Adds to every turn-in the pending quests it waits for (waitEpisodeIds, see above). A quest is added only when it does not
-- depend on the turn-in, directly or through other episodes (the prerequisites and the waits so far), so no cycle is ever
-- built, whatever the quests of the log need from each other.
local function turnInsWaitForPending(episodes, snapshot, ctx)
  local byId = {}
  for _, ep in ipairs(episodes) do
    byId[ep.id] = ep
  end
  local plannable = {}
  for _, turnIn in ipairs(episodes) do
    if turnIn.inLog == true and turnIn.readyToTurnIn == true and turnInIsNear(turnIn, snapshot) then
      -- next to the NPC: it waits for nothing and the Solver puts it first (D2)
      turnIn.turnInNow = true
    elseif turnIn.inLog == true and turnIn.readyToTurnIn == true then
      local playerZone = ctx.zoneMapId
      local turnInZone = zoneLevelMap(turnIn.mapId, ctx.mapCache)
      local dependents = dependentsOf(turnIn.id, episodes)
      local present = {}
      for _, pid in ipairs(turnIn.waitEpisodeIds or {}) do
        present[pid] = true
      end
      for _, ep in ipairs(episodes) do
        if blocksTurnIn(ep) and not present[ep.id] then
          if plannable[ep.id] == nil then
            plannable[ep.id] = canBePlanned(ep.id, byId, {})
          end
          local zone = zoneLevelMap(ep.mapId, ctx.mapCache)
          if plannable[ep.id] and zone ~= nil and (zone == playerZone or zone == turnInZone)
            and not dependents[ep.id] then
            local list = turnIn.waitEpisodeIds or {}
            list[#list + 1] = ep.id
            turnIn.waitEpisodeIds = list
            present[ep.id] = true
          end
        end
      end
    end
  end
end

-- Episodes.Build(snapshot, compendium, opts) -> episodes, stats
--   snapshot    a Collect:Snapshot (level, raceId, classId, faction, mapId/x/y, questLog, completedQuests)
--   compendium  the ForeverLevelAI_Compendium object (QuestTable, GetQuest, and optionally QuestEvidence and
--               GetExclusiveGroupMembers); opts.quests replaces its quest table (a map id -> body)
--   opts        maxCandidates (default 60: the log quests plus the best of the rest), levelMargin (default 6),
--               chainFromLog (default true: a quest that only waits for a quest of the log is a candidate that
--               depends on the log quest's episode; false leaves it out until the log quest is turned in), levelAbove
--               (default 3), zones (a map zone id -> Zones record; default: the compendium's GetZone, else the loaded Zones),
--               blocked (the character's not-available list, { [questId] = true }: those quests are left out, log included)
-- The episodes: the quests of the log first (log order, never cut, except the dungeon and group ones), then the available
-- ones of the player's zone, then the rest, each group by xp and closeness, best first. Every episode of the log (not
-- tooHigh) and of the player's zone carries `priority = true`: the Solver plans those before the rest. The id of an episode is its quest id. `stats` counts what the passes saw (for the
-- debug view); stats.excludedDungeon lists the ids of the dungeon / group quests left out and stats.excludedPvp those of the
-- battleground quests, the log's first. stats.excludedPhased lists the incursion missions (EXCLUDED_QUEST_IDS) left out and
-- stats.excludedBlocked the quests of the not-available list. stats.excludedNoStarter lists the available quests (not in the
-- log) whose giver cannot be found, no real point (a zone centre does not count) and no starting item in the bags: no step takes
-- the player to accept them. stats.excludedTrivial lists the available quests that are grey for the player (Skin.QuestIsTrivial,
-- the rule of the level colour): not worth a step, so left out; the log's grey quests stay. A zone loses its priority when
-- most of its available quests are grey (counted before they are left out, with the takeable ones the level margin already drops,
-- of which only the grey ones by the colour rule count as grey). That tally only sees the compendium bands that are loaded
-- (PreloadForPlayer: the player's band and the next), so a zone's lower quests of unloaded bands are not in it, and the quests
-- the margin drops never go through preferReal (a placeholder among them still counts).
-- An available quest is a candidate only up to opts.levelAbove (default 3) levels above the player; a quest of the log
-- above that stays, marked `tooHigh`. Every episode carries a duration (expectedKills, overheadSeconds) and a place
-- (a point, an approximate zone point, or noPoint).
function Episodes.Build(snapshot, compendium, opts)
  local episodes = {}
  local stats = { logged = 0, eligible = 0, afterRealFirst = 0, candidates = 0, excludedDungeon = {}, excludedPvp = {},
    groupLog = {}, excludedPhased = {}, excludedBlocked = {}, excludedNoStarter = {}, excludedTrivial = {}, excludedZone = {} }
  if type(snapshot) ~= "table" then
    return episodes, stats
  end
  opts = type(opts) == "table" and opts or {}
  local level = Sanitize.SafeNum(snapshot.level, 1)
  local maxCandidates = math_floor(numOr(opts.maxCandidates, Episodes.DEFAULT_MAX_CANDIDATES))
  local margin = numOr(opts.levelMargin, Episodes.DEFAULT_LEVEL_MARGIN)
  local levelAbove = numOr(opts.levelAbove, Episodes.DEFAULT_LEVEL_ABOVE)
  local chainFromLog = opts.chainFromLog ~= false

  local logSet = logSetOf(snapshot.questLog)
  local completedSet = idSet(snapshot.completedQuests)
  local player = {
    level = level,
    mapId = Sanitize.SafeNum(snapshot.mapId),
    x = numOr(snapshot.x, 50),
    y = numOr(snapshot.y, 50),
  }
  local ctx = {
    hints = ns.Sync and ns.Sync.RouteHints and ns.Sync.RouteHints(snapshot),
    logSet = logSet,
    completedSet = completedSet,
    level = level,
    margin = margin,
    levelAbove = levelAbove,
    compendium = compendium,
    opts = opts,
    dungeons = dungeonLookup(compendium),
    blocked = Episodes.SanitizeBlocked(opts.blocked),
    bagItems = bagItemSet(snapshot.bags),
    player = player,
    mapCache = {},
    zoneMapId = nil,
    zoneIsGrey = false,
    flightPoints = knownFlightPoints(snapshot, opts),
    flightNear = {},
    faction = snapshot.faction,
    raceId = snapshot.raceId,
    classId = snapshot.classId,
    professions = snapshot.professions,
  }

  -- the zone the player stands in: the zone-level map of the snapshot's map (a cave counts as its zone)
  ctx.zoneMapId = zoneLevelMap(player.mapId, ctx.mapCache)

  -- 1. the quests of the log, in log order
  local logEntries = {}
  local quests = loadedQuestTable(compendium, opts)
  if type(snapshot.questLog) == "table" then
    for _, entry in ipairs(snapshot.questLog) do
      local id = type(entry) == "table" and Sanitize.SafeNum(entry.questId) or nil
      if id and id > 0 and not logEntries[id] then
        logEntries[id] = entry
        -- a quest the compendium does not hold still gets an episode: the log's own title and level are all there is
        local rec = lookupQuest(compendium, quests, id)
        local blocker, kind = soloBlocker(id, rec, compendium, ctx.dungeons, ctx.blocked, entry)
        if blocker == "dungeon" then
          stats.groupLog[#stats.groupLog + 1] = { id = id, title = entry.title, reason = kind }
          stats.excludedDungeon[#stats.excludedDungeon + 1] = id
        elseif blocker == "pvp" then
          stats.excludedPvp[#stats.excludedPvp + 1] = id
        elseif blocker == "phased" then
          stats.excludedPhased[#stats.excludedPhased + 1] = id
        elseif blocker == "blocked" then
          stats.excludedBlocked[#stats.excludedBlocked + 1] = id
        else
          episodes[#episodes + 1] = makeEpisode(id, rec, entry, player, ctx)
        end
      end
    end
  end
  stats.logged = #episodes
  -- Only routable entries can unlock the next step. Keep the full log set
  -- for duplicate/exclusive checks, including active dungeon quests.
  local soloLog = {}
  for _, ep in ipairs(episodes) do soloLog[ep.id] = true end
  ctx.soloLog = soloLog
  -- the finished quests of the log wait for the pending ones (the available quests below never do)
  if Episodes.TURN_IN_WAITS == true then
    turnInsWaitForPending(episodes, snapshot, ctx)
  end

  -- 2. the available quests among the loaded ones
  local room = maxCandidates - #episodes
  if room > 0 and quests then
    local eligState = {
      level = level,
      faction = snapshot.faction,
      raceId = snapshot.raceId,
      classId = snapshot.classId,
      professions = snapshot.professions,
    }
    -- A follow-up may depend on a solo step that will actually be planned.
    local doneForEligibility = completedSet
    if chainFromLog then
      doneForEligibility = {}
      for id in pairs(completedSet) do
        doneForEligibility[id] = true
      end
      for id in pairs(soloLog) do
        doneForEligibility[id] = true
      end
    end
    local eligOpts = { _completedSet = doneForEligibility, _activeSet = logSet }
    if type(compendium) == "table" and type(compendium.GetExclusiveGroupMembers) == "function" then
      eligOpts.exclusiveMembers = function(group)
        return compendium:GetExclusiveGroupMembers(group)
      end
    end

    local pool, excludedAvailable = collectAvailable(quests, eligState, eligOpts, ctx)
    for _, qid in ipairs(excludedAvailable.dungeon) do
      stats.excludedDungeon[#stats.excludedDungeon + 1] = qid
    end
    for _, qid in ipairs(excludedAvailable.pvp) do
      stats.excludedPvp[#stats.excludedPvp + 1] = qid
    end
    for _, qid in ipairs(excludedAvailable.phased) do
      stats.excludedPhased[#stats.excludedPhased + 1] = qid
    end
    for _, qid in ipairs(excludedAvailable.blocked) do
      stats.excludedBlocked[#stats.excludedBlocked + 1] = qid
    end
    stats.eligible = #pool
    pool = preferReal(pool, compendium)
    stats.afterRealFirst = #pool

    -- an available quest whose giver cannot be found is no step to plan (the quests of the log are not asked: they are
    -- already taken and keep their noPoint); after the real-first pass, which reads the pool as it was
    local findable = {}
    for _, q in ipairs(pool) do
      if giverCanBeFound(q, player, ctx) then
        findable[#findable + 1] = q
      else
        local qid = Sanitize.SafeNum(q.id)
        if qid then
          stats.excludedNoStarter[#stats.excludedNoStarter + 1] = qid
        end
      end
    end
    table_sort(stats.excludedNoStarter)
    pool = findable

    -- where each quest leads (worked out once: the zone tests and the score both read it) and whether it is grey
    local placed = {}
    for _, q in ipairs(pool) do
      local pt = (targetPoint(q, nil, player))
      local mapId = questMapId(q, pt, ctx)
      if type(opts.avoidedZones) == "table" and opts.avoidedZones[zoneLevelMap(mapId, ctx.mapCache)] == true then
        stats.excludedZone[#stats.excludedZone + 1] = q.id
      else
        placed[#placed + 1] = { rec = q, pt = pt, mapId = mapId, grey = isTrivialQuest(q, level) }
      end
    end
    table_sort(stats.excludedZone)
    -- the zone is judged on every available quest, the grey ones included; only then are they left out
    ctx.zoneIsGrey = zoneIsMostlyGrey(placed, excludedAvailable.lowInZone, excludedAvailable.lowGreyInZone, ctx)
    local ranked = {}
    for _, e in ipairs(placed) do
      local q = e.rec
      if e.grey then
        local qid = Sanitize.SafeNum(q.id)
        if qid then
          stats.excludedTrivial[#stats.excludedTrivial + 1] = qid
        end
      else
        -- the available quests that are priority (the player's zone, or a known flight node next to the giver: isPriority)
        -- rank before the others, so the cut below never drops them for a quest elsewhere; inside each group the score orders them
        ranked[#ranked + 1] = {
          rec = q,
          id = Sanitize.SafeNum(q.id),
          score = scoreOf(q, player, e.pt, ctx.hints and ctx.hints[q.id]),
          inZone = isPriority(false, false, e.mapId, ctx, e.pt),
        }
      end
    end
    table_sort(stats.excludedTrivial)
    table_sort(ranked, function(a, b)
      if a.inZone ~= b.inZone then
        return a.inZone
      end
      if a.score ~= b.score then
        return a.score > b.score
      end
      return (a.id or 0) < (b.id or 0)
    end)
    for i = 1, #ranked do
      if i > room then
        break
      end
      local r = ranked[i]
      if r.id then
        episodes[#episodes + 1] = makeEpisode(r.id, r.rec, nil, player, ctx)
      end
    end
  end
  stats.candidates = #episodes
  assignUnlockValues(episodes, quests, ctx)
  return episodes, stats
end

return Episodes
