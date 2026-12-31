-- Per-craft estimates for the player's recorded recipe spells. All reads are
-- local. There are no auction queries, trades, purchases or profession opens.
local ADDON_NAME, ns = ...
local Safe = ns.Sanitize
local Crafting = { AUCTION_CUT = 5 }
ns.Crafting = Crafting

local function id(raw, limit)
  local n = Safe.SafeNum(raw)
  if n and n >= 1 and n <= (limit or 2147483647) and n == math.floor(n) then return n end
end

local function call(fn, ...)
  local ok, value = Safe.SafeCall(fn, ...)
  if ok and not Safe.IsSecret(value) then return value end
end

local function price(raw)
  local n = Safe.SafeNum(raw)
  if n and n > 0 and n <= 1e12 then return n end
end

local function data(raw)
  return Safe.SafeTable(raw) or {}
end

-- Only match a real learned spell ID within the given skill line. No
-- localized recipe names or prices are written to SavedVariables.
local indexes, observed, catalogues = {}, {}, {}

-- Listing the nine professions should not price or unpack 2,403 recipes.
-- Include only the independently indexed spell IDs in the catalogue.
function Crafting.Catalogue(line)
  local reference = ns.CraftingData and ns.CraftingData[line]
  if type(reference) ~= "string" then return end
  local info = catalogues[line]
  if not info or info.reference ~= reference then
    info = { reference = reference, spells = {}, members = {} }
    for raw in reference:gmatch("[^\r\n]+") do
      local spell = id(raw:match("^(%d+) "))
      if spell and not info.members[spell] then
        info.spells[#info.spells + 1] = spell
        info.members[spell] = true
      end
    end
    catalogues[line] = info
  end
  return info
end

local function parts(text)
  if type(text) ~= "string" or #text > 1024 or text == "" then return end
  local materials = {}
  for pair in (text .. ","):gmatch("(.-),") do
    local item, count = pair:match("^(%d+):(%d+)$")
    item, count = id(item), id(count, 100000)
    if not item or not count or #materials >= 24 then return end
    materials[#materials + 1] = { id = item, count = count }
  end
  return materials
end

local function record(product, low, high, yellow, gray, materials)
  local lo, hi = id(low, 100000), id(high, 100000)
  if lo and hi and lo > hi then lo, hi = nil, nil end
  local y, g = Safe.SafeNum(yellow), id(gray, 1000)
  if not y or not g or y < 0 or y > g then y, g = nil, nil end
  return { product = id(product), low = lo, high = hi, yellow = y, gray = g, materials = materials }
end

local function optionalEntry(entries, spell, raw)
  if not spell or not raw or #raw > 2048 then return end
  local req, y, g, source, product, amount, reagents =
    raw:match("^(%d+),(%d+),(%d+),%d+,([^,]*),[^,]*,(%d+),(%d+),([%d:,]+)%s*$")
  if not req then return end
  local entry = record(product, amount, amount, y, g, parts(reagents))
  entry.required, entry.trainer = id(req, 1000), source == "T"
  entries[spell] = entry
end

local function indexFor(line)
  local reference = ns.CraftingData and ns.CraftingData[line]
  local static = data(data(_G.ForeverFlip).Static)
  local block = Safe.SafeTable(data(static.recipeBlocks)[line])
  local index = indexes[line]
  if index and index.reference == reference and index.block == block then return index.entries end
  local entries = {}
  -- Forever Flip may have opened a block and released its source text.
  -- Read either representation without asking it to open anything.
  if block and Safe.SafeNum(block.version) == 1 then
    local text = Safe.SafeStr(block.text)
    if text and #text < 500000 then
      for raw in text:gmatch("[^\r\n]+") do
        local spell, packed = raw:match("^%s*(%d+) +(.+)$")
        optionalEntry(entries, id(spell), packed)
      end
    else
      for spell, packed in pairs(data(data(static.recipes)[line])) do
        optionalEntry(entries, id(spell), Safe.SafeStr(packed))
      end
    end
  end
  -- The bundled index is sufficient even with all other addons disabled.
  -- If a difficulty is unavailable, use matching optional local metadata.
  if reference then
    for raw in reference:gmatch("[^\r\n]+") do
      local spell, product, low, high, y, g, req, sources, pattern, reagents =
        raw:match("^(%d+) (%d+) (%d+) (%d+) ([%d-]+) ([%d-]+) ?(%d*) ?([a-z-]*) ?(%d*)|([%d:,]+)$")
      spell = id(spell)
      if spell then
        local old = entries[spell]
        entries[spell] = record(product, low, high, tonumber(y) or (old and old.yellow),
          tonumber(g) or (old and old.gray), parts(reagents))
        entries[spell].required = id(req, 1000) or (old and old.required)
        entries[spell].sources = sources ~= "" and sources ~= "-" and sources or nil
        entries[spell].pattern = id(pattern)
        entries[spell].trainer = sources:find("t", 1, true) ~= nil or (old and old.trainer)
      end
    end
  end
  indexes[line] = { reference = reference, block = block, entries = entries }
  return entries
end

-- Some Classic builds expose the recipe link and the product and reagents
-- only while the player has that profession open. Trades already checks that
-- this is the player's own window, out of combat, and that it is ready.
function Crafting.Observe(line, spell, kind, slot)
  local legacy = kind == "craft"
  local function api(normal, craft)
    if legacy then return _G[craft] end
    return _G[normal]
  end
  local output = call(api("GetTradeSkillItemLink", "GetCraftItemLink"), slot)
  local product = id(Safe.SafeStr(output, ""):match("item:(%d+)"))
  local n = id(call(api("GetTradeSkillNumReagents", "GetCraftNumReagents"), slot), 24)
  local getLink = api("GetTradeSkillReagentItemLink", "GetCraftReagentItemLink")
  local getInfo = api("GetTradeSkillReagentInfo", "GetCraftReagentInfo")
  local materials = {}
  for i = 1, n or 0 do
    local link = Safe.SafeStr(call(getLink, slot, i), "")
    local ok, _, _, count = Safe.SafeCall(getInfo, slot, i)
    local item, qty = id(link:match("item:(%d+)")), ok and id(count, 100000)
    if not item or not qty then materials = nil; break end
    materials[i] = { id = item, count = qty }
  end
  if not product and not (n and materials) then return end
  local ok, lo, hi = Safe.SafeCall(api("GetTradeSkillNumMade", "GetCraftNumMade"), slot)
  local rec = record(product, ok and lo, ok and hi, nil, nil, n and materials)
  local read, _, difficulty, craftDifficulty = Safe.SafeCall(api("GetTradeSkillInfo", "GetCraftInfo"), slot)
  local _, _, rank = Safe.SafeCall(api("GetTradeSkillLine", "GetCraftDisplaySkillLine"))
  rec.atRank = id(rank, 1000)
  if read then rec.difficulty = legacy and Safe.SafeStr(craftDifficulty) or Safe.SafeStr(difficulty) end
  observed[line] = observed[line] or {}
  observed[line][spell] = rec
  Crafting.revision=(Crafting.revision or 0)+1
end

local function schematic(spell)
  local api = _G.C_TradeSkillUI
  if not api or not api.GetRecipeSchematic then return end
  local plan = Safe.SafeTable(call(api.GetRecipeSchematic, spell, false))
  if not plan then return end
  local slots, materials = data(plan.reagentSlotSchematics), {}
  for _, raw in ipairs(slots) do
    local slot = data(raw)
    if Safe.SafeBool(slot.required) ~= false then
      local choices = data(slot.reagents)
      local item, qty = id(data(choices[1]).itemID), id(slot.quantityRequired, 100000)
      -- A player-selected alternative must not be silently priced as the first one.
      if #choices ~= 1 or not item or not qty or #materials >= 24 then materials = nil; break end
      materials[#materials + 1] = { id = item, count = qty }
    end
  end
  return record(plan.outputItemID, plan.quantityMin, plan.quantityMax, nil, nil, materials and #materials > 0 and materials or nil)
end

function Crafting.Recipe(line, spell)
  if not id(line) or not id(spell) then return end
  local ref = indexFor(line)[spell]
  local direct = observed[line] and observed[line][spell]
  if not direct and not ref then direct = schematic(spell) end
  if not direct then return ref end
  local same = ref and (not direct.product or direct.product == ref.product)
  return {
    product = direct.product or (ref and ref.product),
    low = direct.low or (same and ref.low) or nil, high = direct.high or (same and ref.high) or nil,
    materials = direct.materials or (same and ref.materials) or nil,
    required = ref and ref.required, trainer = ref and ref.trainer,
    sources = ref and ref.sources, pattern = ref and ref.pattern,
    yellow = ref and ref.yellow, gray = ref and ref.gray, atRank = direct.atRank, difficulty = direct.difficulty,
  }
end

function Crafting.Skill(meta, rank, cap)
  if not rank or not cap then return end
  if rank >= cap then return 0, "cap" end
  if not meta then return end
  if meta.atRank == rank then
    if meta.difficulty == "trivial" then return 0, "gray" end
    if meta.difficulty == "optimal" then return 1, "orange" end
  end
  local yellow, gray = meta.yellow, meta.gray
  if yellow and gray then
    local green = math.floor((yellow + gray) / 2)
    local chance = ns.Engine.ProfessionSolver.GetSkillUpProbability(rank, {
      requiredSkill = 0, yellowSkill = yellow, greenSkill = green, graySkill = gray,
    })
    local band = rank >= gray and "gray" or rank < yellow and "orange" or rank < green and "yellow" or "green"
    if meta.atRank == rank then
      if meta.difficulty == "medium" and band ~= "yellow" then return nil, "yellow" end
      if meta.difficulty == "easy" and band ~= "green" then return nil, "green" end
    end
    return chance, band
  end
  if meta.atRank == rank then
    if meta.difficulty == "medium" then return nil, "yellow" end
    if meta.difficulty == "easy" then return nil, "green" end
  end
end

-- Market readers use only locally cached prices. Reuse an item quote for all
-- recipes in the view, including when a source has no price for the item.
function Crafting.Market()
  local db = ns.Prices.Settings()
  local cache, revision, mode, days, undated, market, stamp = {}
  local function external(source, item)
    if source == "Auctionator" then
      local api = data(data(data(_G.Auctionator).API).v1)
      local p = price(call(api.GetAuctionPriceByItemID, ADDON_NAME, item))
      if p then return p, Safe.SafeNum(call(api.GetAuctionAgeByItemID, ADDON_NAME, item)) end
    elseif source == "Forever Flip" then
      local api = data(_G.ForeverFlipAPI)
      if Safe.SafeBool(call(api.IsReady)) then
        local ok, usual, today, _, _, age = Safe.SafeCall(api.GetPrice, item)
        if ok then
          local current, seconds = price(today), Safe.SafeNum(age)
          return current or price(usual), current and 0 or seconds and math.floor(seconds / 86400)
        end
      end
    elseif source == "TSM" then
      local fn, key = data(_G.TSM_API).GetCustomPriceValue, "i:" .. item
      return price(call(fn, "dbmarket", key)) or price(call(fn, "dbminbuyout", key))
    end
  end
  return function(item)
    local scope, now = ns.Prices.Market(), call(time)
    if revision ~= ns.Prices.revision or mode ~= db.mode or days ~= db.days or undated ~= db.undated
      or market ~= scope or stamp ~= now then
      cache, revision, mode, days, undated, market, stamp = {}, ns.Prices.revision, db.mode, db.days, db.undated, scope, now
    end
    if cache[item] then return cache[item] end
    local q = ns.Prices.Quote(item)
    cache[item] = q
    local vendor = q.vendor
    if type(item) == "number" and db.mode ~= "localOnly" and q.source ~= "manual" then
      local function try(source)
        local value, days = external(source, item)
        if value and ((days and days >= 0 and days <= db.days) or (not days and db.undated == true)) then
          q.market, q.source, q.age, q.seen = value, source, days, nil
          q.supply,q.lots,q.fullScan=nil,nil,nil
          return true
        end
      end
      if db.mode ~= "auto" and not try(db.mode) then q.fallback = db.mode end
      if not q.market then
        for _, name in ipairs({"Auctionator", "Forever Flip", "TSM"}) do
          if name ~= db.mode and try(name) then break end
        end
      end
      if not vendor and db.undated == true then
        local api = data(data(data(_G.Auctionator).API).v1)
        vendor = price(call(api.GetVendorPriceByItemID, ADDON_NAME, item))
        if vendor then q.vendorProvider,q.vendor = "Auctionator",vendor end
      end
    end
    if vendor and (not q.market or vendor <= q.market) then
      q.buy, q.shop = vendor, true
    else
      q.buy = q.market
    end
    return q
  end
end

function Crafting.Icon(item)
  if not item then return end
  local api = _G.C_Item
  local texture = id(call(api and api.GetItemIconByID or _G.GetItemIcon, item))
  -- A pending item can briefly return the generic question mark.
  if texture and texture ~= 134400 then return texture end
  local ok, _, _, _, _, icon = Safe.SafeCall(api and api.GetItemInfoInstant or _G.GetItemInfoInstant, item)
  if ok then return id(icon) or texture end
  return texture
end

local function productValue(result, quote, units)
  local api = _G.C_Item
  local ok, name, _, quality, _, _, _, _, _, _, texture, sell, _, _, bind =
    Safe.SafeCall(api and api.GetItemInfo or _G.GetItemInfo, result.product)
  local restricted = false
  if ok then
    result.name, result.quality, result.icon = Safe.SafeStr(name), Safe.SafeNum(quality), id(texture)
    result.vendor = price(sell)
    local flag = Safe.SafeNum(bind)
    restricted = flag == 1 or flag == 4 or flag == 5 or flag == 6 or flag == 7 or flag == 8
  end
  result.icon = result.icon or Crafting.Icon(result.product)
  if not units then return end
  local auction = not restricted and quote.market
  local gross = auction and math.floor(auction * units)
  local fee = gross and math.ceil(gross * Crafting.AUCTION_CUT / 100)
  local shop = result.vendor and math.floor(result.vendor * units)
  if gross and (not shop or gross - fee > shop) then
    result.gross, result.fee, result.net = gross, fee, gross - fee
    result.source, result.age = quote.source, quote.age
  elseif shop then
    result.gross, result.fee, result.net, result.source = shop, 0, shop, "vendor"
  end
end

-- One craft, not one unit. The low end of a variable yield avoids counting
-- a bonus item as guaranteed income. Do not silently price a missing input at 0.
function Crafting.Estimate(ref, market)
  local result = { missing = 0, materials = {} }
  if not ref then return result end
  market = market or Crafting.Market()
  result.product, result.low, result.high = ref.product, ref.low, ref.high
  if ref.product then productValue(result, market(ref.product), ref.low) end
  local total, pending = 0, 0
  local used = {}
  for i, mat in ipairs(ref.materials or {}) do
    local q = market(mat.id)
    local held = Safe.SafeNum(call(C_Item and C_Item.GetItemCount or _G.GetItemCount, mat.id, false))
    local need
    if held and held >= 0 then
      need = math.max(0, mat.count - math.max(0, held - (used[mat.id] or 0)))
      used[mat.id] = (used[mat.id] or 0) + mat.count
    end
    if not need or (need > 0 and not q.buy) then pending = nil
    elseif pending and need > 0 then pending = pending + math.ceil(q.buy * need) end
    local cost = q.buy and math.ceil(q.buy * mat.count)
    if cost then total = total + cost else result.missing = result.missing + 1 end
    result.materials[i] = { id = mat.id, count = mat.count, need = need, cost = cost, source = q.shop and "vendor" or q.source,
      provider = q.shop and q.vendorProvider or nil,
      age = not q.shop and q.age or nil }
  end
  if #result.materials > 0 then result.pending = pending end
  if result.missing == 0 and #result.materials > 0 then
    result.cost = total
    if result.net then result.profit = result.net - total end
  end
  return result
end
