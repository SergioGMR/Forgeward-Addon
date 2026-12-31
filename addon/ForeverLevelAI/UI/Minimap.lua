-- Forgeward - the minimap launcher and a separate, click-through route layer.
local _, ns = ...
ns.UI = ns.UI or {}
-- Widget handles are filled at login, once the minimap exists.
local Launcher = {
  map = nil,
  button = nil,
  icon = nil,
  highlight = nil,
  badge = nil,
  badgeBorder = nil,
}
ns.UI.MinimapButton = Launcher

local safe = ns.Sanitize
local DEFAULT_ANGLE, MARGIN, SIZE = 220, 5, 32

local function L(key, fallback)
  return (ns.L and ns.L[key]) or fallback
end

local function inCombat()
  return InCombatLockdown and InCombatLockdown()
end

local function settings()
  local db = ForeverLevelAIDB
  local cfg = safe.SafeTable(db.minimap)
  if not cfg then
    cfg = {}
    db.minimap = cfg
  end
  cfg.angle = safe.SafeNum(cfg.angle, DEFAULT_ANGLE) % 360
  cfg.hidden = safe.SafeBool(cfg.hidden, false)
  return cfg
end

local function findMap()
  if _G.Minimap then return _G.Minimap end
  local cluster = _G.MinimapCluster
  local container = cluster and cluster.MinimapContainer
  return container and container.Minimap
end

-- Some map skins round only a subset of the four corners. Absent or
-- unrecognised shapes use the default circular rim.
local function squareCorner(x, y)
  if type(GetMinimapShape) ~= "function" then return false end
  local ok, shape = pcall(GetMinimapShape)
  shape = ok and safe.SafeStr(shape) or "ROUND"
  if shape == "ROUND" then return false end
  if shape == "SQUARE" then return true end
  local kind, side = shape:match("^(%u+)%-(%u+)$")
  local v, h = y > 0 and "TOP" or "BOTTOM", x > 0 and "RIGHT" or "LEFT"
  if kind == "SIDE" then return side ~= v and side ~= h end
  if kind == "CORNER" then return side ~= v .. h end
  if kind == "TRICORNER" then
    return side == (y > 0 and "BOTTOM" or "TOP") .. (x > 0 and "LEFT" or "RIGHT")
  end
  return false
end

local function radii(map)
  local w, h = safe.SafeNum(map:GetWidth()), safe.SafeNum(map:GetHeight())
  if not w or w <= 0 or not h or h <= 0 then return end
  return w / 2 + MARGIN, h / 2 + MARGIN
end

function Launcher:Place(angle)
  if not self.button or inCombat() then return end
  local rx, ry = radii(self.map)
  if not rx then return end
  local radians = math.rad(angle)
  local x, y = math.cos(radians), math.sin(radians)
  local divisor = squareCorner(x, y) and math.max(math.abs(x), math.abs(y)) or 1
  self.button:ClearAllPoints()
  self.button:SetPoint("CENTER", self.map, "CENTER", rx * x / divisor, ry * y / divisor)
end

-- Cursor coordinates are in pixels. The button inherits the minimap scale.
local function followCursor()
  local map = Launcher.map
  if inCombat() or not map or type(GetCursorPosition) ~= "function" then return end
  local rx, ry = radii(map)
  local scale = safe.SafeNum(map:GetEffectiveScale())
  if not rx or not scale or scale <= 0 then return end
  local cx, cy = map:GetCenter()
  local px, py = GetCursorPosition()
  cx, cy = safe.SafeNum(cx), safe.SafeNum(cy)
  px, py = safe.SafeNum(px), safe.SafeNum(py)
  if not (cx and cy and px and py) then return end
  local x, y = (px / scale - cx) / rx, (py / scale - cy) / ry
  if x * x + y * y < 0.001 then return end
  local angle
  if x == 0 then
    angle = y > 0 and 90 or 270
  else
    angle = (math.deg(math.atan(y / x)) + (x < 0 and 180 or 0)) % 360
  end
  Launcher.angle = angle
  Launcher:Place(angle)
end

function Launcher:EndDrag()
  if not self.dragging then return end
  self.dragging = false
  self.button:SetScript("OnUpdate", nil)
  settings().angle = self.angle
end

function Launcher:RefreshBadge()
  if not self.button then return end
  local shell = ns.UI.Shell
  local unread = (not ns.V5 or ns.V5.Enabled("companion")) and shell and shell.HasUnreadAdvice and shell:HasUnreadAdvice()
  if unread then
    self.badgeBorder:Show()
    self.badge:Show()
  else
    self.badgeBorder:Hide()
    self.badge:Hide()
  end
