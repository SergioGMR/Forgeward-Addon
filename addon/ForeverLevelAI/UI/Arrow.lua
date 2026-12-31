-- Forgeward - Waypoint arrow (Lua 5.1)
-- A 320 px card like the HUD (panel "hud", accent strip): a sunken 44 px circle with the arrow texture (the white
-- Media/Arrow file, tinted with the accent, turned with SetRotation toward the target), the kind and the title of the
-- step in the middle, the distance and the time to get there on the right.
--
-- What it points at:
--   * the route: SyncFromSteps(steps) (Init.lua's Route:Push) targets the FIRST step: at its mapId / x / y (x, y in map
--     percent 0..100), or, when that step has no point, it stays on the step with "No location" and no pointer; with
--     no step at all the arrow is hidden;
--   * a chat link {{waypoint}} / SetWaypoint / SetWaypointFromPoint: overrides the route until the next Push (or until
--     it is reached).
-- While shown, an OnUpdate throttled to 10 Hz moves it; while hidden there is no OnUpdate at all. Nothing here is
-- secure, so it keeps working in combat.
--
-- Placement (unit 4I): the card is locked by default (no mouse); /flai arrow unlock lets it be dragged, even in combat
-- (nothing protected is on it). Its place, scale and lock are saved in ForeverLevelAIDB.ui.arrow (UI/HUD.lua's
-- ns.UI.Placement validates them) and restored at login.
--
-- Follow-ups of the 4E review: a chat link stays until the route's FIRST target changes (the last one is remembered in
-- _routeTarget); the arrived state re-arms when the player is more than 25 yards from the same target again (a 2 s timer
-- watches while the card is hidden); the tick runs under pcall and three errors in a row switch it off with one warning.
--
-- Maths. Core/Geo.lua puts a position in yards with wx = north and wy = west. GetPlayerFacing is 0 facing north and
-- grows counter-clockwise (pi / 2 = west); SetRotation turns the texture counter-clockwise and the file points up. So
-- with dN (yards to the north) and dW (yards to the west) of the target:
--     bearing  = atan2(dW, dN)               -- 0 = north, pi / 2 = west, counter-clockwise like the facing
--     rotation = (bearing - facing) mod 2 pi
-- A target due north with facing 0 is 0 (up); facing west (pi / 2) it is -pi / 2 = 3 pi / 2: a clockwise quarter turn,
-- the arrow points right.
-- UNVERIFIED in game: the rotation direction of Texture:SetRotation and the facing convention on 1.60.1.
--
-- Distance and direction come from Geo (the real world distance, or the same-map percent with the default zone size);
-- on another continent / map frame Geo has no distance: the arrow shows the zone name and hides its pointer.
local ADDON_NAME, ns = ...
ns = ns or {}
ns.UI = ns.UI or {}

local Arrow = {
  _initialized = false,
  _waypoint = nil, -- { mapId, x, y (0..1), label, source = "route" | "link" | "offRoute", point = { mapId, x, y (0..100, world) }, kindText }; a route step with no point: { noLocation = true, stepId, label, kindText, source = "route" } (no point)
  _lastState = { active = false, distanceYards = 0, angle = 0, arrived = false, crossMap = false },
  _routeTarget = nil, -- { mapId, x, y } of the route's first step as of the last SyncFromSteps ({ noLocation = true, id } when it has no point); nil with no step
  _ticks = 0, -- ticks done (the tests count them)
  _acc = 0,
  _locked = true,
  _scale = 1,
  _point = nil, -- the saved place ({ point, relativePoint, x, y }); nil is the default one
  _dragging = false,
  _errors = 0, -- consecutive tick errors
  _tickDisabled = false,
  _warned = false,
  frame = nil,
  circle = nil,
  texture = nil,
  labelText = nil,
  titleText = nil,
  distanceText = nil,
  etaText = nil,
}

local ARRIVAL_YARDS = 10
local REARM_YARDS = 25 -- farther than this from the target again: the arrived state is armed once more
local REARM_CHECK_SECONDS = 2 -- how often the hidden, arrived card looks at where the player is
local MAX_TICK_ERRORS = 3
local DEFAULT_POINT = { point = "TOP", relativePoint = "TOP", x = 0, y = -110 }
local REACHED_SECONDS = 4 -- how long the arrived state stays before the arrow hides
local UPDATE_INTERVAL = 0.1 -- 10 Hz
local RUN_YARDS_PER_SECOND = 7
local DIM_ALPHA = 0.35 -- the arrow when it cannot turn (no facing)
local TWO_PI = math.pi * 2

local WIDTH, HEIGHT, PAD, CIRCLE, GAP = 320, 68, 12, 44, 10
local RIGHT_W = 90
local MID_W = WIDTH - PAD - CIRCLE - GAP - 8 - RIGHT_W - PAD

local MEDIA_ARROW = "Interface\\AddOns\\ForeverLevelAI\\Media\\Arrow"

local type, tonumber, pcall, floor, format = type, tonumber, pcall, math.floor, string.format

local function L(key, fallback)
  if type(ns.L) == "table" and ns.L[key] ~= nil then
    return ns.L[key]
  end
  return fallback or key
end

local function isSecret(v)
  local check = _G.issecretvalue
  return type(check) == "function" and check(v) and true or false
end

-- `s` cut to at most `max` bytes without splitting a multi-byte (UTF-8) letter.
local function cutUtf8(s, max)
  if #s <= max then return s end
  local cut = max
  while cut > 0 do
    local b = string.byte(s, cut + 1)
    if b and b >= 0x80 and b < 0xC0 then cut = cut - 1 else break end
  end
  return string.sub(s, 1, cut)
end

local function isSecretTbl(v)
  local check = _G.issecrettable
  return type(check) == "function" and check(v) and true or false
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

local function hud()
  return ns.UI and ns.UI.HUD
end

local function placement()
  return ns.UI and ns.UI.Placement
end

local function printMsg(msg)
  if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ccff[Forgeward]|r " .. tostring(msg))
  end
