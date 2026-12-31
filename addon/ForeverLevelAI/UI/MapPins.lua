-- Forgeward - World Map Pins (Lua 5.1)
-- Manages route step pins, dungeon entrances, rares, library books, and custom waypoints.
-- Draw on the scrolling canvas, without modifying Blizzard pins or registering a provider.
local ADDON_NAME, ns = ...
ns = ns or {}
ns.UI = ns.UI or {}

local PIN_SIZE, STEP_SIZE = 14, 25
-- On Forever the map surface can cover canvas children at level +10.
-- Leave strokes below quest icons and keep our own badges above the surface.
-- Do not change the map's level manager or any other addon's frames.
local STROKE_LEVEL, BADGE_LEVEL = 2010, 2350
local GOLD, TEAL, INK = { 1, 0.79, 0.31 }, { 0.29, 0.96, 0.91 }, { 0.03, 0.07, 0.12 }
local WHITE = { 1, 1, 1 }
-- The game draws the player arrow above every pin, so a mark under it steps aside: closer than NEAR it goes, past FAR
-- it comes back (no blinking). ON_SPOT: the arrow walked onto the place the mark went to.
local PLAYER_NEAR, PLAYER_FAR, PLAYER_ON_SPOT = 26, 34, 20

local PIN_COLORS = {
  route = { 0.2, 0.8, 1.0, 1.0 },
  dungeon = { 1.0, 0.5, 0.1, 1.0 },
  rare = { 0.8, 0.3, 1.0, 1.0 },
  book = { 0.4, 1.0, 0.4, 1.0 },
  -- the accepted quest the player picked from the "off the route" list of the HUD
  offRoute = { 1.0, 0.35, 0.55, 1.0 },
  guide = { 0.48, 1, 0.55, 1 },
  destination = GOLD,
  preview = WHITE,
  searchArea = { 1, 0.75, 0.24, 0.43 },
}
local DEFAULT_PIN_COLOR = { 1.0, 1.0, 0.2, 1.0 }

local MapPins = {
  _initialized = false,
  _pins = {},
  _frames = {},
  _layer = nil, -- canvas frame holding the route strokes and direction markers
  _artTop = 0, -- as it was at the last drawing
  _segments = {},
  _hooked = false,
  _offRoutePin = nil, -- the one pin of the quest picked from the HUD's "off the route" list, kept across route syncs
  PIN_COLORS = PIN_COLORS,
}

local function number(value)
  if ns.Sanitize then return ns.Sanitize.SafeNum(value) end
  if issecretvalue and issecretvalue(value) then return nil end
  local n = tonumber(value)
  if n and n == n and math.abs(n) < math.huge then return n end
end

local function publicTable(value)
  if ns.Sanitize then return ns.Sanitize.SafeTable(value) end
  if type(value) == "table" and not (issecretvalue and issecretvalue(value)) then return value end
end

local function L(key, fallback)
  return (ns.L and ns.L[key]) or fallback
end

local function path(name)
  if ns.UI.Icons then return ns.UI.Icons.Path(name) end
  return "Interface\\AddOns\\ForeverLevelAI\\Media\\" .. name
end

local function mapInfo(id)
  if not (C_Map and C_Map.GetMapInfo) then return nil end
  local ok, info = pcall(C_Map.GetMapInfo, id)
  if ok then return publicTable(info) end
end

-- A zone may be shown on its parent continent. A rectangle on an unrelated
-- map (or a different dungeon floor) does not make it the right map.
local function project(id, x, y, target)
  if id == target then return x, y end
  if not (C_Map and C_Map.GetMapRectOnMap) then return end
  local info = mapInfo(id)
  if not info or number(info.parentMapID) ~= target then return end
  local types = Enum and Enum.UIMapType
  local kind = number(info.mapType)
  if kind and types and (kind == types.Dungeon or kind == types.Micro) then return end
  local ok, l, r, t, b = pcall(C_Map.GetMapRectOnMap, id, target)
  if not ok then return end
  l, r, t, b = number(l), number(r), number(t), number(b)
  if not (l and r and t and b and l < r and t < b) then return end
  x, y = l + x * (r - l), t + y * (b - t)
  if x >= 0 and x <= 1 and y >= 0 and y <= 1 then return x, y end
