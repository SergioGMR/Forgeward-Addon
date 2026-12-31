-- Build paths from usable directed connections, never from a cross-map distance estimate.
local _,ns=...
local J,Travel,S,G=ns.Journey,ns.Travel,ns.Sanitize,ns.Engine.InstanceGuide
local T,read,num,tbl=G.lang,G.read,S.SafeNum,S.SafeTable
local function flag(v) return S.IsSecret(v) or v end
function J.Point(raw)
  if not tbl(raw) or flag(raw.synthetic) or flag(raw.template)
    or flag(raw.sample) or flag(raw.pointApprox) or flag(raw.unverified) then return end
  local m,x,y=num(raw.mapId),num(raw.x),num(raw.y)
  if m and m>0 and m%1==0 and x and y and x>=0 and y>=0 and x<=100 and y<=100 and x+y>0 then
    return {mapId=m,x=x,y=y}
  end
end
function J.Position()
  local map,x,y=ns.UI.Arrow.PlayerPosition()
  if not map or map<1 then return end
  return J.Point({mapId=map,x=x and x*100,y=y and y*100}) or {mapId=map}
end
function J.Enabled()
  return ns.V5 and not ns.V5.Prefs().classic
end
local function allows(v,side)
  return v and (not v.side or v.side==side)
end
local function database(side)
  local db=ns.V5.Prefs()
  if not tbl(db.journey) or db.journey.version~=J.version or db.journey.side~=side then
    db.journey={version=J.version,side=side}
  end
  local d=db.journey
  if not tbl(d.flights) then d.flights={} end
  if not tbl(d.crossings) then d.crossings={} end
  if not tbl(d.flightsKnown) then d.flightsKnown={} end
  return d
end
J.Database=database

-- Saved separately from discovery. Current with zero reachable nodes is authoritative.
-- A blank or ambiguous response (no Current) never enters here.
function J.RecordFlights(id,offered)
  local side,here=G.Faction(),J.Position()
  local from=J.masters[id]
  if not side or not allows(from,side) or not here or here.mapId~=from.point.mapId then return end
  local flights=database(side).flights
  local row={}
  for to,cost in pairs(offered) do
    if to~=id and allows(J.masters[to],side) then row[to]=num(cost) or true end
  end
  flights[id]=row
  -- The nodes already discovered at this reading: only those can be "not offered" from here.
  local at={[id]=true}
  for _,node in ipairs(tbl(tbl(_G.ForeverLevelAICharDB,{}).knownFlightNodeIds,{})) do
    if num(node) then at[num(node)]=true end
  end
  for to in pairs(offered) do at[to]=true end
  database(side).flightsKnown[id]=at
  if J.active then J.active.dirty=true end
  if J.Refresh then J.Refresh() end
end

function J.State()
  local side=G.Faction()
  local db=side and database(side)
  local char=tbl(_G.ForeverLevelAICharDB,{})
  local count=num(read(C_Item and C_Item.GetItemCount or GetItemCount,5396,false))
  return {faction=side,flights=db and db.flights or {},flightsKnown=db and db.flightsKnown or {},
    crossings=db and db.crossings or {},
    knownFlightNodes=tbl(char.knownFlightNodeIds,{}),key=count and count>0,
    money=num(read(GetMoney)),mounted=S.SafeBool(read(IsMounted))}
end

local function flightEdges(state,opt,add)
  if opt.noFlights or not state.faction then return end
  local known,seen={},{}
  for _,id in ipairs(state.knownFlightNodes or {}) do
    local n=num(id)
    if n and allows(J.masters[n],state.faction) then known[n]=true end
  end
  local rows=state.flights or {}
  -- May the reference network fill a connection? Yes when the reading of its origin did not see that node:
  -- no reading, a node discovered later, or a reading saved without that record.
  local function unread(a,b)
    local row=tbl(rows[a])
    if not row then return true end
    local at=tbl(tbl(state.flightsKnown,{})[a])
    return row[b]==nil and not (at and at[b])
  end
  local function ticket(a,b,cost,route)
    local src,dst=J.masters[a],J.masters[b]
    if not allows(src,state.faction) or not allows(dst,state.faction) or not known[a] or not known[b] then return end
    if opt.skipFlight==b or (cost and state.money and cost>state.money) then return end
    local key=a.."-"..b
    if seen[key] then return end
    seen[key]=true
    add({mode="flight",point=src.point,from=src.point.mapId,to=dst.point.mapId,fromNode=a,toNode=b,
      cost=cost,observed=not route,hops=route and route.hops,seconds=route and not route.estimated and route.seconds,
      title=T("Maestro de vuelo de ","Flight master at ")..src.name,
      board=T("Elige ","Choose ")..dst.name,reason=route and T("Red conocida · Confirma en el maestro","Known network · Check at departure")
        or T("Conexión observada desde ","Connection seen from ")..src.name})
  end
  for a,row in pairs(rows) do
    if tbl(row) then
      for b,cost in pairs(row) do
        if cost==true or num(cost) then ticket(a,b,num(cost)) end
      end
    end
  end
  -- A through ticket can include intermediate nodes. Never present those as transfers.
  for a,list in pairs(J.direct) do
    if known[a] then
      for _,b in ipairs(list) do
        if unread(a,b) then ticket(a,b,nil,{}) end
      end
    end
  end
  local data=state.flightData or _G.ForeverLevelAI_CompendiumData
  if not data or not next(known) then return end
  local ctx=Travel:GetFlightContext({knownFlightNodes=state.knownFlightNodes,faction=state.faction,flightData=data})
  for _,r in ipairs(ctx.tickets) do
    local ok=unread(r.from,r.to) and not r.unverified and not ctx.nodes[r.from].unverified and not ctx.nodes[r.to].unverified
    for _,h in ipairs(r.hops or {}) do if not known[num(h)] then ok=false end end
    if ok then ticket(r.from,r.to,nil,r) end
  end
