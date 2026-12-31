-- Single-level navigation around the existing content host. Old deep links remain valid.
local _,ns=...
local S,Skin,G=ns.Sanitize,ns.UI.Skin,ns.Engine.InstanceGuide
local T,read=G.lang,G.read
local V={views={},tabs={},T=T}
ns.V5=V
local function prefs()
  local char=_G.ForeverLevelAICharDB or {}
  if not S.SafeTable(char.v5) then char.v5={version=1} end
  local db=char.v5
  for _,k in ipairs({"modules","arrow","hud","defer","pins"}) do if not S.SafeTable(db[k]) then db[k]={} end end
  return db
end
V.Prefs=prefs
local modules={gear="gear",classes="gear",dungeons="dungeons",professions="professions",
  economy="economy",collectibles="collectibles",coach="companion"}
local sections={dashboard="route",chains="route",chronicle="route",classes="gear",economy="professions",coach="settings"}
function V.Enabled(key)
  return not key or prefs().classic or prefs().modules[key]~=false
end
function V.Resolve(s,p)
  local key=modules[s]
  if not V.Enabled(key) and not (s=="gear" and p and p.cardKind=="item") then
    return "settings",{cardKind="disabled",cardId=key,destination={s,p}}
  end
  if s=="dungeons" and p and V.DungeonRequest then p=V.DungeonRequest(p) end
  return s,p
end
function V.Go(s,k,id,line)
  local shell=ns.Shell
  if not shell:IsShown() then shell:Show() end
  return shell:SelectSection(s,{cardKind=k,cardId=id,line=line})
end
function V.Refresh()
  local shell=ns.Shell
  if shell:IsShown() then return shell:RenderSection(shell._activeSection,shell._activeParams,true) end
end
local function at(f,parent,x,y,w,h)
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
  if w then f:SetSize(w,h) end
  return f
end
V.At=at
local function text(parent,x,y,w,h,size,label,tone,weight)
  local t=at(Skin.Text(parent,size,weight or "regular",tone or "text"),parent,x,y,w,h)
  if t.SetWordWrap then t:SetWordWrap(false) end
  t:SetText(label or "")
  return t
end
V.Text=text
local function block(parent,x,y,w,h,r,g,b,a)
  local t=at(parent:CreateTexture(nil,"BACKGROUND"),parent,x,y,w,h)
  t:SetColorTexture(r,g,b,a or 1)
  return t
end
V.Block=block
local function button(parent,x,y,w,h,label,fn)
  local b=at(Skin.Button(parent,label,w,h,"secondary"),parent,x,y)
  b:EnableMouse(true)
  b:RegisterForClicks("LeftButtonUp")
  b:SetScript("OnClick",fn)
  return b
end
V.Button=button
local function show(f,value) if value then f:Show() else f:Hide() end end
V.Show=show
-- Same paths and tile order as the V5 reference. Keep icons independent of the client atlas.
local function glyph(parent,x,y,size,index)
  local pic=at(parent:CreateTexture(nil,"ARTWORK"),parent,x,y,size,size)
  local u,v=index%4/4,math.floor(index/4)/2
  pic:SetTexture("Interface\\AddOns\\ForeverLevelAI\\Media\\Sidebar")
  pic:SetTexCoord(u,u+.25,v,v+.5)
  return pic
end
local function menu(parent,x,y,w,h,label,click,top,icon)
  local b=at(CreateFrame("Button",nil,parent),parent,x,y,w,h)
  b:RegisterForClicks("LeftButtonUp")
  b.fill=block(b,0,0,w,h,.68,.85,.46,.12)
  b:EnableMouse(true)
  b.mark=block(b,0,top and h-3 or 0,top and w or 3,top and 3 or h,.72,.88,.5)
  b.title=text(b,icon and 51 or 5,0,w-(icon and 54 or 10),h,top and 12 or 15,label,"text","semibold")
  if top then b.title:SetJustifyH("CENTER") end
  if icon then b.icon=glyph(b,17,13,20,icon) end
  local function tint(self,active)
    local r,g,b=.776,.796,.82
    if active then r,g,b=.71,.859,.478 end
    self.title:SetTextColor(r,g,b,1)
    if self.icon then self.icon:SetVertexColor(r,g,b,1) end
  end
  function b:Select(flag)
    self.active=flag
    show(self.fill,flag)
    show(self.mark,flag)
    tint(self,flag)
  end
  b:Select(false)
  b:SetScript("OnEnter",function(self) self.fill:Show() tint(self,true) end)
  b:SetScript("OnLeave",function(self) self:Select(self.active) end)
  b:SetScript("OnClick",click)
  return b
