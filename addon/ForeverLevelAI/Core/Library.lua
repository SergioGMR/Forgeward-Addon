-- Quest 82208. Keep the existing candidates out of recommendations until
-- the client shows this character the complete choice at turn-in.
local _, ns = ...
local S = ns.Sanitize
local quest = 82208
local candidates = {277254,277258,277260}

function ns.LibraryStatus(book, held)
  local api = S.SafeTable(C_QuestLog)
  local ok, raw = S.SafeCall(api and api.IsQuestFlaggedCompleted, book.questId)
  local done = ok and S.SafeBool(raw)
  if done then return "LIBRARY_DONE" end
  if held[book.itemId] then return "LIBRARY_HELD" end
  if ok and done == false then return "LIBRARY_PENDING" end
  return "LIBRARY_UNKNOWN"
end

function ns.LibraryChoices()
  local db = S.SafeTable(_G.ForeverLevelAICharDB)
  local verified = db and db.libraryOffer == "1.60.1:82208"
  return candidates, verified
end

function ns.QuestRewards(id)
  local base = ns.ItemRewards()[id]
  if base or id ~= quest then return base end
  local ids, verified = ns.LibraryChoices()
  if not verified then return end
  local choices = {}
  for i,item in ipairs(ids) do choices[i] = -item end
  return choices
end

local function number(fn)
  local ok, value = S.SafeCall(fn)
  if ok then return S.SafeNum(value) end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("QUEST_COMPLETE")
frame:SetScript("OnEvent",function()
  if number(GetQuestID) ~= quest or number(GetNumQuestChoices) ~= #candidates then return end
  local found = {}
  for i=1,#candidates do
    local ok, raw = S.SafeCall(GetQuestItemLink,"choice",i)
    local link = ok and S.SafeStr(raw)
    local id = link and tonumber(link:match("item:(%d+)"))
    if not id or found[id] then return end
    found[id] = true
  end
  for _,id in ipairs(candidates) do if not found[id] then return end end
  if _G.ForeverLevelAICharDB then
    ForeverLevelAICharDB.libraryOffer = "1.60.1:82208"
  end
end)
