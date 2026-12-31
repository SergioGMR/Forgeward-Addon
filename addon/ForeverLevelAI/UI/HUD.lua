-- Forgeward - Compact Progression HUD Overlay (Lua 5.1)
-- 328 px wide panel after the design mockup (Main.dc.html): header (title, preset pill, lock), XP/h and the time to the next
-- level with an XP bar, the card of the current step (kind, title, NPC and zone, objectives, three buttons), the "next" list
-- with distance or minutes, and the coach-suggestion footer. Height follows the content.
-- Every visual goes through UI/Skin.lua. Combat: the two SecureActionButtonTemplate buttons (use item, target) and every
-- frame that contains them are never resized, anchored, shown or hidden in combat: those changes are queued
-- (_pendingFrame, _pendingSecure) and applied on PLAYER_REGEN_ENABLED. Text-only updates (distances, XP, the objective
-- ticks) are fine in combat and run as they come.
local ADDON_NAME, ns = ...
ns = ns or {}
ns.UI = ns.UI or {}

local format = string.format

local HUD = {
  _initialized = false,
  _locked = false,
  _visibleSteps = 3,
  _alpha = 1.0,
  _normalAlpha = 1.0,
  _combatAlpha = 0.35,
  _steps = {},
  _progressRatio = 0,
  _xph = nil,
  _eta = nil,
  _cur = nil,
  _max = nil,
  _pendingSecure = {},
  _pendingFrame = {}, -- lock, layout, visible, placement, dragStop, refresh: held back while in combat
  _wantShown = nil,
  _scale = 1,
  _point = nil, -- the saved place ({ point, relativePoint, x, y }); nil is the default one
  _dragging = false,
  _nextRows = {},
  _offRoute = {}, -- the accepted quests the plan left out (Route:Push hands them over: HUD:SetOffRoute)
  _offExpanded = false, -- the "off the route" section starts collapsed
  _offSelected = nil, -- the id of the entry the arrow and the map pin point at
  _offRows = {},
  _offHeader = nil,
  _objectives = {},
  _lastPreset = nil,
  frame = nil,
  questItemBtn = nil,
  targetBtn = nil,
  whyBtn = nil,
  skipBtn = nil,
  whyPanel = nil,
  stepLines = {},
}

------------------------------------------------------------------------------------------------------------------
-- Layout constants (mockup values)
------------------------------------------------------------------------------------------------------------------

local WIDTH = 328
local PAD_X, PAD_Y, GAP = 16, 14, 14
local INNER_W = WIDTH - 2 * PAD_X
local CARD_PAD = 12
local CARD_INNER_W = INNER_W - 2 * CARD_PAD
local HEADER_H = 26
local STATS_H = 38 -- label (14) + value (24)
local BAR_GAP, BAR_H = 10, 6
local BTN_H = 28
local SKIP_W, SKIP_H, SKIP_GAP, WAIT_W = 48, 14, 6, 79
local MAX_OBJECTIVES = 4
local OBJ_ROW_H = 18
local NOTE_H = 28 -- the "objective location unknown" note: two lines of 11 px text
local MAX_NEXT = 5
local MAX_OFF = 6 -- rows of the "accepted, off the route" section (its header counts them all)
local MAX_OFF_STORED = 40
local OFF_HEAD_H = 18
local OFF_ROW_H = 34 -- title and distance on one line, the reason under it
local OFF_ROW_GAP = 2
local NEXT_ROW_H = 20
local NEXT_LABEL_H, NEXT_LABEL_GAP = 12, 6
local FOOTER_H = 22
local HERE_YARDS = 30
local UPDATE_INTERVAL = 1 -- seconds between distance refreshes
local OBJ_COUNT_W = 44
local OBJ_TEXT_W = CARD_INNER_W - 14 - 8 - OBJ_COUNT_W - 4
local NEXT_IDX_W, NEXT_DIST_W = 14, 64
local NEXT_TEXT_W = INNER_W - NEXT_IDX_W - 8 - NEXT_DIST_W - 8
local BTN_W = { 86, 86, 88 } -- 272 with two 6 px gaps
local BTN_GAP = 6
local BULLET = " \194\183 " -- " · " (UTF-8)
local DEFAULT_POINT = { point = "TOPRIGHT", relativePoint = "TOPRIGHT", x = -32, y = -180 }

local function L(key, fallback)
  if type(ns.L) == "table" and ns.L[key] ~= nil then
    return ns.L[key]
  end
  return fallback or key
end

------------------------------------------------------------------------------------------------------------------
-- Safe readers (secret values never get compared, concatenated or converted)
------------------------------------------------------------------------------------------------------------------

local function isSecret(v)
  local check = _G.issecretvalue
  if type(check) == "function" then
    local ok, res = pcall(check, v)
    if ok and res then return true end
  end
  return false
end

local function isSecretTable(v)
  local check = _G.issecrettable
  if type(check) == "function" and type(v) == "table" then
    local ok, res = pcall(check, v)
    if ok and res then return true end
  end
  return false
end

-- A finite plain number, else nil.
local function plainNumber(v)
  if isSecret(v) or type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return nil end
  return v
end

local function plainString(v)
  if isSecret(v) or type(v) ~= "string" then return nil end
  return v
end

local function readUnitNumber(fnName, ...)
  local fn = _G[fnName]
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn, ...)
  if not ok then return nil end
  return plainNumber(v)
end

local function setFrameAlpha(frame, alpha)
  if not frame then return end
  if frame.SetAlpha then
    frame:SetAlpha(alpha)
  else
    frame._alpha = alpha
  end
end

-- "1h 25m" / "25m 24s": the plain progress line (HUD:GetProgressText).
local function formatEta(seconds)
  local s = tonumber(seconds)
  if not s or s < 0 then return "--" end
  local mins = math.floor(s / 60)
  local hrs = math.floor(mins / 60)
  local remMin = mins - (hrs * 60)
  if hrs > 0 then
    return format(L("FMT_PROG_HM", "%dh %dm"), hrs, remMin)
  end
  return format(L("FMT_PROG_MS", "%dm %ds"), remMin, math.floor(s - mins * 60))
end

local function sanitizeTargetName(name)
  if issecretvalue and issecretvalue(name) then return nil end
  if type(name) ~= "string" then return nil end
  local clean = gsub(name, "[\r\n]", "")
  clean = strtrim(clean)
  if clean == "" then return nil end
  return clean
end

-- A secure button with nothing to act on (no quest item, no target) is hidden and disabled; one with data is shown and
-- enabled. No script is involved. Out of combat only (callers: _layoutSecureButtons and the apply functions: Show and Hide
-- of a protected frame are blocked in combat, so the apply functions are queued like every other secure change).
local function setButtonActive(btn, active)
  if not btn then return end
  setFrameAlpha(btn, 1)
  if active then
    if btn.Enable then btn:Enable() end
    if btn.Show then btn:Show() end
  else
    if btn.Disable then btn:Disable() end
    if btn.Hide then btn:Hide() end
  end
end

local function inCombat()
  return InCombatLockdown and InCombatLockdown() and true or false
end

local function getDbStore()
  if ns.V5 and ns.V5.CharacterLayout then
    local db=ns.V5.CharacterLayout()
    if db then return db.hud end
  end
  if type(ForeverLevelAIDB) == "table" then
    ForeverLevelAIDB.hud = ForeverLevelAIDB.hud or {}
    return ForeverLevelAIDB.hud
  end
  return nil
end

------------------------------------------------------------------------------------------------------------------
-- Placement: where a movable frame (the HUD, the arrow) stands, how big it is, and how both are saved (ns.UI.Placement,
-- shared with UI/Arrow.lua). Saved in ForeverLevelAIDB.ui.<key> as { point, relativePoint, x, y, scale } relative to
-- UIParent. Whatever comes out of the saved variables is validated before it touches a frame: a known anchor point, finite
-- offsets of a sane size, a scale inside MIN_SCALE..MAX_SCALE; anything else falls back to the default.
------------------------------------------------------------------------------------------------------------------

local Placement = {
  MIN_SCALE = 0.6,
  MAX_SCALE = 1.6,
  MAX_OFFSET = 10000, -- far beyond any screen: a larger saved offset is corrupt data, not a place
  ANCHORS = {
    TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true,
    RIGHT = true, BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true,
  },
}
ns.UI.Placement = Placement

-- A scale a user typed (a number or a numeric string) inside MIN_SCALE..MAX_SCALE, else nil.
function Placement.Scale(value)
  if type(value) == "string" then value = tonumber(value) end
  local n = plainNumber(value)
  if n == nil or n < Placement.MIN_SCALE or n > Placement.MAX_SCALE then return nil end
  return n
end

-- A scale read from the saved variables: a finite number clamped into the range, else nil.
function Placement.ClampScale(value)
  local n = plainNumber(value)
  if n == nil then return nil end
  return math.max(Placement.MIN_SCALE, math.min(Placement.MAX_SCALE, n))
end

-- { point, relativePoint, x, y } when the table is a valid place, else nil.
function Placement.SanitizePoint(saved)
  if type(saved) ~= "table" or isSecretTable(saved) then return nil end
  local point, relativePoint = saved.point, saved.relativePoint
  if type(point) ~= "string" or not Placement.ANCHORS[point] then return nil end
  if type(relativePoint) ~= "string" or not Placement.ANCHORS[relativePoint] then return nil end
  local x, y = plainNumber(saved.x), plainNumber(saved.y)
  if x == nil or y == nil or math.abs(x) > Placement.MAX_OFFSET or math.abs(y) > Placement.MAX_OFFSET then
    return nil
  end
  return { point = point, relativePoint = relativePoint, x = x, y = y }
end

-- The saved table of `key` ("hud" | "arrow"). Without `create` nothing is made and nil comes back when it is not there;
-- with it, ForeverLevelAIDB.ui (and the table) are created, replacing a value that is not a table.
function Placement.Store(key, create)
  local db = _G.ForeverLevelAIDB
  if ns.V5 and ns.V5.CharacterLayout then db=ns.V5.CharacterLayout() or db end
  if type(db) ~= "table" then return nil end
  local ui = db.ui
  if type(ui) ~= "table" then
    if not create then return nil end
    ui = {}
    db.ui = ui
  end
  local store = ui[key]
  if type(store) ~= "table" then
    if not create then return nil end
    store = {}
    ui[key] = store
  end
  return store
end

function Placement.Save(key, point)
  local store = Placement.Store(key, true)
  if not store then return false end
  store.point, store.relativePoint, store.x, store.y = point.point, point.relativePoint, point.x, point.y
  return true
end

-- Forgets the saved place and scale of `key` (other saved fields, like the arrow lock, stay).
function Placement.Clear(key)
  local store = Placement.Store(key, false)
  if not store then return end
  store.point, store.relativePoint, store.x, store.y, store.scale = nil, nil, nil, nil, nil
end

-- The place a frame stands at after a drag: its first anchor, when that hangs from UIParent; else nil (not saved).
function Placement.ReadFrame(frame)
  if type(frame) ~= "table" or type(frame.GetPoint) ~= "function" then return nil end
  local ok, point, relativeTo, relativePoint, x, y = pcall(frame.GetPoint, frame, 1)
  if not ok or type(point) ~= "string" then return nil end
  if relativeTo ~= nil and relativeTo ~= _G.UIParent then return nil end
  return Placement.SanitizePoint({ point = point, relativePoint = relativePoint or point, x = x or 0, y = y or 0 })
end

-- Scales the frame and anchors it to UIParent at `point`, or at `default` when there is none.
function Placement.Apply(frame, point, default, scale)
  local p = point or default
  frame:SetScale(scale or 1)
  frame:ClearAllPoints()
  frame:SetPoint(p.point, _G.UIParent, p.relativePoint, p.x, p.y)
end

------------------------------------------------------------------------------------------------------------------
-- Number and text formats (the texts come from the locale; the decimal mark is always ".")
------------------------------------------------------------------------------------------------------------------