end

local function now()
  local getTime = _G.GetTime
  return type(getTime) == "function" and plainNumber(getTime()) or 0
end

local function safePlayerPos()
  local api = _G.C_Map
  if type(api) ~= "table" or not (api.GetBestMapForUnit and api.GetPlayerMapPosition) then
    return nil, nil, nil
  end
  local okMap, mapId = pcall(api.GetBestMapForUnit, "player")
  if not okMap or isSecret(mapId) or type(mapId) ~= "number" then
    return nil, nil, nil
  end
  local okPos, pos = pcall(api.GetPlayerMapPosition, mapId, "player")
  if not okPos or isSecret(pos) or isSecretTbl(pos) or type(pos) ~= "table" then
    return mapId, nil, nil
  end
  local x, y
  if pos.GetXY then
    local okXY, px, py = pcall(pos.GetXY, pos)
    if okXY then x, y = plainNumber(px), plainNumber(py) end
  else
    x, y = plainNumber(pos.x), plainNumber(pos.y)
  end
  return mapId, x, y
end
Arrow.PlayerPosition = safePlayerPos

local function safeAtan2(y, x)
  if math.atan2 then
    return math.atan2(y, x)
  end
  if x > 0 then
    return math.atan(y / x)
  elseif x < 0 and y >= 0 then
    return math.atan(y / x) + math.pi
  elseif x < 0 and y < 0 then
    return math.atan(y / x) - math.pi
  elseif x == 0 and y > 0 then
    return math.pi / 2
  elseif x == 0 and y < 0 then
    return -math.pi / 2
  end
  return 0
end

-- The player's facing in radians, or nil when the client gives none (or a secret one, as in instances).
local function safeFacing()
  local fn = _G.GetPlayerFacing
  if type(fn) ~= "function" then return nil end
  local ok, facing = pcall(fn)
  if not ok then return nil end
  return plainNumber(facing)
end

-- Yards per second: the speed the player has now when moving, else the run speed.
local function playerSpeed()
  local fn = _G.GetUnitSpeed
  if type(fn) ~= "function" then return RUN_YARDS_PER_SECOND end
  local ok, current = pcall(fn, "player")
  local speed = ok and plainNumber(current) or nil
  if speed and speed > 0 then return speed end
  return RUN_YARDS_PER_SECOND
end

------------------------------------------------------------------------------------------------------------------
-- Pure helpers (public so the tests and other modules can use them)
------------------------------------------------------------------------------------------------------------------

-- Arrow.Rotation(dN, dW, facing) -> radians in [0, 2 pi): dN yards to the north and dW yards to the west of the target.
function Arrow.Rotation(dN, dW, facing)
  return (safeAtan2(dW, dN) - facing) % TWO_PI
end

-- "29 s", "1 min 10 s", "1 h 05 min" (the units come from the locale); "--" without a time.
function Arrow.FormatEta(seconds)
  local s = plainNumber(seconds)
  if s == nil or s < 0 then return "--" end
  s = floor(s + 0.5)
  if s < 60 then
    return format(L("FMT_ETA_S", "%d s"), s)
  end
  if s < 3600 then
    return format(L("FMT_ETA_MS", "%d min %d s"), floor(s / 60), s % 60)
  end
  local h = floor(s / 3600)
  return format(L("FMT_DUR_HM", "%d h %02d min"), h, floor((s - h * 3600) / 60))
end

local function formatDistance(yards)
  local h = hud()
  if h and type(h.FormatDistance) == "function" then
    return h.FormatDistance(yards)
  end
  return format(L("FMT_YARDS", "%d yd"), floor((tonumber(yards) or 0) + 0.5))
end

local function upper(text)
  local skin = ns.UI.Skin
  if skin and skin.Upper then return skin.Upper(text) end
  return tostring(text):upper()
end

