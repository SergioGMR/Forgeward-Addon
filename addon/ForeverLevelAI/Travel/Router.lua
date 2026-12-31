-- ForeverLevelAI Travel/Router.lua
-- Two layers over ShortestPathForever (SPF) and the hand-written zone graph:
--   * Travel:PointCost(from, to, state): point-to-point seconds for the planner, the min of walking and
--     walk + known flights + walk. The flight network comes from the compendium (FlightRoutes / Zones.flightNodes,
--     see "Flight graph" below), keyed by TaxiNodes id and limited to the nodes the character knows.
--   * Travel:Route(fromZone, toZone, state): public SPF adapter + self-contained multi-modal Dijkstra over zone
--     names. Its flight edges take their seconds from the compendium when it has the route; boats, trams and
--     zeppelins (which the data lacks) stay hand-written. Supports walking/mount, known flight paths, boats/zeppelins
--     with expected wait time, Hearthstone cooldown, class/Skyborne teleports, and zone/cave hazard penalties.
-- Clean-room GPL-3.0-or-later implementation (Strict WoW Lua 5.1).

local ADDON_NAME, ns = ...
ns = ns or {}

local Sanitize = ns.Sanitize
local Travel = {}
ns.Travel = Travel

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local math_sqrt = math.sqrt
local math_max = math.max
local math_huge = math.huge
local string_find = string.find
local string_lower = string.lower
local tonumber = tonumber
local table_insert = table.insert
local table_sort = table.sort
local next = next

Travel.BASE_RUN_SPEED_YPS = 7.0
Travel.DEFAULT_ZONE_WIDTH_YARDS = 3500
Travel.DEFAULT_ZONE_HEIGHT_YARDS = 2333