-- "38.4k" / "1.5M"; under 1000 a plain integer. The decimal mark is "." in every language (a game convention).
function HUD.FormatXpPerHour(value)
  local n = plainNumber(value)
  if not n or n < 0 then return "--" end
  if n < 1000 then
    return format("%d", math.floor(n + 0.5))
  elseif n < 1000000 then
    return format(L("FMT_XPH_K", "%.1fk"), n / 1000)
  end
  return format(L("FMT_XPH_M", "%.1fM"), n / 1000000)
end

-- "42 min", "1 h 05 min"; "--" without a duration.
function HUD.FormatDuration(seconds)
  local s = plainNumber(seconds)
  if not s or s < 0 then return "--" end
  local mins = math.floor(s / 60 + 0.5)
  if mins < 1 then return L("FMT_DUR_LT1", "<1 min") end
  local hrs = math.floor(mins / 60)
  if hrs > 0 then
    return format(L("FMT_DUR_HM", "%d h %02d min"), hrs, mins - hrs * 60)
  end
  return format(L("FMT_DUR_MIN", "%d min"), mins)
end

------------------------------------------------------------------------------------------------------------------
-- Distance units: every distance inside the addon is a game yard (Geo, the arrival and re-arm thresholds, the solver);
-- only the text the player reads is converted, and it all goes through Units.Format (the arrow card and the HUD next
-- list). The choice is ForeverLevelAIDB.ui.units, "metric" (the default) or "imperial"; a saved value that is neither
-- is ignored.
------------------------------------------------------------------------------------------------------------------

local Units = { METERS_PER_YARD = 0.9144, DEFAULT = "metric" }
ns.UI.Units = Units

local unitsInSession -- the choice made this session when there is no saved-variables table to hold it

local function validUnits(v)
  if v == "metric" or v == "imperial" then return v end
  return nil
end

-- "metric" | "imperial": the saved choice, else the one made this session, else metric.
function Units.Get()
  local db = _G.ForeverLevelAIDB
  if type(db) == "table" and type(db.ui) == "table" then
    local saved = validUnits(db.ui.units)
    if saved then return saved end
  end
  return unitsInSession or Units.DEFAULT
end

-- Saves the choice and redraws the distance texts (text only, so it is safe in combat). false for anything but
-- "metric" | "imperial".
function Units.Set(value)
  local v = validUnits(value)
  if not v then return false end
  unitsInSession = v
  local db = _G.ForeverLevelAIDB
  if type(db) == "table" then
    if type(db.ui) ~= "table" then db.ui = {} end
    db.ui.units = v
  end
  Units.RefreshTexts()
  return true
end

-- Redraws the distances already on screen. A widget that fails must not break the command.
function Units.RefreshTexts()
  local hudModule, arrow = ns.UI.HUD, ns.UI.Arrow
  if hudModule and type(hudModule._updateDistances) == "function" then
    pcall(hudModule._updateDistances, hudModule)
  end
  if arrow and type(arrow.RefreshUnits) == "function" then
    pcall(arrow.RefreshUnits, arrow)
  end
end

local function formatMetric(yards)
  local meters = yards * Units.METERS_PER_YARD
  local whole = math.floor(meters + 0.5)
  if whole < 1000 then
    return format(L("FMT_METERS", "%d m"), whole)
  end
  local km = meters / 1000
  local tenths = math.floor(km * 10 + 0.5)
  if tenths >= 1000 then -- from 100 km on: whole km (99.96 km is "100 km", never "100.0 km")
    return format(L("FMT_KM_INT", "%d km"), math.floor(km + 0.5))
  end
  return format(L("FMT_KM", "%.1f km"), tenths / 10)
end

local function formatImperial(yards)
  if yards < 1000 then
    return format(L("FMT_YARDS", "%d yd"), math.floor(yards + 0.5))
  end
  return format(L("FMT_YARDS_K", "%.1fk yd"), yards / 1000)
end

-- Units.Format(yards) -> "320 m" | "1.2 km" | "155 km" (metric), "350 yd" | "1.2k yd" (imperial), "--" without a distance.
function Units.Format(yards)
  local n = plainNumber(yards)
  if not n or n < 0 then return "--" end
  if Units.Get() == "imperial" then return formatImperial(n) end
  return formatMetric(n)
end

-- The distance text of the HUD and the arrow: the yards of the game, written in the chosen units.
function HUD.FormatDistance(yards)
  return Units.Format(yards)
end

------------------------------------------------------------------------------------------------------------------
-- Quest data of a step
------------------------------------------------------------------------------------------------------------------

-- The text of an objective without its trailing count: "Kobold slain: 3/8" -> "Kobold slain".
function HUD.ObjectiveLabel(text)
  local stripped = text:gsub("[:%s]*%d+%s*/%s*%d+%s*$", "")
  if stripped == "" then return text end
  return stripped
end

