-- Forgeward - Main 1040x680 Modular Shell Window (Lua 5.1)
-- Layout of the mockup (Shell.dc.html): a 76 px rail of 11 icon buttons, a 204 px sub-column (title, Ctrl+K search, route
-- sub-sections, sync status, Reload) and the content (header, then for Route: preset pills, the step list, the weight
-- sliders and the coach card). Back/Forward nav, EntityFirewall Coach cards and the FLAI1 clipboard live here too.
local ADDON_NAME, ns = ...
ns = ns or {}
ns.UI = ns.UI or {}

local SECTIONS = {
  { id = "dashboard", labelKey = "SEC_DASHBOARD", defaultLabel = "Dashboard", railKey = "RAIL_DASHBOARD", railLabel = "Home" },
  { id = "route", labelKey = "SEC_ROUTE", defaultLabel = "Route & Strategy", railKey = "RAIL_ROUTE", railLabel = "Route" },
  { id = "chains", labelKey = "SEC_CHAINS", defaultLabel = "Chains & Attunements", railKey = "RAIL_CHAINS", railLabel = "Chains" },
  { id = "gear", labelKey = "SEC_GEAR", defaultLabel = "Gear & upgrades", railKey = "RAIL_GEAR", railLabel = "Gear" },
  { id = "classes", labelKey = "SEC_CLASSES", defaultLabel = "Classes & Trainers", railKey = "RAIL_CLASSES", railLabel = "Classes" },
  { id = "dungeons", labelKey = "SEC_DUNGEONS", defaultLabel = "Dungeons & Raids", railKey = "RAIL_DUNGEONS", railLabel = "Dungeons" },
  { id = "professions", labelKey = "SEC_PROFESSIONS", defaultLabel = "Professions", railKey = "RAIL_PROFESSIONS", railLabel = "Professions" },
  { id = "economy", labelKey = "SEC_ECONOMY", defaultLabel = "Economy & Crates", railKey = "RAIL_ECONOMY", railLabel = "Economy" },
  { id = "collectibles", labelKey = "SEC_COLLECTIBLES", defaultLabel = "Rares & Library Books", railKey = "RAIL_COLLECTIBLES", railLabel = "Rares" },
  { id = "chronicle", labelKey = "SEC_CHRONICLE", defaultLabel = "Chronicle Analytics", railKey = "RAIL_CHRONICLE", railLabel = "Stats" },
  { id = "coach", labelKey = "SEC_COACH", defaultLabel = "Inbox & sync", railKey = "RAIL_COACH", railLabel = "Inbox" },
}

local STRATEGY_PRESETS = {
  fastest = { xp = 1.0, gear = 0.25, gold = 0.1, prof = 0.05, unlock = 0.35, rep = 0.05, comp = 0.0, riskPenalty = 0.2 },
  balanced = { xp = 0.8, gear = 0.45, gold = 0.3, prof = 0.25, unlock = 0.4, rep = 0.25, comp = 0.2, riskPenalty = 0.35 },
  hardcore = { xp = 0.65, gear = 0.65, gold = 0.3, prof = 0.35, unlock = 0.4, rep = 0.2, comp = 0.1, riskPenalty = 1.25 },
  economy = { xp = 0.55, gear = 0.3, gold = 1.0, prof = 0.85, unlock = 0.35, rep = 0.35, comp = 0.15, riskPenalty = 0.3 },
  dungeon_gear = { xp = 0.7, gear = 1.0, gold = 0.25, prof = 0.2, unlock = 0.55, rep = 0.35, comp = 0.15, riskPenalty = 0.4 },
  completionist = { xp = 0.5, gear = 0.4, gold = 0.3, prof = 0.5, unlock = 0.6, rep = 0.85, comp = 1.0, riskPenalty = 0.3 },
}

-- Window geometry (the mockup's 1040x680 window)
local WINDOW_W, WINDOW_H = 1040, 680
local RAIL_W, RAIL_BTN_H = 76, 59
local SUB_W = 204
local CONTENT_W = WINDOW_W - RAIL_W - SUB_W -- 760
local CONTENT_PAD_X, CONTENT_PAD_TOP, CONTENT_PAD_BOTTOM = 20, 18, 20
local INNER_W = CONTENT_W - 2 * CONTENT_PAD_X -- 720
local HEADER_H = 64
local MAX_STEP_ROWS = 9
local STEP_ROW_H = 46
local PILL_ROW_H = 28
local WHITE8 = "Interface\\Buttons\\WHITE8X8"

-- The sub-sections of Route.
local ROUTE_TABS = {
  { id = "steps", key = "SUB_STEPS", fallback = "Steps" },
  { id = "weights", key = "SUB_WEIGHTS", fallback = "Strategy weights" },
  { id = "avoid", key = "SUB_AVOID", fallback = "Zones & skipped quests" },
  { id = "history", key = "SUB_HISTORY", fallback = "History" },
}

-- preset pills, in the mockup order
local PRESET_ORDER = { "fastest", "balanced", "hardcore", "economy", "dungeon_gear", "completionist" }
local PRESET_LABELS = {
  fastest = { "STRAT_FASTEST", "Fastest" },
  balanced = { "STRAT_BALANCED", "Balanced" },
  hardcore = { "STRAT_HARDCORE", "Hardcore Safe" },
  economy = { "STRAT_ECONOMY", "Economy & Mount Gold" },
  dungeon_gear = { "STRAT_DUNGEON_GEAR", "Dungeon & Gear" },
  completionist = { "STRAT_COMPLETIONIST", "Completionist" },
}

-- the weight sliders, in the mockup order
local WEIGHT_ORDER = { "xp", "gear", "gold", "prof", "unlock", "rep", "comp", "riskPenalty" }
local WEIGHT_LABELS = {
  xp = { "WEIGHT_XP", "XP Rate" },
  gear = { "WEIGHT_GEAR", "Gear Value" },
  gold = { "WEIGHT_GOLD", "Gold & Mount" },
  prof = { "WEIGHT_PROF", "Professions" },
  unlock = { "WEIGHT_UNLOCK", "Chain Unlocks" },
  rep = { "WEIGHT_REP", "Reputation" },
  comp = { "WEIGHT_COMP", "Completion" },
  riskPenalty = { "WEIGHT_RISK", "Risk Penalty" },
}
local WEIGHT_STEP = 0.05
local WEIGHT_LABEL_W = 112
local function weightMax(key)
  return key == "riskPenalty" and 1.5 or 1
end

local MIDDOT = "\194\183" -- U+00B7 as UTF-8
local EMDASH = "\226\128\148" -- U+2014
local ARROW_RIGHT = "\226\134\146" -- U+2192

local Shell = {
  _initialized = false,
  _activeSection = "dashboard",
  _activePreset = "balanced",
  _customWeights = nil,
  _clipboardText = "",
  _clipboardMode = nil, -- "export" | "import" | nil
  _lastImport = nil,
  _syncReloadOffered = false,
  _lastViewModel = nil,
  _omniboxOpen = false,
  _omniboxResults = {},
  _itemRefHooked = false,
  _reloadOffer = false,
  _routeTab = "steps", -- the active sub-section of Route
  _skipped = {}, -- step keys skipped with "Skip step" (this session only; the solver does not know them)
  _dismissed = {}, -- coach suggestion ids discarded from the card (this session only)
  _appliedFallback = {}, -- coach suggestions applied this session when SavedVariables are not there (normally unused)
  _companionNotice = nil, -- the line that says the companion strategy was applied (Dashboard and Coach show it)
  _companionPending = false, -- an inbox waits for the end of combat
  frame = nil,
  questOptions = nil,
  omniboxEdit = nil,
  clipboardEdit = nil,
  contentTitle = nil,
  contentBody = nil,
  railButtons = {},
  weightOrder = WEIGHT_ORDER,
}

local function L(key, fallback)
  if type(ns.L) == "table" and ns.L[key] ~= nil then
    return ns.L[key]
  end
  return fallback or key
end

-- A failure of the sync codec (Core/Sync.lua) in the language of the client: Sync names a code (a locale key of
-- Sync.ERROR_TEXT) and its arguments; the English message it also returns is the fallback when there is no code.
local function renderSyncCode(code, args)
  local texts = ns.Sync and ns.Sync.ERROR_TEXT
  local fallback = type(texts) == "table" and texts[code] or nil
  if type(fallback) ~= "string" then return nil end
  local values = {}
  if code == "SYNC_ERR_NOT_SNAPSHOT" then
    -- the reason inside the parentheses is a code of its own
    local why = type(args[1]) == "string" and renderSyncCode(args[1], { args[2] }) or nil
    values[1] = why or tostring(args[1])
  else
    for n = 1, #args do values[n] = args[n] end
  end
  local count = code == "SYNC_ERR_NOT_SNAPSHOT" and 1 or #args
  for _, candidate in ipairs({ L(code, fallback), fallback }) do
    local ok, text = pcall(format, candidate, unpack(values, 1, count))
    if ok then return text end
  end
  return nil
end

local function syncErrorText(message, code, args)
  if type(code) == "string" then
    local text = renderSyncCode(code, type(args) == "table" and args or {})
    if text then return text end
  end
  return message
end

local function printMsg(msg)
  if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ccff[Forgeward]|r " .. tostring(msg))
  end
end

local function inCombat()
  return InCombatLockdown and InCombatLockdown() and true or false
end

local function copyWeights(src)
  local out = {}
  for k, v in pairs(src) do
    out[k] = v
  end
  return out
end

-- The weights to start with: the preset's, each key replaced by the saved custom value when that is a finite number >= 0
-- (anything else, or no saved table at all, keeps the preset's value). Returns the weights and whether any differs.
local function restoreWeights(preset, saved)
  local out = copyWeights(preset)
  local custom = false
  if type(saved) == "table" then
    for key, base in pairs(preset) do
      local v = saved[key]
      if type(v) == "number" and v == v and v >= 0 and v < math.huge and v ~= base then
        out[key] = v
        custom = true
      end
    end
  end
  return out, custom
end

-- Marks the route dirty: Init.lua's replan runs after its debounce (and never in combat). A missing Init is a no-op.
local function markRouteDirty()
  local route = ns.Route
  if type(route) == "table" and type(route.MarkDirty) == "function" then
    pcall(route.MarkDirty, route)
  end
end

-- The title shown for a step: Init's resolver (the episode's title, else the quest title from Names), else the step's own.
local function stepTitle(step)
  local route = ns.Route
  if type(route) == "table" and type(route.StepTitle) == "function" then
    local ok, title = pcall(route.StepTitle, step)
    if ok and type(title) == "string" and title ~= "" then
      return title
    end
  end
  return tostring(step.title or step.id or "?")
end

-- The quest log heading of a quest, as Chains shows it: the only zone of a quest the data lacks. The log is read
-- when the first row needs it, and once per painting.
local function journalReader()
  local headers
  return function(id)
    if type(id) ~= "number" then return nil end
    if not headers then
      local details = ns.UI.Details
      headers = details and details.JournalHeaders and details.JournalHeaders() or {}
    end
    return headers[id]
  end
end

-- The zone text of a step: the name of its map; else the name the client gives the map of the quest's zone (the Zones
-- record of the compendium holds the map, no text); else the map label (it is all there is of a map the client does not
-- name); else "zone <id>"; with neither a map nor a zone, the quest log heading, else "?".
local function stepZoneText(step, journal)
  local Names = ns.Names
  local mapLabel = nil
  if step.mapId ~= nil and Names and Names.MapName then
    local ok, name, resolved = pcall(Names.MapName, step.mapId)
    if ok and name then
      if resolved == true then
        return tostring(name)
      end
      mapLabel = tostring(name)
    end
  end
  local zoneId = tonumber(step.zoneId)
  if zoneId == nil and type(step.episode) == "table" then
    zoneId = tonumber(step.episode.zoneId)
  end
  if zoneId ~= nil then
    local data = _G.ForeverLevelAI_CompendiumData
    local zones = type(data) == "table" and data.Zones or nil
    local record = type(zones) == "table" and zones[zoneId] or nil
    if type(record) == "table" and Names and Names.ForZone then
      local ok, name, resolved = pcall(Names.ForZone, record)
      if ok and resolved == true and name then
        return tostring(name)
      end
    end
    return mapLabel or format(L("STEP_ZONE_FALLBACK", "zone %s"), tostring(zoneId))
  end
  return mapLabel or (step.mapId == nil and journal and journal(step.id)) or "?"
end

-- One text line per planned step: "<n>. <title> | <zone or map> | <xp> XP" (Phase 4 draws the real route UI).
local function routeLines(steps, journal)
  local lines = {}
  for i, step in ipairs(steps) do
    local zone = stepZoneText(step, journal)
    local xp = math.floor((tonumber(step.questXp) or 0) + (tonumber(step.mobXp) or 0) + 0.5)
    lines[i] = format(L("ROUTE_LINE", "%d. %s | %s | %d XP"), i, stepTitle(step), zone, xp)
  end
  return lines
end

-- The key a step is skipped by: its id (episode id), else its place in the route.
local function stepKey(step, index)
  local id = step.id
  if id == nil then id = step.episodeId end
  if id == nil then return "#" .. tostring(index) end
  return tostring(id)
end

-- Whether the quest of the step is on the character's not-available list (ns.RouteBlock, Init.lua). The solver leaves
-- those out of the next plan; this hides them from the plan already pushed.
local function isBlockedStep(step)
  local block = ns.RouteBlock
  local list = type(block) == "table" and type(block.Get) == "function" and block.Get() or nil
  return list ~= nil and type(step.id) == "number" and list[step.id] == true
end

