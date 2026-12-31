-- Forgeward - Navigation Stack, Recent Items & Taint-Free Item Hooks (Lua 5.1)
-- 30-deep Back/Forward stack, 8-entry recent items list, hooksecurefunc-only Alt+Click & Shift+Click.
local ADDON_NAME, ns = ...
ns = ns or {}
ns.UI = ns.UI or {}

local MAX_HISTORY = 30
local MAX_RECENT = 8

local Nav = {
  _history = {},
  _index = 0,
  _recent = {},
  _hooksInstalled = false,
  _altClickEnabled = true,
  _onNavigate = nil,
  _onOpenItemCard = nil,
  _onShiftLinkCapture = nil,
}

local function isSecret(v)
  return issecretvalue and issecretvalue(v) or false
end

local function cloneState(state)
  local copy = {}
  if type(state) == "table" then
    for k, v in pairs(state) do
      copy[k] = v
    end
  end
  copy.section = copy.section or "dashboard"
  copy.scrollOffset = tonumber(copy.scrollOffset) or 0
  return copy
end

function Nav:Reset()
  self._history = {}
  self._index = 0
end

function Nav:SetOnNavigate(fn)
  self._onNavigate = fn
end

function Nav:SetOnOpenItemCard(fn)
  self._onOpenItemCard = fn
end

function Nav:SetOnShiftLinkCapture(fn)
  self._onShiftLinkCapture = fn
end

function Nav:SetAltClickEnabled(flag)
  self._altClickEnabled = not not flag
end

function Nav:IsAltClickEnabled()
  return self._altClickEnabled
end

function Nav:Current()
  if self._index >= 1 and self._index <= #self._history then
    return self._history[self._index]
  end
  return nil
end

function Nav:GetHistory()
  return self._history
end

function Nav:GetHistorySize()
  return #self._history
end

function Nav:CanGoBack()
  return self._index > 1
end

function Nav:Previous()
  return self._history[self._index - 1]
end

function Nav:CanGoForward()
  return self._index >= 1 and self._index < #self._history
end

function Nav:UpdateScroll(scrollOffset)
  local cur = self:Current()
  if cur then
    cur.scrollOffset = tonumber(scrollOffset) or 0
  end
end

-- Retire the current page, so that the next Push takes its place in the history.
function Nav:DropCurrent()
  if self:Current() then
    tremove(self._history, self._index)
    self._index = self._index - 1
  end
end

function Nav:Push(state)
  local entry = cloneState(state)
  local cur = self:Current()
  if cur and cur.section == entry.section and cur.cardId == entry.cardId and cur.cardKind == entry.cardKind
    and cur.routeTab == entry.routeTab and cur.line == entry.line and not entry.destination then
    -- Moving to a different step after Back retires the previous step's quest detail.
    if cur.stepIndex ~= entry.stepIndex then
      while #self._history > self._index do tremove(self._history) end
    end
    cur.scrollOffset = entry.scrollOffset
    cur.query = entry.query
    cur.stepIndex = entry.stepIndex
    return cur
  end

  -- Truncate forward branch when pushing after Back()
  while #self._history > self._index do
    tremove(self._history)
  end

  tinsert(self._history, entry)
  self._index = #self._history

  -- Enforce 30-deep cap by dropping oldest entry
  while #self._history > MAX_HISTORY do
    tremove(self._history, 1)
    self._index = self._index - 1
  end

  if self._onNavigate then
    pcall(self._onNavigate, entry, "push")
  end
  return entry
end

function Nav:Back()
  if not self:CanGoBack() then
    return nil
  end
  self._index = self._index - 1
  local entry = self._history[self._index]
  if self._onNavigate then
    pcall(self._onNavigate, entry, "back")
  end
  return entry
end

function Nav:Forward()
  if not self:CanGoForward() then
    return nil
  end
  self._index = self._index + 1
  local entry = self._history[self._index]
  if self._onNavigate then
    pcall(self._onNavigate, entry, "forward")
  end
  return entry
end

-- The display name of an item: its own text (synthetic), else the client's (core/Names.lua), else "Item #id".
local function nameOf(item, id)
  if ns.Names and ns.Names.ForRecord then
    return (ns.Names.ForRecord("item", item, id))
  end
  return item.name or ("Item #" .. tostring(id))
end

function Nav:RecordRecentItem(item)
  if type(item) ~= "table" or not item.id then
    return self._recent
  end
  local targetId = tonumber(item.id) or item.id
  for i = #self._recent, 1, -1 do
    if self._recent[i] and self._recent[i].id == targetId then
      tremove(self._recent, i)
    end
  end
  tinsert(self._recent, 1, {
    ownName = type(item) == "table" and type(item.name) == "string" and item.name ~= "",
    -- a synthetic record's id is invented or unverified: its label is never replaced by a client name
    synthetic = item.synthetic == true,
    id = targetId,
    name = nameOf(item, targetId),
    quality = tonumber(item.quality) or 1,
    slot = item.slot,
  })
  while #self._recent > MAX_RECENT do
    tremove(self._recent)
  end
  return self._recent
end

-- A name that read "Item #id" when the item was recorded is refreshed once the client has loaded it.
function Nav:GetRecentItems()
  if ns.Names and ns.Names.ItemName then
    for _, entry in ipairs(self._recent) do
      if not entry.synthetic then
        local name, loaded = ns.Names.ItemName(entry.id, { noRequest = true })
        if loaded and not entry.ownName then
          entry.name = name
        end
      end
    end
  end
  return self._recent
end

function Nav:OpenItemCard(itemId, itemMeta)
  local id = tonumber(itemId)
  if not id then return nil end
  local record = itemMeta
  if not record and ForeverLevelAI_Compendium and ForeverLevelAI_Compendium.GetItem then
    record = ForeverLevelAI_Compendium:GetItem(id)
  end
  self:RecordRecentItem(record or { id = id, name = "Item #" .. tostring(id) })
  self:Push({
    section = "gear",
    cardKind = "item",
    cardId = id,
    scrollOffset = 0,
  })
  if self._onOpenItemCard then
    pcall(self._onOpenItemCard, id, record)
  end
  return id
end

local function extractItemIdFromLink(link)
  if isSecret(link) or type(link) ~= "string" then
    return nil
  end
  local idStr = strmatch(link, "item:(%d+)")
  return idStr and tonumber(idStr) or nil
end

function Nav:InstallItemHooks()
  if self._hooksInstalled then
    return true
  end
  self._hooksInstalled = true

  if hooksecurefunc and _G.HandleModifiedItemClick then
    hooksecurefunc("HandleModifiedItemClick", function(link)
      if isSecret(link) then return end
      if self._altClickEnabled and IsAltKeyDown and IsAltKeyDown() then
        local itemId = extractItemIdFromLink(link)
        if itemId then
          self:OpenItemCard(itemId)
        end
      end
    end)
  end

  if hooksecurefunc and _G.ChatEdit_InsertLink then
    hooksecurefunc("ChatEdit_InsertLink", function(link)
      if isSecret(link) then return end
      if type(link) ~= "string" then return end
      if IsShiftKeyDown and IsShiftKeyDown() then
        if self._onShiftLinkCapture then
          pcall(self._onShiftLinkCapture, link)
        end
      end
    end)
  end

  return true
end

ns.UI.Nav = Nav
ns.Nav = Nav
