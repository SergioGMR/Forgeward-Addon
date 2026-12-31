-- Per-character dungeon preparation. Points and prerequisites come from the quest bands.
local _,ns=...
local S=ns.Sanitize
local G={version=2,instance=209,offers={},complete={},killed={}}
ns.Engine.InstanceGuide=G
local function read(fn,...)
  local ok,v=S.SafeCall(fn,...)
  if ok then return S.Public(v) end
end
G.read=read
local function lang(es,en)
  local loc=GetLocale and GetLocale()
  if loc=="esES" or loc=="esMX" then return es end
  return en
end
G.lang=lang
G.entries={
  {id=3042,goal={"20 frascos","20 flasks"}},
  {id=2768,boss={7604},goal={"Pirámide · Vara","Pyramid · Rod"}},
  {id=2865,lead=2864,goal={"5 caparazones","5 shells"}},
  {id=3527,chain={3520},boss={8127,7795},goal={"Theka y Velratha · Dos tablillas","Theka and Velratha · Two tablets"}},
  {id=2770,lead=2769,boss={7273},goal={"Gong · Escama","Gong · Scale"}},
  {id=2846,lead=2861,boss={7795},goal={"Velratha · Tiara","Velratha · Tiara"}},
  {id=2991,side="Alliance",chain={2988,2989,2990},boss={7796},goal={"Pirámide · Medallón","Pyramid · Medallion"}},
  {id=96770,side="Alliance",unverifiedStart=true,boss={7271},goal={"Zum’rah · Cabeza","Zum’rah · Head"}},
  {id=2936,side="Horde",chain={2933,2934,2935},goal={"Revisa el objetivo del diario","Check the quest log"}},
  {id=96775,side="Horde",unverifiedStart=true,boss={7271},goal={"Zum’rah · Cabeza","Zum’rah · Head"}},
}
function G.Faction()
  local f=read(UnitFactionGroup,"player")
  if f=="Alliance" or f=="Horde" then return f end
end
-- Internal keys disambiguate wings sharing the same instance and area (e.g. Scarlet Monastery).
G.list = ns.Catalog and ns.Catalog.dungeons or {}
local byKey, byNpc, byQuest, byInstance, shared = {}, {}, {}, {}, {}
local zfDetails={}
for _,entry in ipairs(G.entries) do zfDetails[entry.id]=entry end
for _, d in ipairs(G.list) do
  byKey[d.key] = d
  if byInstance[d.instance] then shared[d.instance]=true end
  byInstance[d.instance] = byInstance[d.instance] or d
  for _, id in ipairs(d.bosses) do byNpc[id] = d end
  for _, id in ipairs(d.quests) do byQuest[id] = byQuest[id] or d end
end
function G.Find(key)
  -- v1 stored the instance number 209. Accept it, along with /flai zf and old links.
  return byKey[key] or byInstance[key]
end
function G.Name(d) return lang(d.es,d.en) end
function G.ForBoss(id) return byNpc[id] end
function G.ForQuest(id) return byQuest[id] end
function G.InstanceId()
  local ok,_,_,_,_,_,_,_,raw = S.SafeCall(GetInstanceInfo)
  local id = ok and S.SafeNum(raw)
  if byInstance[id] then return id end
end
function G.Current()
  local id=G.InstanceId()
  if not id then return end
  if not shared[id] then return byInstance[id] end
  -- The game reports only one instance for multiple wings. A known NPC
  -- identifies its wing. Otherwise use a deliberate choice or ask the player.
  if G.observedWing and G.observedWing.instance==id then return G.observedWing end
  local selected = ns.V5 and G.Find(ns.V5.Prefs().dungeon)
  if selected and selected.instance==id then return selected end
end
function G.Inside(d)
  local id=G.InstanceId()
  return id~=nil and (not d or id==d.instance)
end
local function offer(raw)
  local id=S.SafeNum(raw)
  if id and id>0 and id<=2147483647 and id==math.floor(id) then
    local fresh=not G.offers[id]
    G.offers[id]=true
    local resumed=ns.RouteBlock and ns.RouteBlock.Observed(id)
    local rule=fresh and ns.QuestSkills and ns.QuestSkills.Rule(id)
    if rule and (rule.offerOnly or rule.specialty) then
      local shell=ns.UI and ns.UI.Shell
      if shell and shell.InvalidateReadiness then shell:InvalidateReadiness() end
      if ns.Route and not resumed then ns.Route:MarkDirty() end
    end
  end
end
-- The quest windows that skip the gossip list. Offers are only ever added.
function G.ObserveQuest(event)
  -- A quest shared by another player is not an NPC's offer.
  if S.SafeBool(read(UnitIsPlayer,"questnpc")) then return end
  if event=="QUEST_DETAIL" then offer(read(GetQuestID)) return end
  for i=1,S.SafeNum(read(GetNumAvailableQuests),0) do
    local ok,_,_,_,_,id=S.SafeCall(GetAvailableQuestInfo,i)
    if ok then offer(id) end
  end