-- The steps of the route without the ones skipped this session and the not-available quests. Skipping is display only: the
-- solver plans from the episodes and does not know the session list.
function Shell:VisibleSteps(route)
  local out = {}
  for i, step in ipairs(route) do
    if type(step) == "table" and not self._skipped[stepKey(step, i)] and not isBlockedStep(step) then
      out[#out + 1] = step
    end
  end
  return out
end

-- "Quest" / "Grind" / "Dungeon" / "Step": the episodes of the plan carry no kind of their own, so it comes from what the
-- step pays; a step that pays nothing known is still a quest when it is in the player's log.
local function stepKindText(step)
  local episode = type(step.episode) == "table" and step.episode or {}
  if episode.isDungeon == true or step.isDungeon == true then
    return L("STEP_KIND_DUNGEON", "Dungeon")
  end
  if (tonumber(step.questXp) or 0) > 0 then
    return L("STEP_KIND_QUEST", "Quest")
  end
  if (tonumber(step.mobXp) or 0) > 0 then
    return L("STEP_KIND_GRIND", "Grind")
  end
  local hud = ns.UI.HUD
  local kind = hud and hud.StepKind and hud.StepKind(step)
  if kind == "complete" or kind == "turnin" then
    return L("STEP_KIND_QUEST", "Quest")
  end
  return L("STEP_KIND_OTHER", "Step")
end

-- The sub line of a row: "<kind> . <zone>", then the level of the quest and its minimum ("Lvl 12 . min 10", the level in its
-- difficulty colour) when the episode of the step has them.
local function stepSubText(step, journal)
  local text = stepKindText(step) .. " " .. MIDDOT .. " " .. stepZoneText(step, journal)
  local episode = type(step.episode) == "table" and step.episode or nil
  if episode then
    local level = ns.UI.Skin.QuestLevelText(episode.level, episode.minLevel)
    if level then text = text .. " " .. MIDDOT .. " " .. level end
  end
  return text
end

-- Utility per minute of a step, rounded; the dash when the step (and its explanation) carries none, or when it is 0
-- only because neither the quest nor the monster experience is known.
local function stepUtilityText(step)
  local explanation = type(step.explanation) == "table" and step.explanation or nil
  local value = tonumber(step.utilityPerMin)
  if value == nil and explanation then value = tonumber(explanation.utilityPerMin) end
  if value == nil or value ~= value or value == math.huge or value == -math.huge then
    return EMDASH
  end
  if value == 0 and (tonumber(step.questXp) or 0) <= 0 and (tonumber(step.mobXp) or 0) <= 0 then
    return EMDASH
  end
  return format("%d", math.floor(value + 0.5))
end

-- The minutes of a step ("here" when it takes none).
local function stepTimeText(step)
  local explanation = type(step.explanation) == "table" and step.explanation or nil
  local minutes = tonumber(step.totalMinutes)
  if minutes == nil and explanation then minutes = tonumber(explanation.totalMinutes) end
  if minutes == nil then minutes = tonumber(step.minutes) end
  minutes = minutes or 0
  local rounded = math.floor(minutes + 0.5)
  if rounded <= 0 then
    return L("STEP_HERE", "here")
  end
  return format(L("STEP_MINUTES", "%d min"), rounded)
end

local function publicNumber(value, default)
  if issecretvalue and issecretvalue(value) then return default end
  local n = tonumber(value)
  if n and n == n and math.abs(n) ~= math.huge then return n end
  return default
end

local function safeString(v)
  if type(v) ~= "string" then return nil end
  if issecretvalue and issecretvalue(v) then return nil end
  if v == "" then return nil end
  return v
end

-- "<name> . level N . <zone>": the character and where it is, every piece optional (a missing API or a secret value drops
-- that piece).
local function characterSubtitle()
  local parts = {}
  local name = UnitName and select(1, UnitName("player"))
  name = safeString(name)
  if name then parts[#parts + 1] = name end
  local level = UnitLevel and UnitLevel("player")
  if type(level) == "number" and not (issecretvalue and issecretvalue(level)) and level > 0 then
    parts[#parts + 1] = format(L("HDR_LEVEL", "level %d"), level)
  end
  local zone
  for _, getter in ipairs({ _G.GetZoneText, _G.GetRealZoneText }) do
    if type(getter) == "function" and not zone then
      local ok, res = pcall(getter)
      if ok then zone = safeString(res) end
    end
  end
  if zone then parts[#parts + 1] = zone end
  return table.concat(parts, " " .. MIDDOT .. " ")
end

-- The state of the companion inbox for the sub-column, read from the global only: the inbox addon is loaded by
-- /flai sync (or the Coach section), never by drawing the window.
function Shell:GetSyncStatus()
  local raw = _G.ForeverLevelAI_SyncData
  if issecretvalue and issecretvalue(raw) then raw = nil end
  if type(raw) ~= "table" then
    return { synced = false, notLoaded = true, recommendations = 0 }
  end
  if ns.Sync and ns.Sync.PlayerInbox and not ns.Sync.PlayerInbox() then
    return { synced = false, recommendations = 0 }
  end
  local generatedAt = publicNumber(raw.generatedAt, publicNumber(raw.syncedAt, 0))
  local recs = type(raw.recommendations) == "table" and #raw.recommendations or 0
  local status = {
    synced = generatedAt > 0 or recs > 0,
    version = tonumber(raw.schemaVersion or raw.version) or 1,
    generatedAt = generatedAt,
    recommendations = recs,
  }
  if status.synced then
    local now = type(_G.GetServerTime) == "function" and _G.GetServerTime() or (type(time) == "function" and time()) or nil
    if type(now) == "number" then
      -- Appending a reply deliberately leaves the strategy's syncedAt alone.
      -- Show the age of the newer advice without changing any replay stamp.
      local latest = generatedAt
      for i=1,recs do
        local card = ns.Sanitize and ns.Sanitize.SafeTable(raw.recommendations[i])
        local provider = card and ns.Sanitize.SafeStr(card.providerId)
        if provider == "flai-coach" or provider == "flai-mcp" then
          local at = publicNumber(card.createdAt, 0)
          if at > latest and at <= now + 60 then latest, status.newerAdvice = at, true end
        end
      end
      if latest > 0 then status.minutes = math.max(0, math.floor((now - latest) / 60)) end
    end
  end
  return status
end

-- The key a suggestion is discarded / applied by: its id, else its title (the same rule GetCoachSuggestion uses).
local function suggestionKey(suggestion)
  return tostring(suggestion.key or suggestion.id or suggestion.title or "?")
end

-- The syncedAt of the inbox that is loaded (0 when there is none): an applied coach suggestion belongs to one send.
local function inboxSyncedAt()
  local raw = _G.ForeverLevelAI_SyncData
  if (issecretvalue and issecretvalue(raw)) or type(raw) ~= "table" then return 0 end
  local at = raw.syncedAt
  if (issecretvalue and issecretvalue(at)) or type(at) ~= "number" or at ~= at or at < 0 or at == math.huge then return 0 end
  return at
end

-- A receipt prevents replay on /reload. Keep the original true for applied
-- changes and distinguish an undo or a change that was already at its limit.
local function appliedStore(self)
  if type(ForeverLevelAIDB) == "table" then
    if type(ForeverLevelAIDB.coachApplied) ~= "table" then ForeverLevelAIDB.coachApplied = {} end
    return ForeverLevelAIDB.coachApplied
  end
  return self._appliedFallback
end

local function safeInteger(n, min)
  if not ns.Sanitize or ns.Sanitize.IsSecret(n) or type(n) ~= "number" or n ~= n or n < min
    or n > 9007199254740991 or n ~= math.floor(n) then return nil end
  return n
end

-- A strategy send can carry the same card with a new syncedAt. The identity
-- of a desktop card is independent of that stamp, even after undo or reload.
local function desktopKey(card)
  if not (ns.Sanitize and ns.Sanitize.SafeTable(card) and ns.Sync and ns.Sync.PlayerKey) then return nil end
  local provider = ns.Sanitize.SafeStr(card.providerId)
  if provider ~= "flai-coach" and provider ~= "flai-mcp" then return nil end
  local id, created = safeInteger(card.id, 1), safeInteger(card.createdAt, 0)
  local player = ns.Sync.PlayerKey()
  if not (id and created and player) then return nil end
  return format("%s:%s:%.0f:%.0f", player, provider, created, id)
end

local function legacyKey(suggestion)
  return tostring(inboxSyncedAt()) .. ":" .. suggestionKey(suggestion)
end

local function appliedKey(suggestion)
  return desktopKey(suggestion) or legacyKey(suggestion)
end

-- Delivery appends cards to Data.lua. Show the most recently delivered
-- desktop advice first and keep the order of legacy cards.
local function displayOrder(cards)
  local ordered = {}
  for _, card in ipairs(cards) do
    if desktopKey(card) then tinsert(ordered, 1, card) else tinsert(ordered, card) end
  end
  return ordered
end

-- Drops what was applied from other sends: the set stays as small as the current inbox.
local function pruneApplied(self)
  local store = appliedStore(self)
  local prefix = tostring(inboxSyncedAt()) .. ":"
  local current = {}
  local raw = ns.Sync and ns.Sync.PlayerInbox and ns.Sync.PlayerInbox()
  if raw and type(raw.recommendations) == "table" then
    for _, card in ipairs(raw.recommendations) do
      local key = desktopKey(card)
      if key then current[key] = true end
    end
  end
  local stale = {}
  for key in pairs(store) do
    if not current[key] and (type(key) ~= "string" or string.sub(key, 1, #prefix) ~= prefix) then
      stale[#stale + 1] = key
    end
  end
  for _, key in ipairs(stale) do store[key] = nil end
end

local function coachReceipt(self, suggestion)
  if type(suggestion) ~= "table" then return nil end
  local store = appliedStore(self)
  local result = store[appliedKey(suggestion)] or store[legacyKey(suggestion)]
  if result == true or result == "undone" or result == "unchanged" then return result end
end

function Shell:IsCoachSuggestionApplied(suggestion)
  return coachReceipt(self, suggestion) == true
end

-- Preview and apply use the same bounds, including when the player changed
-- the strategy between receiving the advice and opening it.
function Shell:CoachChanges(suggestion)
  local changes = {}
  local delta = suggestion and ns.Sanitize and ns.Sanitize.SafeTable(suggestion.proposedWeightDelta)
  if not delta then return changes end
  local weights = self:GetWeights()
  for _, key in ipairs(WEIGHT_ORDER) do
    local d = ns.Sanitize.SafeNum(delta[key])
    local before = weights[key]
    if d and d ~= 0 and d > -math.huge and d < math.huge and before ~= nil then
      local after = math.max(0, math.min(weightMax(key), before + d))
      changes[#changes + 1] = { key = key, delta = d, before = before, after = after }
    end
  end
  return changes
end

-- The route preview and the full reader show the same result.
function Shell:CoachAction(suggestion, changes)
  local result = coachReceipt(self, suggestion)
  if result == "undone" then return L("COACH_REVERTED", "Undone"), false end
  if result == "unchanged" then return L("COACH_UNCHANGED", "No change"), false end
  if result == true then return L("COACH_APPLIED", "Applied"), false end
  changes = changes or self:CoachChanges(suggestion)
  if #changes == 0 then return L("COACH_APPLY", "Apply to route"), false end
  for _, change in ipairs(changes) do
    if change.before ~= change.after then return L("COACH_APPLY", "Apply to route"), true end
  end
  return L("COACH_UNCHANGED", "No change"), false
end

-- The first recommendation of the inbox that is not discarded, after the EntityFirewall (verified ids become links, the
-- rest plain text). Nothing without the firewall: raw companion text is never shown. Read only, like GetSyncStatus.
function Shell:GetCoachSuggestion(includeDismissed)
  local fw = ns.UI.EntityFirewall
  local raw = _G.ForeverLevelAI_SyncData
  if ns.Sync and ns.Sync.PlayerInbox then raw = ns.Sync.PlayerInbox() end
  if not (fw and type(fw.FilterRecommendation) == "function") then return nil end
  if (issecretvalue and issecretvalue(raw)) or type(raw) ~= "table" or type(raw.recommendations) ~= "table" then
    return nil
  end
  for _, rec in ipairs(displayOrder(raw.recommendations)) do
    if type(rec) == "table" then
      local ok, filtered = pcall(fw.FilterRecommendation, fw, rec)
      if ok and type(filtered) == "table" then
        local key = suggestionKey({ id = filtered.id, title = filtered.title })
        if includeDismissed or not self._dismissed[key] then
          filtered.key = key
          return filtered
        end
      end
    end
  end
  return nil
end

-- The minimap and /flai both refer to the first card in the Coach list.
-- Dismissing its preview must not turn an older card into a new delivery.
function Shell:HasUnreadAdvice()
  local suggestion = self:GetCoachSuggestion(true)
  local key = desktopKey(suggestion)
  return key ~= nil and type(ForeverLevelAIDB) == "table" and ForeverLevelAIDB.coachViewed ~= key
    and not self._dismissed[suggestion.key] and not coachReceipt(self, suggestion)
end

local function refreshMinimap()
  if ns.UI.MinimapButton then ns.UI.MinimapButton:RefreshBadge() end
end

-- The LoadOnDemand compendium (the core), through the main addon's loader: it also preloads the quest bands around the
-- player's level, once, so the first quest lookups of a section do not each load a sub-addon.
local function getCompendium()
  if type(ns.LoadCompendium) == "function" then
    local ok, comp = pcall(ns.LoadCompendium)
    if ok and comp then
      return comp
    end
  end
  if ForeverLevelAI_Compendium then
    return ForeverLevelAI_Compendium
  end
  if C_AddOns and C_AddOns.LoadAddOn then
    pcall(C_AddOns.LoadAddOn, "ForeverLevelAI_Compendium")
  end
  return ForeverLevelAI_Compendium
end

-- A compendium table by id, read from the data root (the readiness report needs the whole quest and item tables, which
-- the accessors only hand out one record at a time). The quest table is the merged one the quest bands fill: a lookup
-- of an id whose band is not loaded loads it. (This is not a table to iterate for "every quest": that sees only the
-- loaded bands. The one scan the readiness code does, the exclusive-group check of Graph.IsEligible, gets its quests
-- from comp:GetExclusiveGroupMembers instead, see GetReadiness.)
local function compendiumTable(kind, comp)
  local root = ForeverLevelAI_CompendiumData
  if type(root) ~= "table" then
    return {}
  end
  if kind == "quests" then
    if comp and type(comp.QuestTable) == "function" then
      local ok, quests = pcall(comp.QuestTable, comp)
      if ok and type(quests) == "table" then
        return quests
      end
    end
    return root.Quests or {}
  end
  return root.Items or {}
end

local function playerLevel()
  local ok, level = pcall(UnitLevel, "player")
  return ok and publicNumber(level, 1) or 1
end

-- What the planner knows of the character: level, faction, race, class, the ids in the quest log and the completed
-- quests (Collect:Progress, not a full snapshot), or just the level when that cannot be taken.
local function readinessState()
  if ns.Collect and ns.Collect.Progress then
    local ok, progress = pcall(ns.Collect.Progress, ns.Collect)
    if ok and type(progress) == "table" then
      return progress
    end
  end
  return { level = playerLevel() }
end

-- The readiness report of a dungeon (one DungeonPrep report), kept between renders. Building one reads the quest log and
-- the completed quests and walks the dungeon's quests and their prerequisite chains, which can sit in several quest
-- bands (sub-addons that load on demand), so the Dungeons section evaluates only the dungeons NEAR THE PLAYER when it
-- opens (READINESS_WINDOW) and the others when their row is opened (Shell:GetDungeonReadiness, also reached by an
-- omnibox hit on a dungeon). Reports are cached per dungeon and rebuilt only when what they were built from changes:
--   * the character's level (read on each render: one UnitLevel call);
--   * the quest log or the completed quests: QUEST_LOG_UPDATE fires when a quest is accepted, abandoned, progressed
--     or turned in, and Init (which already listens to it) calls InvalidateReadiness. Counting the log or the completed
--     list instead would mean reading them, which is the cost being avoided, and would miss a quest swapped for another;
--   * the compendium itself (a freshly loaded compendium).
-- A name arriving from the client (RefreshNames) changes none of that, so it never recomputes.
local READINESS_WINDOW = { below = 5, above = 10 }

function Shell:InvalidateReadiness()
  self._readiness = nil
end

-- The level a dungeon is for: its recommended level, else its minimum.
local function dungeonLevel(d)
  return tonumber(d.recommendedLevel) or tonumber(d.minLevel)
end

-- The dungeons whose level is within [level - below, level + above], in the order given. A dungeon with no level is not near anybody.
function Shell:DungeonsNearPlayer(dungeons, level)
  local out = {}
  local lo, hi = level - READINESS_WINDOW.below, level + READINESS_WINDOW.above
  for _, d in ipairs(type(dungeons) == "table" and dungeons or {}) do
    local dl = type(d) == "table" and dungeonLevel(d)
    if dl and dl >= lo and dl <= hi then
      out[#out + 1] = d
    end
  end
  return out, { minLevel = lo, maxLevel = hi }
end

-- The reports of exactly the dungeons passed, in that order (a dungeon that could not be evaluated has none). Only the
-- dungeons without a cached report are evaluated (one EvaluateAll for those), so asking again, or for a dungeon
-- already seen, costs nothing and loads no band. The same list table comes back while nothing changed.
function Shell:GetReadiness(dungeons, comp)
  if not (comp and type(dungeons) == "table" and ns.Engine and ns.Engine.DungeonPrep and ns.Engine.DungeonPrep.EvaluateAll) then
    return nil
  end
  local level = playerLevel()
  local cache = self._readiness
  if not (cache and cache.level == level and cache.comp == comp) then
    cache = { level = level, comp = comp, byId = {}, lists = {} }
    self._readiness = cache
  end
  local ids, missing = {}, {}
  for _, d in ipairs(dungeons) do
    if type(d) == "table" and d.id ~= nil then
      ids[#ids + 1] = tostring(d.id)
      if cache.byId[d.id] == nil then
        missing[#missing + 1] = d
      end
    end
  end
  if #missing > 0 then
    local state = readinessState()
    local profiles = ns.Engine.GearProfiles
    local specProfile = profiles and profiles.For(state)
    if specProfile and ns.Collect and ns.Collect.Inventory then
      local inv = ns.Collect:Inventory()
      state.professions = inv.professions
      state.equippedBySlot = {}
      for _, eq in ipairs(inv.equippedGear or {}) do
        local item = comp.GetItem and comp:GetItem(eq.itemId)
        if item and item.slot and not item.synthetic then state.equippedBySlot[item.slot] = item end
      end
      if not next(state.equippedBySlot) then specProfile = nil end
    end
    if not state.professions and ns.Collect and ns.Collect.Professions then
      state.professions = ns.Collect:Professions()
    end
    local ok, reports = pcall(
      ns.Engine.DungeonPrep.EvaluateAll,
      ns.Engine.DungeonPrep,
      missing,
      state,
      compendiumTable("quests", comp),
      compendiumTable("items", comp),
      specProfile,
      -- the quests of an exclusive group, without loading every quest band (Graph.IsEligible)
      {
        exclusiveMembers = function(group)
          return comp:GetExclusiveGroupMembers(group)
        end,
      }
    )
    if not ok or type(reports) ~= "table" then
      return nil
    end
    for _, r in ipairs(reports) do
      cache.byId[r.dungeonId] = r
    end
    cache.lists = {}
  end
  local key = table.concat(ids, ",")
  local list = cache.lists[key]
  if not list then
    list = {}
    for _, d in ipairs(dungeons) do
      local r = type(d) == "table" and cache.byId[d.id]
      if r then
        list[#list + 1] = r
      end
    end
    cache.lists[key] = list
  end
  return list
end

-- The readiness report of ONE dungeon, by id (the row of the Dungeons section being opened): evaluates it, and so loads
-- the quest bands it needs, if it has not been evaluated yet. nil for an id the compendium does not list.
function Shell:GetDungeonReadiness(dungeonId)
  local comp = getCompendium()
  local dungeon = comp and comp.GetDungeon and comp:GetDungeon(tonumber(dungeonId))
  if not dungeon then
    return nil
  end
  local reports = self:GetReadiness({ dungeon }, comp)
  return reports and reports[1] or nil
end

-- One line about quest bands that did not load (a disabled or missing sub-addon), or nil when every band that was asked
-- for loaded. It is text for the Chains, Dungeons and Collectibles sections to show; nothing is printed to the chat.
function Shell:GetBandNotice(comp)
  if not (comp and type(comp.GetBandFailures) == "function") then
    return nil
  end
  local ok, failures = pcall(comp.GetBandFailures, comp)
  if not ok or type(failures) ~= "table" or #failures == 0 then
    return nil
  end
  local parts = {}
  for _, f in ipairs(failures) do
    local what = (f.minLevel and f.maxLevel) and format(L("BAND_LEVELS", "levels %d-%d"), f.minLevel, f.maxLevel)
      or L("BAND_NO_LEVEL", "quests without a level")
    parts[#parts + 1] = format(
      L("BAND_ITEM", "%s (%s: disabled or missing addon %s)"),
      what, tostring(f.reason or L("BAND_NOT_LOADED", "not loaded")), tostring(f.addon)
    )
  end
  return format(L("BAND_NOTICE", "Quest data not available for %s."), table.concat(parts, "; "))
end

local function getSyncData()
  if ns.Sync and ns.Sync.LoadCompanionInbox then
    local ok, data = pcall(ns.Sync.LoadCompanionInbox, ns.Sync)
    if ns.Sync.PlayerInbox and not ns.Sync.PlayerInbox() then return {} end
    if ok and type(data) == "table" then
      return data
    end
  end
  if not ForeverLevelAI_SyncData and C_AddOns and C_AddOns.LoadAddOn then
    pcall(C_AddOns.LoadAddOn, "ForeverLevelAI_Sync")
  end
  return ForeverLevelAI_SyncData or { version = 1, recommendations = {} }
end

-- Gear and the reader must agree on both the character and the card number.
-- Merely looking up an item must never acknowledge, dismiss or apply advice.
local function coachCards(self, inbox)
  local cards, pasted, stripped = {}, nil, 0
  local fw = ns.UI.EntityFirewall
  local recs = inbox and inbox.recommendations
  if ns.Sanitize then recs = ns.Sanitize.SafeTable(recs) end
  if type(recs) == "table" and fw and type(fw.FilterRecommendation) == "function" then
    for _, rec in ipairs(displayOrder(recs)) do
      local ok, card = pcall(fw.FilterRecommendation, fw, rec)
      if ok and type(card) == "table" then
        stripped = stripped + (card.strippedCount or 0)
        tinsert(cards, card)
      end
    end
  end
  local paste = self._pastedAdvice
  if paste and ns.Sync and paste.characterKey == ns.Sync.PlayerKey() then
    -- If the item cache was cold on import, run exactly the same validation
    -- again when opening Gear or the reader. Only filtered text is rendered.
    if paste.pending and fw then
      local ok, card = pcall(fw.FilterRecommendation, fw, paste.pending)
      if ok and card then
        paste.advice = card
        if card.strippedCount == 0 then paste.pending = nil end
      end
    end
    pasted = paste.advice
    stripped = stripped + (pasted.strippedCount or 0)
  end
  return cards, pasted, stripped
end

function Shell:GetSections()
  local list = {}
  for _, sec in ipairs(SECTIONS) do
    tinsert(list, {
      id = sec.id,
      label = L(sec.labelKey, sec.defaultLabel),
    })
  end
  return list
end

function Shell:GetActiveSection()
  return self._activeSection
end

function Shell:GetStrategyPreset()
  return self._activePreset
end

-- The valid strategy ids in a stable (alphabetical) order, for the /flai route feedback.
function Shell:GetStrategyPresetIds()
  local ids = {}
  for id in pairs(STRATEGY_PRESETS) do
    ids[#ids + 1] = id
  end
  table.sort(ids)
  return ids
end

function Shell:GetWeights()
  if not self._customWeights then
    self._customWeights = copyWeights(STRATEGY_PRESETS[self._activePreset] or STRATEGY_PRESETS.balanced)
  end
  return self._customWeights
end

local function strategyLabel(shell)
  local base = STRATEGY_PRESETS[shell._activePreset] or STRATEGY_PRESETS.balanced
  local label = PRESET_LABELS[shell._activePreset] or PRESET_LABELS.balanced
  local name = strlower(L(label[1], label[2]))
  local weights = shell:GetWeights()
  for key, value in pairs(base) do
    if weights[key] ~= value then return format(L("SUM_ROUTE_CUSTOM", "custom (from %s)"), name) end
  end
  return name
end

function Shell:SetStrategyPreset(presetId)
  local key = strlower(strtrim(presetId or ""))
  if not STRATEGY_PRESETS[key] then
    return false
  end
  self._activePreset = key
  self._customWeights = copyWeights(STRATEGY_PRESETS[key])
  if type(ForeverLevelAIDB) == "table" then
    ForeverLevelAIDB.strategyPreset = key
    ForeverLevelAIDB.strategyWeights = copyWeights(self._customWeights)
    ForeverLevelAIDB.coachUndo = nil
  end
  if ns.Engine and ns.Engine.Solver and ns.Engine.Solver.SetWeights then
    pcall(ns.Engine.Solver.SetWeights, ns.Engine.Solver, self._customWeights, key)
  end
  markRouteDirty()
  return true
end

function Shell:SetCustomWeight(weightKey, value)
  local num = tonumber(value)
  -- the same rule as the restore: a finite number >= 0
  if not num or num ~= num or num == math.huge or num < 0 then return false end
  local w = self:GetWeights()
  if w[weightKey] == nil then return false end
  w[weightKey] = num
  if type(ForeverLevelAIDB) == "table" then
    ForeverLevelAIDB.strategyWeights = copyWeights(w)
    ForeverLevelAIDB.coachUndo = nil
  end
  if ns.Engine and ns.Engine.Solver and ns.Engine.Solver.SetWeights then
    pcall(ns.Engine.Solver.SetWeights, ns.Engine.Solver, w, "custom")
  end
  markRouteDirty()
  return true
end

local function saveUndo(self, before, keys)
  if type(ForeverLevelAIDB) ~= "table" or not (ns.Sync and ns.Sync.PlayerKey) then return end
  ForeverLevelAIDB.coachUndo = {
    player = ns.Sync.PlayerKey(), preset = self._activePreset, keys = keys,
    before = before, after = copyWeights(self:GetWeights()),
  }
end

function Shell:CanUndoCoach(suggestion)
  local undo = type(ForeverLevelAIDB) == "table" and ForeverLevelAIDB.coachUndo
  if inCombat() or type(undo) ~= "table" or not undo.player or undo.player ~= ns.Sync.PlayerKey()
    or not STRATEGY_PRESETS[undo.preset] or self._activePreset ~= undo.preset
    or type(undo.before) ~= "table" or type(undo.after) ~= "table" or type(undo.keys) ~= "table"
    or (suggestion and not undo.keys[appliedKey(suggestion)]) then return false end
  local current = self:GetWeights()
  for _, key in ipairs(WEIGHT_ORDER) do
    local v = undo.before[key]
    if type(v) ~= "number" or v ~= v or v < 0 or v > weightMax(key) or current[key] ~= undo.after[key] then
      return false
    end
  end
  return true
end

-- Refresh the open reader only when its advice changes. A regular plan
-- refresh must leave its scroll position and selection alone.
local function refreshCoach(self)
  if self._activeSection == "coach" and self:IsShown() then
    self:RenderSection("coach", self._activeParams, true)
  else
    self:RefreshRoute()
  end
end

function Shell:UndoCoach(suggestion)
  if not self:CanUndoCoach(suggestion) then return false end
  local undo = ForeverLevelAIDB.coachUndo
  -- Keep the receipt. Undo must survive another /reload with the same inbox.
  self:SetStrategyPreset(undo.preset)
  for _, key in ipairs(WEIGHT_ORDER) do
    if self:GetWeights()[key] ~= undo.before[key] then self:SetCustomWeight(key, undo.before[key]) end
  end
  local receipts = appliedStore(self)
  for key in pairs(undo.keys) do
    if receipts[key] == true then receipts[key] = "undone" end
  end
  self._companionNotice = L("COACH_UNDONE", "Previous route weights restored.")
  refreshCoach(self)
  printMsg(self._companionNotice)
  return true
end

function Shell:WeightLabel(key)
  local spec = WEIGHT_LABELS[key]
  return spec and L(spec[1], spec[2]) or key
end

-- Adds a coach suggestion's proposedWeightDelta to the weights through SetCustomWeight (so each change is validated, saved
-- and marks the route dirty). Only known weight keys with a finite number delta count; the result is kept inside the
-- slider's range. Returns the number of weights changed (0 for no delta or a suggestion already applied).
function Shell:ApplyCoachSuggestion(suggestion)
  suggestion = suggestion or self:GetCoachSuggestion()
  if not suggestion or coachReceipt(self, suggestion) then return 0 end
  local changes = self:CoachChanges(suggestion)
  local before = copyWeights(self:GetWeights())
  local changed = 0
  for _, change in ipairs(changes) do
    if change.before ~= change.after and self:SetCustomWeight(change.key, change.after) then
      changed = changed + 1
    end
  end
  if changed > 0 then
    pruneApplied(self)
    local key = appliedKey(suggestion)
    appliedStore(self)[key] = true
    saveUndo(self, before, { [key] = true })
    refreshMinimap()
    refreshCoach(self)
  end
  return changed
end

-- ---- The strategy of the companion inbox -------------------------------------------------------------------------------
-- The inbox (ForeverLevelAI_SyncData, schemaVersion 1 or 2) names the strategy the user picked in the companion: a preset, or
-- "custom" with absolute weights (v2). It is applied once per send: only for the character it was written for, and only when
-- its syncedAt is greater than the last one applied (ForeverLevelAIDB.companionAppliedSyncedAt, saved BEFORE the apply so a
-- failure half way cannot make the next login apply it again).

local SUPPORTED_INBOX_VERSIONS = { [1] = true, [2] = true }

-- A finite number inside the addon's limits for that weight (0 up to weightMax), or nil for anything else.
local function clampWeight(key, value)
  if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then return nil end
  return math.max(0, math.min(weightMax(key), value))
end

-- The weights of a "custom" inbox through SetCustomWeight (validated, saved, route marked dirty). Returns how many were set.
local function applyAbsoluteWeights(self, weights)
  if type(weights) ~= "table" then return 0 end
  local set = 0
  for _, key in ipairs(WEIGHT_ORDER) do
    local value = clampWeight(key, weights[key])
    if value ~= nil and self:SetCustomWeight(key, value) then set = set + 1 end
  end
  return set
end

-- A reload can import a strategy sent explicitly in the strategy editor.
-- Coach cards are proposals, even if a legacy inbox includes applyOnReload.
local function applyInboxPreset(self, inbox)
  local syncedAt = inbox.syncedAt
  if type(syncedAt) ~= "number" or syncedAt <= 0 then return "nothing" end
  local last = type(ForeverLevelAIDB) == "table" and ForeverLevelAIDB.companionAppliedSyncedAt or self._companionAppliedFallback
  if type(last) == "number" and syncedAt <= last then return "nothing" end
  pruneApplied(self)

  -- saved before anything changes
  if type(ForeverLevelAIDB) == "table" then
    ForeverLevelAIDB.companionAppliedSyncedAt = syncedAt
  else
    self._companionAppliedFallback = syncedAt
  end

  local label
  local applyOk, applyErr = pcall(function()
    local presetId = type(inbox.strategyPreset) == "string" and strlower(strtrim(inbox.strategyPreset)) or ""
    if presetId == "custom" then
      if applyAbsoluteWeights(self, inbox.strategyWeights) > 0 then
        label = L("COMPANION_STRATEGY_CUSTOM", "custom")
      end
    elseif self:SetStrategyPreset(presetId) then
      local names = PRESET_LABELS[presetId]
      label = names and L(names[1], names[2]) or presetId
    end
  end)
  if not applyOk then
    if type(ns.ReportError) == "function" then ns.ReportError("CompanionStrategy", applyErr) end
    return "nothing"
  end
  if not label then return "nothing" end

  local text = format(L("COMPANION_STRATEGY_APPLIED", "Companion strategy applied: %s"), label)
  self._companionNotice = text
  printMsg(text)
  -- an open window shows the new strategy (and the line) now
  if self:IsShown() and self._activeSection then
    self:RenderSection(self._activeSection, self._activeParams, true)
  end
  return "applied"
end

-- Applies the strategy of the companion inbox when it is new. Returns a status: "applied", "combat" (it waits for the end of
-- combat), "version" (an unsupported schemaVersion, ignored), "nothing" (no inbox, another character, or already applied).
-- noLoad: do not ask the client to load the LoadOnDemand inbox addon (the caller just did).
function Shell:ApplyCompanionStrategy(noLoad)
  if ns.V5 and not ns.V5.Enabled("companion") then return false end
  if inCombat() then
    self._companionPending = true
    return "combat"
  end
  self._companionPending = false
  if not self._initialized then self:Init() end

  if not noLoad and not self._inboxTried and type(ns.LoadSyncInbox) == "function"
    and not (type(ns.IsSyncInboxLoaded) == "function" and ns.IsSyncInboxLoaded()) then
    self._inboxTried = true
    pcall(ns.LoadSyncInbox)
  end
  if not (ns.Sync and type(ns.Sync.ReadCompanionInbox) == "function") then return "nothing" end
  local ok, inbox, present = pcall(ns.Sync.ReadCompanionInbox, ns.Sync)
  refreshMinimap()
  if not ok or type(inbox) ~= "table" or not present then return "nothing" end

  if not SUPPORTED_INBOX_VERSIONS[inbox.version] then
    if not self._versionWarned then
      self._versionWarned = true
      local shown = type(inbox.version) == "number" and format("%g", inbox.version) or "?"
      printMsg(format(L("COMPANION_INBOX_VERSION_IGNORED",
        "The companion inbox has an unsupported version (%s) and was ignored. Update the addon or the companion."), shown))
    end
    return "version"
  end

  if ns.Sync.PlayerInbox and not ns.Sync.PlayerInbox() then return "nothing" end
  if not inbox.characterKey or inbox.characterKey ~= ns.Sync.PlayerKey() then return "nothing" end
  -- The strategy stamp is intentionally unchanged when only advice is sent.
  local status = applyInboxPreset(self, inbox)
  if type(ForeverLevelAIDB) == "table" then
    local newest = desktopKey(inbox.recommendations[#inbox.recommendations])
    if newest and ForeverLevelAIDB.coachLatest ~= newest then
      ForeverLevelAIDB.coachLatest = newest
      printMsg(L("COACH_RECEIVED", "New companion advice. Review it in /flai or /flai coach."))
    end
  end
  return status
end

-- Hides the current coach suggestion from the card for this session (the Coach section still lists it).
function Shell:DismissCoachSuggestion()
  local suggestion = self:GetCoachSuggestion()
  if not suggestion then return false end
  self._dismissed[suggestion.key] = true
  refreshMinimap()
  self:RefreshRoute()
  return true
end

-- Skips the first step of the displayed route for this session. Returns false when there is none.
function Shell:SkipStep()
  local route = {}
  if ns.Engine and ns.Engine.Solver and ns.Engine.Solver.GetCurrentRoute then
    local ok, res = pcall(ns.Engine.Solver.GetCurrentRoute, ns.Engine.Solver)
    if ok and type(res) == "table" then route = res end
  end
  for i, step in ipairs(route) do
    -- a quest on the not-available list is already hidden (until the replan): it is not the step to skip
    if type(step) == "table" and not isBlockedStep(step) then
      local key = stepKey(step, i)
      if not self._skipped[key] then
        self._skipped[key] = true
        if ns.Guide then ns.Guide:Record("skip", step.id) end
        -- Route re-pushes the last plan through VisibleSteps (HUD, pins and this window) without replanning; without
        -- it (or when it fails) only this window is redrawn
        -- a Repush that returns false pushed nothing (no plan yet): that counts as a failure too
        local route = ns.Route
        local pushed = false
        if type(route) == "table" and type(route.Repush) == "function" then
          local ok, res = pcall(route.Repush, route)
          pushed = ok and res ~= false
        end
        if not pushed then self:RefreshRoute() end
        return true, key
      end
    end
  end
  return false
end

-- "Exclude quest": the quest of the first displayed step is saved on the character's not-available list (the server does
-- not really offer it), the route is re-pushed without it at once, and a replan is asked so the next plan leaves it out
-- and fills the gap. Returns true and the quest id; false when there is no step or it has no quest id (a synthetic
-- episode), or the list is full.
function Shell:BlockStep()
  local route = {}
  if ns.Engine and ns.Engine.Solver and ns.Engine.Solver.GetCurrentRoute then
    local ok, res = pcall(ns.Engine.Solver.GetCurrentRoute, ns.Engine.Solver)
    if ok and type(res) == "table" then route = res end
  end
  local visible = self:VisibleSteps(route)
  local step = visible[1]
  local block = ns.RouteBlock
  if type(step) ~= "table" or type(step.id) ~= "number" or type(block) ~= "table" or type(block.BlockStep) ~= "function" then
    return false
  end
  -- the logic is shared with the HUD card (RouteBlock.BlockStep, Init.lua): list, re-push, replan and the chat message
  local blocked, id = block.BlockStep(step)
  if blocked then return true, id end
  return false
end

function Shell:GetRouteTab()
  return self._routeTab
end

function Shell:SetRouteTab(tabId)
  for _, tab in ipairs(ROUTE_TABS) do
    if tab.id == tabId then
      self._routeTab = tabId
      self:RefreshRoute()
      return true
    end
  end
  return false
end

------------------------------------------------------------------------------------------------------------------
-- Window layout (the mockup's rail, sub-column and content). Built once in Init; RenderSection only updates it.
------------------------------------------------------------------------------------------------------------------

local function skinColor(key)
  local Skin = ns.UI.Skin
  if key == "accent" then Skin.GetAccent() end
  return Skin.Colors[key] or Skin.Colors.text
end

local function setTex(tex, key, alpha)
  local c = skinColor(key)
  tex:SetColorTexture(c[1], c[2], c[3], alpha or c[4] or 1)
end

local function setTextColor(fs, key)
  local c = skinColor(key)
  fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
end

-- Fills a frame with a flat colour token (alpha optional).
local function fillTexture(frame, key, alpha)
  local t = frame:CreateTexture(nil, "BACKGROUND")
  t:SetAllPoints(frame)
  setTex(t, key, alpha)
  return t
end

-- A 1 px line along the right edge of a frame.
local function rightEdge(frame, key)
  local t = frame:CreateTexture(nil, "BORDER")
  t:SetWidth(1)
  t:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
  t:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
  setTex(t, key)
  return t
end

-- A flat box (background and 1 px border from the Skin tokens) on a frame made with BackdropTemplate.
local function paintBox(frame, bgKey, borderKey)
  if not frame.SetBackdrop then return end
  if not frame._flaiShellBackdrop then
    frame:SetBackdrop({ bgFile = WHITE8, edgeFile = WHITE8, edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 } })
    frame._flaiShellBackdrop = true
  end
  local bg, border = skinColor(bgKey), skinColor(borderKey)
  frame:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 1)
  frame:SetBackdropBorderColor(border[1], border[2], border[3], border[4] or 1)
end

local function newCard(parent)
  local card = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  ns.UI.Skin.Panel(card, "card")
  return card
end

-- A Skin text; with a width it is one line that is cut at the width.
local function newText(parent, size, weight, colorKey, justify, width)
  local fs = ns.UI.Skin.Text(parent, size, weight, colorKey)
  if justify then fs:SetJustifyH(justify) end
  if width then
    fs:SetWidth(width)
    fs:SetWordWrap(false)
  end
  return fs
end

local function setShown(region, shown)
  if shown then region:Show() else region:Hide() end
end

local function shortcutHint(button, title, action)
  local tip = _G.GameTooltip
  if not (tip and tip.SetOwner and tip.SetText and tip.Show) then return end
  tip:SetOwner(button, "ANCHOR_LEFT")
  tip:SetText(title)
  if action and tip.AddLine then tip:AddLine(action, 1, 1, 1, true) end
  tip:Show()
end

local function hideShortcutHint(button)
  local tip = _G.GameTooltip
  if tip and tip.IsOwned and tip:IsOwned(button) then tip:Hide() end
end

function Shell:_buildRail(frame)
  local Icons = ns.UI.Icons
  local rail = CreateFrame("Frame", nil, frame)
  rail:SetSize(RAIL_W, WINDOW_H)
  rail:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  fillTexture(rail, "sunken")
  rightEdge(rail, "border")

  self.railButtons = {}
  for idx, sec in ipairs(SECTIONS) do
    local btn = CreateFrame("Button", "FLAI_Rail_" .. sec.id, rail)
    btn:SetSize(RAIL_W, RAIL_BTN_H)
    btn:SetPoint("TOPLEFT", rail, "TOPLEFT", 0, -(15 + (idx - 1) * RAIL_BTN_H))
    btn.bg = btn:CreateTexture(nil, "BACKGROUND")
    btn.bg:SetAllPoints(btn)
    setTex(btn.bg, "button", 0)
    btn.bar = btn:CreateTexture(nil, "ARTWORK")
    btn.bar:SetSize(2, RAIL_BTN_H - 16)
    btn.bar:SetPoint("LEFT", btn, "LEFT", 0, 0)
    setTex(btn.bar, "accent")
    btn.bar:Hide()
    btn.icon = btn:CreateTexture(nil, "ARTWORK")
    btn.icon:SetSize(26, 26)
    btn.icon:SetPoint("TOP", btn, "TOP", 0, -7)
    btn.iconText = newText(btn, 14, "bold", "label", "CENTER")
    btn.iconText:SetPoint("TOP", btn, "TOP", 0, -12)
    btn.label = newText(btn, 11, "semibold", "label", "CENTER", RAIL_W - 4)
    btn.label:SetPoint("BOTTOM", btn, "BOTTOM", 0, 8)
    btn.label:SetText(L(sec.railKey, sec.railLabel))
    if Icons and Icons.ApplySection then
      Icons.ApplySection(btn.icon, btn.iconText, sec.id)
    else
      btn.icon:Hide()
    end
    btn._active = false
    btn._hover = false
    btn:SetScript("OnEnter", function()
      btn._hover = true
      self:_paintRailButton(btn)
      local title = L(sec.labelKey, sec.defaultLabel)
      if title ~= btn.label:GetText() then shortcutHint(btn, title) end
    end)
    btn:SetScript("OnLeave", function()
      btn._hover = false
      self:_paintRailButton(btn)
      hideShortcutHint(btn)
    end)
    btn:SetScript("OnHide", hideShortcutHint)
    btn:SetScript("OnClick", function()
      hideShortcutHint(btn)
      self:SelectSection(sec.id)
    end)
    self.railButtons[sec.id] = btn
  end
  return rail
end

-- Active: button background, the accent bar and the accent colour; the others: the label colour.
function Shell:_paintRailButton(btn)
  local key = btn._active and "accent" or btn._hover and "value" or "label"
  if btn._active then
    setTex(btn.bg, "button", 1)
    setTex(btn.bar, "accent")
    btn.bar:Show()
  else
    setTex(btn.bg, "button", btn._hover and 0.5 or 0)
    btn.bar:Hide()
  end
  setTextColor(btn.label, key)
  setTextColor(btn.iconText, key)
  -- The client's atlas icons are already coloured. Tinting them again
  -- makes their darker details disappear on the rail.
  local brightness = (btn._active or btn._hover) and 1 or 0.9
  btn.icon:SetVertexColor(brightness, brightness, brightness, 1)
end

function Shell:_paintRail()
  for id, btn in pairs(self.railButtons) do
    btn._active = (id == self._activeSection)
    self:_paintRailButton(btn)
  end
end

local function addonVersion()
  local getMeta = (type(C_AddOns) == "table" and C_AddOns.GetAddOnMetadata) or _G.GetAddOnMetadata
  if type(getMeta) == "function" then
    local ok, v = pcall(getMeta, ADDON_NAME or "ForeverLevelAI", "Version")
    v = ok and safeString(v) or nil
    if v then return v end
  end
  return "0.1.0"
end

-- The title text: "ward" in the accent colour.
local function titleWithAccent()
  local title = L("APP_TITLE", "Forgeward")
  local _, _, _, hex = ns.UI.Skin.GetAccent()
  if type(hex) ~= "string" then return title end
  local replaced, count = string.gsub(title, "ward$", "|cff" .. string.sub(hex, 2) .. "ward|r")
  return count > 0 and replaced or title
end

-- Look up a book on interaction only. A gathering skill or an unscanned
-- profession goes to My professions instead of an empty recipe page.
local function sidebarBook(row)
  local scan = row.line and ns.Trades.RecordedBooks()[row.line]
  return scan and scan.spells and #scan.spells > 0
end

local function buildProgress(shell, sub)
  local Skin, width = ns.UI.Skin, SUB_W - 32
  local view = CreateFrame("Frame", nil, sub)
  view:SetSize(width, 396)
  view:SetPoint("TOPLEFT", sub, "TOPLEFT", 16, -144)
  view.xp = CreateFrame("Frame", nil, view)
  view.xp:SetSize(width, 64)
  view.xp:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
  local label = Skin.Label(view.xp, L("SIDE_XP", "Experience"))
  label:SetPoint("TOPLEFT", view.xp, "TOPLEFT", 0, 0)
  view.percent = newText(view.xp, 12, "bold", "value", "RIGHT", 52)
  view.percent:SetPoint("TOPRIGHT", view.xp, "TOPRIGHT", 0, 1)
  view.bar = Skin.Bar(view.xp, width, 6, "accent")
  view.bar:SetPoint("TOPLEFT", view.xp, "TOPLEFT", 0, -23)
  view.remaining = newText(view.xp, 11, "regular", "text", "LEFT", width)
  view.remaining:SetPoint("TOPLEFT", view.xp, "TOPLEFT", 0, -38)

  view.skills = CreateFrame("Frame", nil, view)
  view.skills:SetSize(width, 312)
  local heading = Skin.Label(view.skills, L("SIDE_PROFESSIONS", "Professions"))
  heading:SetPoint("TOPLEFT", view.skills, "TOPLEFT", 0, 0)
  view.rows = {}
  for i = 1, 6 do
    local row = CreateFrame("Button", nil, view.skills)
    row:SetSize(width, 34)
    row:SetPoint("TOPLEFT", view.skills, "TOPLEFT", 0, -25 - (i - 1) * 47)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 1)
    if row.icon.SetTexCoord then row.icon:SetTexCoord(.07, .93, .07, .93) end
    row.name = newText(row, 11, "semibold", "text", "LEFT", width - 76)
    row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 20, -1)
    row.rank = newText(row, 11, "regular", "label", "RIGHT", 56)
    row.rank:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -1)
    row.bar = Skin.Bar(row, width, 4, "positive")
    row.bar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -21)
    row:SetScript("OnEnter", function(button)
      setTextColor(button.name, "accent")
      local action = sidebarBook(button) and L("VIEW_BOOK_LINK", "View recipes") or L("VIEW_MINE", "My professions")
      shortcutHint(button, button.name:GetText() .. " · " .. button.rank:GetText(), action)
    end)
    local function leave(button)
      setTextColor(button.name, "text")
      hideShortcutHint(button)
    end
    row:SetScript("OnLeave", leave)
    row:SetScript("OnHide", leave)
    row:SetScript("OnClick", function(button)
      hideShortcutHint(button)
      if not button:IsVisible() then return end
      local params = sidebarBook(button) and {cardKind = "book", cardId = button.line} or {cardKind = "view:mine"}
      shell:SelectSection("professions", params)
    end)
    view.rows[i] = row
  end
  view:Hide()
  return view
end

function Shell:_updateProgress(target)
  local view, sanitize = self.progress, ns.Sanitize
  if not view then return end
  local snap = sanitize and sanitize.SafeTable(ns.Route and ns.Route.lastSnapshot)
  if target == "route" or not snap then view:Hide(); return end
  local xp, cap, level = publicNumber(snap.xp), publicNumber(snap.xpMax), publicNumber(snap.level)
  local hasXP = xp and xp >= 0 and cap and cap > 0 and xp <= cap and level and level > 0
  setShown(view.xp, hasXP)
  if hasXP then
    view.percent:SetText(format("%d%%", math.floor(100 * xp / cap)))
    view.bar:SetValue(xp / cap)
    local remaining = math.floor(cap - xp)
    local digits = tostring(remaining)
    local formatted = type(BreakUpLargeNumbers) == "function" and BreakUpLargeNumbers(remaining) or digits
    -- Some Forever locales return the input unchanged.
    if remaining >= 10000 and tostring(formatted) == digits then
      formatted = digits:reverse():gsub("(%d%d%d)", "%1 "):reverse():gsub("^ ", "")
    end
    view.remaining:SetText(format(L("SIDE_REMAINING", "%s XP to level %d"), formatted, level + 1))
  end
  local count = 0
  for _, entry in ipairs(sanitize.SafeTable(snap.professions) or {}) do
    local skill = sanitize.SafeTable(entry)
    local name = skill and safeString(skill.name)
    local rank, max = skill and publicNumber(skill.rank), skill and publicNumber(skill.maxRank)
    if name and rank and rank >= 0 and max and max > 0 then
      count = count + 1
      local row = view.rows[count]
      row.line = publicNumber(skill.skillLineId)
      row.icon:SetTexture(ns.UI.Icons.Profession(row.line))
      row.name:SetText(name)
      row.rank:SetText(format("%d/%d", rank, max))
      row.bar:SetValue(rank / max)
      row:Show()
      if count == #view.rows then break end
    end
  end
  for i = count + 1, #view.rows do view.rows[i]:Hide() end
  view.skills:ClearAllPoints()
  view.skills:SetPoint("TOPLEFT", view, "TOPLEFT", 0, hasXP and -84 or 0)
  setShown(view.skills, count > 0)
  setShown(view, hasXP or count > 0)
end

function Shell:_buildSub(frame)
  local Skin = ns.UI.Skin
  local Icons = ns.UI.Icons
  local sub = CreateFrame("Frame", nil, frame)
  sub:SetSize(SUB_W, WINDOW_H)
  sub:SetPoint("TOPLEFT", frame, "TOPLEFT", RAIL_W, 0)
  rightEdge(sub, "border")

  self.subTitle = newText(sub, 15, "bold", "value")
  self.subTitle:SetPoint("TOPLEFT", sub, "TOPLEFT", 16, -18)
  self.subTitle:SetText(titleWithAccent())
  self.subVersion = newText(sub, 11, "regular", "label")
  self.subVersion:SetPoint("TOPLEFT", sub, "TOPLEFT", 16, -40)
  self.subVersion:SetText(format("v%s %s WoW Forever 1.60.1", addonVersion(), MIDDOT))

  self.searchLabel = Skin.Label(sub, L("SIDE_SEARCH", "Search"))
  self.searchLabel:SetPoint("TOPLEFT", sub, "TOPLEFT", 16, -72)
  local box = Skin.Input(sub, SUB_W - 32, 30, L("OMNIBOX_SHORT", "Search... (Ctrl+K)"))
  box:SetPoint("TOPLEFT", sub, "TOPLEFT", 16, -88)
  _G.FLAI_ShellOmnibox = box
  self.omniboxEdit = box
  -- Skin.Input already clears focus on Escape/Enter; the omnibox also closes/searches.
  box:SetScript("OnEscapePressed", function() self:CloseOmnibox() end)
  box:SetScript("OnEnterPressed", function(b)
    local results = self:QueryOmnibox(b:GetText())
    b:ClearFocus()
    if #results == 1 then
      self:SelectOmniboxResult(1)
    else
      self:SelectSection("search")
    end
  end)
  box:HookScript("OnEditFocusLost", function() self._omniboxOpen = false end)

  -- the sub-sections of Route
  local list = CreateFrame("Frame", nil, sub)
  list:SetSize(SUB_W, 160)
  list:SetPoint("TOPLEFT", sub, "TOPLEFT", 0, -140)
  self.subList = list
  self.subListLabel = Skin.Label(list, L("SUB_ROUTE", "Route"))
  self.subListLabel:SetPoint("TOPLEFT", list, "TOPLEFT", 16, 0)
  self.subItems = {}
  for i, tab in ipairs(ROUTE_TABS) do
    local item = CreateFrame("Button", nil, list)
    item:SetSize(SUB_W - 24, 28)
    item:SetPoint("TOPLEFT", list, "TOPLEFT", 12, -(22 + (i - 1) * 30))
    item.bg = item:CreateTexture(nil, "BACKGROUND")
    item.bg:SetAllPoints(item)
    setTex(item.bg, "button", 0)
    item.bar = item:CreateTexture(nil, "ARTWORK")
    item.bar:SetSize(2, 16)
    item.bar:SetPoint("LEFT", item, "LEFT", 0, 0)
    setTex(item.bar, "accent")
    item.label = newText(item, 12, "semibold", "text")
    item.label:SetPoint("LEFT", item, "LEFT", 12, 0)
    item.label:SetText(L(tab.key, tab.fallback))
    item._tab = tab.id
    item._active = false
    item:SetScript("OnEnter", function() item._hover = true; self:_paintSubItem(item) end)
    item:SetScript("OnLeave", function() item._hover = false; self:_paintSubItem(item) end)
    item:SetScript("OnClick", function() self:SetRouteTab(tab.id) end)
    self.subItems[tab.id] = item
  end
  list:Hide()
  self.progress = buildProgress(self, sub)

  -- the sync state and Reload at the bottom
  self.syncDot = sub:CreateTexture(nil, "ARTWORK")
  self.syncDot:SetSize(8, 8)
  self.syncDot:SetPoint("BOTTOMLEFT", sub, "BOTTOMLEFT", 16, 80)
  if Icons and Icons.Path then self.syncDot:SetTexture(Icons.Path("Dot")) end
  self.syncText = newText(sub, 11, "semibold", "text", "LEFT")
  self.syncText:SetPoint("LEFT", self.syncDot, "RIGHT", 6, 0)
  self.syncText:SetWidth(SUB_W - 32 - 8 - 6)
  self.syncText:SetWordWrap(true) -- the longer unloaded message has no timestamp below it
  self.syncLast = newText(sub, 11, "regular", "label", "LEFT", SUB_W - 32)
  self.syncLast:SetPoint("BOTTOMLEFT", sub, "BOTTOMLEFT", 16, 58)

  -- Reload button: a rewritten ForeverLevelAI_Sync/Data.lua is only read after a UI reload
  self.reloadBtn = Skin.Button(sub, "FLAI_ShellReloadBtn", SUB_W - 32, 30, L("RELOAD_UI", "Reload"))
  self.reloadBtn:SetPoint("BOTTOMLEFT", sub, "BOTTOMLEFT", 16, 16)
  self.reloadBtn.icon = self.reloadBtn:CreateTexture(nil, "OVERLAY")
  self.reloadBtn.icon:SetSize(14, 14)
  self.reloadBtn.icon:SetPoint("LEFT", self.reloadBtn, "LEFT", 14, 0)
  self.reloadBtn.iconText = newText(self.reloadBtn, 10, "bold", "value")
  self.reloadBtn.iconText:SetPoint("LEFT", self.reloadBtn, "LEFT", 14, 0)
  if Icons and Icons.Apply then Icons.Apply(self.reloadBtn.icon, self.reloadBtn.iconText, "reload") end
  self.reloadBtn:SetScript("OnClick", function()
    self:ReloadUI()
  end)
  return sub
end

function Shell:_paintSubItem(item)
  if item._active then
    setTex(item.bg, "button", 1)
    setTex(item.bar, "accent")
    item.bar:Show()
    setTextColor(item.label, "value")
  else
    setTex(item.bg, "button", item._hover and 0.65 or 0)
    item.bar:Hide()
    setTextColor(item.label, item._hover and "value" or "text")
  end
end

function Shell:_updateSub(target)
  if self.subTitle then self.subTitle:SetText(titleWithAccent()) end
  self:_updateProgress(target)
  if self.subList then
    if target == "route" then
      self.subList:Show()
      for id, item in pairs(self.subItems) do
        item._active = (id == self._routeTab)
        self:_paintSubItem(item)
      end
    else
      self.subList:Hide()
    end
  end
  if self.syncText then
    local status = self:GetSyncStatus()
    local statusText = L("SYNC_STATUS_NONE", "Not synced")
    local saved = status.minutes and status.minutes >= 1440
    if saved then
      statusText = L("SYNC_STATUS_SAVED", "Saved inbox")
    elseif status.synced then
      statusText = L("SYNC_STATUS_OK", "Companion synced")
    elseif status.notLoaded then
      statusText = L("SYNC_STATUS_UNLOADED", "Inbox not loaded · /flai sync")
    end
    self.syncText:SetText(statusText)
    local c = skinColor(saved and "label" or status.synced and "successFg" or "muted")
    self.syncDot:SetVertexColor(c[1], c[2], c[3], c[4] or 1)
    if status.minutes then
      local label = status.newerAdvice and L("SYNC_LAST_ADVICE", "Advice · %s")
        or L("SYNC_LAST_INBOX", "Last inbox: %s")
      self.syncLast:SetText(format(label, ns.UI.Skin.RelativeTime(status.minutes)))
      self.syncLast:Show()
    else
      self.syncLast:Hide()
    end
  end
end

-- Header of the content: the draggable strip with the section title, "<name> . level N . <zone>", Back / Forward and Close.
function Shell:_buildHeader(frame, content)
  local Skin = ns.UI.Skin
  -- The drag strip is a mouse-enabled sibling of the buttons. Keep their
  -- rectangles disjoint: being able to see the X does not mean it wins a click.
  local closeRight, closeGap, navGap = 14, 8, 6
  local backW, fwdW = 56, 64
  self.closeBtn = Skin.Close(frame)
  self.closeBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -closeRight, -16)
  local fwdRight = closeRight + self.closeBtn:GetWidth() + closeGap
  local settingsW = 102
  local dragW = CONTENT_W - (fwdRight + fwdW + navGap + backW + navGap + settingsW + 8)
  local header = CreateFrame("Frame", nil, frame)
  header:SetSize(dragW, HEADER_H)
  header:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 0)
  header:EnableMouse(true)
  header:RegisterForDrag("LeftButton")
  header:SetScript("OnDragStart", function()
    if frame.StartMoving then frame:StartMoving() end
  end)
  header:SetScript("OnDragStop", function()
    if frame.StopMovingOrSizing then frame:StopMovingOrSizing() end
  end)
  self.header = header

  self.contentTitle = newText(header, 18, "bold", "value", "LEFT", dragW - CONTENT_PAD_X)
  self.contentTitle:SetPoint("TOPLEFT", header, "TOPLEFT", CONTENT_PAD_X, -CONTENT_PAD_TOP)
  self.contentTitle:SetText(L("APP_TITLE", "Forgeward"))
  self.contentSubtitle = newText(header, 11, "regular", "label", "LEFT", dragW - CONTENT_PAD_X)
  self.contentSubtitle:SetPoint("TOPLEFT", header, "TOPLEFT", CONTENT_PAD_X, -(CONTENT_PAD_TOP + 26))

  self.fwdBtn = Skin.Button(frame, "FLAI_ShellFwdBtn", fwdW, 24, L("NAV_FORWARD", "Forward"))
  self.fwdBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -fwdRight, -16)
  self.fwdBtn:SetScript("OnClick", function()
    if ns.UI.Nav then
      local nxt = ns.UI.Nav:Forward()
      if nxt then
        self:RenderSection(nxt.section, nxt, true)
      end
    end
  end)
  self.backBtn = Skin.Button(frame, "FLAI_ShellBackBtn", backW, 24, L("NAV_BACK", "Back"))
  self.backBtn:SetPoint("RIGHT", self.fwdBtn, "LEFT", -navGap, 0)
  self.settingsBtn = Skin.Button(frame, "FLAI_ShellSettingsBtn", settingsW, 24, L("PRICE_SETTINGS", "Settings"))
  self.settingsBtn:SetPoint("RIGHT", self.backBtn, "LEFT", -navGap, 0)
  self.settingsBtn:SetScript("OnClick", function() ns.UI.OpenPrices() end)
  self.backBtn:SetScript("OnClick", function()
    if ns.UI.Nav then
      local prev = ns.UI.Nav:Back()
      if prev then
        self:RenderSection(prev.section, prev, true)
      end
    end
  end)
  -- Keep the skin's click handler (it hides the whole shell) and hover
  -- effects. Give the controls priority over the frame's other children.
  local level = math.max(header:GetFrameLevel(), content:GetFrameLevel()) + 1
  for _, btn in ipairs({ self.settingsBtn, self.backBtn, self.fwdBtn, self.closeBtn }) do
    btn:SetFrameLevel(math.max(level, btn:GetFrameLevel()))
    btn:EnableMouse(true)
    btn:RegisterForClicks("LeftButtonUp")
  end
end

-- The shared information pages and the clipboard controls of Coach.
function Shell:_buildGeneric(content)
  local Skin = ns.UI.Skin
  local card = newCard(content)
  card:SetPoint("TOPLEFT", content, "TOPLEFT", CONTENT_PAD_X, -HEADER_H)
  card:SetSize(INNER_W, WINDOW_H - HEADER_H - CONTENT_PAD_BOTTOM)
  self.genericCard = card
  self.contentBody = Skin.Text(card, 12, "regular", "text")
  self.contentBody:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -16)
  self.contentBody:SetWidth(INNER_W - 32)
  self.contentBody:SetWordWrap(true)
  self.contentBody:SetJustifyV("TOP")
  self.contentBody:SetText("")
  self.contentBody:SetHeight(42)
  if ns.UI.Details then ns.UI.Details.Build(self, card, INNER_W) end

  local box = Skin.Input(content, INNER_W, 30, L("CLIPBOARD_HINT", "Choose Import to paste FLAI1 text, or Export to copy your snapshot."))
  box:SetPoint("BOTTOMLEFT", content, "BOTTOMLEFT", CONTENT_PAD_X, CONTENT_PAD_BOTTOM)
  _G.FLAI_ShellClipboardBox = box
  box:Hide()
  self.clipboardEdit = box
  box:SetScript("OnEnterPressed", function()
    if self._clipboardMode == "import" then self:SubmitImport()
    else box:ClearFocus() end
  end)

  -- Export / Import buttons above the clipboard box (shown with it, in the Coach section)
  self.exportBtn = Skin.Button(content, "FLAI_ShellExportBtn", 200, 28, L("CLIPBOARD_EXPORT", "Export Snapshot (FLAI1)"))
  self.exportBtn:SetPoint("BOTTOMLEFT", content, "BOTTOMLEFT", CONTENT_PAD_X, CONTENT_PAD_BOTTOM + 38)
  self.exportBtn:SetScript("OnClick", function() self:ExportClipboard() end)
  self.exportBtn:Hide()
  self.importBtn = Skin.Button(content, "FLAI_ShellImportBtn", 200, 28, L("CLIPBOARD_IMPORT", "Import Payload (FLAI1)"))
  self.importBtn:SetPoint("LEFT", self.exportBtn, "RIGHT", 8, 0)
  self.importBtn:SetScript("OnClick", function()
    if self._clipboardMode ~= "import" then
      self:OpenImport()
    else
      self:SubmitImport()
    end
  end)
  self.importBtn:Hide()
end

local function cardTitle(card, text)
  local fs = newText(card, 13, "bold", "value")
  fs:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -14)
  fs:SetText(text)
  return fs
end

-- Capture the quest ID at click time. The list underneath may change on the next plan.
-- These are local preferences only. The popup never selects or abandons a journal entry.
function Shell:QuestOptions(owner, step)
  local id = step and safeInteger(step.id, 1)
  local block, Skin = ns.RouteBlock, ns.UI.Skin
  if not id or not block or not owner or (InCombatLockdown and InCombatLockdown()) then return end
  hideShortcutHint(owner)
  local f = self.questOptions
  if not f then
    f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    self.questOptions = f
    -- The shell is a top-level DIALOG. A sibling at the same strata can
    -- appear behind the rail even when the owner button is visible.
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetToplevel(true)
    local backing = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    backing:SetPoint("TOPLEFT", f, "TOPLEFT", 3, -3)
    backing:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -3, 3)
    setTex(backing, "bg", 1)
    Skin.Panel(f, "window")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetSize(396, 134)
    f.title = newText(f, 14, "semibold", "value", "LEFT", 368)
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -10)
    f.title:SetWordWrap(false)
    f.note = newText(f, 12, "regular", "text", "LEFT", 368)
    f.note:SetWordWrap(true)
    f.note:SetHeight(52)
    f.note:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -31)
    f.wait = Skin.Button(f, L("QUEST_WAIT", "Not offered"), 128, 30, "accent")
    f.wait:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 14)
    f.exclude = Skin.Button(f, "", 128, 30, "secondary")
    f.cancel = Skin.Button(f, L("QUEST_CANCEL_MENU", "Cancel"), 96, 30, "secondary")
    f.cancel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 14)
    f.cancel:SetScript("OnClick", function() f:Hide() end)
    f:SetScript("OnHide", function() f.owner, f.questId = nil, nil end)
    f:RegisterEvent("PLAYER_REGEN_DISABLED")
    f:SetScript("OnEvent", function() f:Hide() end)
    f:Hide()
  end
  if f:IsShown() and f.owner == owner and f.questId == id then f:Hide() return end
  if not owner._routeMenuHooked then
    owner._routeMenuHooked = true
    owner:HookScript("OnHide", function(b) if f.owner == b then f:Hide() end end)
  end
  local excluded = (block.Get() or {})[id]
  local wait = not excluded and block.CanWait(id)
  local title = stepTitle(step)
  local quest = { id = id, title = title }
  f.owner, f.questId = owner, id
  local tag = "#" .. id
  f.title:SetText(title == tostring(id) and tag or title:find(tag, 1, true) and title or title .. "  ·  " .. tag)
  f.note:SetText(wait and L("QUEST_WAIT_TIP", "Pause until an NPC offers it or you accept it. You can also restore it under Route > Avoid.")
    or L("QUEST_ROUTE_NOTE", "Only affects this character’s route. Your quest log stays intact."))
  setShown(f.wait, wait)
  f.wait:SetScript("OnClick", function() f:Hide() block.BlockStep(quest, true) end)
  f.exclude:ClearAllPoints()
  f.exclude:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", wait and 150 or 14, 14)
  f.exclude:SetText(excluded and L("QUEST_RESTORE", "Restore") or L("STEP_BLOCK", "Exclude quest"))
  f.exclude:SetScript("OnClick", function()
    f:Hide()
    if excluded then
      if block.Remove(id) > 0 then ns.Route:MarkDirty() self:RefreshRoute() end
    elseif not (block.Get() or {})[id] then block.BlockStep(quest) end
  end)
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -4)
  f:Show()
