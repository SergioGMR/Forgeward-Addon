-- Forever Leveling AI - Exact map from world coordinates (Lua 5.1)
-- A quest point is { mapId, x, y, worldMap, wx, wy }: the ETL's best UiMap guess with its map percent
-- (x, y in 0..100), plus the raw world position it was derived from. UiMap rectangles overlap near their
-- borders and say nothing about zone membership, so the ETL's guess can be a neighbouring frame; the client is
-- asked to convert the world position instead, in this order:
--   1. GetMapPosFromWorldPos(worldMap, position) WITHOUT an override: the client names the map itself. The answer
--      is accepted only for a real zone: id >= 1, position inside 0..1, and C_Map.GetMapInfo(id).mapType one of
--      Enum.UIMapType Zone / Dungeon / Micro (a continent or world answer says nothing about the zone). When the
--      type cannot be checked (Enum.UIMapType, GetMapInfo or its mapType is missing) the answer is accepted only if
--      it equals the stored mapId; with no stored mapId it is rejected.
--   2. The same call with the stored mapId as the override. A client answers on the override map itself, so this
--      only re-derives the stored point (more precisely than the ETL's one decimal) and checks it lies inside 0..1.
--   3. The stored mapId / x / y.
-- When the API is missing or answers nothing usable, the stored point is used.
--
-- Axis convention (the ETL's, packages/etl/src/sources/forever-db.ts worldToUiMapCoord): `wx` is the world X
-- axis (north) and `wy` the world Y axis (west), in yards, and `worldMap` is the continent / instance Map id.
-- The ETL computes  x% = (wy - left) / (right - left)  and  y% = (wx - top) / (bottom - top)  on a UiMap
-- rectangle, so the horizontal map axis is the world Y axis. C_Map.GetMapPosFromWorldPos takes a
-- Vector2D(x = world X, y = world Y) and returns the position as a Vector2D (x horizontal, y vertical, 0..1).
-- UNVERIFIED on 1.60.1: that the client takes (wx, wy) in this order and honours the override map.
local ADDON_NAME, ns = ...
ns = ns or {}

local Geo = {}
ns.Geo = Geo

local type = type
local tonumber = tonumber
local pcall = pcall
local math_huge = math.huge
local math_sqrt = math.sqrt
local setmetatable = setmetatable

local function isSecret(v)
  local check = _G.issecretvalue
  if type(check) == "function" then
    local ok, res = pcall(check, v)
    if ok and res then
      return true
    end
  end
  local checkTbl = _G.issecrettable
  if type(checkTbl) == "function" and type(v) == "table" then
    local ok, res = pcall(checkTbl, v)
    if ok and res then
      return true
    end
  end
  return false
end

local num

-- Enum.UIMapType values that are an actual zone (not Cosmic / World / Continent / Orphan), or nil without the enum.
local function zoneTypes()
  local enum = _G.Enum
  enum = type(enum) == "table" and enum.UIMapType or nil
  if type(enum) ~= "table" or isSecret(enum) then
    return nil
  end
  local zone, dungeon, micro = enum.Zone, enum.Dungeon, enum.Micro
  if type(zone) ~= "number" or type(dungeon) ~= "number" or type(micro) ~= "number" then
    return nil
  end
  return { [zone] = true, [dungeon] = true, [micro] = true }
end

-- true when map `id` is a zone / dungeon / micro map, false when it is something else, nil when it cannot be told.
local function isZoneMap(id)
  local types = zoneTypes()
  local api = _G.C_Map
  if not types or type(api) ~= "table" or type(api.GetMapInfo) ~= "function" then
    return nil
  end
  local ok, info = pcall(api.GetMapInfo, id)
  if not ok or isSecret(info) or type(info) ~= "table" then
    return nil
  end
  local mapType = num(info.mapType)
  if mapType == nil then
    return nil
  end
  return types[mapType] == true
end

-- A finite number (never a secret, NaN or infinity).
function num(v)
  if isSecret(v) then
    return nil
  end
  local n = tonumber(v)
  if n == nil or n ~= n or n == math_huge or n == -math_huge then
    return nil
  end
  return n
end

local function readXY(pos)
  if isSecret(pos) or type(pos) ~= "table" then
    return nil, nil
  end
  if type(pos.GetXY) == "function" then
    local ok, x, y = pcall(pos.GetXY, pos)
    if ok then
      return num(x), num(y)
    end
    return nil, nil
  end
  return num(pos.x), num(pos.y)
end

-- Returns { mapId, x, y, resolved } with x, y in 0..100: resolved = true when the client converted the world
-- position, false when the stored point is returned; nil when the point has no usable map and position.
function Geo.ResolvePoint(point)
  if isSecret(point) or type(point) ~= "table" then
    return nil
  end
  local mapId, sx, sy = num(point.mapId), num(point.x), num(point.y)
  local worldMap, wx, wy = num(point.worldMap), num(point.wx), num(point.wy)

  if worldMap and wx and wy then
    local api = _G.C_Map
    local newVector = _G.CreateVector2D
    if type(api) == "table" and type(api.GetMapPosFromWorldPos) == "function" and type(newVector) == "function" then
      local okVec, vec = pcall(newVector, wx, wy)
      if okVec and type(vec) == "table" and not isSecret(vec) then
        -- one conversion: (id, x, y) in 0..100 when the client's answer is inside the map, else nil
        local function convert(override)
          local ok, uiMapId, pos
          if override then
            ok, uiMapId, pos = pcall(api.GetMapPosFromWorldPos, worldMap, vec, override)
          else
            ok, uiMapId, pos = pcall(api.GetMapPosFromWorldPos, worldMap, vec)
          end
          if not ok then
            return nil
          end
          local id = num(uiMapId)
          local px, py = readXY(pos)
          if id and id >= 1 and px and py and px >= 0 and px <= 1 and py >= 0 and py <= 1 then
            return id, px * 100, py * 100
          end
          return nil
        end

        -- 1. the client names the map itself: accepted for a zone, or (type unknown) when it is the stored map
        local id, x, y = convert(nil)
        if id then
          local zone = isZoneMap(id)
          if zone == true or (zone == nil and mapId ~= nil and id == mapId) then
            return { mapId = id, x = x, y = y, resolved = true }
          end
        end
        -- 2. the stored map as the override
        if mapId then
          id, x, y = convert(mapId)
          if id then
            return { mapId = id, x = x, y = y, resolved = true }
          end
        end
      end
    end
  end

  if mapId and sx and sy then
    return { mapId = mapId, x = sx, y = sy, resolved = false }
  end
  return nil
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Distances in yards (unit 3E). A point is { mapId, x, y } (UiMap, percent 0..100) or carries its world position
-- { worldMap, wx, wy } (yards; see the axis convention above).
--
-- WorldPosition(point) puts a point in a continent frame { continent, x, y } (yards), in this order:
--   1. the point's own worldMap / wx / wy;
--   2. C_Map.GetWorldPosFromMapPos(mapId, Vector2D(x / 100, y / 100)) -> continentID, Vector2D (the retail API;
--      UNVERIFIED on 1.60.1);
--   3. a frame derived from the VERIFIED GetMapPosFromWorldPos with the map as the override: two probe positions give
--      the world rectangle the map covers (position is linear in the world position), probed on the instance that
--      answers (the point's worldMap, then 0, then 1). The derived frame is only trusted when it is finite and its
--      size is plausible (50 .. 100000 yards).
-- "continent" is the INSTANCE id on every path (worldMap, the continentID of GetWorldPosFromMapPos, the probed
-- instance): points that took different paths still compare.
-- nil when none of them works. The answer is cached per point table (and per map for the derived frame).
--
-- DistanceYards(a, b, opts) -> yards, "world" | "map", or nil, "continent" | "unknown":
--   * both points in one continent frame: the straight world distance ("world");
--   * different continent frames: nil, "continent" (no walk connects them);
--   * no frame for one of them but the same UiMap: percent times the zone size, opts.zoneWidthYards / zoneHeightYards
--     (default 3500 x 2333) ("map");
--   * otherwise nil, "unknown".
Geo.DEFAULT_ZONE_WIDTH_YARDS = 3500
Geo.DEFAULT_ZONE_HEIGHT_YARDS = 2333

local PROBE_YARDS = 1000
local MIN_FRAME_YARDS, MAX_FRAME_YARDS = 50, 100000

local worldCache = setmetatable({}, { __mode = "k" })
local frameCache = {}

local function absNum(n)
  if n < 0 then
    return -n
  end
  return n
end

-- { continent, top, left, height, width } for a UiMap (world X = top + y% * height, world Y = left + x% * width), or nil.
-- continent is the INSTANCE id, the same numbering as the worldMap of a quest point and the continentID that
-- GetWorldPosFromMapPos answers with (0 Eastern Kingdoms, 1 Kalimdor), so a derived frame compares with the other paths.
-- Which instance a map is on:
--   * KNOWN (the point's own worldMap, or the continentID the API once gave for this map): only that instance is
--     probed, never another;
--   * UNKNOWN: every instance of INSTANCE_CANDIDATES (0, 1) is probed. The client is expected to answer an override
--     map only on its own instance; when exactly one answers, that is the map's. When more than one answers (a client
--     that ignores the instance) the map's continent cannot be told: no frame (AMBIGUOUS, cached for good, so
--     DistanceYards falls back to the same-map percent or the unknown walk).
-- A probe that gets no answer at all is retried by later calls (the rectangle may not be there yet) and given up on
-- after MAX_FRAME_FAILURES attempts (counted separately for known and unknown instances).
local INSTANCE_CANDIDATES = { 0, 1 }
local MAX_FRAME_FAILURES = 3
local frameFailures = {} -- [mapId] = attempts without an answer, unknown instance
local frameFailuresKnown = {} -- the same with a known instance
local frameAmbiguous = {}
local mapInstance = {} -- [mapId] = instance learned from the API, a point's worldMap or a full world point
local apiFailures = {} -- [mapId] = GetWorldPosFromMapPos attempts that gave nothing usable
local MAX_API_FAILURES = 3

local function probeFrame(mapId, instance)
  local api = _G.C_Map
  local newVector = _G.CreateVector2D
  local function probe(wx, wy)
    local okVec, vec = pcall(newVector, wx, wy)
    if not okVec or type(vec) ~= "table" or isSecret(vec) then
      return nil
    end
    local ok, _, pos = pcall(api.GetMapPosFromWorldPos, instance, vec, mapId)
    if not ok then
      return nil
    end
    return readXY(pos)
  end
  local px0, py0 = probe(0, 0)
  local px1, py1 = probe(PROBE_YARDS, PROBE_YARDS)
  if px0 and py0 and px1 and py1 and px1 ~= px0 and py1 ~= py0 then
    local width = PROBE_YARDS / (px1 - px0)
    local height = PROBE_YARDS / (py1 - py0)
    if absNum(width) >= MIN_FRAME_YARDS and absNum(width) <= MAX_FRAME_YARDS
      and absNum(height) >= MIN_FRAME_YARDS and absNum(height) <= MAX_FRAME_YARDS then
      return { continent = instance, top = -py0 * height, left = -px0 * width, height = height, width = width }
    end
  end
  return nil
end

local function deriveFrame(mapId, hint)
  local cached = frameCache[mapId]
  if cached then
    return cached
  end
  local api = _G.C_Map
  if type(api) ~= "table" or type(api.GetMapPosFromWorldPos) ~= "function" or type(_G.CreateVector2D) ~= "function" then
    return nil
  end
  local known = hint or mapInstance[mapId]
  local frame = nil
  if known then
    if (frameFailuresKnown[mapId] or 0) >= MAX_FRAME_FAILURES then
      return nil
    end
    frame = probeFrame(mapId, known)
    if not frame then
      frameFailuresKnown[mapId] = (frameFailuresKnown[mapId] or 0) + 1
    end
  else
    if frameAmbiguous[mapId] or (frameFailures[mapId] or 0) >= MAX_FRAME_FAILURES then
      return nil
    end
    local answered = 0
    for _, instance in ipairs(INSTANCE_CANDIDATES) do
      local candidate = probeFrame(mapId, instance)
      if candidate then
        answered = answered + 1
        frame = candidate
      end
    end
    if answered > 1 then
      frameAmbiguous[mapId] = true
      return nil
    elseif answered == 0 then
      frameFailures[mapId] = (frameFailures[mapId] or 0) + 1
    end
  end
  if frame then
    frameCache[mapId] = frame
  end
  return frame
end

-- true when nothing more can be learned about a map's world position: the API has been tried MAX_API_FAILURES times (or
-- does not exist) and the frame is settled (ambiguous, attempts used up, or the probe API is missing). Answers are
-- then fallbacks for good, so callers may skip the work and cache them.
local function isTerminal(mapId)
  local api = _G.C_Map
  if type(api) == "table" and type(api.GetWorldPosFromMapPos) == "function" and (apiFailures[mapId] or 0) < MAX_API_FAILURES then
    return false
  end
  if frameCache[mapId] then
    return false -- a frame exists: the point is not a failure
  end
  if type(api) ~= "table" or type(api.GetMapPosFromWorldPos) ~= "function" or type(_G.CreateVector2D) ~= "function" then
    return true
  end
  if mapInstance[mapId] then
    return (frameFailuresKnown[mapId] or 0) >= MAX_FRAME_FAILURES
  end
  return frameAmbiguous[mapId] == true or (frameFailures[mapId] or 0) >= MAX_FRAME_FAILURES
end

local function computeWorldPosition(point)
  local worldMap, wx, wy = num(point.worldMap), num(point.wx), num(point.wy)
  if worldMap and wx and wy then
    -- a full world point also tells which instance its UiMap is on
    local ownMap = num(point.mapId)
    if ownMap then
      mapInstance[ownMap] = worldMap
    end
    return { continent = worldMap, x = wx, y = wy }
  end
  local mapId, x, y = num(point.mapId), num(point.x), num(point.y)
  if not (mapId and x and y) then
    return nil
  end
  local api = _G.C_Map
  local newVector = _G.CreateVector2D
  if type(api) == "table" and type(api.GetWorldPosFromMapPos) == "function" and type(newVector) == "function"
    and (apiFailures[mapId] or 0) < MAX_API_FAILURES then
    local okVec, vec = pcall(newVector, x / 100, y / 100)
    if okVec and type(vec) == "table" and not isSecret(vec) then
      local ok, continent, pos = pcall(api.GetWorldPosFromMapPos, mapId, vec)
      local c = ok and num(continent) or nil
      local px, py = readXY(pos)
      if c and px and py then
        mapInstance[mapId] = c
        return { continent = c, x = px, y = py }
      end
      apiFailures[mapId] = (apiFailures[mapId] or 0) + 1
    end
  end
  if worldMap then
    mapInstance[mapId] = worldMap
  end
  local frame = deriveFrame(mapId, worldMap)
  if frame then
    return { continent = frame.continent, x = frame.top + (y / 100) * frame.height, y = frame.left + (x / 100) * frame.width }
  end
  return nil
end

function Geo.WorldPosition(point)
  if type(point) ~= "table" then
    return nil
  end
  -- the hot path of a plan (every pair of steps asks twice): a point already answered skips the secret checks, which
  -- pcall; only a table this module has accepted before gets here
  local entry = worldCache[point]
  local mapId, x, y, wx, wy = point.mapId, point.x, point.y, point.wx, point.wy
  if entry and entry.mapId == mapId and entry.x == x and entry.y == y and entry.wx == wx and entry.wy == wy then
    return entry.pos
  end
  -- a map that is terminal (nothing left to try) answers nil at once; a point that names its instance gets to
  -- computeWorldPosition first when that is news
  if wx == nil and mapId ~= nil and (point.worldMap == nil or mapInstance[mapId] == point.worldMap) and isTerminal(mapId) then
    return nil
  end
  if isSecret(point) then
    return nil
  end
  local pos = computeWorldPosition(point)
  -- a failure is not cached per point: the frame may exist on a later call (deriveFrame bounds the retries)
  if pos then
    worldCache[point] = { mapId = mapId, x = x, y = y, wx = wx, wy = wy, pos = pos }
  end
  return pos
end

-- The third value, final, says whether the answer can change: true for a world or continent answer, and for a fallback
-- when neither point can ever get a world position (their maps are terminal, or they have no map).
local function pointIsFinal(p, world)
  if world then
    return true
  end
  if type(p) ~= "table" then
    return true
  end
  local mapId = p.mapId
  return mapId == nil or isTerminal(mapId)
end

function Geo.DistanceYards(a, b, opts)
  local wa, wb = Geo.WorldPosition(a), Geo.WorldPosition(b)
  if wa and wb then
    if wa.continent ~= wb.continent then
      return nil, "continent", true
    end
    local dx, dy = wb.x - wa.x, wb.y - wa.y
    return math_sqrt(dx * dx + dy * dy), "world", true
  end
  local final = pointIsFinal(a, wa) and pointIsFinal(b, wb)
  if type(a) == "table" and type(b) == "table" and not isSecret(a) and not isSecret(b) then
    local ma, mb = num(a.mapId), num(b.mapId)
    local ax, ay, bx, by = num(a.x), num(a.y), num(b.x), num(b.y)
    if ma and ma == mb and ax and ay and bx and by then
      local w = num(type(opts) == "table" and opts.zoneWidthYards) or Geo.DEFAULT_ZONE_WIDTH_YARDS
      local h = num(type(opts) == "table" and opts.zoneHeightYards) or Geo.DEFAULT_ZONE_HEIGHT_YARDS
      local dx, dy = (bx - ax) * (w / 100), (by - ay) * (h / 100)
      return math_sqrt(dx * dx + dy * dy), "map", final
    end
  end
  return nil, "unknown", final
end