-- The capitalised kind of a step (Accept / Turn in / Complete / Travel: the HUD's own mapping).
local function kindText(step)
  local h = hud()
  if h and type(h.StepKind) == "function" and type(h.KindLabel) == "function" and type(step) == "table" then
    local ok, text, item = pcall(function()
      local kind = h.StepKind(step)
      return h.KindLabel(kind), type(h.StartItem) == "function" and h.StartItem(step, kind) or nil
    end)
    if ok and type(text) == "string" then return upper(text), item end
  end
  return upper(L("ARROW_WAYPOINT", "Waypoint"))
end

local function stepTitle(step)
  return tostring(step.title or step.label or L("HUD_STEP_FALLBACK", "Step"))
end

-- The first step of the list (a table), else nil: the route's current target, with a point or without it.
local function firstStep(steps)
  if type(steps) ~= "table" then return nil end
  for _, step in ipairs(steps) do
    if type(step) == "table" then return step end
  end
  return nil
end

local function hasPoint(step)
  return plainNumber(step.mapId) ~= nil and plainNumber(step.x) ~= nil and plainNumber(step.y) ~= nil
end

local function sameTarget(wp, mapId, x, y)
  local p = wp.point
  return p ~= nil and p.mapId == mapId and p.x == x and p.y == y
end

-- The waypoint of the route is the arrow already on this step (a located one at its point, a step with no location by id).
local function onStep(wp, step)
  if hasPoint(step) then
    return wp.noLocation ~= true and sameTarget(wp, step.mapId, step.x, step.y)
  end
  return wp.noLocation == true and wp.stepId == step.id
end

------------------------------------------------------------------------------------------------------------------
-- Construction
------------------------------------------------------------------------------------------------------------------

-- Paints the arrow: the accent (or the success colour when reached) at `alpha`. Only touches the widget on a change.
local function paintArrow(self, r, g, b, alpha)
  -- the client rejects an explicit nil (or a non-number) alpha: default it, never pass it through
  if type(alpha) ~= "number" then alpha = 1 end
  if self._tr == r and self._tg == g and self._tb == b and self._ta == alpha then return end
  self._tr, self._tg, self._tb, self._ta = r, g, b, alpha
  self.texture:SetVertexColor(r, g, b, alpha)
end

function Arrow:Init()
  if self._initialized then return self.frame end
  self._initialized = true

  local Skin = ns.UI.Skin
  local frame = CreateFrame("Frame", "FLAI_ArrowFrame", UIParent, "BackdropTemplate")
  frame:SetSize(WIDTH, HEIGHT)
  self.fullWidth,self.fullHeight,self.smallWidth=WIDTH,HEIGHT,CIRCLE+PAD*2
  frame:SetPoint(DEFAULT_POINT.point, UIParent, DEFAULT_POINT.relativePoint, DEFAULT_POINT.x, DEFAULT_POINT.y)
  frame:SetClampedToScreen(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function(f) self:_beginDrag(f) end)
  frame:SetScript("OnDragStop", function(f) self:_endDrag(f) end)
  Skin.Panel(frame, "hud")
  Skin.AccentStrip(frame)

  local circle = CreateFrame("Frame", nil, frame, "BackdropTemplate")
  circle:SetSize(CIRCLE, CIRCLE)
  circle:SetPoint("LEFT", frame, "LEFT", PAD, 0)
  Skin.Panel(circle, "sunken")
  self.circle = circle

  local icons = ns.UI.Icons
  local tex = circle:CreateTexture("FLAI_ArrowTexture", "ARTWORK")
  tex:SetSize(28, 28)
  tex:SetPoint("CENTER", circle, "CENTER", 0, 0)
  tex:SetTexture(icons and icons.Path and icons.Path("Arrow") or MEDIA_ARROW)
  self.texture = tex
  -- Keep non-directional artwork separate from the rotating arrow.
  local badge = circle:CreateTexture(nil, "ARTWORK")
  badge:SetSize(CIRCLE - 8, CIRCLE - 8)
  badge:SetPoint("CENTER", circle, "CENTER", 0, 0)
  if badge.SetTexCoord then badge:SetTexCoord(.07, .93, .07, .93) end
  badge:Hide()
  self.guideIconTexture = badge
  local ar, ag, ab = Skin.GetAccent() -- GetAccent's 4th value is the hex string, not an alpha
  paintArrow(self, ar, ag, ab, 1) -- the file is white: the colour is all the vertex tint

  local midLeft = PAD + CIRCLE + GAP
  local lbl = Skin.Text(frame, 10, "semibold", "accent")
  lbl:SetPoint("TOPLEFT", frame, "TOPLEFT", midLeft, -11)
  lbl:SetSize(MID_W, 14)
  if lbl.SetWordWrap then lbl:SetWordWrap(false) end
  self.labelText = lbl

  -- The title can wrap inside the middle column without ever displacing
  -- the distance or the pointer. No text measurement on the 10 Hz tick.
  local title = Skin.Text(frame, 14, "semibold", "value")
  title:SetPoint("TOPLEFT", lbl, "BOTTOMLEFT", 0, -2)
  title:SetSize(MID_W, 34)
  title:SetJustifyV("MIDDLE")
  title:SetWordWrap(true)
  if title.SetMaxLines then title:SetMaxLines(2) end
  self.titleText = title
  self._fontTitle, self._fontTiny = Skin.Font(14, "semibold"), Skin.Font(11, "semibold")

  local dist = Skin.Text(frame, 18, "bold", "value")
  dist:SetJustifyH("RIGHT")
  dist:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -13)
  dist:SetSize(RIGHT_W, 22)
  dist:SetJustifyV("MIDDLE")
  if dist.SetWordWrap then dist:SetWordWrap(false) end
  self.distanceText = dist
  self._fontBig, self._fontSmall = Skin.Font(18, "bold"), Skin.Font(12, "semibold")

  local eta = Skin.Text(frame, 11, "regular", "muted")
  eta:SetJustifyH("RIGHT")
  eta:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -37)
  eta:SetSize(RIGHT_W, 16)
  if eta.SetWordWrap then eta:SetWordWrap(false) end
  self.etaText = eta

  -- the OnUpdate script exists only while the card is shown
  self._onUpdateFn = function(_, elapsed) self:_onUpdate(elapsed) end
  frame:SetScript("OnShow", function(f)
    self._acc = UPDATE_INTERVAL -- the first frame ticks at once
    if not self._tickDisabled then f:SetScript("OnUpdate", self._onUpdateFn) end
  end)
  frame:SetScript("OnHide", function(f)
    f:SetScript("OnUpdate", nil)
  end)
  frame:Hide()

  self.frame = frame
  self:_initTaxi()
  local P = placement()
  if P then
    local saved = P.Store("arrow", false)
    self._point = P.SanitizePoint(saved)
    self._scale = P.ClampScale(saved and saved.scale) or 1
    if saved and type(saved.locked) == "boolean" then self._locked = saved.locked end
  end
  self:_applyLock()
  self:_applyPlacement()
  return frame
end

------------------------------------------------------------------------------------------------------------------
-- Placement: lock, drag, scale, reset. Nothing on the arrow is protected, so all of it works in combat.
------------------------------------------------------------------------------------------------------------------

-- Locked (the default): no mouse, so the card never eats a click; unlocked: it takes the mouse and is movable.
function Arrow:_applyLock()
  if not self.frame then return end
  self.frame:SetMovable(not self._locked)
  self.frame:EnableMouse(not self._locked)
end

function Arrow:SetLocked(locked)
  if not self._initialized then self:Init() end
  self._locked = not not locked
  local P = placement()
  local store = P and P.Store("arrow", true)
  if store then store.locked = self._locked end
  self:_applyLock()
  return self._locked
end

function Arrow:IsLocked()
  return self._locked
end

function Arrow:_applyPlacement()
  local P = placement()
  if not self.frame or not P then return false end
  P.Apply(self.frame, self._point, DEFAULT_POINT, self._scale)
  return true
end

function Arrow:_beginDrag(f)
  if self._locked or self._dragging or type(f.StartMoving) ~= "function" then return false end
  self._dragging = true
  f:StartMoving()
  return true
end

