local _,ns=...
local V,P,C,F=ns.V5,ns.Production,ns.Crafting,ns.FullScan
local T,row,go,refresh=V.T,V.Row,V.Go,V.Refresh
local function active() local _,list=P.DB() return list end
local function title(l) return l.name or P.IsDraft(l) and T("Sin lista activa","No active list") or T("Lista ","List ")..l.id end
local function item(id) return ns.Names.ItemName(id) or "#"..id end
local function recipe(o)
  return o.item and item(o.item) or ns.Names.SpellInfo(o.spell) or "#"..o.spell
end
local function fmt(n)
  if not n then return T("Sin precio","No price") end
  return ns.UI.Details.Coin(math.floor(n))
end
local function budget(amount,missing)
  if missing==0 then return fmt(amount) end
  if amount==0 then return T("Sin precio","No price") end
  return fmt(amount).." + ?"
end
local function orders() go("professions","orders") end
local function mats() go("professions","materials") end
local function lists() go("professions","lists") end
local function auction() go("economy","auction") end
local function material(id) return function() go("professions","material",id) end end
local function new()
  V.Ask(T("Nombre de la lista","List name"),"",function(name) P.New(name) orders() end,true)
end
local function plan()
  local db,l=P.DB()
  local price=V.Enabled("economy") and C.Market() or function() return {} end
  if db.combine then return P.Combined(db.lists,P.Stock,price,db.mail)[l.id] end
  return P.Plan(l,nil,price,db.mail)
end
function V.AddRecipe(o)
  local r=C.Recipe(o.line,o.spell)
  if not r or not r.materials or #r.materials==0 then
    if UIErrorsFrame then UIErrorsFrame:AddMessage(T("Faltan datos de ingredientes","Missing reagent data"),1,.8,.4) end
    return
  end
  local l=active()
  local prompt=r.low and T("Unidades para ","Units for ") or T("Fabricaciones para ","Casts for ")
  V.Ask(prompt..title(l),1,function(qty)
    if P.Add(l,o.line,o.spell,qty) then orders() end
  end)
end
local function extraItem()
  V.Ask(T("ID del material","Material ID"),"",function(id)
    V.Ask(item(id),1,function(qty) P.Add(active(),nil,nil,qty,nil,id) mats() end)
  end)
