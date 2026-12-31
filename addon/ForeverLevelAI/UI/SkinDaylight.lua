-- Forgeward - optional DaylightUI adapter for the Skin (Lua 5.1)
-- Original code, written against the documented public API only (DaylightUI.API: major, Skin, Text, Button, Bar,
-- Close, Input, Accent, Colors, On). Nothing of DaylightUI's code, art or text is copied here, and none of its
-- internals are read (PLAN rule 5).
--
-- When DaylightUI.API.major == 1 and the player wants it (ForeverLevelAIDB.ui.useDaylight, default true), the
-- entries of Skin.impl listed below are replaced by adapters that call DaylightUI's constructors but keep OUR
-- signatures and return contracts, so HUD, Shell, Arrow and Why do not change. Any other major version: nothing
-- happens and nothing is printed.
--
-- Mapping (our constructor -> DaylightUI's, or ours):
--   Text   -> API.Text(parent, "tiny|small|body|head|title", "LEFT")  sizes 10/12/13/15/18, unnamed, weight kinds;
--                                                                       the rest (11, 14, 28, named, Blizzard fonts) is ours
--   Panel  -> API.Skin(frame, { window = true })                        "window" and "hud"; "card" and "sunken" are ours
--   Button -> API.Button(parent, text, height) + SetSize                plain buttons only; named, secure-template and
--                                                                       styled buttons are ours (API.Button makes its own frame)
--   Close  -> API.Close(parent, onClick, 22)
--   Input  -> API.Input(parent, { hint = placeholder }) + SetSize
--   Bar    -> API.Bar(parent) when the colour is "accent"; the blue and red bars (they carry meaning) are ours
--   Pill, Slider, Checkbox, Divider, AccentStrip, Edit: ours (the API has no equivalent)
--   Switch: ours (the API documents no getter and no change callback for API.Switch)
-- Colours: the text tokens come from API.Colors() (value, text, label, muted, negative, successFg); the surfaces
-- and the blue of "positive" stay ours.
-- Accent: DaylightUI's accent (API.Accent) wins while the adapter is active; our own four-option accent is the
-- fallback and is still saved. A style change in DaylightUI repaints our accent widgets.
--
-- Every call into DaylightUI is under pcall: an error (or an unusable result) falls back to our own constructor and
-- prints one line per constructor. Widgets built before a switch keep their look: changing useDaylight needs /reload.
local ADDON_NAME, ns = ...
ns = ns or {}
ns.UI = ns.UI or {}

local Skin = ns.UI.Skin
if not Skin or not Skin.impl then return end

local impl = Skin.impl
local OWN_NAME = ADDON_NAME or "ForeverLevelAI"

local DELEGATED = { "Text", "Panel", "Button", "Close", "Input", "Bar" }
local own = {}
for _, name in ipairs(DELEGATED) do own[name] = impl[name] end

local api            -- the DaylightUI.API table while the adapter is active
local active = false
local memUse         -- the choice made without SavedVariables
local logged = {}
local savedColors    -- token key -> { r, g, b } as they were before DaylightUI's were applied
local styleRegistered = false

------------------------------------------------------------------------------------------------------------------
-- Detection and the toggle
------------------------------------------------------------------------------------------------------------------

local function findApi()
  local d = _G.DaylightUI
  if type(d) ~= "table" then return end
  local a = d.API
  if type(a) ~= "table" or a.major ~= 1 then return end
  return a
end

local function savedUse()
  local db = _G.ForeverLevelAIDB
  if type(db) == "table" and type(db.ui) == "table" and type(db.ui.useDaylight) == "boolean" then
    return db.ui.useDaylight
  end
end

-- Skin.GetUseDaylight() -> boolean. The saved choice wins, then the one made this session, then true.
function Skin.GetUseDaylight()
  local v = savedUse()
  if v == nil then v = memUse end
  if v == nil then return true end
  return v
end

-- Skin.SetUseDaylight(bool) -> true, "reload" when saved (the change shows after a /reload: widgets already built
-- keep their look); false for anything that is not a boolean.
function Skin.SetUseDaylight(v)
  if type(v) ~= "boolean" then return false end
  memUse = v
  local db = _G.ForeverLevelAIDB
  if type(db) == "table" then
    if type(db.ui) ~= "table" then db.ui = {} end
    db.ui.useDaylight = v
  end
  return true, "reload"
end

function Skin.IsDaylightActive()
  return active
end

------------------------------------------------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------------------------------------------------

local function L(key, fallback)
  if type(ns.L) == "table" and ns.L[key] ~= nil then
    return ns.L[key]
  end
  return fallback or key
end

local function logOnce(name, err)
  if logged[name] then return end
  logged[name] = true
  if type(_G.print) == "function" then
    _G.print("ForeverLevelAI: " .. string.format(
      L("SKIN_DAYLIGHT_FAILED", "DaylightUI %s failed (%s); using the built-in skin for it."), tostring(name), tostring(err)
    ))
  end
end

-- The documented DaylightUI function `name`, or nil when this API does not have it.
local function dl(name)
  local f = api and api[name]
  if type(f) == "function" then return f end
end

local function hasMethods(obj, ...)
  if type(obj) ~= "table" then return false end
  for i = 1, select("#", ...) do
    if type(obj[select(i, ...)]) ~= "function" then return false end
  end
  return true
end

-- A delegate returns the widget, or nil to decline (our constructor builds it, no message), or raises (our
-- constructor builds it and one line is printed per constructor).
local function guarded(name, delegate)
  local fallback = own[name]
  return function(...)
    local ok, result = pcall(delegate, ...)
    if ok and result ~= nil then return result end
    if not ok then logOnce(name, result) end
    return fallback(...)
  end
end

-- A widget DaylightUI built keeps its own script handlers (a click sound, a focus rule): the caller's
-- SetScript(name, fn) for one of `defaults`' names is held in a field and run from ONE HookScript installed at
-- creation, so both run. `defaults` maps each routed script name to the handler the caller gets by default (or
-- false for none). Other script types pass straight through to the native SetScript / GetScript.
local function routeScripts(obj, defaults)
  if type(obj.HookScript) ~= "function" then return end
  local held = {}
  for name, fn in pairs(defaults) do
    held[name] = fn or nil
    obj:HookScript(name, function(self, ...)
      local h = held[name]
      if h then h(self, ...) end
    end)
  end
  local nativeSet, nativeGet = obj.SetScript, obj.GetScript
  obj.SetScript = function(self, name, fn)
    if defaults[name] ~= nil then
      held[name] = fn
      return
    end
    return nativeSet(self, name, fn)
  end
  obj.GetScript = function(self, name)
    if defaults[name] ~= nil then return held[name] end
    return nativeGet(self, name)
  end
end

local function giveFocusBack(self)
  self:ClearFocus()
end

-- API.Skin wants to be called again after a resize. A size change queues the frame; the queue runs once on the
-- next frame (however many changes came), and waits for PLAYER_REGEN_ENABLED in combat (which also covers a
-- protected frame: it can only be protected-in-combat).
local pendingReskin = {}
local deferredReskin = {}
local flushScheduled = false
local reskinning = false

local function reskin(frame)
  if not active then return end
  local f = dl("Skin")
  if not f then return end
  reskinning = true
  local ok, err = pcall(f, frame, { window = true })
  reskinning = false
  if not ok then logOnce("Skin", err) end
end

local function inCombat()
  return InCombatLockdown and InCombatLockdown() and true or false
end

local function flushReskin()
  flushScheduled = false
  for frame in pairs(pendingReskin) do
    pendingReskin[frame] = nil
    if inCombat() then deferredReskin[frame] = true else reskin(frame) end
  end
end

local function queueReskin(frame)
  pendingReskin[frame] = true
  if flushScheduled then return end
  flushScheduled = true
  if C_Timer and C_Timer.After then
    C_Timer.After(0, flushReskin)
  else
    flushReskin()
  end
end

local function flushDeferredReskin()
  for frame in pairs(deferredReskin) do
    deferredReskin[frame] = nil
    reskin(frame)
  end
end

------------------------------------------------------------------------------------------------------------------
-- Adapters
------------------------------------------------------------------------------------------------------------------

local SIZE_NAMES = { [10] = "tiny", [12] = "small", [13] = "body", [15] = "head", [18] = "title" }
local WEIGHT_KINDS = { regular = true, normal = true, semibold = true, bold = true, [400] = true, [600] = true, [700] = true }
local DEFAULT_SIZE = 12

local function delegateText(parent, size, kind, colorKey, name)
  local f = dl("Text")
  if not f or name ~= nil then return end
  if kind ~= nil then
    local k = kind
    if type(k) == "string" then k = k:lower() end
    if not WEIGHT_KINDS[k] then return end -- a Blizzard font object: the old behaviour stays ours
  end
  local s = (type(size) == "number" and size > 0) and size or DEFAULT_SIZE
  local sizeName = SIZE_NAMES[s]
  if not sizeName then return end
  local fs = f(parent, sizeName, "LEFT")
  if not hasMethods(fs, "SetText", "SetTextColor") then error("API.Text returned no font string", 0) end
  local key = colorKey or "text"
  if key == "accent" then
    Skin.OnAccent(fs, function()
      local c = Skin.Color("accent")
      fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
    end)
  else
    local c = Skin.Color(key)
    fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
  end
  Skin.TrackText(fs, key)
  if fs.SetJustifyH then fs:SetJustifyH("LEFT") end
  return fs
end

local function delegatePanel(frame, kind)
  local f = dl("Skin")
  if not f or (kind ~= "window" and kind ~= "hud") then return end
  f(frame, { window = true })
  -- World labels and bright scenery can show through Daylight's glass
  -- under the HUD and arrow. Back their interiors, leaving the skin's
  -- edges intact and respecting the HUD's own combat opacity.
  if kind == "hud" and not frame._flaiHudBacking then
    local back = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    back:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -4)
    back:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 4)
    local c = Skin.Color("bg")
    back:SetColorTexture(c[1], c[2], c[3], 0.78)
    frame._flaiHudBacking = back
  end
  frame._flaiPanelKind = kind
  if not frame._flaiDaylightHooked and type(frame.HookScript) == "function" then
    frame._flaiDaylightHooked = true
    frame:HookScript("OnSizeChanged", function(self)
      if active and not reskinning then queueReskin(self) end
    end)
  end
  return frame
