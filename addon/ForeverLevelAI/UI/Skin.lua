-- Forgeward - UI skin (Lua 5.1)
-- Every FontString, Button, EditBox, bar, switch and slider the addon draws goes through these constructors so
-- that a font is ALWAYS assigned (SetText on a font-less widget raises "Font not set" in the client) and the
-- window, the HUD and the arrow share one look: the tokens of the design mockup, one configurable accent and the
-- Manrope fonts (with the client font as a fallback when a font file is missing).
--
-- Original code: flat colour textures and plain backdrops only (the client has no corner radius, so the radii of
-- the mockup are kept as documentation: panel 10, card 8, button 6, pill 11).
-- Combat-safe: nothing here creates a secure frame or calls a protected function. The only secure frame is the
-- one a caller asks for explicitly with a template (the old Skin.Button signature keeps that option).
-- Adapter-ready: every constructor is reached through Skin.impl, so a later adapter (e.g. DaylightUI) can replace
-- impl.Button, impl.Bar, ... without touching the callers.
local ADDON_NAME, ns = ...
ns = ns or {}
ns.UI = ns.UI or {}

local Skin = {}
local impl = {}
Skin.impl = impl

------------------------------------------------------------------------------------------------------------------
-- Colour tokens
------------------------------------------------------------------------------------------------------------------

