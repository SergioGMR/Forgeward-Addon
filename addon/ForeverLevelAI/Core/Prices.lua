-- Account prices are scoped by market. Discounted vendor offers are character-only.
local _, ns = ...
local S = ns.Sanitize
local P = { revision=0 }
ns.Prices = P

local function read(fn, ...)
  local ok, value = S.SafeCall(fn, ...)
  if ok and not S.IsSecret(value) then return value end
end

local function integer(x, max)
  x = S.SafeNum(x)
  if x and x > 0 and x <= max and x == math.floor(x) then return x end
end

local function tableAt(parent, key)
  if not S.SafeTable(parent[key]) then parent[key] = {} end
  return parent[key]
end

local modes = { localOnly=true, auto=true, Auctionator=true, ["Forever Flip"]=true, TSM=true }
function P.Settings()
  local db = tableAt(_G.ForeverLevelAIDB or {}, "prices")
  if not modes[S.SafeStr(db.mode)] then db.mode = "localOnly" end
  db.days = integer(db.days, 365) or 3
  return db
end

function P.Market()
  local region = integer(read(GetCurrentRegion), 65535)
  if not region then
    for _, name in ipairs({S.SafeStr(read(GetCurrentRegionName)) or "",
      S.SafeStr(read(GetCVar, "portal")) or "",
      S.SafeStr(read(C_CVar and C_CVar.GetCVar, "portal")) or ""}) do
      if name:match("^%a%a%a?$") then region = name:upper() break end
    end
  end
  local realm = S.SafeStr(read(GetRealmName))
  -- Forever can return a character surname in the second UnitFullName slot.
  -- Never treat that value as a server name or persist the complete GUID.
  if not realm or realm == "" then
    local server = integer(read(GetRealmID), 2147483647)
    if not server then
      local guid = S.SafeStr(read(UnitGUID, "player"))
      server = guid and integer(guid:match("^Player%-(%d+)%-"), 2147483647)
    end
    if server then realm = "realm-"..server end
  end
  local side = S.SafeStr(read(UnitFactionGroup, "player"))
  if region and realm and realm ~= "" and (side == "Alliance" or side == "Horde") then
    return table.concat({"Forever", region, realm, side}, "/")
  end
  return nil, not region and "REGION" or (not realm or realm == "") and "REALM" or "SIDE"
end

