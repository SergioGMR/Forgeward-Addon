-- A single transient itinerary. Only the player's chosen goal/options survive a reload.
local _,ns=...
local J,S,G=ns.Journey,ns.Sanitize,ns.Engine.InstanceGuide
local T,read,num,tbl=G.lang,G.read,S.SafeNum,S.SafeTable
local arrow,pins=ns.UI.Arrow,ns.UI.MapPins
local function locked() return read(InCombatLockdown)==true end
local function same(a,b)
  return a and b and a.mapId==b.mapId and a.x==b.x and a.y==b.y and a.questId==b.questId
    and a.phase==b.phase and a.objective==b.objective and a.key==b.key
end
J.Same=same
local function record(id)
  local comp=ns.LoadCompendium and ns.LoadCompendium() or _G.ForeverLevelAI_Compendium
  local rec=comp and comp.GetQuest and comp:GetQuest(id)
  if rec and rec.id==id and not rec.synthetic and not rec.template then return rec end
end
J.Record=record
local function qapi(name,id)
  return read(C_QuestLog and C_QuestLog[name],id)
end
function J.Phase(phase)
  if phase=="start" then return T("Recoger misión","Pick up quest") end
  if phase=="end" then return T("Entregar misión","Turn in quest") end
  if phase=="objective" then return T("Objetivo","Objective") end
  return T("Destino","Destination")
end
local function points(rec,phase,index)
  if phase=="start" then return rec.starterCoords end
  if phase=="end" then return rec.enderCoords end
  local obj=rec.objectives and rec.objectives[index]
  return obj and obj.coords
end
local function blockedPickup(id,rec)
  if not (ns.QuestSkills and ns.QuestSkills.Rule(id)) or qapi("IsOnQuest",id)==true then return false end
  local level=num(read(UnitLevel,"player"))
  if level and level>0 and rec and level<num(rec.minLevel,1) then return true end
  return not ns.QuestSkills.Check(id,ns.Collect:Professions())
end
function J.RecheckSkills()
  local a=J.active
  if a and a.goal.phase=="start" and ns.QuestSkills.Rule(a.goal.questId) then a.journal=true end
