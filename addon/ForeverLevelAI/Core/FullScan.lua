-- A single, explicit request. No background searches, bidding or purchases.
local _,ns=...
local S,P=ns.Sanitize,ns.Prices
local F={state="closed"}
ns.FullScan=F
local function read(fn,...)
  local ok,value=S.SafeCall(fn,...)
  if ok then return S.Public(value) end
end
local function valid(n)
  n=S.SafeNum(n)
  return n and n>0 and n%1==0 and n<=1e12 and n or nil
end
local function status(state)
  F.state=state
  if F.changed then F.changed() end
end
function F.Cancel(reason)
  local j=F.job
  F.reason=type(reason)=="string" and reason or "cancel"
  F.progress=j and {read=j.index,count=j.count,missing=j.missing,fields=j.fields} or nil
  F.job=nil
  status(P.IsAuctionOpen() and "interrupted" or "closed")
end
function F.Available()
  if not P.IsAuctionOpen() or not P.Market() then return "closed" end
  if F.job then return F.state end
  local api=_G.C_AuctionHouse
  if not api or not api.ReplicateItems or not api.GetNumReplicateItems or not api.GetReplicateItemInfo
    or not api.GetReplicateItemLink or not C_Timer or not C_Timer.After then return "unsupported" end
  local db=P.Settings()
  local last=S.SafeNum(db.lastRequest)
  local elapsed=last and time()-last
  if elapsed and elapsed<900 and elapsed>=0 then return "wait",900-elapsed end
  if api.IsThrottledMessageSystemReady and not S.SafeBool(read(api.IsThrottledMessageSystemReady)) then return "wait" end
  return "ready"
end
function F.Start()
  if F.job or F.Available()~="ready" or InCombatLockdown and InCombatLockdown() then return false end
  local j={market=P.Market(),rows={},index=0,requested={},started=GetTime(),pending={},missing=0,skipped=0,
    fields={id=0,qty=0,buyout=0,link=0},reasons={},classes={}}
  F.reason,F.progress=nil,nil
  F.job=j
  status("request")
  local ok,v=S.SafeCall(C_AuctionHouse.ReplicateItems)
  if not ok or S.Public(v)==false then F.Cancel("refused") return false end
  P.Settings().lastRequest=time()
  C_Timer.After(90,function() if F.job==j and not j.count then F.Cancel("timeout") end end)
  return true