-- C_QuestLog.GetQuestObjectives(questID) -> list of { text, done, have, need } (at most `limit`), allDone, total.
-- The API may be missing, fail, or return secret values: a secret entry is skipped (and makes allDone false).
local function readObjectives(questID, limit)
  local list, allDone, total = {}, true, 0
  local api = _G.C_QuestLog
  if type(api) ~= "table" or type(api.GetQuestObjectives) ~= "function" or plainNumber(questID) == nil then
    return list, false, 0
  end
  local ok, res = pcall(api.GetQuestObjectives, questID)
  if not ok or type(res) ~= "table" or isSecretTable(res) or isSecret(res) then
    return list, false, 0
  end
  for _, o in ipairs(res) do
    if type(o) == "table" and not isSecretTable(o) and not isSecret(o) then
      local text = plainString(o.text)
      local finished = (not isSecret(o.finished)) and o.finished == true
      total = total + 1
      if text == nil or not finished then allDone = false end
      if text ~= nil and #list < limit then
        local have, need = plainNumber(o.numFulfilled), plainNumber(o.numRequired)
        if need ~= nil and need > 1 and have ~= nil then
          text = HUD.ObjectiveLabel(text)
        else
          have, need = nil, nil
        end
        list[#list + 1] = { text = text, done = finished, have = have, need = need }
      end
    else
      allDone = false
    end
  end
  if total == 0 then allDone = false end
  return list, allDone, total
end

-- GetInfo can omit the completion flag. Both the HUD and the open journal
-- use the live result for accepted quests, including an explicit false.
function HUD.LogReady(id, fallback)
  local api = _G.C_QuestLog
  if api and type(api.IsComplete) == "function" and plainNumber(id) then
    local ok, v = pcall(api.IsComplete, id)
    if ok and not isSecret(v) and type(v) == "boolean" then return v end
  end
  if fallback ~= nil then return fallback == true end
  local _, allDone = readObjectives(id, 0)
  return allDone
end

-- "accept" | "turnin" | "complete" | "travel" from the step: a step with no quest id is travel; a quest of the log that
-- is complete is a turn-in, one still open is "complete", and a quest not in the log is an accept.
function HUD.StepKind(step)
  if type(step) ~= "table" then return "travel" end
  local id = plainNumber(step.id)
  if id == nil then return "travel" end
  local api = _G.C_QuestLog
  if type(api) ~= "table" then return "accept" end
  local inLog = false
  if type(api.IsOnQuest) == "function" then
    local ok, v = pcall(api.IsOnQuest, id)
    if ok and not isSecret(v) then inLog = v == true end
  elseif type(api.GetLogIndexForQuestID) == "function" then
    local ok, v = pcall(api.GetLogIndexForQuestID, id)
    local index = ok and plainNumber(v) or nil
    inLog = index ~= nil and index > 0
  end
  if not inLog then return "accept" end
  return HUD.LogReady(id) and "turnin" or "complete"
end

local KIND_KEYS = {
  accept = { "HUD_KIND_ACCEPT", "Accept" },
  turnin = { "HUD_KIND_TURNIN", "Turn in" },
  complete = { "HUD_KIND_COMPLETE", "Complete" },
  travel = { "HUD_KIND_TRAVEL", "Travel" },
}

function HUD.KindLabel(kind)
  local entry = KIND_KEYS[kind] or KIND_KEYS.travel
  return L(entry[1], entry[2])
end

-- The log can update before the next plan. Drop the bags hint immediately on acceptance.
function HUD.StartItem(step, kind)
  if kind ~= "accept" or type(step.episode) ~= "table" then return nil end
  local id = plainNumber(step.episode.startItemId)
  if id and id > 0 and id <= 2147483647 and id % 1 == 0 then return id end
end

local PRESET_KEYS = {
  fastest = { "STRAT_FASTEST", "Fastest" },
  balanced = { "STRAT_BALANCED", "Balanced" },
  hardcore = { "STRAT_HARDCORE", "Hardcore Safe" },
  economy = { "STRAT_ECONOMY", "Economy & Mount Gold" },
  dungeon_gear = { "STRAT_DUNGEON_GEAR", "Dungeon & Gear" },
  completionist = { "STRAT_COMPLETIONIST", "Completionist" },
}

-- The name of a strategy preset (localized, English fallback); an unknown id shows as it is.
function HUD.PresetName(id)
  local entry = PRESET_KEYS[id]
  if entry then return L(entry[1], entry[2]) end
  return tostring(id or "")
end

local function currentPresetId()
  if type(ForeverLevelAIDB) == "table" and type(ForeverLevelAIDB.strategyPreset) == "string" then
    return ForeverLevelAIDB.strategyPreset
  end
  return "balanced"
end

-- The compendium body of a quest when the compendium (and the band of the quest) is already loaded; never loads anything.
local function questRecord(id)
  local comp = _G.ForeverLevelAI_Compendium
  if type(comp) ~= "table" or type(comp.GetQuest) ~= "function" or plainNumber(id) == nil then return nil end
  local ok, rec = pcall(comp.GetQuest, comp, id)
  if ok and type(rec) == "table" then return rec end
  return nil
end

local function npcLabel(step, kind)
  if kind == "travel" or kind == "complete" or not ns.Names or type(ns.Names.NpcName) ~= "function" then return nil end
  local rec = questRecord(step.id)
  if not rec then return nil end
  -- the giver of an accept step is the starter NPC only: a quest that starts with an item has none, and the NPC where it
  -- is turned in is somewhere else, never the giver
  local npcId = rec.starterNpcId
  if kind == "turnin" then npcId = rec.enderNpcId or rec.starterNpcId end
  if npcId == nil then return nil end
  local ok, name, resolved = pcall(ns.Names.NpcName, npcId)
  if ok and resolved == true and plainString(name) then return name end
  return nil
end

-- The zone name of a step (the same sources as the window: the map, else the Zones record of the quest), nil when the
-- client has not given a name yet (no "zone <id>" placeholder on the HUD).
local function zoneLabel(step)
  local Names = ns.Names
  if not Names then return nil end
  if step.mapId ~= nil and type(Names.MapName) == "function" then
    local ok, name, resolved = pcall(Names.MapName, step.mapId)
    if ok and resolved == true and plainString(name) then return name end
  end
  local zoneId = tonumber(step.zoneId)
  if zoneId == nil and type(step.episode) == "table" then zoneId = tonumber(step.episode.zoneId) end
  if zoneId ~= nil and type(Names.ForZone) == "function" then
    local data = _G.ForeverLevelAI_CompendiumData
    local zones = type(data) == "table" and data.Zones or nil
    local record = type(zones) == "table" and zones[zoneId] or nil
    if type(record) == "table" then
      local ok, name, resolved = pcall(Names.ForZone, record)
      if ok and resolved == true and plainString(name) then return name end
    end
  end
  return nil
end

local function stepTitle(step)
  return tostring(step.title or step.label or L("HUD_STEP_FALLBACK", "Step"))
end

-- The point a step sends the player to ({ mapId, x, y } with the world position of its episode when it has one), or nil.
local function stepTarget(step)
  local mapId, x, y = plainNumber(step.mapId), plainNumber(step.x), plainNumber(step.y)
  if mapId == nil or x == nil or y == nil then return nil end
  local target = { mapId = mapId, x = x, y = y }
  local ep = step.episode
  if type(ep) == "table" then
    target.worldMap, target.wx, target.wy = ep.worldMap, ep.wx, ep.wy
  end
  return target
end

-- "unknown" when a quest still to complete (`kind` "complete", as HUD.StepKind says it now) has no place for its
-- objectives, else nil. The plan says so explicitly (step.objectivesUnknown, Engine/Episodes: in the log, not finished,
-- objectives listed, none of them placed); the point source proves nothing (an accept step points at the starter, a
-- delivery quest at its ender). Such a step has no point of its own (never the turn-in or the giver): the card says the
-- location is unknown and the arrow stays on the step with "No location".
function HUD.ObjectivesFallback(step, kind)
  if type(step) ~= "table" or kind ~= "complete" or step.objectivesUnknown ~= true then return nil end
  return "unknown"
end

function HUD.ObjectivesUnknown(step, kind)
  return HUD.ObjectivesFallback(step, kind) ~= nil
end

local MAX_LOG_ENTRIES = 200 -- the quest log scan stops here, like Core/Collect (a larger count is no log to trust)

-- The row of the quest in the log (the index C_QuestLog.GetInfo takes), or nil. Headers are no quests. The client's own
-- lookup (C_QuestLog.GetLogIndexForQuestID) when it has one; else a scan of at most MAX_LOG_ENTRIES rows.
local function questLogIndex(questId)
  local api = _G.C_QuestLog
  if type(api) ~= "table" then return nil end
  if type(api.GetLogIndexForQuestID) == "function" then
    local ok, v = pcall(api.GetLogIndexForQuestID, questId)
    local index = ok and plainNumber(v) or nil
    return (index ~= nil and index > 0) and index or nil
  end
  if type(api.GetNumQuestLogEntries) ~= "function" or type(api.GetInfo) ~= "function" then return nil end
  local okCount, count = pcall(api.GetNumQuestLogEntries)
  count = okCount and plainNumber(count) or nil
  if count == nil or count <= 0 or count > MAX_LOG_ENTRIES then return nil end
  for index = 1, count do
    local ok, info = pcall(api.GetInfo, index)
    if ok and type(info) == "table" and not isSecret(info) and not isSecretTable(info)
      and plainNumber(info.questID) == questId and info.isHeader ~= true then
      return index
    end
  end
  return nil
end

-- The special item the client gives a quest (the Blizzard GetQuestLogSpecialItemInfo of the quest's log row, when the
-- client has that function) as "item:<id>", the form the secure button takes; nil without the function, without a row,
-- or with an answer that is no item link. Never raises, never compares a secret value.
function HUD._clientQuestItem(questId)
  local id = plainNumber(questId)
  local fn = _G.GetQuestLogSpecialItemInfo
  if id == nil or type(fn) ~= "function" then return nil end
  local index = questLogIndex(id)
  if index == nil then return nil end
  local ok, link = pcall(fn, index)
  link = ok and plainString(link) or nil
  local itemId = link and link:match("item:(%d+)") or nil
  if itemId == nil then return nil end
  return "item:" .. itemId
end

-- The item the "Use Item" button acts on for a step: its own questItem, else the client's special item of the quest. Only
-- a quest in the log (kind "complete" or "turnin", as HUD.StepKind says it now; computed when not given) can have one:
-- an accept or travel step never reads the log.
local function stepQuestItem(step, kind)
  if type(step) ~= "table" then return nil end
  local own = sanitizeTargetName(step.questItem)
  if own then return own end
  if kind == nil then kind = HUD.StepKind(step) end
  if kind ~= "complete" and kind ~= "turnin" then return nil end
  return HUD._clientQuestItem(step.id)
end

-- The player as { mapId, x, y } (map percent 0..100), or nil.
local function playerPoint()
  local api = _G.C_Map
  if type(api) ~= "table" or type(api.GetBestMapForUnit) ~= "function" or type(api.GetPlayerMapPosition) ~= "function" then
    return nil
  end
  local okMap, rawMap = pcall(api.GetBestMapForUnit, "player")
  local mapId = okMap and plainNumber(rawMap) or nil
  if mapId == nil then return nil end
  local okPos, pos = pcall(api.GetPlayerMapPosition, mapId, "player")
  if not okPos or type(pos) ~= "table" or isSecret(pos) or isSecretTable(pos) then return nil end
  local x, y
  if type(pos.GetXY) == "function" then
    local okXY, px, py = pcall(pos.GetXY, pos)
    if okXY then x, y = plainNumber(px), plainNumber(py) end
  else
    x, y = plainNumber(pos.x), plainNumber(pos.y)
  end
  if x == nil or y == nil then return nil end
  return { mapId = mapId, x = x * 100, y = y * 100 }
end

-- Coach suggestions waiting in the sync inbox: the entries a recommendation card is made of (the firewall turns every
-- table entry into a card and never drops one, so the count after filtering is the number of table entries).
function HUD.SuggestionCount()
  local data = _G.ForeverLevelAI_SyncData
  if ns.Sync and ns.Sync.PlayerInbox then data = ns.Sync.PlayerInbox() end
  if type(data) ~= "table" or type(data.recommendations) ~= "table" then return 0 end
  local n = 0
  for _, rec in ipairs(data.recommendations) do
    if type(rec) == "table" then n = n + 1 end
  end
  return n
end

------------------------------------------------------------------------------------------------------------------
-- Construction
------------------------------------------------------------------------------------------------------------------

local function place(widget, relativeTo, point, x, y)
  widget:ClearAllPoints()
  widget:SetPoint(point, relativeTo, point, x, -y)
end

-- A one-line text that the client cuts with an ellipsis when it does not fit `width`.
local function textLine(parent, size, weight, colorKey, width, height)
  local fs = ns.UI.Skin.Text(parent, size, weight, colorKey)
  if fs.SetWordWrap then fs:SetWordWrap(false) end
  if width then fs:SetWidth(width) end
  if height then fs:SetHeight(height) end
  return fs
end

-- The client measures the actual typeface, including the active skin. Keep
-- normal quests compact and cap long names at two lines. Refresh is the
-- only caller that changes the geometry, and it runs outside combat.
local function wrappedText(parent, size, weight, colorKey, width)
  local fs = textLine(parent, size, weight, colorKey, width)
  fs:SetWordWrap(true)
  if fs.SetMaxLines then fs:SetMaxLines(2) end
  fs:SetJustifyV("TOP")
  return fs
end

local function fitText(fs, lineHeight)
  fs:SetHeight(0)
  local height = fs:GetStringHeight() or lineHeight
  height = math.min(2 * lineHeight, math.max(lineHeight, math.ceil(height)))
  fs:SetHeight(height)
  return height
end

local function rightAligned(fs)
  if fs.SetJustifyH then fs:SetJustifyH("RIGHT") end
  return fs
end

function HUD:Init()
  if self._initialized then return self.frame end
  self._initialized = true

  local store = getDbStore()
  if store then
    if store.locked ~= nil then self._locked = not not store.locked end
    if store.visibleSteps then self._visibleSteps = math.max(1, math.min(5, tonumber(store.visibleSteps) or 3)) end
    if store.combatAlpha then self._combatAlpha = tonumber(store.combatAlpha) or 0.35 end
  end
  local placed = Placement.Store("hud", false)
  self._point = Placement.SanitizePoint(placed)
  self._scale = Placement.ClampScale(placed and placed.scale) or 1

  local Skin = ns.UI.Skin
  local parent=UIParent
  if ns.V5 and not ns.V5.Prefs().classic and RegisterStateDriver and not inCombat() then
    parent=CreateFrame("Frame",nil,UIParent,"SecureHandlerStateTemplate")
    parent:SetAllPoints(UIParent)
    self.visibility=parent
  end
  local frame = CreateFrame("Frame", "FLAI_HUDFrame", parent, "BackdropTemplate")
  frame:SetSize(WIDTH, 120)
  frame:SetPoint(DEFAULT_POINT.point, UIParent, DEFAULT_POINT.relativePoint, DEFAULT_POINT.x, DEFAULT_POINT.y)
  frame:SetClampedToScreen(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function(f) self:_beginDrag(f) end)
  frame:SetScript("OnDragStop", function(f) self:_endDrag(f) end)
  Skin.Panel(frame, "hud")
  Skin.AccentStrip(frame)

  -- Keep the title draggable. The compass remains reachable when the
  -- minimap button is hidden by the player's UI.
  local open = Skin.Button(frame, "", HEADER_H, HEADER_H, "secondary")
  place(open, frame, "TOPLEFT", PAD_X, PAD_Y)
  open.icon = open:CreateTexture(nil, "OVERLAY")
  open.icon:SetSize(20, 20)
  open.icon:SetPoint("CENTER", open, "CENTER", 0, 0)
  if ns.UI.Icons and ns.UI.Icons.Path then open.icon:SetTexture(ns.UI.Icons.Path("Compass"))
  else open:SetText("F") end
  open:SetScript("OnClick", function()
    if not inCombat() and ns.UI.Shell and ns.UI.Shell.Toggle then ns.UI.Shell:Toggle() end
  end)
  open:HookScript("OnEnter", function()
    local tip = _G.GameTooltip
    if not (tip and tip.SetOwner and tip.SetText and tip.Show) then return end
    local center = frame.GetCenter and frame:GetCenter()
    local right = center and UIParent.GetWidth and center > UIParent:GetWidth() / 2
    tip:SetOwner(frame, right and "ANCHOR_LEFT" or "ANCHOR_RIGHT")
    tip:SetText(L("HUD_PANEL", "Toggle Forgeward · /flai"))
    tip:Show()
  end)
  open:HookScript("OnLeave", function()
    local tip = _G.GameTooltip
    if tip and tip.IsOwned and tip:IsOwned(frame) then tip:Hide() end
  end)
  self.panelBtn = open

  self.titleText = Skin.Text(frame, 15, "semibold", "value")
  self.titleText:SetText(L("HUD_TITLE", "Forgeward Route"))
  place(self.titleText, frame, "TOPLEFT", PAD_X + HEADER_H + 8, PAD_Y + 3)

  local lockBtn = Skin.Button(frame, "", HEADER_H, HEADER_H, "secondary")
  place(lockBtn, frame, "TOPRIGHT", -PAD_X, PAD_Y)
  lockBtn.icon = lockBtn:CreateTexture(nil, "OVERLAY")
  lockBtn.icon:SetSize(14, 14)
  lockBtn.icon:SetPoint("CENTER", lockBtn, "CENTER", 0, 0)
  lockBtn.fallback = Skin.Text(lockBtn, 10, "semibold", "value")
  lockBtn.fallback:SetPoint("CENTER", lockBtn, "CENTER", 0, 0)
  lockBtn:SetScript("OnClick", function()
    self:SetLocked(not self._locked)
  end)
  self.lockBtn = lockBtn

  self.presetPill = Skin.Pill(frame, HUD.PresetName(currentPresetId()), true)
  self.presetPill:SetPoint("RIGHT", lockBtn, "LEFT", -8, 0)
  self.presetPill:EnableMouse(false) -- read-only, let the header handle dragging
  self._lastPreset = currentPresetId()

  -- 2. stats row and XP bar
  local statsTop = PAD_Y + HEADER_H + GAP
  self.xphLabel = Skin.Text(frame, 11, "regular", "label")
  self.xphLabel:SetText(L("HUD_PLANNED_RATE", "Planned XP/hr"))
  place(self.xphLabel, frame, "TOPLEFT", PAD_X, statsTop)
  self.xphValue = Skin.Text(frame, 18, "bold", "value")
  self.xphValue:SetText("--")
  place(self.xphValue, frame, "TOPLEFT", PAD_X, statsTop + 14)
  self.etaLabel = rightAligned(Skin.Text(frame, 11, "regular", "label"))
  self.etaLabel:SetText(L("HUD_ETA", "Est. time"))
  place(self.etaLabel, frame, "TOPRIGHT", -PAD_X, statsTop)
  self.etaValue = rightAligned(Skin.Text(frame, 18, "bold", "value"))
  self.etaValue:SetText("--")
  place(self.etaValue, frame, "TOPRIGHT", -PAD_X, statsTop + 14)
  self.xpBar = Skin.Bar(frame, INNER_W, BAR_H, "accent")
  place(self.xpBar, frame, "TOPLEFT", PAD_X, statsTop + STATS_H + BAR_GAP)

  -- 3. current step card
  local cardTop = statsTop + STATS_H + BAR_GAP + BAR_H + GAP
  self._cardTop = cardTop
  local card = CreateFrame("Frame", nil, frame, "BackdropTemplate")
  card:SetSize(INNER_W, 160)
  place(card, frame, "TOPLEFT", PAD_X, cardTop)
  Skin.Panel(card, "card")
  card.stepLabel = Skin.Text(card, 10, "semibold", "accent")
  card.title = wrappedText(card, 14, "bold", "value", CARD_INNER_W)
  card.subtitle = wrappedText(card, 12, "regular", "text", CARD_INNER_W)
  place(card.stepLabel, card, "TOPLEFT", CARD_PAD, CARD_PAD)
  -- the step label stops before the skip button (they share the line)
  if card.stepLabel.SetWordWrap then card.stepLabel:SetWordWrap(false) end
  card.stepLabel:SetWidth(CARD_INNER_W - SKIP_W - SKIP_GAP)
  place(card.title, card, "TOPLEFT", CARD_PAD, CARD_PAD + 16)
  card.rows = {}
  for i = 1, MAX_OBJECTIVES do
    local row = {}
    row.box = Skin.Checkbox(card, false)
    row.text = wrappedText(card, 12, "regular", "text", OBJ_TEXT_W)
    row.count = rightAligned(textLine(card, 12, "semibold", "muted", OBJ_COUNT_W, 16))
    row.box:Hide()
    row.text:Hide()
    row.count:Hide()
    card.rows[i] = row
  end
  -- the note under the objectives: the arrow leads to the turn-in because the objectives have no known place (two lines)
  card.note = textLine(card, 11, "regular", "muted", CARD_INNER_W, NOTE_H)
  if card.note.SetWordWrap then card.note:SetWordWrap(true) end
  if card.note.SetJustifyV then card.note:SetJustifyV("TOP") end
  card.note:Hide()
  -- The row that holds the buttons. The secure buttons are created inside it later (out of combat); it is moved only by
  -- Refresh, which never runs in combat.
  card.btnRow = CreateFrame("Frame", nil, card)
  card.btnRow:SetSize(CARD_INNER_W, BTN_H)
  self.whyBtn = Skin.Button(card.btnRow, L("HUD_WHY_BTN", "Why?"), BTN_W[3], BTN_H, "accent")
  self.whyBtn:SetPoint("TOPRIGHT", card.btnRow, "TOPRIGHT", 0, 0)
  self.whyBtn:SetScript("OnClick", function()
    self:ToggleWhy()
  end)
  -- "Exclude": a plain text button (never protected: it works in combat) that leaves the quest of the card out of the route
  -- for this character, like "Exclude quest" in the window. It is shown or hidden by Refresh (layout, queued in combat).
  local skip = CreateFrame("Button", nil, card)
  skip:SetSize(SKIP_W, SKIP_H)
  place(skip, card, "TOPRIGHT", -CARD_PAD, CARD_PAD - 1)
  skip.label = textLine(skip, 10, "semibold", "label", SKIP_W, SKIP_H)
  skip.label:SetPoint("RIGHT", skip, "RIGHT", 0, 0)
  rightAligned(skip.label)
  skip.label:SetText(L("HUD_SKIP_BTN", "Exclude"))
  skip:SetScript("OnClick", function() self:SkipCardStep() end)
  skip:SetScript("OnEnter", function(btn)
    local c = ns.UI.Skin.Color("value")
    btn.label:SetTextColor(c[1], c[2], c[3], c[4] or 1)
    local tooltip = _G.GameTooltip
    local step = self._cardStep
    if tooltip and type(step) == "table" and type(step.id) == "number" then
      tooltip:SetOwner(btn, "ANCHOR_BOTTOMRIGHT")
      tooltip:SetText(L("HUD_SKIP_BTN", "Exclude"))
      if tooltip.AddLine then
        tooltip:AddLine(format(L("HUD_SKIP_TIP", "Leaves this quest out of your route for this character. Undo: /flai route unblock %d"), step.id), 1, 1, 1, true)
      end
      tooltip:Show()
    end
  end)
  skip:SetScript("OnLeave", function(btn)
    local c = ns.UI.Skin.Color("label")
    btn.label:SetTextColor(c[1], c[2], c[3], c[4] or 1)
    if _G.GameTooltip then _G.GameTooltip:Hide() end
  end)
  skip:Hide()
  self.skipBtn = skip
  local wait = CreateFrame("Button", nil, card)
  wait:SetSize(WAIT_W, SKIP_H)
  wait:SetPoint("RIGHT", skip, "LEFT", -SKIP_GAP, 0)
  wait.label = textLine(wait, 10, "semibold", "accent", WAIT_W, SKIP_H)
  wait.label:SetPoint("RIGHT", wait, "RIGHT", 0, 0)
  rightAligned(wait.label)
  wait.label:SetText(L("QUEST_WAIT", "Not offered"))
  wait:SetScript("OnClick", function()
    if self._cardStep and ns.RouteBlock then ns.RouteBlock.BlockStep(self._cardStep, true) end
  end)
  wait:SetScript("OnEnter", function(btn)
    if not GameTooltip then return end
    GameTooltip:SetOwner(btn, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:SetText(L("QUEST_WAIT", "Not offered"))
    GameTooltip:AddLine(L("QUEST_WAIT_TIP", "Pause until an NPC offers it or you accept it. You can also restore it under Route > Avoid."), 1, 1, 1, true)
    GameTooltip:Show()
  end)
  wait:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  wait:Hide()
  self.waitBtn = wait
  self.card = card

  -- A temporary class destination has no quest actions. Keep its controls
  -- separate from the secure quest card and leave the plan untouched.
  local guide = CreateFrame("Frame", nil, frame, "BackdropTemplate")
  guide:SetSize(INNER_W, 120)
  Skin.Panel(guide, "card")
  guide.kind = textLine(guide, 10, "semibold", "accent", CARD_INNER_W, 14)
  guide.title = wrappedText(guide, 14, "bold", "value", CARD_INNER_W)
  guide.zone = wrappedText(guide, 12, "regular", "text", CARD_INNER_W)
  place(guide.kind, guide, "TOPLEFT", CARD_PAD, CARD_PAD)
  place(guide.title, guide, "TOPLEFT", CARD_PAD, CARD_PAD + 16)
  guide.resume = Skin.Button(guide, L("NAV_RETURN", "Resume route"), 122, BTN_H, "accent")
  guide.trip = Skin.Button(guide, L("NAV_GO", "Guide me"), 110, BTN_H, "accent")
  guide.trip:SetScript("OnClick", function() ns.Journey.View() end)
  guide.trip:Hide()
  guide.resume:SetScript("OnClick", function()
    local arrow, shell = ns.UI.Arrow, ns.UI.Shell
    if ns.Journey and ns.Journey.active and ns.Journey.active.source=="offRoute" then
      self:_clearOffRouteSelection(true)
      return
    end
    if arrow and arrow:EndGuide() and shell and shell:IsShown() then shell:RefreshRoute() end
  end)
  -- "Exclude" for the journey of a route step: the card of the step, with its own button, is hidden then
  guide.skip = Skin.Button(guide, L("HUD_SKIP_BTN", "Exclude"), 122, BTN_H, "accent")
  guide.skip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  guide.skip:SetScript("OnClick", function(btn, mouse)
    if mouse == "RightButton" then ns.UI.Shell:QuestOptions(btn, guide.skip.step)
    else self:SkipCardStep(guide.skip.step) end
  end)
  guide.skip:Hide()
  guide:Hide()
  self.guideCard = guide

  -- 4. "next" list
  self.nextLabel = Skin.Label(frame, L("HUD_NEXT", "Next"))
  self._nextRows = {}
  for i = 1, MAX_NEXT do
    local row = {}
    row.idx = textLine(frame, 12, "regular", "muted", NEXT_IDX_W, 16)
    row.text = wrappedText(frame, 12, "regular", "text", NEXT_TEXT_W)
    row.dist = rightAligned(textLine(frame, 12, "regular", "muted", NEXT_DIST_W, 16))
    row.btn = CreateFrame("Button", nil, frame)
    row.btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.btn:SetScript("OnClick", function(b) ns.UI.Shell:QuestOptions(b, row.step) end)
    row.btn:SetScript("OnEnter", function(b)
      if row.step and GameTooltip then
        GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
        GameTooltip:SetText(L("QUEST_ROUTE_OPTIONS", "Route options"))
        GameTooltip:AddLine(L("QUEST_ROUTE_NOTE", "Only affects this character’s route. Your quest log stays intact."), 1, 1, 1, true)
        GameTooltip:Show()
      end
    end)
    row.btn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    row.btn:Hide()
    row.idx:Hide()
    row.text:Hide()
    row.dist:Hide()
    self._nextRows[i] = row
  end

  -- 4b. "accepted, off the route": a collapsible header and one row per quest. Plain buttons (never protected): a click
  -- points the arrow and a map pin at the quest; the layout is part of Refresh, so combat queues it like the rest.
  local offHeader = CreateFrame("Button", nil, frame)
  offHeader:SetSize(INNER_W, OFF_HEAD_H)
  offHeader.label = textLine(offHeader, 11, "semibold", "label", INNER_W, 14)
  offHeader.label:SetPoint("LEFT", offHeader, "LEFT", 0, 0)
  offHeader:SetScript("OnClick", function() self:ToggleOffRoute() end)
  offHeader:Hide()
  self._offHeader = offHeader
  -- With dungeon and group entries the journal can exceed six rows.
  -- Reuse the same buttons on each page so the HUD keeps its height cap.
  local pager = CreateFrame("Button", nil, frame)
  pager:SetSize(64, OFF_HEAD_H)
  pager:SetPoint("LEFT", offHeader, "RIGHT", 0, 0)
  pager.label = rightAligned(textLine(pager, 12, "semibold", "label", 62, 16))
  pager.label:SetPoint("RIGHT", pager, "RIGHT", -2, 0)
  pager:Hide()
  self._offPager, self._offPage = pager, 1
  local function turn(delta)
    local pages = math.ceil(#self._offRoute / MAX_OFF)
    if not self._offExpanded or pages <= 1 then return end
    self._offPage = (self._offPage - 1 + delta) % pages + 1
    self:Refresh()
  end
  pager:SetScript("OnClick", function() turn(1) end)
  local function wheel(_, d) turn(d > 0 and -1 or 1) end
  if pager.EnableMouseWheel then
    pager:EnableMouseWheel(true)
    pager:SetScript("OnMouseWheel", wheel)
  end
  self._offRows = {}
  for i = 1, MAX_OFF do
    local btn = CreateFrame("Button", nil, frame)
    btn:SetSize(INNER_W, OFF_ROW_H)
    local row = { btn = btn }
    row.title = textLine(btn, 12, "regular", "text", NEXT_TEXT_W + NEXT_IDX_W, 16)
    row.title:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
    row.dist = rightAligned(textLine(btn, 12, "regular", "muted", NEXT_DIST_W, 16))
    row.dist:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0)
    row.reason = textLine(btn, 11, "regular", "muted", INNER_W, 14)
    row.reason:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, -16)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:SetScript("OnClick", function(b, mouse)
      if not row.entry then return end
      if mouse == "RightButton" then ns.UI.Shell:QuestOptions(b, row.entry)
      else self:SelectOffRoute(row.entry.id) end
    end)
    if btn.EnableMouseWheel then btn:SetScript("OnMouseWheel", wheel) end
    btn:Hide()
    self._offRows[i] = row
  end

  -- empty state
  self.emptyText = textLine(frame, 12, "regular", "muted", INNER_W, 16)
  self.emptyText:SetText(L("HUD_NO_ROUTE", "No route yet"))
  self.emptyText:Hide()

  -- 5. footer: divider, accent dot, count, "view" button
  self.footerDivider = Skin.Divider(frame)
  self.footerDot = frame:CreateTexture(nil, "ARTWORK")
  self.footerDot:SetSize(8, 8)
  if ns.UI.Icons and ns.UI.Icons.Path and self.footerDot.SetTexture then
    self.footerDot:SetTexture(ns.UI.Icons.Path("Dot"))
  end
  self.footerText = textLine(frame, 12, "regular", "text", 190, 16)
  self.footerBtn = Skin.Button(frame, L("HUD_VIEW", "View"), 44, FOOTER_H, "secondary")
  self.footerBtn:SetScript("OnClick", function()
    self:OpenCoach()
  end)
  self.footerDivider:Hide()
  self.footerDot:Hide()
  self.footerText:Hide()
  self.footerBtn:Hide()

  -- stepLines[1] is the title of the current step, stepLines[k + 1] the text of the k-th row of the next list
  self.stepLines = { card.title }
  for i = 1, MAX_NEXT do
    self.stepLines[i + 1] = self._nextRows[i].text
  end

  -- The "Why this step?" panel (UI/Why.lua) is created when it is first opened: it is a plain frame, not a child of this
  -- one (the HUD holds the secure buttons), and HUD.whyPanel points at it from then on.

  frame:RegisterEvent("PLAYER_REGEN_DISABLED")
  frame:RegisterEvent("PLAYER_REGEN_ENABLED")
  frame:RegisterEvent("QUEST_LOG_UPDATE")
  frame:RegisterEvent("PLAYER_XP_UPDATE")
  frame:RegisterEvent("PLAYER_LEVEL_UP")
  frame:SetScript("OnEvent", function(_, event, arg1)
    if event == "PLAYER_REGEN_DISABLED" then
      self:_setAlpha(self._combatAlpha)
    elseif event == "PLAYER_REGEN_ENABLED" then
      self:_setAlpha(self._normalAlpha)
      self:FlushPendingSecureUpdates()
    elseif event == "QUEST_LOG_UPDATE" then
      self:RefreshObjectives()
    else
      self:_updateXp()
      if event == "PLAYER_LEVEL_UP" then
        -- the colour of the quest level depends on the player's level; the event brings the new one
        self:_redrawCardTexts(plainNumber(arg1))
      end
    end
  end)
  -- The throttled OnUpdate (distances) only runs while the HUD is shown.
  frame:SetScript("OnShow", function() self:_setUpdating(true) end)
  frame:SetScript("OnHide", function()
    self:_setUpdating(false)
    self:HideWhyTooltip() -- the panel is not a child of the HUD: it goes with it
  end)

  self.frame = frame
  self:_setAlpha(inCombat() and self._combatAlpha or self._normalAlpha)
  self:_applyLockState()
  self:_applyPlacement() -- out of combat now; in combat the saved place and scale wait for PLAYER_REGEN_ENABLED
  self:_layoutSecureButtons()
  self:_updateLockIcon()
  self:Refresh()
  self:_updateXp()
  self:_setUpdating(frame:IsShown())
  return frame
end

------------------------------------------------------------------------------------------------------------------
-- Frame state: lock, visibility, secure buttons, alpha
------------------------------------------------------------------------------------------------------------------

-- Mouse capture and movability follow the lock state: a locked HUD never eats mouse clicks.
-- The HUD frame contains protected buttons, so these calls are deferred while in combat.
function HUD:_applyLockState()
  if not self.frame then return end
  if inCombat() then
    self._pendingFrame.lock = true
    return false
  end
  self._pendingFrame.lock = nil
  self.frame:SetMovable(not self._locked)
  self.frame:EnableMouse(not self._locked)
  return true
end

-- Puts the HUD at its saved place and scale (the defaults when there are none). The frame contains the secure buttons, so
-- scaling and anchoring it are blocked in combat: the work is queued and PLAYER_REGEN_ENABLED runs it.
function HUD:_applyPlacement()
  if not self.frame then return false end
  if inCombat() then
    self._pendingFrame.placement = true
    return false
  end
  self._pendingFrame.placement = nil
  Placement.Apply(self.frame, self._point, DEFAULT_POINT, self._scale)
  self:_reanchorWhy()
  return true
end

-- The "Why this step?" panel hangs from the HUD and picks its side from where the HUD is.
function HUD:_reanchorWhy()
  local Why = ns.UI.Why
  if Why and type(Why.Reanchor) == "function" then
    Why:Reanchor()
  end
end

-- Drag to move (unlocked HUD only). StartMoving on a frame with secure children is not allowed in combat, so a drag that
-- begins in combat is ignored. One that ends in combat cannot call StopMovingOrSizing either: it is finished (and saved)
-- when combat ends.
function HUD:_beginDrag(f)
  if self._locked or self._dragging or inCombat() or type(f.StartMoving) ~= "function" then return false end
  self._dragging = true
  f:StartMoving()
  return true
end

function HUD:_endDrag(f)
  if not self._dragging then return false end
  if inCombat() then
    self._pendingFrame.dragStop = true
    return false
  end
  self._pendingFrame.dragStop = nil
  self._dragging = false
  if type(f.StopMovingOrSizing) == "function" then f:StopMovingOrSizing() end
  -- the client would also keep the dragged place in its layout cache: our saved placement is the only source
  if type(f.SetUserPlaced) == "function" then f:SetUserPlaced(false) end
  local point = Placement.ReadFrame(f)
  if point then
    self._point = point
    Placement.Save("hud", point)
  end
  self:_reanchorWhy()
  return true
end

function HUD:_updateLockIcon()
  local btn = self.lockBtn
  if not btn then return end
  local Icons = ns.UI.Icons
  local key = self._locked and "lock" or "unlock"
  if Icons and Icons.Apply then
    Icons.Apply(btn.icon, btn.fallback, key)
  else
    btn.icon:Hide()
    btn.fallback:SetText(self._locked and "Lk" or "Ul")
    btn.fallback:Show()
  end
end

-- Creates the two secure buttons (use item, target) inside the button row and gives them size, anchors and click
-- registration. Only out of combat (protected frames cannot be created-and-changed, nor anchored, in combat): in combat
-- the work is queued and PLAYER_REGEN_ENABLED runs it.
function HUD:_layoutSecureButtons()
  if not self.frame or self._secureLaidOut then return true end
  if inCombat() then
    self._pendingFrame.layout = true
    return false
  end
  self._pendingFrame.layout = nil
  self._secureLaidOut = true
  local Skin = ns.UI.Skin
  local row = self.card.btnRow
  local function build(globalName, label, width, x)
    local btn = Skin.Button(row, globalName, width, BTN_H, label, "SecureActionButtonTemplate")
    btn:ClearAllPoints()
    btn:SetPoint("TOPLEFT", row, "TOPLEFT", x, 0)
    if btn.RegisterForClicks then
      btn:RegisterForClicks("AnyUp", "AnyDown")
    end
    return btn
  end
  self.questItemBtn = build("FLAI_SecureQuestItemBtn", L("HUD_QUEST_ITEM", "Use Item"), BTN_W[1], 0)
  self.targetBtn = build("FLAI_SecureTargetBtn", L("HUD_TARGET_BTN", "Target"), BTN_W[2], BTN_W[1] + BTN_GAP)
  -- nothing to act on until a step gives an item or a target: both stay hidden
  setButtonActive(self.questItemBtn, false)
  setButtonActive(self.targetBtn, false)
  return true
end

-- The visible secure buttons sit from the left of the row in order (use item, target); a hidden one leaves no gap. The
-- Why button stays on the right. Anchors of protected frames: out of combat only (the apply functions run out of combat).
function HUD:_arrangeSecureButtons()
  local row = self.card and self.card.btnRow
  if not row then return end
  local x = 0
  for i, btn in ipairs({ self.questItemBtn, self.targetBtn }) do
    if btn and btn:IsShown() then
      btn:ClearAllPoints()
      btn:SetPoint("TOPLEFT", row, "TOPLEFT", x, 0)
      x = x + BTN_W[i] + BTN_GAP
    end
  end
end

function HUD:_applyVisibility()
  if not self.frame or self._wantShown == nil then return end
  if inCombat() then
    self._pendingFrame.visible = true
    return false
  end
  self._pendingFrame.visible = nil
  if self._wantShown then
    self.frame:Show()
  else
    self.frame:Hide()
  end
  return true
end

function HUD:_setAlpha(a)
  self._alpha = a
  setFrameAlpha(self.frame, a)
end

function HUD:GetAlpha()
  return self._alpha
end

function HUD:Show()
  if not self._initialized then self:Init() end
  self._wantShown = true
  self:_applyVisibility()
end

function HUD:Hide()
  self._wantShown = false
  self:_applyVisibility()
end

function HUD:IsShown()
  return self.frame and self.frame:IsShown() or false
end

function HUD:SetLocked(locked)
  self._locked = not not locked
  self:_applyLockState()
  self:_updateLockIcon()
  local store = getDbStore()
  if store then store.locked = self._locked end
  return self._locked
end

function HUD:IsLocked()
  return self._locked
end

-- Scale MIN_SCALE..MAX_SCALE (a number or a numeric string). Saved at once; applied now, or after combat. Returns the
-- scale and whether it is applied yet; false for a value outside the range.
function HUD:SetScale(value)
  local scale = Placement.Scale(value)
  if not scale then return false end
  self._scale = scale
  local store = Placement.Store("hud", true)
  if store then store.scale = scale end
  local applied = true
  if self.frame then applied = self:_applyPlacement() end
  return scale, applied
end

function HUD:GetScale()
  return self._scale
end

-- The default place and scale again; the saved ones are forgotten (the lock is not touched).
function HUD:ResetPlacement()
  self._point = nil
  self._scale = 1
  Placement.Clear("hud")
  local applied = true
  if self.frame then applied = self:_applyPlacement() end
  return true, applied
end

function HUD:SetVisibleSteps(count)
  local n = math.floor(tonumber(count) or 3)
  if n < 1 then n = 1 end
  if n > 5 then n = 5 end
  self._visibleSteps = n
  local store = getDbStore()
  if store then store.visibleSteps = n end
  self:Refresh()
  return self._visibleSteps
end

function HUD:GetVisibleSteps()
  return self._visibleSteps
end

------------------------------------------------------------------------------------------------------------------
-- Progress (XP/h, ETA, bar)
------------------------------------------------------------------------------------------------------------------

function HUD:_updateEtaLabel()
  if not self.etaLabel then return end
  local level = readUnitNumber("UnitLevel", "player")
  if level ~= nil then
    self.etaLabel:SetText(format(L("HUD_ETA_LEVEL", "Est. time to level %d"), level + 1))
  else
    self.etaLabel:SetText(L("HUD_ETA", "Est. time"))
  end
end

-- The XP bar: experience inside the current level from the client (guarded), else the last values the route gave.
function HUD:_updateXp()
  if not self.xpBar then return end
  local cur, mx = readUnitNumber("UnitXP", "player"), readUnitNumber("UnitXPMax", "player")
  if cur == nil or mx == nil or mx <= 0 then
    cur, mx = self._cur, self._max
  end
  if cur ~= nil and mx ~= nil and mx > 0 then
    self._progressRatio = math.max(0, math.min(1, cur / mx))
  end
  self.xpBar:SetValue(self._progressRatio)
  self:_updateEtaLabel()
end

-- xpPerHour: the plan's rate; currentXp / maxXp: the character's experience in the level; etaSeconds: the time to the next
-- level (nil when unknown: it is then the missing xp divided by the plan's xp/h).
function HUD:UpdateProgress(xpPerHour, currentXp, maxXp, etaSeconds)
  local xph = math.floor(tonumber(xpPerHour) or 0)
  local cur = tonumber(currentXp) or 0
  local mx = tonumber(maxXp) or 1
  if mx <= 0 then mx = 1 end
  local eta = tonumber(etaSeconds)
  if (eta == nil or eta < 0) and xph > 0 and mx > cur then
    eta = (mx - cur) / xph * 3600
  end
  if eta ~= nil and eta < 0 then eta = nil end
  self._xph, self._cur, self._max, self._eta = xph, cur, mx, eta
  local pct = math.floor((cur / mx) * 100 + 0.5)
  self._progressRatio = math.max(0, math.min(1, cur / mx))
  self._progressText = format(L("HUD_PROGRESS", "XP/hr: %d (%d%%) | ETA: %s"), xph, pct, formatEta(eta))
  if self.xphValue then
    self.xphValue:SetText(HUD.FormatXpPerHour(xph))
    self.etaValue:SetText(HUD.FormatDuration(eta))
    self:_updateXp()
  end
  return self._progressText
end

function HUD:GetProgressText()
  return self._progressText or L("HUD_PROGRESS_NONE", "XP/hr: -- | ETA: --")
end

------------------------------------------------------------------------------------------------------------------
-- Route
------------------------------------------------------------------------------------------------------------------

function HUD:SetSteps(steps)
  if not self._initialized then self:Init() end
  self._steps = type(steps) == "table" and steps or {}
  self:Refresh()
  -- the secure buttons act on the first step: a step without an item or a target (or an empty route) clears them, so they
  -- never act on the previous step. Queued in combat like every other secure change.
  local first = self._steps[1]
  local item = stepQuestItem(first)
  self._questItemSpec = item
  if item then
    self:QueueQuestItem(item)
  else
    self:ClearQuestItem()
  end
  if first and sanitizeTargetName(first.targetName) then
    self:QueueTarget(first.targetName)
  else
    self:ClearTarget()
  end
end

-- Fills the objective rows of the card. `list` has at most MAX_OBJECTIVES entries.
function HUD:_fillObjectives(list)
  for i = 1, MAX_OBJECTIVES do
    local row = self.card.rows[i]
    local o = list[i]
    if o then
      row.box:SetDone(o.done)
      row.text:SetText(o.text)
      row.text:SetTextColor(unpack(ns.UI.Skin.Colors[o.done and "successFg" or "text"]))
      if o.need ~= nil and o.have ~= nil then
        row.count:SetText(format("%d/%d", o.have, o.need))
        row.count:SetTextColor(unpack(ns.UI.Skin.Colors[o.done and "successFg" or "muted"]))
      else
        row.count:SetText("")
      end
    end
  end
end

-- The label and the subtitle of the card for the current step (text only). The subtitle starts with the level of the quest
-- ("Lvl 12 . min 10", coloured by difficulty, Skin.QuestLevelText), then the NPC and the zone. `playerLevel` is the level
-- the player has just reached (PLAYER_LEVEL_UP), when UnitLevel may not say it yet.
function HUD.StepSubtitle(step, kind, playerLevel)
  local parts = {}
  local episode = type(step.episode) == "table" and step.episode or nil
  if episode then
    local level = ns.UI.Skin.QuestLevelText(episode.level, episode.minLevel, playerLevel)
    if level then parts[#parts + 1] = level end
  end
  local item = HUD.StartItem(step, kind)
  if item then
    local label = "#" .. tostring(item)
    if ns.Names and type(ns.Names.ItemName) == "function" then
      local ok, name, loaded = pcall(ns.Names.ItemName, item, { noRequest = true })
      if ok and loaded == true and plainString(name) and name ~= "" then label = name end
    end
    parts[#parts + 1] = format(L("HUD_START_ITEM", "Use %s in your bags"), label)
  else
    local npc = npcLabel(step, kind)
    if npc then parts[#parts + 1] = npc end
    local zone = zoneLabel(step)
    if zone then parts[#parts + 1] = zone end
  end
  return table.concat(parts, BULLET)
end

function HUD.CurrentStepLabel(kind)
  return ns.UI.Skin.Upper(format("%s %d%s%s", L("HUD_STEP", "Step"), 1, BULLET, HUD.KindLabel(kind)))
end

function HUD:_fillCardTexts(step, kind, playerLevel)
  local card = self.card
  card.stepLabel:SetText(HUD.CurrentStepLabel(kind))
  card.subtitle:SetText(HUD.StepSubtitle(step, kind, playerLevel))
  self._cardKind = kind
end

-- Text only (safe in combat): the card of the current step is written again, e.g. after the player levels up.
function HUD:_redrawCardTexts(playerLevel)
  local step = self._cardStep
  if not self._initialized or not step or not self.card then return end
  self:_fillCardTexts(step, HUD.StepKind(step), playerLevel)
end

-- Called on QUEST_LOG_UPDATE: the kind and the objectives of the current step are read again; no replan. The card is
-- rebuilt (Refresh, queued in combat) only when the layout changes.
function HUD:RefreshObjectives()
  if not self._initialized then return end
  local step = self._cardStep -- the step the card shows (a route set in combat is not drawn yet)
  if not step then return end
  local kind = HUD.StepKind(step)
  -- the special item of the quest can come or go with the log: the button follows (queued in combat)
  if self._steps[1] == step then
    local item = stepQuestItem(step, kind)
    if item ~= self._questItemSpec then
      self._questItemSpec = item
      if item then self:QueueQuestItem(item) else self:ClearQuestItem() end
    end
  end
  local list = readObjectives(step.id, MAX_OBJECTIVES)
  -- the note about unknown objective places comes and goes with the kind, and it changes the height of the card
  if #list ~= #self._objectives or HUD.ObjectivesUnknown(step, kind) ~= (self._noteShown == true) then
    return self:Refresh()
  end
  for i, objective in ipairs(list) do
    local old = self._objectives[i]
    if (objective.need == nil) ~= (old.need == nil) then return self:Refresh() end
  end
  local previous = self._objectives
  self._objectives = list
  self:_fillObjectives(list)
  local function needsSpace(fs)
    return fs:GetHeight() > 16 or (fs.IsTruncated and fs:IsTruncated())
  end
  for i, objective in ipairs(list) do
    if objective.text ~= previous[i].text and needsSpace(self.card.rows[i].text) then return self:Refresh() end
  end
  if kind ~= self._cardKind then
    local before = self.card.subtitle:GetText()
    self:_fillCardTexts(step, kind)
    if before ~= self.card.subtitle:GetText() and needsSpace(self.card.subtitle) then return self:Refresh() end
  end
end

function HUD:_layoutGuide(wp, top)
  local guide, pt = self.guideCard, wp.point
  local trip = wp.journey and ns.Journey.active
  place(guide, self.frame, "TOPLEFT", PAD_X, top)
  guide.kind:SetText(wp.kindText .. BULLET .. (trip and trip.goal.name or L("NAV_ACTIVE", "Priority destination")))
  guide.title:SetText(wp.label)
  local y = CARD_PAD + 16 + fitText(guide.title, 18) + 2
  local coords = format("%.1f / %.1f", pt.x, pt.y)
  if ns.activeLocale == "esES" then coords = coords:gsub("%.", ",") end
  guide.zone:SetText(trip and trip.note or (ns.Names.MapName(pt.mapId) .. BULLET .. coords))
  place(guide.zone, guide, "TOPLEFT", CARD_PAD, y)
  y = y + fitText(guide.zone, 16) + 10
  place(guide.resume, guide, "TOPRIGHT", -CARD_PAD, y)
  local here = not trip and ns.Journey and ns.Journey.Enabled() and ns.Journey.Position()
  if trip or (here and pt.mapId~=here.mapId) then
    guide.trip:SetText(trip and ns.V5.T("Recorrido","Journey") or ns.V5.T("Cómo llegar","Directions"))
    place(guide.trip, guide, "TOPLEFT", CARD_PAD, y)
    guide.trip:Show()
  else guide.trip:Hide() end
  if trip and trip.source=="route" then guide.resume:Hide() else guide.resume:Show() end
  local step = trip and trip.source=="route" and self._steps[1]
  guide.skip.step = step or nil
  if step and type(step.id) == "number" then
    place(guide.skip, guide, "TOPRIGHT", -CARD_PAD, y)
    guide.skip:Show()
  else guide.skip:Hide() end
  guide:SetHeight(y + BTN_H + CARD_PAD)
  guide:Show()
  return top + guide:GetHeight()
end

-- Rebuilds the whole panel from the route. Structural changes (sizes, anchors, show and hide of frames that contain a
-- secure button) never happen in combat: the call is queued and PLAYER_REGEN_ENABLED runs it.
function HUD:Refresh()
  if not self._initialized then return end
  if inCombat() then
    self._pendingFrame.refresh = true
    return false
  end
  self._pendingFrame.refresh = nil
  local Skin = ns.UI.Skin
  local frame, card = self.frame, self.card
  local steps = self._steps
  local first = steps[1]

  -- header: the preset pill follows the stored strategy
  self:_updatePreset()

  local bottom -- y of the bottom of the content
  local arrow = ns.UI.Arrow
  local wp = arrow and arrow.DisplayedGuide and arrow:DisplayedGuide()
  for _, w in ipairs({ self.xphLabel, self.xphValue, self.etaLabel, self.etaValue, self.xpBar }) do
    if first then w:Show() else w:Hide() end
  end
  if not wp then self.guideCard:Hide() end
  self.waitBtn:Hide()
  if wp then
    self.emptyText:Hide()
    self.skipBtn:Hide()
    card:Hide()
    self._cardStep, self._cardKind, self._objectives, self._noteShown = nil, nil, {}, false
    bottom = self:_layoutGuide(wp, first and self._cardTop or PAD_Y + HEADER_H + GAP)
  elseif first then
    self.emptyText:Hide()
    card:Show()

    local kind = HUD.StepKind(first)
    local list = readObjectives(first.id, MAX_OBJECTIVES)
    self._cardStep = first
    self._objectives = list
    -- only a quest (a number id) can be left out of the route; a synthetic episode has nothing to put on the list
    if type(first.id) == "number" then self.skipBtn:Show() else self.skipBtn:Hide() end
    local wait = kind == "accept" and ns.RouteBlock and ns.RouteBlock.CanWait(first.id)
    if wait then self.waitBtn:Show() end
    card.stepLabel:SetWidth(CARD_INNER_W - SKIP_W - SKIP_GAP - (wait and WAIT_W + SKIP_GAP or 0))
    card.title:SetText(stepTitle(first))
    self:_fillCardTexts(first, kind)
    self:_fillObjectives(list)
    local subtitleY = CARD_PAD + 16 + fitText(card.title, 18) + 2
    place(card.subtitle, card, "TOPLEFT", CARD_PAD, subtitleY)
    local contentY = subtitleY + fitText(card.subtitle, 16)
    local rows = #list
    if rows > 0 then contentY = contentY + 8 end
    for i = 1, MAX_OBJECTIVES do
      local row = card.rows[i]
      if i <= rows then
        row.text:SetWidth(list[i].need and OBJ_TEXT_W or (CARD_INNER_W - 22))
        place(row.box, card, "TOPLEFT", CARD_PAD, contentY + 2)
        place(row.text, card, "TOPLEFT", CARD_PAD + 14 + 8, contentY)
        place(row.count, card, "TOPRIGHT", -CARD_PAD, contentY)
        row.box:Show()
        row.text:Show()
        row.count:Show()
        contentY = contentY + fitText(row.text, 16) + (OBJ_ROW_H - 16)
      else
        row.box:Hide()
        row.text:Hide()
        row.count:Hide()
      end
    end
    -- a quest to complete whose objectives have no coordinates says the location is unknown
    local showNote = HUD.ObjectivesFallback(first, kind) ~= nil
    self._noteShown = showNote
    if showNote then
      card.note:SetText(L("HUD_OBJ_UNKNOWN", "Objective location unknown: search the zone"))
      place(card.note, card, "TOPLEFT", CARD_PAD, contentY + 6)
      card.note:Show()
      contentY = contentY + 6 + NOTE_H
    else
      card.note:SetText("")
      card.note:Hide()
    end
    local btnY = contentY + 10
    place(card.btnRow, card, "TOPLEFT", CARD_PAD, btnY)
    local cardH = btnY + BTN_H + CARD_PAD
    card:SetHeight(cardH)
    bottom = self._cardTop + cardH
  end

  if first or wp then
    -- The first planned quest is still next while following a guide.
    local offset = wp and 0 or 1
    local count = math.max(0, math.min(self._visibleSteps, #steps - offset, MAX_NEXT))
    local y = bottom + GAP
    if count > 0 then
      place(self.nextLabel, frame, "TOPLEFT", PAD_X, y)
      self.nextLabel:Show()
      y = y + NEXT_LABEL_H + NEXT_LABEL_GAP
    else
      self.nextLabel:Hide()
    end
    for i = 1, MAX_NEXT do
      local row = self._nextRows[i]
      if i <= count then
        local step = steps[i + offset]
        row.step = step
        row.target = stepTarget(step)
        row.idx:SetText(tostring(i + offset))
        row.text:SetText(format("%s: %s", HUD.KindLabel(HUD.StepKind(step)), stepTitle(step)))
        place(row.idx, frame, "TOPLEFT", PAD_X, y)
        place(row.text, frame, "TOPLEFT", PAD_X + NEXT_IDX_W + 8, y)
        place(row.dist, frame, "TOPRIGHT", -PAD_X, y)
        row.idx:Show()
        row.text:Show()
        row.dist:Show()
        local height = fitText(row.text, 16) + (NEXT_ROW_H - 16)
        if type(step.id) == "number" then
          place(row.btn, frame, "TOPLEFT", PAD_X, y)
          row.btn:SetSize(INNER_W, height)
          row.btn:Show()
        else row.btn:Hide() end
        y = y + height
      else
        row.step, row.target = nil, nil
        row.btn:Hide()
        row.idx:Hide()
        row.text:Hide()
        row.dist:Hide()
      end
    end
    if count > 0 then bottom = y - (NEXT_ROW_H - 16) end
  else
    -- no route: a compact state
    self.nextLabel:Hide()
    card:Hide()
    for i = 1, MAX_NEXT do
      local row = self._nextRows[i]
      row.step, row.target = nil, nil
      row.btn:Hide()
      row.idx:Hide()
      row.text:Hide()
      row.dist:Hide()
    end
    self._objectives = {}
    self._cardStep = nil
    self._noteShown = false
    self.skipBtn:Hide()
    local top = PAD_Y + HEADER_H + GAP
    place(self.emptyText, frame, "TOPLEFT", PAD_X, top)
    self.emptyText:Show()
    bottom = top + 16
  end

  -- the accepted quests the plan left out (hidden with none)
  bottom = self:_layoutOffRoute(bottom)
  if ns.V5 and ns.V5.PinnedMaterials then bottom=ns.V5.PinnedMaterials(frame,INNER_W,bottom) end

  -- footer: the coach suggestions (hidden with none)
  local suggestions = (not ns.V5 or ns.V5.Enabled("companion")) and HUD.SuggestionCount() or 0
  if suggestions > 0 then
    local divY = bottom + GAP
    place(self.footerDivider, frame, "TOPLEFT", PAD_X, divY)
    self.footerDivider:SetWidth(INNER_W)
    local rowY = divY + 1 + 12
    place(self.footerDot, frame, "TOPLEFT", PAD_X, rowY + 7)
    place(self.footerText, frame, "TOPLEFT", PAD_X + 8 + 8, rowY + 3)
    place(self.footerBtn, frame, "TOPRIGHT", -PAD_X, rowY)
    local r, g, b = Skin.GetAccent()
    self.footerDot:SetVertexColor(r, g, b, 1)
    self.footerText:SetText(format(
      suggestions == 1 and L("HUD_SUGGESTION_ONE", "%d coach suggestion") or L("HUD_SUGGESTIONS", "%d coach suggestions"),
      suggestions
    ))
    self.footerDivider:Show()
    self.footerDot:Show()
    self.footerText:Show()
    self.footerBtn:Show()
    bottom = rowY + FOOTER_H
  else
    self.footerDivider:Hide()
    self.footerDot:Hide()
    self.footerText:Hide()
    self.footerBtn:Hide()
  end
  self._suggestions = suggestions

  frame:SetHeight(bottom + PAD_Y)
  self:_updateDistances()
  self:_updateXp()
  if self.xphValue and self._xph ~= nil then
    self.xphValue:SetText(HUD.FormatXpPerHour(self._xph))
    self.etaValue:SetText(HUD.FormatDuration(self._eta))
  end
  -- the "why" panel, when open, follows the route and stays on the place it was opened for (the last step that exists when
  -- the route got shorter)
  local Why = ns.UI.Why
  if Why and type(Why.Update) == "function" then
    local index = math.max(1, math.min(tonumber(Why.index) or 1, #steps))
    Why:Update(self:_whyStep(index), index)
  end
  return true
end

-- The preset pill shows the stored strategy; only a change touches it.
function HUD:_updatePreset()
  if not self.presetPill then return end
  local id = currentPresetId()
  if id ~= self._lastPreset then
    self._lastPreset = id
    self.presetPill:SetLabel(HUD.PresetName(id))
  end
end

-- The right column of a next-list row: the distance from the player ("here" within 30 yards), else the step's minutes.
function HUD:_rowRightText(row)
  local step = row.step
  if not step then return "" end
  local Geo = ns.Geo
  if row.target and Geo and type(Geo.DistanceYards) == "function" then
    local player = playerPoint()
    if player then
      local ok, yards = pcall(Geo.DistanceYards, player, row.target)
      yards = ok and plainNumber(yards) or nil
      if yards ~= nil then
        if yards <= HERE_YARDS then return L("HUD_HERE", "here") end
        return HUD.FormatDistance(yards)
      end
    end
  end
  local minutes = plainNumber(step.totalMinutes)
  if minutes ~= nil and minutes >= 0 then
    return HUD.FormatDuration(minutes * 60)
  end
  return ""
end

function HUD:_updateDistances()
  for i = 1, MAX_NEXT do
    local row = self._nextRows[i]
    if row and row.step then
      row.dist:SetText(self:_rowRightText(row))
    end
  end
  for _, row in ipairs(self._offRows) do
    if row.entry then
      row.dist:SetText(HUD._offDistanceText(row.entry))
    end
  end
end

------------------------------------------------------------------------------------------------------------------
-- Accepted quests the plan left out
------------------------------------------------------------------------------------------------------------------

local OFF_REASON_KEYS = {
  dungeon = { "STEP_KIND_DUNGEON", "Dungeon" },
  group = { "STEP_KIND_GROUP", "Group" },
  raid = { "STEP_KIND_RAID", "Raid" },
  far = { "HUD_OFF_FAR", "far away" },
  lowValue = { "HUD_OFF_LOW", "low XP for the time" },
  tooHigh = { "HUD_OFF_HIGH", "level too high" },
  noPoint = { "HUD_OFF_NOPOINT", "no known location" },
  notChosen = { "HUD_OFF_NOTCHOSEN", "not in the plan now" },
}

-- The short, localized reason of an off-route entry (an unknown reason reads as "not in the plan now").
function HUD.OffRouteReasonText(reason)
  local entry = OFF_REASON_KEYS[reason] or OFF_REASON_KEYS.notChosen
  return L(entry[1], entry[2])
end

-- The distance column of an entry: from the player ("here" within 30 yards), else the yards the plan measured, else "".
function HUD._offDistanceText(entry)
  local mapId, x, y = plainNumber(entry.mapId), plainNumber(entry.x), plainNumber(entry.y)
  if mapId == nil or x == nil or y == nil then return "" end
  local Geo = ns.Geo
  local player = playerPoint()
  local yards = nil
  if player and Geo and type(Geo.DistanceYards) == "function" then
    local target = { mapId = mapId, x = x, y = y, worldMap = entry.worldMap, wx = entry.wx, wy = entry.wy }
    local ok, d = pcall(Geo.DistanceYards, player, target)
    yards = ok and plainNumber(d) or nil
  end
  yards = yards or plainNumber(entry.distanceYards)
  if yards == nil then return "" end
  if yards <= HERE_YARDS then return L("HUD_HERE", "here") end
  return HUD.FormatDistance(yards)
end

-- Replaces the list (Route:Push, once per plan; plans come often: every quest-log, zone or XP change replans after 1.5 s).
-- The player's pick outlives them while its quest is still on the list with a place and the arrow still points at it: the
-- arrow and the pin follow the fresh entry (its point may have changed; an unchanged point leaves the arrow as it is). A
-- chat link that took the arrow ends the pick (row and pin go, the link stays). A quest that left the list (it entered the plan, or left the log) or
-- lost its place drops the pick: the arrow and the pin go back to the route. Whether the section is open is the player's
-- choice and stays.
function HUD:SetOffRoute(list)
  if not self._initialized then self:Init() end
  local clean = {}
  if type(list) == "table" then
    for _, entry in ipairs(list) do
      if type(entry) == "table" and entry.id ~= nil and #clean < MAX_OFF_STORED then
        clean[#clean + 1] = entry
      end
    end
  end
  self._offRoute = clean
  local picked = self._offSelected
  if picked ~= nil then
    local fresh = nil
    for _, entry in ipairs(clean) do
      if entry.id == picked then
        fresh = entry
        break
      end
    end
    local arrow, pins = ns.UI.Arrow, ns.UI.MapPins
    if fresh and plainNumber(fresh.mapId) ~= nil and plainNumber(fresh.x) ~= nil and plainNumber(fresh.y) ~= nil
      and arrow and type(arrow.SetOffRouteTarget) == "function" then
      if arrow:GetSource() == "offRoute" then
        -- same point: only the label follows (Arrow keeps the arrived state); a moved point is a new target
        arrow:SetOffRouteTarget(fresh)
        if pins and type(pins.SetOffRoutePin) == "function" then pcall(pins.SetOffRoutePin, pins, fresh) end
      else
        -- a chat link (or the route) took the arrow since the pick: the pick is over, and the link stays
        self:_clearOffRouteSelection(false)
      end
    else
      self:_clearOffRouteSelection(true)
    end
  end
  self:Refresh()
end

function HUD:GetOffRoute()
  local copy = {}
  for i, entry in ipairs(self._offRoute) do copy[i] = entry end
  return copy
end

function HUD:IsOffRouteExpanded()
  return self._offExpanded == true
end

-- Opens or closes the section. The layout is the HUD's Refresh, which waits for the end of combat.
function HUD:ToggleOffRoute()
  if not self._initialized then self:Init() end
  self._offExpanded = not self._offExpanded
  self:Refresh()
  return self._offExpanded
end

-- The id of the entry the arrow and the pin point at, or nil.
function HUD:GetSelectedOffRoute()
  return self._offSelected
end

-- Drops the pick: the pin goes, and the arrow (when it points at the pick) goes back to the route's first target.
function HUD:_clearOffRouteSelection(restoreRoute)
  if self._offSelected == nil then return false end
  self._offSelected = nil
  local pins = ns.UI.MapPins
  if pins and type(pins.SetOffRoutePin) == "function" then pcall(pins.SetOffRoutePin, pins, nil) end
  local arrow = ns.UI.Arrow
  if arrow and type(arrow.GetSource) == "function" and arrow:GetSource() == "offRoute" then
    arrow:ClearWaypoint()
    if restoreRoute and type(arrow.SyncFromSteps) == "function" then pcall(arrow.SyncFromSteps, arrow, self._steps) end
  end
  return true
end

-- A click on an entry: the arrow and a map pin target that quest. The pick stays across plans while the quest is on the list
-- with a place; it ends when the quest enters the plan or leaves the log, when a chat link takes the arrow, or when the entry
-- is clicked again
-- (then they go back to the route). An entry with no place cannot be pointed at: nothing happens. Plain frames only, so it
-- works in combat; the highlight of the row follows with the next Refresh.
function HUD:SelectOffRoute(id)
  if not self._initialized then self:Init() end
  local entry = nil
  for _, e in ipairs(self._offRoute) do
    if e.id == id then
      entry = e
      break
    end
  end
  if not entry then return false end
  if entry.reason == "dungeon" or entry.reason == "group" or entry.reason == "raid" then
    local shell = ns.UI.Shell
    if not shell or (InCombatLockdown and InCombatLockdown()) then return false end
    shell:Show()
    shell:SelectSection("chains", { cardKind = "quest", cardId = id })
    return true
  end
  if self._offSelected == id then
    self:_clearOffRouteSelection(true)
    self:Refresh()
    return true
  end
  if plainNumber(entry.mapId) == nil or plainNumber(entry.x) == nil or plainNumber(entry.y) == nil then return false end
  local arrow = ns.UI.Arrow
  if not (arrow and type(arrow.SetOffRouteTarget) == "function" and arrow:SetOffRouteTarget(entry)) then return false end
  local pins = ns.UI.MapPins
  if pins and type(pins.SetOffRoutePin) == "function" then pcall(pins.SetOffRoutePin, pins, entry) end
  self._offSelected = id
  self:Refresh()
  return true
end

-- Lays the section out below `bottom` (the y of the bottom of the content) and returns the new bottom. Called by Refresh.
function HUD:_layoutOffRoute(bottom)
  local frame = self.frame
  local list = self._offRoute
  local header = self._offHeader
  local pages = math.ceil(#list / MAX_OFF)
  self._offPage = math.max(1, math.min(self._offPage, pages))
  local showPager = self._offExpanded and pages > 1
  local width = showPager and INNER_W - 64 or INNER_W
  header:SetWidth(width)
  header.label:SetWidth(width)
  if showPager then
    self._offPager.label:SetText(format("%d / %d  >", self._offPage, pages))
    self._offPager:Show()
  else
    self._offPager:Hide()
  end
  if #list == 0 then
    header:Hide()
    for _, row in ipairs(self._offRows) do
      row.entry = nil
      row.btn:Hide()
    end
    return bottom
  end
  local y = bottom + GAP
  place(header, frame, "TOPLEFT", PAD_X, y)
  header.label:SetText(format("%s%s", self._offExpanded and "- " or "+ ", format(L("HUD_OFF_ROUTE", "Accepted, off the route (%d)"), #list)))
  header:Show()
  y = y + OFF_HEAD_H
  local Skin = ns.UI.Skin
  local ar, ag, ab = Skin.GetAccent()
  for i, row in ipairs(self._offRows) do
    local entry = self._offExpanded and list[(self._offPage - 1) * MAX_OFF + i] or nil
    if row.btn.EnableMouseWheel then row.btn:EnableMouseWheel(not not showPager) end
    row.entry = entry
    if entry then
      place(row.btn, frame, "TOPLEFT", PAD_X, y)
      row.title:SetText(plainString(entry.title) or tostring(entry.id))
      if self._offSelected == entry.id then
        row.title:SetTextColor(ar, ag, ab, 1)
      else
        row.title:SetTextColor(unpack(Skin.Colors.text))
      end
      row.dist:SetText(HUD._offDistanceText(entry))
      row.reason:SetText(HUD.OffRouteReasonText(entry.reason))
      row.btn:Show()
      y = y + OFF_ROW_H + OFF_ROW_GAP
    else
      row.btn:Hide()
    end
  end
  if self._offExpanded then y = y - OFF_ROW_GAP end
  return y
end

function HUD:_onUpdate(elapsed)
  local dt = plainNumber(elapsed)
  if dt == nil then return end
  self._acc = (self._acc or 0) + dt
  if self._acc < UPDATE_INTERVAL then return end
  self._acc = 0
  self:_updateDistances()
  self:_updatePreset()
end

-- The OnUpdate script exists only while the HUD is shown.
function HUD:_setUpdating(on)
  if not self.frame then return end
  if on then
    self._acc = UPDATE_INTERVAL -- the first tick refreshes at once
    self.frame:SetScript("OnUpdate", function(_, elapsed) self:_onUpdate(elapsed) end)
  else
    self.frame:SetScript("OnUpdate", nil)
  end
end

-- "Ver": opens the window at the coach section.
function HUD:OpenCoach()
  local Shell = ns.UI and ns.UI.Shell
  if not Shell then return false end
  if type(Shell.Show) == "function" then pcall(Shell.Show, Shell) end
  if type(Shell.SelectSection) == "function" then pcall(Shell.SelectSection, Shell, "coach") end
  return true
end

------------------------------------------------------------------------------------------------------------------
-- Secure buttons: attributes are queued in combat
------------------------------------------------------------------------------------------------------------------

-- _pendingSecure.questItem / .target: nil = nothing pending, a string = set it, false = clear it.
function HUD:_applyQuestItemNow(itemSpec)
  if not self.questItemBtn then
    self._pendingSecure.questItem = itemSpec
    return false
  end
  if itemSpec == false then
    self.questItemBtn:SetAttribute("type", nil)
    self.questItemBtn:SetAttribute("item", nil)
    setButtonActive(self.questItemBtn, false)
    self:_arrangeSecureButtons()
    return true
  end
  self.questItemBtn:SetAttribute("type", "item")
  self.questItemBtn:SetAttribute("item", itemSpec)
  setButtonActive(self.questItemBtn, true)
  self:_arrangeSecureButtons()
  return true
end

function HUD:_applyTargetNow(targetName)
  if not self.targetBtn then
    self._pendingSecure.target = targetName
    return false
  end
  if targetName == false then
    self.targetBtn:SetAttribute("type", nil)
    self.targetBtn:SetAttribute("macrotext", nil)
    setButtonActive(self.targetBtn, false)
    self:_arrangeSecureButtons()
    return true
  end
  self.targetBtn:SetAttribute("type", "macro")
  self.targetBtn:SetAttribute("macrotext", "/targetexact " .. targetName)
  setButtonActive(self.targetBtn, true)
  self:_arrangeSecureButtons()
  return true
end

-- The use-item button stops acting on anything (the step has no quest item). Queued in combat.
function HUD:ClearQuestItem()
  if not self._initialized then self:Init() end
  if inCombat() then
    self._pendingSecure.questItem = false
    return false, "deferred"
  end
  self._pendingSecure.questItem = nil
  return self:_applyQuestItemNow(false)
end

-- The target button stops acting on anything (the step has no target). Queued in combat.
function HUD:ClearTarget()
  if not self._initialized then self:Init() end
  if inCombat() then
    self._pendingSecure.target = false
    return false, "deferred"
  end
  self._pendingSecure.target = nil
  return self:_applyTargetNow(false)
end

function HUD:QueueQuestItem(itemSpec)
  if not self._initialized then self:Init() end
  local clean = sanitizeTargetName(itemSpec)
  if not clean then return false end
  if InCombatLockdown and InCombatLockdown() then
    self._pendingSecure.questItem = clean
    return false, "deferred"
  end
  self._pendingSecure.questItem = nil
  return self:_applyQuestItemNow(clean)
end

function HUD:QueueTarget(targetName)
  if not self._initialized then self:Init() end
  local clean = sanitizeTargetName(targetName)
  if not clean then return false end
  if InCombatLockdown and InCombatLockdown() then
    self._pendingSecure.target = clean
    return false, "deferred"
  end
  self._pendingSecure.target = nil
  return self:_applyTargetNow(clean)
end

function HUD:HasPendingSecureUpdates()
  return (self._pendingSecure.questItem ~= nil) or (self._pendingSecure.target ~= nil)
    or (next(self._pendingFrame) ~= nil)
end

function HUD:FlushPendingSecureUpdates()
  if InCombatLockdown and InCombatLockdown() then
    return false
  end
  local flushed = false
  if next(self._pendingFrame) ~= nil then
    local wantRefresh = self._pendingFrame.refresh
    -- a drag that ended in combat first (it reads where the frame is), then the saved place and scale
    if self._pendingFrame.dragStop then self:_endDrag(self.frame) end
    if self._pendingFrame.placement then self:_applyPlacement() end
    self:_layoutSecureButtons()
    self:_applyLockState()
    self:_applyVisibility()
    if wantRefresh then self:Refresh() end
    flushed = true
  end
  if self._pendingSecure.questItem ~= nil then
    local val = self._pendingSecure.questItem
    self._pendingSecure.questItem = nil
    self:_applyQuestItemNow(val)
    flushed = true
  end
  if self._pendingSecure.target ~= nil then
    local val = self._pendingSecure.target
    self._pendingSecure.target = nil
    self:_applyTargetNow(val)
    flushed = true
  end
  return flushed
end

------------------------------------------------------------------------------------------------------------------
-- "Why this step?": the plain text breakdown here, the panel in UI/Why.lua
------------------------------------------------------------------------------------------------------------------

function HUD:BuildWhyBreakdown(step)
  local exp = (type(step) == "table" and type(step.explanation) == "table") and step.explanation or (type(step) == "table" and step or {})
  local utilityPerMin = tonumber(exp.utilityPerMin) or 0
  local questXp = tonumber(exp.questXp) or 0
  local mobXp = tonumber(exp.mobXp) or 0
  local gearEqXp = tonumber(exp.gearEqXp) or 0
  local travelSeconds = tonumber(exp.travelSeconds) or 0
  local combatSeconds = tonumber(exp.combatSeconds) or 0
  local opportunityCost = tonumber(exp.opportunityCost) or 0
  local reasons = type(exp.reasons) == "table" and exp.reasons or {}

  local lines = {
    "Why this step? " .. tostring((type(step) == "table" and step.title) or "Current Step"),
    format("Utility/min: %.1f", utilityPerMin),
    format(
      "Quest XP: %d | Mob XP: %d | Gear Eq XP: %d",
      math.floor(questXp + 0.5),
      math.floor(mobXp + 0.5),
      math.floor(gearEqXp + 0.5)
    ),
    format(
      "Travel: %ds | Combat: %ds | Opp. Cost: %d",
      math.floor(travelSeconds + 0.5),
      math.floor(combatSeconds + 0.5),
      math.floor(opportunityCost + 0.5)
    ),
  }
  -- the reasons in the language of the client (UI/Why.lua reads the solver's { key, fmt, args } items)
  local Why = ns.UI and ns.UI.Why
  if Why and type(Why.ReasonText) == "function" and type(Why.ReasonCount) == "function" then
    local shown = {}
    for i = 1, Why.ReasonCount(exp) do
      local text = Why.ReasonText(exp, i)
      if text then shown[#shown + 1] = text end
    end
    reasons = shown
  end
  for _, reason in ipairs(reasons) do
    tinsert(lines, "- " .. tostring(reason))
  end

  return {
    utilityPerMin = utilityPerMin,
    questXp = questXp,
    mobXp = mobXp,
    gearEqXp = gearEqXp,
    travelSeconds = travelSeconds,
    combatSeconds = combatSeconds,
    opportunityCost = opportunityCost,
    reasons = reasons,
    lines = lines,
    renderedText = table.concat(lines, "\n"),
  }
end

-- The step the card shows (the current one), else the route's first. A route set in combat is not drawn until combat ends
-- (Refresh is queued), and the "why" panel follows the card, not the queued route. index > 1 reads the route.
function HUD:_whyStep(stepIndex)
  if stepIndex == nil or stepIndex == 1 then
    return self._cardStep or self._steps[1]
  end
  return self._steps[stepIndex]
end

-- "Exclude": the quest of the step the card shows goes on the character's not-available list, like the window's
-- "Exclude quest" (ns.RouteBlock.BlockStep, Init.lua: list, re-push, replan, chat message). Plain button, so it works in combat;
-- in combat the card is redrawn when combat ends (Repush hands the route to SetSteps, whose Refresh is queued). A quest that
-- is already on the list (a second click before the redraw) is not blocked or announced again.
function HUD:SkipCardStep(step)
  step = step or self._cardStep
  local block = ns.RouteBlock
  if type(step) ~= "table" or type(step.id) ~= "number" or type(block) ~= "table" or type(block.BlockStep) ~= "function" then
    return false
  end
  local list = type(block.Get) == "function" and block.Get() or nil
  if type(list) == "table" and list[step.id] == true then return false end
  local ok, id = block.BlockStep(step)
  return ok == true, id
end

-- Opens the panel (UI/Why.lua) for the step and returns the plain text breakdown of it.
function HUD:ShowWhyTooltip(stepIndex)
  if not self._initialized then self:Init() end
  local index = stepIndex or 1
  local step = self:_whyStep(index)
  local breakdown = self:BuildWhyBreakdown(step)
  local Why = ns.UI.Why
  if Why and type(Why.Show) == "function" then
    self.whyPanel = Why:Show(step, self.frame, index)
  end
  return breakdown
end

function HUD:HideWhyTooltip()
  local Why = ns.UI.Why
  if Why and type(Why.Hide) == "function" then
    Why:Hide()
  end
end

-- The "Why?" button: shows the panel for the current step, or hides it when it is already open.
function HUD:ToggleWhy()
  local Why = ns.UI.Why
  if Why and type(Why.IsShown) == "function" and Why:IsShown() then
    self:HideWhyTooltip()
    return false
  end
  self:ShowWhyTooltip(1)
  return true
end

ns.UI.HUD = HUD
ns.HUD = HUD