end
local cachedPin
function V.PinnedMaterials(frame,width,y)
  local saved=ForeverLevelAICharDB and ForeverLevelAICharDB.production
  if not V.live or saved==nil or not V.Enabled("professions") or not P.DB().pinned or P.IsDraft(active()) then
    if cachedPin then cachedPin:Hide() end
    return y
  end
  if not cachedPin then
    cachedPin=V.Button(frame,0,0,width,30," ",mats)
  end
  local need={}
  for _,x in ipairs(plan().rows) do
    if x.missing>0 or x.uncertain then need[#need+1]=item(x.id).." × "..(x.uncertain and "?" or x.missing) end
    if #need==2 then break end
  end
  V.At(cachedPin,frame,(frame:GetWidth()-width)/2,y+7,width,30)
  cachedPin:SetText(#need>0 and table.concat(need,"  ·  ") or T("Revisar producción","Review production"))
  cachedPin:Show()
  return y+37
end
local function record(x,shop)
  return function()
    V.Ask(T("Compra confirmada · Unidades","Confirmed purchase · Units"),math.max(1,x.missing),function(n)
      local function spend(prompt,value)
        V.Ask(prompt,value,function(s)
          local price=tonumber(s)
          -- A value that cannot be recorded reopens the dialog with what was typed.
          if (s=="?" or price) and P.Confirm(x.id,n,price,nil,shop) then
            refresh()
            if V.UpdateDock then V.UpdateDock() end
          else spend(T("Revisa el valor","Check the value"),s) end
        end,true)
      end
      spend(T("Gasto en cobre o ? si no se conoce","Copper spent, or ? if unknown"),"?")
    end)
  end
end
local function pick(l)
  P.Activate(l)
  orders()
end
local function syncList()
  if V.UpdateDock then V.UpdateDock() end
  if P.DB().pinned then ns.UI.HUD:Refresh() end
end
local function confirmDelete(l)
  return function() go("professions","removeList",l.id) end
end
V.views["professions/removeList"]=function(vm,p)
  local db=P.DB()
  local selected
  for _,l in ipairs(db.lists) do if l.id==p.cardId then selected=l break end end
  vm.title=T("Eliminar lista","Delete list")
  vm.actions={{T("Cancelar","Cancel"),lists}}
  if not selected then vm.summary=T("Esta lista ya no existe.","This list no longer exists.") return end
  vm.heading=title(selected)
  vm.summary=T("¿Eliminar esta lista y sus objetivos? Productos · ","Delete this list and its targets? Products · ")..#selected.lines
  vm.hint=T("El correo pendiente se conserva. Puedes deshacer la última eliminación durante esta sesión.","Pending mail stays. You can undo the last deletion during this session.")
  for _,o in ipairs(selected.lines) do
    local ref=not o.item and C.Recipe(o.line,o.spell)
    row(vm,recipe(o),"× "..o.qty).item=o.item or ref and ref.product
  end
  vm.actions[2]={T("Eliminar lista","Delete list"),function()
    if P.DeleteList(selected.id) then syncList() end
    lists()
  end}
end
V.views["professions/lists"]=function(vm)
  local db,l=P.DB()
  vm.title=T("Mis listas","My lists")
  vm.heading=title(l)
  vm.summary=T("Cantidades y compras por personaje · Prioridad de arriba abajo","Character orders and purchases · Top to bottom priority")
  vm.hint=db.combine and T("Inventario repartido entre listas activas","Stock allocated across active lists") or T("Cálculo para la lista seleccionada","Calculation for the selected list")
  local notice=P.Notice()
  if notice then
    local text={
      future=T("Son de una versión más reciente del addon: no se tocan y aquí no se guarda nada.","From a newer addon version: left untouched, nothing done here is saved."),
      root=T("Datos guardados dañados: hay una copia apartada y se empieza de cero.","Damaged saved data: a copy was set aside and you start clean."),
      list=T("Se apartó una lista dañada; hay una copia guardada.","A damaged list was set aside; a copy was kept."),
    }
    row(vm,T("Aviso","Notice"),text[notice])
  end
  local deleted=P.LastRemoved()
  if deleted then
    row(vm,T("Lista eliminada · ","Deleted list · ")..title(deleted),T("Disponible hasta la próxima eliminación o recarga.","Available until the next deletion or reload."),
      T("Deshacer","Undo"),function() P.UndoDelete() syncList() refresh() end)
  end
  for i,q in ipairs(db.lists) do
    if not P.IsDraft(q) then
      local status=q.archived and T("Archivada","Archived") or q==l and T("Activa","Active") or ""
      local products=#q.lines==1 and T("1 producto","1 product") or #q.lines..T(" productos"," products")
      row(vm,title(q),status~="" and status.."  ·  "..products or products,
        q.archived and T("Restaurar","Restore") or T("Abrir","Open"),function() pick(q) end,
        T("Eliminar","Delete"),confirmDelete(q))
    end
  end
  vm.actions={{T("Nueva lista","New list"),new},{T("Duplicar","Duplicate"),function() P.New(title(l).." · 2",l) orders() end},
    {db.combine and T("Solo activa","Only active") or T("Combinar","Combine"),function() db.combine=not db.combine refresh() end}}
  if P.IsDraft(l) then
    vm.actions[2]=nil
    vm.summary=T("Crea una lista o añade una receta con clic derecho.","Create a list or right-click a recipe to start one.")
  end
end
local function summary(vm,a,l)
  vm.title=T("Oficios","Professions")
  vm.heading=title(l)
  vm.summary=T("Reposición · ","Replacement · ")..budget(a.cost,a.unknown)..
    T("     Falta comprar · ","     Still to buy · ")..budget(a.pending,a.missing)
  vm.hint=#a.errors>0 and T("Revisa los componentes, rendimientos o datos incompletos.","Review component cycles, yields or incomplete data.")
    or T("Gasto confirmado conocido · ","Known confirmed spend · ")..fmt(l.spent)
end
local function openCraft(o)
  return function()
    local known=ns.Trades.RecipeKnown(ns.Trades.CharacterBook(),o.line,o.spell)
    local ref={line=o.line,spell=o.spell,known=known}
    if ns.UI.RecipeLink.Available(ref) then ns.UI.RecipeLink.Open(ns.Shell,ref)
    else go("professions","catalogue",o.line) end
  end
end
V.views["professions/orders"]=function(vm)
  local l,a=active(),plan()
  summary(vm,a,l)
  vm.caption=T("Producción","Production")
  for _,step in ipairs(a.steps) do
    row(vm,item(step.id),T("Componente · Fabricaciones ","Component · Casts ")..step.casts,T("Receta","Recipe"),openCraft(step.recipe),
      T("Material","Material"),material(step.id)).item=step.id
  end
  for i,x in ipairs(a.orders) do
    local o=x.line
    local info=T("Pendiente ","Remaining ")..x.remaining
    if x.casts then
      info=info..T(" · Fabricaciones "," · Casts ")..x.casts..T(" · Con materiales "," · Stock for ")..x.ready
      if not ns.Trades.RecipeKnown(ns.Trades.CharacterBook(),o.line,o.spell) then info=info..T(" · Sin confirmar"," · Unconfirmed") end
    end
    local r=row(vm,recipe(o),info,T("Editar","Edit"),function() go("professions","order",i,l.id) end,
      o.item and T("Material","Material") or T("Receta","Recipe"),o.item and material(o.item) or openCraft(o))
    r.item=o.item or x.ref and x.ref.product
  end
  if #l.lines==0 then
    row(vm,T("Añade tu primera receta","Add your first recipe"),T("Clic derecho en la fila de cualquier receta.","Right-click any recipe row."),
      T("Recetario","Recipes"),function() go("professions") end)
  end
  if P.IsDraft(l) then
    row(vm,T("Mis listas","My lists"),T("Crear o restaurar una lista","Create or restore a list"),T("Listas","Lists"),lists)
  else
    row(vm,T("Opciones de lista","List options"),T("Renombrar, archivar, repetir o eliminar","Rename, archive, repeat or delete"),T("Gestionar","Manage"),function() go("professions","manage") end)
  end
  vm.actions={{T("Añadir receta","Add recipe"),function() go("professions") end},{T("Material suelto","Extra material"),extraItem},{T("Ver compra","Shopping list"),mats}}
end
V.views["professions/manage"]=function(vm)
  local l=active()
  vm.title=title(l)
  row(vm,T("Nombre","Name"),title(l),T("Renombrar","Rename"),function() V.Ask(T("Nombre","Name"),title(l),function(s) l.name=s refresh() end,true) end)
  row(vm,T("Archivar","Archive"),T("Puedes recuperarla desde Listas","Restore from Lists"),T("Archivar","Archive"),function() l.archived=true lists() end)
  row(vm,T("Prioridad","Priority"),T("Repartir primero las existencias a esta lista","Allocate stock to this list first"),T("Priorizar","Prioritize"),function()
    local db=P.DB()
    for i,q in ipairs(db.lists) do if q==l then table.remove(db.lists,i) table.insert(db.lists,1,q) break end end
    syncList() lists()
  end,T("Eliminar","Delete"),confirmDelete(l))
  row(vm,T("Repetir producción","Repeat production"),T("Copia sin el progreso anterior","Copy without previous progress"),T("Repetir","Repeat"),function() P.New(title(l).." · 2",l) orders() end)
  row(vm,T("Incluir banco","Include bank"),T("Verifica las existencias en el banco antes de comprar.","Check bank stock before shopping."),l.bank and T("Excluir","Exclude") or T("Incluir","Include"),function() l.bank=not l.bank refresh() end)
  local db=P.DB()
  row(vm,T("Materiales en el HUD","Materials on HUD"),T("Resumen de la lista activa","Active list summary"),db.pinned and T("Quitar","Unpin") or T("Fijar","Pin"),function()
    db.pinned=not db.pinned
    ns.UI.HUD:Refresh()
    refresh()
  end)
  if l.undo then row(vm,T("Última eliminación","Last removal"),recipe(l.undo.line),T("Deshacer","Undo"),function() P.Restore(l) orders() end) end
  for i=#l.log,1,-1 do
    local r=l.log[i]
    local undo
    if not r.cancelled then
      undo=function()
        P.UndoPurchase(l,r)
        refresh()
      end
    end
    row(vm,item(r.id).." × "..r.qty,fmt(r.cost)..(r.cancelled and T(" · Corregida"," · Corrected") or ""),T("Anular nota","Undo note"),undo).item=r.id
  end
end
V.views["professions/order"]=function(vm,p)
  local l=active()
  local x=l.id==p.line and plan().orders[p.cardId]
  vm.title=T("Objetivo de producción","Production target")
  if not x then vm.summary=T("La lista cambió.","List changed.") vm.actions={{T("Volver","Return"),orders}} return end
  local o=x.line
  vm.heading=recipe(o)
  vm.summary=T("Objetivo · ","Target · ")..o.qty..T("     Pendiente · ","     Remaining · ")..x.remaining
  if x.output then
    vm.hint=T("Producción estimada · ","Estimated output · ")..x.output..(x.high and x.high~=x.output and "–"..x.high or "")
    if x.extra and x.extra>0 then vm.hint=vm.hint..T(" · Sobrante "," · Extra ")..x.extra end
  end
  local modes={casts=T("Fabricaciones","Casts"),units=T("Unidades nuevas","New units"),restock=T("Reponer hasta","Restock to")}
  row(vm,modes[o.mode],T("Cantidad · ","Quantity · ")..o.qty,T("Cantidad","Quantity"),function()
    V.Ask(modes[o.mode],o.qty,function(n) o.qty=n refresh() end)
  end)
  if x.ref then
    if x.ref.low and o.done==0 then
      row(vm,T("Modo","Mode"),modes[o.mode],T("Alternar","Switch"),function()
        o.mode=({casts="units",units=x.ref.product and "restock" or "casts",restock="casts"})[o.mode] refresh()
      end)
    end
    if o.mode~="restock" then
      row(vm,T("Producción confirmada","Confirmed production"),o.done.." / "..o.qty,T("Registrar","Record"),function()
        V.Ask(modes[o.mode],1,function(n) P.Finish(o,n) refresh() end)
      end,T("Reiniciar","Reset"),function() o.done=0 refresh() end)
    end
    for _,m in ipairs(x.ref.materials or {}) do
      row(vm,item(m.id),m.count.." × "..(x.casts or "?"),T("Material","Material"),material(m.id)).item=m.id
    end
  end
  vm.actions={{T("Volver a la lista","Return to list"),orders},{T("Retirar","Remove"),function() P.Remove(l,p.cardId) orders() end}}
end
local sourceIndex,revision
local function sources(id)
  if sourceIndex and revision==C.revision then return sourceIndex[id] or {} end
  sourceIndex,revision={},C.revision
  for line in pairs(ns.CraftingData or {}) do
    local info=C.Catalogue(line)
    for _,spell in ipairs(info and info.spells or {}) do
      local r=C.Recipe(line,spell)
      if r and r.product and r.low and r.materials and #r.materials>0 then
        local found=sourceIndex[r.product] or {}
        found[#found+1]={line=line,spell=spell}
        sourceIndex[r.product]=found
      end
    end
  end
  return sourceIndex[id] or {}
end
V.views["professions/material"]=function(vm,p)
  local id,l=p.cardId,active()
  local a=plan()
  local x=a.byId[id]
  vm.title=item(id)
  if not x then vm.actions={{T("Volver","Return"),mats}} return end
  vm.summary=ns.UI.UnitPrice(x.quote) or T("Sin precio confirmado","No confirmed price")
  vm.hint=T("Falta · ","Missing · ")..x.missing.."     "..T("Correo · ","Mail · ")..x.mail.."     "..T("Banco · ","Bank · ")..x.bank
  if x.bankUnknown then row(vm,T("Banco sin verificar","Bank unverified"),T("Visita el banco para actualizar las existencias.","Open the bank to update its contents."))
  elseif x.bank>0 then
    local stamp=ForeverLevelAICharDB.bankSeen
    row(vm,T("Retirar del banco · ","Withdraw from bank · ")..x.bank,
      (stamp and date and date("%d/%m  %H:%M",stamp) or "")..T("  ·  Aún no está en bolsas","  ·  Not in bags yet"))
  end
  if (a.claimed[id] or 0)>0 then row(vm,T("Para reponer","For restock"),a.claimed[id]) end
  if x.bound then row(vm,T("Objeto ligado","Bound item"),T("Se excluye de la subasta.","Excluded from auction purchases.")) end
  if x.quote.supply and not x.vendor then
    row(vm,T("Oferta observada · ","Observed supply · ")..x.quote.supply,
      T("Sin cubrir ","Uncovered ")..(x.uncovered or 0)..T("  ·  Excedente ","  ·  Extra ")..(x.extra or 0).."  ·  "..fmt(x.cost))
  end
  local labels={auction=T("Subasta","Auction"),vendor=T("Comerciante","Vendor"),own=T("Reunir","Gather")}
  row(vm,T("Origen","Source"),labels[l.sources[id]] or T("Automático","Automatic"),T("Cambiar","Change"),function()
    l.sources[id]=({auto="auction",auction="vendor",vendor="own"})[l.sources[id] or "auto"] refresh()
  end,T("Límite","Limit"),function() V.Ask(T("Máximo en cobre por unidad","Max copper per unit"),l.prices[id] or 1,function(n) l.prices[id]=n refresh() end) end)
  row(vm,T("Reservado fuera de la lista","Reserved elsewhere"),l.reserved[id] or 0,T("Reservar","Reserve"),function()
    V.Ask(T("Reservar unidades","Reserve units"),1,function(n) l.reserved[id]=n refresh() end)
  end,T("Liberar","Release"),function() l.reserved[id]=nil refresh() end)
  if x.mail>0 then row(vm,T("Recogido del correo","Collected from mail"),x.mail,T("Confirmar","Confirm"),function()
    V.Ask(T("Cantidad ya recogida","Quantity collected"),x.mail,function(n) P.Receive(id,n) refresh() end)
  end) end
  for _,u in ipairs(x.uses) do
    row(vm,recipe(u.source),"× "..u.count,T("Ver origen","View source"),u.source.item and orders or openCraft(u.source))
  end
  local pick=l.make[id]
  if pick then
    row(vm,T("Componente","Component"),T("Fabricar · ","Craft · ")..(x.make or 0),T("Comprar","Buy"),function() l.make[id]=nil refresh() end)
    if pick.qty then
      row(vm,T("Producción confirmada","Confirmed production"),(pick.done or 0).." / "..pick.qty,T("Registrar","Record"),function()
        V.Ask(T("Unidades fabricadas","Units crafted"),1,function(n) P.Finish(pick,n) refresh() end)
      end,T("Reiniciar","Reset"),function() pick.done=nil refresh() end)
    end
  elseif x.missing>0 then
    for _,r in ipairs(sources(id)) do
      row(vm,recipe(r),T("Fabricar una parte en vez de comprarla","Craft some units yourself"),T("Fabricar","Craft"),function()
        V.Ask(T("Unidades que fabricarás","Units to craft"),x.missing,function(n) l.make[id]={line=r.line,spell=r.spell,qty=n} refresh() end)
      end)
    end
  end
  if V.Enabled("economy") then
    local history=ns.Prices.History(id)
    for i=0,29 do
      local stamp=time()-i*86400
      local value=history[math.floor(stamp/86400)]
      if value then row(vm,date and date("%d/%m",stamp) or tostring(i),T("Mínimo observado · ","Observed low · ")..fmt(value)) end
    end
  end
  vm.actions={{T("Ver materiales","Materials"),mats},{T("Ver objeto","View item"),function() ns.Nav:OpenItemCard(id) end}}
  if not x.gather then vm.actions[3]={T("Anotar compra","Record purchase"),record(x,x.vendor)} end
end
local function shopping(vm,p)
  local l,a=active(),plan()
  summary(vm,a,l)
  vm.caption=T("Lista de la compra","Shopping list")
  local filter=p.cardId
  for _,x in ipairs(a.rows) do
    if not filter or filter=="pending" and x.missing>0 or filter=="vendor" and x.vendor or filter=="auction" and not x.vendor and not x.gather then
      local info=string.format(T("Total %s · Bolsas %s · Correo %s · Falta %s","Total %s · Bags %s · Mail %s · Missing %s"),x.total,x.stock or "?",x.mail,x.uncertain and "?" or x.missing)
      local source=x.gather and T("Reunir","Gather") or x.vendor and T("Comerciante","Vendor") or T("Subasta","Auction")
      local r=row(vm,item(x.id).."  ·  "..source..(x.over and T(" · Sobre límite"," · Over limit") or ""),info,T("Detalle","Details"),material(x.id),
        x.gather and ("× "..x.gather) or x.uncertain and "?" or x.missing>0 and (fmt(x.cost)..((x.uncovered or 0)>0 and " + ?" or "")) or T("Listo","Ready"),material(x.id))
      r.item=x.id
    end
  end
  if #vm.rows==0 then
    row(vm,#l.lines==0 and T("Empieza con una receta","Start with a recipe") or T("Sin pendientes aquí","Nothing pending here"),
      T("Clic derecho en una receta para elegir la cantidad.","Right-click a recipe to set the quantity."),
      T("Recetario","Recipes"),function() go("professions") end,T("Producción","Production"),orders)
  end
  vm.actions={{filter and T("Ver todo","Show all") or T("Solo pendientes","Pending only"),filter and mats or function() go("professions","materials","pending") end},
    {T("Comerciante","Vendor"),function() go("professions","materials","vendor") end},{T("Subasta","Auction"),auction}}
end
V.views["professions/materials"]=shopping
local function scanLabel()
  local status,remaining=F.Available()
  local labels={unsupported=T("No disponible en este cliente","Unsupported client"),ready=T("Disponible","Available"),
    request=T("Esperando datos","Waiting for data"),processing=T("Procesando","Processing"),
    closed=T("Abre la subasta","Open the auction house"),wait=T("En espera","Waiting")}
  local s=labels[status] or status
  if remaining then s=s..string.format(" · %d:%02d",math.floor(remaining/60),remaining%60) end
  if F.job and F.job.count then
    s=s.." · "..F.job.index.." / "..F.job.count
    if F.job.missing>0 then s=s..T(" · Sin cargar "," · Loading ")..F.job.missing end
  end
  if F.state=="interrupted" then
    local reason={cancel=T("Cancelado","Cancelled"),changed=T("Cambió la réplica","Data changed"),
      refused=T("Solicitud rechazada","Request rejected"),partial=T("Datos incompletos","Incomplete data"),
      invalid=T("Registro no válido","Invalid record"),empty=T("Sin precios","No prices"),
      combat=T("En combate","In combat"),timeout=T("Tiempo agotado","Timed out"),
      error=T("Error de lectura","Read error")}
    s=(reason[F.reason] or T("Interrumpido","Interrupted")).." · "..s
  end
  if F.state=="done" then s=T("Terminado · ","Done · ")..(F.progress and F.progress.count or "").." · "..s end
  local progress=F.job or (F.state=="interrupted" and F.progress)
  local fields=progress and progress.fields
  if fields and progress.missing>0 then
    local parts={}
    for _,pair in ipairs({{"id","ID"},{"qty",T("Cantidad","Count")},{"buyout",T("Precio","Price")},{"link",T("Enlace","Link")}}) do
      if fields[pair[1]]>0 then parts[#parts+1]=pair[2].." "..fields[pair[1]] end
    end
    s=s.." · "..table.concat(parts," · ")
  end
  return s
end
V.views["economy/auction"]=function(vm)
  vm.title=T("Casa de subastas","Auction house")
  vm.heading=T("Escaneo completo","Full scan")
  vm.summary=scanLabel()
  vm.hint=T("Solo lectura manual. No ejecutes otro escaneo a la vez.","Manual scan. Avoid concurrent scans.")
  local state=F.Available()
  local _,seen,count=ns.Prices.Scan(ns.Prices.Market())
  if count then row(vm,T("Último escaneo íntegro","Last complete scan"),count.." · "..(date and date("%d/%m  %H:%M",seen) or seen)) end
  row(vm,T("Buscar un material","Search a material"),T("Selecciona la oferta y confirma tú la compra en la subasta.","Choose and confirm the offer in the auction window."),T("Lista","List"),mats)
  row(vm,T("Precios e historial","Prices and history"),T("Capturar el resultado de tu búsqueda actual","Capture the current search result"),T("Precios","Prices"),ns.UI.OpenPrices)
  if F.job then vm.actions={{T("Interrumpir","Cancel scan"),F.Cancel}}
  elseif state=="ready" then vm.actions={{T("Escaneo completo","Full scan"),function() F.Start() refresh() end}} end
end

-- All interactions with the game window remain with the player. A dock can be
-- dismissed independently and never reopens a panel the player explicitly closed.
local dock,resumeAuction,watchedFrame
local function close()
  resumeAuction=nil
  if dock then
    if not ns.Shell:IsShown() then V.Release() end
    dock:Hide() dock.mode=nil dock.req=nil
  end
end
V.CloseDock=close
local function returnPanel(openLists)
  local fromAuction=dock and dock.mode=="auction"
  close()
  if openLists==true then lists() else ns.Shell:Show() end
  if not fromAuction or not ns.Shell:IsShown() then return end
  resumeAuction=true
  local frame=ns.Shell.frame
  if watchedFrame~=frame then
    watchedFrame=frame
    frame:HookScript("OnHide",function()
      if not resumeAuction then return end
      resumeAuction=nil
      if not dock.mode and ns.Prices.IsAuctionOpen() and (V.Enabled("economy") or V.Enabled("professions")) then
        V.Dock("auction")
      end
    end)
  end
end
local function makeDock()
  local f=CreateFrame("Frame",nil,UIParent,"BackdropTemplate")
  dock=f
  f:SetSize(318,438)
  f:SetPoint("RIGHT",UIParent,"RIGHT",-15,0)
  f:SetClampedToScreen(true)
  f:SetFrameStrata("DIALOG")
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart",function(b) b:StartMoving() end)
  f:SetScript("OnDragStop",function(b) b:StopMovingOrSizing() b.manuallyPlaced=true end)
  ns.UI.Skin.Panel(f,"window")
  f.background=V.Block(f,2,2,314,434,.106,.12,.145,.97)
  f.title=V.Text(f,12,8,232,26,14,"","value","bold")
  f.back=V.Button(f,12,40,198,28,T("Volver a Forgeward","Back to Forgeward"),returnPanel)
  f.manage=V.Button(f,154,40,102,28,T("Mis listas","My lists"),function() returnPanel(true) end)
  f.less=V.Button(f,218,40,87,28,"−",function() f.folded=not f.folded V.UpdateDock() end)
  V.Button(f,272,8,32,25,"×",close)
  local panel=V.At(CreateFrame("Frame",nil,f),f,10,75,298,351)
  f.main=panel
  f.name=V.At(ns.UI.Skin.Input(panel,296,29,""),panel,0,1)
  f.name:SetScript("OnEditFocusGained",function(b) if b.HighlightText then b:HighlightText() end end)
  f.name:SetScript("OnHide",function(b) b:ClearFocus() end)
  f.info=V.Text(panel,2,34,296,22,12,"","label")
  f.rows={}
  for i=1,5 do
    local b=V.Button(panel,0,58+(i-1)*34,296,30," ")
    b:SetScript("OnClick",function(self) f.id=self.mat.id V.UpdateDock() end)
    b:HookScript("OnEnter",function(self) if self.mat then V.Tooltip(self,self.mat.id) end end)
    b:HookScript("OnLeave",V.HideTip)
    f.rows[i]=b
  end
  f.next=V.Button(panel,0,232,92,28,T("Más","More"),function() f.page=f.page+1 V.UpdateDock() end)
  f.action=V.Button(panel,100,232,196,28," ")
  f.capture=V.Button(panel,0,190,296,29,T("Guardar búsqueda visible","Save visible results"),function()
    if F.job then return end
    local _,key=ns.Prices.Current()
    local saved=key and key==f.captureKey and ns.Prices.Capture(key)
    V.UpdateDock()
    f.info:SetText(saved and T("Precio y lotes guardados","Price and lots saved") or T("Abre el resultado completo de un objeto","Open the full results for one item"))
  end)
  f.scan=V.Button(panel,0,271,184,30," ")
  f.lists=V.Button(panel,190,271,106,30,T("Otra lista","Next list"),function()
    local db,l=P.DB()
    for i,c in ipairs(db.lists) do
      if c==l then
        for n=1,#db.lists do
          local choice=db.lists[(i+n-1)%#db.lists+1]
          if not choice.archived and not P.IsDraft(choice) then P.Activate(choice) break end
        end
        break
      end
    end
    f.id,f.page=nil,1
    V.UpdateDock()
  end)
  f.status=V.Text(panel,1,307,296,38,12,"","accent")
  if f.status.SetWordWrap then f.status:SetWordWrap(true) end
end
local scanTick
local function scanProgress()
  local shell=ns.Shell
  local page=shell and shell._activeSection=="economy" and shell._activeParams
  local main=page and page.cardKind=="auction" and shell:IsShown() and V.body and V.body.vm
  if main then
    main.summary=scanLabel()
    V.body.summary:SetText(main.summary)
  end
  if dock and dock.mode=="auction" then
    local running=F.job~=nil
    dock.status:SetText(scanLabel())
    local state=F.Available()
    dock.scan:SetEnabled(running or state=="ready")
    dock.capture:SetEnabled(not running and dock.captureKey~=nil and V.Enabled("economy"))
    dock.scan:SetText(running and T("Interrumpir","Cancel scan") or T("Escaneo completo","Full scan"))
  end
  if (main or dock and dock.mode=="auction") and F.Available()=="wait" and not scanTick and C_Timer and C_Timer.After and V.Enabled("economy") then
    scanTick=true
    C_Timer.After(1,function()
      scanTick=nil
      scanProgress()
      if F.Available()=="ready" and shell._activeSection=="economy" then refresh() end
    end)
  end
end
F.changed=function()
  scanProgress()
  if F.state=="done" and dock and dock.mode=="auction" then V.UpdateDock() end
  if ns.Shell._activeSection=="economy" and not F.job then refresh() end
end
function V.UpdateDock()
  local f=dock
  if not f or not f.mode then return end
  local m=f.mode
  if m~="map" and m~="trainer" and not V.Enabled("professions") and (m~="auction" or not V.Enabled("economy")) then close() return end
  local list=active()
  local trade=m=="auction" or m=="vendor" or m=="mail"
  f.title:SetText("Forgeward · "..(trade and title(list) or T("Volver","Return")))
  f:SetHeight(f.folded and 78 or 438)
  f.background:SetHeight(f.folded and 74 or 434)
  f.less:SetText(f.folded and "+" or "−")
  V.Show(f.main,not f.folded)
  if f.folded then
    V.Show(f.manage,false)
    f.back:SetWidth(198)
    V.At(f.less,f,218,40,87,28)
    return
  end
  local pending,all={},plan()
  if m=="craft" and f.req then
    local ref=C.Recipe(f.req.line,f.req.spell)
    local market=V.Enabled("economy") and C.Market()
    -- This panel describes the recipe itself; the active list plays no part.
    for _,mat in ipairs(ref and ref.materials or {}) do
      local bags,q=P.Stock(mat.id),market and market(mat.id) or {}
      pending[#pending+1]={id=mat.id,count=mat.count,stock=bags,missing=math.max(0,mat.count-(bags or 0)),
        cost=q.buy and math.ceil(q.buy*mat.count),mail=P.DB().mail[mat.id]}
    end
  elseif m=="mail" then
    for id,n in pairs(P.DB().mail) do if n>0 then pending[#pending+1]={id=id,mail=n,stock=P.Stock(id)} end end
    table.sort(pending,function(a,b) return a.id<b.id end)
  elseif V.Enabled("professions") then
    for _,x in ipairs(all.rows) do
      if x.missing>0 and (m=="vendor" and x.vendor or m=="auction" and not x.vendor) then pending[#pending+1]=x end
    end
  end
  local isAuction=m=="auction" and V.Enabled("economy")
  local manage=m=="auction" and #pending>0 and V.Enabled("professions")
  V.Show(f.manage,manage)
  f.back:SetWidth(manage and 134 or 198)
  V.At(f.less,f,manage and 264 or 218,40,manage and 41 or 87,28)
  local _,currentKey=ns.Prices.Current()
  f.captureKey=currentKey
  V.Show(f.capture,isAuction)
  f.capture:SetEnabled(isAuction and currentKey~=nil and not F.job)
  local size=isAuction and 4 or 5
  local pages=math.max(1,math.ceil(#pending/size))
  if f.page>pages then f.page=1 end
  f.next:SetText(f.page.." / "..pages.." >")
  f.next:SetEnabled(pages>1)
  local selected
  for i,b in ipairs(f.rows) do
    local mat=i<=size and pending[(f.page-1)*size+i] or nil
    b.mat=mat
    V.Show(b,mat)
    if mat then
      if mat.id==f.id then selected=mat end
      local amount=mat.mail and m=="mail" and mat.mail or mat.missing
      if m=="craft" then amount=mat.count..T("  ·  Falta ","  ·  Missing ")..(mat.stock and mat.missing or "?") end
      b:SetText(item(mat.id).." × "..amount)
    end
  end
  selected=selected or f.rows[1].mat
  if selected then f.id=selected.id end
  if m=="auction" then list.auctionItem,list.auctionPage=f.id,f.page end
  f.name:SetText(selected and item(f.id) or T("Sin pendientes aquí","Nothing pending here"))
  f.info:SetText(selected and (T("Bolsas ","Bags ")..(selected.stock or "?").." · "..T("Correo ","Mail ")..(selected.mail or 0).." · "..fmt(selected.cost)) or "")
  V.Show(f.action,selected and not selected.uncertain)
  if selected then
    f.action:SetText(m=="mail" and T("Ya recogido","Already collected") or m=="craft" and T("Ver materiales","Materials") or T("Anotar compra","Record purchase"))
    f.action:SetScript("OnClick",function()
      if m=="craft" then close() mats() return end
      if m=="mail" then
        V.Ask(T("Unidades ya recogidas","Units collected"),selected.mail,function(n)
          P.Receive(selected.id,n) refresh() V.UpdateDock()
        end)
      else record(selected,m=="vendor")() end
    end)
  end
  V.Show(f.scan,m=="auction" and V.Enabled("economy"))
  f.scan:SetScript("OnClick",function() if F.job then F.Cancel() else F.Start() end scanProgress() end)
  f.status:SetText(T("Solo se actualiza al confirmar.","Only updates on confirmation."))
  if trade then f.title:SetText(title(list).."  ·  "..budget(all.pending,all.missing)) end
  if m=="craft" then
    f.title:SetText(T("Materiales de la receta","Recipe materials"))
    f.status:SetText(T("Elige la cantidad en tu oficio. Forgeward no fabrica automáticamente.","Set the quantity in your profession. Forgeward does not craft automatically."))
  end
  local other=false
  for _,q in ipairs(P.DB().lists) do
    if q~=list and not q.archived and not P.IsDraft(q) then other=true break end
  end
  V.Show(f.lists,trade and other and V.Enabled("professions"))
  if m=="auction" and #pending==0 then
    f.info:SetText(T("Busca un objeto en la subasta para ver su precio.","Search for an item in the auction house."))
    f.action:SetText(T("Abrir listas","Open lists"))
    f.action:SetScript("OnClick",function() returnPanel(true) end)
    V.Show(f.action,V.Enabled("professions"))
  end
  if m=="auction" then scanProgress() end
end
local function alignDock(f,mode)
  if f.mode~=mode or f.manuallyPlaced then return end
  local ah=mode=="auction" and (_G.AuctionHouseFrame or _G.AuctionFrame)
  local read=ns.Engine.InstanceGuide.read
  local num=ns.Sanitize.SafeNum
  local left=ah and num(read(ah.GetLeft,ah))
  local right=ah and num(read(ah.GetRight,ah))
  local scale=ah and (num(read(ah.GetEffectiveScale,ah)) or 1)/(num(read(UIParent.GetEffectiveScale,UIParent)) or 1)
  local width=UIParent:GetWidth()
  f:ClearAllPoints()
  if left and left*scale>=346 then
    f:SetPoint("RIGHT",UIParent,"LEFT",left*scale-12,0)
  elseif right and width-right*scale>=346 then
    f:SetPoint("LEFT",UIParent,"LEFT",right*scale+12,0)
  else
    f:SetPoint("RIGHT",UIParent,"RIGHT",-15,0)
    if left and right then f.folded=true end
  end
end
function V.Dock(mode,req)
  resumeAuction=nil
  if not dock then makeDock() end
  V.dock=dock
  dock.mode,dock.req,dock.page,dock.id=mode,req,1,nil
  if mode=="auction" then
    local list=active()
    dock.page,dock.id=list.auctionPage or 1,list.auctionItem
  end
  dock.folded=mode=="map" or mode=="trainer" or UIParent:GetWidth()<1120
  alignDock(dock,mode)
  if mode=="auction" and C_Timer and C_Timer.After then
    C_Timer.After(.1,function() if dock.mode=="auction" then alignDock(dock,mode) V.UpdateDock() end end)
  end
  dock:Show()
  V.UpdateDock()
  -- The open price comparison needs the live trainer's service updates.
  if mode~="trainer" and ns.Shell:IsShown() then ns.Shell:Hide() end
end
local events=CreateFrame("Frame")
local function pinned()
  local saved=ForeverLevelAICharDB and ForeverLevelAICharDB.production
  return type(saved)=="table" and saved.pinned
end
local opening={AUCTION_HOUSE_SHOW="auction",MERCHANT_SHOW="vendor",MAIL_SHOW="mail",TRAINER_SHOW="trainer"}
local closing={AUCTION_HOUSE_CLOSED="auction",MERCHANT_CLOSED="vendor",MAIL_CLOSED="mail",TRAINER_CLOSED="trainer",
  TRADE_SKILL_CLOSE="craft",CRAFT_CLOSE="craft"}
local queued
local function needsDock(mode)
  if ns.Shell:IsShown() then return true end
  if mode=="mail" then
    -- Mail belongs to the character, including receipts from deleted lists.
    for _,qty in pairs(P.DB().mail) do if qty>0 then return true end end
    return false
  end
  return mode~="trainer" and #active().lines>0
end
for _,event in ipairs({"AUCTION_HOUSE_SHOW","MERCHANT_SHOW","MAIL_SHOW","TRAINER_SHOW","AUCTION_HOUSE_CLOSED","MERCHANT_CLOSED",
  "MAIL_CLOSED","TRAINER_CLOSED","TRADE_SKILL_CLOSE","CRAFT_CLOSE","BAG_UPDATE_DELAYED","PLAYER_REGEN_ENABLED",
  "PLAYERBANKSLOTS_CHANGED","BANKFRAME_OPENED","COMMODITY_SEARCH_RESULTS_UPDATED","ITEM_SEARCH_RESULTS_UPDATED",
  "COMMODITY_SEARCH_RESULTS_ADDED","ITEM_SEARCH_RESULTS_ADDED","AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"}) do
  pcall(events.RegisterEvent,events,event)
end
events:SetScript("OnEvent",function(_,event)
  if not V.live then return end
  if event=="PLAYERBANKSLOTS_CHANGED" and V.Enabled("professions") then ns.Collect:RecordBank() end
  local mode=opening[event]
  if mode then
    if mode=="auction" and (V.Enabled("economy") or V.Enabled("professions")) then V.Dock(mode)
    elseif V.Enabled("professions") and needsDock(mode) then V.Dock(mode) end
  elseif closing[event] then
    if event=="AUCTION_HOUSE_CLOSED" then resumeAuction=nil end
    if dock and dock.mode==closing[event] then close() end
  elseif not queued and (dock and dock.mode or ns.Shell:IsShown() and ns.Shell._activeSection=="professions" or
    pinned()) then
    local function update()
      queued=nil
      if InCombatLockdown and InCombatLockdown() then return end
      V.UpdateDock()
      if V.Enabled("professions") and P.DB().pinned then ns.UI.HUD:Refresh() end
      if ns.Shell._activeSection=="professions" then refresh() end
    end
    queued=true
    if C_Timer and C_Timer.After then C_Timer.After(.15,update) else update() end
  end
end)