function Travel.BuildDefaultGraph()
  local nodes = {
    ["Stormwind"] = { mapId = 1453, continent = "EK", faction = "Alliance", hazardLevel = 0 },
    ["Ironforge"] = { mapId = 1455, continent = "EK", faction = "Alliance", hazardLevel = 0 },
    ["Menethil Harbor"] = { mapId = 1437, continent = "EK", faction = "Alliance", hazardLevel = 0.05 },
    ["Wetlands"] = { mapId = 1437, continent = "EK", faction = "Neutral", hazardLevel = 0.1 },
    ["Redridge"] = { mapId = 1433, continent = "EK", faction = "Alliance", hazardLevel = 0.1 },
    ["Booty Bay"] = { mapId = 1434, continent = "EK", faction = "Neutral", hazardLevel = 0.15 },
    ["Southshore"] = { mapId = 1424, continent = "EK", faction = "Alliance", hazardLevel = 0.1 },
    ["Tarren Mill"] = { mapId = 1424, continent = "EK", faction = "Horde", hazardLevel = 0.1 },
    ["Undercity"] = { mapId = 1458, continent = "EK", faction = "Horde", hazardLevel = 0 },
    ["City of Dalaran"] = { mapId = 1416, continent = "EK", faction = "Neutral", hazardLevel = 0.15 },
    ["The Riverglades"] = { mapId = 1902, continent = "EK", faction = "Neutral", hazardLevel = 0.15 },
    ["Zephras Isle"] = { mapId = 1901, continent = "Ocean", faction = "Neutral", hazardLevel = 0.05 },
    ["Theramore"] = { mapId = 1445, continent = "Kalimdor", faction = "Alliance", hazardLevel = 0.05 },
    ["Auberdine"] = { mapId = 1439, continent = "Kalimdor", faction = "Alliance", hazardLevel = 0.05 },
    ["Darnassus"] = { mapId = 1457, continent = "Kalimdor", faction = "Alliance", hazardLevel = 0 },
    ["Orgrimmar"] = { mapId = 1454, continent = "Kalimdor", faction = "Horde", hazardLevel = 0 },
    ["Thunder Bluff"] = { mapId = 1456, continent = "Kalimdor", faction = "Horde", hazardLevel = 0 },
    ["Barrens"] = { mapId = 1413, continent = "Kalimdor", faction = "Horde", hazardLevel = 0.1 },
    ["Ratchet"] = { mapId = 1413, continent = "Kalimdor", faction = "Neutral", hazardLevel = 0.05 },
    ["Moonglade"] = { mapId = 1450, continent = "Kalimdor", faction = "Neutral", hazardLevel = 0 },
    ["Shen'dralas"] = { mapId = 1903, continent = "Kalimdor", faction = "Neutral", hazardLevel = 0.2 },
    ["Mount Hyjal"] = { mapId = 1904, continent = "Kalimdor", faction = "Neutral", hazardLevel = 0.25 },
  }

  local edges = {
    -- Deeprun Tram & EK walking connections
    { from = "Stormwind", to = "Ironforge", mode = "tram", seconds = 95, waitSeconds = 30, faction = "Alliance", bidirectional = true },
    { from = "Stormwind", to = "Redridge", mode = "walk", seconds = 210, bidirectional = true },
    { from = "Stormwind", to = "Booty Bay", mode = "walk", seconds = 520, hazard = 0.2, bidirectional = true },
    { from = "Ironforge", to = "Wetlands", mode = "walk", seconds = 260, bidirectional = true },
    { from = "Wetlands", to = "Menethil Harbor", mode = "walk", seconds = 110, bidirectional = true },
    { from = "Wetlands", to = "Southshore", mode = "walk", seconds = 340, bidirectional = true },
    { from = "Southshore", to = "City of Dalaran", mode = "walk", seconds = 180, bidirectional = true },
    { from = "Southshore", to = "The Riverglades", mode = "walk", seconds = 210, bidirectional = true },
    { from = "Tarren Mill", to = "City of Dalaran", mode = "walk", seconds = 170, bidirectional = true },
    { from = "Tarren Mill", to = "The Riverglades", mode = "walk", seconds = 195, bidirectional = true },
    { from = "Tarren Mill", to = "Undercity", mode = "walk", seconds = 240, bidirectional = true },
    { from = "City of Dalaran", to = "The Riverglades", mode = "walk", seconds = 135, bidirectional = true },

    -- Kalimdor walking connections
    { from = "Orgrimmar", to = "Barrens", mode = "walk", seconds = 160, bidirectional = true },
    { from = "Barrens", to = "Ratchet", mode = "walk", seconds = 120, bidirectional = true },
    { from = "Barrens", to = "Thunder Bluff", mode = "walk", seconds = 280, bidirectional = true },
    { from = "Barrens", to = "Theramore", mode = "walk", seconds = 320, bidirectional = true },
    { from = "Auberdine", to = "Moonglade", mode = "walk", seconds = 360, bidirectional = true },
    { from = "Moonglade", to = "Mount Hyjal", mode = "walk", seconds = 260, hazard = 0.2, bidirectional = true },
    { from = "Theramore", to = "Shen'dralas", mode = "walk", seconds = 390, hazard = 0.15, bidirectional = true },

    -- Flight paths. fromNode / toNode are the TaxiNodes ids of the two flight points (the `id` of the
    -- compendium's flight nodes). The flight is usable when both ids are in the player's known flight nodes.
    -- 902 / 903 (the Riverglades' Alliance / Horde points) are ids of the synthetic seed. They are marked
    -- synthetic = true: the client never returns them, and a real node could one day carry the same id, so a
    -- player who "knows" 902 must not be sent over an invented route. Those two flights are used ONLY with
    -- allowUnknownFlights (and their legs say synthetic = true). Kept rather than dropped: with the flag on they
    -- are the only flight into the invented Riverglades; the walking edges reach it either way.
    -- Auberdine and Darnassus have no id in the compendium yet, so their flights carry none (both ends or
    -- neither) and also need allowUnknownFlights. Thunder Bluff's (22) comes from the EG Link flight master
    -- table. Place names stay only as the graph's vertex keys.
    -- Alliance Flight Paths
    { from = "Stormwind", to = "Ironforge", mode = "flight", fromNode = 2, toNode = 6, seconds = 160, faction = "Alliance", bidirectional = true },
    { from = "Stormwind", to = "Redridge", mode = "flight", fromNode = 2, toNode = 5, seconds = 90, faction = "Alliance", bidirectional = true },
    { from = "Stormwind", to = "Booty Bay", mode = "flight", fromNode = 2, toNode = 19, seconds = 220, faction = "Alliance", bidirectional = true },
    { from = "Ironforge", to = "Menethil Harbor", mode = "flight", fromNode = 6, toNode = 7, seconds = 120, faction = "Alliance", bidirectional = true },
    { from = "Ironforge", to = "Southshore", mode = "flight", fromNode = 6, toNode = 14, seconds = 195, faction = "Alliance", bidirectional = true },
    { from = "Southshore", to = "The Riverglades", mode = "flight", fromNode = 14, toNode = 902, seconds = 95, faction = "Alliance", bidirectional = true, synthetic = true },
    { from = "Stormwind", to = "Southshore", mode = "flight", fromNode = 2, toNode = 14, seconds = 310, faction = "Alliance", bidirectional = true },
    { from = "Auberdine", to = "Darnassus", mode = "flight", seconds = 75, faction = "Alliance", bidirectional = true },
    { from = "Auberdine", to = "Theramore", mode = "flight", seconds = 320, faction = "Alliance", bidirectional = true },

    -- Horde Flight Paths
    { from = "Undercity", to = "Tarren Mill", mode = "flight", fromNode = 11, toNode = 13, seconds = 110, faction = "Horde", bidirectional = true },
    { from = "Tarren Mill", to = "The Riverglades", mode = "flight", fromNode = 13, toNode = 903, seconds = 95, faction = "Horde", bidirectional = true, synthetic = true },
    { from = "Orgrimmar", to = "Thunder Bluff", mode = "flight", fromNode = 23, toNode = 22, seconds = 165, faction = "Horde", bidirectional = true },
    { from = "Orgrimmar", to = "Ratchet", mode = "flight", fromNode = 23, toNode = 80, seconds = 105, faction = "Horde", bidirectional = true },

    -- Boats & Zeppelins (transit + expected cycle/2 wait time)
    { from = "Menethil Harbor", to = "Theramore", mode = "boat", seconds = 65, waitSeconds = 95, faction = "Alliance", bidirectional = true },
    { from = "Menethil Harbor", to = "Auberdine", mode = "boat", seconds = 70, waitSeconds = 90, faction = "Alliance", bidirectional = true },
    { from = "Auberdine", to = "Darnassus", mode = "boat", seconds = 45, waitSeconds = 60, faction = "Alliance", bidirectional = true },
    { from = "Booty Bay", to = "Ratchet", mode = "boat", seconds = 60, waitSeconds = 90, faction = "Neutral", bidirectional = true },
    { from = "Stormwind", to = "Zephras Isle", mode = "boat", seconds = 75, waitSeconds = 90, faction = "Alliance", bidirectional = true },
    { from = "Orgrimmar", to = "Zephras Isle", mode = "zeppelin", seconds = 75, waitSeconds = 90, faction = "Horde", bidirectional = true },
    { from = "Orgrimmar", to = "Undercity", mode = "zeppelin", seconds = 65, waitSeconds = 90, faction = "Horde", bidirectional = true },
    { from = "Orgrimmar", to = "Booty Bay", mode = "zeppelin", seconds = 75, waitSeconds = 90, faction = "Horde", bidirectional = true },
  }

  return { nodes = nodes, edges = edges }
end

local DEFAULT_GRAPH = Travel.BuildDefaultGraph()

-- The set of known flight point ids. Flight points are TaxiNodes ids: a display name never matches one,
-- so names in the list are ignored (numeric strings count as the id they spell).
local function buildFlightSet(list)
  local set = {}
  if type(list) ~= "table" then
    return set
  end
  for _, v in ipairs(list) do
    if type(v) == "string" and string_find(v, "^%d+$") then
      v = tonumber(v)
    end
    if type(v) == "number" then
      set[v] = true
    end
  end
  return set
end

local function normalizeKnownSpells(spells)
  local map = {}
  if type(spells) ~= "table" then
    return map
  end
  for k, v in pairs(spells) do
    if type(k) == "string" and v then
      map[string_lower(k)] = true
    elseif type(v) == "string" then
      map[string_lower(v)] = true
    end
  end
  return map
end

local function tryShortestPathForever(fromNode, toNode, playerState)
  local spf = Sanitize.SafeTable(_G and _G.ShortestPathForever)
  if not spf then
    return nil
  end
  local fn = spf.FindPath or spf.CalculateRoute or spf.GetPath or spf.Route
  if type(fn) ~= "function" then
    return nil
  end
  local ok, raw = pcall(fn, fromNode, toNode, playerState)
  if not ok then
    return nil
  end
  local res = Sanitize.SafeTable(raw)
  if not res then
    return nil
  end
  local total = Sanitize.SafeNum(res.totalSeconds)
  local rawLegs = Sanitize.SafeTable(res.legs)
  if not total or total < 0 or not rawLegs then
    return nil
  end
  local legs = {}
  for _, rawLeg in ipairs(rawLegs) do
    local leg = Sanitize.SafeTable(rawLeg)
    if leg then
      table_insert(legs, {
        from = Sanitize.SafeStr(leg.from, ""),
        to = Sanitize.SafeStr(leg.to, ""),
        mode = Sanitize.SafeStr(leg.mode, "walk"),
        seconds = Sanitize.SafeNum(leg.seconds, 0),
        waitSeconds = Sanitize.SafeNum(leg.waitSeconds, 0),
        hazardSeconds = Sanitize.SafeNum(leg.hazardSeconds, 0),
      })
    end
  end
  return {
    totalSeconds = total,
    effectiveCost = total,
    hazardSeconds = 0,
    legs = legs,
    mode = "spf",
    reachable = true,
  }
end

local function getSpeedFactor(playerState)
  if not playerState then
    return 1.0
  end
  local rawSpeed = playerState.speedFactor
  local speed = rawSpeed ~= nil and Sanitize.SafeNum(rawSpeed) or nil
  if speed and speed > 0 then
    return speed
  end
  if playerState.hasEpicMount then
    return 2.0
  elseif playerState.hasMount then
    return 1.6
  elseif playerState.classSlug == "shaman" and (playerState.level or 1) >= 20 then
    return 1.4
  elseif playerState.classSlug == "druid" and (playerState.level or 1) >= 30 then
    return 1.4
  end
  return 1.0
end

local MAGE_TELEPORTS = {
  { spell = "teleport: stormwind", dest = "Stormwind", faction = "Alliance" },
  { spell = "teleport: ironforge", dest = "Ironforge", faction = "Alliance" },
  { spell = "teleport: darnassus", dest = "Darnassus", faction = "Alliance" },
  { spell = "teleport: orgrimmar", dest = "Orgrimmar", faction = "Horde" },
  { spell = "teleport: undercity", dest = "Undercity", faction = "Horde" },
  { spell = "teleport: thunder bluff", dest = "Thunder Bluff", faction = "Horde" },
  { spell = "teleport: dalaran", dest = "City of Dalaran", faction = "Neutral" },
}

-- ---------------------------------------------------------------------------------------------------------------------
-- Flight graph from the compendium (unit 3E)
--
-- The compendium carries the real flight network: Zones[].flightNodes (TaxiNodes id, faction, coords { mapId, x, y }
-- in map percent, some flagged unverified) and FlightRoutes (fromNode, toNode, hops, seconds when a flight was timed,
-- arrival = where flights landed). The graph is keyed by TaxiNodes id. FlightMasters is not read: it only says which
-- creature serves a node and the addon's data holds no NPC coordinates, so node positions come from the zone records
-- first and from a route's `arrival` (the position of its toNode) second.
--
-- A route is usable only when EVERY node of it (both ends and every hop in between) is a flight node the character
-- knows (state.knownFlightNodes, TaxiNodes ids). Direct routes between known nodes chain (Floyd-Warshall below).
-- Synthetic ids (the invented seed points) are never used without state.allowUnknownFlights.
--
-- Seconds of a route: the measured median when the data has it, else an ESTIMATE (route.estimated = true,
-- route.basis says how):
--   "hops"     every leg of the route's hop list (consecutive nodes) has a measured route of its own: the sum of those;
--   "distance" at least one leg has none: that leg is its straight distance in yards over FLIGHT_SPEED_YPS (a flight
--              flies a curve and takes off and lands slowly, so this undercounts a little); nodes without coordinates
--              or in no common frame fall back to a default leg;
--   "default"  a leg with no times and no distance: DEFAULT_FLIGHT_LEG_SECONDS.
-- When the data holds several records for one (from, to) pair (the Frequent Flier variants) the one without a rank
-- wins; the pair keeps the measured one over an estimated one.
Travel.FLIGHT_SPEED_YPS = 32
Travel.FLIGHT_OVERHEAD_SECONDS = 10 -- per ticket: talk to the master, load, board
Travel.DEFAULT_FLIGHT_LEG_SECONDS = 90
Travel.CROSS_CONTINENT_SECONDS = 480 -- a boat / zeppelin ride plus its wait, when two points are on different continents
Travel.UNKNOWN_WALK_SECONDS = 240 -- walking between two maps when no distance can be told (the old estimate)
Travel.HEARTH_SECONDS = 25 -- cast time plus loading screen
Travel.NEAR_FLIGHT_NODES = 4 -- entry / exit candidates tried per point
Travel.SYNTHETIC_FLIGHT_NODES = { [901] = true, [902] = true, [903] = true, [904] = true, [905] = true }

local function isSyntheticNode(id, graph)
  if not id then
    return false
  end
  if Travel.SYNTHETIC_FLIGHT_NODES[id] then
    return true
  end
  local node = graph and graph.nodes and graph.nodes[id]
  return node ~= nil and node.synthetic == true
end

local function geo()
  return ns.Geo
end

local function pointOf(coords)
  if type(coords) ~= "table" then
    return nil
  end
  local mapId, x, y = tonumber(coords.mapId), tonumber(coords.x), tonumber(coords.y)
  if mapId and x and y then
    return { mapId = mapId, x = x, y = y }
  end
  return nil
end

local function legDistanceSeconds(a, b)
  local g = geo()
  if not (g and g.DistanceYards and a and b and a.point and b.point) then
    return nil
  end
  local yards = g.DistanceYards(a.point, b.point)
  if yards then
    return yards / Travel.FLIGHT_SPEED_YPS
  end
  return nil
end

local function buildFlightGraph(data)
  local nodes, pair = {}, {}
  local routes = {}
  local function node(id)
    local n = nodes[id]
    if not n then
      n = { id = id }
      nodes[id] = n
    end
    return n
  end

  if type(data.Zones) == "table" then
    for _, zone in pairs(data.Zones) do
      local list = type(zone) == "table" and zone.flightNodes or nil
      if type(list) == "table" then
        for _, fn in ipairs(list) do
          local id = type(fn) == "table" and tonumber(fn.id) or nil
          if id then
            local n = node(id)
            local point = pointOf(fn.coords)
            if point and not n.point then
              n.point = point
              n.mapId, n.x, n.y = point.mapId, point.x, point.y
              n.unverified = fn.unverified == true
            end
            if type(fn.faction) == "string" then
              n.faction = n.faction or fn.faction
            end
            if isSyntheticNode(id) or (zone.isForeverNew == true and fn.unverified == true) then
              n.synthetic = true
            end
          end
        end
      end
    end
  end

  -- one record per (from, to) pair
  local records = {}
  if type(data.FlightRoutes) == "table" then
    for _, rec in pairs(data.FlightRoutes) do
      local from, to = type(rec) == "table" and tonumber(rec.fromNode) or nil, type(rec) == "table" and tonumber(rec.toNode) or nil
      if from and to and from ~= to then
        local cand = {
          id = tonumber(rec.id) or 0,
          unverified = rec.synthetic,
          from = from,
          to = to,
          hops = type(rec.hops) == "table" and rec.hops or nil,
          seconds = tonumber(rec.seconds),
          ranked = tonumber(rec.frequentFlier) ~= nil,
          arrival = rec.arrival,
        }
        if cand.seconds and cand.seconds <= 0 then
          cand.seconds = nil
        end
        local row = records[from]
        if not row then
          row = {}
          records[from] = row
        end
        local cur = row[to]
        local better = cur == nil
        if cur then
          if cur.ranked ~= cand.ranked then
            better = cur.ranked
          elseif (cur.seconds ~= nil) ~= (cand.seconds ~= nil) then
            better = cand.seconds ~= nil
          else
            better = cand.id < cur.id
          end
        end
        if better then
          row[to] = cand
        end
      end
    end
  end

  -- nodes the routes mention, and the position of a node nothing else places: the arrival of a route ending there
  local ordered = {}
  for from, row in pairs(records) do
    for to, cand in pairs(row) do
      node(from)
      local n = node(to)
      ordered[#ordered + 1] = cand
      local point = pointOf(cand.arrival)
      if point and not n.point then
        n.point = point
        n.mapId, n.x, n.y = point.mapId, point.x, point.y
      end
    end
  end
  table_sort(ordered, function(a, b)
    if a.from ~= b.from then
      return a.from < b.from
    end
    return a.to < b.to
  end)

  for _, cand in ipairs(ordered) do
    pair[cand.from] = pair[cand.from] or {}
    if cand.seconds then
      pair[cand.from][cand.to] = cand.seconds
    end
  end

  for _, cand in ipairs(ordered) do
    local seconds, estimated, basis = cand.seconds, false, nil
    if not seconds then
      estimated = true
      local hops = cand.hops
      if not (hops and #hops >= 2) then
        hops = { cand.from, cand.to }
      end
      seconds = 0
      local sawDistance, sawDefault = false, false
      for i = 1, #hops - 1 do
        local a, b = tonumber(hops[i]), tonumber(hops[i + 1])
        local leg = a and b and pair[a] and pair[a][b] or nil
        if not leg then
          leg = a and b and legDistanceSeconds(nodes[a], nodes[b]) or nil
          if leg then
            sawDistance = true
          else
            leg = Travel.DEFAULT_FLIGHT_LEG_SECONDS
            sawDefault = true
          end
        end
        seconds = seconds + leg
      end
      basis = sawDefault and "default" or (sawDistance and "distance" or "hops")
    end
    routes[#routes + 1] = {
      id = cand.id,
      unverified = cand.unverified,
      from = cand.from,
      to = cand.to,
      seconds = seconds,
      estimated = estimated,
      basis = basis,
      hops = cand.hops,
    }
  end

  -- the estimates are final: later lookups by pair (Route's hand-written edges) see them too
  local final = {}
  for _, r in ipairs(routes) do
    final[r.from] = final[r.from] or {}
    final[r.from][r.to] = r
  end
  return { nodes = nodes, routes = routes, pair = final }
end

local graphCache = setmetatable({}, { __mode = "k" })

-- The flight graph of a compendium data root (ForeverLevelAI_CompendiumData): { nodes = { [id] = { id, mapId, x, y,
-- point, faction, unverified, synthetic } }, routes = { { id, from, to, seconds, estimated, basis, hops } },
-- pair = { [from] = { [to] = route } } }. Built once per data table.
function Travel.GetFlightGraph(data)
  if type(data) ~= "table" then
    return { nodes = {}, routes = {}, pair = {} }
  end
  local g = graphCache[data]
  if not g then
    g = buildFlightGraph(data)
    graphCache[data] = g
  end
  return g
end

-- state.flightData (a data root handed in, for tests) or the compendium global. No secret check: both are tables the
-- addon built, and this runs for every pair of steps.
local function flightDataOf(state)
  local data = state and state.flightData
  if type(data) == "table" then
    return data
  end
  data = _G and _G.ForeverLevelAI_CompendiumData
  if type(data) == "table" then
    return data
  end
  return nil
end

local function factionAllows(node, faction)
  local f = node.faction
  return f == nil or f == "Neutral" or faction == nil or f == faction
end

local EMPTY_LIST = {}
local contextCache = setmetatable({}, { __mode = "k" })

-- The flights a character can take: { nodes = { [id] = node } (known, allowed, in the data), dist = { [a] = { [b] =
-- seconds } } (all pairs over known routes, each ticket plus FLIGHT_OVERHEAD_SECONDS), board / alight = nodes with a
-- position that have a departing / arriving route }. Built once per knownFlightNodes list (the list's identity is
-- the cache key, so one plan builds it once): nodes are the TaxiNodes ids in state.knownFlightNodes, or every node of
-- the data with state.allowUnknownFlights (the only way a synthetic id is usable). A node of the other faction
-- (state.faction) is left out.
function Travel:GetFlightContext(playerState)
  local state = type(playerState) == "table" and playerState or EMPTY_LIST
  local list = state.knownFlightNodes
  if type(list) ~= "table" then
    list = EMPTY_LIST
  end
  local data = flightDataOf(state)
  local allow = state.allowUnknownFlights == true
  local faction = type(state.faction) == "string" and state.faction or nil
  -- keyed on the list's identity and validated on its CONTENT: an order-sensitive hash of the ids (a replaced entry, an
  -- appended one and a new list all differ)
  local count = #list
  local hash = count
  for i = 1, count do
    local v = list[i]
    hash = (hash * 131 + (tonumber(v) or 7)) % 2147483629
  end
  local cached = contextCache[list]
  if cached and cached.data == data and cached.allow == allow and cached.faction == faction and cached.count == count
    and cached.hash == hash then
    return cached
  end

  local graph = Travel.GetFlightGraph(data)
  local known = buildFlightSet(list)
  local nodes = {}
  local ids = {}
  for id, n in pairs(graph.nodes) do
    local isKnown = known[id] == true or allow
    if isKnown and (allow or not isSyntheticNode(id, graph)) and factionAllows(n, faction) then
      nodes[id] = n
      ids[#ids + 1] = id
    end
  end
  table_sort(ids)

  local dist, tickets = {}, {}
  -- a hop that is a node of the graph must be usable (known, allowed faction, not synthetic); one the graph has no
  -- record of only has to be known
  local function hopOk(id)
    id = tonumber(id)
    if not id then
      return false
    end
    if graph.nodes[id] then
      return nodes[id] ~= nil
    end
    return allow or known[id] == true
  end
  for _, r in ipairs(graph.routes) do
    local usable = nodes[r.from] ~= nil and nodes[r.to] ~= nil
    if usable and r.hops then
      for _, h in ipairs(r.hops) do
        if not hopOk(h) then
          usable = false
          break
        end
      end
    end
    if usable then
      -- Keep individual tickets before closure so the itinerary can show manual transfers.
      tickets[#tickets + 1] = r
      local row = dist[r.from]
      if not row then
        row = {}
        dist[r.from] = row
      end
      local w = r.seconds + Travel.FLIGHT_OVERHEAD_SECONDS
      if not row[r.to] or w < row[r.to] then
        row[r.to] = w
      end
    end
  end
  -- Floyd-Warshall over the (few) known nodes: a through journey is one ticket per leg
  for _, k in ipairs(ids) do
    local rowK = dist[k]
    if rowK then
      for _, i in ipairs(ids) do
        local rowI = dist[i]
        local dik = rowI and rowI[k]
        if dik and i ~= k then
          for j, dkj in pairs(rowK) do
            if j ~= i then
              local w = dik + dkj
              if not rowI[j] or w < rowI[j] then
                rowI[j] = w
              end
            end
          end
        end
      end
    end
  end

  local hasIn = {}
  for _, row in pairs(dist) do
    for b in pairs(row) do
      hasIn[b] = true
    end
  end
  local board, alight = {}, {}
  for _, id in ipairs(ids) do
    local n = nodes[id]
    if n.point then
      if dist[id] and next(dist[id]) ~= nil then
        board[#board + 1] = n
      end
      if hasIn[id] then
        alight[#alight + 1] = n
      end
    end
  end

  local ctx = {
    data = data,
    allow = allow,
    faction = faction,
    count = count,
    hash = hash,
    nodes = nodes,
    tickets = tickets,
    dist = dist,
    board = board,
    alight = alight,
    usable = #board > 0 and #alight > 0,
    nearBoard = setmetatable({}, { __mode = "k" }),
    nearAlight = setmetatable({}, { __mode = "k" }),
    memo = setmetatable({}, { __mode = "k" }),
  }
  contextCache[list] = ctx
  return ctx
end

-- The NEAR_FLIGHT_NODES nodes of `candidates` closest to a point, nearest first: { { node, yards } }. Cached per point.
local function nearestNodes(cache, candidates, point)
  local entry = cache[point]
  if entry and entry.mapId == point.mapId and entry.x == point.x and entry.y == point.y and entry.wx == point.wx and entry.wy == point.wy then
    return entry.list
  end
  local g = geo()
  local best = {}
  local limit = Travel.NEAR_FLIGHT_NODES
  if g and g.DistanceYards then
    for _, n in ipairs(candidates) do
      local yards = g.DistanceYards(point, n.point)
      if yards then
        local pos = #best + 1
        while pos > 1 and best[pos - 1].yards > yards do
          pos = pos - 1
        end
        if pos <= limit then
          table_insert(best, pos, { node = n, yards = yards })
          if #best > limit then
            best[#best] = nil
          end
        end
      end
    end
  end
  cache[point] = { mapId = point.mapId, x = point.x, y = point.y, wx = point.wx, wy = point.wy, list = best }
  return best
end

function Travel:Route(fromNode, toNode, playerState, customGraph)
  local src = Sanitize.SafeStr(fromNode)
  local dst = Sanitize.SafeStr(toNode)
  if not src or not dst then
    return { totalSeconds = math_huge, effectiveCost = math_huge, hazardSeconds = 0, legs = {}, mode = "dijkstra", reachable = false }
  end

  if src == dst then
    return { totalSeconds = 0, effectiveCost = 0, hazardSeconds = 0, legs = {}, mode = "dijkstra", reachable = true }
  end

  local state = Sanitize.SafeTable(playerState) or {}

  -- 1. Try ShortestPathForever external adapter when no custom test graph is forced
  if not customGraph and not state.forceDijkstra then
    local spfRoute = tryShortestPathForever(src, dst, state)
    if spfRoute then
      return spfRoute
    end
  end

  -- 2. Self-contained multi-modal Dijkstra
  local graph = Sanitize.SafeTable(customGraph) or DEFAULT_GRAPH
  local nodes = graph.nodes or {}
  local edges = graph.edges or {}
  local faction = Sanitize.SafeStr(state.faction)
  local riskPenalty = Sanitize.SafeNum(state.riskPenalty, 0.35)
  local speedFactor = getSpeedFactor(state)
  local knownFlights = buildFlightSet(state.knownFlightNodes)
  local knownSpells = normalizeKnownSpells(state.knownSpells)
  local allowUnknownFlights = state.allowUnknownFlights == true

  -- Build adjacency list
  local adj = {}
  local function addAdj(u, v, mode, seconds, waitSeconds, hazard, isCave, note, fromNode, toNode, synthetic, source)
    if not adj[u] then
      adj[u] = {}
    end
    local hazardVal = hazard or 0
    local destNode = nodes[v]
    if destNode and (destNode.hazardLevel or 0) > hazardVal then
      hazardVal = destNode.hazardLevel
    end
    local caveFlag = isCave or (destNode and destNode.isCave)
    local hazardSeconds = hazardVal * (caveFlag and 1.5 or 1.0) * riskPenalty * 180
    local totalTime = seconds + (waitSeconds or 0)
    table_insert(adj[u], {
      from = u,
      to = v,
      mode = mode,
      seconds = totalTime,
      waitSeconds = waitSeconds or 0,
      hazardSeconds = hazardSeconds,
      cost = totalTime + hazardSeconds,
      note = note,
      fromNode = fromNode,
      toNode = toNode,
      synthetic = synthetic,
      source = source,
    })
  end

  -- Flight seconds come from the compendium (FlightRoutes) when it has the route; the hand-written edge stays the
  -- fallback for the pairs the data lacks. A custom graph is used as given.
  local flightGraph = (not customGraph) and Travel.GetFlightGraph(flightDataOf(state)) or nil
  local function flightSeconds(a, b, fallback)
    local rt = flightGraph and a and b and flightGraph.pair[a] and flightGraph.pair[a][b] or nil
    if rt then
      return rt.seconds, "compendium"
    end
    return fallback, nil
  end

  for _, e in ipairs(edges) do
    local okFaction = (not e.faction) or (e.faction == "Neutral") or (not faction) or (e.faction == faction)
    if okFaction then
      local allowed = true
      local secs = e.seconds or 60
      local secsBack, source, sourceBack = secs, nil, nil
      local fromNodeId, toNodeId = tonumber(e.fromNode), tonumber(e.toNode)
      local synthetic = e.synthetic == true
      if e.mode == "walk" then
        secs = secs / speedFactor
        secsBack = secs
      elseif e.mode == "flight" then
        local base = secs
        secs, source = flightSeconds(fromNodeId, toNodeId, base)
        secsBack, sourceBack = flightSeconds(toNodeId, fromNodeId, base)
        -- a synthetic node id (the invented seed points) marks the edge even when the edge forgot the flag
        synthetic = synthetic or isSyntheticNode(fromNodeId, flightGraph) or isSyntheticNode(toNodeId, flightGraph)
        if synthetic then
          -- an invented flight (synthetic seed id): never matched against the player's known nodes
          allowed = allowUnknownFlights
        elseif not allowUnknownFlights then
          -- matched by TaxiNodes id; an edge without ids cannot be matched, so it needs allowUnknownFlights
          allowed = fromNodeId ~= nil and toNodeId ~= nil
            and knownFlights[fromNodeId] == true and knownFlights[toNodeId] == true
        end
      end
      if allowed then
        addAdj(e.from, e.to, e.mode, secs, e.waitSeconds or 0, e.hazard or 0, e.isCave, e.note, fromNodeId, toNodeId, synthetic or nil, source)
        if e.bidirectional then
          addAdj(e.to, e.from, e.mode, secsBack, e.waitSeconds or 0, e.hazard or 0, e.isCave, e.note, toNodeId, fromNodeId, synthetic or nil, sourceBack)
        end
      end
    end
  end

  -- Inject dynamic Hearthstone / Class / Skyborne teleport edges from source node
  local hearthNode = Sanitize.SafeStr(state.hearthNode)
  local hearthCd = Sanitize.SafeNum(state.hearthCooldown, 0)
  if hearthNode and hearthNode ~= src and hearthCd <= 0 then
    addAdj(src, hearthNode, "hearthstone", 10, 0, 0, false, "Hearthstone")
  end

  -- Shaman Astral Recall
  local classSlug = Sanitize.SafeStr(state.classSlug)
  local level = Sanitize.SafeNum(state.level, 1)
  local astralCd = Sanitize.SafeNum(state.astralRecallCooldown, 0)
  if hearthNode and hearthNode ~= src and classSlug == "shaman" and (level >= 30 or knownSpells["astral recall"]) and astralCd <= 0 then
    addAdj(src, hearthNode, "teleport", 10, 0, 0, false, "Astral Recall")
  end

  -- Druid Teleport: Moonglade
  if classSlug == "druid" and src ~= "Moonglade" and (level >= 10 or knownSpells["teleport: moonglade"]) then
    addAdj(src, "Moonglade", "teleport", 10, 0, 0, false, "Teleport: Moonglade")
  end

  -- Mage Teleports
  if classSlug == "mage" then
    for _, tp in ipairs(MAGE_TELEPORTS) do
      if knownSpells[tp.spell] and tp.dest ~= src then
        if tp.faction == "Neutral" or (not faction) or tp.faction == faction then
          addAdj(src, tp.dest, "teleport", 10, 0, 0, false, tp.spell)
        end
      end
    end
  end

  -- WoW Forever Skyborne Racial Recall (raceId 33 Alliance / 34 Horde)
  local raceId = Sanitize.SafeNum(state.raceId, 0)
  local skyCd = Sanitize.SafeNum(state.skyborneRecallCooldown, 0)
  if (raceId == 33 or raceId == 34) and src ~= "Zephras Isle" and skyCd <= 0 then
    addAdj(src, "Zephras Isle", "teleport", 10, 0, 0, false, "Skyborne Windsong Recall")
  end

  -- Dijkstra's algorithm
  local dist = { [src] = 0 }
  local prevEdge = {}
  local visited = {}

  while true do
    local u = nil
    local bestD = math_huge
    for nodeName, d in pairs(dist) do
      if not visited[nodeName] and d < bestD then
        bestD = d
        u = nodeName
      end
    end
    if not u or u == dst then
      break
    end
    visited[u] = true
    local neighbors = adj[u]
    if neighbors then
      for _, edge in ipairs(neighbors) do
        if not visited[edge.to] then
          local alt = bestD + edge.cost
          if alt < (dist[edge.to] or math_huge) then
            dist[edge.to] = alt
            prevEdge[edge.to] = edge
          end
        end
      end
    end
  end

  if not dist[dst] or dist[dst] == math_huge then
    return {
      totalSeconds = math_huge,
      effectiveCost = math_huge,
      hazardSeconds = 0,
      legs = {},
      mode = "dijkstra",
      reachable = false,
    }
  end

  -- Reconstruct path
  local revLegs = {}
  local cur = dst
  local totalSeconds = 0
  local totalHazard = 0
  while cur ~= src do
    local e = prevEdge[cur]
    if not e then
      break
    end
    table_insert(revLegs, {
      from = e.from,
      to = e.to,
      mode = e.mode,
      seconds = e.seconds,
      waitSeconds = e.waitSeconds,
      hazardSeconds = e.hazardSeconds,
      note = e.note,
      fromNode = e.fromNode,
      toNode = e.toNode,
      synthetic = e.synthetic,
      source = e.source,
    })
    totalSeconds = totalSeconds + e.seconds
    totalHazard = totalHazard + e.hazardSeconds
    cur = e.from
  end

  local legs = {}
  for i = #revLegs, 1, -1 do
    table_insert(legs, revLegs[i])
  end

  return {
    totalSeconds = totalSeconds,
    effectiveCost = dist[dst],
    hazardSeconds = totalHazard,
    legs = legs,
    mode = "dijkstra",
    reachable = true,
  }
end

function Travel:EstimateDirectWalkSeconds(fromPos, toPos, opts)
  if type(fromPos) ~= "table" or type(toPos) ~= "table" then
    return 0
  end
  local speedYps = Travel.BASE_RUN_SPEED_YPS * getSpeedFactor(opts)
  local sameMap = (fromPos.mapId == toPos.mapId) or (fromPos.mapId == nil) or (toPos.mapId == nil)
  if not sameMap then
    return 240 / math_max(1, getSpeedFactor(opts))
  end
  local dx, dy
  if fromPos.yardsX and toPos.yardsX then
    dx = toPos.yardsX - fromPos.yardsX
    dy = (toPos.yardsY or 0) - (fromPos.yardsY or 0)
  else
    local w = (opts and opts.zoneWidthYards) or Travel.DEFAULT_ZONE_WIDTH_YARDS
    local h = (opts and opts.zoneHeightYards) or Travel.DEFAULT_ZONE_HEIGHT_YARDS
    dx = ((toPos.x or 0) - (fromPos.x or 0)) * (w / 100)
    dy = ((toPos.y or 0) - (fromPos.y or 0)) * (h / 100)
  end
  local distYards = math_sqrt(dx * dx + dy * dy)
  return distYards / speedYps
end

local function hasPlace(p)
  if type(p) ~= "table" then
    return false
  end
  -- presence only (it runs for every pair of steps): Geo checks the values
  return (p.mapId ~= nil and p.x ~= nil and p.y ~= nil) or (p.worldMap ~= nil and p.wx ~= nil and p.wy ~= nil)
end

-- Seconds to get from one point to another, and how. Points are { mapId, x, y } (UiMap, percent) or carry a world
-- position { worldMap, wx, wy }; nil (nothing to estimate) when either has neither. Returns seconds, info with
--   info.mode = "walk" | "flight" | "hearthstone", info.walkSeconds (the straight walk, always computed),
--   for a flight info.fromNode / info.toNode (TaxiNodes ids), info.flightSeconds (all tickets, with their overhead),
--   info.enterSeconds / info.exitSeconds (the walks to and from the nodes).
-- It is min(walk, walk to a known flight node + flight + walk from a node). Walking speed comes from `playerState`
-- (the simulated state of a plan branch: mount, level, class, speedFactor), the flights from its knownFlightNodes.
-- Cheap per pair: the all-pairs flight table is built once per knownFlightNodes list (GetFlightContext) and each point
-- keeps its NEAR_FLIGHT_NODES nearest boarding / alighting nodes, so a pair costs one distance plus at most
-- NEAR_FLIGHT_NODES^2 additions. The nearest nodes are a heuristic: a farther node with a better route is missed.
-- Walking: yards / (BASE_RUN_SPEED_YPS * speed factor); different continents CROSS_CONTINENT_SECONDS (a boat or
-- zeppelin, no flight); a distance that cannot be told (two maps and no world frame) UNKNOWN_WALK_SECONDS / speed.
-- Hearthstone: only for a start point that carries `hearthPoint` ({ mapId, x, y }, the bind position) and a KNOWN ready
-- hearthstone (hearthCooldown = seconds left, <= 0; a missing cooldown is not ready): HEARTH_SECONDS plus the walk from the bind point. Nothing sets hearthPoint yet
-- (the client gives the bind zone's name only), so this is dormant.
function Travel:PointCost(fromPoint, toPoint, playerState, opts)
  if not (hasPlace(fromPoint) and hasPlace(toPoint)) then
    return nil
  end
  local state = type(playerState) == "table" and playerState or {}
  local speed = getSpeedFactor(state)
  local ctx = self:GetFlightContext(state)

  -- A plan asks for the same pair again and again (every beam node, every 2-opt pass): the answer is memoised per
  -- flight context (so per plan) and valid while both points and the walking speed are what they were, and only for
  -- settled answers (see the end of this function). Not for a start
  -- point with a hearthstone or custom zone sizes.
  local memoRow
  if fromPoint.hearthPoint == nil and opts == nil and state.zoneWidthYards == nil then
    memoRow = ctx.memo[fromPoint]
    local m = memoRow and memoRow[toPoint]
    if m and m.speed == speed and m.fm == fromPoint.mapId and m.fx == fromPoint.x and m.fy == fromPoint.y
      and m.tm == toPoint.mapId and m.tx == toPoint.x and m.ty == toPoint.y
      and m.fw == fromPoint.worldMap and m.fwx == fromPoint.wx and m.fwy == fromPoint.wy
      and m.tw == toPoint.worldMap and m.twx == toPoint.wx and m.twy == toPoint.wy then
      return m.seconds, m.info
    end
    if not memoRow then
      memoRow = setmetatable({}, { __mode = "k" })
      ctx.memo[fromPoint] = memoRow
    end
  end

  local walkRate = Travel.BASE_RUN_SPEED_YPS * speed
  local g = geo()
  local zoneOpts = type(opts) == "table" and opts or state
  local yards, why, final
  if g and g.DistanceYards then
    yards, why, final = g.DistanceYards(fromPoint, toPoint, zoneOpts)
  end
  local walkSeconds
  if yards then
    walkSeconds = yards / walkRate
  elseif why == "continent" then
    walkSeconds = Travel.CROSS_CONTINENT_SECONDS
  else
    walkSeconds = Travel.UNKNOWN_WALK_SECONDS / speed
  end
  local best = walkSeconds
  local info = { mode = "walk", walkSeconds = walkSeconds }

  local hearth = fromPoint.hearthPoint
  local hearthCd = tonumber(fromPoint.hearthCooldown)
  if g and g.DistanceYards and hasPlace(hearth) and hearthCd ~= nil and hearthCd <= 0 then
    local hy = g.DistanceYards(hearth, toPoint, zoneOpts)
    if hy then
      local total = Travel.HEARTH_SECONDS + hy / walkRate
      if total < best then
        best = total
        info = { mode = "hearthstone", walkSeconds = walkSeconds }
      end
    end
  end

  if ctx.usable and why ~= "continent" then
    local overhead = Travel.FLIGHT_OVERHEAD_SECONDS -- every flight costs at least one ticket's overhead
    local nearFrom = nearestNodes(ctx.nearBoard, ctx.board, fromPoint)
    local nearTo = nearestNodes(ctx.nearAlight, ctx.alight, toPoint)
    for _, a in ipairs(nearFrom) do
      local row = ctx.dist[a.node.id]
      local enter = a.yards / walkRate
      if row and enter + overhead < best then
        for _, b in ipairs(nearTo) do
          local exit = b.yards / walkRate
          if enter + exit + overhead >= best then
            break -- nearTo is sorted nearest first: no later node can beat the best either
          end
          local flight = row[b.node.id]
          if flight and b.node.id ~= a.node.id then
            local total = enter + flight + exit
            if total < best then
              best = total
              info = {
                mode = "flight",
                walkSeconds = walkSeconds,
                fromNode = a.node.id,
                toNode = b.node.id,
                flightSeconds = flight,
                enterSeconds = enter,
                exitSeconds = exit,
              }
            end
          end
        end
      end
    end
  end
  -- only a settled answer is kept: a cost from a fallback ("map" percent, or no distance at all) is recomputed while a
  -- world frame may still become available (Geo says final once nothing more can be learned)
  if memoRow and final == true then
    memoRow[toPoint] = {
      speed = speed,
      fm = fromPoint.mapId, fx = fromPoint.x, fy = fromPoint.y,
      tm = toPoint.mapId, tx = toPoint.x, ty = toPoint.y,
      fw = fromPoint.worldMap, fwx = fromPoint.wx, fwy = fromPoint.wy,
      tw = toPoint.worldMap, twx = toPoint.wx, twy = toPoint.wy,
      seconds = best,
      info = info,
    }
  end
  return best, info
end

return Travel
