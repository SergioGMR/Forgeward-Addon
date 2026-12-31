local _,ns=...
local V,G=ns.V5,ns.Engine.InstanceGuide
local T,row,go,refresh=V.T,V.Row,V.Go,V.Refresh
local function combat() return InCombatLockdown and InCombatLockdown() end
local function clone(t)
  local v={}
  for k,value in pairs(t or {}) do v[k]=type(value)=="table" and clone(value) or value end
  return v
end
function V.CharacterLayout()
  local db=V.Prefs()
  if db.classic or not ForeverLevelAICharDB then return end
  if not db.layout then
    local prev=ForeverLevelAIDB or {}
    db.layout={ui=clone(prev.ui),hud=clone(prev.hud)}
  end
  return db.layout
end
local function alpha(f,n) if f and f.SetAlpha then f:SetAlpha(n) end end
function V.ApplyCombat()
  if not V.live then return end
  local h,a,db=ns.UI.HUD,ns.UI.Arrow,V.Prefs()
  if not h.frame or not a.frame then return end
  local fighting=combat()
  local am,hm=db.arrow.mode or "show",db.hud.mode or "fade"
  if not fighting then
    if h.visibility and RegisterStateDriver then
      if hm=="hide" then RegisterStateDriver(h.visibility,"visibility","[combat] hide; show")
      elseif h._driver and UnregisterStateDriver then
        UnregisterStateDriver(h.visibility,"visibility")
        V.Show(h.visibility,true)
      end
      h._driver=hm=="hide"
    end
    h._combatAlpha=hm=="show" and 1 or (db.hud.alpha or .35)
    local minimal=db.arrow.size==1
    a.frame:SetSize(minimal and a.smallWidth or a.fullWidth,a.fullHeight)
    for _,field in ipairs({a.titleText,a.labelText,a.etaText,a.distanceText}) do V.Show(field,not minimal) end
    if db.arrow.size==2 then a.etaText:Hide() end
    if a._combatHidden then
      a._combatHidden=nil
      if a._combatResume and a:GetWaypoint() then a:_show() end
      a._combatResume=nil
    end
    alpha(a.frame,1)
  else
    if am=="hide" then
      if not a._combatHidden then a._combatResume=a.frame:IsShown() end
      a._combatHidden=true
      a.frame:Hide()
    else alpha(a.frame,am=="fade" and (db.arrow.alpha or .35) or 1) end
  end