function Arrow:_endDrag(f)
  if not self._dragging then return false end
  self._dragging = false
  if type(f.StopMovingOrSizing) == "function" then f:StopMovingOrSizing() end
  -- the client would also keep the dragged place in its layout cache: our saved placement is the only source
  if type(f.SetUserPlaced) == "function" then f:SetUserPlaced(false) end
  local P = placement()
  local point = P and P.ReadFrame(f)
  if point then
    self._point = point
    P.Save("arrow", point)
  end
  return true
end

-- Scale MIN_SCALE..MAX_SCALE (a number or a numeric string): saved and applied; false outside the range.
function Arrow:SetScale(value)
  if not self._initialized then self:Init() end
  local P = placement()
  local scale = P and P.Scale(value)
  if not scale then return false end
  self._scale = scale
  local store = P.Store("arrow", true)
  if store then store.scale = scale end
  self:_applyPlacement()
  return scale
end

function Arrow:GetScale()
  return self._scale
end

-- The default place and scale again; the saved ones are forgotten (the lock stays).
function Arrow:ResetPlacement()
  if not self._initialized then self:Init() end
  self._point, self._scale = nil, 1
  local P = placement()
  if P then P.Clear("arrow") end
  self:_applyPlacement()
  return true
end

------------------------------------------------------------------------------------------------------------------
-- Flight-master taxi: the card is hidden while the player rides one and comes back on landing. _taxi is one more
-- "hidden" reason combined with the others (no waypoint, arrived / done) in _show; the waypoint state is kept. Plain
-- events only; nothing here is secure, so Show / Hide are fine in combat.
------------------------------------------------------------------------------------------------------------------

local TAXI_RECHECK_SECONDS = 0.5 -- UnitOnTaxi can still be false for a moment at PLAYER_CONTROL_LOST

-- UnitOnTaxi("player") as a plain boolean; a missing API, an error, a secret or a non-boolean value is false.
local function safeOnTaxi()
  local fn = _G.UnitOnTaxi
  if type(fn) ~= "function" then return false end
  local ok, value = pcall(fn, "player")
  if not ok or isSecret(value) then return false end
  return value == true
end

-- Shows the card unless the player is on a taxi (the one place that shows it).
function Arrow:_show()
  if self._combatHidden then self._combatResume=true return false end
  if self._taxi or not self.frame then return false end
  self.frame:Show()
  return true
end

-- Applies the taxi state: hides on boarding (OnHide drops the OnUpdate); on landing shows the card again only when
-- there is a waypoint that has not arrived. An arrived card that the taxi hid mid-window finishes as "done" and the
-- re-arm watch takes over, as if the tick had hidden it.
function Arrow:_setTaxi(onTaxi)
  if self._taxi == onTaxi then return end
  self._taxi = onTaxi
  if not self.frame then return end
  if onTaxi then
    if self.frame:IsShown() then self.frame:Hide() end
    return
  end
  if not self._waypoint then return end
  if self._arrivedAt then
    if not self._done then
      self._done = true
      self._lastState.active = false
      self:_watchRearm()
    end
    return
  end
  if not self.frame:IsShown() then
    self:_show()
    self:_enableTick()
  end
end

-- `recheck`: when the result is not the one the event suggests (a taxi at LOST, none at GAINED), look once more after
-- a moment. Every event bumps the generation, so an older timer does nothing.
function Arrow:_checkTaxi(recheck)
  self._taxiGen = (self._taxiGen or 0) + 1
  local generation = self._taxiGen
  local onTaxi = safeOnTaxi()
  self:_setTaxi(onTaxi)
  if recheck == nil or onTaxi == recheck then return end
  local timer = _G.C_Timer
  if type(timer) ~= "table" or type(timer.After) ~= "function" then return end
  timer.After(TAXI_RECHECK_SECONDS, function()
    if generation ~= self._taxiGen then return end
    self:_setTaxi(safeOnTaxi())
  end)
end

function Arrow:_initTaxi()
  self._taxi = safeOnTaxi() -- a reload mid-flight: the frame is hidden still, _show keeps it so
  local helper = CreateFrame("Frame")
  helper:RegisterEvent("PLAYER_CONTROL_LOST")
  helper:RegisterEvent("PLAYER_CONTROL_GAINED")
  helper:RegisterEvent("PLAYER_ENTERING_WORLD")
  helper:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_CONTROL_LOST" then
      self:_checkTaxi(true) -- may be false still: look again shortly
    elseif event == "PLAYER_CONTROL_GAINED" then
      self:_checkTaxi(false) -- may be true still: look again shortly
    else
      self:_checkTaxi(nil)
    end
  end)
  self.eventFrame = helper
end

local function setDistanceFont(self, small)
  if self._distSmall == small then return end
  self._distSmall = small
  -- When a zone replaces the distance, ETA is empty and the whole right
  -- column is available for the name. Never move the arrow or the card.
  local dist = self.distanceText
  dist:SetFontObject(small and self._fontSmall or self._fontBig)
  dist:SetWordWrap(small)
  dist:SetHeight(small and 42 or 22)
  if dist.SetMaxLines then dist:SetMaxLines(small and 2 or 1) end
end

-- Every title goes through here. A text that does not fit the two lines at 14 takes 12, then 11; measured only when
-- it changes, never on the 10 Hz tick.
local function setTitle(self, text)
  local secret = isSecret(text)
  if not secret and text == self._title then return end
  self._title = not secret and text or nil
  local title = self.titleText
  title:SetFontObject(self._fontTitle)
  title:SetText(text)
  if not title.IsTruncated then return end
  for _, smaller in ipairs({ self._fontSmall, self._fontTiny }) do
    local ok, cut = pcall(title.IsTruncated, title)
    if not ok or isSecret(cut) or not cut then return end
    title:SetFontObject(smaller)
  end
end

