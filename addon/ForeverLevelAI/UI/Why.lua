-- Forgeward - "Why this step?" panel (Lua 5.1)
-- 304 px wide panel after the design mockup (Main.dc.html), placed to the left of the HUD: a header ("Why this step?" and
-- "Utility/min"), the big utility-per-minute number, one row per reward component (label, 84x6 bar, signed value) and up
-- to three reasons. It reads step.explanation (Engine/Solver.lua BuildExplanation) and step.episode.unlockRaw.
--
-- Units. Every value of a row is PER MINUTE, on the same scale as the big number: the weighted component divided by
-- explanation.totalMinutes (weight * component / totalMinutes). The rows with a bar add up to the big number: the solver's
-- utilityPerMin = (sum of weight * component - risk penalty) / totalMinutes, and a step of an episode flagged tooHigh (a
-- quest far above the player) has its gain scaled down, which shows as its own negative row ("level too high") equal to
-- what the scale took away (gain * (1 - scale)). Two lines are neutral (no bar, no sign, never part of the sum), so no cost is invented:
--   * travel: "N min of M", the minutes of travel out of the minutes of the step (the solver has no utility cost for
--     travel: it only lengthens the divisor of the rate).
--   * opportunity: "+N/min over the alternative". BuildExplanation already makes it a utility-per-minute difference to the
--     runner-up, so it is shown as it is (not divided again), and only for the FIRST step of the route, where the
--     runner-up is a real alternative.
-- The panel is a plain frame (not secure, not a child of the HUD, which holds secure buttons): it opens, updates and
-- closes in combat. Escape closes it (UISpecialFrames).
local ADDON_NAME, ns = ...
ns = ns or {}
ns.UI = ns.UI or {}

local format = string.format

local Why = {
  panel = nil,
}

------------------------------------------------------------------------------------------------------------------
-- Layout constants (mockup values)
------------------------------------------------------------------------------------------------------------------

local PANEL_NAME = "FLAI_WhyPanel"
local WIDTH = 304
local PAD, GAP = 16, 14
local INNER_W = WIDTH - 2 * PAD
local HEADER_H = 20
local BIG_H = 34
local BAR_W, BAR_H = 84, 6
local COL_GAP = 8
local LABEL_W = 128
local VALUE_W = INNER_W - LABEL_W - COL_GAP - BAR_W - COL_GAP
local BAR_X = LABEL_W + COL_GAP
local VALUE_X = BAR_X + BAR_W + COL_GAP
local ROW_H, ROW_GAP = 18, 8
local NOTE_H = 12
local MAX_REASONS = 3
local REASON_CAP = 90 -- bytes
local REASON_LINE_H = 16
local ANCHOR_GAP = 8
local MINUS = "\226\136\146" -- U+2212 (UTF-8)

local function L(key, fallback)
  if type(ns.L) == "table" and ns.L[key] ~= nil then
    return ns.L[key]
  end
  return fallback or key
end

------------------------------------------------------------------------------------------------------------------
-- Safe readers (secret values never get compared, concatenated or converted)
------------------------------------------------------------------------------------------------------------------

local function isSecret(v)
  local check = _G.issecretvalue
  if type(check) == "function" then
    local ok, res = pcall(check, v)
    if ok and res then return true end
  end
  return false
end

-- A finite plain number, else nil.
local function plainNumber(v)
  if isSecret(v) or type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return nil end
  return v
end

local function plainString(v)
  if isSecret(v) or type(v) ~= "string" then return nil end
  return v
end

local function plainFlag(v)
  if isSecret(v) then return false end
  return v == true
end

------------------------------------------------------------------------------------------------------------------
-- Numbers and text
------------------------------------------------------------------------------------------------------------------

-- Rounds half away from zero.
local function round(v)
  if v >= 0 then return math.floor(v + 0.5) end
  return -math.floor(-v + 0.5)
end
Why.Round = round

-- "+520" / "-80" with the real minus sign (U+2212); `plus` false drops the plus (the big number).
function Why.FormatSigned(v, plus)
  local n = round(v)
  if n < 0 then return MINUS .. format("%d", -n) end
  if n > 0 and plus then return "+" .. format("%d", n) end
  return format("%d", n)
end