end
-- The first event can precede both the full list and some item descriptions.
-- Read each priced row once. A second pass visits only unresolved indices.
local function itemKey(id,link)
  local text=link and link:match("item:([^|]+)")
  if not text then return end
  local fields={}
  for part in (text..":"):gmatch("([^:]*):") do fields[#fields+1]=part end
  if tonumber(fields[1])~=id then return end
  local suffix=tonumber(fields[7]) or 0
  local bonuses=tonumber(fields[13]) or 0
  if bonuses>0 then
    if #fields<13+bonuses then return end
    return tostring(id)..":variant:"..suffix..":"..table.concat(fields,":",13)
  end
  if suffix~=0 then return table.concat({id,0,suffix,0},":") end
  return tostring(id)
end
-- These categories have no random equipment suffix. Never infer the variant of
-- a weapon, armor, pet or unknown item from the base ID.
local plain={[0]=true,[5]=true,[6]=true,[7]=true,[9]=true,[12]=true}
-- The client can leave a cold item's description unanswered. Retry only
-- that local item-data request after a stall, never the auction query.
local function requestLink(j,id)
  if not (C_Item and C_Item.RequestLoadItemDataByID) then return end
  local now=GetTime()
  local prior=j.requested[id]
  if prior then
    if not j.round or now-j.lastProgress<6 or now-prior.at<12 or prior.calls>=3 or j.retriesLeft<=0 then return end
    if C_Item.IsItemDataCachedByID and S.SafeBool(read(C_Item.IsItemDataCachedByID,id)) then return end
    j.retriesLeft=j.retriesLeft-1
  end
  j.requested[id]={at=now,calls=prior and prior.calls+1 or 1}
  S.SafeCall(C_Item.RequestLoadItemDataByID,id)
end
local function lookup(j,api,i)
  local info={pcall(api.GetReplicateItemInfo,i)}
  if not info[1] then return "error" end
  local count,amount,id=valid(info[4]),S.SafeNum(info[11]),valid(info[18])
  if not id then return "id" end
  -- The API can omit the buyout for bids. Do not equate an unreadable
  -- value with a bid. Require a fully loaded row and a positive bid.
  local complete=S.SafeBool(info[19])
  local bidOnly=complete and not S.IsSecret(info[11]) and info[11]==nil and (valid(info[9]) or valid(info[12]))
  if amount==0 or bidOnly then j.skipped=j.skipped+1 return "ok" end
  if not count then return "qty" end
  if not amount or amount<0 or amount>1e12 or amount%1~=0 then return "buyout" end
  if C_Item and C_Item.DoesItemExistByID and S.SafeBool(read(C_Item.DoesItemExistByID,id))==false then
    j.skipped=j.skipped+1
    return "ok"
  end
  local link=S.SafeStr(read(api.GetReplicateItemLink,i))
  local key=itemKey(id,link)
  if link and link~="" and not key then return "invalid" end
  if not key then
    local class=j.classes[id]
    local instant=C_Item and C_Item.GetItemInfoInstant or _G.GetItemInfoInstant
    if not class and instant then
      local item={pcall(instant,id)}
      if item[1] and valid(item[2])==id then
        class=S.SafeNum(item[7])
        j.classes[id]=class
      end
    end
    if plain[class] then key=tostring(id)
    else
      requestLink(j,id)
      return "link"
    end
  end
  local x=j.rows[key] or {count=0,price=amount/count}
  x.count,x.price=x.count+count,math.min(x.price,amount/count)
  j.rows[key]=x
  return "ok"
end
local function readRow(j,api,i)
  local result=lookup(j,api,i)
  local prev=j.reasons[i]
  if prev then j.fields[prev]=j.fields[prev]-1 j.reasons[i]=nil end
  if j.fields[result] then
    j.fields[result]=j.fields[result]+1
    j.reasons[i]=result
    return "later"
  end
  return result
end
local batch
local function schedule(j,delay)
  if j.queued or F.job~=j then return end
  j.queued=true
  C_Timer.After(delay,function()
    if F.job~=j then return end
    j.queued=nil
    if not pcall(batch,j) and F.job==j then F.Cancel("error") end
  end)
end
batch=function(j)
  if F.job~=j then return end
  local api=_G.C_AuctionHouse
  local now=GetTime()
  if not P.IsAuctionOpen() or j.market~=P.Market() or not api then F.Cancel("closed") return end
  if InCombatLockdown and InCombatLockdown() then F.Cancel("combat") return end
  if now-j.started>900 then F.Cancel("timeout") return end
  local total=S.SafeNum(read(api.GetNumReplicateItems))
  if not total or total<0 or total%1~=0 or total>1000000 then F.Cancel("invalid") return end
  if total==0 and not j.count then
    if now-j.firstEvent>=15 then F.Cancel("empty") else schedule(j,.4) end
    return
  end
  if j.count and total<j.count then F.Cancel("changed") return end
  if total~=j.count then
    j.count,j.quiet,j.lastProgress=total,nil,now
  end
  local budget=150
  j.retriesLeft=6
  while budget>0 and j.index<total do
    local result=readRow(j,api,j.index)
    if result=="later" then
      j.pending[#j.pending+1]=j.index
      j.missing=j.missing+1
    elseif result~="ok" then F.Cancel(result) return end
    j.index=j.index+1
    budget=budget-1
    j.lastProgress=now
  end
  if j.index<total then status("processing") schedule(j,.02) return end
  if j.missing>0 then
    if now-j.lastProgress>45 then F.Cancel("partial") return end
    local round=j.round
    if not round then
      round={cursor=1,left=j.pending}
      j.round,j.pending=round,{}
    end
    while budget>0 and round.cursor<=#round.left do
      local i=round.left[round.cursor]
      local result=readRow(j,api,i)
      if result=="ok" then j.missing=j.missing-1 j.lastProgress=now
      elseif result=="later" then j.pending[#j.pending+1]=i
      else F.Cancel(result) return end
      round.cursor=round.cursor+1
      budget=budget-1
    end
    if round.cursor>#round.left then j.round=nil end
    status("processing")
    schedule(j,j.round and .02 or .35)
    return
  end
  if not j.quiet then
    j.quiet=now
    status("processing")
    schedule(j,2)
    return
  end
  if now-j.quiet<2 then schedule(j,.25) return end
  if not next(j.rows) then F.Cancel("empty") return end
  local settings=P.Settings()
  settings.scans=S.SafeTable(settings.scans) or {}
  settings.scans[j.market]={seen=time(),count=j.count,rows=j.rows,skipped=j.skipped}
  P.revision=P.revision+1
  F.progress={read=j.index,count=j.count,missing=0}
  F.job=nil
  status("done")
end
function F.Read()
  local j=F.job
  if not j then return end
  j.quiet=nil
  if j.firstEvent then return end
  j.firstEvent=GetTime()
  if not pcall(batch,j) and F.job==j then F.Cancel("error") end
end
local watch=CreateFrame("Frame")
for _,e in ipairs({"REPLICATE_ITEM_LIST_UPDATE","AUCTION_HOUSE_CLOSED","AUCTION_HOUSE_SHOW"}) do
  pcall(watch.RegisterEvent,watch,e)
end
watch:SetScript("OnEvent",function(_,event)
  if event=="REPLICATE_ITEM_LIST_UPDATE" then F.Read()
  elseif event=="AUCTION_HOUSE_CLOSED" then F.job=nil status("closed")
  elseif not F.job then status("ready") end
end)
