-- Production orders belong to the character. Prices and stock never become saved totals.
local _, ns = ...
local S, C = ns.Sanitize, ns.Crafting
local P = {}
ns.Production = P
local function int(n)
  n = S.SafeNum(n)
  if n and n > 0 and n <= 999999999 and n == math.floor(n) then return n end
end
local function copy(t)
  if type(t) ~= "table" then return t end
  local result = {}
  for k,v in pairs(t) do result[k] = copy(v) end
  return result
end
local function nextList(db, name)
  db.serial = db.serial + 1
  local list = {id=db.serial, name=name, lines={}, make={}, reserved={}, sources={}, prices={}, log={}, spent=0}
  db.lists[#db.lists+1], db.active = list, list.id
  return list
end
-- SavedVariables are checked once, when first used; the code below trusts their shape.
local VERSION=1
local function weak() return setmetatable({},{__mode="k"}) end
local checked,shadow,notices=weak(),weak(),weak()
local function fresh() return {version=VERSION, lists={}, serial=0, mail={}, receipts={}} end
local function num(v) return type(v)=="number" and v==v and v>-math.huge and v<math.huge end
local function optional(v) return v==nil or num(v) end
local function whole(v) return num(v) and int(v) end
local function all(t,valid)
  if type(t)~="table" then return false end
  for _,v in pairs(t) do if not valid(v) then return false end end
  return true
end
local function text(v) return type(v)=="string" end
local function validLine(o)
  if type(o)~="table" or not whole(o.qty) or not optional(o.done) then return false end
  if o.mode~=nil and not text(o.mode) then return false end
  if o.item~=nil then return whole(o.item) end
  return whole(o.line) and whole(o.spell)
end
local function validMake(m)
  return type(m)=="table" and whole(m.line) and whole(m.spell) and optional(m.qty) and optional(m.done)
end
local function validReceipt(r)
  return type(r)=="table" and whole(r.id) and whole(r.qty) and optional(r.cost) and optional(r.received) and optional(r.seq)
end
local function validList(l)
  if type(l)~="table" or not whole(l.id) or not num(l.spent) or l.name~=nil and not text(l.name) then return false end
  local undo=l.undo
  if undo~=nil and not (type(undo)=="table" and whole(undo.index) and validLine(undo.line)) then return false end
  return all(l.lines,validLine) and all(l.make,validMake) and all(l.reserved,num) and all(l.prices,num)
    and all(l.sources,text) and all(l.log,validReceipt)
end
-- What cannot be used goes to productionBackup, beside what was set aside before. Past 20 lists only the older ones go,
-- and a root without data never replaces one that has it.
local function setAside(char,lists,root)
  local kept=char.productionBackup
  if type(kept)~="table" then
    kept={version=VERSION}
    char.productionBackup=kept
  end
  if type(kept.lists)~="table" then kept.lists={} end
  if kept.root==nil or type(root)=="table" and next(root)~=nil then kept.root=root end
  while #kept.lists>0 and #kept.lists+#lists>20 do table.remove(kept.lists,1) end
  for _,l in ipairs(lists) do kept.lists[#kept.lists+1]=l end
end
-- Set damaged lists aside on their own, and drop unreadable delivery counts.
local function repair(char,db)
  local keys,kept,bad,used={}, {}, {}, {}
  for k,l in pairs(db.lists) do if num(k) then keys[#keys+1]=k else bad[#bad+1]=l end end
  table.sort(keys)
  local sequence=0
  for _,k in ipairs(keys) do
    local l=db.lists[k]
    if validList(l) and not used[l.id] then
      used[l.id]=true
      kept[#kept+1]=l
      db.serial=math.max(db.serial,l.id)
      if l.auctionPage~=nil and not whole(l.auctionPage) then l.auctionPage=nil end
      -- Progress never recorded means none.
      for _,o in ipairs(l.lines) do o.done=o.done or 0 end
      if l.undo then l.undo.line.done=l.undo.line.done or 0 end
      for _,r in ipairs(l.log) do sequence=math.max(sequence,r.seq or 0) end
    else bad[#bad+1]=l end
  end
  db.lists=kept
  if #bad>0 then
    setAside(char,bad)
    notices[db]="list"
  end
  for id,n in pairs(db.mail) do if not (whole(id) and num(n) and n>=0) then db.mail[id]=nil end end
  if type(db.unassigned)~="table" then db.unassigned=nil end
  for seq,r in pairs(db.unassigned or {}) do
    if num(seq) and validReceipt(r) then sequence=math.max(sequence,seq)
    else db.unassigned[seq]=nil end
  end
  if not optional(db.sequence) then db.sequence=sequence end
end
local function load(char)
  local db=char.production
  if db==nil then
    db=fresh()
    char.production,checked[db]=db,true
    return db
  end
  if checked[db] then return db end
  if shadow[db] then return shadow[db] end
  -- A newer addon wrote this: leave it alone and work on a throwaway copy.
  if type(db)=="table" and num(db.version) and db.version>VERSION then
    local temporary=fresh()
    shadow[db],checked[temporary],notices[temporary]=temporary,true,"future"
    return temporary
  end
  if type(db)=="table" and type(db.lists)=="table" then
    -- The lists stay whatever happened to the fields beside them, which are made anew.
    db.version=VERSION
    if not whole(db.serial) then db.serial=0 end -- repair raises it to the highest list id
    for _,k in ipairs({"mail","receipts"}) do if type(db[k])~="table" then db[k]={} end end
    repair(char,db)
  else
    setAside(char,{},db)
    db=fresh()
    char.production,notices[db]=db,"root"
  end
  checked[db]=true
  return db
end
function P.DB()
  local db = load(_G.ForeverLevelAICharDB or {})
  for _,l in ipairs(db.lists) do if l.id == db.active and not l.archived then return db,l end end
  for _,l in ipairs(db.lists) do if not l.archived then db.active=l.id return db,l end end
  local replacement=db.serial>0
  local l=nextList(db)
  if replacement then l.draft=true end
  return db,l
end
local function dropDraft(db,active)
  if not P.IsDraft(active) then return end
  for i,l in ipairs(db.lists) do if l==active then table.remove(db.lists,i) return end end
end
-- "future", "root" or "list" when what was saved could not be used as it is.
function P.Notice()
  local db=P.DB()
  return notices[db]
end
function P.Activate(list)
  local db,active=P.DB()
  if list~=active then dropDraft(db,active) end
  db.active,list.archived=list.id,false
end
function P.New(name, template)
  local db,active = P.DB()
  if active~=template then dropDraft(db,active) end
  local l = nextList(db, name)
  if template then
    for _,k in ipairs({"lines","make","reserved","sources","prices"}) do l[k]=copy(template[k]) end
    for _,line in ipairs(l.lines) do line.done=0 end
    for _,pick in pairs(l.make) do pick.done=nil end
  end
  return l
end
function P.IsDraft(l)
  return l and l.draft and not l.name and not l.archived and #l.lines==0 and #l.log==0
    and not l.undo and not l.bank and not next(l.reserved) and not next(l.sources)
end
-- Deletion is distinct from archiving. Keep just one undo in memory per character.
-- Outstanding deliveries remain outside the list, without its name or order data.
local removed=setmetatable({},{__mode="k"})
function P.LastRemoved()
  local db=P.DB()
  local r=removed[db]
  return r and r.list
end
function P.DeleteList(id)
  local db,l=P.DB()
  for i,q in ipairs(db.lists) do
    if q.id==id then
      local r={index=i,list=table.remove(db.lists,i),active=q==l}
      removed[db]=r
      db.unassigned=db.unassigned or {}
      for _,receipt in ipairs(q.log) do
        if not receipt.cancelled and not receipt.shop and receipt.qty>(receipt.received or 0) then
          if not receipt.seq then
            db.sequence=(db.sequence or 0)+1
            receipt.seq=db.sequence
          end
          db.unassigned[receipt.seq]={id=receipt.id,qty=receipt.qty,seq=receipt.seq,received=receipt.received or 0}
        end
      end
      local serial=db.serial
      local _,current=P.DB()
      if db.serial~=serial then r.placeholder=current end
      return true
    end
  end
  return false
end
function P.UndoDelete()
  local db=P.DB()
  local r=removed[db]
  if not r then return false end
  dropDraft(db,r.placeholder)
  for _,receipt in ipairs(r.list.log) do
    if receipt.seq and not receipt.shop and not receipt.cancelled then
      local outstanding=db.unassigned[receipt.seq]
      receipt.received=outstanding and outstanding.received or receipt.qty
      db.unassigned[receipt.seq]=nil
    end
  end
  table.insert(db.lists,math.min(r.index,#db.lists+1),r.list)
  if r.active then db.active=r.list.id end
  removed[db]=nil
  return true
end
function P.Add(l,line,spell,qty,mode,item)
  if not int(qty) or not (int(item) or int(line) and int(spell)) then return end
  local r = not item and C.Recipe(line,spell)
  if not item and not (r and r.materials and #r.materials>0) then return end
  mode = mode or (r and not int(r.low) and "casts" or "units")
  for _,o in ipairs(l.lines) do
    if o.line==line and o.spell==spell and o.item==item and o.mode==mode then
      if not int(o.qty+qty) then return end
      o.qty=o.qty+qty
      return o
    end
  end
  local o={line=line,spell=spell,item=item,qty=qty,mode=mode,done=0}
  l.draft=nil
  l.lines[#l.lines+1]=o
  return o
end
function P.Stock(id,bank)
  local ok,count=S.SafeCall(C_Item and C_Item.GetItemCount or _G.GetItemCount,id,false)
  count=ok and S.SafeNum(count)
  if not count or count<0 then return end
  if not bank then return count end
  local char=_G.ForeverLevelAICharDB
  local seen=char and S.SafeNum(char.bankSeen)
  local now=time and time()
  if not seen or not now or now<seen or now-seen>86400 or not S.SafeTable(char.bank) then return end
  for _,slot in ipairs(char.bank) do
    if S.SafeTable(slot) and slot.itemId==id and int(slot.count) then count=count+slot.count end
  end
  -- A withdrawal may have happened since the snapshot. Never count more than both sources agree on.
  local good,total=S.SafeCall(C_Item and C_Item.GetItemCount or _G.GetItemCount,id,true)
  total=good and S.SafeNum(total)
  if total and total>=0 then return math.min(count,total) end
end
local function bound(id)
  local get=C_Item and C_Item.GetItemInfo or _G.GetItemInfo
  if not get then return false end
  local info={pcall(get,id)}
  local flag=info[1] and S.SafeNum(info[15])
  return flag==1 or flag==4 or flag==5 or flag==6 or flag==7 or flag==8
end
-- Walk a dependency graph once, allocating shared stock only after summing all incoming demand.
function P.Plan(l, stock, price, mail)
  stock,price,mail=stock or P.Stock,price or C.Market(),mail or {}
  local plan={rows={},byId={},orders={},cost=0,pending=0,unknown=0,missing=0,errors={},steps={}}
  local function need(id,count,source)
    local x=plan.byId[id]
    if not x then
      x={id=id,total=0,uses={}}
      plan.byId[id]=x
      plan.rows[#plan.rows+1]=x
    end
    x.total=x.total+count
    x.uses[#x.uses+1]={source=source,count=count}
  end
  -- "Restock to" keeps the units it counts before anything else is allocated.
  local claimed,kept={}, {}
  plan.claimed=claimed
  for i,o in ipairs(l.lines) do
    local r=not o.item and o.mode=="restock" and C.Recipe(o.line,o.spell)
    local have=r and r.product and int(r.low) and r.materials and #r.materials>0 and stock(r.product)
    if have then
      kept[i]=math.min(o.qty,math.max(0,have-(claimed[r.product] or 0)))
      claimed[r.product]=(claimed[r.product] or 0)+kept[i]
    end
  end
  local ready={}
  local function expand(r,casts,source)
    local available=casts
    local totals={}
    for _,m in ipairs(r.materials) do totals[m.id]=(totals[m.id] or 0)+m.count end
    for id,n in pairs(totals) do
      need(id,casts*n,source)
      if not ready[id] then ready[id]=math.max(0,(stock(id) or 0)-(l.reserved[id] or 0)-(claimed[id] or 0)) end
      available=math.min(available,math.floor(ready[id]/n))
    end
    for id,n in pairs(totals) do ready[id]=ready[id]-available*n end
    return available
  end
  for i,o in ipairs(l.lines) do
    local r=not o.item and C.Recipe(o.line,o.spell)
    local remain=math.max(0,o.qty-(o.done or 0))
    local a={line=o,remaining=remain,ref=r,index=i}
    plan.orders[i]=a
    if o.item then need(o.item,remain,o)
    elseif not r or not r.materials or #r.materials==0 or (not int(r.low) and o.mode~="casts") then
      plan.errors[#plan.errors+1]=i
    else
      if o.mode=="restock" then
        if not kept[i] then plan.errors[#plan.errors+1]=i end
        a.remaining=math.max(0,o.qty-(kept[i] or 0))
      end
      a.casts=o.mode=="casts" and remain or math.ceil(a.remaining/r.low)
      if r.low then
        a.output=a.casts*r.low
        if o.mode~="casts" then a.extra=math.max(0,a.output-a.remaining) end
      end
      if r.high then a.high=a.casts*r.high end
      if a.casts>0 then a.ready=expand(r,a.casts,o) else a.ready=0 end
    end
  end
  local mark,ordered,refs={},{},{}
  local function visit(id)
    if mark[id]==1 then return false end
    if mark[id]==2 then return true end
    local pick=l.make[id]
    mark[id]=1
    if pick then
      local r=C.Recipe(pick.line,pick.spell)
      if not r or r.product~=id or not int(r.low) or not r.materials or #r.materials==0 then return false end
      refs[id]=r
      for _,m in ipairs(r.materials) do if not visit(m.id) then return false end end
    end
    mark[id]=2
    ordered[#ordered+1]=id
    return true
  end
  for _,x in ipairs(plan.rows) do
    if not visit(x.id) then
      plan.errors[#plan.errors+1]=x.id
      refs,ordered={},{}
      for _,row in ipairs(plan.rows) do ordered[#ordered+1]=row.id end
      break
    end
  end
  for i=#ordered,1,-1 do
    local id=ordered[i]
    local x=plan.byId[id]
    if x then
      local bags=stock(id)
      x.stock,x.reserved,x.mail=bags,l.reserved[id] or 0,mail[id] or 0
      x.have=math.max(0,(bags or 0)-x.reserved-(claimed[id] or 0))
      x.bank=0
      if l.bank and bags then
        local all=stock(id,true)
        if all then x.bank=math.min(math.max(0,all-bags),math.max(0,x.total-x.have-x.mail))
        else x.bankUnknown=true end
      end
      local shortage=x.total-x.have-x.bank-x.mail
      x.surplus=math.max(0,-shortage)
      x.missing=math.max(0,shortage)
      local r=refs[id]
      local pick=r and l.make[id]
      local want=pick and math.min(x.missing,pick.qty and math.max(0,pick.qty-(pick.done or 0)) or x.missing) or 0
      if want>0 then
        local crafts=math.ceil(want/r.low)
        -- Everything those casts yield counts against the purchase.
        x.make=math.min(x.missing,crafts*r.low)
        x.missing=x.missing-x.make
        x.surplus=x.surplus+crafts*r.low-x.make
        x.ready=expand(r,crafts,pick)
        table.insert(plan.steps,1,{id=id,recipe=pick,casts=crafts,ready=x.ready})
      end
      local q=price(id) or {}
      x.quote=q
      local mode=l.sources[id]
      x.vendor=mode=="vendor" or not mode and q.shop
      x.unit=q.buy
      if mode=="vendor" then x.unit=q.vendor elseif mode=="auction" then x.unit=q.market end
      x.bound=bound(id)
      if x.bound and not x.vendor then x.unit=nil end
      if mode=="own" or x.bound and not x.vendor then x.gather=x.missing x.missing=0 end
      x.over=l.prices[id] and x.unit and x.unit>l.prices[id]
      if x.unit then plan.cost=plan.cost+math.ceil(x.unit*(x.total-(x.make or 0)))
      elseif x.total>(x.make or 0) then plan.unknown=plan.unknown+1 end
      if bags==nil then x.uncertain=true plan.missing=plan.missing+1
      elseif x.missing>0 then
        if x.unit then
          if q.lots and not x.vendor then
            x.cost,x.uncovered,x.extra=P.Lots(x.missing,q.lots)
          else
            local supply=not x.vendor and q.supply
            x.uncovered=supply and math.max(0,x.missing-supply) or 0
            x.cost=math.ceil(x.unit*(x.missing-x.uncovered))
          end
          if x.uncovered>0 then plan.missing=plan.missing+1 end
          plan.pending=plan.pending+x.cost
        else plan.missing=plan.missing+1 end
      end
    end
  end
  table.sort(plan.rows,function(a,b)
    if not not a.vendor ~= not not b.vendor then return not a.vendor end
    return a.id<b.id
  end)
  return plan
end
-- Optional joint view. Allocate in the order chosen by the player.
function P.Combined(lists,stock,price,mail)
  local out,used,bankUsed,transit={}, {}, {}, copy(mail or {})
  stock=stock or P.Stock
  for _,l in ipairs(lists) do
    if not l.archived then
      local p=P.Plan(l,function(id,bank)
        local v=stock(id,bank)
        if v then return math.max(0,v-(used[id] or 0)-(bank and bankUsed[id] or 0)) end
      end,price,transit)
      for _,x in ipairs(p.rows) do
        used[x.id]=(used[x.id] or 0)+math.min(x.total,x.have)
        bankUsed[x.id]=(bankUsed[x.id] or 0)+x.bank
        transit[x.id]=math.max(0,x.mail-math.max(0,x.total-x.have-x.bank))
      end
      for id,n in pairs(p.claimed) do used[id]=(used[id] or 0)+n end
      out[l.id]=p
    end
  end
  return out
end
-- Take the cheapest units without overshooting. Every offer that could close the
-- gap with one more lot is priced too, and the cheapest complete total wins.
function P.Lots(qty,lots)
  local cost,best,bestExtra=0
  for _,lot in ipairs(lots) do
    if qty<=0 then break end
    if int(lot.size) and int(lot.available) and S.SafeNum(lot.price) and lot.price>0 then
      local units=math.min(lot.available,math.floor(qty/lot.size))
      cost=cost+units*lot.price
      qty=qty-units*lot.size
      if qty>0 and units<lot.available then
        local total,extra=cost+lot.price,lot.size-qty
        if not best or total<best or total==best and extra<bestExtra then best,bestExtra=total,extra end
      end
    end
  end
  if best and (qty>0 or best<cost) then return best,0,bestExtra end
  return cost, math.max(0,qty), math.max(0,-qty)
end
-- Only user-confirmed purchases. A bag change alone cannot identify a letter or a bid.
function P.Confirm(id,qty,cost,key,shop)
  local db,l=P.DB()
  if not int(id) or not int(qty) or cost and not int(cost) or key and db.receipts[key] then return false end
  if key then db.receipts[key]=true end
  if not shop then db.mail[id]=(db.mail[id] or 0)+qty end
  l.spent=l.spent+(cost or 0)
  db.sequence=(db.sequence or 0)+1
  l.log[#l.log+1]={id=id,qty=qty,cost=cost,shop=shop,at=time and time(),seq=db.sequence,received=0}
  return true
end
function P.Receive(id,qty)
  local db=P.DB()
  if not int(qty) or (db.mail[id] or 0)<qty then return false end
  db.mail[id]=db.mail[id]-qty
  local receipts={}
  for _,r in pairs(db.unassigned or {}) do if r.id==id then receipts[#receipts+1]=r end end
  for _,l in ipairs(db.lists) do
    for _,r in ipairs(l.log) do
      if r.id==id and not r.shop and not r.cancelled then receipts[#receipts+1]=r end
    end
  end
  table.sort(receipts,function(a,b) return (a.seq or 0)<(b.seq or 0) end)
  for _,r in ipairs(receipts) do
    local used=math.min(qty,r.qty-(r.received or 0))
    r.received=(r.received or 0)+used
    if r.received==r.qty and db.unassigned and r.seq then db.unassigned[r.seq]=nil end
    qty=qty-used
    if qty==0 then break end
  end
  return true
end
function P.UndoPurchase(l,r)
  if not r or r.cancelled then return false end
  local db=P.DB()
  if not r.shop then db.mail[r.id]=math.max(0,(db.mail[r.id] or 0)-r.qty+(r.received or 0)) end
  l.spent=l.spent-(r.cost or 0)
  r.cancelled=true
  return true
end
function P.Finish(o,qty)
  if not int(qty) or o.item or o.mode=="restock" then return false end
  o.done=math.min(o.qty,(o.done or 0)+qty)
  return true
end
function P.Remove(l,i)
  if l.lines[i] then l.undo={index=i,line=table.remove(l.lines,i)} end
end
function P.Restore(l)
  if not l.undo then return end
  table.insert(l.lines,math.min(#l.lines+1,l.undo.index),l.undo.line)
  l.undo=nil
end