end

-- The map canvas pins are parented to: WorldMapFrame:GetCanvas(), else ScrollContainer.Child.
local function getCanvas()
  local wm = _G.WorldMapFrame
  if type(wm) ~= "table" then return nil end
  local canvas
  if type(wm.GetCanvas) == "function" then
    canvas = wm:GetCanvas()
  end
  if not canvas and type(wm.ScrollContainer) == "table" then
    canvas = wm.ScrollContainer.Child
  end
  return canvas
end

local function getCurrentMapId()
  local wm = _G.WorldMapFrame
  if type(wm) ~= "table" or type(wm.GetMapID) ~= "function" then return nil end
  return number(wm:GetMapID())
end

-- Hooks are installed once, as soon as the map frame exists (retried on later refreshes).
function MapPins:_ensureHooks()
  local wm = _G.WorldMapFrame
  if type(wm) ~= "table" then return false end
  if self._hooked == wm then return true end
  self._hooked = wm
  -- Post-hooks run inside Blizzard's call, so an error here must never escape. It is reported
  -- (recorded + forwarded to the client error handler, once per distinct message) instead.
  local function guarded(update)
    local ok, res = xpcall(update, function(err)
      return { err = err, stack = (debugstack and debugstack()) or "" }
    end)
    if ok then return end
    if type(ns.ReportError) == "function" then
      ns.ReportError("MapPins", res.err, res.stack)
    else
      local handler = geterrorhandler and geterrorhandler()
      if type(handler) == "function" then pcall(handler, tostring(res.err)) end
    end
  end
  local function redraw() self:RefreshWorldMap() end
  local function refresh() guarded(redraw) end
  local function tick() self:UpdateVisible() end
  if type(wm.SetMapID) == "function" and hooksecurefunc then
    hooksecurefunc(wm, "SetMapID", refresh)
  end
  if type(wm.HookScript) == "function" then
    wm:HookScript("OnShow", refresh)
    -- This hook only runs while the map is visible. Panning is automatic.
    -- Zooming, resizing and player movement need a lightweight check.
    local elapsed = 0
    wm:HookScript("OnUpdate", function(_, dt)
      if #self._pins == 0 or self._hooked ~= wm then return end
      elapsed = elapsed + dt
      if elapsed < 0.15 then return end
      elapsed = 0
      guarded(tick)
    end)
  end
  return true
end

function MapPins:Init()
  if self._initialized then return true end
  self._initialized = true
  if not self:_ensureHooks() then
    local loader = CreateFrame("Frame")
    loader:RegisterEvent("ADDON_LOADED")
    loader:SetScript("OnEvent", function()
      if self:_ensureHooks() then
        loader:UnregisterEvent("ADDON_LOADED")
        self:RefreshWorldMap()
      end
    end)
  end
  self:RefreshWorldMap()
  return true
end

local function leave(f)
  local tip = _G.GameTooltip
  if tip and tip.IsOwned and tip:IsOwned(f) then tip:Hide() end
end

local function enter(f)
  local tip, entry = _G.GameTooltip, f.entry
  if not tip or not entry then return end
  tip:SetOwner(f, "ANCHOR_RIGHT")
  if entry.step then
    local hud = ns.UI.HUD
    local action = hud and hud.KindLabel and hud.StepKind and hud.KindLabel(hud.StepKind({ id = entry.entityId }))
    local color = entry.step == 1 and GOLD or TEAL
    local heading = L("HUD_STEP", "Step") .. " " .. entry.step
    tip:SetText(heading .. (action and "  ·  " .. action or ""), color[1], color[2], color[3])
    tip:AddLine(entry.label, 1, 1, 1, true)
    local info = mapInfo(entry.mapId)
    local zone = info and ns.Sanitize and ns.Sanitize.SafeStr(info.name)
    tip:AddLine(string.format("%s   %.1f, %.1f", zone or ("#" .. entry.mapId), entry.x, entry.y), 0.78, 0.85, 0.91)
  else
    tip:SetText(entry.label)
    if entry.kind == "guide" or entry.kind == "destination" or entry.kind == "preview" then
      local zone = ns.Names and ns.Names.MapName(entry.mapId)
      tip:AddLine(string.format("%s   %.1f, %.1f", zone or ("#" .. entry.mapId), entry.x, entry.y), 0.78, 0.85, 0.91)
    end
  end
  tip:Show()
