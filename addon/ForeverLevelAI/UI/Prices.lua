local _, ns = ...
local P, Skin = ns.Prices, ns.UI.Skin
local function label(k) return ns.L["PRICE_"..k] end
local modes = {"localOnly","auto","Auctionator","Forever Flip","TSM"}
-- The stored keys of a price are not words for the player. Any other source is the name of an add-on.
local sourceWords = {AH="PRICE_AH_SOURCE",scan="PRICE_AH_SOURCE",manual="PRICE_MANUAL",vendor="CRAFT_SHOP"}
local panel

function ns.UI.PriceSource(key)
  return sourceWords[key] and ns.L[sourceWords[key]] or key
end

-- Keep acquisition quotes distinct from the proceeds of selling to an NPC.
function ns.UI.UnitPrice(q)
  if not q.buy then return end
  local seen = q.shop and q.vendorSeen or q.seen
  local stamp = seen and date and date("%d/%m/%Y %H:%M",seen) or
    (not q.shop and q.age and (q.age.." d")) or label("UNDATED")
  local source = q.shop and (q.vendorProvider or ns.L.CRAFT_SHOP) or q.source
  local texture
  if not q.shop and source == "manual" then
    source, texture = ns.UI.PriceSource(source), "INV_Scroll_03"
  elseif (q.shop and not q.vendorProvider) or source == "AH" then
    source, texture = label("OBSERVED").." · "..ns.UI.PriceSource(source), "INV_Misc_Coin_01"
  else
    source, texture = label("ESTIMATE").." · "..source, "INV_Misc_Spyglass_03"
  end
  return source.." · "..ns.UI.Details.Coin(q.buy).." · "..stamp, texture
end

local function build()
  local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  f:SetSize(464, 490)
  f:SetPoint("CENTER")
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  f:EnableMouse(true)
  Skin.Panel(f, "window")
  local background = f:CreateTexture(nil, "BACKGROUND")
  background:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -6)
  background:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 6)
  background:SetColorTexture(0.08,0.09,0.11,1)
  if f.SetBackdropColor then f:SetBackdropColor(0.08,0.09,0.11,1) end
  local function at(widget, x, y)
    widget:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
    return widget
  end
  local function text(y, value, size)
    local t = at(Skin.Text(f, size or 12, "regular", "text"), 18, y)
    t:SetWidth(428)
    t:SetJustifyH("LEFT")
    t:SetText(value)
    return t
  end
  local function button(x,y,w,title,click)
    local b = at(Skin.Button(f,title,w,26,"secondary"),x,y)
    b:SetScript("OnClick",click)
    return b
  end
  text(18,label("SETTINGS").." / "..label("TITLE"),15)
  button(342,12,104,label("CLOSE"),function() f:Hide() end)
  local market = text(49,"")
  text(76,label("HINT"))
  local item = at(Skin.Input(f,180,26,label("ITEM")),18,116)
  local copper = at(Skin.Input(f,125,26,label("COPPER")),205,116)
  local status = text(222,"")
  status:SetPoint("TOPLEFT", f, "TOPLEFT", 42, -222)
  status:SetWidth(404)
  local icon = at(f:CreateTexture(nil,"ARTWORK"),18,221)
  icon:SetSize(16,16)
  local last = text(340,"")
  local function recent()
    local key, seen = P.LastAuction()
    local info = key and ("#"..key.." · "..(date and date("%d/%m/%Y %H:%M",seen) or tostring(seen))) or label("EMPTY")
    last:SetText(label("LAST").." · "..info)
    return key
  end
  local db = P.Settings()
  local mode, undated, days
  local function selected()
    local raw = item:GetText()
    if raw:match("^%d+$") then return tonumber(raw) end
    local id,level,suffix,pet = raw:match("^(%d+):(%d+):(%d+):(%d+)$")
    if id then return {itemID=tonumber(id),itemLevel=tonumber(level),itemSuffix=tonumber(suffix),battlePetSpeciesID=tonumber(pet)} end
  end
  local function refresh(ok)
    local shell = ns.UI.Shell
    if ok and shell:IsShown() then shell:RenderSection(shell._activeSection,shell._activeParams,true) end
    mode:SetText(db.mode=="localOnly" and label("MODE") or db.mode=="auto" and label("AUTO") or db.mode)
    undated:SetText(db.undated and label("ALLOW") or label("NO"))
    local location, missing = P.Market()
    market:SetText(location or label("MARKET").." · "..label(missing))
    days:SetText(tostring(db.days))
    icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    if ok == false then status:SetText(label("FAIL")) return end
    local id = selected()
    local q = id and ns.Crafting.Market()(id) or {}
    local info, texture = ns.UI.UnitPrice(q)
    if texture then icon:SetTexture("Interface\\Icons\\"..texture) end
    info = info or label("EMPTY")
    if q.fallback then info = q.fallback .. " → " .. info end
    if q.expired then info = info.." · "..label("EXPIRED").." ("..ns.UI.PriceSource(q.expired)..")" end
    status:SetText(info)
  end
  button(338,116,108,label("CHECK"),function() refresh() end)
  button(18,151,210,label("SAVE"),function()
    local raw = copper:GetText()
    refresh(raw:match("^%d+$") ~= nil and P.Manual(selected(),tonumber(raw)))
  end)
  button(236,151,210,label("UNDO"),function() refresh(P.Manual(selected(),nil)) end)
  button(18,185,428,label("AH"),function()
    local saved = P.Capture(item:GetText())
    if saved then recent() end
    refresh(saved)
  end)
  mode = button(18,260,210,"",function()
    for i,name in ipairs(modes) do
      if db.mode == name then db.mode = modes[i % #modes + 1] break end
    end
    refresh(true)
  end)
  undated = button(236,260,210,"",function() db.undated = not db.undated refresh(true) end)
  text(304,label("DAYS"))
  days = at(Skin.Input(f,46,26,"3"),112,297)
  button(164,297,86,label("APPLY"),function()
    local n = tonumber(days:GetText())
    if not n or n < 1 or n > 365 or n ~= math.floor(n) then refresh(false) return end
    db.days = n
    refresh(true)
  end)
  f.localOnly = button(258,297,188,label("LOCAL"),function()
    db.mode = "localOnly"
    refresh(true)
  end)
  local catalog, rares = ns.Catalog, ns.RareCoverage
  local books = 0
  for _ in pairs(catalog.books) do books = books + 1 end
  text(371,label("REFERENCE").." · "..catalog.reviewed,14)
  text(397,"Forever "..catalog.version.." · "..catalog.compendium.version)
  text(418,catalog.gear.source.." · Polestar")
  text(439,string.format(label("COUNTS"),catalog.compendium.count,books,catalog.gear.count))
  text(460,string.format(label("RARES"),rares.creatures,rares.ranked,rares.points))
  function f:Open()
    local _,key = P.Current()
    local previous = recent()
    item:SetText(key or (not P.IsAuctionOpen() and previous) or "")
    copper:SetText("")
    refresh()
    self:Show()
  end
  return f
end

function ns.UI.OpenPrices()
  panel = panel or build()
  panel:Open()
  return panel
end