end

local function leave(button)
  Launcher.highlight:Hide()
  local tip = _G.GameTooltip
  if tip and tip.IsOwned and tip:IsOwned(button) then tip:Hide() end
end

local function enter(button)
  if Launcher.dragging then return end
  Launcher.highlight:Show()
  local tip = _G.GameTooltip
  if not tip then return end
  local x = safe.SafeNum((button:GetCenter()))
  local scale = safe.SafeNum(button:GetEffectiveScale(), 1)
  local middle = UIParent:GetWidth() * UIParent:GetEffectiveScale() / 2
  tip:SetOwner(button, x and x * scale < middle and "ANCHOR_RIGHT" or "ANCHOR_LEFT")
  tip:SetText("Forgeward", 1, 0.8, 0.42)
  if Launcher.badge:IsShown() then
    tip:AddLine(L("MINIMAP_NEW", "New companion advice"), 0.31, 0.94, 0.85)
  end
  tip:AddLine(L("MINIMAP_OPEN", "Left-click to open or close /flai."), 1, 1, 1)
  tip:AddLine(L("MINIMAP_COACH", "Right-click to review proposals."), 1, 1, 1)
  tip:AddLine(L("MINIMAP_MOVE", "Drag around the rim to move the icon."), 0.76, 0.8, 0.88)
  tip:Show()
end

local function click(button, key)
  if Launcher.dragging or Launcher.moved then return end
  local shell = ns.UI.Shell
  if not shell then return end
  leave(button)
  if key == "LeftButton" then
    shell:Toggle()
  elseif key == "RightButton" then
    shell:OpenCoach()
  end
end

function Launcher:Refresh()
  if inCombat() then
    self.pending = true
    return
  end
  self.pending = nil
  local cfg = settings()
  if cfg.hidden then
    self.button:Hide()
    return
  end
  if not self.dragging then self.angle = cfg.angle end
  self:Place(self.angle)
  self:RefreshBadge()
  self.button:Show()
end

local function texture(button, layer, level, name, size, offset)
  local t = button:CreateTexture(nil, layer, nil, level)
  t:SetSize(size, size)
  t:SetTexture(ns.UI.Icons.Path(name))
  t:SetPoint("CENTER", button, "CENTER", offset, offset)
  return t
end

-- The login, world entry and end-of-combat paths all use this entry point.
-- A UI replacement may finish creating the map after PLAYER_LOGIN.
function Launcher:Init()
  if ns.UI.MinimapRoute then ns.UI.MinimapRoute:Init() end
  if self.button then
    if self.pending then self:Refresh() end
    return
  end
  local map = findMap()
  if not map or inCombat() then return end
  local button = CreateFrame("Button", "FLAI_MinimapButton", map)
  self.map, self.button = map, button
  button:SetSize(SIZE, SIZE)
  button:SetFrameStrata("HIGH")
  button:SetFrameLevel(map:GetFrameLevel() + 8)
  button:SetClampedToScreen(true)
  button:EnableMouse(true)
  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:RegisterForDrag("LeftButton")

  self.highlight = texture(button, "BACKGROUND", 0, "Dot", 38, 0)
  self.highlight:SetVertexColor(1, 0.79, 0.34, 0.8)
  self.highlight:Hide()
  self.icon = texture(button, "ARTWORK", 0, "Forgeward", SIZE, 0)
  self.badgeBorder = texture(button, "OVERLAY", 1, "Dot", 12, 10)
  self.badgeBorder:SetVertexColor(0.06, 0.08, 0.13)
  self.badge = texture(button, "OVERLAY", 2, "Dot", 8, 10)
  self.badge:SetVertexColor(0.24, 0.94, 0.85)

  button:SetScript("OnEnter", enter)
  button:SetScript("OnLeave", leave)
  button:SetScript("OnClick", click)
  button:SetScript("OnMouseDown", function() self.moved = nil end)
  button:SetScript("OnDragStart", function()
    self.moved = true -- ignore a click on release, even if combat interrupts the drag
    if inCombat() then return end
    leave(button)
    self.dragging = true
    button:SetScript("OnUpdate", followCursor)
    followCursor()
  end)
  button:SetScript("OnDragStop", function()
    if self.dragging then followCursor() end
    self:EndDrag()
  end)
  button:SetScript("OnHide", function()
    self:EndDrag()
    leave(button)
  end)
  local function reposition()
    if inCombat() then self.pending = true
    elseif self.angle then self:Place(self.angle) end
  end
  button:SetScript("OnShow", reposition)
  map:HookScript("OnSizeChanged", reposition)
  button:RegisterEvent("PLAYER_REGEN_DISABLED")
  button:RegisterEvent("UI_SCALE_CHANGED")
  button:RegisterEvent("DISPLAY_SIZE_CHANGED")
  button:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then self:EndDrag() else reposition() end
  end)
  self:Refresh()