end

-- The OpenMap addon covers the game's map with its own art, up to this level. That art is not on every map (never on
-- a dungeon's), and the level is nil until it has been built, which may be after our first drawing.
local function askArtTop(api)
  if api.IsStitched and not api.IsStitched() then return 0 end
  return api.ArtTopLevel()
end

local function artTop()
  local api = _G.OpenMapAPI
  if type(api) ~= "table" then return 0 end
  local ok, level = pcall(askArtTop, api)
  return ok and type(level) == "number" and number(level) or 0
end

local function strokeLevel(canvas)
  return math.max(STROKE_LEVEL, canvas:GetFrameLevel() + 9, artTop() + 1)
end

-- For every mark of this addon on the map, whoever draws it.
function MapPins.BadgeLevel(canvas)
  return math.max(BADGE_LEVEL, canvas:GetFrameLevel() + 10, artTop() + 2)
end

local function createPinFrame(canvas)
  local pin = CreateFrame("Frame", nil, canvas)
  pin:SetFrameLevel(MapPins.BadgeLevel(canvas))
  pin.texture = pin:CreateTexture(nil, "ARTWORK")
  pin.texture:SetTexture(path("Dot"))
  pin.texture:SetAllPoints()
  pin.core = pin:CreateTexture(nil, "ARTWORK", nil, 1)
  pin.core:SetTexture(path("Dot"))
  pin.core:SetPoint("CENTER")
  pin.core:SetVertexColor(unpack(INK))
  pin.number = pin:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  if ns.UI.Skin then pin.number:SetFontObject(ns.UI.Skin.Font(14, "bold")) end
  pin.number:SetPoint("CENTER")
  pin.number:SetTextColor(1, 1, 1)
  if pin.EnableMouseMotion then pin:EnableMouseMotion(true) else pin:EnableMouse(true) end
  pin:SetScript("OnEnter", enter)
  pin:SetScript("OnLeave", leave)
  pin:SetScript("OnHide", leave)
  return pin
end