end
local function buttonCycle(set,k,list)
  local nextValue=list[1]
  for i,v in ipairs(list) do if v==set[k] then nextValue=list[i%#list+1] end end
  set[k]=nextValue
end
local function hud(vm,p)
  local isList=p.cardKind=="list"
  local key=isList and "hud" or "arrow"
  local object=isList and ns.UI.HUD or ns.UI.Arrow
  local opts=V.Prefs()[key]
  local function change(fn)
    return function()
      if combat() then return end
      fn()
      V.ApplyCombat()
      refresh()
    end
  end
  vm.title=T("Editar HUD","Edit HUD")
  vm.heading=isList and T("Listado","List") or T("Isla de navegación","Navigation island")
  vm.summary=T("Desbloquea y arrastra cada pieza. La posición se guarda por personaje.","Unlock and drag each piece. Position is saved per character.")
  vm.hint=combat() and T("Espera al final del combate","Wait for combat to end") or T("Las dos piezas se configuran por separado.","Both elements have independent settings.")
  local locked=object:IsLocked()
  row(vm,T("Posición","Position"),locked and T("Bloqueada","Locked") or T("Arrastra para mover","Drag to move"),
    locked and T("Desbloquear","Unlock") or T("Bloquear","Lock"),change(function() object:SetLocked(not locked) end),
    T("Restablecer","Reset"),change(function() object:ResetPlacement() end))
  row(vm,T("Escala","Scale"),math.floor(object:GetScale()*100+.5).." %","+ 10 %",change(function() object:SetScale(object:GetScale()+.1) end),
    "− 10 %",change(function() object:SetScale(object:GetScale()-.1) end))
  local modes={show=T("Mostrar","Show"),fade=T("Atenuar","Fade"),hide=T("Ocultar","Hide")}
  opts.mode=opts.mode or (isList and "fade" or "show")
  row(vm,T("Durante el combate","During combat"),modes[opts.mode],T("Cambiar","Change"),change(function()
    buttonCycle(opts,"mode",isList and not object.visibility and {"show","fade"} or {"show","fade","hide"})
  end))
  opts.alpha=opts.alpha or .35
  row(vm,T("Opacidad al atenuar","Faded opacity"),math.floor(opts.alpha*100+.5).." %",T("Cambiar","Change"),
    change(function() buttonCycle(opts,"alpha",{.2,.35,.5,.65,.8}) end),T("Vista previa","Preview"),function()
      if combat() or not C_Timer then return end
      alpha(object.frame,opts.alpha)
      C_Timer.After(2,function() if not combat() then alpha(object.frame,1) end end)
    end)
  opts.size=opts.size or 3
  local sizes={T("Mínimo","Minimal"),T("Compacto","Compact"),T("Ampliado","Expanded")}
  row(vm,T("Presentación","Layout"),sizes[opts.size],T("Cambiar","Change"),change(function()
    buttonCycle(opts,"size",{1,2,3})
    if isList then object:SetVisibleSteps(({1,3,5})[opts.size]) end
  end))
  if isList then
    row(vm,T("Visibilidad","Visibility"),object:IsShown() and T("Visible","Visible") or T("Oculto","Hidden"),
      T("Alternar","Toggle"),change(function()
        opts.hidden=object:IsShown()
        if opts.hidden then object:Hide() else object:Show() end
      end))
  end
end
V.views["hud/"],V.views["hud/list"]=hud,hud
local groups={{"gear","Personaje","Character"},{"dungeons","Mazmorras","Dungeons"},{"professions","Oficios","Professions"},
  {"economy","Economía","Economy"},{"collectibles","Explorar","Explore"},{"companion","Companion","Companion"}}
local function toggle(k)
  local db=V.Prefs()
  db.modules[k]=not V.Enabled(k)
  if k=="economy" and not V.Enabled(k) then ns.FullScan.Cancel() end
  if k=="dungeons" and not V.Enabled(k) and V.HideMap then V.HideMap() V.StopReminders() end
  if V.UpdateDock then V.UpdateDock() end
  if k=="professions" or k=="companion" then ns.UI.HUD:Refresh() end
  if ns.UI.MinimapButton then ns.UI.MinimapButton:RefreshBadge() end
end
V.views["settings/modules"]=function(vm)
  vm.title=T("Módulos","Modules")
  vm.summary=T("Conserva datos y preferencias al desactivar un módulo.","Disabling a module keeps its data and settings.")
  vm.hint=T("El núcleo, la búsqueda y la ruta siguen activos.","Core, search and route stay active.")
  for _,d in ipairs(groups) do
    local k=d[1]
    row(vm,T(d[2],d[3]),V.Enabled(k) and T("Activo","Enabled") or T("Inactivo","Disabled"),
      V.Enabled(k) and T("Desactivar","Disable") or T("Activar","Enable"),function() toggle(k) refresh() end)
  end
end
V.views["settings/disabled"]=function(vm,p)
  vm.title=T("Módulo desactivado","Disabled module")
  vm.summary=T("Puedes habilitarlo y continuar donde estabas.","Enable it to continue to the requested page.")
  vm.actions={{T("Activar y abrir","Enable and open"),function()
    if not V.Enabled(p.cardId) then toggle(p.cardId) end
    -- Back can paint the notice over a page of the history: only the entries of its own are retired.
    local cur=ns.Nav:Current()
    while cur and cur.cardKind=="disabled" and cur.cardId==p.cardId do
      ns.Nav:DropCurrent()
      cur=ns.Nav:Current()
    end
    ns.Shell:SelectSection(p.destination[1],p.destination[2])
  end},{T("Cancelar","Cancel"),function()
    local prev=ns.Nav:Back()
    if prev then ns.Shell:RenderSection(prev.section,prev,true) else go("settings") end
  end}}
end
local function settings(vm)
  local db=V.Prefs()
  vm.title=T("Ajustes","Settings")
  vm.heading="Forgeward"
  vm.summary=T("Interfaz V5 · Preferencias del personaje","Interface V5 · Character preferences")
  row(vm,T("Banderín de facción","Faction pennant"),db.compact and T("Siempre compacto","Always compact") or T("Destacado en Ruta y preparación","Featured in Route and preparation"),
    T("Cambiar","Change"),function() db.compact=not db.compact refresh() end)
  row(vm,T("Mapa interior","Dungeon map"),db.noMap and T("Mapa normal","Default map") or T("Añadir encuentros al mapa compatible","Add encounters to supported maps"),
    T("Cambiar","Change"),function() db.noMap=not db.noMap if V.HideMap then V.HideMap() end refresh() end)
  row(vm,T("Precios","Prices"),T("Proveedor, antigüedad y ajustes manuales","Provider, age and manual prices"),T("Configurar","Configure"),
    function() if V.Enabled("economy") then ns.UI.OpenPrices() else go("economy") end end)
  row(vm,T("Sincronización","Sync"),T("Revisar propuestas, importar y exportar","Review proposals, import and export"),T("Abrir","Open"),function() go("coach") end)
  row(vm,T("Módulos","Modules"),T("Personalizar la instalación","Customize the installation"),T("Abrir","Open"),function() go("settings","modules") end)
  row(vm,T("Panel anterior","Previous panel"),T("Para volver a V5 usa /flai v5 y /reload","Return via /flai v5 and /reload"),T("Usar clásico","Use classic"),
    function() db.classic=true ns.Shell:ReloadUI() end)
  row(vm,T("Ruta en el minimapa","Minimap route"),
    db.noMiniRoute and T("Oculta","Hidden") or T("Pasos numerados y dirección al siguiente destino","Numbered steps and direction to your next stop"),
    db.noMiniRoute and T("Mostrar","Show") or T("Ocultar","Hide"),function()
      db.noMiniRoute=not db.noMiniRoute
      ns.UI.MinimapRoute:Sync(ns.UI.MapPins._pins)
      refresh()
    end)
  vm.actions={{T("Recargar interfaz","Reload UI"),function() ns.Shell:ReloadUI() end}}
end
V.views["settings/"],V.views["settings/prices"]=settings,settings
V.views["gear/profiles"]=function(vm,p)
  local inv=ns.Collect:Inventory()
  local profiles=ns.Engine.GearProfiles
  local active=profiles.For(inv)
  vm.title=T("Prioridades de equipo","Equipment priorities")
  if not active then vm.summary=T("Clase sin confirmar","Unknown class") return end
  local profile=profiles.For(inv,p.cardId,p.line)
  local form=profile.form=="bear" and T("Oso","Bear") or profile.form=="cat" and T("Felino","Cat")
  vm.heading=ns.UI.Gear.ProfileName(profile)..(form and " · "..form or "")
  vm.summary=T("Perfil activo · ","Active profile · ")..ns.UI.Gear.ProfileName(active)..(not active.tree and T(" · provisional"," · provisional") or "")
  vm.hint=T("Vista de comparación. Los puntos son estimaciones, no DPS.","Preview only. Scores are estimates, not DPS.")
  local stats={}
  for k,v in pairs(profile.statWeights) do stats[#stats+1]={k,v} end
  table.sort(stats,function(a,b) return a[2]>b[2] or (a[2]==b[2] and a[1]<b[1]) end)
  for _,s in ipairs(stats) do row(vm,ns.UI.Gear.StatName(s[1]),string.format("%.2f   ·   %s %.2f",s[2],T("Actual","Current"),active.statWeights[s[1]] or 0)) end
  row(vm,T("Armadura · Mano principal · A distancia","Armor · Main hand · Ranged"),string.format("%.2f  /  %.2f  /  %.2f",profile.armorWeight,profile.main,profile.ranged))
  if profile.role=="feral" then row(vm,T("Forma feral","Feral form"),"",T("Oso","Bear"),function() go("gear","profiles",2,"bear") end,T("Felino","Cat"),function() go("gear","profiles",2,"cat") end) end
  vm.actions={}
  for i=1,3 do
    local a=profiles.For(inv,i)
    vm.actions[i]={ns.UI.Gear.ProfileName(a),function() go("gear","profiles",i) end}
  end
end
local eventFrame=CreateFrame("Frame")
for _,e in ipairs({"PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","PLAYER_ENTERING_WORLD","PLAYER_LOGOUT"}) do
  eventFrame:RegisterEvent(e)
end
eventFrame:SetScript("OnEvent",function(_,event)
  if not V.live then return end
  if event=="PLAYER_LOGOUT" then return end
  if event=="PLAYER_ENTERING_WORLD" and V.Prefs().hud.hidden then ns.UI.HUD:Hide() end
  V.ApplyCombat()
  if event=="PLAYER_REGEN_ENABLED" and ns.Shell._activeSection=="hud" then refresh() end
end)