end

function Shell:_buildStepsCard(group)
  local Skin = ns.UI.Skin
  local card = newCard(group)
  self.stepsCard = card
  card.title = cardTitle(card, L("STEPS_TITLE", "Next steps"))
  card.cols = newText(card, 11, "regular", "label", "RIGHT")
  card.cols:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, -16)
  card.cols:SetText(L("WHY_UTILITY", "Utility/min") .. " " .. MIDDOT .. " " .. L("STEPS_TIME", "time"))
  card.divider = Skin.Divider(card)
  card.divider:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -40)
  card.divider:SetPoint("TOPRIGHT", card, "TOPRIGHT", -1, -40)
  card.empty = newText(card, 12, "regular", "muted")
  card.empty:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -56)
  card.empty:SetText(L("STEPS_EMPTY", "No route yet."))

  local guide = CreateFrame("Frame", nil, card)
  card.guide = guide
  guide:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -41)
  guide:SetSize(418, STEP_ROW_H)
  guide.bg = guide:CreateTexture(nil, "BACKGROUND")
  guide.bg:SetAllPoints(guide)
  setTex(guide.bg, "successFg", 0.10)
  guide.mark = newText(guide, 14, "bold", "successFg", "CENTER", 20)
  guide.mark:SetPoint("LEFT", guide, "LEFT", 10, 0)
  guide.mark:SetText("!")
  guide.name = newText(guide, 13, "semibold", "value", "LEFT", 366)
  guide.name:SetPoint("TOPLEFT", guide, "TOPLEFT", 40, -7)
  guide.name:SetWordWrap(false)
  guide.place = newText(guide, 11, "regular", "text", "LEFT", 366)
  guide.place:SetPoint("TOPLEFT", guide, "TOPLEFT", 40, -25)
  guide.place:SetWordWrap(false)
  -- one line cuts a long travel note: hovering shows it whole. Motion only, so clicks and drags still go through.
  if guide.EnableMouseMotion then guide:EnableMouseMotion(true) end
  guide:SetScript("OnEnter", function(row)
    if row.travelNote then shortcutHint(row, guide.name:GetText(), row.travelNote) end
  end)
  guide:SetScript("OnLeave", hideShortcutHint)
  guide:SetScript("OnHide", hideShortcutHint)
  guide.resume = Skin.Button(card, L("NAV_RETURN", "Resume route"), 150, 30, "accent")
  guide.resume:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 14, 14)
  guide.resume:SetScript("OnClick", function()
    if ns.UI.Arrow then ns.UI.Arrow:EndGuide() end
    self:RefreshRoute()
  end)
  guide.note = newText(card, 11, "regular", "text", "LEFT", 222)
  guide.note:SetText(L("NAV_HOLD", "Your quest plan is saved."))
  guide.note:SetPoint("LEFT", guide.resume, "RIGHT", 12, 0)
  guide:Hide()
  guide.resume:Hide()
  guide.note:Hide()

  self.stepRows = {}
  for i = 1, MAX_STEP_ROWS do
    local row = CreateFrame("Frame", nil, card)
    row:SetHeight(STEP_ROW_H)
    row.hit = CreateFrame("Button", nil, row)
    row.hit:SetPoint("TOPLEFT",row,"TOPLEFT",40,0)
    row.hit:SetPoint("BOTTOMRIGHT",row,"BOTTOMRIGHT",0,0)
    row.hit:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.hit:SetScript("OnClick", function(b) self:QuestOptions(b, row.step) end)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints(row)
    setTex(row.bg, "accent", 0)
    row.index = newText(row, 12, "bold", "label", "CENTER", 20)
    row.index:SetPoint("TOPLEFT", row, "TOPLEFT", 10, -8)
    row.title = newText(row, 13, "semibold", "value", "LEFT", 230)
    row.title:SetPoint("TOPLEFT", row, "TOPLEFT", 40, -8)
    row.title:SetJustifyV("TOP")
    if row.title.SetMaxLines then row.title:SetMaxLines(2) end
    -- the sub line (kind, zone, level) is on its own line under the title, so it runs to the right inset of the row
    -- (no fixed width: the two anchors give it) and the level at its end is not cut
    row.sub = newText(row, 11, "regular", "label", "LEFT")
    row.sub:SetWordWrap(false)
    row.util = newText(row, 13, "semibold", "value", "RIGHT", 56)
    row.util:SetPoint("TOPRIGHT", row, "TOPRIGHT", -84, -8)
    row.time = newText(row, 12, "regular", "label", "RIGHT", 62)
    row.time:SetPoint("TOPRIGHT", row, "TOPRIGHT", -14, -9)
    row.options = Skin.Button(row, "···", 28, 18, "secondary")
    row.options:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 6, 3)
    row.options:SetScript("OnClick", function(b) self:QuestOptions(b, row.step) end)
    row.options:HookScript("OnEnter", function(b)
      shortcutHint(b, L("QUEST_ROUTE_OPTIONS", "Route options"), L("QUEST_ROUTE_NOTE", "Only affects this character’s route. Your quest log stays intact."))
    end)
    row.options:HookScript("OnLeave", hideShortcutHint)
    row.line = Skin.Divider(row)
    row.line:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    row.line:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
    row:Hide()
    self.stepRows[i] = row
  end

  card.recalc = Skin.Button(card, L("BTN_RECALC", "Recalculate route"), 150, 30, "accent")
  card.recalc:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 14, 14)
  card.recalc:SetScript("OnClick", function() markRouteDirty() end)
  card.skip = Skin.Button(card, L("BTN_SKIP", "Skip step"), 102, 30, "secondary")
  card.skip:SetPoint("LEFT", card.recalc, "RIGHT", 8, 0)
  card.skip:SetScript("OnClick", function() self:SkipStep() end)
  card.skip:HookScript("OnEnter", function(btn)
    shortcutHint(btn, btn:GetText(), L("STEP_SKIP_HINT", "Skip this step for this session. The quest stays available for future routes."))
  end)
  card.skip:HookScript("OnLeave", hideShortcutHint)
  card.block = Skin.Button(card, L("STEP_BLOCK", "Exclude quest"), 124, 30, "secondary")
  card.block:SetPoint("LEFT", card.skip, "RIGHT", 8, 0)
  card.block:SetScript("OnClick", function() self:BlockStep() end)
  card.block:HookScript("OnEnter", function(btn)
    if btn.questId then
      shortcutHint(btn, btn:GetText(), format(L("HUD_SKIP_TIP",
        "Leaves this quest out of your route for this character. Undo: /flai route unblock %d"), btn.questId))
    end
  end)
  card.block:HookScript("OnLeave", hideShortcutHint)