-- Forgets what the texts and the arrow last showed (a new target).
local function resetShown(self)
  self._watchGen = (self._watchGen or 0) + 1 -- a pending re-arm watch of the old target ends
  self._dI, self._eI, self._lastDist = nil, nil, nil
  self._noDistKey = nil
  self.guideIconTexture:Hide()
  self._arrivedAt, self._done = nil, false
  self._rot = nil
  self._tr = nil
  setDistanceFont(self, false)
  self.texture:Show()
  self.distanceText:SetText("--")
  self.etaText:SetText("")
end

------------------------------------------------------------------------------------------------------------------
-- Targets
------------------------------------------------------------------------------------------------------------------

local function dropGuide(self)
  if self._waypoint and self._waypoint.source == "guide" then
    local pins = ns.UI.MapPins
    if pins and pins.SetGuidePin then pins:SetGuidePin(nil) end
    return true
  end
end

local function refreshGuide()
  local panel = hud()
  if panel and panel.Refresh then panel:Refresh() end
end

-- Only copy the world coordinates and the guide presentation. Never retain a UI row and its callbacks.
function Arrow:_setTarget(mapId, xPct, yPct, label, source, kind, world, guide)
  local journey = guide and guide.journey
  if not journey and ns.Journey then ns.Journey.Release() end
  local replaced = not journey and source ~= "guide" and dropGuide(self)
  if not self._initialized then self:Init() end
  self._waypoint = {
    mapId = mapId,
    x = xPct / 100,
    y = yPct / 100,
    label = label,
    source = source,
    kindText = kind,
    guideKey = guide and plainString(guide.guideKey),
    guideQuestId = guide and guide.questGoal and plainNumber(guide.questGoal.questId),
    guideIcon = guide and plainNumber(guide.guideIcon),
    guideTitle = guide and plainString(guide.guideTitle),
    journey = journey,
    noLocation = journey and guide.textOnly or nil,
    instruction = journey and guide.instruction,
    point = { mapId = mapId, x = xPct, y = yPct,
      worldMap = world and world.worldMap, wx = world and world.wx, wy = world and world.wy },
  }
  resetShown(self)
  setTitle(self, self._waypoint.guideTitle or label)
  self.labelText:SetText(kind)
  self:_show()
  self:_enableTick() -- a new target is a new chance for a tick that was switched off
  pcall(self.Update, self, 0)
  if replaced or source == "guide" or journey then refreshGuide() end
  return true
end

-- Targets a route step that has NO point (a quest to complete whose objectives have no place): the card stays on the step
-- with its title and kind, "No location" where the distance goes, no pointer and no TomTom waypoint. Same life as a
-- route target (source "route"), keyed by the step id.
function Arrow:_setNoLocation(step)
  if ns.Journey then ns.Journey.Release() end
  if not self._initialized then self:Init() end
  local label, kind, item = stepTitle(step), kindText(step)
  self._waypoint = { source = "route", noLocation = true, stepId = step.id, label = label, kindText = kind, startItemId = item }
  resetShown(self)
  setTitle(self, label)
  self.labelText:SetText(kind)
  self:_show()
  self:_enableTick()
  pcall(self.Update, self, 0)
  return true
end

-- Player-selected guide destination. Do not edit the solver plan, the native
-- waypoint or TomTom. A negative instance ID is not a map coordinate.
local function navigable(point)
  if isSecret(point) or isSecretTbl(point) or type(point) ~= "table" then return false end
  if ns.Journey and not ns.Journey.Point(point) then return false end
  if point.synthetic or point.template or point.pointApprox or point.unverified or point.sample then return false end
  local m, x, y = plainNumber(point.mapId), plainNumber(point.x), plainNumber(point.y)
  return m and m > 0 and m == floor(m) and x and y and x >= 0 and x <= 100 and y >= 0 and y <= 100 and x + y > 0
end

function Arrow:GetGuide()
  local wp = self._waypoint
  return wp and wp.source == "guide" and wp or nil
end

function Arrow:DisplayedGuide()
  local wp = self._waypoint
  local a = ns.Journey and ns.Journey.active
  if wp and wp.journey and a and not (a.source=="route" and a.plan.problem) then return wp end
  return self:GetGuide()
end

function Arrow:EndGuide()
  if not self:GetGuide() or (InCombatLockdown and InCombatLockdown()) then return false end
  self:ClearWaypoint()
  self:SyncFromSteps(self._lastSteps or (ns.Route and ns.Route.steps))
  return true
end

function Arrow:SetGuide(point, label, kind, guide)
  if not navigable(point) or not plainString(label) or label == "" then return false end
  if InCombatLockdown and InCombatLockdown() then return false end
  local panel = hud()
  if panel and panel._clearOffRouteSelection then panel:_clearOffRouteSelection(false) end
  self:_setTarget(point.mapId, point.x, point.y, label, "guide",
    upper(plainString(kind) or L("NAV_ACTIVE", "Priority destination")), nil, guide)
  local pins = ns.UI.MapPins
  if pins and pins.SetGuidePin then pins:SetGuidePin(point, label) end
  return true
end

-- Only a click may change the point. Keep the list and page in view so
-- the player can compare sources, replace the choice or cancel it.
function Arrow:GuideRow(shell, item, point, label, kind)
  if not navigable(point) or item.example then return end
  if ns.Journey then
    local link = {guideKey=item.guideKey,turnin=item.turnin}
    if ns.Journey.Link(shell, link, point, label, kind, item.questGoal) then
      local key=link.guideKey or ""
      if key:find("^dungeon:") or key:find("^dungeonQuest:") or key:find("^zf:") then
        item.action,item.click,item.destination=link.action,link.click,point
        return
      end
      -- The compact cards keep their one-click precise pin, next to the journey preview.
      item.directions=link.click
    end
  end
  local wp = self:GetGuide()
  -- Item/NPC names can finish loading after the player selects a recipe.
  local key = item.guideKey
  local selected = wp and sameTarget(wp, point.mapId, point.x, point.y)
    and ((key and wp.guideKey == key) or (not key and not wp.guideKey and wp.label == label))
  item.guiding = selected or false
  item.action = selected and L("NAV_CANCEL", "Stop guiding") or L("NAV_GO", "Guide me")
  item.destination = point
  if selected then item.tone = "successFg" end
  item.click = function()
    if InCombatLockdown and InCombatLockdown() then return end
    if selected and self:GetGuide() == wp then self:EndGuide()
    else self:SetGuide(point, label, kind, item) end
    shell:RefreshRoute()
  end