-- skipRefresh: batch callers (SetPins) refresh once at the end instead of once per pin.
function MapPins:AddPin(pin, skipRefresh)
  if type(pin) ~= "table" then return nil end
  local mapId = number(pin.mapId)
  local x, y = number(pin.x), number(pin.y)
  local percent = pin.percent
  -- A quest point also carries its world position (worldMap, wx, wy): the client names the exact map and
  -- gives the position on it (the stored mapId / x / y are the fallback, see Core/Geo.lua). x, y are 0..100.
  if pin.worldMap ~= nil and ns.Geo then
    local resolved = ns.Geo.ResolvePoint(pin)
    if resolved then
      mapId, x, y = resolved.mapId, resolved.x, resolved.y
      percent = true
    end
  end
  if not mapId or mapId < 1 or mapId % 1 ~= 0 or not x or not y or x < 0 or y < 0 or x > 100 or y > 100 then return nil end

  local index = number(pin.step)
  if index and (index < 1 or index % 1 ~= 0) then index = nil end
  local entry = {
    id = pin.id or ("pin_" .. tostring(#self._pins + 1)),
    mapId = mapId,
    x = x,
    y = y,
    worldMap = number(pin.worldMap), wx = number(pin.wx), wy = number(pin.wy),
    label = tostring(pin.label or pin.title or "Pin"),
    kind = tostring(pin.kind or "route"),
    entityId = pin.entityId,
    step = index,
    percent = percent,
  }

  for i = 1, #self._pins do
    if self._pins[i].id == entry.id then
      self._pins[i] = entry
      if not skipRefresh then self:RefreshWorldMap() end
      return entry
    end
  end

  tinsert(self._pins, entry)
  if not skipRefresh then self:RefreshWorldMap() end
  return entry
end

function MapPins:SetPins(pins)
  self._pins = {}
  if type(pins) == "table" then
    for _, pin in ipairs(pins) do
      self:AddPin(pin, true)
    end
  end
  self:RefreshWorldMap()
  return #self._pins
end

function MapPins:RemovePin(pinId)
  for i = #self._pins, 1, -1 do
    if self._pins[i].id == pinId then
      tremove(self._pins, i)
      self:RefreshWorldMap()
      return true
    end
  end
  return false
end

function MapPins:ClearPins()
  wipe(self._pins)
  self:RefreshWorldMap()
end

function MapPins:GetPinsForMap(mapId)
  local target = tonumber(mapId)
  local out = {}
  if not target then return out end
  for _, pin in ipairs(self._pins) do
    if pin.mapId == target then
      tinsert(out, pin)
    end
  end
  return out
end

function MapPins:GetActivePinCount()
  return #self._pins
end

-- The route's pins, plus the pin of the off-route quest the player picked, when there is one. The route pins are replaced
-- on every sync; the picked quest's pin stays until SetOffRoutePin(nil) (the HUD ends the pick: a second click on the entry,
-- the quest entering the plan or leaving the log, or a chat link taking the arrow; a new plan that still lists it only re-aims it).
function MapPins:SyncFromSteps(steps)
  local pins = {}
  if type(steps) == "table" then
    for idx, step in ipairs(steps) do
      local ep = type(step) == "table" and publicTable(step.episode) or nil
      if type(step) == "table" and not step.pointApprox and not step.objectivesUnknown and not step.sample
        and not (ep and (ep.pointApprox or ep.objectivesUnknown or ep.synthetic or ep.template))
        and not step.synthetic and not step.template and number(step.mapId) and number(step.x) and number(step.y) then
        tinsert(pins, {
          id = "step_" .. tostring(idx),
          mapId = step.mapId,
          x = step.x,
          y = step.y,
          worldMap = step.worldMap or (ep and ep.worldMap),
          wx = step.wx or (ep and ep.wx),
          wy = step.wy or (ep and ep.wy),
          label = step.title or (L("HUD_STEP", "Step") .. " " .. tostring(idx)),
          step = idx, entityId = step.id, percent = true,
          kind = "route",
        })
      end
    end
  end
  if self._offRoutePin then
    tinsert(pins, self._offRoutePin)
  end
  if self._guidePin then tinsert(pins, self._guidePin) end
  if self._goalPin then tinsert(pins, self._goalPin) end
  if self._areaPin then tinsert(pins, self._areaPin) end
  if self._previewPin then tinsert(pins, self._previewPin) end
  return self:SetPins(pins)
end

function MapPins:SetJourneyPoint(kind, point, label)
  local key = kind == "preview" and "_previewPin" or kind == "area" and "_areaPin" or "_goalPin"
  if not point then
    self[key] = nil
    return self:RemovePin(kind)
  end
  local mark = kind == "preview" and "preview" or "destination"
  if kind == "preview" then
    local T = ns.V5 and ns.V5.T
    label = (T and T("Vista previa · ", "Preview · ") or "Preview · ") .. tostring(label or "")
  end
  self[key] = self:AddPin({ id=kind, mapId=point.mapId, x=point.x, y=point.y, percent=true,
    kind=point.pointApprox and "searchArea" or mark, label=label }, true)
  self:RefreshWorldMap()
end

-- A player-selected destination is independent from the planned quests.
-- Keep it through replans, replacing only this one pin on the next choice.
function MapPins:SetGuidePin(point, label)
  if not point then
    self._guidePin = nil
    self:RemovePin("guide")
    return
  end
  self._guidePin = self:AddPin({
    id = "guide", mapId = point.mapId, x = point.x, y = point.y, percent = true,
    kind = "guide", label = label,
  }, true)
  self:RefreshWorldMap()
  return self._guidePin
end

-- Pins the quest picked from the "off the route" list ({ id, title, mapId, x, y, worldMap, wx, wy }), or removes its pin
-- with nil. Only one such pin exists at a time. Returns true when a pin is set.
function MapPins:SetOffRoutePin(entry)
  for i = #self._pins, 1, -1 do
    if self._pins[i].kind == "offRoute" then
      tremove(self._pins, i)
    end
  end
  self._offRoutePin = nil
  if type(entry) == "table" and entry.mapId ~= nil and entry.x ~= nil and entry.y ~= nil then
    self._offRoutePin = {
      id = "offRoute_" .. tostring(entry.id),
      mapId = entry.mapId,
      x = entry.x,
      y = entry.y,
      worldMap = entry.worldMap,
      wx = entry.wx,
      wy = entry.wy,
      label = entry.title or tostring(entry.id),
      kind = "offRoute",
      percent = true,
    }
    self:AddPin(self._offRoutePin, true)
  end
  self:RefreshWorldMap()
  return self._offRoutePin ~= nil
end

-- All geometry below uses UIParent units. Undo canvas zoom for the badges
-- and strokes, but keep their positions relative to the scrolling child.
local function dimensions(canvas)
  if not canvas then return 0, 0, 1 end
  local scale = (number(canvas:GetEffectiveScale()) or 1) / (number(UIParent:GetEffectiveScale()) or 1)
  if scale <= 0 or scale == math.huge then return 0, 0, 1 end
  return (number(canvas:GetWidth()) or 0) * scale, (number(canvas:GetHeight()) or 0) * scale, scale
end

local function hideSegment(seg)
  if seg then
    seg.line:Hide()
    seg.edge:Hide()
    seg.arrow:Hide()
  end
end

local function newSegment(self, leader)
  if not self._layer then
    local layer = CreateFrame("Frame", nil, self._canvas)
    layer:SetFrameLevel(strokeLevel(self._canvas))
    layer:SetScale(1 / self._scale)
    layer:SetAllPoints(self._canvas)
    self._layer = layer
  end
  local layer = self._layer
  if not layer.CreateLine then return nil end
  local edge = layer:CreateLine(nil, "BACKGROUND")
  edge:SetColorTexture(INK[1], INK[2], INK[3], 0.8)
  local arrow = layer:CreateTexture(nil, "OVERLAY")
  arrow:SetTexture(path(leader and "Dot" or "Arrow"))
  local size = leader and 8 or 19
  arrow:SetSize(size, size)
  return { edge = edge, line = layer:CreateLine(nil, "ARTWORK"), arrow = arrow }
end

local function stroke(line, parent, x1, y1, x2, y2, thickness)
  line:SetStartPoint("TOPLEFT", parent, x1, -y1)
  line:SetEndPoint("TOPLEFT", parent, x2, -y2)
  line:SetThickness(thickness)
  line:Show()
end

local function draw(self, seg, x1, y1, x2, y2, color, leader)
  local dx, dy = x2 - x1, y2 - y1
  if dx * dx + dy * dy < 1 then
    hideSegment(seg)
    return seg
  end
  seg = seg or newSegment(self, leader)
  if not seg then return nil end
  local layer = self._layer
  seg.line:SetColorTexture(color[1], color[2], color[3], 0.96)
  stroke(seg.edge, layer, x1, y1, x2, y2, leader and 3 or 5)
  stroke(seg.line, layer, x1, y1, x2, y2, leader and 1 or 2.5)
  if leader then
    -- This marker remains at the destination, even at a clipped map edge.
    seg.arrow:ClearAllPoints()
    seg.arrow:SetPoint("CENTER", layer, "TOPLEFT", x1, -y1)
    seg.arrow:SetVertexColor(unpack(color))
    seg.arrow:Show()
  elseif dx * dx + dy * dy > 52 * 52 then
    local angle = dx == 0 and (dy > 0 and math.pi or 0)
      or (math.atan(-dy / dx) + (dx < 0 and math.pi or 0) - math.pi / 2)
    seg.arrow:ClearAllPoints()
    seg.arrow:SetPoint("CENTER", layer, "TOPLEFT", (x1 + x2) / 2, -(y1 + y2) / 2)
    seg.arrow:SetRotation(angle)
    seg.arrow:SetVertexColor(unpack(color))
    seg.arrow:Show()
  else
    seg.arrow:Hide()
  end
  return seg
end

local function playerPosition(target)
  if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return end
  local ok, map = pcall(C_Map.GetBestMapForUnit, "player")
  local id = ok and number(map)
  if not id or id < 1 then return end
  local found, raw = pcall(C_Map.GetPlayerMapPosition, id, "player")
  local pos = found and publicTable(raw)
  if not pos then return end
  local x, y = pos.x, pos.y
  if pos.GetXY then
    ok, x, y = pcall(pos.GetXY, pos)
    if not ok then return end
  end
  x, y = number(x), number(y)
  if not x or not y or (x == 0 and y == 0) or x < 0 or x > 1 or y < 0 or y > 1 then return end
  return project(id, x, y, target)
end

-- The player on the shown map, in the units of the badges.
local function playerPoint(self)
  if not self._mapId then return end
  local x, y = playerPosition(self._mapId)
  if x then return x * self._width, y * self._height end
end

local function under(px, py, x, y, radius)
  return px ~= nil and (x - px)^2 + (y - py)^2 < radius^2
end

-- Whether the arrow now covers, or has left, a mark: the only reason to redraw while the map stays still.
local function coverChanged(self, px, py)
  for _, f in ipairs(self._frames) do
    if f:IsShown() and f.homeX
      and (under(px, py, f.homeX, f.homeY, f.covered and PLAYER_FAR or PLAYER_NEAR) ~= f.covered
        or f.dodged and under(px, py, f.badgeX, f.badgeY, PLAYER_ON_SPOT)) then
      return true
    end
  end
  return false
end

local function approach(self, x, y)
  if self._first then
    if x then
      if self._first.fromX ~= x or self._first.fromY ~= y then
        self._first.fromX, self._first.fromY = x, y
        self._approach = draw(self, self._approach, x, y, self._first.x, self._first.y, GOLD)
      end
      return
    end
    self._first.fromX, self._first.fromY = nil, nil
  end
  hideSegment(self._approach)
end

function MapPins:UpdateVisible()
  local canvas = getCanvas()
  local w, h, scale = dimensions(canvas)
  if canvas ~= self._canvas or self._mapId ~= getCurrentMapId() or w ~= self._width or h ~= self._height
    or scale ~= self._scale or artTop() ~= self._artTop then
    self:RefreshWorldMap()
  else
    if ns.V5 and ns.V5.live and ns.V5.UpdateWorldMap and _G.WorldMapFrame and ns.Engine.InstanceGuide.Inside() then
      ns.V5.UpdateWorldMap(_G.WorldMapFrame)
    end
    local x, y = playerPoint(self)
    if coverChanged(self, x, y) then self:RefreshWorldMap() else approach(self, x, y) end
  end
end

-- Several quests often start at the very same NPC. Move only the number,
-- leaving a short leader to the exact spot. Never move a route endpoint.
-- With px, py the player arrow is one more obstacle, and homeX, homeY is the covered place to stay away from (it may
-- be past NEAR already). The third result tells whether a free spot was found.
local function badgePosition(self, x, y, index, px, py, homeX, homeY)
  local function clear(a, b)
    if a == homeX and b == homeY then return false end
    if a < 13 or b < 13 or a > self._width - 13 or b > self._height - 13 then return false end
    if under(px, py, a, b, PLAYER_NEAR) then return false end
    for i = 1, index - 1 do
      local f = self._frames[i]
      if (a - f.badgeX)^2 + (b - f.badgeY)^2 < STEP_SIZE^2 then return false end
    end
    return true
  end
  if clear(x, y) then return x, y, true end
  -- Keep the direction of a short leg. Otherwise a step just west of
  -- the previous badge might be labelled on its eastern side instead.
  local last = self._frames[index - 1]
  if last then
    local dx, dy = x - last.badgeX, y - last.badgeY
    local distance = math.sqrt(dx * dx + dy * dy)
    if distance >= 1 and distance < STEP_SIZE then
      local a, b = x + 24 * dx / distance, y + 24 * dy / distance
      if clear(a, b) then return a, b, true end
    end
  end
  for ring = 1, 3 do
    for i = 0, ring * 8 - 1 do
      local angle = i * math.pi / (ring * 4)
      local a, b = x + ring * 28 * math.cos(angle), y + ring * 28 * math.sin(angle)
      if clear(a, b) then return a, b, true end
    end
  end
  return x, y, false
end

-- A hollow ring of lines, white over a dark edge: the preview must not read as the destination target.
local function previewRing(frame)
  if frame.ring then return end
  frame.ring = {}
  local radius, turn = STEP_SIZE / 2 - 2, math.pi / 12
  for _, style in ipairs({ { "ARTWORK", WHITE, 3 }, { "BACKGROUND", INK, 5 } }) do
    for i = 0, 23 do
      local line = frame:CreateLine(nil, style[1])
      line:SetColorTexture(style[2][1], style[2][2], style[2][3], 1)
      line:SetThickness(style[3])
      line:SetStartPoint("CENTER", frame, radius * math.cos(i * turn), radius * math.sin(i * turn))
      line:SetEndPoint("CENTER", frame, radius * math.cos((i + 1) * turn), radius * math.sin((i + 1) * turn))
      frame.ring[#frame.ring + 1] = line
    end
  end
end

local function place(self, i, pin, x, y)
  local frame = self._frames[i] or createPinFrame(self._canvas)
  self._frames[i] = frame
  local color = PIN_COLORS[pin.kind] or DEFAULT_PIN_COLOR
  local size = PIN_SIZE
  local a, b = x, y
  local homeX, homeY, covered, dodged
  local hollow = pin.kind == "preview" and frame.CreateLine ~= nil
  if hollow then previewRing(frame) end
  for _, line in ipairs(frame.ring or {}) do
    if hollow then line:Show() else line:Hide() end
  end
  if hollow then frame.texture:Hide() else frame.texture:Show() end
  if frame.centerDot then frame.centerDot:Hide() end
  if pin.kind=="searchArea" then
    size=46
    frame.core:SetSize(22, 22)
    frame.core:Show()
    frame.number:SetText("?")
    frame.number:Show()
  elseif pin.step or pin.kind == "guide" or pin.kind == "destination" or pin.kind == "preview" then
    if pin.step then color = pin.step == 1 and GOLD or TEAL end
    size = (pin.kind == "guide" or pin.step == 1) and STEP_SIZE + 3 or STEP_SIZE
    a, b = badgePosition(self, x, y, i)
    homeX, homeY = a, b
    local was = frame.pinId == pin.id and frame.covered
    covered = under(self._px, self._py, a, b, was and PLAYER_FAR or PLAYER_NEAR)
    if covered then a, b, dodged = badgePosition(self, x, y, i, self._px, self._py, homeX, homeY) end
    frame.core:SetSize(size - 5, size - 5)
    frame.core:Show()
    if pin.kind == "destination" then
      -- Manrope has no diamond glyph. Draw a target with the existing dot.
      if not frame.centerDot then
        local dot = frame:CreateTexture(nil, "OVERLAY")
        dot:SetTexture(path("Dot"))
        dot:SetSize(10, 10)
        dot:SetPoint("CENTER")
        dot:SetVertexColor(unpack(GOLD))
        frame.centerDot = dot
      end
      frame.centerDot:Show()
      frame.number:Hide()
    elseif pin.kind == "preview" then
      frame.core:Hide()
      frame.number:Hide()
    else
      frame.number:SetText(pin.kind == "guide" and "!" or tostring(pin.step))
      frame.number:Show()
    end
  else
    frame.core:Hide()
    frame.number:Hide()
  end
  if a ~= x or b ~= y then
    frame.leader = draw(self, frame.leader, x, y, a, b, color, true)
  else
    hideSegment(frame.leader)
  end
  frame.badgeX, frame.badgeY = a, b
  frame.homeX, frame.homeY, frame.covered, frame.dodged = homeX, homeY, covered, dodged
  frame.pinId, frame.pinLabel, frame.entry = pin.id, pin.label, pin
  frame.texture:SetVertexColor(unpack(color))
  frame:SetSize(size, size)
  frame:SetScale(1 / self._scale)
  frame:ClearAllPoints()
  frame:SetPoint("CENTER", self._canvas, "TOPLEFT", a, -b)
  frame:Show()
  if GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(frame) then enter(frame) end
end

local function hideRest(self, badges, segments)
  for i = badges + 1, #self._frames do
    self._frames[i]:Hide()
    hideSegment(self._frames[i].leader)
  end
  for i = segments + 1, #self._segments do hideSegment(self._segments[i]) end
end

-- Reuse lines and pins. Only neighbouring route indices may be linked:
-- missing points, a different zone and manual waypoints never make shortcuts.
function MapPins:RefreshWorldMap()
  -- The minimap follows the same filtered pins even while the world map is closed.
  if ns.UI.MinimapRoute then ns.UI.MinimapRoute:Sync(self._pins) end
  self:_ensureHooks()
  -- A closed map needs no work: the OnShow hook redraws everything when it opens.
  local wm = _G.WorldMapFrame
  if type(wm) ~= "table" or type(wm.IsShown) ~= "function" or not wm:IsShown() then
    return #self._pins
  end
  if ns.V5 and ns.V5.live and ns.V5.UpdateWorldMap then ns.V5.UpdateWorldMap(wm) end
  local canvas, mapId = getCanvas(), getCurrentMapId()
  if self._canvas ~= canvas then
    hideRest(self, 0, 0)
    if self._layer then self._layer:Hide() end
    self._frames, self._segments, self._layer, self._approach = {}, {}, nil, nil
  end
  self._canvas, self._mapId, self._first = canvas, mapId, nil
  self._width, self._height, self._scale = dimensions(canvas)
  if self._layer then self._layer:SetScale(1 / self._scale) end
  local top = artTop()
  if self._artTop ~= top then
    self._artTop = top
    if self._layer then self._layer:SetFrameLevel(strokeLevel(canvas)) end
    for _, frame in ipairs(self._frames) do frame:SetFrameLevel(MapPins.BadgeLevel(canvas)) end
  end
  self._px, self._py = playerPoint(self)
  local count, lines, previous = 0, 0, nil
  local travelling = ns.Journey and ns.Journey.active
  if mapId and self._width > 0 and self._height > 0 then
    for _, pin in ipairs(self._pins) do
      -- Solver coordinates are always percent, even at 0.5%. The general
      -- AddPin API also accepts callers using normalized fractions.
      local nx = (pin.percent or pin.x > 1) and pin.x / 100 or pin.x
      local ny = (pin.percent or pin.y > 1) and pin.y / 100 or pin.y
      if pin.step then
        if travelling and travelling.source~="route"
          or (ForeverLevelAIDB and ForeverLevelAIDB.hideMapRoute == true) then nx = nil
        else nx, ny = project(pin.mapId, nx, ny, mapId) end
      elseif travelling and pin.kind == "offRoute" and travelling.source~="offRoute" then
        nx = nil
      elseif pin.kind == "guide" then
        if travelling and pin.mapId ~= mapId then nx = nil
        else nx, ny = project(pin.mapId, nx, ny, mapId) end
      elseif pin.mapId ~= mapId then nx = nil end
      if nx then
        local x, y = nx * self._width, ny * self._height
        count = count + 1
        place(self, count, pin, x, y)
        if pin.step then
          if previous and pin.step == previous.step + 1 and (previous.x ~= x or previous.y ~= y) then
            local seg = draw(self, self._segments[lines + 1], previous.x, previous.y, x, y, TEAL)
            if seg then
              lines = lines + 1
              self._segments[lines] = seg
            end
          end
          previous = { x = x, y = y, step = pin.step }
          if pin.step == 1 and not self._guidePin and not travelling then self._first = previous end
        elseif pin.kind == "guide" and not travelling then
          self._first = { x = x, y = y }
        end
      end
    end
  end
  hideRest(self, count, lines)
  approach(self, self._px, self._py)
  return #self._pins
end

ns.UI.MapPins = MapPins
ns.MapPins = MapPins