end
function G.ObserveOffers()
  if S.SafeBool(read(UnitIsPlayer,"questnpc")) then return end
  local api=_G.C_GossipInfo
  local quests=S.SafeTable(read(api and api.GetAvailableQuests))
  for _,q in ipairs(quests or {}) do
    if S.SafeTable(q) and S.SafeBool(q.isAvailable)~=false and S.SafeBool(q.isLocked)~=true then
      offer(q.questID)
    end
  end
end
local function record(comp,id)
  local q=comp and comp.GetQuest and comp:GetQuest(id)
  if q and not q.synthetic and not q.template and q.id==id then return q end
end
local function otherFaction(comp,id,side)
  local q=side and record(comp,id)
  return q and (q.faction=="Alliance" or q.faction=="Horde") and q.faction~=side
end
local function has(boss,id)
  for _,npc in ipairs(boss or {}) do if npc==id then return true end end
end
-- A short-lived read cache for a single render. The selector only needs IDs, never
-- the quest bodies, so opening the list cannot load every band of the compendium.
local function context(snap,opt)
  local api = C_QuestLog or {}
  local log, done, checked = {}, {}, {}
  for _,v in ipairs(snap.questLog or {}) do if v.questId then log[v.questId]=v end end
  for _,id in ipairs(snap.completedQuests or {}) do done[id]=true end
  local side=opt.side or G.Faction() or snap.faction
  local _,classId=ns.Collect.Class()
  local _,_,_,race=S.SafeCall(UnitRace,"player")
  race=S.RaceId(opt.raceId or snap.raceId or race)
  classId=opt.classId or snap.classId or classId
  local level=opt.level or S.SafeNum(read(UnitLevel,"player")) or snap.level
  local professions=snap.professions
  if not professions and ns.Collect.Professions then professions=ns.Collect:Professions() end
  local who={side=side,level=level}
  function who.finished(id)
    if G.complete[id] or done[id] then return true end
    if not checked[id] then
      checked[id]=true
      local flag=S.SafeBool(read(api.IsQuestFlaggedCompleted,id))
      if flag==nil then flag=S.SafeBool(read(_G.IsQuestFlaggedCompleted,id)) end
      done[id]=flag==true
    end
    return done[id]
  end
  function who.active(id)
    if log[id]==nil then log[id]=S.SafeBool(read(api.IsOnQuest,id)) and {questId=id} or false end
    return log[id] or nil
  end
  function who.ready(id)
    local current=who.active(id)
    if not current then return false end
    return S.SafeBool(read(api.IsComplete,id),current.isComplete==true)
  end
  function who.matches(id,q,entry)
    local gate=ns.Catalog.dungeonGates and ns.Catalog.dungeonGates[id]
    local faction=entry and entry.side or gate and (gate[1]==1 and "Alliance" or gate[1]==2 and "Horde")
      or q and q.faction
    if faction=="Neutral" then faction=nil end
    if faction and faction~=side then return false end
    if opt.factionOnly and entry and (not faction or faction~=side) then return false end
    local mask=gate and gate[2] or q and q.classMask
    if mask and mask>0 and not S.MatchesClassMask(mask,classId) then return false end
    local races=gate and gate[3] or q and q.raceMask
    -- Whole-faction masks are already covered by UnitFactionGroup. Subsets
    -- (e.g. undead not offered a quest) require the player's actual race.
    if races and races>0 and not (races==4294967373 and side=="Alliance")
      and not (races==8589934770 and side=="Horde") and not S.MatchesRaceMask(races,race) then return false end
    if ns.QuestSkills and not ns.QuestSkills.Check(id,professions)
      and not who.finished(id) and not who.active(id) then return false end
    return true
  end
  return who
end