end

function Shell:_buildWeightsCard(group)
  local Skin = ns.UI.Skin
  local card = newCard(group)
  self.weightsCard = card
  card.title = cardTitle(card, L("WEIGHTS_TITLE", "Strategy weights"))
  self.weightRows = {}
  local weights = self:GetWeights()
  for i, key in ipairs(WEIGHT_ORDER) do
    local spec = WEIGHT_LABELS[key]
    local row = {}
    row.label = newText(card, 12, "regular", "text", "LEFT", WEIGHT_LABEL_W)
    row.label:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -(48 + (i - 1) * 34))
    row.label:SetText(L(spec[1], spec[2]))
    row.value = newText(card, 12, "semibold", "value", "RIGHT", 36)
    row.slider = Skin.Slider(card, 0, weightMax(key), WEIGHT_STEP, weights[key] or 0, function(v)
      if self._syncing then return end
      local rounded = math.floor(v * 100 + 0.5) / 100
      if self:SetCustomWeight(key, rounded) then
        row.value:SetText(format("%.2f", rounded))
      end
    end)
    row.slider:SetPoint("LEFT", row.label, "RIGHT", 4, 0)
    row.value:SetPoint("LEFT", row.slider, "RIGHT", 8, 0)
    row.value:SetText(format("%.2f", weights[key] or 0))
    self.weightRows[key] = row
  end