end

function Launcher:Command(action)
  local cfg = settings()
  if action == "" then
    cfg.hidden = not cfg.hidden
  elseif action == "hide" or action == "ocultar" then
    cfg.hidden = true
  elseif action == "show" or action == "mostrar" then
    cfg.hidden = false
  elseif action == "reset" or action == "restablecer" then
    self:EndDrag()
    cfg.angle, cfg.hidden = DEFAULT_ANGLE, false
  else
    return nil
  end
  if self.button then self:Refresh() else self:Init() end
  if inCombat() then return L("MINIMAP_DEFERRED", "The minimap icon will update after combat.") end
  if cfg.hidden then return L("MINIMAP_HIDDEN", "Minimap icon hidden. Use /flai minimap show to restore it.") end
  if not self.button then return L("MINIMAP_UNAVAILABLE", "Minimap unavailable. Type /flai to open the window.") end
  return L("MINIMAP_VISIBLE", "Minimap icon shown.")
end

-- Minimap distances are in yards. Do not use the estimated distance for an unknown zone:
-- even a small error puts nearby objectives on the wrong side of a building.
local Mini = { map = nil, layer = nil, marks = {}, strokes = {}, pins = {} }
ns.UI.MinimapRoute = Mini
local gold, teal, ink = {1, .79, .31}, {.29, .96, .91}, {.03, .07, .12}
local function read(fn, ...)
  local ok, a, b = safe.SafeCall(fn, ...)
  if ok then return safe.Public(a), safe.Public(b) end
end

-- Older Classic clients supply a zoom index instead of the radius in yards.
local outdoor = { [0]=700/3, 200, 500/3, 400/3, 100, 200/3 }
local indoor = { [0]=150, 120, 90, 60, 40, 25 }
local function viewRadius(map)
  local r = safe.SafeNum((read(C_Minimap and C_Minimap.GetViewRadius)))
  if r and r > 0 then return r end
  local zoom = safe.SafeNum((read(map.GetZoom, map)))
  if not zoom then return end
  local outside = tonumber((read(GetCVar, "minimapZoom")))
  local inside = tonumber((read(GetCVar, "minimapInsideZoom")))
  local small = outside and outside ~= zoom or outside == inside and read(IsIndoors) == true
  return (small and indoor or outdoor)[zoom]
end

local function position()
  if not C_Map then return end
  local id = safe.SafeNum((read(C_Map.GetBestMapForUnit, "player")))
  if not id or id < 1 then return end
  local pos = safe.SafeTable((read(C_Map.GetPlayerMapPosition, id, "player")))
  if not pos then return end
  local x, y = pos.x, pos.y
  if pos.GetXY then x, y = read(pos.GetXY, pos) end
  x, y = safe.SafeNum(x), safe.SafeNum(y)
  if not x or not y or x < 0 or y < 0 or x > 1 or y > 1 or x+y == 0 then return end
  return id, x*100, y*100
end

-- Clip both ends, including a leg which crosses the view with neither endpoint inside.
-- Unit coordinates are east/right and north/up. Inset the line to leave the rim clear.
local function strip(p, d, low, high, radius)
  if d == 0 then
    if math.abs(p) <= radius then return low, high end
    return 1, 0
  end
  local a, b = (-radius-p)/d, (radius-p)/d
  return math.max(low, math.min(a,b)), math.min(high, math.max(a,b))
end
local function clip(x, y, u, v, square, r)
  local dx, dy = u-x, v-y
  local a, b = 0, 1
  if square then
    a, b = strip(x, dx, a, b, r)
    a, b = strip(y, dy, a, b, r)
  else
    local len = dx*dx + dy*dy
    if len == 0 then return end
    local dot, cross = x*dx + y*dy, x*dy - y*dx
    local disc = len*r*r - cross*cross
    if disc < 0 then return end
    local half = math.sqrt(disc)
    a, b = math.max(0, (-dot-half)/len), math.min(1, (-dot+half)/len)
  end
  if a < b then return x+a*dx, y+a*dy, x+b*dx, y+b*dy end
end