-- One reason of the solver as a safe one-line text: escape sequences and pipes removed, line breaks flattened, at most
-- REASON_CAP bytes (cut on a whole letter, then "..."). nil when nothing is left (or it is not a plain string).
function Why.SanitizeReason(text)
  local s = plainString(text)
  if not s then return nil end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", "")
  s = s:gsub("|r", "")
  s = s:gsub("|H[^|]*|h", "")
  s = s:gsub("|h", "")
  s = s:gsub("|T[^|]*|t", "")
  s = s:gsub("|n", " ")
  s = s:gsub("|", "")
  s = s:gsub("%c", " ")
  s = s:gsub("%s+", " ")
  s = s:gsub("^ ", ""):gsub(" $", "")
  if s == "" then return nil end
  if #s > REASON_CAP then
    local cut = s:sub(1, REASON_CAP - 3)
    while #cut > 0 do
      local b = cut:byte(#cut)
      if b >= 0x80 and b < 0xC0 then
        cut = cut:sub(1, -2) -- a continuation byte: keep backing up to the start of the letter
      elseif b >= 0xC0 then
        cut = cut:sub(1, -2) -- the start of a letter that is cut: drop it whole
        break
      else
        break
      end
    end
    s = cut .. "..."
  end
  return s
end

-- The text of reason `i` of an explanation, in the language of the client. The solver names a locale key and the values
-- (explanation.reasonItems[i] = { key, fmt, args }, the English format as fallback); explanation.reasons[i] is the same
-- reason as an English string, used for a plan made without items. The caller still cleans the text (SanitizeReason).
local function reasonItemText(item)
  if type(item) ~= "table" or isSecret(item) then return nil end
  local key, fmt, args = plainString(item.key), plainString(item.fmt), item.args
  if not key then return nil end
  if type(args) ~= "table" then args = {} end
  local values = {}
  for n = 1, #args do values[n] = args[n] end
  -- the name of the strategy in the fallback reason is the localized preset name
  if key == "REASON_FALLBACK" then
    local HUD = ns.UI and ns.UI.HUD
    if HUD and type(HUD.PresetName) == "function" and type(values[1]) == "string" then
      values[1] = HUD.PresetName(values[1])
    end
  end
  local text = L(key, fmt)
  for _, candidate in ipairs({ text, fmt }) do
    if type(candidate) == "string" then
      local ok, res = pcall(format, candidate, unpack(values, 1, #args))
      if ok then return res end
    end
  end
  return nil
end

function Why.ReasonText(exp, i)
  if type(exp) ~= "table" then return nil end
  local items = type(exp.reasonItems) == "table" and exp.reasonItems or nil
  local text = items and reasonItemText(items[i]) or nil
  if text then return text end
  local reasons = type(exp.reasons) == "table" and exp.reasons or nil
  return reasons and plainString(reasons[i]) or nil
end

-- How many reasons an explanation has (the longer of the two lists).
function Why.ReasonCount(exp)
  if type(exp) ~= "table" then return 0 end
  local a = type(exp.reasons) == "table" and #exp.reasons or 0
  local b = type(exp.reasonItems) == "table" and #exp.reasonItems or 0
  return a > b and a or b
end

------------------------------------------------------------------------------------------------------------------
-- Model: the rows of one explanation
------------------------------------------------------------------------------------------------------------------

local COMPONENT_KEYS = {
  "questXp", "mobXp", "gearEqXp", "goldEqXp", "profEqXp", "unlockEqXp", "repEqXp", "compEqXp",
  "riskPenaltyXp", "travelSeconds", "opportunityCost",
}

-- The positive rows in the order of the mockup: key, explanation field, weight key, label key and its fallback.
local POSITIVE_ROWS = {
  { key = "questXp", field = "questXp", weight = "xp", label = "WHY_ROW_QUEST_XP", fallback = "Quest XP" },
  { key = "mobXp", field = "mobXp", weight = "xp", label = "WHY_ROW_MOB_XP", fallback = "Mob XP" },
  { key = "gear", field = "gearEqXp", weight = "gear", label = "WHY_ROW_GEAR", fallback = "Gear eq. XP", unknownFlag = "gearUnknown" },
  { key = "gold", field = "goldEqXp", weight = "gold", label = "WHY_ROW_GOLD", fallback = "Gold" },
  { key = "unlock", field = "unlockEqXp", weight = "unlock", label = "WHY_ROW_UNLOCK", fallback = "Unlocks" },
  { key = "rep", field = "repEqXp", weight = "rep", label = "WHY_ROW_REP", fallback = "Reputation", unknownFlag = "repUnknown" },
  { key = "prof", field = "profEqXp", weight = "prof", label = "WHY_ROW_PROF", fallback = "Professions" },
  { key = "comp", field = "compEqXp", weight = "comp", label = "WHY_ROW_COMP", fallback = "Completion" },
}

local MAX_ROWS = #POSITIVE_ROWS + 4 -- the positives, "level too high", risk, travel, opportunity

-- One decimal at most, without a trailing ".0" ("2", "1.5"). nil when it rounds to nothing.
local function minutesText(v)
  local tenths = math.floor(v * 10 + 0.5)
  if tenths <= 0 then return nil end
  if tenths % 10 == 0 then return format("%d", tenths / 10) end
  return format("%.1f", tenths / 10)
end

-- Why.BuildModel(step, index) -> {
--   empty = bool, utilityPerMin = number|nil, minutes = number,
--   rows = { { key, label, value (per minute, signed), unknown = bool, note = string|nil, ratio = 0..1,
--              neutral = true and text = string for the lines without a bar (travel, opportunity; full = text is the whole line) } },
--   reasons = { string... } }
-- `index` is the place of the step in the route (default 1): the opportunity line exists only for the first step.
-- A step with no explanation, or one with no readable number, is `empty`.
function Why.BuildModel(step, index)
  local model = { empty = true, minutes = 1, rows = {}, reasons = {} }
  local exp = type(step) == "table" and type(step.explanation) == "table" and step.explanation or nil
  if not exp then return model end

  local upm = plainNumber(exp.utilityPerMin)
  local hasData = upm ~= nil
  for _, k in ipairs(COMPONENT_KEYS) do
    if plainNumber(exp[k]) ~= nil then hasData = true end
  end
  if not hasData then return model end
  model.empty = false
  model.utilityPerMin = upm

  -- per minute: the solver clamps totalMinutes to at least 0.25; a missing one (hand-made data) reads as one minute
  local total = plainNumber(exp.totalMinutes)
  local minutes = (total ~= nil and total > 0) and total or 1
  model.minutes = minutes

  local weights = type(exp.weights) == "table" and exp.weights or {}
  local function weightOf(k)
    return plainNumber(weights[k]) or 1
  end

  local episode = type(step.episode) == "table" and step.episode or nil
  local rows = model.rows
  local gain = 0 -- per minute, before the tooHigh scale (every weighted component, hidden rows included)
  for _, spec in ipairs(POSITIVE_ROWS) do
    local weight = weightOf(spec.weight)
    local component = plainNumber(exp[spec.field]) or 0
    local value = weight * component / minutes
    gain = gain + value
    local label = L(spec.label, spec.fallback)
    if round(value) ~= 0 then
      local row = { key = spec.key, label = label, value = value, unknown = false }
      if spec.key == "unlock" then
        -- what the cap hid: the uncapped chain value, weighted and per minute like the row itself
        local raw = plainNumber(exp.unlockRaw) or (episode and plainNumber(episode.unlockRaw)) or nil
        local capped = plainNumber(exp.unlockEqXp) or 0
        if raw ~= nil and raw > capped then
          local chain = round(weight * (raw - capped) / minutes)
          if chain >= 1 then
            row.note = format(L("WHY_CHAIN_NOTE", "(+%d in chain)"), chain)
          end
        end
      end
      rows[#rows + 1] = row
    elseif spec.unknownFlag and plainFlag(exp[spec.unknownFlag]) then
      rows[#rows + 1] = { key = spec.key, label = label, value = 0, unknown = true }
    end
  end

  local risk = plainNumber(exp.riskPenaltyXp)
  local riskPerMin = (risk ~= nil and risk > 0) and (risk / minutes) or 0

  -- a quest far above the player (the episode is flagged tooHigh): the solver counts only a fraction of its gain. The row is
  -- what that scale took away: gain * (1 - Solver.TOO_HIGH_UTILITY_SCALE), per minute, from the components (never a residual
  -- of the rate, which would hide any error). Without the solver's constant the row is left out: the scale is not guessed.
  local Solver = ns.Engine and ns.Engine.Solver
  local scale = Solver and plainNumber(Solver.TOO_HIGH_UTILITY_SCALE) or nil
  if scale ~= nil and episode and plainFlag(episode.tooHigh) and gain > 0 then
    local lost = gain * (1 - scale)
    if round(lost) ~= 0 and lost > 0 then
      rows[#rows + 1] = { key = "tooHigh", label = L("WHY_ROW_TOO_HIGH", "Level too high"), value = -lost, unknown = false }
    end
  end

  if riskPerMin > 0 and round(riskPerMin) ~= 0 then
    rows[#rows + 1] = { key = "risk", label = L("WHY_ROW_RISK", "Risk"), value = -riskPerMin, unknown = false }
  end

  -- neutral lines: no bar, no sign, not part of the sum
  local travelSeconds = plainNumber(exp.travelSeconds)
  if travelSeconds ~= nil and travelSeconds > 0 and total ~= nil and total > 0 then
    local travelText, totalText = minutesText(travelSeconds / 60), minutesText(total)
    if travelText and totalText then
      rows[#rows + 1] = {
        key = "travel",
        label = L("WHY_ROW_TRAVEL", "Travel"),
        neutral = true,
        text = format(L("WHY_TRAVEL_OF", "%s min of %s"), travelText, totalText),
      }
    end
  end
  local opportunity = plainNumber(exp.opportunityCost)
  if (index == nil or index == 1) and opportunity ~= nil and round(opportunity) >= 1 then
    -- already per minute: not divided again
    local text = format(L("WHY_OPP_LINE", "+%d/min over the alternative"), round(opportunity))
    rows[#rows + 1] = { key = "opp", label = text, neutral = true, full = true, text = text }
  end

  -- bar widths: |value| over the largest |value| of the rows that draw a bar
  local largest = 0
  for _, row in ipairs(rows) do
    if not row.unknown and not row.neutral and math.abs(row.value) > largest then largest = math.abs(row.value) end
  end
  for _, row in ipairs(rows) do
    row.ratio = (not row.unknown and not row.neutral and largest > 0) and (math.abs(row.value) / largest) or 0
  end

  -- up to three reasons
  for i = 1, Why.ReasonCount(exp) do
    if #model.reasons >= MAX_REASONS then break end
    local clean = Why.SanitizeReason(Why.ReasonText(exp, i))
    if clean then model.reasons[#model.reasons + 1] = clean end
  end
  return model
end

------------------------------------------------------------------------------------------------------------------
-- Panel
------------------------------------------------------------------------------------------------------------------

local function place(widget, x, y)
  widget:ClearAllPoints()
  widget:SetPoint("TOPLEFT", Why.panel, "TOPLEFT", x, -y)
end

local function setColor(fs, key)
  local c = ns.UI.Skin.Colors[key]
  fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
end

local function addToSpecialFrames()
  if type(_G.UISpecialFrames) ~= "table" then return end
  for _, name in ipairs(_G.UISpecialFrames) do
    if name == PANEL_NAME then return end
  end
  table.insert(_G.UISpecialFrames, PANEL_NAME)
end

-- Creates the panel (once). Plain frame, child of UIParent, hidden.
function Why:Ensure()
  if self.panel then return self.panel end
  local Skin = ns.UI.Skin
  local p = CreateFrame("Frame", PANEL_NAME, UIParent, "BackdropTemplate")
  p:SetSize(WIDTH, 200)
  p:SetClampedToScreen(true)
  Skin.Panel(p, "hud")
  p:Hide()
  self.panel = p

  p.title = Skin.Text(p, 15, "semibold", "value")
  p.unitLabel = Skin.Text(p, 11, "regular", "label")
  p.unitLabel:SetJustifyH("RIGHT")
  p.big = Skin.Text(p, 28, "bold", "accent")
  p.caption = Skin.Text(p, 12, "regular", "text")
  p.empty = Skin.Text(p, 12, "regular", "muted")
  p.empty:SetWidth(INNER_W)
  p.divider = Skin.Divider(p)
  p.reasonsLabel = Skin.Label(p, "")

  p.rows = {}
  for i = 1, MAX_ROWS do
    local row = {}
    row.label = Skin.Text(p, 12, "regular", "label")
    row.label:SetWidth(LABEL_W)
    if row.label.SetWordWrap then row.label:SetWordWrap(false) end
    row.bar = Skin.Bar(p, BAR_W, BAR_H, "positive")
    row.value = Skin.Text(p, 12, "semibold", "value")
    row.value:SetJustifyH("RIGHT")
    row.note = Skin.Text(p, 10, "regular", "muted")
    row.label:Hide()
    row.bar:Hide()
    row.value:Hide()
    row.note:Hide()
    p.rows[i] = row
  end
  p.reasons = {}
  for i = 1, MAX_REASONS do
    local fs = Skin.Text(p, 12, "regular", "text")
    fs:SetWidth(INNER_W)
    if fs.SetWordWrap then fs:SetWordWrap(true) end
    fs:Hide()
    p.reasons[i] = fs
  end
  p.big:Hide()
  p.caption:Hide()
  p.empty:Hide()
  p.divider:Hide()
  p.reasonsLabel:Hide()

  addToSpecialFrames()
  return p
end

-- Whether the panel and its gap fit between the left screen edge and the anchor (the HUD). Both sides are in screen
-- units: the anchor's left edge is in its own scale, the panel is a plain child of UIParent. When the client cannot say
-- where the anchor is (not placed yet), the usual left side is kept.
local function roomOnLeft(anchor)
  if type(anchor.GetLeft) ~= "function" then return true end
  local okLeft, rawLeft = pcall(anchor.GetLeft, anchor)
  local left = okLeft and plainNumber(rawLeft) or nil
  if left == nil then return true end
  local anchorScale = type(anchor.GetEffectiveScale) == "function" and plainNumber(anchor:GetEffectiveScale()) or 1
  local ui = _G.UIParent
  local uiScale = ui and type(ui.GetEffectiveScale) == "function" and plainNumber(ui:GetEffectiveScale()) or 1
  return left * anchorScale >= (WIDTH + ANCHOR_GAP) * uiScale
end

-- To the left of the anchor; to its right when the anchor is too near the left screen edge for that.
local function anchorPanel(self)
  local p = self.panel
  p:ClearAllPoints()
  if self._anchor then
    if roomOnLeft(self._anchor) then
      p:SetPoint("TOPRIGHT", self._anchor, "TOPLEFT", -ANCHOR_GAP, 0)
    else
      p:SetPoint("TOPLEFT", self._anchor, "TOPRIGHT", ANCHOR_GAP, 0)
    end
  else
    p:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  end
end

local function hideRows(p, from)
  for i = from, #p.rows do
    local row = p.rows[i]
    row.label:Hide()
    row.bar:Hide()
    row.value:Hide()
    row.note:Hide()
  end
end

-- Builds the model of `step` and lays the whole panel out again (shown or not).
function Why:_render(step)
  local p = self:Ensure()
  local model = Why.BuildModel(step, self.index)
  self.model = model
  local Skin = ns.UI.Skin

  p.title:SetText(L("WHY_TITLE", "Why this step?"))
  place(p.title, PAD, PAD + 1)
  p.unitLabel:SetText(L("WHY_UTILITY_MIN", "Utility/min"))
  p.unitLabel:ClearAllPoints()
  p.unitLabel:SetPoint("TOPRIGHT", p, "TOPRIGHT", -PAD, -(PAD + 4))
  local y = PAD + HEADER_H + GAP

  if model.empty then
    p.big:Hide()
    p.caption:Hide()
    hideRows(p, 1)
    p.divider:Hide()
    p.reasonsLabel:Hide()
    for _, fs in ipairs(p.reasons) do fs:Hide() end
    p.empty:SetText(L("WHY_EMPTY", "No data for this step"))
    place(p.empty, PAD, y)
    p.empty:Show()
    p:SetHeight(y + REASON_LINE_H + PAD)
    return model
  end
  p.empty:Hide()

  -- the big number and its caption
  p.big:SetText(model.utilityPerMin ~= nil and Why.FormatSigned(model.utilityPerMin, false) or "--")
  place(p.big, PAD, y)
  p.big:Show()
  p.caption:SetText(L("WHY_BIG_CAPTION", "equivalent XP per minute"))
  p.caption:ClearAllPoints()
  p.caption:SetPoint("BOTTOMLEFT", p.big, "BOTTOMRIGHT", 8, 5)
  p.caption:Show()
  y = y + BIG_H + GAP

  -- the component rows
  local shown = 0
  for i, row in ipairs(model.rows) do
    local w = p.rows[i]
    if not w then break end
    shown = i
    w.key = row.key
    w.label:SetText(row.label)
    w.label:SetWidth(row.full and INNER_W or LABEL_W)
    setColor(w.label, row.full and "text" or "label")
    place(w.label, PAD, y + 2)
    w.label:Show()
    w.value:ClearAllPoints()
    if row.full then
      -- a whole line of text (the opportunity line): no bar, no value
      w.bar:Hide()
      w.value:SetText("")
      w.value:Hide()
    elseif row.neutral then
      -- a text in place of the bar and the value (travel): no bar, no sign
      w.bar:Hide()
      w.value:SetWidth(VALUE_W + COL_GAP + BAR_W)
      w.value:SetPoint("TOPLEFT", p, "TOPLEFT", PAD + BAR_X, -(y + 2))
      w.value:SetText(row.text)
      setColor(w.value, "muted")
    elseif row.unknown then
      w.bar:Hide()
      w.value:SetWidth(VALUE_W + COL_GAP + BAR_W)
      w.value:SetPoint("TOPLEFT", p, "TOPLEFT", PAD + BAR_X, -(y + 2))
      w.value:SetText(L("WHY_NO_DATA", "no data"))
      setColor(w.value, "muted")
    else
      local negative = row.value < 0
      w.bar:SetFillColor(negative and "negative" or "positive")
      w.bar:SetValue(row.ratio)
      place(w.bar, PAD + BAR_X, y + math.floor((ROW_H - BAR_H) / 2))
      w.bar:Show()
      w.value:SetWidth(VALUE_W)
      w.value:SetPoint("TOPLEFT", p, "TOPLEFT", PAD + VALUE_X, -(y + 2))
      w.value:SetText(Why.FormatSigned(row.value, true))
      setColor(w.value, negative and "negative" or "positive")
    end
    if not row.full then w.value:Show() end
    local height = ROW_H
    if row.note then
      w.note:SetText(row.note)
      place(w.note, PAD, y + ROW_H)
      w.note:Show()
      height = height + NOTE_H
    else
      w.note:SetText("")
      w.note:Hide()
    end
    y = y + height + ROW_GAP
  end
  hideRows(p, shown + 1)
  if shown > 0 then y = y - ROW_GAP end

  -- the reasons
  if #model.reasons > 0 then
    y = y + GAP
    place(p.divider, PAD, y)
    p.divider:SetWidth(INNER_W)
    p.divider:Show()
    y = y + 1 + 12
    p.reasonsLabel:SetText(Skin.Upper(L("WHY_REASONS", "Reasons")))
    place(p.reasonsLabel, PAD, y)
    p.reasonsLabel:Show()
    y = y + 12 + 6
    for i = 1, MAX_REASONS do
      local fs = p.reasons[i]
      local text = model.reasons[i]
      if text then
        fs:SetText(text)
        local h = plainNumber(fs.GetStringHeight and fs:GetStringHeight()) or REASON_LINE_H
        h = math.max(REASON_LINE_H, math.min(2 * REASON_LINE_H, h))
        fs:SetHeight(h)
        place(fs, PAD, y)
        fs:Show()
        y = y + h + 6
      else
        fs:Hide()
      end
    end
    y = y - 6
  else
    p.divider:Hide()
    p.reasonsLabel:Hide()
    for _, fs in ipairs(p.reasons) do fs:Hide() end
  end

  p:SetHeight(y + PAD)
  return model
end

-- Opens the panel for `step`, the `index`-th of the route (default 1), to the left of `anchor` (the HUD frame; kept for the
-- next calls). The index is kept (Why.index) so a route change redraws the panel for the same place of the route.
function Why:Show(step, anchor, index)
  local p = self:Ensure()
  self.index = index or 1
  if anchor ~= nil then self._anchor = anchor end
  anchorPanel(self)
  self:_render(step)
  p:Show()
  return p
end

-- The HUD moved or changed scale: pick the side again (the panel follows the HUD by its anchor either way).
function Why:Reanchor()
  if not self.panel or not self._anchor then return false end
  anchorPanel(self)
  return true
end

-- Redraws while open (the route changed); nothing happens while closed.
function Why:Update(step, index)
  if not self.panel or not self.panel:IsShown() then return false end
  if index ~= nil then self.index = index end
  self:_render(step)
  return true
end

function Why:Hide()
  if self.panel then self.panel:Hide() end
end

function Why:IsShown()
  return self.panel ~= nil and self.panel:IsShown() and true or false
end

function Why:Toggle(step, anchor, index)
  if self:IsShown() then
    self:Hide()
    return false
  end
  self:Show(step, anchor, index)
  return true
end

ns.UI.Why = Why
ns.Why = Why
