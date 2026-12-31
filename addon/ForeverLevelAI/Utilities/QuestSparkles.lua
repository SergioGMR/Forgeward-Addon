-- Forever Leveling AI - Quest Sparkles CVar Utility (Lua 5.1)
-- Toggles classic quest loot sparkles while saving/restoring original CVars,
-- strictly deferred if InCombatLockdown() is active.
local ADDON_NAME, ns = ...
ns = ns or {}
ns.Utilities = ns.Utilities or {}

local QuestSparkles = {
  _initialized = false,
  _enabled = false,
  _pendingEnabled = nil,
  _savedCVars = nil,
  _eventFrame = nil,
}

local CVAR_LOOT_EFFECT = "outlineModeShowLootEffectWhenDisabled"
local CVAR_OUTLINE_MODE = "graphicsOutlineMode"

local function safeGetCVar(name)
  if C_CVar and C_CVar.GetCVar then
    return C_CVar.GetCVar(name)
  elseif GetCVar then
    return GetCVar(name)
  end
  return nil
end

local function safeSetCVar(name, value)
  if C_CVar and C_CVar.SetCVar then
    return C_CVar.SetCVar(name, tostring(value))
  elseif SetCVar then
    return SetCVar(name, tostring(value))
  end
  return false
end

local function getDbStore()
  if type(ForeverLevelAIDB) == "table" then
    ForeverLevelAIDB.sparkles = ForeverLevelAIDB.sparkles or {}
    return ForeverLevelAIDB.sparkles
  end
  return nil
end

function QuestSparkles:Init()
  if self._initialized then return end
  self._initialized = true

  local store = getDbStore()
  if store then
    if type(store.savedCVars) == "table" then
      self._savedCVars = store.savedCVars
    end
    self._enabled = not not store.enabled
  end

  local frame = CreateFrame("Frame", "FLAI_QuestSparklesFrame")
  frame:RegisterEvent("PLAYER_REGEN_ENABLED")
  frame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_ENABLED" then
      self:FlushPending()
    end
  end)
  self._eventFrame = frame
end

function QuestSparkles:IsEnabled()
  return self._enabled
end

function QuestSparkles:HasPendingChange()
  return self._pendingEnabled ~= nil
end

function QuestSparkles:_applyNow(enable)
  local store = getDbStore()
  if enable then
    if not self._savedCVars then
      self._savedCVars = {
        [CVAR_LOOT_EFFECT] = safeGetCVar(CVAR_LOOT_EFFECT) or "0",
        [CVAR_OUTLINE_MODE] = safeGetCVar(CVAR_OUTLINE_MODE) or "2",
      }
      if store then
        store.savedCVars = self._savedCVars
      end
    end
    safeSetCVar(CVAR_LOOT_EFFECT, "1")
    safeSetCVar(CVAR_OUTLINE_MODE, "0")
    self._enabled = true
  else
    if self._savedCVars then
      safeSetCVar(CVAR_LOOT_EFFECT, self._savedCVars[CVAR_LOOT_EFFECT] or "0")
      safeSetCVar(CVAR_OUTLINE_MODE, self._savedCVars[CVAR_OUTLINE_MODE] or "2")
    else
      safeSetCVar(CVAR_LOOT_EFFECT, "0")
    end
    self._enabled = false
  end

  if store then
    store.enabled = self._enabled
  end
end

function QuestSparkles:SetEnabled(enable)
  if not self._initialized then
    self:Init()
  end
  local target = not not enable
  if InCombatLockdown and InCombatLockdown() then
    self._pendingEnabled = target
    return false, "deferred"
  end
  self._pendingEnabled = nil
  self:_applyNow(target)
  return true, target and "on" or "off"
end

function QuestSparkles:Toggle()
  local current = self._pendingEnabled
  if current == nil then
    current = self._enabled
  end
  return self:SetEnabled(not current)
end

function QuestSparkles:FlushPending()
  if self._pendingEnabled == nil then return false end
  if InCombatLockdown and InCombatLockdown() then return false end
  local target = self._pendingEnabled
  self._pendingEnabled = nil
  self:_applyNow(target)
  return true
end

function QuestSparkles:HandleCommand(arg)
  local cmd = strlower(strtrim(arg or ""))
  if cmd == "on" or cmd == "enable" or cmd == "1" then
    return self:SetEnabled(true)
  elseif cmd == "off" or cmd == "disable" or cmd == "0" then
    return self:SetEnabled(false)
  elseif cmd == "status" then
    return true, self._enabled and "on" or "off"
  else
    return self:Toggle()
  end
end

ns.Utilities.QuestSparkles = QuestSparkles
