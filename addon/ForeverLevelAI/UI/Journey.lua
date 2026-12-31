-- V5 trip preview. Each history entry owns its choices, never the running controller.
local _,ns=...
local J,V,S=ns.Journey,ns.V5,ns.Sanitize
local T,row=V.T,V.Row
local function place(pt)
  if not pt then return "—" end
  local zone=ns.Names.MapName(pt.mapId)
  if not pt.x then return zone end
  local xy=string.format("%.1f / %.1f",pt.x,pt.y)
  if T(true,false) then xy=xy:gsub("%.",",") end
  return zone.." · "..xy
end
local function locked() return InCombatLockdown and InCombatLockdown() end
-- A small world map can sit entirely behind the V5 window. Only return to
-- the page we hid, and relinquish the return if the user reopens Forgeward.
local returnPage
local function closePreview()
  local map=_G.WorldMapFrame
  -- OnHide also runs when the whole interface is hidden, with the map still open.
  if map:IsShown() then return end
  local page=returnPage
  returnPage=nil
  ns.UI.MapPins:SetJourneyPoint("preview",nil)
  if not page or locked() then return end
  -- One frame later: Escape hides the map first and then the special windows, Forgeward among them.
  local function reopen()
    local shell=ns.Shell
    if V.live and not locked() and not map:IsShown() and not shell:IsShown() and shell._activeParams==page then
      shell:Show()
    end
  end
  if C_Timer and C_Timer.After then C_Timer.After(0,reopen) else reopen() end
end
local function showMap(point,label)
  return function()
    if locked() then return end
    local map=_G.WorldMapFrame
    if not map or not map.SetMapID then return end
    local pins=ns.UI.MapPins
    if not map:IsShown() then
      if ShowUIPanel then ShowUIPanel(map) else map:Show() end
    end
    if not map:IsShown() then return end
    if map.HookScript and pins._previewHook~=map then
      map:HookScript("OnHide",closePreview)
      pins._previewHook=map
    end
    local function present(p)
      return p and p.mapId==point.mapId and p.x==point.x and p.y==point.y
    end
    if present(pins._guidePin) or present(pins._goalPin) or present(pins._areaPin) then pins:SetJourneyPoint("preview",nil)
    else pins:SetJourneyPoint("preview",point,label) end
    map:SetMapID(point.mapId)
    pins:RefreshWorldMap()
    local shell=ns.Shell
    if map:IsShown() and map.HookScript and shell:IsShown() then
      if not shell._journeyReturnHook then
        shell.frame:HookScript("OnShow",function() returnPage=nil end)
        shell._journeyReturnHook=true
      end
      returnPage=shell._activeParams
      shell:Hide()
    end
  end
end
function J.Open(goal,opt,follow)
  if locked() or not goal then return end
  local shell=ns.Shell
  if not shell:IsShown() then shell:Show() end
  shell:SelectSection("chains",{cardKind="journey",cardId=goal.questId,
    destination={goal=J.Copy(goal),options=J.Copy(opt or {}),follow=follow}})
end
function J.View()
  local a=J.active
  if a then J.Open(a.goal,a.options,true) return end
  local wp=ns.UI.Arrow:GetGuide()
  if wp then
    local goal=J.Point(wp.point)
    if goal then
      goal.label,goal.name,goal.key=wp.label,wp.label,wp.guideKey
      J.Open(goal)
    end
  end
end
function J.Refresh()
  local shell=ns.Shell
  if locked() or not shell or not shell:IsShown() or not V.live then return end
  if shell._activeParams and shell._activeParams.cardKind=="journey" then V.Refresh()
  elseif shell._activeSection=="dashboard" or shell._activeSection=="route" then shell:RefreshRoute() end
