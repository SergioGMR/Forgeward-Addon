-- Forever Leveling AI - Real data first (Lua 5.1)
-- The compendium mixes records ingested from an upstream file with a synthetic seed (placeholders with invented ids
-- and numbers) and templated records. A planner must not offer a placeholder for a place that real data already
-- covers, but it must not throw the whole seed away either: the evidence has to be like-for-like. The same rule
-- lives in TypeScript (packages/shared-schema/src/real-first.ts); both are pinned by the SAME case table,
-- packages/shared-schema/test/fixtures/real-first-cases.json.
--
-- Definitions
--   * PLACEHOLDER: a record flagged `synthetic` or `template` (the ETL stamps `synthetic` on every record that is not
--     sourced, in every table; `template` on generated quests, boss loot and bosses).
--   * LEVEL BAND: floor((level - 1) / 5) (1-5, 6-10, 11-15, ...).
--   * A value is KNOWN when it is a finite number; nil, NaN and infinity are unknown.
--
-- Rule 1, lists and search (Prefer): a placeholder is EXCLUDED only when a real record of the reference pool has the
-- SAME zone id AND the SAME level band, both values known on both sides. Real records without a known zone or level
-- are no evidence. A placeholder with an unknown zone or level is never excluded (a band alone never excludes). A
-- kind that has no zone (items, dungeons): call it without opts.zone and nothing is ever excluded. Real records are
-- never dropped; the order is kept; the input is not modified.
--
-- Exemption (task 2.7): a quest of a dungeon (listed in some dungeon's questIds, or flagged isDungeon) and a quest of a
-- class chain (a class quest row points at it) is never excluded by rule 1: an open-world quest does not replace it.
-- The prerequisites of an exempt quest are exempt too (ExemptClosure: the transitive closure over prereqAll, prereqAny
-- and breadcrumbs): a dungeon's key chain is part of the dungeon. The caller says which records are exempt (opts.exempt
-- in Prefer, the fifth argument of Covered). The exemption only protects: real records of any kind still count as
-- evidence.
--
-- Rule 2, the children of ONE parent (PreferSiblings), used for a dungeon's quests: the placeholders of the parent
-- are excluded only when a real record is linked to the SAME parent (it is in the parent's own list). A parent with
-- no real child keeps all its placeholders, marked.
--
-- Today's committed data: sourced quests carry no dungeon link (no dungeon lists a sourced quest; their isDungeon,
-- set from the quest type, links them to no dungeon), so no dungeon quest is excluded; items carry no zone and there
-- is no real dungeon, so neither is ever excluded; only quest lists exclude. Measured on the committed data: of 67
-- placeholder quests, 23 have a zone id and 11 are covered by a real quest of the same zone and band; all 11 are exempt
-- (3 dungeon quests, 6 class-chain quests, and 2 prerequisites of the dungeon quests: the Dalaran key chain 90302 and
-- 90303), so none is excluded and all 67 survive in lists and search; all 47 placeholder quests linked to a dungeon
-- survive (no dungeon has a real quest).
local ADDON_NAME, ns = ...
ns = ns or {}

local RealFirst = {}
ns.RealFirst = RealFirst

local type = type
local ipairs = ipairs
local pcall = pcall
local math_floor = math.floor
local math_max = math.max
local math_huge = math.huge

RealFirst.LEVEL_BAND_SIZE = 5

local function isSecret(v)
  local check = _G.issecretvalue
  if type(check) == "function" then
    local ok, res = pcall(check, v)
    if ok and res then
      return true
    end
  end
  return false
end

-- Band index of a level: 1-5 -> 0, 6-10 -> 1, ... A level below 1 is clamped to band 0.
function RealFirst.LevelBand(level)
  return math_floor((math_max(1, level) - 1) / RealFirst.LEVEL_BAND_SIZE)
end

-- True for a record flagged synthetic or template.
function RealFirst.IsPlaceholder(rec)
  if type(rec) ~= "table" or isSecret(rec) then
    return false
  end
  return rec.synthetic == true or rec.template == true
end

-- fn(rec) as a known (finite) number, else nil.
local function known(fn, rec)
  if type(fn) ~= "function" then
    return nil
  end
  local ok, v = pcall(fn, rec)
  if ok and type(v) == "number" and v == v and v ~= math_huge and v ~= -math_huge then
    return v
  end
  return nil
end

local function key(zone, level)
  return zone .. ":" .. RealFirst.LevelBand(level)