-- Skin.Hex("#RRGGBB") (the # is optional) -> r, g, b as 0-1 floats; returns nothing for anything else.
local function hexToRGB(h)
  if type(h) ~= "string" then return end
  local body = h:match("^#?(%x%x%x%x%x%x)$")
  if not body then return end
  return tonumber(body:sub(1, 2), 16) / 255, tonumber(body:sub(3, 4), 16) / 255, tonumber(body:sub(5, 6), 16) / 255
end
Skin.Hex = hexToRGB

local function token(h, a)
  local r, g, b = hexToRGB(h)
  return { r, g, b, a or 1 }
end

local DEFAULT_ACCENT_KEY = "amber"

-- Skin.Colors: every token as { r, g, b, a } (0-1 floats). Colors.accent is updated in place by SetAccent.
local Colors = {
  bg = token("#14161a"),
  card = token("#1b1e23"),
  sunken = token("#101216"),
  border = token("#2a2e35"),
  borderStrong = token("#343943"),
  borderCheck = token("#454b56"),
  value = token("#f4f1ec"),
  text = token("#d9d4cc"),
  label = token("#b9a487"),
  muted = token("#8d8a84"), -- 4.5:1 or better on bg, card and button (the mockup #8b8882 was 4.47 on button)
  button = token("#1f2329"),
  positive = token("#7fb2ea"),
  negative = token("#d98a7c"),
  successBg = token("#23382a"),
  successFg = token("#8fd3a0"),
  hud = token("#14161a", 0.94),
  accent = token("#F0A35E"),
}
Skin.Colors = Colors

local accentColor -- defined with the accent below: the accent is always resolved, never read stale

local function colorOf(key)
  if key == "accent" then return accentColor() end
  return Colors[key] or Colors.text
end

------------------------------------------------------------------------------------------------------------------
-- Accent (configurable, persisted in ForeverLevelAIDB.ui.accent)
------------------------------------------------------------------------------------------------------------------

Skin.AccentOptions = { amber = "#F0A35E", rose = "#E8789A", blue = "#7FB6E8", green = "#8FCF9B" }
Skin.AccentKeys = { "amber", "rose", "blue", "green" }

local memAccent = DEFAULT_ACCENT_KEY -- used when there are no SavedVariables (yet)

-- Only the four options are valid: an option key ("blue") or the exact hex of one of them. Returns the option's
-- #RRGGBB string and its key (the value to store); nothing for anything else.
local function resolveAccent(v)
  if type(v) ~= "string" then return end
  local key = v:lower()
  if Skin.AccentOptions[key] then return Skin.AccentOptions[key], key end
  local up = v:upper()
  for _, optionKey in ipairs(Skin.AccentKeys) do
    if Skin.AccentOptions[optionKey] == up then return up, optionKey end
  end
end

local function savedAccent()
  local db = _G.ForeverLevelAIDB
  if type(db) == "table" and type(db.ui) == "table" then return db.ui.accent end
end

-- An adapter (SkinDaylight.lua) can install an accent source: a function returning r, g, b (0-1). While one is
-- installed and returns a valid colour it wins over the saved option; if it fails, the saved option applies.
local accentSource

function Skin.SetAccentSource(fn)
  accentSource = type(fn) == "function" and fn or nil
end

local function fromAccentSource()
  if not accentSource then return end
  local ok, r, g, b = pcall(accentSource)
  if not ok or type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return end
  if r ~= r or g ~= g or b ~= b or r < 0 or r > 1 or g < 0 or g > 1 or b < 0 or b > 1 then return end
  local hex = string.format("#%02X%02X%02X", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
  return r, g, b, hex
end

-- Skin.GetAccent() -> r, g, b, "#RRGGBB". The accent source (when installed) wins, then the saved value; a missing
-- or corrupt one falls back to the default.
function Skin.GetAccent()
  local r, g, b, hex = fromAccentSource()
  if not r then
    hex = resolveAccent(savedAccent()) or resolveAccent(memAccent) or Skin.AccentOptions[DEFAULT_ACCENT_KEY]
    r, g, b = hexToRGB(hex)
  end
  local c = Colors.accent
  c[1], c[2], c[3], c[4] = r, g, b, 1
  return r, g, b, hex
end

-- The accent colour table, refreshed from the saved value first. SavedVariables load after this file, so every
-- painter goes through here instead of reading Colors.accent directly.
accentColor = function()
  Skin.GetAccent()
  return Colors.accent
end

-- Widgets that show the accent register a painter here; SetAccent repaints them all. (Frames are never freed by
-- the client, so a strong table does not leak anything that would otherwise go away.)
local accentPainters = {}

local function onAccent(obj, paint)
  accentPainters[obj] = paint
  paint()
end

-- Skin.RefreshAccent(): re-read the accent (saved option or accent source) and repaint every widget showing it.
function Skin.RefreshAccent()
  Skin.GetAccent()
  for _, paint in pairs(accentPainters) do paint() end
end

-- Skin.OnAccent(obj, paint): the same registration the built-in widgets use, for an adapter's own accent painters.
Skin.OnAccent = onAccent

-- Skin.Color(key) -> the colour token { r, g, b, a } (the live accent for "accent"; unknown keys give the text colour).
Skin.Color = colorOf

-- Skin.SetAccent(optionKey | exact option hex) -> true when accepted (and saved), false when invalid.
function Skin.SetAccent(v)
  local hex, stored = resolveAccent(v)
  if not hex then return false end
  memAccent = stored
  local db = _G.ForeverLevelAIDB
  if type(db) == "table" then
    if type(db.ui) ~= "table" then db.ui = {} end
    db.ui.accent = stored
  end
  Skin.GetAccent()
  for _, paint in pairs(accentPainters) do paint() end
  return true
end

------------------------------------------------------------------------------------------------------------------
-- Fonts: Manrope by weight, the client font as a fallback
------------------------------------------------------------------------------------------------------------------

local FONT_DIR = "Interface\\AddOns\\ForeverLevelAI\\Media\\Fonts\\"
local FALLBACK_FONT_FILE = "Fonts\\FRIZQT__.TTF"
local WEIGHT_FILES = {
  regular = "Manrope-Regular.ttf",
  semibold = "Manrope-SemiBold.ttf",
  bold = "Manrope-Bold.ttf",
}
local WEIGHT_ALIASES = {
  regular = "regular", normal = "regular", [400] = "regular",
  semibold = "semibold", [600] = "semibold",
  bold = "bold", [700] = "bold",
}
local DEFAULT_SIZE = 12

local TEXT_FONT_OBJECT = "GameFontHighlight"
local FALLBACK_FONT_OBJECT = "GameFontNormal"
local EDIT_FONT_OBJECT = "ChatFontNormal"

local function fontObject(name)
  return _G[name]
end

local function weightOf(w)
  if type(w) == "string" then w = w:lower() end
  return WEIGHT_ALIASES[w]
end

local function sizeOf(size)
  if type(size) == "number" and size > 0 then return size end
  return DEFAULT_SIZE
end

local fontCache = {} -- "weight/size" -> font object
local fontSource = {} -- weight -> "manrope" | "client"

local function trySetFont(fo, path, size)
  local ok, res = pcall(fo.SetFont, fo, path, size, "")
  return ok and res ~= false
end

local function loadFont(fo, weight, size)
  if trySetFont(fo, FONT_DIR .. WEIGHT_FILES[weight], size) then
    if fontSource[weight] == nil then fontSource[weight] = "manrope" end
    return
  end
  -- The file is missing (SetFont returned false) or the client refused it (error): use the client font.
  fontSource[weight] = "client"
  if not trySetFont(fo, _G.STANDARD_TEXT_FONT or FALLBACK_FONT_FILE, size) then
    trySetFont(fo, FALLBACK_FONT_FILE, size)
  end
end

-- Skin.Font(size, weight) -> a cached font object. weight: "regular" | "semibold" | "bold" (or 400 / 600 / 700).
function Skin.Font(size, weight)
  local w = weightOf(weight) or "regular"
  local s = sizeOf(size)
  local key = w .. "/" .. tostring(s)
  local cached = fontCache[key]
  if cached then return cached end
  local okCreate, fo = pcall(CreateFont, "FLAI_Font_" .. w .. "_" .. tostring(s):gsub("%.", "_"))
  if not okCreate or type(fo) ~= "table" then
    -- no font object could be built: a Blizzard one still keeps SetText from failing
    fo = fontObject(FALLBACK_FONT_OBJECT) or fontObject(TEXT_FONT_OBJECT)
    fontCache[key] = fo
    return fo
  end
  loadFont(fo, w, s)
  fontCache[key] = fo
  return fo
end

-- Skin.FontSource(weight) -> "manrope" or "client" (the fallback is in use for that weight).
function Skin.FontSource(weight)
  local w = weightOf(weight) or "regular"
  if fontSource[w] == nil then Skin.Font(DEFAULT_SIZE, w) end
  return fontSource[w]
end

local colorFontCache = {}
local colorFontKeys = {} -- colour font object -> token key, so a style change can recolour it
local textKeys = setmetatable({}, { __mode = "k" }) -- Skin-built FontString -> token key (weak: dead texts go away)

-- Skin.TrackText(fs, colorKey): register a FontString coloured with a token so RepaintColors reaches it (the
-- adapter registers the texts it builds through DaylightUI the same way).
function Skin.TrackText(fs, colorKey)
  if fs and colorKey then textKeys[fs] = colorKey end
  return fs
end

-- Skin.RepaintColors(): recolour every Skin-built text and cached colour font from the current tokens.
function Skin.RepaintColors()
  for fs, key in pairs(textKeys) do
    local c = colorOf(key)
    fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
  end
  for fo, key in pairs(colorFontKeys) do
    local c = colorOf(key)
    fo:SetTextColor(c[1], c[2], c[3], c[4] or 1)
  end
end

-- A font object of one size and weight with its text colour (a Button's font or an EditBox's text colour).
local function colorFont(size, weight, colorKey)
  local w = weightOf(weight) or "regular"
  local s = sizeOf(size)
  local key = w .. "/" .. tostring(s) .. "/" .. tostring(colorKey)
  local cached = colorFontCache[key]
  if cached then return cached end
  local base = Skin.Font(s, w)
  local okCreate, fo = pcall(CreateFont, "FLAI_ColorFont_" .. w .. "_" .. tostring(s):gsub("%.", "_") .. "_" .. tostring(colorKey))
  if not okCreate or type(fo) ~= "table" then
    colorFontCache[key] = base
    return base
  end
  if fo.SetFontObject then fo:SetFontObject(base) end
  colorFontCache[key] = fo
  colorFontKeys[fo] = colorKey
  if colorKey == "accent" then
    onAccent(fo, function()
      local c = accentColor()
      fo:SetTextColor(c[1], c[2], c[3], c[4] or 1)
    end)
  else
    local c = colorOf(colorKey)
    fo:SetTextColor(c[1], c[2], c[3], c[4] or 1)
  end
  return fo
end

------------------------------------------------------------------------------------------------------------------
-- Painting helpers
------------------------------------------------------------------------------------------------------------------

local WHITE = "Interface\\Buttons\\WHITE8X8"

local function setTexColor(t, c)
  t:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
end

local function paintTexture(t, colorKey)
  if colorKey == "accent" then
    onAccent(t, function() setTexColor(t, accentColor()) end)
  else
    accentPainters[t] = nil
    setTexColor(t, colorOf(colorKey))
  end
end

-- Bind an existing decoration to a skin colour, including accent changes.
Skin.PaintTexture = paintTexture

local function lighten(c, amount)
  return { c[1] + (1 - c[1]) * amount, c[2] + (1 - c[2]) * amount, c[3] + (1 - c[3]) * amount, c[4] }
end

local function tint(c, alpha)
  return { c[1], c[2], c[3], alpha }
end

local function newBackdrop()
  return {
    bgFile = WHITE,
    edgeFile = WHITE,
    edgeSize = 1,
    insets = { left = 1, right = 1, top = 1, bottom = 1 },
  }
end

-- Fills a frame with `bg` and outlines it with `border` (colour arrays). Uses the backdrop when the frame has one
-- (created with "BackdropTemplate"); otherwise falls back to a background texture and four 1 px edge textures.
local function paintBox(frame, bg, border)
  if frame.SetBackdrop then
    if not frame._flaiBackdrop then
      frame:SetBackdrop(newBackdrop())
      frame._flaiBackdrop = true
    end
    frame:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 1)
    frame:SetBackdropBorderColor(border[1], border[2], border[3], border[4] or 1)
    return
  end
  local fb = frame._flaiBox
  if not fb then
    fb = {}
    fb.bg = frame:CreateTexture(nil, "BACKGROUND")
    fb.bg:SetAllPoints(frame)
    fb.top = frame:CreateTexture(nil, "BORDER")
    fb.top:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    fb.top:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    fb.top:SetHeight(1)
    fb.bottom = frame:CreateTexture(nil, "BORDER")
    fb.bottom:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    fb.bottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    fb.bottom:SetHeight(1)
    fb.left = frame:CreateTexture(nil, "BORDER")
    fb.left:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    fb.left:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    fb.left:SetWidth(1)
    fb.right = frame:CreateTexture(nil, "BORDER")
    fb.right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    fb.right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    fb.right:SetWidth(1)
    frame._flaiBox = fb
  end
  setTexColor(fb.bg, bg)
  setTexColor(fb.top, border)
  setTexColor(fb.bottom, border)
  setTexColor(fb.left, border)
  setTexColor(fb.right, border)
end

------------------------------------------------------------------------------------------------------------------
-- Text
------------------------------------------------------------------------------------------------------------------

-- impl.Text(parent, size, kind, colorKey, name) -> FontString.
-- kind: a weight ("regular" | "semibold" | "bold" | 400 | 600 | 700; nil = regular) for a Manrope text in the text
-- colour (or `colorKey`), or the name of a Blizzard font object (the old behaviour: that font, size optional).
function impl.Text(parent, size, kind, colorKey, name)
  local weight = (kind == nil) and "regular" or weightOf(kind)
  local fs
  if weight then
    fs = parent:CreateFontString(name, "OVERLAY")
    fs:SetFontObject(Skin.Font(size, weight))
    local key = colorKey or "text"
    textKeys[fs] = key
    if key == "accent" then
      onAccent(fs, function()
        local c = accentColor()
        fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
      end)
    else
      local c = colorOf(key)
      fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
    end
  else
    fs = parent:CreateFontString(name, "OVERLAY", kind or TEXT_FONT_OBJECT)
    if type(size) == "number" and size > 0 then
      local path, _, flags = fs:GetFont()
      fs:SetFont(path or _G.STANDARD_TEXT_FONT or FALLBACK_FONT_FILE, size, flags or "")
    end
    if colorKey then
      textKeys[fs] = colorKey
      local c = colorOf(colorKey)
      fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
    end
  end
  if fs.SetJustifyH then fs:SetJustifyH("LEFT") end
  return fs
end

-- Skin.Text(parent, size, weight | blizzardTemplate, colorKey | name) -> FontString
-- The 4th argument is a colour key when it names a token (value, text, label, muted, accent, ...); any other
-- string is the frame name (the old signature: Skin.Text(parent, size, template, name)).
function Skin.Text(parent, size, kind, extra)
  local colorKey, name
  if type(extra) == "string" then
    if Colors[extra] then colorKey = extra else name = extra end
  end
  return impl.Text(parent, size, kind, colorKey, name)
end

-- Skin.Upper(s): uppercase including the accented Latin-1 letters that string.upper leaves alone (a, e, i, o, u, n).
function Skin.Upper(s)
  s = tostring(s or ""):upper()
  return (s:gsub("\195([\160-\190])", function(c)
    local b = c:byte()
    if b == 183 then return nil end -- the division sign has no uppercase
    return "\195" .. string.char(b - 32)
  end))
end

-- Keep section search and the in-page filter consistent for Spanish.
function Skin.SearchKey(text)
  return (Skin.Upper(text):gsub("Á", "A"):gsub("É", "E"):gsub("Í", "I")
    :gsub("Ó", "O"):gsub("Ú", "U"):gsub("Ü", "U"))
end

------------------------------------------------------------------------------------------------------------------
-- Quest level text ("Lvl 12 . min 10"), coloured by how hard the quest is for the player. Shared by the HUD card and the
-- step rows of the route window.
------------------------------------------------------------------------------------------------------------------

local QUEST_MIDDOT = " \194\183 " -- " · " (UTF-8)
local DEFAULT_GREEN_RANGE = 5 -- levels below the player that still give XP, when the client does not say
-- The colours of the game for quests (QuestDifficultyColors): impossible, very difficult, difficult, standard, trivial.
local QUEST_RED, QUEST_ORANGE = { 1, 0.1, 0.1 }, { 1, 0.5, 0.25 }
local QUEST_YELLOW, QUEST_GREEN, QUEST_GREY = { 1, 1, 0 }, { 0.25, 0.75, 0.25 }, { 0.5, 0.5, 0.5 }

local function localized(key, fallback)
  if type(ns.L) == "table" and ns.L[key] ~= nil then return ns.L[key] end
  return fallback
end

-- A finite plain number (secret values are never compared), else nil.
local function plainNum(v)
  local secret = _G.issecretvalue
  if type(secret) == "function" then
    local ok, res = pcall(secret, v)
    if ok and res then return nil end
  end
  if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return nil end
  return v
end

-- Use the same elapsed time in the inbox and route history. Round down
-- so a recent event never appears older than it is.
function Skin.RelativeTime(minutes)
  local m = math.floor(plainNum(minutes) or 0)
  if m < 1 then return localized("AGE_NOW", "Just now") end
  if m < 60 then return string.format(localized("DETAIL_AGO", "%d min ago"), m) end
  if m < 1440 then return string.format(localized("AGE_HOURS", "%d h ago"), math.floor(m / 60)) end
  if m < 2880 then return localized("AGE_DAY", "1 day ago") end
  return string.format(localized("AGE_DAYS", "%d days ago"), math.floor(m / 1440))
end

local function readNum(fnName, ...)
  local fn = _G[fnName]
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn, ...)
  if not ok then return nil end
  return plainNum(v)
end

-- {r, g, b} of 0-1 numbers from a colour table of the client, else nil.
local function readColor(c)
  if type(c) ~= "table" then return nil end
  local ok, r, g, b = pcall(function() return plainNum(c.r), plainNum(c.g), plainNum(c.b) end)
  if not ok or not r or not g or not b or r < 0 or r > 1 or g < 0 or g > 1 or b < 0 or b > 1 then return nil end
  return { r, g, b }
end

-- Levels below the player that are still green: both GetQuestGreenRange() and UnitQuestTrivialLevelRange("player") return that
-- range (a number of levels); the first sensible one (> 0, <= 100) wins, else 5.
local function greenRange()
  for _, name in ipairs({ "GetQuestGreenRange", "UnitQuestTrivialLevelRange" }) do
    local range = readNum(name, "player")
    if range and range > 0 and range <= 100 then return range end
  end
  return DEFAULT_GREEN_RANGE
end

-- The game's own table for a quest of `level` against a player of `playerLevel`.
local function ownQuestColor(level, playerLevel)
  local diff = level - playerLevel
  if diff >= 5 then return QUEST_RED end
  if diff >= 3 then return QUEST_ORANGE end
  if diff >= -2 then return QUEST_YELLOW end
  if -diff <= greenRange() then return QUEST_GREEN end
  return QUEST_GREY
end

-- Skin.QuestDifficultyColor(level [, playerLevel]) -> { r, g, b } or nil (the player's level is unreadable).
-- The client's GetQuestDifficultyColor when it exists and answers a colour (every call guarded); else the table above.
-- `playerLevel` (PLAYER_LEVEL_UP gives the new level before UnitLevel may report it): when it differs from UnitLevel the
-- client function would still use the old level, so the own table is used.
function Skin.QuestDifficultyColor(level, playerLevel)
  level = plainNum(level)
  if not level then return nil end
  local current = readNum("UnitLevel", "player")
  playerLevel = plainNum(playerLevel) or current
  if playerLevel == current then
    local fn = _G.GetQuestDifficultyColor
    if type(fn) == "function" then
      local ok, c = pcall(fn, level)
      local color = ok and readColor(c) or nil
      if color then return color end
    end
  end
  if not playerLevel then return nil end
  return ownQuestColor(level, playerLevel)
end

-- The colour of the trivial (grey) quests: the client's QuestDifficultyColors.trivial when it is a valid colour, else the grey
-- of the own table.
local function trivialColor()
  local colors = _G.QuestDifficultyColors
  if type(colors) == "table" then
    local ok, trivial = pcall(function() return colors.trivial end)
    local c = ok and readColor(trivial) or nil
    if c then return c end
  end
  return QUEST_GREY
end

local function sameColor(a, b)
  return math.abs(a[1] - b[1]) < 0.01 and math.abs(a[2] - b[2]) < 0.01 and math.abs(a[3] - b[3]) < 0.01
end

-- Skin.QuestIsTrivial(level [, playerLevel]) -> true when the quest is grey for the player: the one rule of the colour above
-- (client function or own table) answers the trivial colour. Also asked by Engine/Episodes, which leaves grey available
-- quests out of the route. The answer is compared with the client's trivial colour AND with the own grey: right after a level
-- up the own table answers (the client function would still use the old level), and another addon may have recoloured the
-- client's trivial colour, so either one counts. false when the colour cannot be told (unreadable level).
function Skin.QuestIsTrivial(level, playerLevel)
  local color = Skin.QuestDifficultyColor(level, playerLevel)
  if not color then return false end
  return sameColor(color, trivialColor()) or sameColor(color, QUEST_GREY)
end

local function colorHex(c)
  local function byte(v) return math.max(0, math.min(255, math.floor(v * 255 + 0.5))) end
  return string.format("%02x%02x%02x", byte(c[1]), byte(c[2]), byte(c[3]))
end

-- Skin.QuestLevelText(level, minLevel [, playerLevel]) -> "Lvl 12 . min 10" with "Lvl 12" in its difficulty colour
-- (inline |cff..|r code; none when the player's level is unreadable), "Lvl 12" alone when the minimum is missing or equal
-- to the level, nil without a level. The minimum keeps the colour of the text it is written in.
function Skin.QuestLevelText(level, minLevel, playerLevel)
  level = plainNum(level)
  if not level or level < 1 then return nil end
  local text = string.format(localized("QUEST_LEVEL", "Lvl %d"), level)
  local color = Skin.QuestDifficultyColor(level, playerLevel)
  if color then text = "|cff" .. colorHex(color) .. text .. "|r" end
  minLevel = plainNum(minLevel)
  if minLevel and minLevel >= 1 and minLevel ~= level then
    text = text .. QUEST_MIDDOT .. string.format(localized("QUEST_MIN_LEVEL", "min %d"), minLevel)
  end
  return text
end

-- Skin.Label(parent, text) -> a small caps label: 10 px, uppercase, in the label colour.
function Skin.Label(parent, text)
  local fs = Skin.Text(parent, 10, "semibold", "label")
  fs:SetText(Skin.Upper(text))
  return fs
end

------------------------------------------------------------------------------------------------------------------
-- Panels
------------------------------------------------------------------------------------------------------------------

local PANEL_KINDS = {
  hud = { "hud", "border" },
  window = { "bg", "borderStrong" },
  card = { "card", "border" },
  sunken = { "sunken", "border" },
}

-- Skin.Panel(frame, kind) -> frame. kind: "hud" | "window" | "card" | "sunken" (anything else paints a card).
function impl.Panel(frame, kind)
  local spec = PANEL_KINDS[kind] or PANEL_KINDS.card
  paintBox(frame, Colors[spec[1]], Colors[spec[2]])
  frame._flaiPanelKind = kind
  return frame
end

-- Skin.AccentStrip(frame) -> the 2 px texture along the top edge of the frame, in the accent colour.
function impl.AccentStrip(frame)
  local strip = frame:CreateTexture(nil, "OVERLAY")
  strip:SetHeight(2)
  strip:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  strip:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
  paintTexture(strip, "accent")
  return strip
end

------------------------------------------------------------------------------------------------------------------
-- Bar
------------------------------------------------------------------------------------------------------------------

-- Skin.Bar(parent, w, h, colorKey) -> frame with :SetValue(0..1), :GetValue(), :SetFillColor(key).
-- colorKey defaults to "positive" (blue); "negative" is the red one and "accent" follows the accent.
function impl.Bar(parent, w, h, colorKey)
  local bar = CreateFrame("Frame", nil, parent)
  bar:SetSize(w or 100, h or 6)
  bar.track = bar:CreateTexture(nil, "BACKGROUND")
  bar.track:SetAllPoints(bar)
  paintTexture(bar.track, "sunken")
  bar.fill = bar:CreateTexture(nil, "ARTWORK")
  bar.fill:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
  bar.fill:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
  bar._value = 0
  paintTexture(bar.fill, colorKey or "positive")

  function bar:SetFillColor(key)
    paintTexture(self.fill, key or "positive")
  end
  function bar:GetValue()
    return self._value
  end
  function bar:SetValue(v)
    local isSecret = _G.issecretvalue
    if isSecret and isSecret(v) then return end -- a secret number cannot be compared; keep the last value
    if type(v) ~= "number" or v ~= v then v = 0 end
    if v < 0 then v = 0 elseif v > 1 then v = 1 end
    self._value = v
    if v <= 0 then
      self.fill:Hide()
    else
      self.fill:SetWidth(math.max(1, (self:GetWidth() or 0) * v))
      self.fill:Show()
    end
  end
  bar:SetScript("OnSizeChanged", function(self) self:SetValue(self._value) end)
  bar:SetValue(0)
  return bar
end

------------------------------------------------------------------------------------------------------------------
-- Pill
------------------------------------------------------------------------------------------------------------------

-- Skin.Pill(parent, text, active) -> Button (clickable) with :SetLabel(text), :SetActive(bool), :IsActive().
function impl.Pill(parent, text, active)
  local pill = CreateFrame("Button", nil, parent, "BackdropTemplate")
  pill:SetHeight(22) -- radius 11 in the mockup
  pill.label = Skin.Text(pill, 12, "semibold", "text")
  pill.label:SetPoint("CENTER", pill, "CENTER", 0, 0)
  pill._active = not not active
  local hover = false

  local function paint()
    if pill._active then
      paintBox(pill, tint(accentColor(), 0.16), accentColor())
      local c = Colors.value
      pill.label:SetTextColor(c[1], c[2], c[3], c[4] or 1)
    else
      paintBox(pill, Colors.button, hover and Colors.borderStrong or Colors.border)
      local c = Colors.text -- muted would be 4.47:1 on the button colour
      pill.label:SetTextColor(c[1], c[2], c[3], c[4] or 1)
    end
  end

  function pill:SetLabel(t)
    self.label:SetText(t == nil and "" or t)
    local width = self.label.GetStringWidth and self.label:GetStringWidth() or 0
    self:SetWidth(math.max(34, width + 22))
  end
  function pill:SetActive(v)
    self._active = not not v
    paint()
  end
  function pill:IsActive()
    return self._active
  end

  pill:HookScript("OnEnter", function() hover = true; paint() end)
  pill:HookScript("OnLeave", function() hover = false; paint() end)
  pill:SetLabel(text)
  onAccent(pill, paint)
  return pill
end

------------------------------------------------------------------------------------------------------------------
-- Button
------------------------------------------------------------------------------------------------------------------

-- Secondary actions share the flat navigation style even with Daylight's custom widgets.
-- impl.Button(parent, text, w, h, variant, opts) -> Button. variant: "default" | "secondary" | "accent".
-- opts.name names the frame; opts.template is an optional extra template (e.g. "SecureActionButtonTemplate").
function impl.Button(parent, text, w, h, variant, opts)
  opts = opts or {}
  local accentVariant = variant == "accent"
  local template = "BackdropTemplate"
  if opts.template then template = opts.template .. "," .. template end
  local btn = CreateFrame("Button", opts.name, parent, template)
  btn:SetSize(w or 100, h or 24)
  local normal = colorFont(12, "semibold", accentVariant and "bg" or "value")
  btn:SetNormalFontObject(normal)
  btn:SetHighlightFontObject(normal)
  btn:SetDisabledFontObject(colorFont(12, "semibold", "muted"))
  local hover = false

  local function paint()
    local enabled = true
    if btn.IsEnabled then enabled = btn:IsEnabled() and true or false end
    if not enabled then
      paintBox(btn, Colors.sunken, Colors.border)
    elseif accentVariant then
      local fill = hover and lighten(accentColor(), 0.18) or accentColor()
      paintBox(btn, fill, fill)
    else
      paintBox(btn, Colors.button, hover and accentColor() or Colors.borderStrong)
    end
  end

  btn:HookScript("OnEnter", function() hover = true; paint() end)
  btn:HookScript("OnLeave", function() hover = false; paint() end)
  for _, method in ipairs({ "Enable", "Disable", "SetEnabled" }) do
    local original = btn[method]
    if original then
      btn[method] = function(self, ...)
        original(self, ...)
        paint()
      end
    end
  end
  if text ~= nil then btn:SetText(text) end
  onAccent(btn, paint)
  return btn
end

local BUTTON_VARIANTS = { default = true, secondary = true, accent = true }

-- Skin.Button(parent, text, w, h, variant[, template])      named variants above, nil selects default
-- Skin.Button(parent, name, w, h, label[, template])        old signature (the 5th argument is a label, not a variant)
function Skin.Button(parent, a2, w, h, a5, a6)
  if a5 == nil or BUTTON_VARIANTS[a5] then
    return impl.Button(parent, a2, w, h, a5, { template = a6 })
  end
  return impl.Button(parent, a5, w, h, "default", { name = a2, template = a6 })
end

function Skin.SetPageButton(button, visible, enabled)
  button:SetEnabled(enabled)
  if visible then button:Show() else button:Hide() end
  -- Daylight draws its own label, which ignores the native disabled font.
  local label = button.text
  if type(label) == "table" and label.SetTextColor then
    local c = colorOf(enabled and "value" or "muted")
    label:SetTextColor(c[1], c[2], c[3], c[4] or 1)
  end
end

-- Skin.Close(parent) -> 22x22 close button; clicking it hides the parent (not a protected one in combat).
function impl.Close(parent)
  local x = CreateFrame("Button", nil, parent, "BackdropTemplate")
  x:SetSize(22, 22)
  x:SetNormalFontObject(colorFont(15, "regular", "muted"))
  x:SetHighlightFontObject(colorFont(15, "regular", "value"))
  x:SetText("\195\151") -- the multiplication sign (UTF-8)
  local hover = false
  local function paint()
    paintBox(x, hover and Colors.button or tint(Colors.button, 0), hover and Colors.borderStrong or tint(Colors.border, 0))
  end
  x:HookScript("OnEnter", function() hover = true; paint() end)
  x:HookScript("OnLeave", function() hover = false; paint() end)
  x:SetScript("OnClick", function()
    if parent and parent.Hide then
      local locked = InCombatLockdown and InCombatLockdown() and parent.IsProtected and parent:IsProtected()
      if not locked then parent:Hide() end
    end
  end)
  paint()
  return x
end

------------------------------------------------------------------------------------------------------------------
-- Switch, Slider, Input, Divider, Checkbox
------------------------------------------------------------------------------------------------------------------

-- Skin.Switch(parent, on, onChange) -> Button 36x20 with :SetOn(bool, silent), :IsOn(). onChange(on) runs on a change.
function impl.Switch(parent, on, onChange)
  local sw = CreateFrame("Button", nil, parent)
  sw:SetSize(36, 20)
  sw.track = sw:CreateTexture(nil, "BACKGROUND")
  sw.track:SetAllPoints(sw)
  sw.knob = sw:CreateTexture(nil, "OVERLAY")
  sw.knob:SetSize(14, 14)
  paintTexture(sw.knob, "value")
  sw._on = not not on

  local function paint()
    sw.knob:ClearAllPoints()
    if sw._on then
      sw.knob:SetPoint("RIGHT", sw, "RIGHT", -3, 0)
      setTexColor(sw.track, accentColor())
    else
      sw.knob:SetPoint("LEFT", sw, "LEFT", 3, 0)
      setTexColor(sw.track, Colors.borderStrong)
    end
  end

  function sw:IsOn()
    return self._on
  end
  function sw:SetOn(value, silent)
    local new = not not value
    local changed = new ~= self._on
    self._on = new
    paint()
    if changed and not silent and onChange then onChange(new) end
  end
  sw:SetScript("OnClick", function(self) self:SetOn(not self._on) end)
  onAccent(sw, paint)
  return sw
end

-- Skin.Slider(parent, min, max, step, value, onChange) -> Slider. onChange(value) runs on every change after the
-- initial value (never for the initial one). A plain Slider frame with its own track, fill and thumb.
function impl.Slider(parent, min, max, step, value, onChange)
  min = type(min) == "number" and min or 0
  max = type(max) == "number" and max or 1
  if max <= min then max = min + 1 end
  step = (type(step) == "number" and step > 0) and step or 1
  if type(value) ~= "number" then value = min end

  local s = CreateFrame("Slider", nil, parent)
  s:SetSize(180, 16)
  s:SetOrientation("HORIZONTAL")
  s.track = s:CreateTexture(nil, "BACKGROUND")
  s.track:SetHeight(4)
  s.track:SetPoint("LEFT", s, "LEFT", 0, 0)
  s.track:SetPoint("RIGHT", s, "RIGHT", 0, 0)
  paintTexture(s.track, "borderStrong")
  s.fill = s:CreateTexture(nil, "ARTWORK")
  s.fill:SetHeight(4)
  s.fill:SetPoint("LEFT", s, "LEFT", 0, 0)
  paintTexture(s.fill, "accent")
  s:SetThumbTexture(WHITE)
  local thumb = s:GetThumbTexture()
  thumb:SetSize(10, 16)
  paintTexture(thumb, "value")

  s:SetMinMaxValues(min, max)
  s:SetValueStep(step)
  s:SetObeyStepOnDrag(true)

  local function refreshFill(v)
    local pct = (v - min) / (max - min)
    if pct < 0 then pct = 0 elseif pct > 1 then pct = 1 end
    local width = (s:GetWidth() or 0) * pct
    if width < 1 then s.fill:Hide() else s.fill:SetWidth(width); s.fill:Show() end
  end

  s:SetValue(value)
  local last = s:GetValue()
  refreshFill(last)
  s:SetScript("OnValueChanged", function(self, v)
    refreshFill(v)
    if v ~= last then
      last = v
      if onChange then onChange(v) end
    end
  end)
  s:SetScript("OnSizeChanged", function(self) refreshFill(self:GetValue()) end)
  return s
end

-- Skin.Input(parent, w, h, placeholder) -> EditBox in a sunken box; the placeholder shows while it is empty.
function impl.Input(parent, w, h, placeholder)
  local box = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
  box:SetSize(w or 160, h or 26)
  box:SetFontObject(colorFont(12, "regular", "text"))
  box:SetAutoFocus(false)
  if box.SetTextInsets then box:SetTextInsets(8, 8, 0, 0) end
  box.placeholder = Skin.Text(box, 12, "regular", "muted")
  box.placeholder:SetPoint("LEFT", box, "LEFT", 8, 0)
  box.placeholder:SetText(placeholder or "")

  local focused = false
  local function paint()
    paintBox(box, Colors.sunken, focused and accentColor() or Colors.border)
  end
  local function refresh()
    if (box:GetText() or "") == "" then box.placeholder:Show() else box.placeholder:Hide() end
  end

  local originalSetText = box.SetText
  box.SetText = function(self, t)
    originalSetText(self, t)
    refresh()
  end
  box:HookScript("OnTextChanged", refresh)
  box:HookScript("OnEditFocusGained", function() focused = true; paint() end)
  box:HookScript("OnEditFocusLost", function() focused = false; paint() end)
  -- A focused EditBox swallows every key, Escape included, so it must always give focus back.
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  onAccent(box, paint)
  refresh()
  return box
end

-- Skin.Divider(parent) -> a 1 px line texture in the border colour (the caller anchors it).
function impl.Divider(parent)
  local line = parent:CreateTexture(nil, "ARTWORK")
  line:SetHeight(1)
  paintTexture(line, "border")
  return line
end

-- Skin.Checkbox(parent, done) -> 14x14 objective tick with :SetDone(bool), :IsDone(). Display only.
function impl.Checkbox(parent, done)
  local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  box:SetSize(14, 14)
  box.tick = box:CreateTexture(nil, "OVERLAY")
  box.tick:SetSize(6, 6)
  box.tick:SetPoint("CENTER", box, "CENTER", 0, 0)
  paintTexture(box.tick, "successFg")
  box._done = not not done

  local function paint()
    if box._done then
      paintBox(box, Colors.successBg, Colors.successFg)
      box.tick:Show()
    else
      paintBox(box, Colors.sunken, Colors.borderCheck)
      box.tick:Hide()
    end
  end
  function box:SetDone(v)
    self._done = not not v
    paint()
  end
  function box:IsDone()
    return self._done
  end
  paint()
  return box
end

-- Skin.Edit(parent, name, w, h, multiline) -> EditBox (the old plain editor, kept as it was)
function impl.Edit(parent, name, w, h, multiline)
  local box = CreateFrame("EditBox", name, parent)
  box:SetSize(w, h)
  local font = fontObject(EDIT_FONT_OBJECT)
  if font then box:SetFontObject(font) end
  box:SetAutoFocus(false)
  if multiline then box:SetMultiLine(true) end
  -- A focused EditBox swallows every key, Escape included, so it must always give focus back.
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  return box
end

------------------------------------------------------------------------------------------------------------------
-- Public constructors: each one reaches the work through Skin.impl, so an adapter can replace impl.<Name>.
------------------------------------------------------------------------------------------------------------------

for _, name in ipairs({ "Panel", "AccentStrip", "Bar", "Pill", "Close", "Switch", "Slider", "Input", "Divider", "Checkbox", "Edit" }) do
  Skin[name] = function(...)
    return impl[name](...)
  end
end

ns.UI.Skin = Skin
ns.Skin = Skin