function G.Browse(snap,opt)
  opt=opt or {}
  local who=context(snap or {},opt)
  local inside=G.InstanceId()
  local rows={}
  for i,d in ipairs(G.list) do
    local row={dungeon=d,order=i,total=0,accepted=0,completed=0,ready=0,
      near=who.level and who.level>=d.lo and who.level<=d.hi}
    for _,id in ipairs(d.quests) do
      if who.matches(id) then
        row.total=row.total+1
        if who.finished(id) then row.completed=row.completed+1
        elseif who.active(id) then
          row.accepted=row.accepted+1
          if who.ready(id) then row.ready=row.ready+1 end
        end
      end
    end
    if not opt.near or row.near then
      if not opt.logOnly or row.accepted>0 then rows[#rows+1]=row end
    end
  end
  table.sort(rows,function(a,b)
    if (a.dungeon.instance==inside)~=(b.dungeon.instance==inside) then return a.dungeon.instance==inside end
    if (a.accepted>0)~=(b.accepted>0) then return a.accepted>0 end
    if (not not a.near)~=(not not b.near) then return a.near end
    return a.order<b.order
  end)
  return rows
end

-- Resolve required predecessors in order. Never require every alternative
-- when the source says one is enough. An observed offer or a later step in
-- the log supersedes a gap in historical completion flags.
local function prerequisites(comp,who,entry,q)
  local chain,visited,alternatives,first={},{},{}
  local function add(id)
    if id~=entry.id and not visited[id] then
      visited[id]=true
      chain[#chain+1]=id
    end
  end
  if entry.chain then
    for _,id in ipairs(entry.chain) do
      add(id)
      if who.finished(id) then first=nil
      elseif not first or who.active(id) or G.offers[id] then first=id end
    end
  else
    local function walk(rec,depth)
      if not rec or depth>24 or visited[rec.id] then return end
      local skip=who.finished(rec.id) or who.active(rec.id) or G.offers[rec.id]
      visited[rec.id]=true
      local pending
      local function visit(id)
        if visited[id] or #chain>=64 then return end
        local prev=record(comp,id)
        if not prev or not who.matches(id,prev) then return end
        local nextId=walk(prev,depth+1)
        if not skip and not who.finished(id) and not pending then pending=nextId or id end
        if id~=entry.id then chain[#chain+1]=id end
      end
      for _,k in ipairs(rec.prereqAll or {}) do visit(k) end
      local picked,priority
      local options={}
      for _,k in ipairs(rec.prereqAny or {}) do
        local prev=record(comp,k)
        if prev and who.matches(k,prev) then
          options[#options+1]=k
          local rank=who.finished(k) and 1 or who.active(k) and 2 or G.offers[k] and 3 or 4
          if not priority or rank<priority then picked,priority=k,rank end
        end
      end
      if picked then
        visit(picked)
        for _,id in ipairs(options) do if id~=picked then alternatives[#alternatives+1]=id end end
      end
      return pending
    end
    first=walk(q,1)
  end
  local steps={}
  for _,id in ipairs(chain) do
    steps[#steps+1]={id=id,done=who.finished(id),current=who.active(id),ready=who.ready(id)}
  end
  return steps,alternatives,first
end

local function encounters(d,q)
  local found={}
  for _,obj in ipairs(q and q.objectives or {}) do
    if obj.type=="kill" and d.loot[obj.targetId] then found[#found+1]=obj.targetId end
  end
  return found
end
local function stepPoint(source,current,ready,uncertain,entranceMap)
  if not source then return end
  if ready then return (source.enderCoords or {})[1],source.enderNpcId end
  if current then
    for i,obj in ipairs(source.objectives or {}) do
      if obj.coords and obj.coords[1] and not ns.Journey.ObjectiveDone(source,obj,current.objectives) then
        -- Item sources can be unrelated world drops (e.g. silver bars).
        -- Only suggest a collection point in the dungeon's own outdoor zone.
        for _,pt in ipairs(obj.coords) do
          if (obj.type~="collect" or pt.mapId==entranceMap) and ns.Journey.Point(pt) then
            return pt,obj.type=="kill" and obj.targetId or nil,i
          end
        end
      end
    end
    return
  end
  if not uncertain then return (source.starterCoords or {})[1],source.starterNpcId end
end
local stages={[3042]=1,[2865]=1,[2768]=2,[2991]=2,[3527]=3,[2846]=3,[2770]=4,[96770]=5,[96775]=5}
function G.Build(comp,snap,opt)
  opt,snap=opt or {},snap or {}
  local d=G.Find(opt.dungeon) or G.ForBoss(opt.boss) or G.ForQuest(opt.id)
    or G.Current() or G.Find(ns.V5 and ns.V5.Prefs().dungeon) or G.Find(G.instance)
  local who=context(snap,opt)
  local api=_G.C_QuestLog or {}
  local out={dungeon=d,rows={},side=who.side,accepted=0,eligible=0,ready=0,checked=0,detours=0,
    total=0,completed=0,deferred=0,linked={}}
  if not d then return out end
  local cap=S.SafeNum(read(api.GetMaxNumQuestsCanAccept))
  local _,_,taken=S.SafeCall(api.GetNumQuestLogEntries)
  taken=S.SafeNum(taken)
  if cap and taken then out.slots=math.max(0,cap-taken) end
  local blocked=ns.RouteBlock and ns.RouteBlock.Get() or {}
  local waiting=ns.RouteBlock and ns.RouteBlock.Waiting() or {}
  local stops,detours={},{}
  local function append(e,order)
    local id=e.id
    if not who.matches(id,nil,e) then return end
    local q=record(comp,id)
    local bosses=e.boss or encounters(d,q)
    if opt.boss and not has(bosses,opt.boss) then return end
    local done=who.finished(id)
    local current=not done and who.active(id) or nil
    local ready=current and who.ready(id) or false
    local offered=not current and not done and G.offers[id]
    local chain,alts,prior=prerequisites(comp,who,e,q)
    local nextId=not (current or offered or done) and prior or id
    local source=nextId==id and q or record(comp,nextId)
    local step=not done and who.active(nextId) or nil
    local stepReady=step and who.ready(nextId)
    local point,npc,objective=stepPoint(source,step,stepReady,e.unverifiedStart and nextId==id,d.entrance.mapId)
    local starter=not (done or step or point) and source and (source.starters or {})[1]
    local item=starter and starter.kind=="item" and starter.id or nil
    local excluded=not done and (blocked[id] and id or blocked[nextId] and nextId)
    local deferred=not done and (excluded or opt.defer and (opt.defer[id] or opt.defer[nextId]))
    local status="check"
    if done then status="done"
    elseif ready then status="deliver"
    elseif current then status="active"
    elseif G.offers[nextId] then status="offer"
    elseif not step and who.level and source and source.minLevel and source.minLevel>who.level then status="level"
    elseif item then status="item"
    elseif nextId~=id then status="prior"
    elseif not q then status="unknown" end
    if done or status=="level" or deferred then point,npc=nil,nil end
    local near=current or point and point.mapId==(opt.map or d.entrance.mapId)
    out.total=out.total+1
    if done then out.completed=out.completed+1
    else
      out.eligible=out.eligible+1
      if current then out.accepted=out.accepted+1 end
      if ready then out.ready=out.ready+1 end
      if offered then out.checked=out.checked+1 end
      if deferred then out.deferred=out.deferred+1 end
      if not deferred then
        local related=out.linked[nextId] or {}
        related[#related+1]=id
        out.linked[nextId]=related
        if point and not near and not step and not detours[nextId] then
          detours[nextId]=true
          out.detours=out.detours+1
        end
      end
    end
    if opt.id and id~=opt.id or opt.near and not near and not done or opt.delivery and not ready
      or opt.pickup and (step or done or deferred or status=="level") or opt.hideDone and done then return end
    -- One stop per actionable prerequisite, even when several later stages
    -- of a chain share it. The Quests tab retains one row per real quest ID.
    if opt.pickup and stops[nextId] then return end
    stops[nextId]=true
    out.rows[#out.rows+1]={id=id,nextId=nextId,q=q,source=source,npc=npc,point=point,done=done,order=order,
      status=status,entry=e,active=current,ready=ready,near=near,objective=objective,startItemId=item,
      priorActive=nextId~=id and step,priorReady=nextId~=id and stepReady,
      lead=e.lead and not otherFaction(comp,e.lead,who.side) and e.lead or nil,
      chain=chain,alternatives=alts,bosses=bosses,excluded=excluded,waiting=excluded and waiting[excluded],
      deferred=deferred,goal=e.goal and lang(e.goal[1],e.goal[2])}
  end
  for i,id in ipairs(d.quests) do
    append(d.key=="zf" and zfDetails[id] or {id=id},i)
  end
  local function rank(r)
    if r.done then return 100 end
    if r.deferred then return 90 end
    if opt.goals then return d.key=="zf" and (stages[r.id] or 6) or r.order end
    if r.ready then return 0 end
    if r.active then return 1 end
    if r.status=="level" then return 6 end
    return r.near and 2 or 3
  end
  table.sort(out.rows,function(a,b)
    if rank(a)~=rank(b) then return rank(a)<rank(b) end
    local ma,mb=a.point and a.point.mapId or 99999,b.point and b.point.mapId or 99999
    if ma~=mb then return ma<mb end
    return a.id<b.id
  end)
  return out
end
-- In an instance use only a genuine client dungeon map. Never reuse overworld coordinates.
function G.Map(d)
  d=d or G.Current()
  if not d or not G.Inside(d) then return end
  local api=_G.C_Map or {}
  local id=S.SafeNum(read(api.GetBestMapForUnit,"player"))
  local info=id and S.SafeTable(read(api.GetMapInfo,id))
  local kind=Enum and Enum.UIMapType and Enum.UIMapType.Dungeon or 4
  if not info or S.SafeNum(info.mapType)~=kind or id==d.entrance.mapId then return end
  local point=read(api.GetPlayerMapPosition,id,"player")
  local x,y
  if point and point.GetXY then
    local ok,a,b=S.SafeCall(point.GetXY,point)
    if ok then x,y=S.SafeNum(a),S.SafeNum(b) end
  end
  if x and y and x>=0 and y>=0 and x<=1 and y<=1 and x+y>0 then return id,x,y end
  return id
end