end

local function delegateButton(parent, text, w, h, variant, opts)
  local f = dl("Button")
  opts = opts or {}
  if not f or opts.name or opts.template or variant == "accent" or variant == "secondary" then return end
  local height = h or 24
  local btn = f(parent, text == nil and "" or text, height)
  if not hasMethods(btn, "SetSize", "SetScript") then error("API.Button returned no button", 0) end
  btn:SetSize(w or 100, height)
  routeScripts(btn, { OnClick = false })
  local label = btn.text
  if hasMethods(label, "SetText", "GetText") then
    -- the caller's :SetText / :GetText must reach the label the player sees
    btn.SetText = function(_, t) label:SetText(t == nil and "" or t) end
    btn.GetText = function() return label:GetText() end
  end
  return btn
end

local function delegateClose(parent)
  local f = dl("Close")
  if not f then return end
  local function closeParent()
    if not parent or not parent.Hide then return end
    if InCombatLockdown and InCombatLockdown() and parent.IsProtected and parent:IsProtected() then return end
    if not parent.IsShown or parent:IsShown() then parent:Hide() end
  end
  local x = f(parent, closeParent, 22)
  if not hasMethods(x, "SetSize", "SetPoint", "GetWidth", "GetFrameLevel", "SetFrameLevel",
    "EnableMouse", "RegisterForClicks", "HookScript") then
    error("API.Close returned no button", 0)
  end
  x:SetSize(22, 22)
  -- Keep the theme's handler. If it only played an effect, close the
  -- still-visible window here. The normal callback has already hidden it.
  x:HookScript("OnClick", closeParent)
  return x