-- ItemKey dimensions must all match. Never promote a suffix to the base item.
function P.Key(item)
  local t = S.SafeTable(item)
  local raw = item
  if t then raw = t.itemID end
  local id = integer(raw, 2147483647)
  if not id then return end
  if not t then return tostring(id) end
  local parts = {id}
  for _, field in ipairs({"itemLevel","itemSuffix","battlePetSpeciesID"}) do
    local v = t[field]
    if S.IsSecret(v) then return end
    if v == nil then v = 0 end
    if v ~= 0 and not integer(v, 2147483647) then return end
    parts[#parts+1] = v
  end
  if parts[2]+parts[3]+parts[4] == 0 then return tostring(id) end
  return table.concat(parts, ":")
end

local function records(item, create)
  local market, key = P.Market(), P.Key(item)
  if not market or not key then return end
  local db = P.Settings()
  if create then return tableAt(tableAt(tableAt(db,"markets"), market), key) end
  local markets = S.SafeTable(db.markets)
  local list = markets and S.SafeTable(markets[market])
  return list and S.SafeTable(list[key])
end

local function save(item, source, copper, lots, supply)
  local now = integer(read(time), 1e11)
  if not now or not S.SafeNum(copper) or copper <= 0 or copper > 1e12 then return false end
  local rows = records(item, true)
  if not rows then return false end
  P.revision = P.revision + 1
  rows[source] = {price=copper, seen=now, lots=lots, supply=supply}
  if source=="AH" then
    local day=math.floor(now/86400)
    local history=tableAt(rows,"history")
    history[day]=math.min(history[day] or copper,copper)
    for k in pairs(history) do if k<day-29 then history[k]=nil end end
  end
  return true
end

function P.History(item)
  local rows=records(item)
  return rows and rows.history or {}
end

-- Only inspect this market when the settings panel opens, never on a route tick.
function P.LastAuction()
  local markets = S.SafeTable(P.Settings().markets)
  local entries = markets and S.SafeTable(markets[P.Market()])
  local now = integer(read(time), 1e11)
  if not entries or not now then return end
  local latest, key = 0
  for id, rows in pairs(entries) do
    local row = S.SafeTable(rows) and S.SafeTable(rows.AH)
    local seen = row and integer(row.seen, now)
    if seen and seen > latest and type(id) == "string" and id:match("^[%d:]+$") then
      latest, key = seen, id
    end
  end
  return key, key and latest
end

function P.Manual(item, copper)
  if copper == nil then
    local rows = records(item)
    if rows then rows.manual = nil P.revision = P.revision + 1 end
    return rows ~= nil
  end
  return save(item, "manual", integer(copper, 1e12))
end

function P.Vendor(item, row)
  if row.unlimited and _G.ForeverLevelAICharDB then
    P.revision = P.revision + 1
    tableAt(ForeverLevelAICharDB, "vendorPrices")[item] = row
  end
end

-- A stored scan counts only with the shape FullScan writes: rows, time and total.
function P.Scan(market)
  local scans=S.SafeTable(P.Settings().scans)
  local scan=scans and market and S.SafeTable(scans[market])
  local seen=scan and integer(scan.seen,1e11)
  local rows=seen and S.SafeTable(scan.rows)
  if rows then return rows,seen,integer(scan.count,1e12) end
end

function P.Quote(item)
  local rows, db, now = records(item), P.Settings(), S.SafeNum(read(time))
  local vendors = S.SafeTable((_G.ForeverLevelAICharDB or {}).vendorPrices)
  local q = {}
  local function recent(row, source)
    row = S.SafeTable(row)
    local seen = row and S.SafeNum(row.seen)
    local price = row and S.SafeNum(row.price)
    if not price or price <= 0 or price > 1e12 or not now or not seen or seen > now then return end
    if now-seen > db.days*86400 then
      q.expired, q.expiredAt = source, seen
      return
    end
    return price, seen
  end
  if rows then
    for _, source in ipairs({"manual","AH"}) do
      local price, seen = recent(rows[source], source)
      if price then
        q.market, q.source, q.seen, q.age = price, source, seen, math.floor((now-seen)/86400)
        if source=="AH" then q.lots,q.supply=rows.AH.lots,rows.AH.supply end
        break
      end
    end
  end
  local market,key=P.Market(),P.Key(item)
  local scanned,at=P.Scan(market)
  local latest=scanned and key and S.SafeTable(scanned[key])
  if latest and q.source~="manual" and (not q.seen or at>q.seen) then
    local value,stamp=recent({price=latest.price,seen=at},"scan")
    if value then
      q.market,q.seen,q.age,q.source,q.supply=value,stamp,math.floor((now-stamp)/86400),"AH",integer(latest.count,1e12)
      q.lots,q.fullScan=nil,true
    end
  end
  q.vendor, q.vendorSeen = recent(vendors and vendors[item], "vendor")
  return q
end

-- Remember only the current result key while Blizzard's window is open.
local open, current, key
local events = CreateFrame("Frame")
for _, event in ipairs({"AUCTION_HOUSE_SHOW","AUCTION_HOUSE_CLOSED","COMMODITY_SEARCH_RESULTS_UPDATED",
  "ITEM_SEARCH_RESULTS_UPDATED","COMMODITY_SEARCH_RESULTS_ADDED","ITEM_SEARCH_RESULTS_ADDED",
  "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"}) do
  pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, item)
  current, key = nil, nil
  if event == "AUCTION_HOUSE_SHOW" then open = P.Market()
  elseif event == "AUCTION_HOUSE_CLOSED" then open = nil
  elseif open and event ~= "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
    if event:find("^ITEM_") then item = S.SafeTable(item) else item = integer(item, 2147483647) end
    current, key = item, P.Key(item)
  end
end)

function P.Current()
  if open and open == P.Market() and key and key == P.Key(current) then return current, key end
end

function P.IsAuctionOpen()
  return open ~= nil
end

function P.Capture(expected)
  local item, actual = P.Current()
  local api = S.SafeTable(_G.C_AuctionHouse)
  if not api or not item or expected ~= actual then return false end
  local commodity = type(item) == "number"
  local kind = commodity and "Commodity" or "Item"
  if not S.SafeBool(read(api["HasFull"..kind.."SearchResults"], item)) then return false end
  local count = integer(read(api["GetNum"..kind.."SearchResults"], item), 10000)
  if not count then return false end
  local best,lots,supply=nil,{},0
  for i=1,count do
    local r = S.SafeTable(read(api["Get"..kind.."SearchResultInfo"], item, i))
    local qty = r and integer(r.quantity, 1e9)
    if not qty or (not commodity and P.Key(r.itemKey) ~= actual) then return false end
    local amount = r[commodity and "unitPrice" or "buyoutAmount"]
    if S.IsSecret(amount) then return false end
    if commodity or amount ~= nil then
      if not integer(amount, 1e12) then return false end
      local unit = commodity and amount or amount / qty
      lots[#lots+1]={size=commodity and 1 or qty,available=commodity and qty or 1,price=amount}
      supply=supply+qty
      if not best or unit < best then best = unit end
    end
  end
  if not best or item ~= P.Current() then return false end
  table.sort(lots,function(a,b)
    if a.price/a.size==b.price/b.size then return a.size<b.size end
    return a.price/a.size<b.price/b.size
  end)
  return save(item, "AH", best,lots,supply)
end