end
function V.Tooltip(frame,id,link)
  local tip=GameTooltip
  if not tip or not id then return end
  tip:SetOwner(frame,"ANCHOR_RIGHT")
  if link and tip.SetHyperlink then tip:SetHyperlink(link)
  elseif tip.SetItemByID then tip:SetItemByID(id)
  elseif tip.SetHyperlink then tip:SetHyperlink("item:"..id) end
  tip:Show()
end
function V.HideTip(frame)
  if GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(frame) then GameTooltip:Hide() end
end
local function entry()
  return ns.Nav:Current() or {}
end
local function paintTitle(b,hover)
  local color=b.data and b.data.tint
  if color then b.title:SetTextColor(color[1],color[2],color[3],1)
  elseif hover then b.title:SetTextColor(.73,.88,.49,1)
  else b.title:SetTextColor(.94,.95,.97,1) end
end
local function paintRows()
  local panel=V.body
  local vm=panel.vm
  if not vm then return end
  local cur=entry()
  local pages=math.max(1,math.ceil(#vm.rows/7))
  cur.page=math.max(1,math.min(cur.page or 1,pages))
  panel.page:SetText(cur.page.." / "..pages)
  panel.prev:SetEnabled(cur.page>1)
  panel.next:SetEnabled(cur.page<pages)
  for i,r in ipairs(panel.rows) do
    local old,x=r.data,vm.rows[(cur.page-1)*7+i]
    r.data=x
    show(r,x)
    -- A reused row under a still pointer gets no OnEnter: its open tooltip follows the new item.
    local tip=GameTooltip
    if tip and tip.IsOwned and tip:IsOwned(r) and tip:IsShown()
      and (not x or not old or x.item~=old.item or x.hyperlink~=old.hyperlink) then
      if x and x.item then V.Tooltip(r,x.item,x.hyperlink) else V.HideTip(r) end
    end
    if x then
      paintTitle(r)
      r.title:SetText(x[1])
      r.note:SetText(x[2] or "")
      local w=x[6] and 419 or x[4] and 559 or 690
      r.title:SetWidth(w)
      r.note:SetWidth(w)
      show(r.action,x[4])
      show(r.extra,x[6])
      r.action:SetText(x[3] or "")
      r.extra:SetText(x[5] or "")
      r.action:SetScript("OnClick",x[4])
      r.extra:SetScript("OnClick",x[6])
      r:SetScript("OnClick",function(self,...)
        if x.item and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick then
          local _,_,raw=S.SafeCall(C_Item and C_Item.GetItemInfo or GetItemInfo,x.item)
          local link=x.hyperlink or S.SafeStr(raw)
          if link and HandleModifiedItemClick(link) then return end
        end
        local click=x.link or x[4]
        if click then click(self,...) end
      end)
    end
  end
end
local function page(dir)
  local cur=entry()
  cur.page=(cur.page or 1)+dir
  paintRows()
end
local function buildBody(parent)
  local f=at(CreateFrame("Frame",nil,parent),parent,20,64,720,598)
  V.body=f
  block(f,0,0,720,99,.115,.145,.16)
  f.art=at(f:CreateTexture(nil,"BORDER"),f,456,0,264,99)
  f.art:SetTexture("Interface\\AddOns\\ForeverLevelAI\\Media\\ZulFarrak")
  block(f,0,0,3,99,.71,.86,.49)
  f.heading=text(f,18,11,680,27,19,"","value","bold")
  f.summary=text(f,18,40,684,23,12,"","label")
  f.hint=text(f,18,65,688,24,12,"","accent")
  f.rows={}
  for i=1,7 do
    local r=at(CreateFrame("Button",nil,f),f,0,111+(i-1)*62,720,60)
    r:EnableMouse(true)
    r:RegisterForClicks("LeftButtonUp")
    block(r,0,0,720,60,.09,.11,.13,.78)
    r.title=text(r,12,5,410,24,14,"","value","semibold")
    r.note=text(r,12,30,410,22,12,"","label")
    r.action=button(r,583,14,127,30," ")
    r.extra=button(r,448,14,127,30," ")
    r:SetScript("OnEnter",function(b)
      paintTitle(b,true)
      if b.data then V.Tooltip(b,b.data.item,b.data.hyperlink) end
    end)
    r:SetScript("OnLeave",function(b) paintTitle(b) V.HideTip(b) end)
    f.rows[i]=r
  end
  if f.EnableMouseWheel then f:EnableMouseWheel(true) end
  f:SetScript("OnMouseWheel",function(_,d) page(d>0 and -1 or 1) end)
  f.prev=button(f,558,557,45,30,"<",function() page(-1) end)
  f.page=text(f,604,557,65,30,12,"")
  f.page:SetJustifyH("CENTER")
  f.next=button(f,671,557,45,30,">",function() page(1) end)
  f.primary=button(f,0,557,180,30," ")
  f.secondary=button(f,190,557,174,30," ")
  f.other=button(f,374,557,170,30," ")
  f:Hide()
end
local dialog
function V.Release()
  if dialog then dialog.box:ClearFocus() dialog:Hide() dialog.apply=nil end
end
function V.Ask(title,value,apply,raw)
  local d=dialog
  if not d then
    d=CreateFrame("Frame",nil,UIParent,"BackdropTemplate")
    dialog=d
    V.dialog=d
    d:SetSize(392,144)
    d:SetFrameStrata("FULLSCREEN_DIALOG")
    d:EnableMouse(true)
    Skin.Panel(d,"window")
    block(d,2,2,388,140,.115,.126,.15,.98)
    d.title=text(d,18,10,358,30,14,"","value","bold")
    d.box=at(Skin.Input(d,356,30,""),d,18,49)
    local function submit()
      -- The extra parentheses drop gsub's count: strtrim would take that number as the characters to trim.
      local str=strtrim(((d.box:GetText() or ""):gsub("[|%c]","")))
      local n=tonumber(str)
      if d.raw and str~="" and #str<=120 or not d.raw and str:match("^%d+$") and n and n>=1 and n<=999999999 then
        local fn=d.apply
        V.Release()
        fn(d.raw and str or n)
      else d.title:SetText(T("Revisa el valor","Check the value")) end
    end
    d.box:SetScript("OnEnterPressed",submit)
    d.box:SetScript("OnEscapePressed",V.Release)
    button(d,18,95,172,30,T("Cancelar","Cancel"),V.Release)
    button(d,202,95,172,30,T("Aceptar","Accept"),submit)
    d:Hide()
  end
  d:ClearAllPoints()
  d:SetPoint("CENTER",ns.Shell:IsShown() and ns.Shell.frame or UIParent,"CENTER",0,0)
  d.raw,d.apply=raw,apply
  d.title:SetText(title)
  d.box:SetText(tostring(value or ""))
  d:Show()
  d.box:SetFocus()
  if d.box.HighlightText then d.box:HighlightText() end
end
local function flag(parent,x,y,w,h)
  local b=at(CreateFrame("Button",nil,parent),parent,x,y,w,h)
  b.tex=b:CreateTexture(nil,"ARTWORK")
  b:EnableMouse(true)
  b:RegisterForClicks("LeftButtonUp")
  b.tex:SetAllPoints(b)
  b:SetScript("OnClick",function()
    if not G.Find(prefs().dungeon) then V.Go("dungeons","select")
    else V.Go("dungeons","faction") end
  end)
  return b
end
local function tabs()
  V.tabs={
    route={{T("Ahora","Now"),"dashboard"},{T("Pasos","Steps"),"route","steps"},
      {T("Estrategia","Strategy"),"route","weights"},{T("Evitar","Avoid"),"route","avoid"},
      {T("Historial","History"),"route","history"},{T("Cadenas","Chains"),"chains"},{T("Crónica","Stats"),"chronicle"}},
    gear={{T("Equipo","Gear"),"gear"},{T("Talentos","Talents"),"gear","profiles"},{T("Clase","Class"),"classes"},{T("Recientes","Recent"),"gear","recent"}},
    dungeons={{T("Preparar","Prepare"),"dungeons","prep"},{T("Recogida","Pick up"),"dungeons","pickup"},
      {T("Misiones","Quests"),"dungeons","missions"},{T("Objetivos","Goals"),"dungeons","goals"},
      {T("Entregas","Turn in"),"dungeons","turnin"},{T("Mapa","Map"),"dungeons","map"},
      {T("Botín","Loot"),"dungeons","loot"},{T("Índice","Index"),"dungeons","select"}},
    professions={{T("Recetas","Recipes"),"professions"},{T("Producción","Production"),"professions","orders"},
      {T("Materiales","Materials"),"professions","materials"},{T("Listas","Lists"),"professions","lists"},
      {T("Subasta","Auction"),"economy","auction"},{T("Economía","Economy"),"economy"}},
    settings={{T("General","General"),"settings"},{T("Módulos","Modules"),"settings","modules"},
      {T("Sincronización","Sync"),"coach"},{T("Precios","Prices"),"settings","prices"}},
    hud={{T("Isla","Island"),"hud"},{T("Listado","List"),"hud","list"}},
  }
end
local function goTab(def)
  if def[3]=="prices" and V.Enabled("economy") then ns.UI.OpenPrices() return end
  if def[2]=="route" then ns.Shell:SelectSection("route",{routeTab=def[3]})
  else V.Go(def[2],def[3],def[4]) end
end
function V.Fit(frame)
  if not V.live then return end
  local w,h=UIParent:GetWidth(),UIParent:GetHeight()
  if w>16 and h>16 then frame:SetScale(math.min(1,(w-16)/980,(h-16)/724)) end
  return true
end
function V.Build(shell)
  local db=prefs()
  if db.classic then return end
  local frame=shell.frame
  tabs()
  local rail=at(CreateFrame("Frame",nil,frame),frame,1,1,218,722)
  V.rail=rail
  block(rail,0,0,218,722,.093,.106,.12)
  block(rail,217,0,1,722,.23,.26,.28)
  local logo=at(rail:CreateTexture(nil,"ARTWORK"),rail,17,15,44,44)
  logo:SetTexture("Interface\\AddOns\\ForeverLevelAI\\Media\\Forgeward")
  text(rail,68,16,130,28,21,"Forgeward","value","bold")
  text(rail,68,43,144,16,11,"WoW Forever","label")
  local edit=at(Skin.Input(rail,184,30,T("Buscar    Ctrl K","Search    Ctrl K")),rail,16,82)
  edit:EnableMouse(true)
  edit:SetScript("OnEscapePressed",function() shell:CloseOmnibox() end)
  edit:SetScript("OnEnterPressed",function(b)
    local results=shell:QueryOmnibox(b:GetText())
    b:ClearFocus()
    if #results==1 then shell:SelectOmniboxResult(1) else shell:SelectSection("search") end
  end)
  edit:HookScript("OnEditFocusLost",function() shell._omniboxOpen=false end)
  local defs={
    {"route",T("Ruta","Route"),"route","dashboard"},
    {"gear",T("Personaje","Character"),"gear","gear"},
    {"dungeons",T("Mazmorras","Dungeons"),"dungeons","dungeons","prep"},
    {"professions",T("Oficios","Professions"),"professions","professions"},
    {"collectibles",T("Explorar","Explore"),"collectibles","collectibles"},
    {"hud",T("Editar HUD","Edit HUD"),"chains","hud"},
    {"settings",T("Ajustes","Settings"),"economy","settings"}}
  V.menu={}
  for i,d in ipairs(defs) do
    local y=i<6 and 139+(i-1)*54 or 488+(i-6)*50
    V.menu[d[1]]=menu(rail,12,y,193,46,d[2],function()
      if d[1]=="professions" and not V.Enabled("professions") and V.Enabled("economy") then V.Go("economy")
      elseif d[1]=="dungeons" and G.Inside() then
        local current=G.Current()
        V.Go("dungeons",current and "prep" or "select",nil,current and current.key)
      else V.Go(d[4],d[5]) end
    end,false,i-1)
  end
  V.quick=button(rail,16,430,184,32," ")
  V.dot=text(rail,186,547,20,26,17,"•","accent")
  block(rail,16,599,184,1,.23,.26,.28)
  V.small=flag(rail,18,617,35,54)
  V.char=text(rail,63,614,141,25,14,"","value","bold")
  V.level=text(rail,63,642,141,22,12,"","label")
  V.xp=block(rail,18,679,181,4,.46,.68,.88)
  V.xpLabel=text(rail,18,688,185,20,11,"","muted")
  V.bar=at(CreateFrame("Frame",nil,shell.content),shell.content,20,21,720,39)
  V.buttons={}
  for i=1,8 do V.buttons[i]=menu(V.bar,(i-1)*90,0,89,38,"",nil,true) end
  buildBody(shell.content)
  V.big=flag(V.body,12,3,60,92)
  local home=shell.details and shell.details.home.frames[2]
  if home then
    V.home=flag(home,11,16,74,112)
    home.compass:Hide()
  end
  V.big:SetFrameLevel(V.body:GetFrameLevel()+3)
  shell.rail:Hide()
  shell.sub:Hide()
  shell.omniboxEdit=edit
  _G.FLAI_ShellOmnibox=edit
  frame:SetSize(980,724)
  at(shell.content,frame,220,44)
  at(shell.header,shell.content,0,-44)
  V.live=true
  shell.settingsBtn:SetText(T("Ajustes","Settings"))
  shell.settingsBtn:SetScript("OnClick",function() V.Go("settings") end)
  V.Fit(frame)
  V.ApplyCombat()
end
-- Cards and views that belong to a tab with another name, by section.
local tabAlias={
  professions={order="orders",manage="orders",material="materials",removeList="lists"},
  dungeons={bossLoot="loot",zulFarrak="loot",faction="missions",questPrep="missions",boss="goals"},
}
-- The one tab to light: the view's own, else the section's tab with no view of its own, else its first.
local function currentTab(tabs,section,kind)
  local found
  for i,d in ipairs(tabs) do
    if d[2]==section then
      if d[3]==kind then return i end
      if not d[3] or not found then found=i end
    end
  end
  return found
end
function V.Chrome(shell,vm,p)
  local s=vm.section
  local group=sections[s] or s
  local side=G.Faction()
  local texture=side=="Alliance" and "Alianza" or side=="Horde" and "Horda" or "Compass"
  for _,b in ipairs({V.small,V.big}) do b.tex:SetTexture("Interface\\AddOns\\ForeverLevelAI\\Media\\"..texture) end
  local large=vm.custom and vm.banner and not prefs().compact
  if V.home then
    local featured=s=="dashboard" and not prefs().compact
    V.home.tex:SetTexture("Interface\\AddOns\\ForeverLevelAI\\Media\\"..texture)
    show(V.home,featured)
    show(shell.details.home.frames[2].compass,not featured)
    show(V.small,not large and not featured)
  else show(V.small,not large) end
  show(V.big,large)
  V.char:SetText(S.SafeStr(read(UnitName,"player")) or "Forgeward")
  V.level:SetText(T("Nivel ","Level ")..(S.SafeNum(read(UnitLevel,"player")) or "?"))
  local xp,m=S.SafeNum(read(UnitXP,"player")),S.SafeNum(read(UnitXPMax,"player"))
  V.xp:SetWidth(xp and m and m>0 and math.max(1,181*math.min(1,xp/m)) or 1)
  V.xpLabel:SetText(xp and m and m>0 and (m-xp).." XP" or "")
  show(V.dot,V.Enabled("companion") and shell:HasUnreadAdvice())
  for k,b in pairs(V.menu) do
    local visible=V.Enabled(k) or k=="professions" and V.Enabled("economy")
    show(b,visible)
    if k=="professions" then
      b.title:SetText(V.Enabled(k) and T("Oficios","Professions") or T("Economía","Economy"))
    end
    b:Select(k==group)
  end
  local tabs=V.tabs[group] or {}
  local kind=p.cardKind
  if s=="route" then kind=shell._routeTab end
  if s=="dungeons" and (not kind or kind=="dungeon" or kind:match("^view:")) then kind="select" end
  local current=currentTab(tabs,s,tabAlias[s] and tabAlias[s][kind] or kind)
  for i,b in ipairs(V.buttons) do
    local d=tabs[i]
    show(b,d)
    if d then
      local w=720/#tabs
      at(b,V.bar,(i-1)*w,0,w-1,38)
      b.title:SetWidth(w-11)
      b.mark:SetWidth(w-1)
      b.fill:SetWidth(w-1)
      b.title:SetText(d[1])
      b:SetScript("OnClick",function() goTab(d) end)
      b:Select(i==current)
    end
  end
  local q=V.quick
  if s=="dungeons" and p.cardKind=="bossLoot" then
    q:SetText(T("Misiones del jefe","Boss quests"))
    q:SetScript("OnClick",function() V.Go("dungeons","boss",p.cardId) end)
  elseif s=="dungeons" and p.cardKind~="select" then
    q:SetText(T("Cambiar mazmorra","Change dungeon"))
    q:SetScript("OnClick",function() V.Go("dungeons","select") end)
  elseif s=="dungeons" and p.cardKind=="select" and G.Find(prefs().dungeon) then
    q:SetText(T("Volver al plan","Resume plan"))
    q:SetScript("OnClick",function() V.Go("dungeons","prep") end)
  elseif s=="professions" and vm.recipeBook then
    q:SetText(T("Ver producción","View production"))
    q:SetScript("OnClick",function() V.Go("professions","orders") end)
  elseif ns.Journey and ns.Journey.active and p.cardKind~="journey" then
    q:SetText(T("Ver recorrido","View journey"))
    q:SetScript("OnClick",ns.Journey.View)
  elseif ns.UI.Arrow:GetGuide() and not ns.Journey.active and p.cardKind~="journey" then
    local guide=ns.UI.Arrow:GetGuide()
    local here=ns.Journey.Position()
    if not here or here.mapId~=guide.point.mapId then
      q:SetText(T("Cómo llegar","Directions"))
      q:SetScript("OnClick",ns.Journey.View)
    else
      q:SetText(T("Retomar ruta","Resume route"))
      q:SetScript("OnClick",function() ns.UI.Arrow:EndGuide() V.Refresh() end)
    end
  elseif ns.UI.Arrow:GetGuide() then
    q:SetText(T("Retomar ruta","Resume route"))
    q:SetScript("OnClick",function() ns.UI.Arrow:EndGuide() V.Refresh() end)
  elseif group=="professions" then
    q:SetText(T("Lista de la compra","Shopping list"))
    q:SetScript("OnClick",function() V.Go("professions","materials") end)
  else
    q:SetText(T("Preparar mazmorra","Prepare dungeon"))
    q:SetScript("OnClick",function() V.Go("dungeons","select") end)
  end
  show(V.body,vm.custom)
  if not vm.custom then V.body.vm=nil end
end
function V.Custom(shell,vm,p,comp)
  local name=vm.section.."/"..(p.cardKind or "")
  local fn=V.views[name]
  if not fn then return false end
  vm.rows,vm.custom={},true
  fn(vm,p,comp)
  local f=V.body
  f.vm=vm
  local large=vm.banner and not prefs().compact
  local artwork=vm.banner and vm.prep and vm.prep.dungeon and vm.prep.dungeon.key=="zf"
  show(f.art,artwork)
  for i,field in ipairs({f.heading,f.summary,f.hint}) do
    local x=large and 88 or 18
    at(field,f,x,({11,40,65})[i],(artwork and 493 or 702)-x,i==1 and 27 or 23)
    if field.SetWordWrap then field:SetWordWrap(false) end
  end
  f.heading:SetText(vm.heading or vm.title)
  f.summary:SetText(vm.summary or "")
  f.hint:SetText(vm.hint or "")
  for i,b in ipairs({f.primary,f.secondary,f.other}) do
    local a=vm.actions and vm.actions[i]
    show(b,a)
    if a then b:SetText(a[1]) b:SetScript("OnClick",a[2]) end
  end
  shell.genericCard:Hide()
  shell.routeGroup:Hide()
  shell.clipboardEdit:Hide()
  shell.importBtn:Hide()
  shell.exportBtn:Hide()
  shell.contentTitle:SetText(vm.title)
  shell.contentSubtitle:SetText(vm.caption or "Forgeward")
  shell.backBtn:SetEnabled(ns.Nav:CanGoBack())
  shell.fwdBtn:SetEnabled(ns.Nav:CanGoForward())
  V.Chrome(shell,vm,p)
  paintRows()
  return true
end
function V.Row(vm,...)
  local r={...}
  vm.rows[#vm.rows+1]=r
  return r
end
function V.Command(cmd)
  if cmd=="classic" or cmd=="clasico" or cmd=="v5" then
    prefs().classic=cmd~="v5"
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("Forgeward · /reload") end
    return true
  end
  if not V.live then return false end
  if cmd=="listas" or cmd=="lists" then V.Go("professions","lists")
  elseif cmd=="compras" or cmd=="shopping" then V.Go("professions","materials")
  elseif cmd=="zf" then V.Go("dungeons","prep",nil,"zf")
  elseif cmd=="mazmorras" or cmd=="dungeons" then V.Go("dungeons","select")
  elseif cmd=="ajustes" or cmd=="settings" then V.Go("settings")
  else return false end
  return true
end
