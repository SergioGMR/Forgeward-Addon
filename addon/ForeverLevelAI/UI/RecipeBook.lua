-- Recorded recipes in both the all-professions list and one profession's book.
local _, ns = ...
ns.UI = ns.UI or {}
-- Both frames are created on first hover, each under its own panel.
local Book = { tip = nil, gearTip = nil }
ns.UI.RecipeBook = Book
local Safe, Crafting = ns.Sanitize, ns.Crafting
local labels = {
  CAT_ORIGIN = { "CAT_ORIGIN", "Learned from %s" },
  CAT_DROP = { "CAT_DROP", "Loot" },
  CAT_QUEST = { "CAT_QUEST", "Quest" },
  CAT_FISH = { "CAT_FISH", "Fishing" },
  CAT_CONTAINER = { "CAT_CONTAINER", "Container" },
  CAT_WORLD = { "CAT_WORLD", "World object" },
  CAT_PICK = { "CAT_PICK", "Pickpocket" },
  CAT_MAKE = { "CAT_MAKE", "Crafting" },
  CAT_AUTO = { "CAT_AUTO", "Automatic" },
  CAT_LIMIT = { "CAT_LIMIT", "Check requirements" },
  CAT_TITLE = { "CAT_TITLE", "%d recipes across %d professions" },
  CAT_PROMPT = { "CAT_PROMPT", "Pick a profession to compare requirements, materials and profit. Your professions come first." },
  CAT_OPEN = { "CAT_OPEN", "Browse recipes" },
  CAT_COUNT = { "CAT_COUNT", "%d recipes" },
  CAT_MINE = { "CAT_MINE", "Skill %d/%d · Recorded %d" },
  CAT_OTHER = { "CAT_OTHER", "Reference · Profession not recorded" },
  CAT_BOOK = { "CAT_BOOK", "%s · %d recipes · Recorded %d" },
  CAT_MISSING = { "CAT_MISSING", "Not recorded" },
  CAT_RECORDED = { "CAT_RECORDED", "Recorded" },
  CAT_ALL = { "CAT_ALL", "Show recorded recipes" },
  CAT_ANY = { "CAT_ANY", "All indexed recipes are recorded. Enable the checkbox to see them." },
  CAT_HINT = { "CAT_HINT", "Sorted by required skill. A missing record doesn’t prove the recipe is unknown." },
  CAT_INFO = { "CAT_INFO", "Reference only. Open the profession to record recipes you know." },
  CAT_SKILL = { "CAT_SKILL", "Skill %d" },
  CAT_NO_REQ = { "CAT_NO_REQ", "Skill unknown" },
  CAT_LESSON = { "CAT_LESSON", "Trainer" },
  CAT_LOCK = { "CAT_LOCK", "Needs %d" },
  CAT_THRESHOLDS = { "CAT_THRESHOLDS", "Yellow %d · Grey %d" },
  SHIFT = { "CRAFT_SHIFT", "Hold Shift as you hover to inspect the item." },
  CLICK = { "CRAFT_CLICK", "Click to open this recipe in your profession." },
  CLICK_ITEM = { "CRAFT_CLICK_ITEM", "Click to open the recipe · Shift to inspect the item" },
  RECIPE = { "CRAFT_RECIPE", "Recipe" },
  COST = { "CRAFT_COST", "Cost" },
  PROFIT = { "CRAFT_PROFIT", "Profit" },
  SKILL = { "CRAFT_SKILL", "Skill-up" },
  PROFIT_LABEL = { "CRAFT_PROFIT_LABEL", "Estimated profit" },
  PENDING = { "CRAFT_PENDING", "Still to buy" },
  COST_LABEL = { "CRAFT_COST_LABEL", "Material cost" },
  FEE = { "CRAFT_FEE", "Auction cut (%d%%)" },
  NET = { "CRAFT_NET", "Net proceeds" },
  GROSS = { "CRAFT_GROSS", "Sale · %s" },
  SOURCE = { "CRAFT_SOURCE", "%s · %d days ago" },
  YESTERDAY = { "CRAFT_YESTERDAY", "%s · Yesterday" },
  SHOP = { "CRAFT_SHOP", "Vendor" },
  UNKNOWN = { "CRAFT_UNKNOWN", "No price" },
  CAP = { "CRAFT_CAP", "At cap" },
  NO_SKILL = { "CRAFT_NO_SKILL", "No gain" },
  HIGH = { "CRAFT_HIGH", "High" },
  LOW = { "CRAFT_LOW", "Low" },
  RATE = { "CRAFT_RATE", "Skill-up estimate" },
  orange = { "CRAFT_ORANGE", "Orange · Best chance" },
  yellow = { "CRAFT_YELLOW", "Yellow · High chance" },
  green = { "CRAFT_GREEN", "Green · Low chance" },
  gray = { "CRAFT_GRAY", "Grey · No gain or at cap" },
  MATERIALS = { "CRAFT_MATERIALS", "Reagents per craft" },
  IN_BAG = { "CRAFT_IN_BAG", "In bags / needed" },
  NEEDED = { "CRAFT_NEEDED", "Missing prices for %d materials" },
  ONE_NEEDED = { "CRAFT_ONE_NEEDED", "Missing one material price" },
  NO_PRODUCT = { "CRAFT_NO_PRODUCT", "No saleable product recorded" },
  COUNT = { "CRAFT_COUNT", "Makes %d per craft" },
  RANGE = { "CRAFT_RANGE", "Makes %d–%d · Estimate uses %d" },
  BASIS = { "CRAFT_BASIS", "Assumes a sale. Materials in your bags also count toward the cost." },
  NO_PRICE = { "CRAFT_NO_PRICE", "No cached sale price for this product." },
  NO_RECIPE = { "CRAFT_NO_RECIPE", "Open this profession to refresh the recipe details." },
  ITEM = { "CRAFT_ITEM", "Item #%d" },
  SKILL_DETAIL = { "CRAFT_SKILL_DETAIL", "%d/%d · Yellow %d · Grey %d" },
}
local function txt(key, ...)
  local pair = labels[key]
  local label = (ns.L or {})[pair[1]] or pair[2]
  if select("#", ...) == 0 then return label end
  return string.format(label, ...)