end

local MAX_TAGS = 5

function Shell:_buildCoachCard(group)
  local Skin = ns.UI.Skin
  local card = newCard(group)
  self.coachCard = card
  card.title = cardTitle(card, L("COACH_TITLE", "Coach suggestion"))
  card.text = newText(card, 12, "regular", "text")
  card.text:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -42)
  card.text:SetWordWrap(true)
  card.text:SetJustifyV("TOP")
  card.none = newText(card, 12, "regular", "muted")
  card.none:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -42)
  card.none:SetText(L("COACH_NONE", "No suggestions"))
  card.tags = {}
  for i = 1, MAX_TAGS do
    local tag = CreateFrame("Frame", nil, card, "BackdropTemplate")
    tag:SetHeight(20)
    tag.text = newText(tag, 11, "semibold", "text")
    tag.text:SetPoint("CENTER", tag, "CENTER", 0, 0)
    tag:Hide()
    card.tags[i] = tag
  end
  card.apply = Skin.Button(card, L("COACH_APPLY", "Apply to route"), 130, 28, "accent")
  card.apply:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 14, 14)
  card.apply:SetScript("OnClick", function() self:ApplyCoachSuggestion() end)
  card.read = Skin.Button(card, L("DETAIL_READ_ADVICE", "Read advice"), 130, 28, "secondary")
  card.read:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 14, 14)
  card.read:SetScript("OnClick", function(btn)
    -- Dismissed previews stay in the inbox. Resolve the visible card again
    -- instead of assuming it is the first recommendation.
    local cards = coachCards(self, getSyncData())
    for i, card in ipairs(cards) do
      if suggestionKey(card) == btn.key then
        self:SelectSection("coach", { cardKind = "recommendation", cardId = i })
        return
      end
    end
    self:SelectSection("coach")
  end)
  card.discard = Skin.Button(card, L("COACH_DISCARD", "Discard"), 90, 28, "secondary")
  card.discard:SetPoint("LEFT", card.apply, "RIGHT", 8, 0)
  card.discard:SetScript("OnClick", function() self:DismissCoachSuggestion() end)