end

-- A position given by a caller: x, y are 0..1 fractions or 0..100 percent (a value above 1 is a percent).
function Arrow:SetWaypoint(mapId, x, y, label)
  if not self._initialized then self:Init() end
  local mid, nx, ny = tonumber(mapId), tonumber(x), tonumber(y)
  if not mid or not nx or not ny then return false end
  local px = nx > 1 and nx or nx * 100
  local py = ny > 1 and ny or ny * 100
  local text = tostring(label or L("ARROW_WAYPOINT", "Waypoint"))
  self:_setTarget(mid, px, py, text, "link", upper(L("ARROW_WAYPOINT", "Waypoint")))

  local tomtom = _G.TomTom
  if tomtom and tomtom.AddWaypoint then
    pcall(tomtom.AddWaypoint, tomtom, mid, px / 100, py / 100, { title = text })
  end
  return true
end

-- Targets a quest point ({ mapId, x, y, worldMap, wx, wy }, x / y in 0..100): the map and position the client
-- resolves from the world position, else the stored ones (Core/Geo.lua). false when the point has neither.
function Arrow:SetWaypointFromPoint(point, label)
  if type(point) ~= "table" then return false end
  local resolved = ns.Geo and ns.Geo.ResolvePoint(point) or nil
  if not resolved then
    local mid, px, py = tonumber(point.mapId), tonumber(point.x), tonumber(point.y)
    if not mid or not px or not py then return false end
    resolved = { mapId = mid, x = px, y = py }
  end
  local text = tostring(label or L("ARROW_WAYPOINT", "Waypoint"))
  self:_setTarget(resolved.mapId, resolved.x, resolved.y, text, "link", upper(L("ARROW_WAYPOINT", "Waypoint")),
    point)
  local tomtom = _G.TomTom
  if tomtom and tomtom.AddWaypoint then
    pcall(tomtom.AddWaypoint, tomtom, resolved.mapId, resolved.x / 100, resolved.y / 100, { title = text })
  end
  return true
end

-- Targets an accepted quest that the plan left out (the HUD's "off the route" list: { id, title, mapId, x, y, worldMap,
-- wx, wy }, x / y in map percent 0..100). The target is a manual one like a chat link (source "offRoute"):
-- the HUD owns its life: replans and Repush leave it (HUD:SetOffRoute aims it again from the fresh entry while the quest
-- stays on the list), and a second click on the entry or the quest leaving the list drops it.
function Arrow:SetOffRouteTarget(entry)
  if type(entry) ~= "table" then return false end
  local mapId, x, y = plainNumber(entry.mapId), plainNumber(entry.x), plainNumber(entry.y)
  if mapId == nil or x == nil or y == nil then return false end
  local label = tostring(entry.title or entry.label or L("HUD_STEP_FALLBACK", "Step"))
  if ns.Journey and ns.Journey.Follow(entry, label, "offRoute") then return true end
  -- the same pick at the same point (every replan hands it over again): a new target would clear the arrived state
  local wp = self._waypoint
  if wp and wp.source == "offRoute" and sameTarget(wp, mapId, x, y) then
    if label ~= wp.label then
      wp.label = label
      setTitle(self, label)
    end
    return true
  end
  return self:_setTarget(mapId, x, y, label, "offRoute", upper(L("ARROW_OFF_ROUTE", "Off route")),
    entry)
end

-- The route's current target: its FIRST step. With a point the arrow points at it; without one (a quest to complete whose
-- objectives have no place) the arrow stays on that step instead of jumping to the next one, with "No location" and no
-- pointer. With no step at all the arrow is hidden (this also replaces a chat-link waypoint: a new route is the next
-- Push). A target picked from the off-route list (source "offRoute") is never replaced here: the HUD ends it, and the
-- route's target comes back then. The same step again (a replan that changed nothing here) only redraws its texts and
-- leaves the arrived state alone. Returns true when there is a target.
function Arrow:SyncFromSteps(steps)
  self._lastSteps = steps or {}
  if not self._initialized then self:Init() end
  local step = firstStep(steps)
  local previous = self._routeTarget
  local wp = self._waypoint
  if not step then
    self._routeTarget = nil
    -- a chat link goes only when the route had a target that is gone now; one set while the route has none stays. A picked
    -- off-route quest is the HUD's (HUD:_clearOffRouteSelection ends it), never the route's to drop.
    if wp and (wp.source == "offRoute" or wp.source == "guide") then
      return false
    end
    if not wp or wp.source == "route" or previous ~= nil then
      self:ClearWaypoint()
    end
    return false
  end
  local located = hasPoint(step)
  local mapId, x, y = step.mapId, step.x, step.y
  local changed
  if located then
    changed = not (previous and previous.noLocation ~= true and previous.mapId == mapId and previous.x == x and previous.y == y)
  else
    changed = not (previous and previous.noLocation == true and previous.id == step.id)
  end
  if changed then
    if located then
      self._routeTarget = { mapId = mapId, x = x, y = y }
    else
      self._routeTarget = { noLocation = true, id = step.id }
    end
  end
  if wp and (wp.source == "offRoute" or wp.source == "guide") then
    return true -- the manually chosen destination still has priority
  end
  if wp and wp.source == "link" and not changed then
    return true -- the route's first target is the same as before: the player's chat link keeps the arrow
  end
  if located and ns.Journey and ns.Journey.Follow(step, stepTitle(step), "route") then return true end
  if wp and not wp.journey and wp.source == "route" and onStep(wp, step) then
    self:_refreshTexts(step)
    return true
  end
  if not located then
    return self:_setNoLocation(step)
  end
  local episode = type(step.episode) == "table" and step.episode or nil
  return self:_setTarget(mapId, x, y, stepTitle(step), "route", kindText(step), episode)