end

local function delegateInput(parent, w, h, placeholder)
  local f = dl("Input")
  if not f then return end
  local box = f(parent, { hint = placeholder or "" })
  if not hasMethods(box, "GetText", "SetText", "ClearFocus", "SetScript", "SetSize") then
    error("API.Input returned no edit box", 0)
  end
  box:SetSize(w or 160, h or 26)
  -- A focused EditBox swallows every key, Escape included, so it must always give focus back: the default handler
  -- does it, and the caller's own handler (which does it too) replaces that default, next to DaylightUI's.
  routeScripts(box, { OnEscapePressed = giveFocusBack, OnEnterPressed = giveFocusBack })
  return box
end

local function delegateBar(parent, w, h, colorKey)
  local f = dl("Bar")
  if not f or colorKey ~= "accent" then return end
  local bar = f(parent)
  if not hasMethods(bar, "SetSize", "SetValue", "SetMinMaxValues") then error("API.Bar returned no bar", 0) end
  bar:SetSize(w or 100, h or 6)
  bar:SetMinMaxValues(0, 1)
  local nativeSetValue = bar.SetValue
  bar._value = 0
  function bar:GetValue()
    return self._value
  end
  function bar:SetValue(v)
    local isSecret = _G.issecretvalue
    if isSecret and isSecret(v) then return end -- a secret number cannot be compared; keep the last value
    if type(v) ~= "number" or v ~= v then v = 0 end
    if v < 0 then v = 0 elseif v > 1 then v = 1 end
    self._value = v
    nativeSetValue(self, v)
  end
  function bar:SetFillColor(key)
    -- DaylightUI's gradient already follows the accent; only the other tokens tint the fill
    if key == nil or key == "accent" then return end
    local c = Skin.Color(key)
    if self.SetStatusBarColor then self:SetStatusBarColor(c[1], c[2], c[3], c[4] or 1) end
  end
  bar:SetValue(0)
  return bar
end