end

function Shell:_buildRoute(content)
  local Skin = ns.UI.Skin
  local group = CreateFrame("Frame", nil, content)
  group:SetPoint("TOPLEFT", content, "TOPLEFT", CONTENT_PAD_X, -HEADER_H)
  group:SetSize(INNER_W, WINDOW_H - HEADER_H - CONTENT_PAD_BOTTOM)
  self.routeGroup = group
  group:Hide()

  self.presetPills = {}
  for _, id in ipairs(PRESET_ORDER) do
    local spec = PRESET_LABELS[id]
    local pill = Skin.Pill(group, L(spec[1], spec[2]), id == self._activePreset)
    pill:SetScript("OnClick", function()
      if self:SetStrategyPreset(id) then self:RefreshRoute() end
    end)
    self.presetPills[id] = pill
  end

  self:_buildStepsCard(group)
  self:_buildWeightsCard(group)
  self:_buildCoachCard(group)
end

local WEIGHTS_CARD_H = 48 + #WEIGHT_ORDER * 34 + 8

-- Places the pills (they wrap) and the cards of the active sub-section of Route.
function Shell:_layoutRoute()
  local group = self.routeGroup
  local tab = self._routeTab

  local x, row = 0, 0
  for _, id in ipairs(PRESET_ORDER) do
    local pill = self.presetPills[id]
    local w = pill:GetWidth() or 80
    if x > 0 and x + w > INNER_W then
      x, row = 0, row + 1
    end
    pill:ClearAllPoints()
    pill:SetPoint("TOPLEFT", group, "TOPLEFT", x, -(row * PILL_ROW_H))
    pill:Show()
    x = x + w + 8
  end
  local top = (row + 1) * PILL_ROW_H + 6
  local avail = group:GetHeight() - top

  local function place(card, px, py, w, h)
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", group, "TOPLEFT", px, -py)
    card:SetSize(w, h)
    card:Show()
  end
  local weightsW
  if tab == "weights" then
    self.stepsCard:Hide()
    weightsW = 354
    place(self.weightsCard, 0, top, weightsW, WEIGHTS_CARD_H)
    place(self.coachCard, weightsW + 12, top, INNER_W - weightsW - 12, WEIGHTS_CARD_H)
  else
    weightsW = 288
    place(self.stepsCard, 0, top, 420, avail)
    place(self.weightsCard, 432, top, weightsW, WEIGHTS_CARD_H)
    place(self.coachCard, 432, top + WEIGHTS_CARD_H + 12, INNER_W - 432, avail - WEIGHTS_CARD_H - 12)
  end
  -- the sliders take the width the card leaves
  local sliderW = weightsW - 14 - WEIGHT_LABEL_W - 4 - 8 - 36 - 14
  for _, key in ipairs(WEIGHT_ORDER) do
    self.weightRows[key].slider:SetWidth(sliderW)
  end
end