end

-- Catalogues and learned books share the same quote, hover and sorting
-- code. A recorded spell is positive evidence only, as scans can be partial.
local lineKeys = {
  [129] = "FIRST_AID", [164] = "BLACKSMITHING", [165] = "LEATHERWORKING",
  [171] = "ALCHEMY", [185] = "COOKING", [186] = "MINING",
  [197] = "TAILORING", [202] = "ENGINEERING", [333] = "ENCHANTING",
}
local function openLine(shell, line)
  return function() shell:SelectSection("professions", { cardKind = "catalogue", cardId = line }) end
end

local kinds = {
  a = "CAT_AUTO", t = "CAT_LESSON", v = "SHOP", d = "CAT_DROP", q = "CAT_QUEST",
  f = "CAT_FISH", b = "CAT_CONTAINER", w = "CAT_WORLD", p = "CAT_PICK", c = "CAT_MAKE",
}
local function acquisition(meta, brief)
  if not meta then return end
  local names = {}
  for code in (meta.sources or ""):gmatch(".") do
    if kinds[code] then
      local label = txt(kinds[code])
      if brief then return label end
      names[#names + 1] = label
    end
  end
  if #names > 0 then return table.concat(names, " / ") end
  if meta.trainer then return txt("CAT_LESSON") end
end

Book.Acquisition = acquisition

-- A new recipe seen in this character's own profession window can predate
-- the bundled catalogue. Keep that session-specific union out of the index.
local function includeScan(info, scan)
  local spells, registered, total = info.spells, {}, 0
  for _, spell in ipairs(scan and scan.spells or {}) do
    if not registered[spell] then
      registered[spell], total = true, total + 1
      if not info.members[spell] then
        if spells == info.spells then
          spells = {}
          for i, id in ipairs(info.spells) do spells[i] = id end
        end
        spells[#spells + 1] = spell
      end
    end
  end
  return spells, registered, total
end

local function catalogueRows(rows, vm, spells, registered, total, art, label, line, rank, cap)
  local count = #spells
  vm.recipeBook = true
  vm.summary = txt("CAT_BOOK", label, count, total) .. "\n" .. txt(rank and "CAT_HINT" or "CAT_INFO")
  if total > 0 then
    vm.option = { label = txt("CAT_ALL"), initial = true, empty = txt("CAT_ANY") }
  end
  for _, spell in ipairs(spells) do
    local meta = Crafting.Recipe(line, spell)
    local req = meta and meta.required
    local known = registered[spell]
    local detail = req and txt("CAT_SKILL", req) or txt("CAT_NO_REQ")
    local source = known and txt("CAT_RECORDED") or acquisition(meta, true)
    if not source and rank then source = txt("CAT_MISSING") end
    if source then detail = detail .. " · " .. source end
    rows[#rows + 1] = {
      title = string.format((ns.L or {}).TRAIN_SPELL or "Spell #%d", spell),
      icon = art, spell = spell, line = line, detail = detail, rank = rank, cap = cap,
      required = req, catalogue = true, covered = known, meta = meta,
    }
  end
  table.sort(rows, function(a, b)
    if a.required ~= b.required then return (a.required or 1001) < (b.required or 1001) end
    return a.spell < b.spell
  end)
end

function Book.Catalogue(shell, rows, vm, snap, selected, scans)
  local profs, total = {}, 0
  for _, p in ipairs(Safe.SafeTable(snap.professions) or {}) do
    local skill = Safe.SafeTable(p)
    local line = skill and Safe.SafeNum(skill.skillLineId)
    if line and lineKeys[line] then profs[line] = skill end
  end
  for line, key in pairs(lineKeys) do
    local info = (not selected or selected == line) and Crafting.Catalogue(line)
    if info then
      local prof = profs[line] or {}
      local rank, cap = Safe.SafeNum(prof.rank), Safe.SafeNum(prof.maxRank)
      if not rank or rank < 0 or not cap or cap < 1 then rank, cap = nil, nil end
      local label = Safe.SafeStr(prof.name) or (ns.L or {})["PROF_" .. key] or key:gsub("_", " ")
      local texture = ns.UI.Icons.Profession(line)
      local spells, registered, learned = includeScan(info, rank and scans[line])
      if selected then return catalogueRows(rows, vm, spells, registered, learned, texture, label, line, rank, cap) end
      total = total + #spells
      rows[#rows + 1] = {
        line = line, title = label, icon = texture, mine = rank ~= nil,
        detail = rank and txt("CAT_MINE", rank, cap, learned) or txt("CAT_OTHER"),
        value = txt("CAT_COUNT", #spells), tone = rank and "accent" or "label",
        action = txt("CAT_OPEN"), click = openLine(shell, line),
      }
    end
  end
  table.sort(rows, function(a, b)
    if a.mine ~= b.mine then return a.mine end
    return a.title < b.title
  end)
  return txt("CAT_TITLE", total, #rows), txt("CAT_PROMPT")
end

local function color(label, key)
  local c = ns.UI.Skin.Color(key)
  label:SetTextColor(c[1], c[2], c[3], c[4] or 1)
end

-- Match the profession palette used in TSM's crafting table. Difficulty is
-- independent of item rarity and profit. Keep a text value for every colour.
local difficulty = {
  orange = { 255, 128, 64 }, yellow = { 255, 255, 0 },
  green = { 64, 192, 64 }, gray = { 157, 157, 157 },
}
local function skillColor(label, band)
  local rgb = difficulty[band == "cap" and "gray" or band]
  if not rgb then return color(label, "muted") end
  label:SetTextColor(rgb[1] / 255, rgb[2] / 255, rgb[3] / 255, 1)
end

local function skillLabel(entry)
  if entry.band == "locked" then return txt("CAT_LOCK", entry.required) end
  if entry.band == "cap" then return txt("CAP") end
  if entry.chance == 0 then return txt("NO_SKILL") end
  if entry.chance then return string.format("%d %%", math.floor(entry.chance * 100 + 0.5)) end
  if entry.band == "yellow" then return txt("HIGH") end
  if entry.band == "green" then return txt("LOW") end
  return "—"
end

local function profitLabel(value, coin)
  if not value then return "—" end
  return (value > 0 and "+" or value < 0 and "-" or "") .. coin(math.abs(value))
end

local function profitColor(value)
  if not value then return "muted" end
  if value == 0 then return "text" end
  return value > 0 and "successFg" or "negative"
end

-- With Economy disabled nothing is priced, as in the production lists.
local function noPrice() return {} end
local function priceSource()
  if ns.V5 and not ns.V5.Enabled("economy") then return noPrice end
  return Crafting.Market()
end

local function resolve(entry, market)
  if entry.estimate then return end
  local rec = entry.meta or Crafting.Recipe(entry.line, entry.spell)
  entry.meta = rec
  if entry.catalogue and not entry.covered and entry.rank and entry.required and entry.rank < entry.required then
    entry.band = "locked"
  elseif not entry.catalogue or entry.covered or entry.required then
    entry.chance, entry.band = Crafting.Skill(rec, entry.rank, entry.cap)
  end
  local quote = Crafting.Estimate(rec, market or priceSource())
  entry.estimate = quote
  entry.quality = quote.quality
  entry.profit, entry.cost = quote.profit, quote.cost
  entry.skill = entry.chance or (entry.band == "yellow" and 0.75) or (entry.band == "green" and 0.25) or nil
end

-- Keep the direction on this navigation entry, like its filter and page.
-- Missing information always sorts last, including when losses come first.
local function sortRows(panel, rows)
  local state, bar = panel.entry or panel, panel.columns
  local key, asc = state.recipeSort, state.recipeAscending
  for _, btn in ipairs(bar.buttons) do
    local active = btn.key == key
    color(btn.label, active and "accent" or "text")
    if active then
      btn.arrow:SetRotation(asc and 0 or math.pi)
      btn.arrow:Show()
    else
      btn.arrow:Hide()
    end
  end
  local vm = panel.vm
  if not key or (vm.sortedBy == key and vm.ascending == asc) then return end
  vm.sortedBy, vm.ascending = key, asc
  for i, entry in ipairs(rows) do
    entry.order = entry.order or i
    if key == "name" then
      entry.name = ns.UI.Skin.Upper(bar.name(entry))
    else
      resolve(entry, vm.market)
    end
  end
  table.sort(rows, function(a, b)
    local x, y = a[key], b[key]
    if x == nil or y == nil then
      if x ~= y then return y == nil end
    elseif x ~= y then
      if asc then return x < y end
      return x > y
    end
    if key == "skill" and a.profit ~= b.profit then
      if a.profit == nil then return false end
      if b.profit == nil then return true end
      return a.profit > b.profit
    end
    return a.order < b.order
  end)
end

-- The first column takes all remaining space. Keep the three numeric columns
-- on identical right edges in the combined list and each recipe book.
local columns = {
  { "name", "RECIPE", 0 }, { "cost", "COST", 116 },
  { "profit", "PROFIT", 124 }, { "skill", "SKILL", 94 },
}
Book.openWidth = 58
Book.width = columns[2][3] + columns[3][3] + columns[4][3] + Book.openWidth + 8

function Book.Build(panel, repaint, name)
  local Skin = ns.UI.Skin
  local bar = CreateFrame("Frame", nil, panel.card)
  panel.columns = bar
  bar.buttons, bar.name = {}, name
  bar:SetSize(panel.width, 28)
  local fill = bar:CreateTexture(nil, "BACKGROUND")
  fill:SetAllPoints(bar)
  Skin.PaintTexture(fill, "sunken")
  local left = 0
  for i, col in ipairs(columns) do
    local btn = CreateFrame("Button", nil, bar)
    local w = i == 1 and panel.width - Book.width or col[3]
    btn.key = col[1]
    btn:SetSize(w, 28)
    btn:SetPoint("TOPLEFT", bar, "TOPLEFT", left, 0)
    btn:EnableMouse(true)
    local hover = btn:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints(btn)
    hover:SetColorTexture(0.7, 0.8, 1, 0.1)
    btn.label = Skin.Text(btn, 12, "semibold", "text")
    btn.label:SetPoint("LEFT", btn, "LEFT", i == 1 and 10 or 7, 0)
    btn.label:SetWidth(w - 26)
    btn.label:SetJustifyH(i == 1 and "LEFT" or "RIGHT")
    btn.label:SetWordWrap(false)
    btn.label:SetText(txt(col[2]))
    btn.arrow = btn:CreateTexture(nil, "OVERLAY")
    btn.arrow:SetTexture(ns.UI.Icons.Path("Arrow"))
    btn.arrow:SetSize(14, 11)
    btn.arrow:SetPoint("RIGHT", btn, "RIGHT", -3, 0)
    local c = Skin.Color("accent")
    btn.arrow:SetVertexColor(c[1], c[2], c[3])
    btn.arrow:Hide()
    btn:SetScript("OnClick", function(self)
      local state = panel.entry or panel
      if state.recipeSort == self.key then
        state.recipeAscending = not state.recipeAscending
      else
        state.recipeSort, state.recipeAscending = self.key, self.key == "name" or self.key == "cost"
      end
      panel.page = 1
      repaint(panel)
    end)
    if col[1] == "skill" then
      btn:SetScript("OnEnter", function(self)
        local tip = _G.GameTooltip
        if not (tip and tip.SetOwner and tip.AddLine) then return end
        tip:SetOwner(self, "ANCHOR_TOP")
        tip:AddLine(txt("RATE"), 1, 1, 1)
        for _, name in ipairs({ "orange", "yellow", "green", "gray" }) do
          local rgb = difficulty[name]
          tip:AddLine(txt(name), rgb[1] / 255, rgb[2] / 255, rgb[3] / 255)
        end
        tip:Show()
      end)
      btn:SetScript("OnLeave", function(self)
        local tip = _G.GameTooltip
        if tip and tip.IsOwned and tip:IsOwned(self) then tip:Hide() end
      end)
    end
    bar.buttons[i] = btn
    left = left + w
  end
  bar:Hide()
end

function Book.Prepare(panel)
  local vm, bar = panel.vm, panel.columns
  if vm.section ~= "professions" or not vm.rows[1] or not vm.rows[1].spell then
    bar:Hide()
    return false
  end
  local top = vm.group and 120 or 55
  if top ~= bar.top then
    bar:ClearAllPoints()
    bar:SetPoint("TOPLEFT", panel.card, "TOPLEFT", 16, -top)
    bar.top = top
  end
  bar:Show()
  vm.market = vm.market or priceSource()
  sortRows(panel, vm.rows)
  return true
end

local function buildValues(frame)
  local values = CreateFrame("Frame", nil, frame)
  values:SetSize(Book.width, 28)
  values:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
  local x = 0
  for i = 2, #columns do
    local col = columns[i]
    local label = ns.UI.Skin.Text(values, 12, "semibold", "value")
    label:SetWidth(col[3] - 10)
    label:SetJustifyH("RIGHT")
    label:SetPoint("LEFT", values, "LEFT", x + 2, 0)
    label:SetWordWrap(false)
    values[col[1]] = label
    x = x + col[3]
  end
  frame.recipeValues = values
  return values
end

function Book.Paint(frame, item, vm, coin)
  if not item.spell then
    if frame.recipeValues then frame.recipeValues:Hide() end
    return
  end
  resolve(item, vm.market)
  item.icon = item.estimate.icon or item.spellIcon or item.icon
  local labels = frame.recipeValues or buildValues(frame)
  labels:Show()
  labels.cost:SetText(item.cost and coin(item.cost) or "—")
  color(labels.cost, item.cost and "text" or "muted")
  labels.profit:SetText(profitLabel(item.profit, coin))
  color(labels.profit, profitColor(item.profit))
  labels.skill:SetText(skillLabel(item))
  skillColor(labels.skill, item.band)
end

local function inventory(item)
  local ok, raw = Safe.SafeCall(C_Item and C_Item.GetItemCount or _G.GetItemCount, item, false)
  local count = ok and Safe.SafeNum(raw)
  if count then return count end
  local snap = Safe.SafeTable(ns.Route and ns.Route.lastSnapshot)
  local bags = snap and Safe.SafeTable(snap.bags)
  if not bags then return end
  count = 0
  for _, stack in ipairs(bags) do
    if Safe.SafeTable(stack) and Safe.SafeNum(stack.itemId) == item then
      count = count + Safe.SafeNum(stack.count, 0)
    end
  end
  return count
end

local function sourceText(source, age)
  if source == "vendor" then return txt("SHOP") end
  source = ns.UI.PriceSource(source)
  if age and age >= 2 then return txt("SOURCE", source, age) end
  if age == 1 then return txt("YESTERDAY", source) end
  if source and not age then return source .. " · " .. ns.L.PRICE_UNDATED end
  return source or ""
end

-- A single addon-owned, mouse-transparent hover card. Other tooltip skins
-- can recompose GameTooltip from the spell and discard all custom lines.
local TIP_WIDTH = 382
local function tooltipText(parent, x, y, w, h, size, weight, tone, right)
  local f = ns.UI.Skin.Text(parent, size, weight, tone)
  f:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  f:SetSize(w, h)
  f:SetJustifyH(right and "RIGHT" or "LEFT")
  f:SetWordWrap(h > 22)
  if f.SetMaxLines then f:SetMaxLines(h > 22 and 2 or 1) end
  return f
end

local function tooltipIcon(parent, x, y, size)
  local art = parent:CreateTexture(nil, "ARTWORK")
  art:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  art:SetSize(size, size)
  if art.SetTexCoord then art:SetTexCoord(0.06, 0.94, 0.06, 0.94) end
  return art
end

local function createTip(parent)
  local Skin = ns.UI.Skin
  local tip = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  tip:Hide()
  tip:SetWidth(TIP_WIDTH)
  tip:SetFrameStrata("TOOLTIP")
  tip:SetClampedToScreen(true)
  tip:EnableMouse(false)
  Skin.Panel(tip, "window")
  -- Keep the quest tracker or chat behind this card from showing through
  -- skins that normally draw translucent windows.
  local backing = tip:CreateTexture(nil, "BORDER")
  backing:SetPoint("TOPLEFT", tip, "TOPLEFT", 3, -3)
  backing:SetPoint("BOTTOMRIGHT", tip, "BOTTOMRIGHT", -3, 3)
  local bg = Skin.Color("bg")
  backing:SetColorTexture(bg[1], bg[2], bg[3], 1)
  Skin.AccentStrip(tip)
  tip.art = tooltipIcon(tip, 14, 14, 40)
  tip.title = tooltipText(tip, 64, 12, 304, 40, 15, "semibold", "value")
  tip.subtitle = tooltipText(tip, 14, 60, 242, 18, 11, "regular", "text")
  tip.chance = tooltipText(tip, 258, 60, 110, 18, 12, "semibold", "value", true)
  tip.yield = tooltipText(tip, 14, 80, 354, 18, 11, "regular", "text")
  tip.source = tooltipText(tip, 14, 0, 354, 32, 11, "semibold", "accent")
  tip.pattern = tooltipText(tip, 14, 0, 354, 32, 11, "regular", "text")
  tip.legend = CreateFrame("Frame", nil, tip)
  tip.legend:SetSize(TIP_WIDTH - 4, 24)
  local fill = tip.legend:CreateTexture(nil, "BACKGROUND")
  fill:SetAllPoints(tip.legend)
  Skin.PaintTexture(fill, "sunken")
  tooltipText(tip.legend, 12, 3, 188, 18, 11, "semibold", "label"):SetText(txt("MATERIALS"))
  tooltipText(tip.legend, 201, 3, 165, 18, 11, "semibold", "label", true):SetText(txt("IN_BAG"))
  tip.divider = tip:CreateTexture(nil, "ARTWORK")
  tip.divider:SetSize(354, 1)
  Skin.PaintTexture(tip.divider, "borderStrong")
  tip.materials, tip.totals = {}, {}
  tip.note = tooltipText(tip, 14, 0, 354, 32, 11, "regular", "text")
  tip.hint = tooltipText(tip, 14, 0, 354, 18, 11, "regular", "label")
  return tip
end

local function place(frame, parent, x, y)
  frame:ClearAllPoints()
  frame:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  frame:Show()
end

-- A one-line label centred in a two-line FontString gets clipped by
-- the reagent header. Reserve exactly the height that is drawn.
local function sourceLine(tip, label, y, value)
  label:SetHeight(32)
  label:SetText(value)
  place(label, tip, 14, y)
  local height = label:GetStringHeight() > 18 and 32 or 18
  label:SetHeight(height)
  return y + height + 4
end

local function ingredient(tip, index, mat, y, coin)
  local slot = tip.materials[index]
  if not slot then
    slot = CreateFrame("Frame", nil, tip)
    slot:SetSize(354, 40)
    slot.art = tooltipIcon(slot, 0, 4, 31)
    slot.name = tooltipText(slot, 40, 1, 237, 18, 12, "semibold", "value")
    slot.source = tooltipText(slot, 40, 19, 181, 17, 11, "regular", "label")
    slot.count = tooltipText(slot, 277, 1, 77, 18, 12, "semibold", "value", true)
    slot.cost = tooltipText(slot, 219, 19, 135, 17, 11, "regular", "text", true)
    tip.materials[index] = slot
  end
  local name, found = ns.Names.ItemName(mat.id)
  local have = inventory(mat.id)
  slot.art:SetTexture(Crafting.Icon(mat.id) or "Interface\\Icons\\INV_Misc_QuestionMark")
  slot.name:SetText(found and name or txt("ITEM", mat.id))
  slot.count:SetText(string.format("%s / %d", have and tostring(have) or "?", mat.count))
  color(slot.count, have and (have >= mat.count and "successFg" or "negative") or "muted")
  slot.source:SetText(sourceText(mat.provider or mat.source, mat.age))
  slot.cost:SetText(mat.cost and coin(mat.cost) or txt("UNKNOWN"))
  place(slot, tip, 14, y)
end

function Book.HideTooltip(owner)
  local tip = Book.gearTip and Book.gearTip.owner == owner and Book.gearTip or Book.tip
  if tip and tip.owner == owner then
    tip.owner = nil
    tip:Hide()
  end
end

-- Price a specific, already verified product only while its recipe is
-- hovered. The two panels have separate parents and reuse their own card.
function Book.GearTooltip(owner, recipe, summary)
  local meta = recipe.meta
  if not meta or meta.product ~= recipe.id or not meta.materials or #meta.materials == 0 then return false end
  local entry = {
    meta = meta, title = summary.product, icon = summary.icon, gear = summary,
    rank = recipe.level, cap = recipe.cap, required = meta.required,
    catalogue = true, covered = recipe.known,
  }
  resolve(entry)
  return Book.Tooltip(owner, entry, ns.UI.Details.Coin)
end

function Book.Tooltip(owner, entry, coin)
  local q, meta = entry.estimate, entry.meta
  if not q or not meta then return false end
  local slot = entry.gear and "gearTip" or "tip"
  local tip = Book[slot] or createTip(owner:GetParent())
  Book[slot], tip.owner = tip, owner
  tip.art:SetTexture(q.icon or entry.icon)
  tip.title:SetText(q.name or entry.localized or entry.title)
  color(tip.title, "value")
  local c = q.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q.quality]
  if c and c.r and c.g and c.b then tip.title:SetTextColor(c.r, c.g, c.b) end
  local subtitle = txt("RATE")
  if meta.yellow and meta.gray then
    subtitle = entry.rank and entry.cap and txt("SKILL_DETAIL", entry.rank, entry.cap, meta.yellow, meta.gray)
      or txt("CAT_THRESHOLDS", meta.yellow, meta.gray)
  end
  tip.subtitle:SetText(subtitle)
  tip.chance:SetText(skillLabel(entry))
  skillColor(tip.chance, entry.band)
  local y = 84
  if q.low and q.high and q.low ~= q.high then
    tip.yield:SetText(txt("RANGE", q.low, q.high, q.low))
    tip.yield:Show()
    y = y + 20
  elseif q.low and q.low > 1 then
    tip.yield:SetText(txt("COUNT", q.low))
    tip.yield:Show()
    y = y + 20
  else
    tip.yield:Hide()
  end
  local source = entry.catalogue and not entry.gear and acquisition(meta)
  if entry.gear then
    y = sourceLine(tip, tip.source, y, entry.gear.source)
  elseif source then
    local restrictions = meta.sources and meta.sources:find("r", 1, true)
    local origin = txt("CAT_ORIGIN", source) .. (restrictions and (" · " .. txt("CAT_LIMIT")) or "")
    y = sourceLine(tip, tip.source, y, origin)
  else tip.source:Hide() end
  if entry.gear and entry.gear.detail then
    y = sourceLine(tip, tip.pattern, y, entry.gear.detail)
  elseif entry.catalogue and meta.pattern then
    local pattern, found = ns.Names.ItemName(meta.pattern)
    y = sourceLine(tip, tip.pattern, y, found and pattern or txt("ITEM", meta.pattern))
  else tip.pattern:Hide() end
  if #q.materials > 0 then
    place(tip.legend, tip, 2, y)
    y = y + 29
    for i, mat in ipairs(q.materials) do
      ingredient(tip, i, mat, y, coin)
      y = y + 40
    end
  else
    tip.legend:Hide()
  end
  for i = #q.materials + 1, #tip.materials do tip.materials[i]:Hide() end
  place(tip.divider, tip, 14, y + 3)
  y = y + 11

  local index = 0
  local function line(title, value, tone, strong)
    index = index + 1
    local f = tip.totals[index]
    if not f then
      f = CreateFrame("Frame", nil, tip)
      f:SetSize(354, 20)
      f.label = tooltipText(f, 0, 0, 217, 20, 12, "regular", "text")
      f.value = tooltipText(f, 217, 0, 137, 20, 12, "semibold", "value", true)
      tip.totals[index] = f
    end
    f.label:SetText(title)
    f.value:SetText(value)
    color(f.label, strong and "value" or "text")
    color(f.value, tone or "value")
    place(f, tip, 14, y)
    y = y + 21
  end
  line(txt("COST_LABEL"), q.cost and coin(q.cost) or "—")
  if q.pending then line(txt("PENDING"), coin(q.pending)) end
  if q.gross then
    line(txt("GROSS", sourceText(q.source, q.age)), coin(q.gross))
    if q.fee > 0 then
      line(txt("FEE", Crafting.AUCTION_CUT), "-" .. coin(q.fee), "negative")
      line(txt("NET"), coin(q.net))
    end
  end
  y = y + 3
  line(txt("PROFIT_LABEL"), profitLabel(q.profit, coin), profitColor(q.profit), true)
  for i = index + 1, #tip.totals do tip.totals[i]:Hide() end
  local note
  if #q.materials == 0 then note = txt("NO_RECIPE")
  elseif q.missing == 1 then note = txt("ONE_NEEDED")
  elseif q.missing > 1 then note = txt("NEEDED", q.missing)
  elseif not q.product then note = txt("NO_PRODUCT")
  elseif not q.gross then note = txt("NO_PRICE")
  else note = txt("BASIS") end
  tip.note:SetText(note)
  place(tip.note, tip, 14, y + 4)
  y = y + 38
  local link = not entry.gear and ns.UI.RecipeLink.Available(entry)
  if link or (q.product and (not entry.gear or entry.gear.hint)) then
    tip.hint:SetText(link and txt(q.product and "CLICK_ITEM" or "CLICK") or entry.gear and entry.gear.hint or txt("SHIFT"))
    if ns.V5 and ns.V5.live and not entry.gear then
      tip.hint:SetText((link and ns.V5.T("Clic para abrir · ","Click to open · ") or "")..
        ns.V5.T("Clic derecho para añadir a la lista","Right-click to add to list"))
    end
    place(tip.hint, tip, 14, y)
    y = y + 19
  else
    tip.hint:Hide()
  end
  tip:SetHeight(y + 9)
  tip:ClearAllPoints()
  local room = UIParent:GetWidth() * UIParent:GetEffectiveScale() / owner:GetEffectiveScale() - owner:GetRight()
  if room < TIP_WIDTH + 8 and owner:GetLeft() > room then
    tip:SetPoint("RIGHT", owner, "LEFT", -8, 0)
  else
    tip:SetPoint("LEFT", owner, "RIGHT", 8, 0)
  end
  tip:Show()
  return true
end