end
function J.Link(shell,item,point,label,kind,goal)
  if not V.live or item.example or not J.Point(point) then return end
  local here=J.Position()
  local selected=J.active and goal and J.Same(J.active.goal,goal)
  local incompatible=goal and goal.side and goal.side~=ns.Engine.InstanceGuide.Faction()
  if here and point.mapId==here.mapId and not selected and not incompatible and not (goal and #goal.choices>1) then return end
  if not goal then
    goal=J.Point(point)
    goal.name,goal.label,goal.key=label,label,item.guideKey
    local key=item.guideKey or ""
    local id=tonumber(key:match("^zf:(%d+)$") or key:match("^dungeonQuest:(%d+)$"))
    if id then
      local rec=J.Record(id)
      if rec then
        local phase="start"
        for _,pt in ipairs(rec.enderCoords or {}) do
          if point.mapId==pt.mapId and point.x==pt.x and point.y==pt.y and
            (item.turnin or ns.UI.HUD.StepKind({id=id})~="accept") then phase="end" end
        end
        goal=J.QuestGoal(rec,ns.Names.QuestTitle(id) or label,phase,nil,point) or goal
      end
    end
  end
  goal.kind=kind
  item.destination=point
  item.action=selected and T("Ver recorrido","View journey") or T("Cómo llegar","Directions")
  item.click=function()
    if J.active and J.Same(goal,J.active.goal) then J.View() else J.Open(goal) end
  end
  return true
end
local function stepNote(s)
  local text=s.reason or s.note or ""
  if s.cost then text=text.." · "..ns.UI.Details.Coin(s.cost) end
  if s.point then return text~="" and text.." · "..place(s.point) or place(s.point) end
  return text~="" and text or T("Sigue la señalización hasta ","Follow signs to ")..ns.Names.MapName(s.to)
end
local function alternatives(vm,d,plan)
  local opt=d.options
  local function change(k,value)
    return function()
      opt[k]=value
      if k=="noFlights" then opt.skipFlight=nil end
      d.alternatives,d.follow=nil,nil
      V.Refresh()
    end
  end
  row(vm,T("Vuelos","Flights"),T("Solo para este viaje","For this trip only"),
    opt.noFlights and T("Permitir vuelos","Allow flights") or T("Sin vuelos","No flights"),change("noFlights",not opt.noFlights))
  if plan.flight or opt.skipFlight then
    local skip=opt.skipFlight
    local target=J.masters[skip or plan.flight]
    row(vm,target and target.name or "—",T("Conservar las demás conexiones","Keep other connections"),
      skip and T("Restablecer","Restore") or T("Evitar vuelo","Avoid flight"),change("skipFlight",not skip and plan.flight or nil))
  end
  row(vm,T("Valle de los Reyes","Valley of Kings"),T("La puerta requiere la llave en las bolsas","The gate requires the key in your bags"),
    opt.detour and T("Usar llave","Allow key") or T("Rodear","Bypass"),change("detour",not opt.detour))
  row(vm,T("Portal de Dalaran","Dalaran portal"),T("Actívalo solo si tienes acceso","Enable only if you have access"),
    opt.portals and T("Excluir","Exclude") or T("Tengo acceso","I have access"),change("portals",not opt.portals))
  vm.actions={{T("Ver recorrido","View journey"),function() d.alternatives=nil V.Refresh() end}}
end
V.views["chains/journey"]=function(vm,p)
  local d=p.destination
  vm.title=T("Cómo llegar","Directions")
  if not d or not J.Point(d.goal) then vm.summary=T("Ubicación pendiente","Location pending") return end
  local a,here=J.active,J.Position()
  if d.follow and a and (J.Same(a.goal,d.goal) or d.goal.questId and d.goal.questId==a.goal.questId) then
    d.goal=J.Copy(a.goal)
  end
  local goal,opt=d.goal,d.options
  local following=a and d.follow and J.Same(a.goal,goal)
  local state=J.State()
  local plan=following and a.plan or J.Plan(here,goal,state,opt)
  local index=following and a.index or 1
  local step=plan.steps[index]
  local progress,nextGoal=J.Journal(goal)
  if nextGoal=="blocked" then
    vm.heading=goal.name or goal.label
    vm.summary=ns.QuestSkills.Describe(goal.questId)
    vm.actions={{T("Ver misión","View quest"),function() V.Go("chains","quest",goal.questId) end}}
    return
  end
  vm.caption=here and here.mapId==goal.mapId and place(goal)
    or (here and ns.Names.MapName(here.mapId) or "—").." → "..place(goal)
  vm.heading=goal.name or goal.label
  vm.summary=J.Phase(goal.phase).." · "..(progress or place(goal))
  vm.hint=step and (index.." / "..#plan.steps.." · "..step.title) or plan.problem
  if d.alternatives then alternatives(vm,d,plan) return end
  local function toggle()
    d.alternatives=true
    local cur=ns.Nav:Current()
    if cur then cur.page=1 end
    V.Refresh()
  end
  local function start()
    d.follow=true
    if not J.Start(goal,opt) then d.follow=nil end
    V.Refresh()
  end
  local function resume()
    ns.UI.Arrow:EndGuide()
    d.follow=nil
    V.Refresh()
  end
  local map={T("Ver en el mapa","View on map"),showMap(goal,goal.label)}
  local other={T("Otras rutas","Other routes"),toggle}
  local first={T("Guiarme","Guide me"),start}
  if following and a.source=="guide" then first={T("Retomar ruta","Resume route"),resume} end
  if (plan.problem or nextGoal=="finished") and not following then vm.actions={map,other}
  else vm.actions={first,other,map} end
  if goal.phase=="start" and goal.questId then
    local rec=J.Record(goal.questId)
    local prior=rec and J.Prerequisite(rec)
    if prior then row(vm,T("Comprobar previa · ","Check prerequisite · ")..prior.name,place(prior),
      vm.title,function() J.Open(prior) end,T("Ficha","Details"),function() V.Go("chains","quest",prior.questId) end) end
  end
  if type(nextGoal)=="table" then
    row(vm,T("Según el diario · ","Quest log · ")..nextGoal.label,place(nextGoal),vm.title,function() J.Open(nextGoal) end)
  end
  local approximate
  for i,s in ipairs(plan.steps) do
    if i>=index then
      approximate=approximate or s.area~=nil
      local note=stepNote(s)
      if following and i==index and a.note then note=a.note end
      local marker=s.point or s.area
      local label=s.area and T("Zona orientativa · ","Approximate area · ")..s.title or s.title
      row(vm,(i==index and "› " or "")..i.." · "..s.title,note,
        marker and (s.area and T("Ver zona ≈","Area ≈") or T("Mapa","Map")),marker and showMap(marker,label))
    end
  end
  if plan.gate and not state.key then
    row(vm,T("Valle de los Reyes · Acceso sin confirmar","Valley of Kings · Access unconfirmed"),
      T("Sin llave confirmada, toma el paso al sur de Kargath.","Without the key, use the pass south of Kargath."))
  end
  if plan.text then row(vm,T("Tramos sin coordenada exacta","Sections without an exact position"),
    approximate and T("El ? indica una zona aproximada. La guía avanza al cruzar.","A ? marks an approximate area. Guidance advances when you cross.")
    or T("La guía avanza al cruzar.","Guidance advances when you cross.")) end
  if goal.mapId==1427 and state.faction then
    local id=state.faction=="Alliance" and 74 or 75
    local known=false
    for _,v in ipairs(state.knownFlightNodes) do if v==id then known=true end end
    local flight=J.masters[id]
    if not known then row(vm,T("Si te falta el vuelo, habla con el maestro","If needed, unlock this flight path"),
      place(flight.point),T("Mapa","Map"),showMap(flight.point,flight.name)) end
  end
  for i,pt in ipairs(goal.choices or {}) do
    if #goal.choices>1 then
      local chosen=pt.mapId==goal.mapId and pt.x==goal.x and pt.y==goal.y
      row(vm,T("Zona del objetivo ","Objective area ")..i..(chosen and T(" · Seleccionada"," · Selected") or ""),place(pt),
        T("Mapa","Map"),showMap(pt,goal.label),not chosen and T("Elegir","Select"),not chosen and function()
          goal.mapId,goal.x,goal.y=pt.mapId,pt.x,pt.y
          d.follow=nil
          local cur=ns.Nav:Current()
          if cur then cur.page=1 end
          V.Refresh()
        end or nil)
    end
  end
  if plan.wrongSide then return end
  row(vm,T("Solo destino","Destination only"),place(goal),T("Marcar","Mark"),function()
    if not locked() then ns.UI.Arrow:SetWaypointFromPoint(goal,goal.label) ns.Shell:Hide() end
  end,goal.questId and T("Ficha","Details"),goal.questId and function() V.Go("chains","quest",goal.questId) end)
end
