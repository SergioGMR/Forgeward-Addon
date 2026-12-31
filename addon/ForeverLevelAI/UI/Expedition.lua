local _,ns=...
local V,G,S=ns.V5,ns.Engine.InstanceGuide,ns.Sanitize
local T,row,go,read=V.T,V.Row,V.Go,G.read
local function title(id,parts)
  local name,known=ns.Names.QuestTitle(id)
  if not known then return T("Misión #","Quest #")..id end
  if parts and parts[id] then return string.format(ns.L.STEP_TITLE_PART,name,parts[id]) end
  return name
end
-- Outdoor prerequisites may share a name with the dungeon quest. Number
-- both in this view without replacing the active route's chain context.
local function stageParts(rows)
  local stages,seen={},{}
  local function add(step)
    if not seen[step.id] then
      stages[#stages+1]=step
      seen[step.id]=true
    end
  end
  for _,r in ipairs(rows) do
    add(r)
    for _,step in ipairs(r.chain) do add(step) end
  end
  return ns.Route.ListChainParts(stages)
end
local function npc(id) return id and (ns.Names.LocalNpc(id,true) or ns.Names.Label("npc",id)) or "—" end
local function zone(id)
  local info=S.SafeTable(read(C_Map and C_Map.GetMapInfo,id))
  return info and S.SafeStr(info.name) or "#"..id
end
local function place(pt)
  if not pt or not pt.x or not pt.y then return T("Ubicación pendiente","Location pending") end
  return string.format("%s · %.1f / %.1f",zone(pt.mapId),pt.x,pt.y)
end
local function access(d)
  return d.access and T(d.access[1],d.access[2]) or T("Entrada exterior","Outdoor entrance")
end
local function guide(d,pt,label,key,turnin,goal)
  if not pt then return end
  local link={guideKey=key,turnin=turnin,questGoal=goal}
  ns.UI.Arrow:GuideRow(ns.Shell,link,pt,label,G.Name(d))
  return link.action,link.click
end
local function entryPoint(d)
  if G.Inside(d) then return end
  return guide(d,d.entrance,G.Name(d).." · "..access(d),"dungeon:"..d.instance)
end
local function target(d,r,parts)
  if r.done or r.deferred or not r.point then return end
  local key=(d.key=="zf" and "zf:" or "dungeonQuest:")..r.nextId
  local turnin=r.ready or r.priorReady
  local phase=turnin and "end" or r.objective and "objective" or "start"
  local label=title(r.nextId,parts)
  local goal=ns.Journey.QuestGoal(r.source,label,phase,r.objective,r.point)
  return guide(d,r.point,label,key,turnin,goal)
end
local states={check=T("Comprobar","Check"),offer=T("Recoger","Pick up"),level=T("Falta nivel","Low level"),
  prior=T("Falta previa","Prerequisite"),active=T("En diario","In log"),deliver=T("Entregar","Turn in"),
  done=T("Entregada","Turned in"),unknown=T("Sin datos","Unknown"),defer=T("Pospuesta","Deferred"),item=T("Objeto","Item"),
  excluded=T("Excluida","Excluded"),waiting=T("En espera","Waiting")}
local colors={done={.49,.88,.53},deliver={1,.8,.29},active={.44,.83,.97},level={.98,.63,.45}}
colors.defer={.65,.69,.74}
colors.waiting,colors.excluded=colors.defer,colors.defer
local function status(r)
  if not r.deferred then return r.status end
  return r.waiting and "waiting" or r.excluded and "excluded" or "defer"
end
local function mark(line,id,code)
  line.questId,line.status,line.tint=id,code,colors[code]
  return line
end
local function progress(r,chain)
  if r.done then return T("Entregada · Ya no cuenta como pendiente","Turned in · No longer pending") end
  if r.startItemId then
    local name=ns.Names.ItemName(r.startItemId) or "#"..r.startItemId
    local held=ns.Production.Stock(r.startItemId)
    if held and held>0 then return string.format(ns.L.HUD_START_ITEM,name) end
    return T("La inicia un objeto · ","Starts from an item · ")..name
  end
  local parts={}
  for _,o in ipairs(r.active and r.active.objectives or {}) do
    if o.text and o.text~="" then parts[#parts+1]=o.text
    elseif o.required and o.required>0 then parts[#parts+1]=(o.fulfilled or 0).."/"..o.required end
  end
  if #parts>0 then return table.concat(parts," · ") end
  if r.goal then return r.goal end
  for _,o in ipairs(r.q and r.q.objectives or {}) do
    local name=(o.type=="kill" or o.type=="talk") and npc(o.targetId) or o.type=="collect" and o.targetId and ns.Names.ItemName(o.targetId)
    if name then parts[#parts+1]=(o.count and o.count>1 and o.count.." × " or "")..name end
  end
  if #parts>0 then return table.concat(parts," · ") end
  if r.nextId~=r.id then return T("Primero · ","First · ")..title(r.nextId,chain) end
  return r.active and T("Consulta los objetivos en el diario","Check your quest log") or T("Revisa la oferta con el PNJ","Check the offer with the NPC")
end
local function summary(data)
  return string.format(T("Diario %d · Listas %d · Entregadas %d/%d · Huecos %s","Log %d · Ready %d · Turned in %d/%d · Slots %s"),
    data.accepted,data.ready,data.completed,data.total,data.slots or "?")
end
local function openQuest(id) return function() go("dungeons","questPrep",id) end end
local function bossAction(id) return function() go("dungeons","boss",id) end end
local function card(id) return function() go("chains","quest",id) end end
local function showLoot(id) return function() go("dungeons","bossLoot",id) end end
local function forDungeon(d,kind) return function() go("dungeons",kind,nil,d.key) end end
local function contains(d,id)
  for _,q in ipairs(d and d.quests or {}) do if id==q then return true end end
end
-- Include the actual wing in the history. Links to a shared quest keep the
-- current wing, while a link to a named loot source can select its own wing.
function V.DungeonRequest(p)
  local k=p.cardKind
  if not k or k=="select" or not (V.views["dungeons/"..k] or k=="bossLoot" or k=="zulFarrak") then return p end
  local db=V.Prefs()
  local d=G.Find(p.line) or G.Find(db.dungeon) or G.Current()
  if k=="zulFarrak" then d=G.Find("zf")
  elseif k=="boss" or k=="bossLoot" then d=G.ForBoss(p.cardId) or d
  elseif k=="questPrep" and not contains(d,p.cardId) then d=G.ForQuest(p.cardId) or d end
  if not d then return {cardKind="select",line=k} end
  db.dungeon=d.key
  p.line=d.key
  return p
end
local function selector(vm,p,snap)
  local cur=ns.Nav:Current() or {}
  local function mode(name)
    return function() cur.mode,cur.page=name,1 V.Refresh() end
  end
  local rows=G.Browse(snap,{near=cur.mode=="near",logOnly=cur.mode=="log"})
  local all,near,log=T("Todas","All"),T("Mi nivel","My level"),T("En diario","In log")
  local filter=cur.mode=="near" and near or cur.mode=="log" and log or all
  vm.banner=true
  vm.caption=T("Mazmorras y alas","Dungeons and wings").." · "..#G.list
  vm.heading=T("Preparar mazmorra","Prepare dungeon")
  vm.summary=filter.." · "..#rows.." / "..#G.list.."   ·   "..(G.Inside() and T("Primero la estancia actual","Current instance first")
    or T("Primero tu diario y tu nivel","Your quest log and level first"))
  vm.hint="|cff70d4f7"..T("En diario","In log").."|r     |cffffcc4a"..T("Listas para entregar","Ready to turn in")..
    "|r     |cff7de087"..T("Entregadas","Turned in").."|r"
  vm.actions={{all,mode(nil)},{near,mode("near")},{log,mode("log")}}
  for _,v in ipairs(rows) do
    local d=v.dungeon
    local name=d.lo.."–"..d.hi.."   "..G.Name(d)
    local note=v.total>0 and string.format(T("Diario %d · Listas %d · Entregadas %d/%d","Log %d · Ready %d · Turned in %d/%d"),
      v.accepted,v.ready,v.completed,v.total) or T("Sin misiones para este personaje · Ver botín","No quests for this character · View loot")
    local tab=({pickup=true,missions=true,goals=true,turnin=true,map=true,loot=true,faction=true})[p.line] and p.line or "prep"
    local item=row(vm,name,note,T("Elegir","Select"),forDungeon(d,tab),
      tab=="loot" and T("Preparar","Prepare") or T("Botín","Loot"),forDungeon(d,tab=="loot" and "prep" or "loot"))
    item.dungeon=d
    item.tint=v.ready>0 and colors.deliver or v.accepted>0 and colors.active or v.total>0 and v.completed==v.total and colors.done or nil
  end
  if #rows==0 then row(vm,T("Ninguna mazmorra con este filtro","No dungeons match"),T("Elige Todas para ver el catálogo.","Select All to browse the catalog.")) end
end
local function encounter(vm,p,data)
  local id,d=p.cardId,data.dungeon
  vm.heading=npc(id)
  vm.summary=T("Misiones vinculadas · ","Linked quests · ")..#data.rows
  vm.hint=G.killed[id] and T("Derrota observada en esta visita","Defeat observed this visit") or T("Estado del encuentro sin confirmar","Encounter state unconfirmed")
  for _,r in ipairs(data.rows) do
    local code=status(r)
    mark(row(vm,title(r.id,data.parts),progress(r,data.parts),states[code],openQuest(r.id)),r.id,code)
  end
  local loot=showLoot(id)
  row(vm,T("Botín y comparación","Loot and comparison"),#(d.loot[id] or {})..T(" objetos del catálogo"," catalog items"),T("Comparar","Compare"),loot)
  vm.actions={{T("Ver botín","Show loot"),loot},{T("Mapa","Map"),forDungeon(d,"map")}}
end
local function detail(vm,r,d)
  if not r then vm.summary=T("Misión fuera de este plan","Quest outside this plan") return end
  local parts=vm.prep.parts
  vm.heading=title(r.id,parts)
  vm.summary=states[status(r)].." · "..progress(r,parts)
  vm.hint=r.done and G.Name(d)
    or r.entry.unverifiedStart and not r.active and T("Inicio por verificar. Comprueba la oferta en el juego.","Start unverified. Check the in-game offer.")
    or r.source and T("Nivel mínimo · ","Minimum level · ")..(r.source.minLevel or "?") or T("Datos incompletos","Partial data")
  local name=title(r.nextId,parts)
  local a,f=target(d,r,parts)
  local note=r.done and states.done or r.deferred and states[status(r)] or r.point and place(r.point) or progress(r,parts)
  local heading=r.npc and npc(r.npc).." · "..name or name
  mark(row(vm,heading,note,T("Ficha","Details"),card(r.nextId),a,f),r.nextId,status(r)).item=r.startItemId
  local function prior(id,code,info)
    mark(row(vm,title(id,parts),info,T("Ficha","Details"),card(id)),id,code)
  end
  for _,v in ipairs(r.chain) do
    local code=v.done and "done" or v.ready and "deliver" or v.current and "active" or "prior"
    if v.id~=r.nextId then prior(v.id,code,code~="prior" and states[code] or T("Cadena","Chain")) end
  end
  for _,id in ipairs(r.alternatives) do
    prior(id,"alternative",T("Alternativa · Basta una de las previas","Alternative · Only one of these quests is required"))
  end
  if r.lead then prior(r.lead,"lead",T("Enlace por confirmar. Comprueba primero la oferta.","Optional lead. Check the offer first.")) end
  for _,id in ipairs(vm.prep.linked[r.nextId] or {}) do
    if id~=r.id and id~=r.nextId then
      row(vm,title(id,parts),T("También depende de este paso","Also depends on this step"),T("Misión","Quest"),openQuest(id))
    end
  end
  for _,id in ipairs(r.bosses) do row(vm,npc(id),progress(r,parts),T("Encuentro","Encounter"),bossAction(id)) end
  local pt=r.q and (r.q.enderCoords or {})[1]
  if pt and not r.ready and not r.done and not r.deferred then
    row(vm,T("Entrega · ","Turn in · ")..npc(r.q.enderNpcId),place(pt))
  end
  vm.actions={{T("Ficha de misión","Quest details"),card(r.id)}}
  if r.done then return end
  if r.excluded then
    vm.actions[2]={T("Recuperar en ruta","Restore to route"),function()
      ns.RouteBlock.Remove(r.excluded)
      ns.Route:MarkDirty()
      V.Refresh()
    end}
  else
    vm.actions[2]={r.deferred and T("Reanudar","Resume") or T("Posponer","Defer"),function()
      local defer=V.Prefs().defer
      if r.deferred then defer[r.id],defer[r.nextId]=nil,nil else defer[r.id]=true end
      V.Refresh()
    end}
    if not r.deferred and not r.active and not r.priorActive and not r.startItemId and ns.RouteBlock.CanWait(r.nextId) then
      vm.actions[3]={T("No me la dan","Not offered"),function()
        ns.RouteBlock.BlockStep({id=r.nextId,title=name},true)
        V.Refresh()
      end}
    end
  end
end
local function mapView(vm,d,db)
  local id,x,y=G.Map(d)
  vm.summary=id and (x and string.format("%s · %.1f / %.1f",T("Posición","Position"),100*x,100*y) or T("Sin posición","No position"))
    or T("Sin plano interior confirmado. Se mantiene el mapa normal.","No verified interior map. Default map retained.")
  vm.hint=T("El mapa del juego conserva tu atajo y los controles originales.","The game map keeps your binding and controls.")
  local a,f=entryPoint(d)
  row(vm,access(d),place(d.entrance),a,f)
  for _,boss in ipairs(d.bosses) do
    local pt=db.pins[boss]
    row(vm,npc(boss),pt and place(pt) or T("Punto sin verificar","Unverified location"),T("Encuentro","Encounter"),bossAction(boss))
  end
  vm.actions={{T("Mapa del juego","Game map"),function()
    if InCombatLockdown and InCombatLockdown() then return end
    if ToggleWorldMap then V.Dock("map") ToggleWorldMap() end
  end}}
end
local function lootView(vm,d)
  vm.heading=T("Botín · ","Loot · ")..G.Name(d)
  vm.summary=#d.bosses..T(" fuentes con equipo registrado"," sources with recorded gear")
  vm.hint=T("Compara el equipo con tu personaje y tu rama.","Compare gear for your character and spec.")
  for _,id in ipairs(d.bosses) do
    row(vm,npc(id),#d.loot[id]..T(" objetos del catálogo"," catalog items"),
      T("Comparar","Compare"),showLoot(id),T("Encuentro","Encounter"),bossAction(id))
  end
  vm.actions={{T("Preparar","Prepare"),forDungeon(d,"prep")},{T("Mapa","Map"),forDungeon(d,"map")}}
end
local function mallet(vm)
  local hammer=ns.Production.Stock(9240)
  local flag=G.hammer or hammer and hammer>0
  row(vm,T("Maza de Zul’Farrak","Mallet of Zul’Farrak"),flag and T("Disponible para el gong","Available for the gong") or T("Solo para Gahz’rilla. Pregunta al grupo.","Only for Gahz’rilla. Ask your group."),
    G.hammer and T("Deshacer","Undo") or T("Confirmar","Confirm"),function() G.hammer=not G.hammer V.Refresh() end,
    T("Encuentro","Encounter"),bossAction(7273)).item=9240
end
local function questRows(vm,d,data,kind)
  local parts,stop=data.parts,0
  for _,r in ipairs(data.rows) do
    local a,fn=target(d,r,parts)
    local hint=r.active and not r.ready and progress(r,parts) or r.point and (r.npc and npc(r.npc).." · " or "")..place(r.point) or progress(r,parts)
    local name=title(r.id,parts)
    if kind=="goals" then
      hint=progress(r,parts)
      if r.bosses[1] then a,fn=T("Encuentro","Encounter"),bossAction(r.bosses[1]) end
    elseif kind=="pickup" or kind=="turnin" then
      if r.point then stop=stop+1 end
      name=(r.point and stop.."  ·  " or "")..title(r.nextId,parts)
      if r.point then hint=place(r.point)..(r.npc and "  ·  "..npc(r.npc) or "") end
      local related=data.linked[r.nextId]
      if related and #related>1 then name=name.."  ·  "..#related..T(" misiones"," quests") end
    elseif r.nextId~=r.id then
      hint=(r.priorReady and T("Entrega antes · ","Turn in first · ") or r.priorActive and T("Termina antes · ","Finish first · ")
        or T("Primero · ","First · "))..title(r.nextId,parts)
    end
    if r.done then hint="#"..r.id..(r.q and r.q.enderNpcId and "  ·  "..npc(r.q.enderNpcId) or "")
    elseif r.waiting then hint=T("Volverá cuando veas la oferta del PNJ.","Returns when you see the NPC’s offer.")
    elseif r.excluded then hint=T("Puedes recuperarla en Ruta > Evitar.","Restore it under Route > Avoid.")
    elseif r.status=="level" then hint=T("Nivel mínimo · ","Minimum level · ")..r.source.minLevel end
    local code=status(r)
    mark(row(vm,name,hint,states[code],openQuest(r.id),a,fn),r.id,code).item=r.startItemId
  end
  if #data.rows==0 then
    local text=kind=="turnin" and T("Ninguna lista para entregar","None ready to turn in")
      or data.total>0 and data.total==data.completed and T("Todas las misiones entregadas","All quests turned in")
      or T("Sin misiones para este filtro","No quests for this filter")
    row(vm,text,vm.hint,T("Ver botín","Show loot"),forDungeon(d,"loot"))
  end
end
local function render(vm,p,comp)
  local kind=p.cardKind
  local db=V.Prefs()
  local snap=ns.Route and ns.Route.lastSnapshot or {}
  local d=G.Find(p.line)
  vm.title=T("Mazmorras","Dungeons")
  if kind=="select" or not d then selector(vm,p,snap) return end
  vm.caption=G.Name(d).."  ·  "..d.lo.."–"..d.hi.."  ·  "..zone(d.entrance.mapId)
  vm.heading=G.Name(d)
  if kind=="map" then mapView(vm,d,db) return end
  if kind=="loot" then lootView(vm,d) return end
  local filterDone=kind=="missions" or kind=="prep" or kind=="goals" or kind=="faction"
  local opt={dungeon=d.key,defer=db.defer,near=kind=="pickup" and db.near,factionOnly=kind=="faction",
    delivery=kind=="turnin",pickup=kind=="pickup",goals=kind=="goals",boss=kind=="boss" and p.cardId,
    id=kind=="questPrep" and p.cardId,hideDone=filterDone and db.hideDone}
  local data=G.Build(comp,snap,opt)
  data.parts=stageParts(data.rows)
  vm.prep=data
  vm.summary=summary(data)
  vm.banner=kind=="prep" or kind=="faction"
  if kind=="questPrep" then detail(vm,data.rows[1],d) return end
  if kind=="boss" then encounter(vm,p,data) return end
  local side=data.side=="Alliance" and T("Alianza","Alliance") or data.side=="Horde" and T("Horda","Horde") or "?"
  vm.heading=vm.heading.."   ·   "..side
  vm.hint=kind=="faction" and T("Misiones exclusivas de tu facción","Quests specific to your faction")
    or d.key=="zf" and T("El gong requiere la maza del grupo.","The group needs a mallet for the gong.")
    or access(d).." · "..place(d.entrance)
  if kind=="prep" and d.key=="zf" then mallet(vm) end
  if kind=="pickup" then
    vm.heading=T("Recogida por zona","Pickups by zone")
    vm.hint=zone(d.entrance.mapId)..T(" primero · Desvíos fuera del plan cercano · "," first · Detours outside the nearby plan · ")..data.detours
  elseif kind=="missions" then
    vm.heading=T("Misiones y requisitos","Quests and requirements")
    vm.hint=T("«Recoger» indica que has visto la oferta. Comprueba las demás con el PNJ.","Pick up means the offer was observed. Check other offers with the NPC.")
  elseif kind=="goals" then
    vm.heading=T("Objetivos del recorrido","Dungeon objectives")
    vm.hint=T("Abre cada misión para consultar su cadena y su progreso.","Open a quest to see its chain and progress.")
  elseif kind=="turnin" then
    vm.heading=T("Entregas por zona","Turn-ins by zone")
    vm.hint=T("Pendientes de terminar · ","Unfinished · ")..(data.accepted-data.ready)
  end
  questRows(vm,d,data,kind)
  local _,click=entryPoint(d)
  local entrance=click and {d.access and T("Guiar al acceso","Guide to approach") or T("Guiar a la entrada","Guide to entrance"),click}
    or {T("Mapa interior","Interior map"),forDungeon(d,"map")}
  vm.actions={entrance,
    {T("Retomar ruta","Resume route"),function() ns.UI.Arrow:EndGuide() go("dashboard") end}}
  if kind=="pickup" then
    vm.actions[3]={db.near and T("Todas las zonas","All zones") or T("Solo esta zona","Local zone only"),function() db.near=not db.near V.Refresh() end}
  elseif filterDone then
    vm.actions[3]={db.hideDone and T("Ver entregadas","Show turned in") or T("Ocultar entregadas","Hide turned in"),function() db.hideDone=not db.hideDone V.Refresh() end}
  end
end
for _,kind in ipairs({"select","prep","pickup","missions","goals","turnin","faction","questPrep","boss","map","loot"}) do
  V.views["dungeons/"..kind]=render
end
-- Extend the player's actual map action. No permanent key override or simulated keypress.
local pins,overlay={},nil
function V.HideMap()
  if overlay then overlay:Hide() end
  for _,b in pairs(pins) do b:Hide() end
end
local function updateMap(map)
  V.HideMap()
  if not V.live or V.Prefs().noMap or not V.Enabled("dungeons") or not map:IsShown() then return end
  if InCombatLockdown and InCombatLockdown() then return end
  local d=G.Current()
  if not d then return end
  local id,x,y=G.Map(d)
  if not id or S.SafeNum(read(map.GetMapID,map))~=id then return end
  local canvas=read(map.GetCanvas,map)
  if not canvas or not canvas.GetWidth then return end
  if not overlay then
    overlay=V.Button(map,32,28,335,29,"")
    overlay:SetFrameLevel(map:GetFrameLevel()+40)
  end
  overlay:SetScript("OnClick",forDungeon(d,"map"))
  overlay:SetText(G.Name(d).."  ·  "..(x and string.format("%.1f / %.1f",100*x,100*y) or T("Sin posición","No position")))
  overlay:Show()
  for i,boss in ipairs(d.bosses) do
    local pt=V.Prefs().pins[boss]
    if pt and pt.mapId==id then
      local b=pins[boss] or V.Button(canvas,0,0,26,26,tostring(i),bossAction(boss))
      pins[boss]=b
      b:SetFrameLevel(ns.UI.MapPins.BadgeLevel(canvas))
      V.At(b,canvas,pt.x*canvas:GetWidth()/100-13,pt.y*canvas:GetHeight()/100-13)
      b:Show()
    end
  end
end
V.UpdateWorldMap=updateMap
local function hook()
  local map=_G.WorldMapFrame
  if not map or not map.HookScript or G.attached then return end
  G.attached=true
  map:HookScript("OnShow",function(m)
    if C_Timer and C_Timer.After then C_Timer.After(0,function() updateMap(m) end) else updateMap(m) end
  end)
  map:HookScript("OnHide",function()
    V.HideMap()
    if V.dock and V.dock.mode=="map" and V.CloseDock then V.CloseDock() end
  end)
end
local function observeTarget()
  if not G.Inside() then return end
  local guid=S.SafeStr(read(UnitGUID,"target"))
  local npcId=guid and tonumber(guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)"))
  local d=G.ForBoss(npcId)
  if not d or not G.Inside(d) then return end
  G.observedWing=d
  if S.SafeBool(read(UnitIsDead,"target")) then G.killed[npcId]=true end
  local id=G.Map(d)
  if not id then return end
  local point=read(C_Map.GetPlayerMapPosition,id,"target")
  if not point or not point.GetXY then return end
  local ok,a,b=S.SafeCall(point.GetXY,point)
  a,b=S.SafeNum(a),S.SafeNum(b)
  if ok and a and b and a>0 and b>0 and a<=1 and b<=1 then
    V.Prefs().pins[npcId]={mapId=id,x=100*a,y=100*b,observed=time()}
  end
end
-- One local reminder per visit. Never change the current waypoint without a click.
local notice,seen,watching=nil,{},nil
function V.StopReminders()
  watching=nil
  if notice then notice:Hide() end
end
local function remind(d,id,message)
  if not notice then
    notice=V.At(CreateFrame("Frame",nil,UIParent,"BackdropTemplate"),UIParent,0,0,398,80)
    notice:ClearAllPoints()
    notice:SetPoint("TOP",UIParent,"TOP",0,-72)
    ns.UI.Skin.Panel(notice,"window")
    notice.text=V.Text(notice,12,6,376,27,13,"","value","semibold")
    notice.open=V.Button(notice,12,38,195,30,T("Revisar plan","Review plan"))
    V.Button(notice,221,38,165,30,T("Descartar","Dismiss"),function() notice:Hide() end)
  end
  notice.text:SetText(message)
  notice.open:SetScript("OnClick",function()
    notice:Hide()
    go("dungeons",id and "questPrep" or "prep",id,d.key)
  end)
  notice:Show()
end
local function nearby(map)
  local d=G.Find(V.Prefs().dungeon)
  if not d or not map or map~=d.entrance.mapId and not (d.key=="zf" and map==1425) then return end
  local key=d.key..":"..map
  if not seen[key] then return d,key end
end
function V.CheckApproach()
  if not V.live or not V.Enabled("dungeons") or not C_Map then V.StopReminders() return end
  local map=S.SafeNum(read(C_Map.GetBestMapForUnit,"player"))
  local d,key=nearby(map)
  if not d or G.Inside() then return end
  if InCombatLockdown and InCombatLockdown() then return end
  local point=read(C_Map.GetPlayerMapPosition,map,"player")
  if not point or not point.GetXY then return end
  local ok,x,y=S.SafeCall(point.GetXY,point)
  x,y=S.SafeNum(x),S.SafeNum(y)
  if not ok or not x or not y then return end
  local gate=map==d.entrance.mapId
  local pt=gate and d.entrance or {x=9.8,y=44.5}
  if (100*x-pt.x)^2+(100*y-pt.y)^2>3^2 then return end
  if not gate and G.Faction()~="Alliance" then return end
  local comp=_G.ForeverLevelAI_Compendium or read(ns.LoadCompendium)
  if not comp then return end
  local data=G.Build(comp,ns.Route and ns.Route.lastSnapshot or {},{dungeon=d.key,defer=V.Prefs().defer,pickup=true})
  if not data.side then return end
  local count,prior=0
  for _,r in ipairs(data.rows) do
    if not r.deferred and r.status~="level" then
      count=count+1
      if r.nextId==2988 and not r.priorActive then prior=true end
    end
  end
  if gate then
    local mallet=d.key=="zf" and not G.hammer and (ns.Production.Stock(9240) or 0)==0
    if count>0 or mallet then
      remind(d,nil,G.Name(d)..T(" · Por revisar "," · Check ")..count..
        (mallet and T(" · ¿Maza para el gong?"," · Mallet for the gong?") or ""))
    end
  elseif prior then remind(d,2991,T("Pico Nidal · Inicia la cadena de Nekrum","Aerie Peak · Start Nekrum’s quest chain")) end
  seen[key]=true
end
local function onMove(start)
  watching=nil
  V.CheckApproach()
  if not start or not C_Timer or not C_Timer.After or not C_Map then return end
  local map=S.SafeNum(read(C_Map.GetBestMapForUnit,"player"))
  local d,key=nearby(map)
  if not d or G.Inside() then return end
  local token={}
  watching=token
  local function check()
    if token~=watching or seen[key] or G.Find(V.Prefs().dungeon)~=d then return end
    V.CheckApproach()
    if token==watching and not seen[key] then C_Timer.After(4,check) end
  end
  C_Timer.After(4,check)
end
local watch=CreateFrame("Frame")
if watch.RegisterUnitEvent then pcall(watch.RegisterUnitEvent,watch,"UNIT_HEALTH","target") end
for _,event in ipairs({"ADDON_LOADED","PLAYER_ENTERING_WORLD","GOSSIP_SHOW","QUEST_DETAIL","QUEST_GREETING","QUEST_ACCEPTED","QUEST_TURNED_IN","QUEST_LOG_UPDATE",
  "PLAYER_TARGET_CHANGED","GROUP_ROSTER_UPDATE","ZONE_CHANGED_NEW_AREA","PLAYER_REGEN_ENABLED","PLAYER_REGEN_DISABLED",
  "PLAYER_STARTED_MOVING","PLAYER_STOPPED_MOVING"}) do
  pcall(watch.RegisterEvent,watch,event)
end
watch:SetScript("OnEvent",function(_,event,arg,arg2)
  -- The route also needs these observations with the dungeon module switched off.
  if event=="GOSSIP_SHOW" then G.ObserveOffers()
  elseif event=="QUEST_DETAIL" or event=="QUEST_GREETING" then G.ObserveQuest(event)
  elseif event=="QUEST_TURNED_IN" or event=="QUEST_ACCEPTED" then
    local id
    if event=="QUEST_TURNED_IN" then id=S.SafeNum(arg) else id=S.SafeNum(arg2) end
    if id and id>0 then
      G.offers[id]=nil
      if event=="QUEST_TURNED_IN" then G.complete[id]=true end
      if ns.RouteBlock then ns.RouteBlock.Observed(id) end
    end
  end
  if not V.live or not V.Enabled("dungeons") then return end
  if event=="PLAYER_ENTERING_WORLD" then G.observedWing=nil end
  if event=="PLAYER_ENTERING_WORLD" or event=="ZONE_CHANGED_NEW_AREA" or event=="PLAYER_REGEN_ENABLED" then
    local wp=ns.UI.Arrow:GetGuide()
    local id=wp and G.InstanceId()
    if id and wp.guideKey=="dungeon:"..id then ns.UI.Arrow:EndGuide() end
  end
  if event=="ADDON_LOADED" or event=="PLAYER_ENTERING_WORLD" then
    hook()
    if event=="PLAYER_ENTERING_WORLD" then G.killed={} seen={} V.StopReminders() V.CheckApproach() end
    return
  end
  if event=="PLAYER_REGEN_DISABLED" then V.StopReminders() V.HideMap() return end
  if event=="PLAYER_STARTED_MOVING" or event=="PLAYER_STOPPED_MOVING" then onMove(event=="PLAYER_STARTED_MOVING") return end
  if event=="ZONE_CHANGED_NEW_AREA" then V.StopReminders() seen={} V.CheckApproach() end
  if event=="PLAYER_REGEN_ENABLED" then
    V.CheckApproach()
    if _G.WorldMapFrame then updateMap(_G.WorldMapFrame) end
  end
  if event=="GROUP_ROSTER_UPDATE" then G.hammer=nil return end
  if event=="PLAYER_TARGET_CHANGED" or event=="UNIT_HEALTH" then
    if event~="UNIT_HEALTH" or S.SafeStr(arg)=="target" and S.SafeBool(read(UnitIsDead,"target")) then observeTarget() end
    return
  end
  if ns.Shell._activeSection=="dungeons" and not (InCombatLockdown and InCombatLockdown()) then V.Refresh() end
end)