end

function Arrow:_refreshTexts(step)
  local wp = self._waypoint
  local label, kind, item = stepTitle(step), kindText(step)
  wp.startItemId = item
  if label ~= wp.label then
    wp.label = label
    setTitle(self, label)
  end
  if kind ~= wp.kindText then
    wp.kindText = kind
    if not self._arrivedAt then self.labelText:SetText(kind) end
  end
end

-- The titles of the route came in from the client: redraw the one on the card (a chat-link waypoint keeps its own).
function Arrow:RefreshTitles(steps)
  local wp = self._waypoint
  if not wp or wp.journey or wp.source ~= "route" then return false end
  local step = firstStep(steps)
  if not step or not onStep(wp, step) then return false end
  self:_refreshTexts(step)
  return true
end

function Arrow:ClearWaypoint()
  if ns.Journey then ns.Journey.Release() end
  local wasGuide = dropGuide(self)
  self._waypoint = nil
  if wasGuide then refreshGuide() end
  self._watchGen = (self._watchGen or 0) + 1
  local st = self._lastState
  st.active, st.distanceYards, st.angle, st.arrived, st.crossMap = false, 0, 0, false, false
  st.label, st.sameMap = nil, nil
  if self.frame then
    self.frame:Hide()
  end
end

function Arrow:GetWaypoint()
  return self._waypoint
end

-- "route" | "link" | "offRoute" | "guide" | nil
function Arrow:GetSource()
  return self._waypoint and self._waypoint.source or nil
end

------------------------------------------------------------------------------------------------------------------
-- Updating
------------------------------------------------------------------------------------------------------------------

local function zoneName(wp)
  if wp.zone then return wp.zone end
  local name
  local api = _G.C_Map
  if type(api) == "table" and type(api.GetMapInfo) == "function" then
    local ok, info = pcall(api.GetMapInfo, wp.point.mapId)
    if ok and type(info) == "table" and not isSecret(info) and not isSecretTbl(info) then
      name = plainString(info.name)
    end
  end
  wp.zone = (name and name ~= "") and name or L("ARROW_OTHER_ZONE", "Other zone")
  return wp.zone
end

-- No distance (another continent or map frame, or no player position): the zone name or "--", no pointer.
local function showNoDistance(self, st, zone)
  st.distanceYards, st.crossMap = 0, zone and true or false
  self._dI, self._eI, self._lastDist = nil, nil, nil
  local key = zone and "zone" or "none"
  if self._noDistKey ~= key then
    self._noDistKey = key
    setDistanceFont(self, zone and true or false)
    if zone then
      self.guideIconTexture:SetTexture(self._waypoint.guideIcon or ns.UI.Icons.Path("Compass"))
      self.guideIconTexture:Show()
    else
      self.guideIconTexture:Hide()
    end
    self.distanceText:SetText(zone and zoneName(self._waypoint) or "--")
    self.etaText:SetText("")
  end
  if zone then
    if self.texture:IsShown() then self.texture:Hide() end
  else
    if not self.texture:IsShown() then self.texture:Show() end
    local r, g, b = ns.UI.Skin.GetAccent()
    paintArrow(self, r, g, b, DIM_ALPHA)
  end
end

-- A route step with no point: "No location" where the distance goes, no ETA and no pointer.
local function showNoLocation(self, st)
  st.distanceYards, st.crossMap, st.sameMap = 0, false, nil
  self._dI, self._eI, self._lastDist = nil, nil, nil
  local carried = self._waypoint.startItemId ~= nil
  local key = carried and "inBags" or "noLocation"
  if self._noDistKey ~= key then
    self._noDistKey = key
    setDistanceFont(self, true)
    self.guideIconTexture:SetTexture(carried and "Interface\\Icons\\INV_Misc_Bag_08" or "Interface\\Icons\\INV_Misc_Map_01")
    self.guideIconTexture:Show()
    self.distanceText:SetText(self._waypoint.instruction or (carried and L("ARROW_IN_BAGS", "In your bags") or L("ARROW_NO_LOCATION", "No location")))
    self.etaText:SetText("")
  end
  if self.texture:IsShown() then self.texture:Hide() end
end

local function showDistance(self, dist)
  if self._noDistKey then
    self._noDistKey = nil
    self.guideIconTexture:Hide()
    setDistanceFont(self, false)
    if not self.texture:IsShown() then self.texture:Show() end
  end
  self._lastDist = dist
  local di = floor(dist + 0.5)
  if di ~= self._dI then
    self._dI = di
    self.distanceText:SetText(formatDistance(dist))
  end
  local ei = floor(dist / playerSpeed() + 0.5)
  if ei ~= self._eI then
    self._eI = ei
    self.etaText:SetText(Arrow.FormatEta(ei))
  end
end

-- The units changed (/flai units): the distance on the card is written again from the last yards shown. Text only.
function Arrow:RefreshUnits()
  local dist = self._lastDist
  if not self.distanceText or dist == nil or self._noDistKey then return false end
  self.distanceText:SetText(formatDistance(dist))
  return true
end

-- The yards between the player and the target, nil when there is none (another map frame, no position, no Geo).
function Arrow:_distanceNow()
  local wp = self._waypoint
  local Geo = ns.Geo
  if not wp or not wp.point or not Geo then return nil end
  local curMap, px, py = safePlayerPos()
  if not (px and py) then return nil end
  local pt = self._player
  if not pt then
    pt = { mapId = 0, x = 0, y = 0 }
    self._player = pt
  end
  pt.mapId, pt.x, pt.y = curMap, px * 100, py * 100
  return (Geo.DistanceYards(pt, wp.point))
end

-- Arms the arrived state again for the same target: texts and colours are redrawn and the card comes back.
function Arrow:_rearm()
  local wp = self._waypoint
  if not wp or not self.frame then return false end
  resetShown(self)
  setTitle(self, wp.guideTitle or wp.label)
  self.labelText:SetText(wp.kindText)
  self:_show()
  self:_enableTick()
  return true
