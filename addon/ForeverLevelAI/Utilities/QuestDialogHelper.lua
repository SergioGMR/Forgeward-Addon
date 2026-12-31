-- Forever Leveling AI - Opt-In Quest Dialog Helper (Lua 5.1)
-- OFF by default; bypassed when Shift is held; strictly disabled in combat lockdown.
local ADDON_NAME, ns = ...
ns = ns or {}
ns.Utilities = ns.Utilities or {}

local QuestDialogHelper = {
  _initialized = false,
  _enabled = false, -- STRICTLY OFF BY DEFAULT
  _eventFrame = nil,
}

local function getDbStore()
  if type(ForeverLevelAIDB) == "table" then
    ForeverLevelAIDB.dialogHelper = ForeverLevelAIDB.dialogHelper or { enabled = false }
    return ForeverLevelAIDB.dialogHelper
  end
  return nil
end

-- Returns a plain number, or nil when the value is missing/secret (never indexes or compares secrets).
local function safeNumber(value)
  if value == nil then return nil end
  if issecretvalue and issecretvalue(value) then return nil end
  return tonumber(value)
end

local function safeCount(fn)
  if type(fn) ~= "function" then return 0 end
  return safeNumber(fn()) or 0
end

function QuestDialogHelper:ShouldAutomate()
  if not self._enabled then
    return false
  end
  if InCombatLockdown and InCombatLockdown() then
    return false
  end
  if IsShiftKeyDown and IsShiftKeyDown() then
    return false
  end
  return true
end

function QuestDialogHelper:IsEnabled()
  return self._enabled
end

function QuestDialogHelper:SetEnabled(flag)
  self._enabled = not not flag
  local store = getDbStore()
  if store then
    store.enabled = self._enabled
  end
  return self._enabled
end

function QuestDialogHelper:HandleEvent(event)
  if not self:ShouldAutomate() then
    return false
  end

  if event == "GOSSIP_SHOW" then
    if C_GossipInfo and C_GossipInfo.GetActiveQuests then
      local active = C_GossipInfo.GetActiveQuests() or {}
      for _, q in ipairs(active) do
        if q.isComplete and C_GossipInfo.SelectActiveQuest and q.questID then
          pcall(C_GossipInfo.SelectActiveQuest, q.questID)
          return true
        end
      end
    end
    if C_GossipInfo and C_GossipInfo.GetAvailableQuests then
      local avail = C_GossipInfo.GetAvailableQuests() or {}
      if avail[1] and C_GossipInfo.SelectAvailableQuest and avail[1].questID then
        pcall(C_GossipInfo.SelectAvailableQuest, avail[1].questID)
        return true
      end
    end
  elseif event == "QUEST_DETAIL" then
    if AcceptQuest then
      pcall(AcceptQuest)
      return true
    end
  elseif event == "QUEST_PROGRESS" then
    if IsQuestCompletable and IsQuestCompletable() and CompleteQuest then
      pcall(CompleteQuest)
      return true
    end
  elseif event == "QUEST_GREETING" then
    -- NPC offering several quests: turn in a completed active quest first, else take the first offer.
    local numActive = safeCount(GetNumActiveQuests)
    local numAvailable = safeCount(GetNumAvailableQuests)
    if numActive > 0 and type(GetActiveTitle) == "function" and type(SelectActiveQuest) == "function" then
      for i = 1, numActive do
        local _, isComplete = GetActiveTitle(i)
        if not (issecretvalue and issecretvalue(isComplete)) and isComplete then
          pcall(SelectActiveQuest, i)
          return true
        end
      end
    end
    if numAvailable > 0 and type(SelectAvailableQuest) == "function" then
      pcall(SelectAvailableQuest, 1)
      return true
    end
  elseif event == "QUEST_COMPLETE" then
    -- Never auto-choose when the player has several reward choices, and never pass a nil index:
    -- with nothing to choose the index is 0, with a single reward it is 1.
    local numChoices = type(GetNumQuestChoices) == "function" and safeNumber(GetNumQuestChoices()) or nil
    if numChoices and numChoices <= 1 and type(GetQuestReward) == "function" then
      pcall(GetQuestReward, numChoices == 1 and 1 or 0)
      return true
    end
  end

  return false
end

function QuestDialogHelper:Init()
  if self._initialized then return end
  self._initialized = true

  local store = getDbStore()
  if store and store.enabled == true then
    self._enabled = true
  else
    self._enabled = false
  end

  local frame = CreateFrame("Frame", "FLAI_QuestDialogHelperFrame")
  frame:RegisterEvent("GOSSIP_SHOW")
  frame:RegisterEvent("QUEST_DETAIL")
  frame:RegisterEvent("QUEST_PROGRESS")
  frame:RegisterEvent("QUEST_COMPLETE")
  frame:RegisterEvent("QUEST_GREETING")
  frame:SetScript("OnEvent", function(_, event)
    self:HandleEvent(event)
  end)
  self._eventFrame = frame
end

ns.Utilities.QuestDialogHelper = QuestDialogHelper