local function line(self, x, y, u, v, color)
  if not self.layer.CreateLine then return end
  x, y, u, v = clip(x,y,u,v,self.square,self.lineLimit)
  if not x then return end
  x,y,u,v = x*self.rx,y*self.ry,u*self.rx,v*self.ry
  if (u-x)^2+(v-y)^2 < 4 then return end
  local i = self.lines+1
  local seg = self.strokes[i]
  if not seg then
    seg = {edge=self.layer:CreateLine(nil,"BACKGROUND"), path=self.layer:CreateLine(nil,"ARTWORK")}
    self.strokes[i]=seg
    seg.edge:SetThickness(4)
    seg.edge:SetColorTexture(ink[1],ink[2],ink[3],.85)
    seg.path:SetThickness(2)
  end
  self.lines=i
  seg.path:SetColorTexture(color[1],color[2],color[3],.94)
  seg.edge:SetStartPoint("CENTER",self.layer,x,y)
  seg.edge:SetEndPoint("CENTER",self.layer,u,v)
  seg.path:SetStartPoint("CENTER",self.layer,x,y)
  seg.path:SetEndPoint("CENTER",self.layer,u,v)
  seg.edge:Show()
  seg.path:Show()
end

local function mark(self, x, y, label, tint, priority)
  local reach = self.square and math.max(math.abs(x),math.abs(y)) or math.sqrt(x*x+y*y)
  local limit = self.markLimit
  -- The zone/coordinate text and the clock often sit inside the map. A
  -- straight north/south pointer should end before those labels, even on
  -- square layouts. Keep its actual bearing and leave the sides untouched.
  if y~=0 then
    local span = y>0 and .75 or .32
    local offset = math.abs(x/y)
    if offset<span then
      local margin = math.min(self.ry*.5,y>0 and 41 or 27)
      limit = math.min(limit,(1-margin/self.ry)*reach/math.abs(y))
    end
  end
  local edge = reach > limit
  if edge then
    if not priority then return end
    x, y = x*limit/reach, y*limit/reach
  end
  x, y = x*self.rx, y*self.ry
  -- Keep the player arrow and earlier steps readable in a tight cluster.
  if x*x+y*y < 17*17 then return end
  for i=1,self.count do
    local other=self.marks[i]
    if (other.x-x)^2+(other.y-y)^2 < 18*18 then return end
  end
  self.count=self.count+1
  local m = self.marks[self.count]
  if not m then
    m = CreateFrame("Frame", nil, self.layer)
    m:EnableMouse(false)
    m:SetSize(18,18)
    m.rim=texture(m,"BACKGROUND",0,"Dot",18,0)
    m.core=texture(m,"ARTWORK",0,"Dot",14,0)
    m.core:SetVertexColor(unpack(ink))
    m.arrow=texture(m,"OVERLAY",1,"Arrow",14,0)
    m.text=ns.UI.Skin.Text(m,10,"bold","value")
    m.text:SetPoint("CENTER",m,"CENTER",0,0)
    self.marks[self.count]=m
  end
  m.x,m.y=x,y
  m:ClearAllPoints()
  m:SetPoint("CENTER",self.layer,"CENTER",x,y)
  m.rim:SetVertexColor(unpack(tint))
  if edge then
    local angle = x==0 and (y>0 and 0 or math.pi)
      or math.atan(y/x) + (x<0 and math.pi or 0) - math.pi/2
    m.arrow:SetRotation(angle)
    m.arrow:SetVertexColor(unpack(tint))
    m.arrow:Show()
    m.text:Hide()
  else
    m.arrow:Hide()
    m.text:SetText(tostring(label))
    m.text:Show()
  end
  m:Show()
  return x/self.rx,y/self.ry
end
local function localOffset(self, pin)
  if not pin or pin.mapId ~= self.id then return end
  local x, y = pin.x, pin.y
  if not pin.percent then
    if x <= 1 then x=x*100 end
    if y <= 1 then y=y*100 end
  end
  local east, north
  if self.width then
    east, north = (x-self.px)*self.width/100, (self.py-y)*self.height/100
  else
    local dest = ns.Geo.WorldPosition(pin.percent and pin or {mapId=pin.mapId,x=x,y=y})
    if not dest then return end
    local player = self.world or ns.Geo.WorldPosition({mapId=self.id,x=self.px,y=self.py})
    if not player or player.continent ~= dest.continent then return end
    self.world=player
    east, north = player.y-dest.y, dest.x-player.x
  end
  return (east*self.cos + north*self.sin)/self.radius, (north*self.cos - east*self.sin)/self.radius
end