end
function J.QuestGoal(rec,name,phase,index,chosen)
  if phase=="start" and blockedPickup(rec.id,rec) then return end
  local here=J.Position()
  local choices,best,bestScore={},nil,nil
  local state
  for _,raw in ipairs(points(rec,phase,index) or {}) do
    local pt=J.Point(raw) and J.Point(ns.Geo.ResolvePoint(raw) or raw)
    if pt then
      choices[#choices+1]=pt
      local score=0
      if here and here.mapId==pt.mapId then
        score=here.x and (ns.Geo.DistanceYards(here,pt) or 0) or 0
      elseif here and not chosen then
        state=state or J.State()
        local trip=J.Plan(here,pt,state)
        score=100000+(trip.cost or 100000)
      end
      if not best or score<bestScore then best,bestScore=pt,score end
    end
  end
  local goal
  if chosen then
    if not J.Point(chosen) then return end
    goal=J.Point(ns.Geo.ResolvePoint(chosen) or chosen)
  else goal=J.Point(best) end
  if not goal then return end
  if rec.faction=="Alliance" or rec.faction=="Horde" then goal.side=rec.faction end
  goal.questId,goal.phase,goal.objective=rec.id,phase,index
  goal.name,goal.label=name,J.Phase(phase).." · "..name
  goal.choices=choices
  local o=index and rec.objectives and rec.objectives[index]
  goal.targetId=o and o.targetId
  return goal
end

local function only(list,test)
  local found,n=nil,0
  for _,v in ipairs(list) do
    if tbl(v) and test(v) then found,n=v,n+1 end
  end
  if n==1 then return found end
end
-- The catalog holds no objective text: the client's line is recognised by the name of the target.
local function targetName(obj)
  if not obj.targetId then return end
  local name,known
  if obj.type=="collect" then name,known=ns.Names.ItemName(obj.targetId)
  elseif obj.type=="kill" or obj.type=="talk" then name,known=ns.Names.NpcName(obj.targetId) end
  return known and name or nil
end
local function names(v,obj)
  local text,name=S.SafeStr(v.text),targetName(obj)
  return text and name and text:find(name,1,true) and true or false
end
-- Client objective order need not match catalog order. Match an explicit target, else the only objective,
-- the only required count or the only target name.
local function match(rec,obj,log)
  if not rec or not obj then return end
  local function targetId(v) return num(v.targetId) or num(v.targetID) end
  for _,v in ipairs(log) do
    if tbl(v) and obj.targetId and targetId(v)==obj.targetId then return v end
  end
  if #rec.objectives==1 and #log==1 then
    local v=tbl(log[1])
    if v and not targetId(v) and (not num(v.numRequired) or num(v.numRequired)==obj.count) then return v end
  end
  if obj.count and only(rec.objectives,function(o) return o.count==obj.count end) then
    local v=only(log,function(v) return num(v.numRequired)==obj.count end)
    if v and not targetId(v) then return v end
  end
  local v=only(log,function(v) return not targetId(v) and names(v,obj) end)
  if v and only(rec.objectives,function(o) return names(v,o) end) then return v end
end
local function done(v)
  return v and (S.SafeBool(v.finished) or num(v.numRequired,0)>0 and num(v.numFulfilled,0)>=num(v.numRequired))
end
-- Dungeon plans also read the sanitised quest log, whose objectives can be
-- ordered differently than the catalog. Never skip one on position alone.
function J.ObjectiveDone(rec,obj,log)
  local v=match(rec,obj,log or {})
  return done(v) or v and num(v.required,0)>0 and num(v.fulfilled,0)>=num(v.required)
end
local function nextObjective(goal,rec,log)
  for i,obj in ipairs(rec.objectives or {}) do
    local v=match(rec,obj,log)
    if not done(v) and (v or #rec.objectives==1) then
      local result=J.QuestGoal(rec,goal.name,"objective",i)
      if result then return result end
    end
  end
  -- Still ambiguous: the quest is accepted, so lead to the first pending point instead of the giver.
  for i,obj in ipairs(rec.objectives or {}) do
    if not done(match(rec,obj,log)) then
      local result=J.QuestGoal(rec,goal.name,"objective",i)
      if result then return result end
    end
  end
  -- A delivery has no objective to reach: lead to its turn-in.
  if #(rec.objectives or {})==0 and #log==0 then return J.QuestGoal(rec,goal.name,"end") end
end
local function journal(goal)
  local id=goal.questId
  if not id then return end
  local active=S.SafeBool(qapi("IsOnQuest",id))
  if not active then
    if qapi("IsQuestFlaggedCompleted",id)==true then return nil,"finished" end
    if goal.phase=="start" and blockedPickup(id) then return nil,"blocked" end
    return T("Comprobar oferta en el PNJ","Check the offer at the NPC")
  end
  local rec=record(id)
  if not rec then return end
  if ns.UI.HUD.LogReady(id) then
    return T("Lista para entregar","Ready to turn in"),goal.phase~="end" and J.QuestGoal(rec,goal.name,"end") or nil
  end
  local log=tbl(qapi("GetQuestObjectives",id),{})
  if goal.phase=="end" then
    if #(rec.objectives or {})==0 and #log==0 then return T("En el diario","In quest log") end
    return T("Faltan objetivos antes de entregar","Complete the objectives before turning in")
  end
  local v=match(rec,(rec.objectives or {})[goal.objective],log)
  if goal.phase=="start" or done(v) then
    local target=nextObjective(goal,rec,log)
    return T("En el diario","In quest log"),target or goal.phase=="start" and "accepted" or nil
  end
  if v and num(v.numRequired,0)>0 then
    return num(v.numFulfilled,0).." / "..num(v.numRequired)
  end
  return T("Consulta el progreso en el diario","Check progress in the quest log")
end
J.Journal=journal
function J.Prerequisite(rec)
  local function finished(id) return qapi("IsQuestFlaggedCompleted",id)==true end
  local function missing(id)
    local prior=record(id)
    if not prior then return end
    local name=ns.Names.QuestTitle(id) or "#"..id
    if qapi("IsOnQuest",id)==true then
      if ns.UI.HUD.LogReady(id) then return J.QuestGoal(prior,name,"end") end
      return nextObjective({name=name},prior,tbl(qapi("GetQuestObjectives",id),{}))
    end
    return J.QuestGoal(prior,name,"start")
  end
  for _,id in ipairs(rec.prereqAll or {}) do
    if not finished(id) then return missing(id) end
  end
  for _,id in ipairs(rec.prereqAny or {}) do if finished(id) then return end end
  for _,id in ipairs(rec.prereqAny or {}) do
    local p=missing(id)
    if p then return p end
  end
end

local function save(a)
  if a.source~="guide" or not a.side then return end
  local goal=J.Copy(a.goal)
  goal.choices=nil
  J.Database(a.side).selection={goal=goal,options=J.Copy(a.options),inLog=a.inLog}
end
function J.Release()
  local a=J.active
  if not a then return end
  J.active=nil
  if a.source=="guide" and a.side then J.Database(a.side).selection=nil end
  pins:SetGuidePin(nil)
  pins:SetJourneyPoint("destination",nil)
  pins:SetJourneyPoint("area",nil)
  pins:SetJourneyPoint("preview",nil)
  if ns.UI.HUD.Refresh then ns.UI.HUD:Refresh() end
end
local function stop(a)
  if a.source=="offRoute" then ns.UI.HUD:_clearOffRouteSelection(true)
  elseif a.source=="guide" then arrow:EndGuide()
  else arrow:ClearWaypoint() end
end
local function display(a,step,here,waiting)
  local goal=a.goal
  local point=step and step.point
  local title=step and step.title or a.plan.problem
  local textOnly=waiting or not point or step.mode=="flight" or not here or not here.x or here.mapId~=point.mapId
  local badge=step and (a.index.." / "..#a.plan.steps) or T("Sin enlace","No link")
  local signature=table.concat({a.index,title,waiting or "",a.progress or "",tostring(textOnly)},"|")
  if a.shown==signature then return end
  a.shown=signature
  local nextStep=a.plan.steps[a.index+1]
  a.title=title
  a.note=waiting or (step and (step.note or step.reason)) or (nextStep and T("Después · ","Next · ")..nextStep.title)
  local area=not waiting and step and step.area
  if area then a.note=T("Busca el ? en el mapa · ","Look for ? on the map · ")..(a.note or title) end
  if a.progress then a.note=(a.note and a.note.." · " or "")..a.progress end
  local p=point or goal
  arrow:_setTarget(p.mapId,p.x,p.y,title,a.source,badge,nil,{journey=true,guideKey=goal.key,
    textOnly=textOnly and true or false,instruction=waiting or (step and step.mode=="flight"
    and T("Mapa de vuelos","Flight map") or T("Ver recorrido","View journey"))})
  pins:SetGuidePin(not waiting and point or nil,title)
  pins:SetJourneyPoint("area",area,T("Zona orientativa · ","Approximate area · ")..title)
  -- The solver already owns a marker for its destination. Keep a single copy.
  local extra=a.source=="guide" and (waiting or not step or step.mode~="goal")
  pins:SetJourneyPoint("destination",extra and goal or nil,goal.label)
  J.Refresh()
end
local function near(here,point,radius)
  if not here or not here.x or not point or here.mapId~=point.mapId then return false end
  local d=ns.Geo.DistanceYards(here,point)
  return d and d<=radius
end
local transports={flight=true,tram=true,boat=true,zeppelin=true,portal=true}
local function arrival(s)
  if s.mode=="flight" then
    local master=J.masters[s.toNode]
    return master and master.point
  end
  for _,e in ipairs(J.connections) do
    if e.from==s.to and e.to==s.from and e.mode==s.mode then return e.point end
  end
end
-- Yards on foot with the plan, a straight line per leg between its points, and whether it rides something.
-- A leg that cannot be measured adds nothing.
local function walked(here,plan)
  local at,total,rides=here,0,false
  for _,s in ipairs(plan.steps) do
    if s.point then
      total=total+(at and ns.Geo.DistanceYards(at,s.point) or 0)
      at=s.point
    end
    if transports[s.mode] then at,rides=arrival(s),true end
  end
  return total,rides
end
-- An automatic journey only replaces the plain arrow when it helps: it has a path and, when it rides
-- something, it walks less than half the straight line. A walking departure still wins: it avoids mountains.
local function helps(here,goal,plan)
  if plan.problem then return false end
  local foot,rides=walked(here,plan)
  if not rides then return true end
  for _,e in ipairs(J.connections) do
    if e.from==here.mapId and e.to==goal.mapId and not transports[e.mode] then return true end
  end
  local direct=here.x and ns.Geo.DistanceYards(here,goal)
  return not direct or foot<direct/2
end
-- Back to the arrow the route or the off-route list would have shown.
local function plain(a)
  local source,entry=a.source,a.entry
  arrow:ClearWaypoint() -- a text-only leg already sits on the destination: it must not be taken for it
  if source=="route" then arrow:SyncFromSteps(arrow._lastSteps)
  else arrow:SetOffRouteTarget(entry) end
end

local function learn(a,step,here)
  -- A single, continuous surface crossing, never a hearth, flight, teleport or loading screen.
  if not step or step.mode~="walk" or step.point or not a.last or not here.x or here.mapId~=step.to
    or a.last.mapId~=step.from or not a.side or a.flying or a.interrupted then return end
  local d,kind=ns.Geo.DistanceYards(a.last,here)
  local region=step.area
  if region and (math.abs(a.last.x-region.x)>9 or math.abs(a.last.y-region.y)>12) then return end
  if kind=="world" and d and d<30 and a.lastTime and GetTime()-a.lastTime<2 then
    J.Database(a.side).crossings[step.from.."-"..step.to]=J.Point(a.last)
  end
end

function J.Tick()
  local a=J.active
  if not a or locked() then return end
  if a.cancel or (a.side and G.Faction() and a.side~=G.Faction()) then stop(a) return end
  local instance=tonumber(string.match(S.SafeStr(a.goal.key,""),"^dungeon:(%d+)$"))
  if instance and G.InstanceId()==instance then
    -- A saved approach can be restored inside its destination before the
    -- first waypoint exists. Release that journey without clearing the route.
    if arrow:GetGuide() then stop(a) else J.Release() end
    return
  end
  if a.journal then
    a.journal=nil
    local progress,nextGoal=journal(a.goal)
    if nextGoal=="finished" or nextGoal=="accepted" or nextGoal=="blocked" then stop(a) return end
    if nextGoal and not same(nextGoal,a.goal) then
      a.goal,a.dirty=nextGoal,true
      progress=journal(nextGoal)
    end
    a.progress=progress
    if a.goal.questId and qapi("IsOnQuest",a.goal.questId)==true then a.inLog=true end
    save(a)
  end
  local here=J.Position()
  local step=a.plan.steps[a.index]
  local flying=S.SafeBool(read(UnitOnTaxi,"player"))
  if flying or arrow._taxi or (flying==nil and a.flying) then
    a.flying=true
    display(a,step,here,T("En vuelo","In flight"))
    return
  end
  if not here then
    display(a,step,nil,T("En tránsito","In transit"))
    return
  end
  if a.origin~=here.mapId or a.flying then
    if not a.candidate or a.candidate.mapId~=here.mapId then
      learn(a,step,here)
      a.candidate=here
      display(a,step,here,T("En tránsito","In transit"))
      return
    end
    -- The tram has no useful outdoor coordinates. Retain the boarding instruction through the instance.
    if step and (step.mode=="tram" or step.mode=="boat" or step.mode=="zeppelin") and here.mapId~=step.to
      and not a.flying and (not here.x or read(IsInInstance) or (step.mode=="tram" and not J.Origins[here.mapId])) then
      display(a,step,here,T("En tránsito","In transit"))
      return
    end
    a.dirty=true
  end
  a.candidate,a.flying,a.interrupted=nil,nil,nil
  if a.dirty then
    a.plan=J.Plan(here,a.goal,nil,a.options)
    a.origin,a.index,a.dirty,a.shown=here.mapId,1,nil,nil
    if a.source~="guide" and not helps(here,a.goal,a.plan) then plain(a) return end
    step=a.plan.steps[1]
  end
  if here.x then a.last,a.lastTime=here,GetTime() end
  if step and step.mode=="flight" and here.x and not near(here,step.point,55) then
    a.index=a.index-1
    step=a.plan.steps[a.index]
  end
  if step and (step.mode=="master" and near(here,step.point,16)
    or step.mode=="via" and (near(here,step.point,40) or here.x and
      (here[step.via.axis]-step.point[step.via.axis])*step.via.sign>1)) then
    a.index=a.index+1
    step=a.plan.steps[a.index]
  end
  if step and step.mode=="goal" and a.source~="guide" and here.x then
    plain(a)
    return
  end
  display(a,step,here,not here.x and T("Sin posición","No position") or nil)
end
local function schedule(a)
  if J.active~=a or not C_Timer or not C_Timer.After then return end
  C_Timer.After(.75,function()
    if J.active~=a then return end
    local ok,err=pcall(J.Tick)
    if ok then schedule(a) elseif ns.ReportError then ns.ReportError("Journey",err) end
  end)
end
local function options(opt)
  opt=tbl(opt,{})
  return {noFlights=opt.noFlights==true,skipFlight=num(opt.skipFlight),detour=opt.detour==true,portals=opt.portals==true}
end
function J.Start(goal,opt,source,entry)
  if not J.Point(goal) or not S.SafeStr(goal.label) or locked() or not J.Enabled() then return false end
  if goal.phase=="start" and goal.questId and blockedPickup(goal.questId) then return false end
  local here=J.Position()
  local plan=J.Plan(here,goal,nil,opt)
  if (not source and plan.problem) or plan.wrongSide then return false end
  if not source then ns.UI.HUD:_clearOffRouteSelection(false) end
  if arrow:GetGuide() or J.active then arrow:ClearWaypoint() end
  pins:SetJourneyPoint("preview",nil)
  local a={goal=J.Copy(goal),side=G.Faction(),options=options(opt),plan=plan,index=1,
    origin=here and here.mapId,source=source or "guide",entry=entry,journal=true}
  J.active=a
  J.Tick()
  schedule(a)
  return J.active==a
end
function J.Follow(entry,label,source)
  if not J.Enabled() or not J.Point(entry) then return end
  local ep=tbl(entry.episode,{})
  if ep.synthetic or ep.template or ep.pointApprox or ep.objectivesUnknown or entry.objectivesUnknown then return end
  local goal=J.Point(entry)
  goal.label,goal.name,goal.key=label,label,source..":"..tostring(entry.id)
  local a=J.active
  if a and a.source==source and same(goal,a.goal) then
    a.entry=entry
    return true
  end
  local here=J.Position()
  if not here or here.mapId==goal.mapId or not num(entry.id) then return end
  if locked() then return false end
  if not helps(here,goal,J.Plan(here,goal)) then return end
  return J.Start(goal,nil,source,entry)
end
local restorePending
function J.Restore()
  restorePending=nil
  local side=G.Faction()
  if not side or J.active and J.active.source=="guide" or not J.Enabled() then return end
  if locked() then restorePending=true return end
  local db=J.Database(side)
  local saved=tbl(db.selection)
  if not saved then return end
  local goal=tbl(saved.goal)
  if not J.Point(goal) or not S.SafeStr(goal.label) then db.selection=nil return end
  if goal.questId then
    local rec=num(goal.questId) and record(goal.questId)
    if not rec then return end
    if qapi("IsQuestFlaggedCompleted",goal.questId)==true or saved.inLog and qapi("IsOnQuest",goal.questId)==false then
      db.selection=nil
      return
    end
    local fresh=J.QuestGoal(rec,S.SafeStr(goal.name,"#"..goal.questId),goal.phase,goal.objective)
    if not fresh then db.selection=nil return end
    local found=false
    for _,p in ipairs(fresh.choices) do
      if p.mapId==goal.mapId and p.x==goal.x and p.y==goal.y then found=true end
    end
    if found then goal.choices,goal.side=fresh.choices,fresh.side else goal=fresh end
    if goal.side and goal.side~=side then db.selection=nil return end
  end
  J.Start(goal,options(saved.options),"guide")
end
local events=CreateFrame("Frame")
for _,e in ipairs({"PLAYER_ENTERING_WORLD","PLAYER_LEAVING_WORLD","QUEST_LOG_UPDATE","QUEST_ACCEPTED",
  "QUEST_TURNED_IN","QUEST_REMOVED","BAG_UPDATE_DELAYED","PLAYER_REGEN_ENABLED"}) do
  pcall(events.RegisterEvent,events,e)
end
events:SetScript("OnEvent",function(_,event,id)
  local a=J.active
  if event=="PLAYER_ENTERING_WORLD" then
    if C_Timer and C_Timer.After then C_Timer.After(1,J.Restore) end
  elseif event=="PLAYER_REGEN_ENABLED" and restorePending then J.Restore()
  elseif a then
    if event=="PLAYER_LEAVING_WORLD" then a.interrupted=true
    elseif event=="BAG_UPDATE_DELAYED" then
      if a.plan.gate or a.plan.flight then a.dirty=true end
    elseif event=="QUEST_REMOVED" or event=="QUEST_TURNED_IN" then
      if num(id) and num(id)==a.goal.questId then a.cancel=true end
    elseif event=="QUEST_LOG_UPDATE" or event=="QUEST_ACCEPTED" then a.journal=true end
  end
end)