local ADAPTERS = {
  Text = delegateText,
  Panel = delegatePanel,
  Button = delegateButton,
  Close = delegateClose,
  Input = delegateInput,
  Bar = delegateBar,
}

------------------------------------------------------------------------------------------------------------------
-- Colours
------------------------------------------------------------------------------------------------------------------

-- our token -> DaylightUI.API.Colors() key
local COLOR_MAP = { value = "VALUE", text = "TEXT", label = "LABEL", muted = "OFF", negative = "BAD", successFg = "GOOD" }

local function validRGB(c)
  if type(c) ~= "table" then return false end
  for i = 1, 3 do
    local v = c[i]
    if type(v) ~= "number" or v ~= v or v < 0 or v > 1 then return false end
  end
  return true
end

-- DaylightUI's muted and label colours are only taken when they stay readable (>= 4.5:1) on all three of our
-- surfaces; otherwise ours stay.
local GATED = { muted = true, label = true }
local SURFACES = { "bg", "card", "button" }
local MIN_CONTRAST = 4.5

local function luminance(c)
  local function lin(v)
    if v <= 0.03928 then return v / 12.92 end
    return ((v + 0.055) / 1.055) ^ 2.4
  end
  return 0.2126 * lin(c[1]) + 0.7152 * lin(c[2]) + 0.0722 * lin(c[3])
end

local function readable(c)
  local l = luminance(c)
  for _, name in ipairs(SURFACES) do
    local surface = Skin.Colors[name]
    if surface then
      local sl = luminance(surface)
      local hi, lo = math.max(l, sl), math.min(l, sl)
      if (hi + 0.05) / (lo + 0.05) < MIN_CONTRAST then return false end
    end
  end
  return true
end

local function applyColors()
  local f = dl("Colors")
  if not f then return end
  local ok, theirs = pcall(f)
  if not ok or type(theirs) ~= "table" then return end
  savedColors = savedColors or {}
  for key, theirKey in pairs(COLOR_MAP) do
    local c, mine = theirs[theirKey], Skin.Colors[key]
    if type(mine) == "table" then
      if validRGB(c) and (not GATED[key] or readable(c)) then
        if not savedColors[key] then savedColors[key] = { mine[1], mine[2], mine[3] } end
        mine[1], mine[2], mine[3] = c[1], c[2], c[3]
      elseif savedColors[key] then
        local orig = savedColors[key] -- a later style change that fails the gate puts ours back
        mine[1], mine[2], mine[3] = orig[1], orig[2], orig[3]
      end
    end
  end
end

local function restoreColors()
  if not savedColors then return end
  for key, orig in pairs(savedColors) do
    local mine = Skin.Colors[key]
    if type(mine) == "table" then mine[1], mine[2], mine[3] = orig[1], orig[2], orig[3] end
  end
  savedColors = nil
end

------------------------------------------------------------------------------------------------------------------
-- Switching
------------------------------------------------------------------------------------------------------------------

local function accentSource()
  local f = dl("Accent")
  if f then return f() end
end

local function onStyleChanged()
  if not active then return end
  applyColors()
  Skin.RepaintColors() -- before RefreshAccent: the accent painters (pills, buttons) then set their own state colours
  Skin.RefreshAccent()
end

local function registerStyleListener()
  if styleRegistered then return end
  local on = dl("On")
  if not on then return end
  styleRegistered = true
  pcall(on, "StyleChanged", onStyleChanged, OWN_NAME)
end

local function activate(found)
  api = found
  if active then return end
  active = true
  applyColors()
  Skin.SetAccentSource(accentSource)
  for _, name in ipairs(DELEGATED) do
    impl[name] = guarded(name, ADAPTERS[name])
  end
  registerStyleListener()
  Skin.RefreshAccent()
end

local function deactivate()
  if not active then return end
  active = false
  for _, name in ipairs(DELEGATED) do impl[name] = own[name] end
  Skin.SetAccentSource(nil)
  restoreColors()
  Skin.RepaintColors()
  Skin.RefreshAccent()
  api = nil
end

-- Skin.RefreshDaylight() -> true when the adapter is active afterwards. Called on load, on ADDON_LOADED of
-- DaylightUI or of this addon (the saved choice arrives with it) and on PLAYER_LOGIN.
function Skin.RefreshDaylight()
  local found = findApi()
  if found and Skin.GetUseDaylight() then
    activate(found)
  else
    deactivate()
  end
  return active
end

Skin.RefreshDaylight()

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:SetScript("OnEvent", function(_, event, name)
  if event == "PLAYER_REGEN_ENABLED" then
    flushDeferredReskin()
    return
  end
  if event == "ADDON_LOADED" and name ~= "DaylightUI" and name ~= OWN_NAME then return end
  Skin.RefreshDaylight()
end)