function Shell:_fillCoach(sug)
  local c = self.coachCard
  local created = sug and safeInteger(sug.createdAt, 1)
  local now = created and (GetServerTime and GetServerTime() or time and time())
  c.title:SetText(now and created <= now and format(L("SYNC_LAST_ADVICE", "Advice · %s"),
    ns.UI.Skin.RelativeTime((now - created) / 60)) or L("COACH_TITLE", "Coach suggestion"))
  for _, tag in ipairs(c.tags) do tag:Hide() end
  if not sug then
    c.none:Show()
    c.text:Hide()
    c.apply:Hide()
    c.read:Hide()
    c.discard:Hide()
    return
  end
  c.none:Hide()
  local text = type(sug.renderedText) == "string" and sug.renderedText or ""
  c.text:SetText(ns.UI.Details and ns.UI.Details.CoachPreview(text) or text)
  c.text:Show()

  local entries = {}
  for i, v in ipairs(sug.verified or {}) do
    if i > MAX_TAGS - 1 then break end
    entries[#entries + 1] = { kind = "verified", text = tostring(v.label or v.kind or "?") }
  end
  if (tonumber(sug.strippedCount) or 0) > 0 then
    entries[#entries + 1] = {
      kind = "unverified",
      text = L("COACH_TAG_UNVERIFIED", "Unverified ID") .. " " .. ARROW_RIGHT .. " " .. L("COACH_TAG_PLAIN", "plain text"),
    }
  end
  -- tags wrap onto a second row (the card is narrow); what does not fit in two rows is left out
  local x, row, maxW = 0, 0, c:GetWidth() - 28
  local used, rowsUsed = 0, 0
  for _, entry in ipairs(entries) do
    local tag = c.tags[used + 1]
    tag.text:SetText(entry.text)
    local w = math.min(maxW, (tag.text.GetStringWidth and tag.text:GetStringWidth() or 60) + 16)
    if x > 0 and x + w > maxW then
      x, row = 0, row + 1
    end
    if row < 2 then
      used = used + 1
      tag._kind = entry.kind
      if entry.kind == "verified" then
        paintBox(tag, "successBg", "successFg")
        setTextColor(tag.text, "successFg")
      else
        -- the client has no dashed border: the unverified tag is the quiet one (muted text, strong border)
        paintBox(tag, "sunken", "borderCheck")
        setTextColor(tag.text, "muted")
      end
      tag:SetWidth(w)
      tag:ClearAllPoints()
      tag:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 14 + x, 56 + row * 24)
      tag:Show()
      x = x + w + 6
      rowsUsed = math.max(rowsUsed, row + 1)
    end
  end
  -- the text ends above the top tag row (a tag is 20 high, rows 24 apart) and shows only the lines that fit
  local textBottom = rowsUsed > 0 and (56 + (rowsUsed - 1) * 24 + 20 + 4) or 50
  c.text:ClearAllPoints()
  c.text:SetPoint("TOPLEFT", c, "TOPLEFT", 14, -42)
  c.text:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -14, textBottom)
  local setMaxLines = c.text["SetMaxLines"] -- a retail method the test client may lack
  if setMaxLines then
    setMaxLines(c.text, math.max(1, math.floor((c:GetHeight() - 42 - textBottom) / 15)))
  end

  local changes = self:CoachChanges(sug)
  local label, canApply = self:CoachAction(sug, changes)
  c.read.key = suggestionKey(sug)
  setShown(c.read, #changes == 0)
  c.apply:SetText(label)
  c.apply:SetEnabled(canApply)
  setShown(c.apply, #changes > 0)
  c.discard:Show()
end

-- Fills the Route layout from the view model: pills, step rows, slider positions and the coach card.
function Shell:_fillRoute(vm)
  self:_layoutRoute()
  for id, pill in pairs(self.presetPills) do
    pill:SetActive(id == self._activePreset)
  end

  -- Reserve every row and the footer first. Long titles can then use a
  -- second line without pushing the last step under the action buttons.
  local steps = vm.steps or {}
  local journal = vm.journal or journalReader()
  local wp = ns.UI.Arrow and ns.UI.Arrow.DisplayedGuide and ns.UI.Arrow:DisplayedGuide()
  local trip = wp and wp.journey and ns.Journey.active
  local card = self.stepsCard
  local guide = card.guide
  guide.travelNote = trip and trip.note
  setShown(guide, wp ~= nil)
  setShown(guide.resume, wp ~= nil and not (trip and trip.source~="guide"))
  -- a route journey is still the plan's own step: its controls stay
  local ownStep = wp == nil or (trip and trip.source == "route") and true or false
  for _, btn in ipairs({ card.recalc, card.skip, card.block }) do setShown(btn, ownStep) end
  -- the note sits where those buttons do: with them in place it moves to the guide row
  setShown(guide.note, wp ~= nil and not ownStep)
  card.title:SetText(wp and L("NAV_ACTIVE", "Priority destination") or L("STEPS_TITLE", "Next steps"))
  if wp then
    local pt = wp.point
    local zone = ns.Names and ns.Names.MapName(pt.mapId) or ("#" .. pt.mapId)
    guide.name:SetText(wp.label)
    guide.place:SetText(trip and (ownStep and trip.note or wp.kindText.." · "..trip.goal.name)
      or format("%s  ·  %s  ~ %.1f, %.1f", wp.kindText, zone, pt.x, pt.y))
    guide.note:SetText(trip and trip.note or L("NAV_HOLD", "Your quest plan is saved."))
  end
  local top, limit = 41 + (wp and STEP_ROW_H or 0), MAX_STEP_ROWS - (wp and 1 or 0)
  local spare = self.stepsCard:GetHeight() - top - 56 - math.min(#steps, limit) * STEP_ROW_H
  for i = 1, MAX_STEP_ROWS do
    local row, step = self.stepRows[i], i <= limit and steps[i]
    row.step = step or nil
    local hasOptions = step and type(step.id) == "number"
    setShown(row.options, hasOptions)
    setShown(row.hit, hasOptions)
    if step then
      row.index:SetText(tostring(i))
      row.title:SetText(stepTitle(step))
      row.title:SetWordWrap(spare >= 16)
      row.title:SetHeight(0)
      local extra = spare >= 16 and row.title:GetStringHeight() > 17 and 16 or 0
      row.title:SetHeight(17 + extra)
      row:SetHeight(STEP_ROW_H + extra)
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", self.stepsCard, "TOPLEFT", 1, -top)
      row:SetPoint("TOPRIGHT", self.stepsCard, "TOPRIGHT", -1, -top)
      row.sub:ClearAllPoints()
      row.sub:SetPoint("TOPLEFT", row, "TOPLEFT", 40, -26 - extra)
      row.sub:SetPoint("TOPRIGHT", row, "TOPRIGHT", -14, -26 - extra)
      top, spare = top + STEP_ROW_H + extra, spare - extra
      row.sub:SetText(stepSubText(step, journal))
      row.util:SetText(stepUtilityText(step))
      row.time:SetText(stepTimeText(step))
      if i == 1 and not wp then
        setTex(row.bg, "accent", 0.10)
        setTextColor(row.index, "accent")
      else
        setTex(row.bg, "accent", 0)
        setTextColor(row.index, "label")
      end
      row:Show()
    else
      row:Hide()
    end
  end
  setShown(self.stepsCard.empty, #steps == 0 and not wp)
  if #steps > 0 then self.stepsCard.skip:Enable() else self.stepsCard.skip:Disable() end
  self.stepsCard.block.questId = steps[1] and safeInteger(steps[1].id, 1) or nil
  self.stepsCard.block:SetEnabled(self.stepsCard.block.questId ~= nil)

  -- the sliders follow the weights; writing them back would be an echo (and a replan), so the handler is muted
  local weights = vm.weights or self:GetWeights()
  self._syncing = true
  for _, key in ipairs(WEIGHT_ORDER) do
    local row = self.weightRows[key]
    local v = tonumber(weights[key]) or 0
    row.slider:SetValue(v)
    row.value:SetText(format("%.2f", v))
  end
  self._syncing = false

  self:_fillCoach(vm.coach)
end

function Shell:_buildChrome(frame)
  self.rail = self:_buildRail(frame)
  self.sub = self:_buildSub(frame)
  self.content = CreateFrame("Frame", nil, frame)
  self.content:SetSize(CONTENT_W, WINDOW_H)
  self.content:SetPoint("TOPLEFT", frame, "TOPLEFT", RAIL_W + SUB_W, 0)
  self:_buildHeader(frame, self.content)
  self:_buildGeneric(self.content)
  self:_buildRoute(self.content)
end

-- Updates the window around a rendered view model: header, rail, sub-column and the Route layout or the text card.
function Shell:_updateChrome(target, vm)
  -- a window whose Init failed half way has no widgets to update (the slash commands still run)
  if not (self.contentTitle and self.routeGroup and self.genericCard) then return end
  self.contentTitle:SetText(vm.title)
  self.contentSubtitle:SetText(characterSubtitle())
  local nav = ns.UI.Nav
  self.backBtn:SetEnabled(nav and nav:CanGoBack() or false)
  self.fwdBtn:SetEnabled(nav and nav:CanGoForward() or false)
  self:_paintRail()
  self:_updateSub(target)
  if target == "route" and (self._routeTab == "steps" or self._routeTab == "weights") then
    self.genericCard:Hide()
    self.routeGroup:Show()
    self:_fillRoute(vm)
  else
    self.routeGroup:Hide()
    local text = vm.notice and (vm.summary .. "\n" .. vm.notice) or vm.summary
    if not vm.rows and vm.stepLines and #vm.stepLines > 0 then
      text = text .. "\n" .. table.concat(vm.stepLines, "\n")
    end
    self.contentBody:SetText(text)
    -- the Coach section keeps room for the clipboard box and its two buttons under the card
    local full = WINDOW_H - HEADER_H - CONTENT_PAD_BOTTOM
    self.genericCard:SetHeight(target == "coach" and (full - 80) or full)
    self.genericCard:Show()
    if ns.UI.Details then ns.UI.Details.Update(self, vm) end
  end
  if ns.UI.Gear then ns.UI.Gear.Update(self, vm) end
  setShown(self.clipboardEdit, target == "coach")
  setShown(self.exportBtn, target == "coach")
  setShown(self.importBtn, target == "coach")
end

-- Clamping cannot keep both the X and Reload reachable when the window is
-- larger than UIParent. Measure in UI units so the game's scale counts once.
local function fitWindow(frame)
  if ns.V5 and ns.V5.Fit and ns.V5.Fit(frame) then return end
  local w, h = UIParent:GetWidth(), UIParent:GetHeight()
  local margin = 8
  if w <= 2 * margin or h <= 2 * margin then return end
  local scale = math.min(1, (w - 2 * margin) / WINDOW_W, (h - 2 * margin) / WINDOW_H)
  if math.abs(frame:GetScale() - scale) > 0.0001 then frame:SetScale(scale) end
end

function Shell:Init()
  if self._initialized then return self.frame end
  self._initialized = true

  if type(ForeverLevelAIDB) == "table" and STRATEGY_PRESETS[ForeverLevelAIDB.strategyPreset] then
    self._activePreset = ForeverLevelAIDB.strategyPreset
  end
  -- the weights saved with the sliders (ForeverLevelAIDB.strategyWeights) win over the preset's, key by key; the Solver
  -- gets the result too, so the first plan already uses them
  local presetWeights = STRATEGY_PRESETS[self._activePreset] or STRATEGY_PRESETS.balanced
  local saved = type(ForeverLevelAIDB) == "table" and ForeverLevelAIDB.strategyWeights or nil
  local custom
  self._customWeights, custom = restoreWeights(presetWeights, saved)
  if ns.Engine and ns.Engine.Solver and ns.Engine.Solver.SetWeights then
    pcall(ns.Engine.Solver.SetWeights, ns.Engine.Solver, self._customWeights, custom and "custom" or self._activePreset)
  end

  -- A name the client had not loaded arrived (Core/Names.lua): redraw what shows names. Debounced by Names.
  if ns.Names and ns.Names.OnUpdate then
    ns.Names.OnUpdate(function() self:RefreshNames() end)
  end

  local Skin = ns.UI.Skin
  local frame = CreateFrame("Frame", "FLAI_ShellFrame", UIParent, "BackdropTemplate")
  -- Keep the window and its buttons above unit frames and action bars, even
  -- when a HUD gives those frames a high level. Leave the HUD itself alone.
  frame:SetFrameStrata("DIALOG")
  frame:SetToplevel(true)
  frame:SetSize(WINDOW_W, WINDOW_H)
  fitWindow(frame)
  -- Daylight can draw a translucent window. Back only the interior so a
  -- health bar behind the sync text stays invisible and the border survives.
  local backing = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
  backing:SetPoint("TOPLEFT", frame, "TOPLEFT", 3, -3)
  backing:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -3, 3)
  setTex(backing, "bg", 1)
  self.windowBacking = backing
  Skin.Panel(frame, "window")
  frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:SetClampedToScreen(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function(f)
    if f.StartMoving then f:StartMoving() end
  end)
  frame:SetScript("OnDragStop", function(f)
    if f.StopMovingOrSizing then f:StopMovingOrSizing() end
  end)
  -- Keyboard: the window consumes only Ctrl+K. Escape closes it through UISpecialFrames and every
  -- other key is propagated to the game. Keyboard capture is only enabled while the window is
  -- shown AND out of combat, because SetPropagateKeyboardInput is forbidden in combat lockdown.
  frame:SetScript("OnKeyDown", function(f, key)
    if inCombat() then return end
    local consumed = self:HandleKeyDown(key)
    if f.SetPropagateKeyboardInput then
      f:SetPropagateKeyboardInput(not consumed)
    end
  end)
  frame:SetScript("OnShow", function() self:_syncKeyboard() end)
  frame:SetScript("OnHide", function() self:_syncKeyboard() end)
  frame:RegisterEvent("PLAYER_REGEN_DISABLED")
  frame:RegisterEvent("PLAYER_REGEN_ENABLED")
  frame:RegisterEvent("DISPLAY_SIZE_CHANGED")
  frame:RegisterEvent("UI_SCALE_CHANGED")
  frame:SetScript("OnEvent", function(f, event)
    if event == "DISPLAY_SIZE_CHANGED" or event == "UI_SCALE_CHANGED" then
      fitWindow(f)
      return
    end
    self:_syncKeyboard()
    if event == "PLAYER_REGEN_ENABLED" and self._reloadOffer then
      self._reloadOffer = false
      printMsg(L("RELOAD_AFTER_COMBAT", "Combat ended. Press Reload or type /flai reload to reload the UI."))
    end
    -- an inbox that waited for the end of combat (one-shot: the flag is cleared before the call)
    if event == "PLAYER_REGEN_ENABLED" and self._companionPending then
      self._companionPending = false
      local ok, err = pcall(self.ApplyCompanionStrategy, self)
      if not ok and type(ns.ReportError) == "function" then ns.ReportError("CompanionStrategy", err) end
    end
  end)
  if type(UISpecialFrames) == "table" and not tContains(UISpecialFrames, "FLAI_ShellFrame") then
    tinsert(UISpecialFrames, "FLAI_ShellFrame")
  end
  frame:Hide()

  self:_buildChrome(frame)

  -- Wire Nav listeners
  if ns.UI.Nav then
    ns.UI.Nav:SetOnOpenItemCard(function(itemId)
      self:Show()
      self:RenderSection("gear", { cardKind = "item", cardId = itemId }, true)
    end)
    ns.UI.Nav:SetOnShiftLinkCapture(function(link)
      if self:IsShown() and self.omniboxEdit then
        local name = strmatch(link, "%[(.-)%]") or link
        self.omniboxEdit:SetText(name)
        self:QueryOmnibox(name)
      end
    end)
  end

  -- Taint-free SetItemRef hook for verified {{waypoint:map:x:y|Label}} custom links
  if not self._itemRefHooked and hooksecurefunc and _G.SetItemRef then
    self._itemRefHooked = true
    hooksecurefunc("SetItemRef", function(link, text)
      if issecretvalue and issecretvalue(link) then return end
      if type(link) ~= "string" then return end
      local mapStr, xStr, yStr = strmatch(link, "^flai:waypoint:(%d+):([%d%.]+):([%d%.]+)$")
      if mapStr and xStr and yStr and ns.UI.Arrow then
        local label = (type(text) == "string" and not (issecretvalue and issecretvalue(text)))
          and (strmatch(text, "%[(.-)%]") or "Waypoint")
          or "Waypoint"
        ns.UI.Arrow:SetWaypoint(tonumber(mapStr), tonumber(xStr), tonumber(yStr), label)
      end
    end)
  end

  self.frame = frame
  if ns.V5 then ns.V5.Build(self) end
  return frame
end

-- Keyboard focus must never outlive the window: a focused EditBox swallows every key.
function Shell:_releaseFocus()
  if ns.V5 then ns.V5.Release() end
  if self.omniboxEdit then self.omniboxEdit:ClearFocus() end
  if self.clipboardEdit then self.clipboardEdit:ClearFocus() end
end

-- Keyboard capture follows visibility and combat state (see the OnKeyDown comment in Init).
function Shell:_syncKeyboard()
  local frame = self.frame
  if not frame or not frame.EnableKeyboard then return end
  if not frame:IsShown() then
    self:_releaseFocus()
  end
  if frame:IsShown() and not inCombat() then
    frame:EnableKeyboard(true)
    -- Out of combat here, so this call is allowed; the handler flips it per key.
    if frame.SetPropagateKeyboardInput then
      frame:SetPropagateKeyboardInput(true)
    end
  else
    frame:EnableKeyboard(false)
  end
end

function Shell:Show()
  if not self._initialized then self:Init() end
  if not self.frame then return false end
  self.frame:Show()
  self:_syncKeyboard()
  -- the first Show out of combat loads the companion inbox once, so the sync status tells the truth (the addon is
  -- LoadOnDemand); combat waits for the next Show
  if not self._inboxTried and not inCombat() and type(ns.LoadSyncInbox) == "function" and (not ns.V5 or ns.V5.Enabled("companion")) then
    self._inboxTried = true
    pcall(ns.LoadSyncInbox)
  end
  -- the strategy of the inbox, once per send (a no-op after the first time; in combat it waits for the end of it)
  local ok, err = pcall(self.ApplyCompanionStrategy, self, true)
  if not ok and type(ns.ReportError) == "function" then ns.ReportError("CompanionStrategy", err) end
  -- The initial page must be reachable with Back after the first click.
  local current = ns.UI.Nav and ns.UI.Nav:Current()
  self:RenderSection(self._activeSection, self._activeParams, current ~= nil)
  return true
end

function Shell:Hide()
  if self.frame then
    self.frame:Hide()
    self:_syncKeyboard()
  end
end

function Shell:OpenCoach()
  if self:Show() then return self:SelectSection("coach") end
end

function Shell:Toggle()
  if not self._initialized then self:Init() end
  if not self.frame then return false end
  if self.frame:IsShown() then
    self:Hide()
  else
    self:Show()
    -- The first bare /flai after a delivery goes to the most recent card.
    -- Opening the window never changes weights or interrupts another command.
    if (not ns.V5 or ns.V5.Enabled("companion")) and self:HasUnreadAdvice() then
      self:SelectSection("coach", { cardKind = "recommendation", cardId = 1 })
    end
  end
  return self.frame:IsShown()
end

-- Reloads the UI so the client re-reads SavedVariables and the companion inbox.
-- ReloadUI/C_UI.Reload need a hardware event: only call this from a click or a typed slash command.
-- Combat behaviour is undocumented, so reload is refused during combat lockdown and offered again
-- (chat message) when combat ends.
-- Returns true when a reload function was called, or false plus a reason ("combat"/"unavailable").
function Shell:ReloadUI()
  if inCombat() then
    self._reloadOffer = true
    printMsg(L("RELOAD_BLOCKED_COMBAT", "Cannot reload the UI during combat. It will be offered again when combat ends."))
    return false, "combat"
  end
  local reload
  if type(C_UI) == "table" and type(C_UI.Reload) == "function" then
    reload = C_UI.Reload
  elseif type(ReloadUI) == "function" then
    reload = ReloadUI
  end
  if not reload then
    return false, "unavailable"
  end
  reload()
  return true
end

function Shell:IsShown()
  return self.frame and self.frame:IsShown() or false
end

function Shell:HandleKeyDown(key)
  if issecretvalue and issecretvalue(key) then return false end
  if type(key) ~= "string" then return false end
  if strupper(key) == "K" and IsControlKeyDown and IsControlKeyDown() then
    self:OpenOmnibox()
    return true
  end
  return false
end

function Shell:OpenOmnibox()
  if not self._initialized then self:Init() end
  if not self.frame then return false end
  self._omniboxOpen = true
  self.frame:Show()
  self:_syncKeyboard()
  if self.omniboxEdit then
    self.omniboxEdit:Show()
    self.omniboxEdit:SetFocus()
  end
  return true
end

function Shell:CloseOmnibox()
  self._omniboxOpen = false
  self._omniboxQuery = nil
  if self.omniboxEdit then
    self.omniboxEdit:SetText("")
    self.omniboxEdit:ClearFocus()
  end
end

-- Re-renders the active section (without a history entry), and re-runs the search while the omnibox is open, so
-- labels that read "Quest #id" pick up the client names that arrived since. A hidden window does nothing: Show()
-- renders it afresh.
-- A plan can finish after the player opened the window. Redraw only the
-- visible section that depends on its steps, inventory or session. Preserve
-- the selection and history, and leave the coach reader and search alone.
local usesPlan = { route = true, dashboard = true, chronicle = true, chains = true,
  gear = true, economy = true, dungeons = true, classes = true, professions = true, collectibles = true }
function Shell:RefreshRoute()
  if not self._initialized or not self:IsShown() then return false end
  if not usesPlan[self._activeSection] then
    self:_updateProgress(self._activeSection)
    return false
  end
  self:RenderSection(self._activeSection, self._activeParams, true)
  return true
end

function Shell:RefreshNames()
  if not self._initialized or not self:IsShown() then return end
  if (self._omniboxOpen or self._activeSection == "search") and self._omniboxQuery and self._omniboxQuery ~= "" then
    self:QueryOmnibox(self._omniboxQuery)
  end
  if self._activeSection then
    self:RenderSection(self._activeSection, self._activeParams, true)
  end
end

function Shell:QueryOmnibox(query)
  if not self._initialized then self:Init() end
  local q = strtrim(tostring(query or ""))
  self._omniboxQuery = q
  local normalize = ns.UI.Skin.SearchKey
  local qL = normalize(q)
  local results = {}

  -- The rail can use a shorter name than the heading, e.g. Inicio / Resumen.
  for _, sec in ipairs(SECTIONS) do
    local label = L(sec.labelKey, sec.defaultLabel)
    local short = L(sec.railKey, sec.railLabel)
    if qL ~= "" and (strfind(normalize(sec.id), qL, 1, true) or strfind(normalize(label), qL, 1, true)
      or strfind(normalize(short), qL, 1, true)) then
      tinsert(results, { kind = "section", id = sec.id, name = label, subtitle = L("OMNI_SECTION", "Section") })
    end
  end

  local guide = ns.Engine and ns.Engine.InstanceGuide
  local function compact(s) return (normalize(s):gsub("’",""):gsub("[' ]","")) end
  local queryKey = compact(q)
  if guide and ns.V5 and ns.V5.live and #queryKey >= 2 then
    for _,d in ipairs(guide.list) do
      if queryKey == normalize(d.key) or queryKey == "#"..d.instance or queryKey == "#"..d.area
        or #queryKey >= 3 and (strfind(compact(d.es),queryKey,1,true) or strfind(compact(d.en),queryKey,1,true)) then
        tinsert(results,{kind="instancePrep",id=d.key,name=guide.Name(d),
          subtitle=guide.lang("Preparar mazmorra","Prepare dungeon").." · "..d.lo.."–"..d.hi})
      end
    end
  elseif guide and #queryKey >= 3 and (strfind("ZULFARRAK",queryKey,1,true) or qL == "#209" or qL == "#1176") then
    tinsert(results, {kind="zulFarrak",id=guide.instance,name="Zul'Farrak",subtitle=ns.L.PRICE_PILOT})
  end
  if ns.UI.RareBook then ns.UI.RareBook.Search(qL, results) end

  -- Match Compendium entities
  local comp = getCompendium()
  if comp and comp.SearchAll and q ~= "" then
    local compResults = comp:SearchAll(q, 20)
    for _, r in ipairs(compResults) do
      if r.kind == "quest" and ns.UI.Details and ns.UI.Details.QuestSkill then
        local skill = ns.UI.Details.QuestSkill(r.id)
        if skill then r.subtitle = skill.title .. " · #" .. r.id end
      end
      tinsert(results, r)
    end
  end

  self._omniboxResults = results
  return results
end

function Shell:SelectOmniboxResult(index)
  local hit = self._omniboxResults[index or 1]
  if not hit then return nil end
  if hit.kind == "section" then
    if hit.id == "dungeons" and ns.V5 and ns.V5.live then
      return self:SelectSection("dungeons", {cardKind="select"})
    end
    return self:SelectSection(hit.id)
  elseif hit.kind == "instancePrep" then
    return self:SelectSection("dungeons", {cardKind="prep",line=hit.id})
  elseif hit.kind == "zulFarrak" then
    return self:SelectSection("dungeons", {cardKind=hit.kind,cardId=hit.id})
  elseif hit.kind == "dungeon" then
    return self:SelectSection("dungeons", { cardKind = "dungeon", cardId = hit.id })
  elseif hit.kind == "item" then
    if ns.UI.Nav then
      ns.UI.Nav:RecordRecentItem(hit.record or { id = hit.id, name = hit.name })
    end
    return self:SelectSection("gear", { cardKind = "item", cardId = hit.id })
  elseif hit.kind == "quest" then
    return self:SelectSection("chains", { cardKind = "quest", cardId = hit.id })
  elseif hit.kind == "recipe" then
    return self:SelectSection("professions", { cardKind = "recipe", cardId = hit.id })
  elseif hit.kind == "rare" or hit.kind == "rareSpawns" or hit.kind == "book" then
    return self:SelectSection("collectibles", { cardKind = hit.kind, cardId = hit.id })
  elseif hit.kind == "crate" then
    return self:SelectSection("economy", { cardKind = "crate", cardId = hit.id })
  end
  return self:SelectSection("dashboard")
end

-- The clipboard box lives in the Coach section. It holds a whole FLAI1: payload (the client's default letter limit would cut
-- it, and a cut payload cannot be decoded), so the limit is lifted each time the box is filled or pasted into.
function Shell:_prepareClipboardBox()
  local box = self.clipboardEdit
  if box and type(box.SetMaxLetters) == "function" then
    pcall(box.SetMaxLetters, box, 0)
  end
  return box
end

-- Builds a FLAI1: payload of a fresh Collect:Snapshot() (never the stored one: the saved variables are written only at logout
-- and reload) and puts it in the clipboard box, selected, ready to copy. When it cannot be built (the snapshot fails, or it
-- is over the size the companion accepts) nothing is put in the box and the reason is printed: a made-up payload would only
-- fail later in the companion. Returns the payload, or nil plus the reason.
function Shell:ExportClipboard()
  if not self._initialized then self:Init() end
  local payload, reason
  if ns.Sync and type(ns.Sync.ExportSnapshot) == "function" then
    local ok, res, err, code, args = pcall(ns.Sync.ExportSnapshot, ns.Sync)
    if ok and type(res) == "string" and res ~= "" then
      payload = res
    elseif ok then
      reason = syncErrorText(err, code, args)
    else
      reason = res
    end
  else
    reason = L("SYNC_ERR_NO_CODEC", "the sync codec is not available")
  end
  self:Show()
  self:SelectSection("coach")
  -- a disabled Companion resolves to its notice: no box on top of it
  if self._activeSection ~= "coach" then return nil, "disabled" end
  local box = self:_prepareClipboardBox()
  if not payload then
    self._clipboardText = ""
    self._clipboardMode = nil
    if box then box:SetText("") end
    printMsg(format(L("CLIPBOARD_EXPORT_FAILED", "Could not build the snapshot export: %s"), tostring(reason or L("UNKNOWN_ERROR", "unknown error"))))
    return nil, reason
  end
  self._clipboardText = payload
  self._clipboardMode = "export"
  if box then
    box:SetText(payload)
    box:Show()
    box:HighlightText()
  end
  return payload
end

-- Opens the clipboard box empty and focused, ready for a pasted FLAI1: payload; the Import button (or /flai import) checks it.
function Shell:OpenImport()
  if not self._initialized then self:Init() end
  self:Show()
  self:SelectSection("coach")
  if self._activeSection ~= "coach" then return false end
  self._clipboardMode = "import"
  self._clipboardText = ""
  local box = self:_prepareClipboardBox()
  if box then
    box:SetText("")
    box:Show()
    box:SetFocus()
  end
  printMsg(L("CLIPBOARD_IMPORT_PROMPT", "Paste a coach reply or snapshot with Ctrl+V, then press Enter."))
  return true
end

-- Snapshots are checked only. A pasted guide is ephemeral and read-only.
-- Only verified local links can be emitted by the same firewall as the inbox.
function Shell:ImportClipboard(payload)
  if not self._initialized then self:Init() end
  local text = tostring(payload or "")
  self._clipboardText = text
  if not (ns.Sync and type(ns.Sync.TryDecodeClipboard) == "function") then
    return { ok = false, error = L("SYNC_ERR_NO_CODEC", "the sync codec is not available") }
  end
  local ok, valid, res, code, args = pcall(ns.Sync.TryDecodeClipboard, ns.Sync, text, true)
  if not ok then
    return { ok = false, error = tostring(valid) }
  end
  if not valid then
    return { ok = false, error = syncErrorText(res, code, args) }
  end
  if res.kind == "flai-advice-v1" then
    local fw = ns.UI.EntityFirewall
    local copy = {
      title = L("CLIPBOARD_ADVICE", "Pasted advice · this session"),
      summaryMarkdown = res.summaryMarkdown,
    }
    local filtered, advice = pcall(fw and fw.FilterRecommendation, fw, copy)
    if not filtered or not advice or not advice.renderedText:find("%S") then
      return { ok = false, error = L("SYNC_ERR_ADVICE", "Invalid advice. Copy the reply again in the companion.") }
    end
    local result = { ok = true, advice = advice, characterKey = res.characterKey }
    for _, token in ipairs(advice.stripped or {}) do
      if token.kind == "item" then result.pending = copy; break end
    end
    return result
  end
  local Sanitize = ns.Sanitize
  local key = Sanitize and Sanitize.CanonicalName and Sanitize.CanonicalName(res.name, res.realm)
    or (tostring(res.name) .. "-" .. tostring(res.realm))
  self._lastImport = { characterKey = key, snapshot = res, importedAt = type(time) == "function" and time() or 0 }
  return { ok = true, snapshot = res, characterKey = key }
end

-- ImportClipboard of `text` (the clipboard box when none is given) and the chat line for the result.
function Shell:SubmitImport(text)
  if not self._initialized then self:Init() end
  if text == nil then
    text = self.clipboardEdit and self.clipboardEdit:GetText() or ""
  end
  local result = self:ImportClipboard(text)
  if result.ok and result.advice then
    self._pastedAdvice = result
    self._clipboardText, self._clipboardMode = "", nil
    if self.clipboardEdit then
      self.clipboardEdit:SetText("")
      self.clipboardEdit:ClearFocus()
    end
    self:SelectSection("coach", { cardKind = "recommendation", cardId = 0 })
  elseif result.ok then
    local snap = result.snapshot
    local done = type(snap.completedQuests) == "table" and #snap.completedQuests or 0
    printMsg(format(L("CLIPBOARD_IMPORT_OK", "Checked snapshot of %s: level %d, %d completed quests. Nothing was changed in the addon."),
      result.characterKey, snap.level, done))
  else
    printMsg(format(L("CLIPBOARD_IMPORT_FAILED", "Import failed: %s"), tostring(result.error)))
  end
  return result
end

function Shell:GetClipboardText()
  return self._clipboardText
end

-- "export" while the box holds an export, "import" while it waits for a paste, nil otherwise.
function Shell:GetClipboardMode()
  return self._clipboardMode
end

function Shell:GetLastImport()
  return self._lastImport
end

-- /flai sync found the inbox addon already loaded: the client does not read its data file again before a UI reload, so a
-- changed file only shows after one. Shows the window (its Reload button is in the top bar) and remembers the offer.
function Shell:OfferReload()
  if not self._initialized then self:Init() end
  self:Show()
  self:SelectSection("coach")
  self._syncReloadOffered = true
  return true
end

function Shell:IsReloadOffered()
  return self._syncReloadOffered == true
end

function Shell:SelectSection(sectionId, params)
  if not self._initialized then self:Init() end
  return self:RenderSection(sectionId, params, false)
end

function Shell:RenderSection(sectionId, params, skipHistory)
  if not self._initialized then self:Init() end
  local target = sectionId or "dashboard"
  local v = ns.V5
  if v and v.live then
    target, params = v.Resolve(target, params)
    if target=="route" and params and params.routeTab then self._routeTab=params.routeTab end
  end
  self._activeSection = target
  self._activeParams = params

  if not skipHistory and ns.UI.Nav then
    ns.UI.Nav:Push({
      section = target,
      cardId = params and params.cardId or nil,
      cardKind = params and params.cardKind or nil,
      stepIndex = params and params.stepIndex or nil,
      routeTab = target=="route" and self._routeTab or nil,
      line = params and params.line,
      destination = params and params.destination,
      scrollOffset = params and params.scrollOffset or 0,
    })
  end

  local comp = getCompendium()
  local vm = {
    section = target,
    title = target,
    summary = "",
  }
  if v and v.live and v.Custom(self, vm, params or {}, comp) then
    self._lastViewModel=vm
    return vm
  end

  if target == "dashboard" then
    local name = UnitName and safeString(UnitName("player")) or "?"
    local lvl = playerLevel()
    local cls = (ns.Collect and ns.Collect.Class and ns.Collect.Class() or "?"):upper()
    local race = UnitRace and safeString(UnitRace("player")) or "?"
    vm.title = L("SEC_DASHBOARD", "Dashboard")
    vm.character = { name = name, level = lvl, class = cls, race = race }
    vm.activePreset = self._activePreset
    vm.recentItems = ns.UI.Nav and ns.UI.Nav:GetRecentItems() or {}
    vm.summary = format(L("SUM_DASHBOARD", "Strategy: %s"), strategyLabel(self))

  elseif target == "route" then
    vm.title = L("SEC_ROUTE", "Route & Strategy")
    vm.preset = self._activePreset
    vm.weights = self:GetWeights()
    vm.presets = PRESET_ORDER
    if ns.Engine and ns.Engine.Solver and ns.Engine.Solver.GetCurrentRoute then
      local ok, route = pcall(ns.Engine.Solver.GetCurrentRoute, ns.Engine.Solver)
      if ok and type(route) == "table" then
        vm.allSteps = route
      end
    end
    -- the steps skipped this session are not listed (the solver still plans them)
    vm.steps = self:VisibleSteps(vm.allSteps or {})
    vm.journal = journalReader()
    vm.stepLines = routeLines(vm.steps, vm.journal)
    vm.coach = self:GetCoachSuggestion()
    vm.summary = format(L("SUM_ROUTE", "Preset: %s | Steps: %d"), strategyLabel(self), #vm.steps)

  elseif target == "search" then
    vm.title = L("DETAIL_SEARCH", "Search results")
    vm.summary = L("DETAIL_SEARCH_HINT", "Type a name or #ID. Press Enter to view results.")

  elseif target == "chains" then
    vm.title = L("SEC_CHAINS", "Chains & Attunements")
    vm.quests = comp and comp:SearchQuests("", { limit = 50 }) or {}
    vm.summary = format(L("SUM_CHAINS", "Tracked quest chains & attunements: %d"), #vm.quests)

  elseif target == "gear" then
    vm.title = L("SEC_GEAR", "Gear & upgrades")
    vm.recentItems = ns.UI.Nav and ns.UI.Nav:GetRecentItems() or {}
    vm.selectedItem = (params and params.cardId and comp) and comp:GetItem(params.cardId) or nil
    vm.hasSpellSim = (ns.Engine and ns.Engine.GearValue and ns.Engine.GearValue.SimulateSpell) ~= nil
    vm.summary = vm.selectedItem
      and format(L("SUM_GEAR_ITEM", "Inspecting: %s"), (ns.Names and (ns.Names.ForRecord("item", vm.selectedItem))) or tostring(vm.selectedItem.name))
      or L("SUM_GEAR", "Equipped gear and recent items")
    if params and params.cardKind == "recent" then
      vm.summary = L("NAV_RECENT", "Recent Items")
      vm.recentOnly = true
    elseif ns.UI.Gear and not (params and params.cardId) then
      ns.UI.Gear.Prepare(vm, comp)
      -- The slash command is a one-time navigation request. Repainting
      -- after selecting a recipe guide or loading a name must keep the pin.
      vm.showUpgrades = not skipHistory and params and params.cardKind == "upgrades"
    end

  elseif target == "classes" then
    local slug, _, className
    if ns.Collect and ns.Collect.Class then slug, _, className = ns.Collect.Class() end
    className = className or slug or "?"
    vm.title = L("SEC_CLASSES", "Classes & Trainers")
    vm.classSlug = slug
    vm.className, vm.playerLevel = className or slug, playerLevel()
    -- ClassBook supplies this character's sourced quest and lesson indexes.
    vm.classQuests, vm.trainers = {}, {}
    vm.summary = vm.className

  elseif target == "dungeons" then
    vm.title = L("SEC_DUNGEONS", "Dungeons & Raids")
    vm.dungeons = comp and comp:ListDungeons() or {}
    vm.foreverNewCount = comp and #comp:ListDungeons({ isForeverNew = true }) or 0
    -- only the dungeons near the player are evaluated now; the rest when their row is opened (GetDungeonReadiness)
    local near, window = self:DungeonsNearPlayer(vm.dungeons, playerLevel())
    vm.readinessWindow = window
    vm.readiness = self:GetReadiness(near, comp)
    if params and params.cardKind == "dungeon" and params.cardId ~= nil then
      vm.selectedDungeonId = tonumber(params.cardId)
      vm.selectedReadiness = self:GetDungeonReadiness(params.cardId)
    end
    vm.summary = format(L("SUM_DUNGEONS", "Dungeons indexed: %d (Forever new: %d)"), #vm.dungeons, vm.foreverNewCount)

  elseif target == "professions" then
    vm.title = L("SEC_PROFESSIONS", "Professions")
    vm.recipes = params and params.cardKind == "recipe" and comp and comp:GetProfessionRecipes(nil, { limit = 100 }) or {}
    vm.hasDpSolver = (ns.Engine and ns.Engine.ProfessionSolver) ~= nil
    vm.summary = format(L("SUM_PROFESSIONS", "Recipes indexed: %d"), #vm.recipes)

  elseif target == "economy" then
    vm.title = L("SEC_ECONOMY", "Economy & Crates")
    vm.crates = comp and comp:GetWaylaidCrates() or {}
    vm.auctionatorLoaded = (_G.Auctionator ~= nil)
    vm.summary = format(L("SUM_ECONOMY", "Waylaid Crates: %d | Mount Gold Target: 100g"), #vm.crates)

  elseif target == "collectibles" then
    vm.title = L("SEC_COLLECTIBLES", "Rares & Library Books")
    vm.playerLevel = playerLevel()
    vm.rares = comp and comp:GetRares() or {}
    vm.books = comp and comp:GetLibraryBooks() or {}
    -- no title in code (decision D1): when the compendium lacks the record, a bare { id } stands in. Quest 82208 is
    -- a real id: its label is Names.ForRecord("quest", rec), the client's title or "Quest #82208" until it has it.
    vm.q82208 = comp and comp:GetQuest(82208) or { id = 82208 }
    vm.q82208Rewards = {}
    local items, verified
    if ns.LibraryChoices then items, verified = ns.LibraryChoices() end
    vm.libraryVerified = verified
    for _, itemId in ipairs(items or {}) do
      tinsert(vm.q82208Rewards, { id = itemId })
    end
    vm.summary = format(L("SUM_COLLECTIBLES", "Rares: %d | Library Books: %d (Q82208)"), #vm.rares, #vm.books)

  elseif target == "chronicle" then
    vm.title = L("SEC_CHRONICLE", "Chronicle Analytics")
    vm.progressText = ns.UI.HUD and ns.UI.HUD:GetProgressText() or ""
    if ns.Engine and ns.Engine.Learner and ns.Engine.Learner.GetStats then
      local ok, stats = pcall(ns.Engine.Learner.GetStats, ns.Engine.Learner)
      if ok and type(stats) == "table" then
        vm.learnerStats = stats
      end
    end
    vm.summary = L("SUM_CHRONICLE", "Chronicle XP/hr & Bayesian Pace Analytics")

  elseif target == "coach" then
    vm.title = L("SEC_COACH", "Inbox & sync")
    local cards, paste, totalStripped = coachCards(self, getSyncData())
    vm.cards, vm.paste = cards, paste
    local newest = desktopKey(cards[1])
    if newest and self:IsShown() and type(ForeverLevelAIDB) == "table" then
      ForeverLevelAIDB.coachViewed = newest
      refreshMinimap()
    end
    vm.totalStripped = totalStripped
    vm.clipboardText = self._clipboardText
    if vm.paste and (params and params.cardId == 0 or #cards == 0) then
      vm.summary = vm.paste.title
    elseif #cards > 0 then
      local count = #cards + (vm.paste and 1 or 0)
      vm.summary = count == 1 and L("HOME_ONE_ADVICE", "1 suggestion in your inbox")
        or format(L("HOME_ADVICE", "%d suggestions in your inbox"), count)
      local minutes = self:GetSyncStatus().minutes
      if minutes then vm.summary = vm.summary .. " · " .. ns.UI.Skin.RelativeTime(minutes) end
      if totalStripped > 0 then
        vm.summary = vm.summary .. "\n" .. format(L("SUM_COACH_STRIPPED", "Unverified references omitted · %d"), totalStripped)
      end
    else
      vm.summary = L("SYNC_EMPTY", "Your coach inbox is empty. Choose a reply in the companion.")
    end
  end

  -- a quest band that did not load (a disabled or missing sub-addon): one quiet line where quests show
  if target == "chains" or target == "dungeons" or target == "collectibles" then
    vm.notice = self:GetBandNotice(comp)
  end

  -- the companion strategy line stays on the Dashboard and the Coach section for the session
  if self._companionNotice and (target == "dashboard" or target == "coach") then
    vm.notice = vm.notice and (vm.notice .. "\n" .. self._companionNotice) or self._companionNotice
  end

  if ns.UI.Details then ns.UI.Details.Rows(self, vm, comp, params) end
  self._lastViewModel = vm
  self:_updateChrome(target, vm)
  if v and v.live then v.Chrome(self,vm,params or {}) end
  return vm
end

-- A loot card can be opened before the Gear panel (and its listeners).
local changes = CreateFrame("Frame")
for _,event in ipairs({"PLAYER_EQUIPMENT_CHANGED","PLAYER_TALENT_UPDATE","CHARACTER_POINTS_CHANGED",
  "ACTIVE_TALENT_GROUP_CHANGED","TRAIT_CONFIG_UPDATED","UPDATE_SHAPESHIFT_FORM","SKILL_LINES_CHANGED",
  "PLAYER_REGEN_ENABLED","ITEM_DATA_LOAD_RESULT"}) do
  pcall(changes.RegisterEvent, changes, event)
end
local queued
changes:SetScript("OnEvent",function(_,event,id,success)
  if event == "ITEM_DATA_LOAD_RESULT" then
    if not ns.Sanitize.SafeBool(success) then return end
    local target = Shell._activeParams
    local dungeon = target and target.cardKind == "bossLoot" and ns.Engine.InstanceGuide.ForBoss(target.cardId)
    local list = dungeon and dungeon.loot[target.cardId]
    local relevant = false
    for _,item in ipairs(list or {}) do if item == ns.Sanitize.SafeNum(id) then relevant = true break end end
    if not relevant then return end
  end
  Shell:InvalidateReadiness()
  if queued or Shell._activeSection ~= "dungeons" then return end
  local function refresh()
    queued = nil
    if Shell._activeSection == "dungeons" and not (InCombatLockdown and InCombatLockdown()) then Shell:RefreshRoute() end
  end
  queued = true
  if C_Timer and C_Timer.After then C_Timer.After(0.15, refresh) else refresh() end
end)

ns.UI.Shell = Shell
ns.Shell = Shell