end

-- The evidence the real records of `pool` give: the set of their (zone, band) pairs.
function RealFirst.Evidence(pool, levelFn, zoneFn)
  local pairsSeen = {}
  if type(pool) ~= "table" then
    return pairsSeen
  end
  for _, rec in ipairs(pool) do
    if type(rec) == "table" and not RealFirst.IsPlaceholder(rec) then
      local zone, level = known(zoneFn, rec), known(levelFn, rec)
      if zone and level then
        pairsSeen[key(zone, level)] = true
      end
    end
  end
  return pairsSeen
end

-- True when `rec` is a placeholder that real data of the same zone and band covers: it must be left out. exemptFn(rec)
-- (optional) true protects the record: a dungeon quest or a class-chain quest is never covered.
function RealFirst.Covered(evidence, rec, levelFn, zoneFn, exemptFn)
  if not RealFirst.IsPlaceholder(rec) then
    return false
  end
  if type(exemptFn) == "function" then
    local ok, exempt = pcall(exemptFn, rec)
    if ok and exempt == true then
      return false
    end
  end
  local zone, level = known(zoneFn, rec), known(levelFn, rec)
  return zone ~= nil and level ~= nil and evidence[key(zone, level)] == true
end

-- ExemptClosure(quests, seeds): the set { [id] = true } of the seed ids and everything they need: the transitive closure
-- over prereqAll, prereqAny and breadcrumbs of the records of `quests` (a list). Only prerequisites are followed; a cycle
-- ends when no new id turns up; an id that no record holds stays in the set but cannot be followed.
function RealFirst.ExemptClosure(quests, seeds)
  local byId, exempt, pending = {}, {}, {}
  if type(quests) == "table" then
    for _, q in ipairs(quests) do
      if type(q) == "table" and type(q.id) == "number" then
        byId[q.id] = q
      end
    end
  end
  local function add(id)
    if type(id) == "number" and not exempt[id] then
      exempt[id] = true
      pending[#pending + 1] = id
    end
  end
  if type(seeds) == "table" then
    for _, id in ipairs(seeds) do
      add(id)
    end
  end
  while #pending > 0 do
    local id = pending[#pending]
    pending[#pending] = nil
    local q = byId[id]
    if q then
      for _, field in ipairs({ "prereqAll", "prereqAny", "breadcrumbs" }) do
        if type(q[field]) == "table" then
          for _, p in ipairs(q[field]) do
            add(p)
          end
        end
      end
    end
  end
  return exempt
end

-- Prefer(candidates, opts): the candidates without the placeholders that real data covers, and (second result) the
-- list of the excluded records. opts.level(rec) / opts.zone(rec) give a record's level and zone id (or nil);
-- without opts.zone nothing is excluded. opts.reference is the pool that says whether real data exists (default:
-- the candidates themselves). opts.exempt(rec) true keeps a record whatever the evidence says.
function RealFirst.Prefer(candidates, opts)
  local kept, excluded = {}, {}
  if type(candidates) ~= "table" then
    return kept, excluded
  end
  opts = type(opts) == "table" and opts or {}
  local evidence = {}
  if type(opts.zone) == "function" then
    evidence = RealFirst.Evidence(type(opts.reference) == "table" and opts.reference or candidates, opts.level, opts.zone)
  end
  for _, rec in ipairs(candidates) do
    if type(rec) == "table" then
      if type(opts.zone) == "function" and RealFirst.Covered(evidence, rec, opts.level, opts.zone, opts.exempt) then
        excluded[#excluded + 1] = rec
      else
        kept[#kept + 1] = rec
      end
    end
  end
  return kept, excluded
end

-- PreferSiblings(children): the children of one parent, without its placeholders when it has a real child. Second
-- result: the excluded records.
function RealFirst.PreferSiblings(children)
  local kept, excluded = {}, {}
  if type(children) ~= "table" then
    return kept, excluded
  end
  local hasReal = false
  for _, rec in ipairs(children) do
    if type(rec) == "table" and not RealFirst.IsPlaceholder(rec) then
      hasReal = true
    end
  end
  for _, rec in ipairs(children) do
    if type(rec) == "table" then
      if hasReal and RealFirst.IsPlaceholder(rec) then
        excluded[#excluded + 1] = rec
      else
        kept[#kept + 1] = rec
      end
    end
  end
  return kept, excluded
end

return RealFirst