end

-- Relative ranking, not an ETA. Unknown prices and waits are not quoted to the player.
local penalty={walk=110,tunnel=120,gate=85,tram=86,boat=162,zeppelin=150,portal=30,flight=38}
local function score(e,state,here)
  local walk=e.mode=="walk" or e.mode=="tunnel" or e.mode=="gate"
  local weight=penalty[e.mode]
  if walk and state.mounted then weight=weight*.76 end
  if e.danger then weight=weight+35 end
  if e.cost then weight=weight+math.min(10,e.cost/500) end
  if e.seconds then weight=weight+math.min(30,e.seconds/10) end
  if here and e.point and here.x then
    local d=ns.Geo.DistanceYards(here,e.point)
    if d then weight=weight+math.min(35,d/(state.mounted and 50 or 32)) end
  end
  return weight
end
local function path(here,goal,state,opt)
  local adj={}
  local function add(e)
    local list=adj[e.from] or {}
    adj[e.from]=list
    list[#list+1]=e
  end
  for _,e in ipairs(J.connections) do
    if allows(e,state.faction) and (not e.key or state.key and not opt.detour)
      and (not e.optional or opt.portals) then add(e) end
  end
  flightEdges(state,opt,add)
  local origin=here.mapId
  local prev,dist,queue={},{[origin]=0},{[origin]=true}
  while next(queue) do
    local m
    for id in pairs(queue) do
      if not m or dist[id]<dist[m] or dist[id]==dist[m] and id<m then m=id end
    end
    if m==goal.mapId then break end
    queue[m]=nil
    for _,edge in ipairs(adj[m] or {}) do
      local cost=dist[m]+score(edge,state,m==origin and here)
      local to=edge.to
      if not dist[to] or cost<dist[to] then
        prev[to],dist[to],queue[to]=edge,cost,true
      end
    end
  end
  local m,edges=goal.mapId,{}
  if not dist[m] then return end
  while m~=origin do
    local e=prev[m]
    table.insert(edges,1,e)
    m=e.from
  end
  return edges,dist[goal.mapId]
end

local function copy(t)
  local out={}
  for k,v in pairs(t) do out[k]=v end
  return out
end
J.Copy=copy
function J.Plan(here,goal,state,opt)
  opt=opt or {}
  state=state or J.State()
  local out={steps={},goal=goal}
  if goal and goal.side and goal.side~=state.faction then
    out.problem=T("Misión de otra facción o facción sin confirmar","Different or unknown quest faction")
    out.wrongSide=true
    return out
  end
  if not J.Point(goal) or not here or not here.mapId then
    out.problem=T("Esperando una ubicación válida","Waiting for a valid location")
    return out
  end
  local edges,cost=path(here,goal,state,opt)
  if not edges then
    out.problem=T("Sin enlace comprobado desde esta zona","No verified connection from this zone")
    return out
  end
  out.cost=cost
  local function append(s) out.steps[#out.steps+1]=s end
  for i,edge in ipairs(edges) do
    local e=copy(edge)
    local via=e.via
    if via and (i>1 or not here.x or ((not via.minX or here.x>=via.minX)
      and (via.point[via.axis]-here[via.axis])*via.sign>1)) then
      append({mode="via",point=via.point,title=via.title,from=e.from,to=e.from,via=via})
    end
    if e.mode=="flight" then
      out.flight=out.flight or e.toNode
      append({mode="master",point=e.point,title=e.title,from=e.from,to=e.from,toNode=e.toNode,note=e.board})
      e.title=e.board
    elseif not e.point then
      local observed=J.Point((state.crossings or {})[e.from.."-"..e.to])
      if observed and observed.mapId==e.from then e.point,e.area=observed,nil else out.text=true end
    end
    if e.from==1432 and goal.mapId==1427 then out.gate=true end
    append(e)
  end
  local approach
  if goal.mapId==1427 and goal.y<34 and goal.x<42 and here.mapId==1427 and here.x and here.x>50 then
    approach=T("Sigue la carretera del norte al Puesto del Torio","Follow the northern road to Thorium Point")
  end
  append({mode="goal",point=J.Point(goal),title=goal.label or ns.Names.MapName(goal.mapId),note=approach,from=goal.mapId,to=goal.mapId})
  return out
end
function Travel:Itinerary(here,goal,state,opts)
  return J.Plan(here,goal,state,opts)
end