function Mini:Clear()
  self.lastId=nil
  for _,m in ipairs(self.marks) do m:Hide() end
  for _,seg in ipairs(self.strokes) do seg.edge:Hide() seg.path:Hide() end
  self.lines,self.count=0,0
end

function Mini:Paint()
  local id, x, y = position()
  local rx, ry = safe.SafeNum(self.map:GetWidth(),0)/2, safe.SafeNum(self.map:GetHeight(),0)/2
  local radius = viewRadius(self.map)
  local rotate = read(GetCVar, "rotateMinimap")
  local angle = 0
  if rotate=="1" or rotate==1 or rotate==true then angle=safe.SafeNum((read(GetPlayerFacing))) end
  if not id or not radius or not angle or rx<24 or ry<24 then
    if self.lastId or self.count>0 or self.lines>0 then self:Clear() end
    return
  end
  local square = read(GetMinimapShape)=="SQUARE"
  if self.lastId==id and self.px==x and self.py==y and self.angle==angle and self.radius==radius
    and self.rx==rx and self.ry==ry and self.square==square then return end
  self.id,self.px,self.py,self.angle,self.radius=id,x,y,angle,radius
  self.cos,self.sin=math.cos(angle),math.sin(angle)
  self.rx,self.ry,self.square=rx,ry,square
  self.lineLimit,self.markLimit=1-4/math.min(rx,ry),1-12/math.min(rx,ry)
  self.world,self.width=nil,nil
  local w,h=read(C_Map.GetMapWorldSize,id)
  w,h=safe.SafeNum(w),safe.SafeNum(h)
  if w and h and w>0 and h>0 then self.width,self.height=w,h end
  local oldLines,oldMarks=self.lines or 0,self.count or 0
  self.lines,self.count=0,0
  local journey=ns.Journey and ns.Journey.active
  local hideSteps=(journey and journey.source~="route") or (ForeverLevelAIDB and ForeverLevelAIDB.hideMapRoute)
  local focus, first
  for _,pin in ipairs(self.pins) do
    if pin.kind=="guide" then focus=pin break
    elseif pin.kind=="offRoute" and not journey then focus=pin
    elseif pin.step==1 and not hideSteps and not journey then first=pin end
  end
  focus=focus or first
  local fx,fy=localOffset(self,focus)
  if fx then
    local tint = focus.step and gold or ns.UI.MapPins.PIN_COLORS[focus.kind] or gold
    local mx,my=mark(self,fx,fy,focus.step or "!",tint,true)
    local distance=math.sqrt((fx*rx)^2+(fy*ry)^2)
    if distance>11 then line(self,fx*10/distance,fy*10/distance,mx or fx,my or fy,gold) end
  end
  local prev,ax,ay
  if not hideSteps then
    for _,pin in ipairs(self.pins) do
      if pin.step then
        local bx,by=localOffset(self,pin)
        if bx then
          if prev and pin.step==prev+1 then line(self,ax,ay,bx,by,teal) end
          if pin~=focus then mark(self,bx,by,pin.step,pin.step==1 and gold or teal,false) end
          prev,ax,ay=pin.step,bx,by
        else prev=nil end
      end
    end
  end
  for i=self.lines+1,oldLines do
    self.strokes[i].edge:Hide()
    self.strokes[i].path:Hide()
  end
  for i=self.count+1,oldMarks do self.marks[i]:Hide() end
  -- A temporarily missing scale or position must be retried, even when standing still.
  self.lastId=(self.width or self.world) and id or nil
end

function Mini:Sync(pins)
  self.pins=pins or {}
  if not self.layer then return self:Init() end
  local char=_G.ForeverLevelAICharDB
  local db=char and safe.SafeTable(char.v5)
  if #self.pins==0 or db and db.noMiniRoute then
    self:Clear()
    self.layer:Hide()
    return
  end
  self.lastId=nil
  self.layer:Show()
  self:Paint()
end

function Mini:Init()
  if #self.pins==0 then return end
  local map=findMap()
  if not map or inCombat() or self.map==map then return end
  if self.layer then self.layer:Hide() end
  self.layer=CreateFrame("Frame",nil,map)
  self.map,self.strokes,self.marks,self.lines,self.count=map,{},{},0,0
  self.layer:SetAllPoints(map)
  self.layer:SetFrameLevel(map:GetFrameLevel()+2)
  self.layer:EnableMouse(false)
  local dt=0
  self.layer:SetScript("OnUpdate",function(_,elapsed)
    dt=dt+elapsed
    if dt < .1 then return end
    dt=0
    self:Paint()
  end)
  self:Sync(ns.UI.MapPins and ns.UI.MapPins._pins)
end

return Launcher
