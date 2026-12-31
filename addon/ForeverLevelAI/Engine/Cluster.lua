-- ForeverLevelAI Engine/Cluster.lua
-- 650-yard Spatial Hunt Hyperclustering with Shared-Creature Kill Deduplication
-- Merges overlapping quest objectives so shared mob targets count max(N_i / p_i)
-- instead of naive sum(N_i / p_i).
-- Clean-room GPL-3.0-or-later implementation (Strict WoW Lua 5.1).

local ADDON_NAME, ns = ...
ns = ns or {}
ns.Engine = ns.Engine or {}

local Sanitize = ns.Sanitize
local Cluster = {}
ns.Engine.Cluster = Cluster

local type = type
local pairs = pairs
local ipairs = ipairs
local math_sqrt = math.sqrt
local math_max = math.max
local table_insert = table.insert
local table_sort = table.sort

Cluster.DEFAULT_RADIUS_YARDS = 650
Cluster.DEFAULT_ZONE_WIDTH_YARDS = 3500
Cluster.DEFAULT_ZONE_HEIGHT_YARDS = 2333

local function toYardCoords(obj, zoneScales)
  local mapId = Sanitize.SafeNum(obj.mapId, 0)
  if obj.yardsX ~= nil and obj.yardsY ~= nil then
    return mapId, Sanitize.SafeNum(obj.yardsX, 0), Sanitize.SafeNum(obj.yardsY, 0)
  end
  local scale = zoneScales and zoneScales[mapId]
  local w = (scale and scale.width) or Cluster.DEFAULT_ZONE_WIDTH_YARDS
  local h = (scale and scale.height) or Cluster.DEFAULT_ZONE_HEIGHT_YARDS
  local x = Sanitize.SafeNum(obj.x, 50)
  local y = Sanitize.SafeNum(obj.y, 50)
  return mapId, (x / 100) * w, (y / 100) * h
end

local function distanceYards(a, b)
  if a.mapId ~= b.mapId then
    return math.huge
  end
  local dx = a.yx - b.yx
  local dy = a.yy - b.yy
  return math_sqrt(dx * dx + dy * dy)
end

function Cluster:BuildClusters(objectives, opts)
  if type(objectives) ~= "table" or #objectives == 0 then
    return {}
  end
  opts = opts or {}
  local radius = Sanitize.SafeNum(opts.radiusYards, Cluster.DEFAULT_RADIUS_YARDS)
  local zoneScales = opts.zoneScales
  local avgMobXp = Sanitize.SafeNum(opts.avgMobXp, 180)

  local items = {}
  for idx, obj in ipairs(objectives) do
    if type(obj) == "table" then
      local mapId, yx, yy = toYardCoords(obj, zoneScales)
      local count = Sanitize.SafeNum(obj.remaining or obj.count, 1)
      if count < 0 then count = 0 end
      local dropRate = Sanitize.SafeNum(obj.dropRate or obj.probability, 1.0)
      if dropRate <= 0 then dropRate = 0.05 end
      if dropRate > 1.0 then dropRate = 1.0 end
      table_insert(items, {
        index = idx,
        raw = obj,
        mapId = mapId,
        yx = yx,
        yy = yy,
        x = Sanitize.SafeNum(obj.x, 0),
        y = Sanitize.SafeNum(obj.y, 0),
        questId = obj.questId,
        questXp = Sanitize.SafeNum(obj.questXp, 0),
        targetId = obj.targetId,
        count = count,
        dropRate = dropRate,
        expectedKills = count / dropRate,
      })
    end
  end

  -- Connected components within radiusYards on the same mapId
  local n = #items
  local visited = {}
  local rawClusters = {}

  for i = 1, n do
    if not visited[i] then
      local comp = {}
      local queue = { i }
      visited[i] = true
      local head = 1
      while head <= #queue do
        local curIdx = queue[head]
        head = head + 1
        table_insert(comp, items[curIdx])
        for j = 1, n do
          if not visited[j] and distanceYards(items[curIdx], items[j]) <= radius then
            visited[j] = true
            table_insert(queue, j)
          end
        end
      end
      table_insert(rawClusters, comp)
    end
  end

  local clusters = {}
  for cIdx, comp in ipairs(rawClusters) do
    local sumYX, sumYY, sumX, sumY = 0, 0, 0, 0
    local mapId = comp[1].mapId
    local questSet = {}
    local questIds = {}
    local totalQuestXp = 0

    -- Deduplicate kills per targetId via max(N_i / p_i)
    local mobMaxKills = {}
    local untargetedKills = 0
    local naiveKills = 0
    local rawObjectives = {}

    for _, it in ipairs(comp) do
      sumYX = sumYX + it.yx
      sumYY = sumYY + it.yy
      sumX = sumX + it.x
      sumY = sumY + it.y
      table_insert(rawObjectives, it.raw)

      if it.questId and not questSet[it.questId] then
        questSet[it.questId] = true
        table_insert(questIds, it.questId)
        totalQuestXp = totalQuestXp + it.questXp
      end

      naiveKills = naiveKills + it.expectedKills
      if it.targetId ~= nil then
        local prev = mobMaxKills[it.targetId] or 0
        if it.expectedKills > prev then
          mobMaxKills[it.targetId] = it.expectedKills
        end
      else
        untargetedKills = untargetedKills + it.expectedKills
      end
    end

    table_sort(questIds)

    local dedupKills = untargetedKills
    for _, reqKills in pairs(mobMaxKills) do
      dedupKills = dedupKills + reqKills
    end

    local savedKills = math_max(0, naiveKills - dedupKills)
    local synergyRatio = (dedupKills > 0) and (naiveKills / dedupKills) or 1.0
    local count = #comp

    table_insert(clusters, {
      id = "cluster_" .. tostring(mapId) .. "_" .. tostring(cIdx),
      mapId = mapId,
      centroid = {
        yardsX = sumYX / count,
        yardsY = sumYY / count,
        x = sumX / count,
        y = sumY / count,
      },
      radiusYards = radius,
      questIds = questIds,
      objectives = rawObjectives,
      mobRequirements = mobMaxKills,
      expectedKills = dedupKills,
      naiveKills = naiveKills,
      savedKills = savedKills,
      synergyRatio = synergyRatio,
      totalQuestXp = totalQuestXp,
      totalMobXp = dedupKills * avgMobXp,
    })
  end

  table_sort(clusters, function(a, b)
    if a.mapId ~= b.mapId then
      return a.mapId < b.mapId
    end
    local qa = a.questIds[1] or 0
    local qb = b.questIds[1] or 0
    return qa < qb
  end)

  return clusters
end

return Cluster