end

-- While the card is hidden after arriving there is no OnUpdate: a cheap timer (every REARM_CHECK_SECONDS) looks at the
-- distance and brings the card back when the player walked away. It ends with the target (resetShown / ClearWaypoint).
function Arrow:_watchRearm()
  local timer = _G.C_Timer
  if type(timer) ~= "table" or type(timer.After) ~= "function" then return end
  self._watchGen = (self._watchGen or 0) + 1
  local generation = self._watchGen
  local function check()
    if generation ~= self._watchGen or not self._waypoint or not self._done then return end
    local ok, away = pcall(self._distanceNow, self)
    if ok and away and away > REARM_YARDS then
      if self:_rearm() then pcall(self.Update, self, 0) end
      return
    end
    timer.After(REARM_CHECK_SECONDS, check)
  end
  timer.After(REARM_CHECK_SECONDS, check)
end

-- One refresh of the card; returns the (reused) state table.
function Arrow:_tick()
  self._ticks = self._ticks + 1
  local st = self._lastState
  local wp = self._waypoint
  if not wp then
    st.active = false
    return st
  end

  if self._arrivedAt then
    -- reached: the arrived state stays a moment, then the card hides until the next Push; walking more than REARM_YARDS
    -- away from the same target arms it again
    local away = (not self._done) and self:_distanceNow() or nil
    if away and away > REARM_YARDS then
      self:_rearm()
    else
      if not self._done and now() - self._arrivedAt >= REACHED_SECONDS then
        self._done = true
        st.active = false
        self.frame:Hide()
        self:_watchRearm()
      end
      return st
    end
  end

  st.active, st.label, st.arrived = true, wp.label, false
  if wp.noLocation then
    showNoLocation(self, st)
    return st
  end
  local Skin = ns.UI.Skin
  local Geo = ns.Geo
  local pt = self._player
  if not pt then
    pt = { mapId = 0, x = 0, y = 0 }
    self._player = pt
  end

  local curMap, px, py = safePlayerPos()
  st.sameMap = curMap == wp.point.mapId
  if wp.journey and (not st.sameMap or not px or not py or px + py == 0) then
    showNoDistance(self, st, false)
    return st
  end
  local dist, kind
  if px and py and Geo then
    pt.mapId, pt.x, pt.y = curMap, px * 100, py * 100
    dist, kind = Geo.DistanceYards(pt, wp.point)
  end

  if not dist then
    -- no player position: nothing to show but the way it is; another continent or frame: the zone name
    showNoDistance(self, st, (px and py and Geo) and true or false)
    return st
  end

  -- how far north (dN) and west (dW) the target is
  local dN, dW
  if kind == "world" then
    local a, b = Geo.WorldPosition(pt), Geo.WorldPosition(wp.point)
    if a and b then dN, dW = b.x - a.x, b.y - a.y end
  else -- "map": the percent deltas at the default zone size (y grows to the south, x to the east)
    dN = (pt.y - wp.point.y) * (Geo.DEFAULT_ZONE_HEIGHT_YARDS / 100)
    dW = (pt.x - wp.point.x) * (Geo.DEFAULT_ZONE_WIDTH_YARDS / 100)
  end

  if dist <= ARRIVAL_YARDS then
    st.distanceYards, st.arrived, st.crossMap = dist, true, false
    self._arrivedAt = now()
    showDistance(self, dist)
    self.etaText:SetText("")
    self._eI = nil
    self.labelText:SetText(upper(L("ARROW_ARRIVED", "You arrived")))
    local c = Skin.Colors.successFg
    paintArrow(self, c[1], c[2], c[3], 1)
    return st
  end

  st.distanceYards, st.crossMap = dist, false
  showDistance(self, dist)

  local r, g, b = Skin.GetAccent()
  local facing = safeFacing()
  if facing and dN and dW then
    local rot = Arrow.Rotation(dN, dW, facing)
    st.angle = rot
    if rot ~= self._rot then
      self._rot = rot
      self.texture:SetRotation(rot)
    end
    paintArrow(self, r, g, b, 1)
  else
    paintArrow(self, r, g, b, DIM_ALPHA) -- cannot turn: keep the last rotation, dimmed
  end
  return st
end

-- The state of the arrow: { active, sameMap, distanceYards, angle, arrived, crossMap, label }. The same table every call.
function Arrow:Update(_dt)
  if not self._initialized then self:Init() end
  return self:_tick()
end

-- (Re)installs the OnUpdate script after the tick was switched off.
function Arrow:_enableTick()
  self._tickDisabled = false
  self._errors = 0
  if self.frame and self.frame:IsShown() then
    self._acc = UPDATE_INTERVAL
    self.frame:SetScript("OnUpdate", self._onUpdateFn)
  end
end

-- Three errors in a row: the tick stops (no OnUpdate) and the player is told once per session.
function Arrow:_disableTick(err)
  self._tickDisabled = true
  if self.frame then self.frame:SetScript("OnUpdate", nil) end
  if self._warned then return end
  self._warned = true
  local reason = "?"
  if not isSecret(err) then
    reason = cutUtf8((string.gsub(tostring(err), "[|%c]", "")), 80)
  end
  printMsg(format(L("ARROW_TICK_DISABLED", "Arrow: the waypoint arrow stopped updating after repeated errors (%s). Reload the UI to restart it."), reason))
end

function Arrow:_onUpdate(elapsed)
  if self._tickDisabled then return end
  local dt = plainNumber(elapsed)
  if dt == nil then return end
  self._acc = self._acc + dt
  if self._acc < UPDATE_INTERVAL then return end
  self._acc = 0
  local ok, err = pcall(self._tick, self)
  if ok then
    self._errors = 0
    return
  end
  self._errors = self._errors + 1
  if self._errors >= MAX_TICK_ERRORS then
    self:_disableTick(err)
  end
end

ns.UI.Arrow = Arrow
ns.Arrow = Arrow
