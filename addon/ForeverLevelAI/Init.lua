-- Forgeward - Addon Entry Point & Bootstrap (Lua 5.1)
-- Lazy-loads ForeverLevelAI_Locale_<GetLocale()> (fallback enUS) on PLAYER_LOGIN,
-- initializes SavedVariables, Utilities, UI Shell/HUD/Arrow/MapPins, and wires /flai commands.
local ADDON_NAME, ns = ...
ns = ns or {}

-- The last resort when no locale file loads: the same English text as the enUS pack (a test keeps them equal).
local DEFAULT_EN_FALLBACK = {
  APP_TITLE = "Forgeward",
  BOOT_ERROR = "Module %s failed to start and was skipped: %s",
  ROUTE_PRESET_SET = "Route strategy set to: %s.",
  ROUTE_PRESET_UNKNOWN = "Unknown route strategy '%s'. Valid: %s.",
  SPARKLES_ON = "Quest Sparkles enabled (classic sparkle visibility active).",
  SPARKLES_OFF = "Quest Sparkles disabled (original CVars restored).",
  SPARKLES_DEFERRED = "In combat: Quest Sparkles CVar update queued until combat ends.",
  DIALOG_ON = "Quest Dialog Helper enabled (hold Shift to bypass; disabled in combat).",
  DIALOG_OFF = "Quest Dialog Helper disabled.",
  SYNC_LOADED = "Companion inbox synced.",
  SYNC_RELOAD_NEEDED = "The companion inbox was already loaded this session, and the client only re-reads it after a UI reload. If the companion wrote a new file, press Reload in the window or type /flai reload.",
  SYNC_LOAD_FAILED = "The companion inbox addon (ForeverLevelAI_Sync) could not be loaded: it may be disabled or missing.",
  CLIPBOARD_READY = "Clipboard snapshot ready to copy.",
  RELOAD_BLOCKED_COMBAT = "Cannot reload the UI during combat. It will be offered again when combat ends.",
  RELOAD_AFTER_COMBAT = "Combat ended. Press Reload or type /flai reload to reload the UI.",
  SLASH_HELP = "Commands: /flai | /flai route [fastest|balanced|hardcore|economy|dungeon_gear|completionist] | /flai sparkles on|off | /flai sync | /flai export | /flai import | /flai reload | /flai hud lock|unlock | /flai dialog on|off | /flai skin daylight|own",
  SLASH_HELP_PLACEMENT = "Placement and units: /flai hud scale <0.6-1.6> | /flai hud reset | /flai arrow lock|unlock | /flai arrow scale <0.6-1.6> | /flai arrow reset | /flai units metric|imperial",
  SCALE_USAGE = "The scale must be a number from %s to %s, for example 1.2.",
  HUD_SCALE_SET = "HUD scale set to %s.",
  HUD_SCALE_DEFERRED = "In combat: the HUD scale (%s) is saved and will apply when combat ends.",
  HUD_RESET = "HUD position and scale reset.",
  HUD_RESET_DEFERRED = "In combat: the HUD position and scale will reset when combat ends.",
  ARROW_LOCKED = "Arrow locked.",
  ARROW_UNLOCKED = "Arrow unlocked: drag it to move it, then /flai arrow lock.",
  ARROW_SCALE_SET = "Arrow scale set to %s.",
  ARROW_RESET = "Arrow position and scale reset.",
  SKIN_NAME_DAYLIGHT = "DaylightUI",
  SKIN_NAME_OWN = "built-in",
  SKIN_STATE = "Skin in use: %s. Saved choice: %s. Change it with /flai skin daylight|own, then type /reload.",
  SKIN_SET = "Skin choice saved: %s. Type /reload to apply it.",
  UNITS_NAME_METRIC = "metric (m, km)",
  UNITS_NAME_IMPERIAL = "imperial (yd)",
  UNITS_STATE = "Distance units: %s. Change them with /flai units metric|imperial.",
  UNITS_SET = "Distance units set to %s.",
  STEP_BLOCK = "Exclude quest",
  ROUTE_BLOCKED = "Quest %d (%s) marked as not available and left out of your route. Undo: /flai route unblock %d",
  ROUTE_WAITING = "Quest %d (%s) paused until the game offers it or you accept it. Restore under Route > Avoid or /flai route unblock %d.",
  ROUTE_UNBLOCKED = "Removed %d quest(s) from the not-available list. The route will update.",
  ROUTE_UNBLOCK_USAGE = "Usage: /flai route unblock <questId|all> (restores excluded quests).",
  SLASH_HELP_MINIMAP = "/flai minimap toggles the minimap icon. Use /flai minimap show, hide or reset to show, hide or reposition it.",
  SLASH_HELP_MAP = "/flai map show or /flai map hide controls the numbered route on the world map.",
  MAP_SHOWN = "Route shown on the world map.",
  MAP_HIDDEN = "Route hidden. Use /flai map show to restore it.",
  SLASH_HELP_ROUTE = "/flai gear opens gear comparisons. /flai coach opens companion advice. /flai route undo restores the weights before the last adjustment. /flai route unblock <questId|all> restores unavailable quests.",
  COACH_NO_UNDO = "No recent adjustment to undo for this character. Leave combat and check your current strategy.",
  ROUTE_BLOCK_FULL = "The not-available list is full (%d quests). Remove some with /flai route unblock <questId|all>.",
  STEP_TITLE_PART = "%s (part %d)",
}

local function printMsg(msg)
  if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ccff[Forgeward]|r " .. tostring(msg))
  end
end

local function L(key)
  if type(ns.L) == "table" and ns.L[key] ~= nil then
    return ns.L[key]
  end
  return DEFAULT_EN_FALLBACK[key] or key
end

-- `s` cut to at most `max` bytes without splitting a multi-byte (UTF-8) letter: accented letters take two bytes.
local function cutUtf8(s, max)
  if #s <= max then return s end
  local cut = max
  while cut > 0 do
    local b = string.byte(s, cut + 1)
    if b and b >= 0x80 and b < 0xC0 then cut = cut - 1 else break end
  end
  return string.sub(s, 1, cut)
end

-- Errors thrown by module initialisers (and by our own hooks into Blizzard code) are isolated,
-- recorded here with their stack, printed once and forwarded once to the client error handler so
-- BugSack / the script error popup report them. Each distinct (source, message) is reported once.
ns.bootErrors = ns.bootErrors or {}
local reportedErrors = {}

-- xpcall message handler: keep the original error and capture the stack where it was raised.
local function captureError(err)
  return { err = err, stack = (debugstack and debugstack()) or "" }
end
ns.CaptureError = captureError

function ns.ReportError(source, err, stack)
  if issecretvalue and issecretvalue(err) then
    err = "(secret error value)"
  end
  err = tostring(err)
  source = tostring(source)
  local key = source .. "|" .. err
  if reportedErrors[key] then return false end
  reportedErrors[key] = true
  stack = tostring(stack or "")
  tinsert(ns.bootErrors, { module = source, message = err, stack = stack })
  printMsg(format(L("BOOT_ERROR"), source, err))
  local handler = geterrorhandler and geterrorhandler()
  if type(handler) == "function" then
    pcall(handler, format("%s: %s\n%s", source, err, stack))
  end
  return true
end

local function safeInit(moduleName, fn, ...)
  local args = { ... }
  local nargs = select("#", ...)
  local ok, res = xpcall(function() return fn(unpack(args, 1, nargs)) end, captureError)
  if ok then return true end
  ns.ReportError(moduleName, res.err, res.stack)
  return false
end

local function initModule(moduleName, mod, methodName)
  if type(mod) == "table" and type(mod[methodName]) == "function" then
    return safeInit(moduleName, mod[methodName], mod)
  end
  return true
end

local function initSavedVars()
  ForeverLevelAIDB = ForeverLevelAIDB or {}
  ForeverLevelAIDB.version = ForeverLevelAIDB.version or 1
  ForeverLevelAIDB.strategyPreset = ForeverLevelAIDB.strategyPreset or "balanced"
  ForeverLevelAIDB.hud = ForeverLevelAIDB.hud or { locked = false, visibleSteps = 3, combatAlpha = 0.35 }
  ForeverLevelAIDB.sparkles = ForeverLevelAIDB.sparkles or { enabled = false }
  ForeverLevelAIDB.dialogHelper = ForeverLevelAIDB.dialogHelper or { enabled = false }

  ForeverLevelAICharDB = ForeverLevelAICharDB or {}
  ForeverLevelAICharDB.version = ForeverLevelAICharDB.version or 1
  -- the not-available list of the route: whatever a save holds is validated (a corrupt value becomes an empty list)
  if type(ForeverLevelAICharDB.route) ~= "table" then
    ForeverLevelAICharDB.route = {}
  end
  local Episodes = ns.Engine and ns.Engine.Episodes
  if Episodes and Episodes.SanitizeBlocked then
    ForeverLevelAICharDB.route.blocked = (Episodes.SanitizeBlocked(ForeverLevelAICharDB.route.blocked))
    local route = ForeverLevelAICharDB.route
    route.waiting = Episodes.SanitizeBlocked(route.waiting)
    -- Waiting is a subset of blocked. Never turn an old manual exclusion into a temporary one.
    for id in pairs(route.waiting) do if not route.blocked[id] then route.waiting[id] = nil end end
  elseif type(ForeverLevelAICharDB.route.blocked) ~= "table" then
    ForeverLevelAICharDB.route.blocked = {}
  end
end

-- The not-available list (ForeverLevelAICharDB.route.blocked = { [questId] = true }): quests the server does not really
-- offer. An explicit exclusion stays until the player undoes it. A waiting quest also returns on a fresh offer.
local RouteBlock = {}
ns.RouteBlock = RouteBlock

-- The live list (a table; created, sanitised, when the DB has none). nil without a CharDB.
function RouteBlock.Get()
  local db = _G.ForeverLevelAICharDB
  if type(db) ~= "table" then return nil end
  if type(db.route) ~= "table" then db.route = {} end
  if type(db.route.blocked) ~= "table" then db.route.blocked = {} end
  return db.route.blocked
end

function RouteBlock.Waiting()
  if not RouteBlock.Get() then return end
  local route = ForeverLevelAICharDB.route
  if type(route.waiting) ~= "table" then route.waiting = {} end
  return route.waiting
end

local function knownQuest(id)
  local Sanitize = ns.Sanitize
  local api = C_QuestLog or {}
  for _, key in ipairs({"IsOnQuest", "IsQuestFlaggedCompleted"}) do
    local ok, value = Sanitize.SafeCall(api[key], id)
    if ok and Sanitize.SafeBool(value) then return true end
  end
  local ok, index = Sanitize.SafeCall(api.GetLogIndexForQuestID, id)
  if ok and Sanitize.SafeNum(index, 0) > 0 then return true end
  local snap = ns.Route and ns.Route.lastSnapshot
  for _, q in ipairs(snap and snap.questLog or {}) do if q.questId == id then return true end end
  for _, q in ipairs(snap and snap.completedQuests or {}) do if q == id then return true end end
  return ns.Guide and ns.Guide.turnedIn and ns.Guide.turnedIn[id] == true
end

function RouteBlock.CanWait(id)
  return type(id) == "number" and id > 0 and not knownQuest(id) and not (RouteBlock.Get() or {})[id]
end

-- Blocks a quest id (a positive whole number). Returns true when it is on the list (false: bad id or no DB; false, "full"
-- when the list is at its cap).
function RouteBlock.Add(questId, wait)
  local list = RouteBlock.Get()
  local id = tonumber(questId)
  if not list or not id or id < 1 or id ~= math.floor(id) or id > 2147483647 then return false end
  if list[id] == true then return true end
  local Episodes = ns.Engine and ns.Engine.Episodes
  local count = 0
  for _ in pairs(list) do count = count + 1 end
  if count >= ((Episodes and Episodes.MAX_BLOCKED) or 1000) then return false, "full" end
  list[id] = true
  if ns.Guide then ns.Guide:Record(wait and "wait" or "block", id) end
  return true
end

-- "Exclude quest" for the quest of a step, shared by the route window and the HUD card: the quest id goes on the list (the
-- server does not really offer it), the route is re-pushed without it at once (HUD, pins, arrow and window; the window
-- alone is redrawn when there is no Repush), a replan is asked so the next plan leaves it out and fills the gap, and the
-- chat says how to undo it. Returns true and the quest id; false when there is no step or it has no number id (a synthetic
-- episode); false, "full" (and the list-is-full message, nothing else) when the list is at its cap. Everything it reaches
-- (Route, Shell) is looked up when it runs and guarded: this file loads before them.
function RouteBlock.BlockStep(step, wait)
  local id = type(step) == "table" and step.id or nil
  if type(id) ~= "number" or wait and not RouteBlock.CanWait(id) then return false end
  local added, why = RouteBlock.Add(id, wait)
  if not added then
    if why == "full" then
      local Episodes = ns.Engine and ns.Engine.Episodes
      printMsg(string.format(L("ROUTE_BLOCK_FULL"), (Episodes and Episodes.MAX_BLOCKED) or 1000))
      return false, "full"
    end
    return false
  end
  local waiting = RouteBlock.Waiting()
  waiting[id] = wait and true or nil
  local guide = ns.Engine and ns.Engine.InstanceGuide
  if wait and guide then guide.offers[id] = nil end
  -- Release only a manual guide to this exact quest. A priority waypoint
  -- to a recipe, an entrance or another quest belongs to the player.
  local arrow = ns.UI and ns.UI.Arrow
  local wp = arrow and arrow.GetGuide and arrow:GetGuide()
  local trip = ns.Journey and ns.Journey.active
  if wp and (wp.guideQuestId == id or wp.journey and trip and trip.goal.questId == id) then
    arrow:EndGuide()
  end
  local route = ns.Route
  local pushed = false
  if type(route) == "table" and type(route.Repush) == "function" then
    local ok, res = pcall(route.Repush, route)
    pushed = ok and res ~= false
  end
  if not pushed then
    local Shell = ns.UI and ns.UI.Shell
    if type(Shell) == "table" and type(Shell.RefreshRoute) == "function" then
      pcall(Shell.RefreshRoute, Shell)
    end
  end
  if type(route) == "table" and type(route.MarkDirty) == "function" then
    pcall(route.MarkDirty, route)
  end
  local title = nil
  if type(route) == "table" and type(route.StepTitle) == "function" then
    local ok, text = pcall(route.StepTitle, step)
    if ok and type(text) == "string" and text ~= "" then title = text end
  end
  printMsg(string.format(L(wait and "ROUTE_WAITING" or "ROUTE_BLOCKED"), id, title or tostring(step.title or id), id))
  return true, id
end

-- Unblocks one id, or every id with "all". Returns how many entries were removed.
function RouteBlock.Remove(what, automatic)
  local list = RouteBlock.Get()
  if not list then return 0 end
  local removed = 0
  local waiting = RouteBlock.Waiting()
  if what == "all" then
    for id in pairs(list) do
      list[id] = nil
      waiting[id] = nil
      removed = removed + 1
    end
  else
    local id = tonumber(what)
    if id and list[id] ~= nil then
      list[id] = nil
      waiting[id] = nil
      removed = 1
    end
  end
  if removed > 0 and ns.Guide then ns.Guide:Record(automatic and "resume" or "unblock", what) end
  return removed
end

-- Only positive evidence can release a wait. A reload, a level gain, another NPC's
-- gossip or a stale offer from before the click is not evidence.
function RouteBlock.Observed(id)
  local waiting = RouteBlock.Waiting()
  if waiting and waiting[id] and RouteBlock.Remove(id, true) > 0 then
    if ns.Route then ns.Route:MarkDirty() end
    return true
  end
end

function RouteBlock.Reconcile(snapshot)
  local waiting = RouteBlock.Waiting()
  if not waiting or not next(waiting) then return end
  for _, q in ipairs(snapshot.questLog or {}) do
    if waiting[q.questId] then RouteBlock.Remove(q.questId, true) end
  end
  for _, id in ipairs(snapshot.completedQuests or {}) do
    if waiting[id] then RouteBlock.Remove(id, true) end
  end
end

function ns.LoadLocale()
  local clientLocale = (GetLocale and GetLocale()) or "enUS"
  if clientLocale == "esMX" then clientLocale = "esES" end
  local addonName = "ForeverLevelAI_Locale_" .. tostring(clientLocale)
  if C_AddOns and C_AddOns.LoadAddOn then
    pcall(C_AddOns.LoadAddOn, addonName)
  end

  if type(ForeverLevelAI_Locales) == "table" and type(ForeverLevelAI_Locales[clientLocale]) == "table" then
    ns.activeLocale = clientLocale
    ns.L = ForeverLevelAI_Locales[clientLocale]
    return ns.activeLocale
  end

  -- Fallback to enUS
  if C_AddOns and C_AddOns.LoadAddOn then
    pcall(C_AddOns.LoadAddOn, "ForeverLevelAI_Locale_enUS")
  end

  if type(ForeverLevelAI_Locales) == "table" and type(ForeverLevelAI_Locales["enUS"]) == "table" then
    ns.activeLocale = "enUS"
    ns.L = ForeverLevelAI_Locales["enUS"]
  else
    ns.activeLocale = "enUS"
    ns.L = DEFAULT_EN_FALLBACK
  end
  return ns.activeLocale
end

-- Loads the LoadOnDemand compendium (the core: every table but the quest bodies) and, once, preloads the quest bands
-- around the player's level (the player's band and the one above it), so the first quest lookups do not each load a
-- sub-addon. The preload is skipped in combat and tried again on the next call; a failure is only a missed preload
-- (GetQuest loads a band when it needs one).
function ns.LoadCompendium()
  if not ForeverLevelAI_Compendium and C_AddOns and C_AddOns.LoadAddOn then
    pcall(C_AddOns.LoadAddOn, "ForeverLevelAI_Compendium")
  end
  local comp = ForeverLevelAI_Compendium
  if not ns._compendiumPreloaded and type(comp) == "table" and type(comp.PreloadForPlayer) == "function" then
    local ok, loaded = pcall(comp.PreloadForPlayer, comp)
    if ok and loaded == true then
      ns._compendiumPreloaded = true
    end
  end
  return comp
end

-- Whether the companion inbox addon has run its data file this session. C_AddOns.IsAddOnLoaded answers booleans on client
-- 1.60.1 (verified in game 2026-12-02); if it is missing or fails, the global the data file defines tells the same.
function ns.IsSyncInboxLoaded()
  if type(C_AddOns) == "table" and type(C_AddOns.IsAddOnLoaded) == "function" then
    local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "ForeverLevelAI_Sync")
    if ok and type(loaded) == "boolean" then
      return loaded
    end
  end
  return type(_G.ForeverLevelAI_SyncData) == "table"
end

-- Loads the companion inbox. Returns the inbox, whether the addon was ALREADY loaded before this call (the client does not
-- read a loaded addon's data file again: a file the companion rewrote since only shows after a UI reload) and whether the
-- addon is loaded now.
function ns.LoadSyncInbox()
  local already = ns.IsSyncInboxLoaded()
  if not already and C_AddOns and C_AddOns.LoadAddOn then
    pcall(C_AddOns.LoadAddOn, "ForeverLevelAI_Sync")
  end
  local loaded = already or ns.IsSyncInboxLoaded()
  local inbox = ForeverLevelAI_SyncData
  if ns.Sync and ns.Sync.LoadCompanionInbox then
    local ok, data = pcall(ns.Sync.LoadCompanionInbox, ns.Sync)
    if ok and type(data) == "table" then
      inbox = data
    end
  end
  return inbox, already, loaded
end

local function handleSlash(msg)
  local trimmed = strtrim(msg or "")
  local cmd, rest = strmatch(trimmed, "^(%S+)%s*(.*)$")
  cmd = strlower(cmd or "")
  rest = strtrim(rest or "")
  if ns.V5 and ns.V5.Command(cmd,rest) then return end

  if cmd == "" then
    if ns.UI and ns.UI.Shell then
      ns.UI.Shell:Toggle()
    end
    return
  end

  if cmd == "route" then
    if strlower(rest) == "undo" then
      local shell = ns.UI and ns.UI.Shell
      if not (shell and shell.UndoCoach and shell:UndoCoach()) then printMsg(L("COACH_NO_UNDO")) end
      return
    end
    -- /flai route unblock <questId|all>: gives back the quests marked "Exclude quest" (the next plan has them again)
    local unblockArg = strmatch(strlower(rest), "^unblock%s*(.*)$")
    if unblockArg then
      unblockArg = strtrim(unblockArg)
      local id = tonumber(unblockArg)
      if unblockArg == "all" or (id and id >= 1 and id == math.floor(id)) then
        local removed = ns.RouteBlock.Remove(unblockArg == "all" and "all" or id)
        printMsg(format(L("ROUTE_UNBLOCKED"), removed))
        if removed > 0 and ns.Route and ns.Route.MarkDirty then
          pcall(ns.Route.MarkDirty, ns.Route)
        end
      else
        printMsg(L("ROUTE_UNBLOCK_USAGE"))
      end
      return
    end
    if ns.UI and ns.UI.Shell then
      if rest ~= "" then
        if ns.UI.Shell:SetStrategyPreset(rest) then
          printMsg(format(L("ROUTE_PRESET_SET"), ns.UI.Shell:GetStrategyPreset()))
        else
          -- the typed text is echoed back: drop "|" (colour / texture escapes) and control characters, cap the length
          local shown = gsub(rest, "|", "")
          shown = gsub(shown, "%c", "")
          shown = cutUtf8(shown, 32)
          printMsg(format(L("ROUTE_PRESET_UNKNOWN"), shown, table.concat(ns.UI.Shell:GetStrategyPresetIds(), ", ")))
        end
      end
      ns.UI.Shell:Show()
      ns.UI.Shell:SelectSection("route")
    end
    return
  end

  if cmd == "sparkles" then
    if ns.Utilities and ns.Utilities.QuestSparkles then
      local ok, status = ns.Utilities.QuestSparkles:HandleCommand(rest)
      if status == "deferred" then
        printMsg(L("SPARKLES_DEFERRED"))
      elseif status == "on" then
        printMsg(L("SPARKLES_ON"))
      else
        printMsg(L("SPARKLES_OFF"))
      end
    end
    return
  end

  if cmd == "map" or cmd == "mapa" then
    local action = strlower(rest)
    if action == "" then ForeverLevelAIDB.hideMapRoute = not ForeverLevelAIDB.hideMapRoute
    elseif action == "show" or action == "mostrar" then ForeverLevelAIDB.hideMapRoute = false
    elseif action == "hide" or action == "ocultar" then ForeverLevelAIDB.hideMapRoute = true
    else printMsg(L("SLASH_HELP_MAP")) return end
    if ns.UI and ns.UI.MapPins then ns.UI.MapPins:RefreshWorldMap() end
    printMsg(L(ForeverLevelAIDB.hideMapRoute and "MAP_HIDDEN" or "MAP_SHOWN"))
    return
  end

  if cmd == "minimap" or cmd == "minimapa" then
    local launcher = ns.UI and ns.UI.MinimapButton
    printMsg(launcher and launcher:Command(strlower(rest)) or L("SLASH_HELP_MINIMAP"))
    return
  end

  if cmd == "prices" or cmd == "precios" then ns.UI.OpenPrices() return end

  if cmd == "gear" or cmd == "equipo" then
    local shell = ns.UI and ns.UI.Shell
    if shell and shell:Show() then shell:SelectSection("gear", {cardKind="upgrades"}) end
    return
  end

  if cmd == "coach" then
    local shell = ns.UI and ns.UI.Shell
    if shell then shell:OpenCoach() end
    return
  end

  if cmd == "sync" then
    local _, alreadyLoaded, loadedNow = ns.LoadSyncInbox()
    -- what the inbox in memory says about the strategy (once per send; the client re-reads the file only after a reload)
    if ns.UI and ns.UI.Shell and ns.UI.Shell.ApplyCompanionStrategy and (not ns.V5 or ns.V5.Enabled("companion")) then
      safeInit("CompanionStrategy", function() ns.UI.Shell:ApplyCompanionStrategy(true) end)
    end
    if alreadyLoaded then
      -- nothing was re-read: say so and put the Reload button in front
      if ns.UI and ns.UI.Shell then
        ns.UI.Shell:OfferReload()
      end
      printMsg(L("SYNC_RELOAD_NEEDED"))
      return
    end
    if ns.UI and ns.UI.Shell then
      ns.UI.Shell:Show()
      ns.UI.Shell:SelectSection("coach")
    end
    printMsg(loadedNow and L("SYNC_LOADED") or L("SYNC_LOAD_FAILED"))
    return
  end

  if cmd == "reload" then
    if ns.UI and ns.UI.Shell then
      ns.UI.Shell:ReloadUI()
    end
    return
  end

  if cmd == "export" then
    if ns.UI and ns.UI.Shell then
      -- a failure is printed by the Shell; "ready" only when there is a payload
      if ns.UI.Shell:ExportClipboard() then
        printMsg(L("CLIPBOARD_READY"))
      end
    end
    return
  end

  if cmd == "import" then
    if ns.UI and ns.UI.Shell then
      -- no payload argument: a chat line holds 255 characters and a snapshot is far longer; the paste goes in the box
      ns.UI.Shell:OpenImport()
    end
    return
  end

  if cmd == "hud" then
    if ns.UI and ns.UI.HUD then
      local sub = strlower(rest)
      if sub == "lock" then
        ns.UI.HUD:SetLocked(true)
      elseif sub == "unlock" then
        ns.UI.HUD:SetLocked(false)
      elseif sub == "hide" then
        ns.UI.HUD:Hide()
      elseif sub == "show" then
        ns.UI.HUD:Show()
      elseif sub == "reset" then
        local _, applied = ns.UI.HUD:ResetPlacement()
        printMsg(applied == false and L("HUD_RESET_DEFERRED") or L("HUD_RESET"))
      else
        local scaleArg = strmatch(sub, "^scale%s*(%S*)$")
        local stepNum = strmatch(sub, "^steps%s+(%d+)$")
        if scaleArg then
          local scale, applied = ns.UI.HUD:SetScale(scaleArg)
          if not scale then
            printMsg(format(L("SCALE_USAGE"), ns.UI.Placement.MIN_SCALE, ns.UI.Placement.MAX_SCALE))
          elseif applied == false then
            printMsg(format(L("HUD_SCALE_DEFERRED"), scale))
          else
            printMsg(format(L("HUD_SCALE_SET"), scale))
          end
        elseif stepNum then
          ns.UI.HUD:SetVisibleSteps(tonumber(stepNum))
        else
          ns.UI.HUD:Show()
        end
      end
    end
    return
  end

  if cmd == "arrow" then
    local Arrow = ns.UI and ns.UI.Arrow
    if Arrow and ns.UI.Placement then
      local sub = strlower(rest)
      local scaleArg = strmatch(sub, "^scale%s*(%S*)$")
      if sub == "lock" then
        Arrow:SetLocked(true)
        printMsg(L("ARROW_LOCKED"))
      elseif sub == "unlock" then
        Arrow:SetLocked(false)
        printMsg(L("ARROW_UNLOCKED"))
      elseif sub == "reset" then
        Arrow:ResetPlacement()
        printMsg(L("ARROW_RESET"))
      elseif scaleArg then
        local scale = Arrow:SetScale(scaleArg)
        if scale then
          printMsg(format(L("ARROW_SCALE_SET"), scale))
        else
          printMsg(format(L("SCALE_USAGE"), ns.UI.Placement.MIN_SCALE, ns.UI.Placement.MAX_SCALE))
        end
      else
        printMsg(L("SLASH_HELP"))
        printMsg(L("SLASH_HELP_PLACEMENT"))
        printMsg(L("SLASH_HELP_ROUTE"))
        printMsg(L("SLASH_HELP_MINIMAP"))
      end
    end
    return
  end

  if cmd == "skin" then
    -- /flai skin daylight|own: the choice is saved; widgets already built keep their look, so it shows after a /reload
    local Skin = ns.UI and ns.UI.Skin
    if Skin and type(Skin.GetUseDaylight) == "function" and type(Skin.SetUseDaylight) == "function" then
      local sub = strlower(rest)
      local function skinName(daylight)
        return L(daylight and "SKIN_NAME_DAYLIGHT" or "SKIN_NAME_OWN")
      end
      if sub == "daylight" or sub == "own" then
        local want = (sub == "daylight")
        Skin.SetUseDaylight(want)
        printMsg(format(L("SKIN_SET"), skinName(want)))
      else
        local inUse = type(Skin.IsDaylightActive) == "function" and Skin.IsDaylightActive() == true
        printMsg(format(L("SKIN_STATE"), skinName(inUse), skinName(Skin.GetUseDaylight() == true)))
      end
    end
    return
  end

  if cmd == "units" then
    -- /flai units metric|imperial: saved at once; the arrow and the HUD distances are redrawn (text only, safe in combat)
    local Units = ns.UI and ns.UI.Units
    if Units and type(Units.Get) == "function" and type(Units.Set) == "function" then
      local function unitsName(v)
        return L(v == "imperial" and "UNITS_NAME_IMPERIAL" or "UNITS_NAME_METRIC")
      end
      local sub = strlower(rest)
      if sub == "metric" or sub == "imperial" then
        Units.Set(sub)
        printMsg(format(L("UNITS_SET"), unitsName(sub)))
      else
        printMsg(format(L("UNITS_STATE"), unitsName(Units.Get())))
      end
    end
    return
  end

  if cmd == "dialog" then
    if ns.Utilities and ns.Utilities.QuestDialogHelper then
      local sub = strlower(rest)
      local enable = (sub == "on" or sub == "enable" or sub == "1")
      ns.Utilities.QuestDialogHelper:SetEnabled(enable)
      printMsg(enable and L("DIALOG_ON") or L("DIALOG_OFF"))
    end
    return
  end

  printMsg(L("SLASH_HELP"))
  printMsg(L("SLASH_HELP_PLACEMENT"))
  printMsg(L("SLASH_HELP_ROUTE"))
  printMsg(L("SLASH_HELP_MINIMAP"))
  printMsg(L("SLASH_HELP_MAP"))
end

SLASH_FOREVERLEVELAI1 = "/flai"
SLASH_FOREVERLEVELAI2 = "/foreverlevelai"
SLASH_FOREVERLEVELAI3 = "/forgeward"
SLASH_FOREVERLEVELAI4 = "/fw"
SlashCmdList["FOREVERLEVELAI"] = handleSlash

-- Route: keeps the HUD route in step with the character.
--   * Events (quest log, xp, zone, quest turned in, leaving combat) only call MarkDirty; they never plan.
--   * One debounce timer (debounceSeconds, re-armed by every event: a generation counter makes a stale timer a no-op, so
--     it works whether or not C_Timer.After hands back a handle) starts the replan once the events stop. Without C_Timer
--     nothing replans: an event never plans synchronously, and a missed replan is only a stale route until the next
--     event that can arm a timer.
--   * Nothing replans in combat (Episodes.Build can load a compendium band, a plan costs frames): the route stays dirty
--     and PLAYER_REGEN_ENABLED arms the timer. A timer that fires in combat does nothing for the same reason.
--   * The replan builds a Collect snapshot and the episodes (one frame), then runs Solver:CreateRoutePlanJob sliced over
--     frames: one job:Step per C_Timer.After(0) tick, each at most Solver.MAX_STEP_BUDGET_MS, so the plan never costs a
--     visible hitch. The synchronous Solver:Plan measured ~445 ms for 60 episodes in the test VM (a JS Lua, far slower
--     than the client one), which is why it is not used here. A job in flight is never restarted: events that arrive
--     meanwhile mark the route dirty and one more replan follows when it ends. Combat during a job drops it (the stored
--     route is only replaced when a job finishes) and leaves the route dirty.
--   * No preset is passed to the plan: the weights stored with Solver:SetWeights (Shell restores them at login and on
--     every change) apply.
local Route = {
  dirty = false,
  dirtyLowOnly = false, -- true while the only pending dirtiness is XP updates (they wait out xpMinInterval)
  running = false,
  ready = false,
  generation = 0,
  debounceSeconds = 1.5,
  xpMinInterval = 20, -- seconds a replan must have been finished before an XP update alone may arm the timer
  lastFinished = nil, -- GetTime() when the last job finished
  planOptions = nil, -- extra options for the plan job (tests give it a clock)
  job = nil, -- the Solver plan job in flight (a coroutine slice per frame)
  snapshot = nil, -- the Collect snapshot that job plans from
  steps = {}, -- what the HUD was given: copies of the solver steps with their resolved titles, minus the skipped ones
  allSteps = {}, -- the same copies before the skip list (Repush starts from them)
  lastPlan = nil, -- the last plan and snapshot pushed (Repush hands them on again)
  lastSnapshot = nil,
  pushed = false, -- true once a Push has run
  offRoute = {}, -- the accepted quests the last plan left out (copies of plan.offRoute with resolved titles; the HUD lists them)
}
ns.Route = Route

local function routeInCombat()
  return InCombatLockdown and InCombatLockdown() and true or false
end

-- The title of a step: the episode own (the quest log), else the quest title the client has (Core/Names; the
-- "Quest #id" label until it arrives), else the solver. Synthetic episodes have string ids and keep their title.
-- Without the part of a same-title chain (see Route.StepTitle). The second result is true when the text is the step's own
-- `title` field (nothing resolved), which may already carry a part and must not get a second one.
local function baseStepTitle(step)
  if type(step) ~= "table" then return "?", true end
  local episode = type(step.episode) == "table" and step.episode or nil
  if episode and type(episode.title) == "string" and episode.title ~= "" then
    return episode.title, false
  end
  if type(step.id) == "number" and ns.Names and type(ns.Names.QuestTitle) == "function" then
    local ok, name = pcall(ns.Names.QuestTitle, step.id)
    if ok and type(name) == "string" and name ~= "" then
      return name, false
    end
  end
  return tostring(step.title or step.id or "?"), true
end

-- The part of a same-title quest chain (fix R2). Quests 335 and 336 are both "A Noble Brew": 336 is the second part and is
-- picked up where 335 is turned in, which read as a duplicate step. The rule:
--   * In view = the quests of the route (every pushed step, the skipped ones too) and of the quest log (the snapshot).
--   * Group the quests in view by resolved title. A group of one is left alone (no compendium read at all).
--   * In a group of two or more, a member is CHAINED when another member is one of its prerequisites, direct or through
--     other quests (prereqAll and prereqAny of the compendium, followed back at most PART_MAX_NODES quests), or the other
--     way round. Only chained members get a part; members with the same title and no link stay as they are.
--   * The part of a chained member is 1 + the longest run of same-title prerequisites behind it, counted along the whole
--     prerequisite chain even through quests that are not in view (a finished part 1 still makes this part 2). The
--     title of such a quest is the one the client has (requested once); until it arrives the count can be short, and
--     Route:RefreshTitles recomputes when a name arrives. Every chained member is suffixed, "(part 1)" included.
-- The result is cached per quest id ({ [id] = part }) and dropped when the route changes (Push) or a name arrives
-- (RefreshTitles). It is not computed in combat (GetQuest may load a band): StepTitle then gives the plain title and the
-- cache stays empty until the next call out of combat.
local PART_MAX_NODES = 64
local PREREQ_FIELDS = { "prereqAll", "prereqAny" }

-- The prerequisites (prereqAll and prereqAny) of a quest of the compendium; nil when there are none or it is unknown.
local function questPrereqs(id)
  local comp = _G.ForeverLevelAI_Compendium
  if type(comp) ~= "table" or type(comp.GetQuest) ~= "function" then return nil end
  local ok, rec = pcall(comp.GetQuest, comp, id)
  if not ok or type(rec) ~= "table" then return nil end
  local out = nil
  for _, field in ipairs(PREREQ_FIELDS) do
    local list = rec[field]
    if type(list) == "table" then
      for _, pid in ipairs(list) do
        pid = tonumber(pid)
        if pid and pid ~= id then
          out = out or {}
          out[#out + 1] = pid
        end
      end
    end
  end
  return out
end

-- The set of quests behind `id` (its prerequisites, transitively; never `id` itself), memoised in `memo`.
local function questAncestors(id, memo)
  local cached = memo[id]
  if cached then return cached end
  local set, queue, head, count = {}, { id }, 1, 0
  while queue[head] and count < PART_MAX_NODES do
    local current = queue[head]
    head = head + 1
    for _, pid in ipairs(questPrereqs(current) or {}) do
      if pid ~= id and not set[pid] then
        set[pid] = true
        count = count + 1
        queue[#queue + 1] = pid
      end
    end
  end
  memo[id] = set
  return set
end

local function computeChainParts(context)
  local parts = {}
  local steps, log = context and context.steps, context and context.log
  local Names = ns.Names
  local visible = {} -- [questId] = resolved title
  for _, step in ipairs(steps or {}) do
    if type(step) == "table" and type(step.id) == "number" then
      local title, own = baseStepTitle(step)
      if not own then
        visible[step.id] = title
      end
    end
  end
  for _, id in ipairs(log or {}) do
    if visible[id] == nil and Names and type(Names.QuestTitle) == "function" then
      local ok, name = pcall(Names.QuestTitle, id, { noRequest = true })
      if ok and type(name) == "string" and name ~= "" then
        visible[id] = name
      end
    end
  end
  local groups = {}
  local ids = {}
  for id in pairs(visible) do
    ids[#ids + 1] = id
  end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local title = visible[id]
    groups[title] = groups[title] or {}
    table.insert(groups[title], id)
  end
  local memo = {}
  local function titleOf(id)
    if visible[id] then return visible[id] end
    if Names and type(Names.QuestTitle) == "function" then
      local ok, name = pcall(Names.QuestTitle, id)
      if ok and type(name) == "string" and name ~= "" then return name end
    end
    return nil
  end
  local partMemo, inProgress = {}, {}
  local function partOf(id, title)
    if partMemo[id] then return partMemo[id] end
    if inProgress[id] then return 0 end
    inProgress[id] = true
    local best = 0
    for pid in pairs(questAncestors(id, memo)) do
      if titleOf(pid) == title then
        local p = partOf(pid, title)
        if p > best then best = p end
      end
    end
    inProgress[id] = nil
    partMemo[id] = best + 1
    return best + 1
  end
  local seen = {}
  for _, first in ipairs(ids) do -- the groups in the order of their first quest id: deterministic
    local group = groups[visible[first]]
    if #group >= 2 and not seen[group] then
      seen[group] = true
      for _, id in ipairs(group) do
        local chained = false
        for _, other in ipairs(group) do
          if other ~= id and (questAncestors(id, memo)[other] or questAncestors(other, memo)[id]) then
            chained = true
            break
          end
        end
        if chained then
          parts[id] = partOf(id, visible[id])
        end
      end
    end
  end
  return parts
end

-- Number duplicate titles in a separate list without replacing the live
-- route's chain context, cache or journal.
function Route.ListChainParts(steps)
  if not routeInCombat() then return computeChainParts({steps=steps}) end
end

-- What the parts are computed from: the route steps and the ids of the quest log. Out of combat a new context drops the
-- cache; in combat the parts are not computed (GetQuest may load a band), so the last ones stay on show and _partsStale
-- asks for a recompute when combat ends (PLAYER_REGEN_ENABLED).
function Route:SetChainContext(steps, snapshot)
  local log = {}
  for _, entry in ipairs(type(snapshot) == "table" and type(snapshot.questLog) == "table" and snapshot.questLog or {}) do
    local id = type(entry) == "table" and tonumber(entry.questId) or nil
    if id then
      log[#log + 1] = id
    end
  end
  self._chainContext = { steps = steps, log = log }
  if routeInCombat() then
    self._partsStale = true
  else
    self._parts = nil
    self._partsStale = false
  end
end

-- { [questId] = part } of the quests in a same-title chain. Cached until the context or a title changes. In combat it
-- answers the cache as it is (stale or not; nil when nothing was computed yet) and computes nothing.
function Route.ChainParts()
  if routeInCombat() then return Route._parts end
  if Route._parts and not Route._partsStale then return Route._parts end
  Route._partsStale = false
  local ok, parts = pcall(computeChainParts, Route._chainContext)
  if not ok then
    ns.ReportError("Route", parts)
  end
  Route._parts = ok and type(parts) == "table" and parts or {}
  return Route._parts
end

-- The title of a step: the episode own (the quest log), else the quest title the client has (Core/Names; the
-- "Quest #id" label until it arrives), else the solver. Synthetic episodes have string ids and keep their title. A quest
-- in a same-title chain gets the part of the chain: "Title (part 2)" (locale STEP_TITLE_PART).
function Route.StepTitle(step)
  local title, own = baseStepTitle(step)
  if own or type(step.id) ~= "number" then return title end
  local parts = Route.ChainParts()
  local part = parts and parts[step.id]
  if part then
    local ok, text = pcall(string.format, L("STEP_TITLE_PART"), title, part)
    if ok and type(text) == "string" then
      return text
    end
  end
  return title
end

local function clockNow()
  local getTime = _G.GetTime
  return type(getTime) == "function" and tonumber(getTime()) or nil
end

-- lowPriority (PLAYER_XP_UPDATE, which fires on every kill): the route becomes dirty, but while that is the only reason
-- (dirtyLowOnly) Schedule waits until the last replan finished xpMinInterval seconds ago. Any other event clears
-- dirtyLowOnly, so quest, zone, turn-in, login and strategy changes keep the plain debounce.
function Route:MarkDirty(lowPriority)
  if lowPriority then
    if not self.dirty then
      self.dirtyLowOnly = true
    end
  else
    self.dirtyLowOnly = false
  end
  self.dirty = true
  return self:Schedule()
end

-- Arms (re-arms) the one-shot timer: debounceSeconds, or for XP-only dirtiness the time left of the window (a wake-up, so
-- XP-only dirtiness is replanned when the window ends even if no other event comes). False when there is nothing to do,
-- in combat, without C_Timer.After, or (XP-only dirtiness) without a usable clock.
function Route:Schedule()
  if not self.ready or not self.dirty or routeInCombat() then return false end
  local timer = _G.C_Timer
  if type(timer) ~= "table" or type(timer.After) ~= "function" then return false end
  local delay = self.debounceSeconds
  if self.dirtyLowOnly then
    local now = clockNow()
    if not now then return false end
    if self.lastFinished then
      delay = math.max(delay, self.lastFinished + self.xpMinInterval - now)
    end
  end
  self.generation = self.generation + 1
  local generation = self.generation
  timer.After(delay, function()
    if generation == self.generation then
      self:Replan()
    end
  end)
  return true
end

-- Frame ticks of the sliced plan. Without C_Timer the job cannot go on: it is dropped and the route stays dirty.
local function nextTick(route)
  local timer = _G.C_Timer
  if type(timer) ~= "table" or type(timer.After) ~= "function" then
    route.job, route.snapshot, route.running = nil, nil, false
    route.dirty = true
    route.dirtyLowOnly = false
    return false
  end
  timer.After(0, function() route:Tick() end)
  return true
end

-- Snapshot, episodes and a plan job. Raises on any failure (Replan reports it).
function Route:Start()
  local Engine = ns.Engine
  local snapshot = ns.Collect:Snapshot()
  RouteBlock.Reconcile(snapshot)
  local compendium = ns.LoadCompendium and ns.LoadCompendium() or nil
  -- the quests the player marked "Exclude quest" are left out of the plan
  local episodes, stats = Engine.Episodes.Build(snapshot, compendium, {
    blocked = ns.RouteBlock and ns.RouteBlock.Get() or nil,
    avoidedZones = ns.Guide and ns.Guide:Zones() or nil,
  })
  local options = {}
  for k, v in pairs(self.planOptions or {}) do
    options[k] = v
  end
  -- what the character has taught the learner (kill pace, quest xp scale, death spots); a caller's own value wins
  if options.learnerState == nil and Engine.Learner and Engine.Learner.GetActive then
    options.learnerState = Engine.Learner:GetActive()
  end
  self.snapshot = snapshot
  self.pendingCandidates = episodes
  self.pendingGroupLog = stats and stats.groupLog
  self.job = Engine.Solver:CreateRoutePlanJob(episodes, snapshot, options)
end

function Route:Replan()
  if self.running or not self.dirty or routeInCombat() then return false end
  if not (ns.Collect and ns.Collect.Snapshot and ns.Engine and ns.Engine.Episodes and ns.Engine.Solver
    and ns.Engine.Solver.CreateRoutePlanJob) then
    return false
  end
  -- Cleared before Start, not after: if Start or a job step raises, the route stays clean instead of being retried in a loop
  -- (the error is reported once); the next event marks it dirty again. Whatever changes while the job runs marks it too.
  self.dirty = false
  self.dirtyLowOnly = false
  self.running = true
  if not safeInit("Route", function() self:Start() end) then
    self.job, self.snapshot, self.running = nil, nil, false
    return false
  end
  return nextTick(self)
end

function Route:Tick()
  local job = self.job
  if not job then
    self.running = false
    return
  end
  if routeInCombat() then
    self.job, self.snapshot, self.running = nil, nil, false
    self.dirty = true -- PLAYER_REGEN_ENABLED replans
    self.dirtyLowOnly = false
    return
  end
  local done, plan
  local ok = safeInit("Route", function() done, plan = job:Step() end)
  if not ok then
    self.job, self.snapshot, self.running = nil, nil, false
    return
  end
  if not done then
    nextTick(self)
    return
  end
  -- These accepted quests never enter the solo solver. Keep them visible
  -- with their actual reason and no fabricated open-world waypoint.
  if plan then plan.groupLog = self.pendingGroupLog end
  self.pendingGroupLog = nil
  local snapshot = self.snapshot
  self.candidates, self.pendingCandidates = self.pendingCandidates, nil
  self.job, self.snapshot, self.running = nil, nil, false
  self.lastFinished = clockNow()
  safeInit("Route", function() self:Push(plan, snapshot) end)
  self:Schedule() -- events that came in while the job ran
end

-- XP per hour of the plan, and the time to finish the level at that rate (nil when unknown).
local function planProgress(plan, snapshot)
  local gained = 0
  local scale = (ns.Engine and ns.Engine.Solver and ns.Engine.Solver.TOO_HIGH_UTILITY_SCALE) or 1
  for _, step in ipairs(plan and plan.steps or {}) do
    local xp = (tonumber(step.questXp) or 0) + (tonumber(step.mobXp) or 0)
    -- a quest of the log far above the player (tooHigh) is unlikely to be finished: it counts at the solver's weight
    if type(step.episode) == "table" and step.episode.tooHigh == true then
      xp = xp * scale
    end
    gained = gained + xp
  end
  local minutes = tonumber(plan and plan.totalMinutes) or 0
  local perHour = (minutes > 0) and (gained / (minutes / 60)) or 0
  local xp = tonumber(snapshot and snapshot.xp) or 0
  local xpMax = tonumber(snapshot and snapshot.xpMax) or 0
  local eta = nil
  if perHour > 0 and xpMax > xp then
    eta = (xpMax - xp) / perHour * 3600
  end
  return perHour, xp, xpMax, eta
end

Route.PlanProgress = planProgress -- exposed for the tests

-- The steps the window did not skip this session: Shell:VisibleSteps(steps) when it exists, else (or when it fails or
-- answers anything but a table) every step.
local function visibleSteps(steps)
  local Shell = ns.UI and ns.UI.Shell
  if Shell and type(Shell.VisibleSteps) == "function" then
    local ok, visible = pcall(Shell.VisibleSteps, Shell, steps)
    if ok and type(visible) == "table" then
      return visible
    end
  end
  return steps
end

-- Hands the finished plan to the HUD (it defers its own secure-button updates in combat), the map pins, the arrow and
-- the progress line. All of them see the route without the steps the window skipped (Shell "Saltar paso").
function Route:Push(plan, snapshot)
  local all = {}
  local routeSteps = ns.Engine.Solver:GetCurrentRoute()
  self:SetChainContext(routeSteps, snapshot) -- the parts of same-title chains are read by StepTitle below
  for i, step in ipairs(routeSteps) do
    local copy = {}
    for k, v in pairs(step) do
      copy[k] = v
    end
    copy.title = Route.StepTitle(step)
    all[i] = copy
  end
  self.allSteps = all
  self.plannedAt = snapshot and snapshot.capturedAt
  self.lastPlan, self.lastSnapshot, self.pushed = plan, snapshot, true
  -- the accepted quests the plan left out: the HUD lists them under the next steps. Given before Dispatch because a new
  -- plan drops the player's pick from that list (the arrow and the pin go back to the route there).
  local off = {}
  for _, entry in ipairs(type(plan) == "table" and plan.groupLog or {}) do
    off[#off + 1] = { id = entry.id, title = entry.title, reason = entry.reason }
  end
  for _, entry in ipairs(type(plan) == "table" and plan.offRoute or {}) do
    local copy = {}
    for k, v in pairs(entry) do
      copy[k] = v
    end
    copy.title = Route.StepTitle({ id = entry.id, title = entry.title, episode = entry.episode })
    off[#off + 1] = copy
  end
  self.allOffRoute = off
  self:Dispatch()
end

function Route:RefreshOffRoute()
  local blocked, off = RouteBlock.Get() or {}, {}
  for _, entry in ipairs(self.allOffRoute or {}) do
    if not blocked[entry.id] then off[#off + 1] = entry end
  end
  self.offRoute = off
  local HUD = ns.UI and ns.UI.HUD
  if HUD and type(HUD.SetOffRoute) == "function" then
    HUD:SetOffRoute(off)
  end
end

-- Re-pushes the last plan (a new skip list, say) WITHOUT replanning: no solver, no episodes, no plan job. false before
-- any Push.
function Route:Repush()
  if not self.pushed then return false end
  self:Dispatch()
  return true
end

-- Filters the last plan's steps and gives them to everything that shows the route.
function Route:Dispatch()
  self:RefreshOffRoute()
  local steps = visibleSteps(self.allSteps)
  self.steps = steps
  local HUD = ns.UI and ns.UI.HUD
  if HUD then
    HUD:SetSteps(steps)
    local perHour, xp, xpMax, eta = planProgress(self.lastPlan, self.lastSnapshot)
    if perHour > 0 or xpMax > 0 then
      HUD:UpdateProgress(perHour, xp, (xpMax > 0) and xpMax or 1, eta)
    end
  end
  if ns.UI and ns.UI.MapPins then
    ns.UI.MapPins:SyncFromSteps(steps)
  end
  if ns.UI and ns.UI.Arrow and ns.UI.Arrow.SyncFromSteps then
    ns.UI.Arrow:SyncFromSteps(steps)
  end
  local Shell = ns.UI and ns.UI.Shell
  if Shell and Shell.RefreshRoute then
    pcall(Shell.RefreshRoute, Shell)
  end
end

-- A name arrived from the client (Core/Names, debounced): redraw the titles of the steps on show. No replan.
function Route:RefreshTitles()
  local changed = false
  self:SetChainContext(self.allSteps, self.lastSnapshot) -- a name may have made (or ended) a same-title chain
  -- the skipped steps keep their titles current too: they come back when the skip list changes
  for _, list in ipairs({ self.allSteps, self.steps }) do
    for _, step in ipairs(list) do
      local title = Route.StepTitle(step)
      if title ~= step.title then
        step.title = title
        changed = true
      end
    end
  end
  -- the "off the route" list shares these tables with the HUD
  for _, entry in ipairs(self.offRoute or {}) do
    local title = Route.StepTitle({ id = entry.id, title = entry.title, episode = entry.episode })
    if title ~= entry.title then
      entry.title = title
      changed = true
    end
  end
  if changed then
    if ns.UI and ns.UI.HUD and ns.UI.HUD.Refresh then
      ns.UI.HUD:Refresh()
    end
    if ns.UI and ns.UI.MapPins then
      ns.UI.MapPins:SyncFromSteps(self.steps)
    end
    if ns.UI and ns.UI.Arrow and ns.UI.Arrow.RefreshTitles then
      ns.UI.Arrow:RefreshTitles(self.steps)
    end
  end
  return changed
end

-- LearnerFeed: teaches Engine/Learner from what the character really does. The learner state lives in
-- ForeverLevelAICharDB.learner (per character): restored with Learner.NewState at login (which validates it, so a corrupt
-- save is ignored) and written with Learner:Serialize at PLAYER_LOGOUT (Export is only a summary: it has no sums to restore).
--   * kills (CHAT_MSG_COMBAT_XP_GAIN, own frame): the client sends one per xp-granting kill. The event itself is the signal;
--     the localized text is never parsed. The kill time is the time since PLAYER_REGEN_DISABLED (combat start) or, for the
--     next kill of the same fight, since the previous kill: Learner:ObserveKill(seconds). Out of combat (exploration xp)
--     there is no clock and nothing is observed. The kill is also Learner:ObserveVisit(..., false) at the player cell: the
--     visit that death risk is a ratio of. Leaving combat keeps the clock for KILL_GRACE_SECONDS: the client does not promise
--     that the last xp message comes before PLAYER_REGEN_ENABLED (and the order is unverified), so a message just after it
--     still counts; later ones do not, and the clock is then forgotten.
--     The combat log event is NOT used: this client raises ADDON_ACTION_FORBIDDEN when an addon registers it (confirmed in
--     game), and pcall does not stop that; test/ui/forbidden-events.test.ts keeps it out of every file.
--   * QUEST_TURNED_IN (questId, xpReward, moneyReward): Learner:ObserveQuestXp(xpReward, the compendium quest xp), the same
--     number the solver scales by questXpScale. Not in combat (GetQuest may load a band), not without both numbers.
--   * PLAYER_DEAD: Learner:ObserveVisit(..., true) at the player cell, once per death (the client sends it twice).
-- Every API is called under pcall or checked first, every event is registered under pcall; a secret (Midnight) message is
-- skipped. Known limits, accepted: the pace is per kill, not per pull (a pull of several mobs is timed kill to kill); an xp
-- message outside a fight, or a kill whose xp is zero (gray), gives no sample.
local Sanitize = ns.Sanitize
local LearnerFeed = {
  state = nil, -- the live Learner state
  combatStart = nil, -- GetTime() of PLAYER_REGEN_DISABLED
  lastKillAt = nil, -- GetTime() of the previous xp message of this fight
  combatEnd = nil, -- GetTime() of PLAYER_REGEN_ENABLED while the fight's clock is still kept
}
ns.LearnerFeed = LearnerFeed

local GRAY_LEVELS = 5 -- a quest more than this many levels below the player pays reduced (gray) xp: not a sample of the scale
local MAX_KILL_SECONDS = 180 -- the Learner clamp: a longer "kill" is a fight we lost track of
local KILL_GRACE_SECONDS = 2 -- an xp message this soon after leaving combat still belongs to that fight

local function anySecret(...)
  local isSecret = _G.issecretvalue
  if type(isSecret) ~= "function" then return false end
  for i = 1, select("#", ...) do
    if isSecret((select(i, ...))) then return true end
  end
  return false
end

-- { mapId, x, y } of the player (x, y on the 0-100 scale the solver and Collect use), nil when the client does not say.
local function playerCell()
  local map = _G.C_Map
  if type(map) ~= "table" or type(map.GetBestMapForUnit) ~= "function" or type(map.GetPlayerMapPosition) ~= "function" then
    return nil
  end
  local ok, rawMap = pcall(map.GetBestMapForUnit, "player")
  local mapId = ok and Sanitize.SafeNum(rawMap) or nil
  if not mapId or mapId <= 0 then return nil end
  local pok, pos = pcall(map.GetPlayerMapPosition, mapId, "player")
  pos = pok and Sanitize.SafeTable(pos) or nil
  if not pos then return nil end
  local rx, ry
  if type(pos.GetXY) == "function" then
    local xok, a, b = pcall(pos.GetXY, pos)
    if xok then rx, ry = a, b end
  else
    rx, ry = pos.x, pos.y
  end
  local x, y = Sanitize.SafeNum(rx), Sanitize.SafeNum(ry)
  if not x or not y or (x == 0 and y == 0) then return nil end
  if x <= 1 then x = x * 100 end
  if y <= 1 then y = y * 100 end
  return { mapId = math.floor(mapId), x = math.min(100, math.max(0, x)), y = math.min(100, math.max(0, y)) }
end

function LearnerFeed:Init()
  local Learner = ns.Engine and ns.Engine.Learner
  if not Learner then return false end
  local db = _G.ForeverLevelAICharDB
  self.state = Learner.NewState(type(db) == "table" and db.learner or nil)
  Learner:SetActive(self.state)
  self.combatStart, self.lastKillAt, self.combatEnd = nil, nil, nil
  return true
end

function LearnerFeed:Save()
  local Learner = ns.Engine and ns.Engine.Learner
  local db = _G.ForeverLevelAICharDB
  if not Learner or not self.state or type(db) ~= "table" then return false end
  db.learner = Learner:Serialize(self.state)
  return true
end

function LearnerFeed:Forget()
  self.combatStart, self.lastKillAt, self.combatEnd = nil, nil, nil
end

local function readTime()
  local getTime = _G.GetTime
  return type(getTime) == "function" and tonumber(getTime()) or nil
end

-- PLAYER_REGEN_DISABLED: a new fight, a new clock.
function LearnerFeed:OnCombatStart()
  self.combatStart, self.lastKillAt, self.combatEnd = readTime(), nil, nil
end

-- PLAYER_REGEN_ENABLED: the clock stays for the grace window (without GetTime it is dropped at once).
function LearnerFeed:OnCombatEnd()
  local now = readTime()
  if not now then
    self:Forget()
    return
  end
  self.combatEnd = now
end

function LearnerFeed:RecordKill(seconds)
  if not (seconds > 0 and seconds <= MAX_KILL_SECONDS) then return false end
  local Learner = ns.Engine.Learner
  Learner:ObserveKill(self.state, seconds)
  local cell = playerCell()
  if cell then
    Learner:ObserveVisit(self.state, cell.mapId, cell.x, cell.y, false)
  end
  return true
end

-- One CHAT_MSG_COMBAT_XP_GAIN (message is only checked for being secret, never read).
function LearnerFeed:OnXpGain(message)
  if not self.state or anySecret(message) then return false end
  local now = readTime()
  if not now then return false end
  if self.combatEnd and now - self.combatEnd > KILL_GRACE_SECONDS then
    self:Forget() -- the fight ended a while ago: this xp is not a kill of it
    return false
  end
  local since = self.lastKillAt or self.combatStart
  if since == nil then return false end -- out of combat: exploration xp, not a kill
  self.lastKillAt = now
  return self:RecordKill(now - since)
end

function LearnerFeed:OnQuestTurnedIn(questId, xpReward)
  if not self.state or routeInCombat() then return false end
  local id, xp = Sanitize.SafeNum(questId), Sanitize.SafeNum(xpReward)
  if not id or not xp or xp <= 0 then return false end
  local comp = _G.ForeverLevelAI_Compendium
  if type(comp) ~= "table" or type(comp.GetQuest) ~= "function" then return false end
  local ok, quest = pcall(comp.GetQuest, comp, id)
  if not ok or type(quest) ~= "table" then return false end
  local expected = Sanitize.SafeNum(quest.xp)
  if not expected or expected <= 0 then return false end
  -- the compendium xp is the full payout; a gray quest pays less and would drag questXpScale down for every other quest
  local questLevel = Sanitize.SafeNum(quest.level)
  if questLevel and type(_G.UnitLevel) == "function" then
    local lok, rawLevel = pcall(_G.UnitLevel, "player")
    local playerLevel = lok and Sanitize.SafeNum(rawLevel) or nil
    if playerLevel and playerLevel - questLevel > GRAY_LEVELS then return false end
  end
  ns.Engine.Learner:ObserveQuestXp(self.state, xp, expected)
  return true
end

function LearnerFeed:OnPlayerDead()
  if not self.state then return false end
  local cell = playerCell()
  if not cell then return false end
  ns.Engine.Learner:ObserveVisit(self.state, cell.mapId, cell.x, cell.y, true)
  return true
end

-- The client sends PLAYER_DEAD twice per death, 0 or 1 s apart. Without a clock every notice counts.
local DEATH_REPEAT_SECONDS = 3
local lastDeadAt
local function repeatedDeath()
  local ok, raw = pcall(_G.GetTime)
  local now = ok and Sanitize.SafeNum(raw) or nil
  local repeated = now and lastDeadAt and now - lastDeadAt < DEATH_REPEAT_SECONDS
  lastDeadAt = now
  return repeated
end

-- Its own frame: the learner events are not the bootstrap frame's business.
local learnerFrame = CreateFrame("Frame", "FLAI_LearnerFrame")
for _, event in ipairs({
  "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_DEAD", "QUEST_TURNED_IN", "CHAT_MSG_COMBAT_XP_GAIN",
}) do
  pcall(learnerFrame.RegisterEvent, learnerFrame, event)
end

learnerFrame:SetScript("OnEvent", function(_, event, arg1, arg2)
  if event == "CHAT_MSG_COMBAT_XP_GAIN" then
    local ok, err = pcall(LearnerFeed.OnXpGain, LearnerFeed, arg1)
    if not ok then ns.ReportError("Learner", err) end
  elseif event == "PLAYER_REGEN_DISABLED" then
    LearnerFeed:OnCombatStart()
  elseif event == "PLAYER_REGEN_ENABLED" then
    LearnerFeed:OnCombatEnd()
  elseif event == "PLAYER_DEAD" then
    if repeatedDeath() then return end
    if ns.Guide then safeInit("Guide", ns.Guide.Record, ns.Guide, "death") end
    safeInit("Learner", function() LearnerFeed:OnPlayerDead() end)
  elseif event == "QUEST_TURNED_IN" then
    if ns.Guide then safeInit("Guide", ns.Guide.Record, ns.Guide, "turnin", arg1) end
    safeInit("Learner", function() LearnerFeed:OnQuestTurnedIn(arg1, arg2) end)
  end
end)

local bootFrame = CreateFrame("Frame", "FLAI_BootstrapFrame")
bootFrame:RegisterEvent("ADDON_LOADED")
bootFrame:RegisterEvent("PLAYER_LOGIN")
bootFrame:RegisterEvent("PLAYER_LOGOUT")
pcall(bootFrame.RegisterEvent, bootFrame, "PLAYER_LEAVING_WORLD")
bootFrame:RegisterEvent("QUEST_LOG_UPDATE")
bootFrame:RegisterEvent("PLAYER_XP_UPDATE")
bootFrame:RegisterEvent("PLAYER_LEVEL_UP")
bootFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
bootFrame:RegisterEvent("TAXIMAP_OPENED")
bootFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
bootFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
-- QUEST_TURNED_IN and BANKFRAME_OPENED register without a forbidden-action popup on client 1.60.1 (confirmed in game
-- 2026-12-02); pcall stays so a client that does not know an event cannot break the load
pcall(bootFrame.RegisterEvent, bootFrame, "QUEST_TURNED_IN")
pcall(bootFrame.RegisterEvent, bootFrame, "BANKFRAME_OPENED")

bootFrame:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if issecretvalue and issecretvalue(arg1) then return end
    if arg1 == ADDON_NAME or arg1 == "ForeverLevelAI" then
      initSavedVars()
    end
  elseif event == "PLAYER_LOGIN" then
    safeInit("SavedVariables", initSavedVars)
    safeInit("Locale", ns.LoadLocale)
    initModule("Guide", ns.Guide, "Init")
    safeInit("Learner", function() LearnerFeed:Init() end)
    -- what trainers, merchants and the profession window show, for the profession route of the companion (read only)
    initModule("Trades", ns.Trades, "Init")

    if ns.Utilities then
      initModule("QuestSparkles", ns.Utilities.QuestSparkles, "Init")
      initModule("QuestDialogHelper", ns.Utilities.QuestDialogHelper, "Init")
      initModule("MonsterEmoteFix", ns.Utilities.MonsterEmoteFix, "Init")
    end

    if ns.UI then
      initModule("Nav", ns.UI.Nav, "InstallItemHooks")
      initModule("HUD", ns.UI.HUD, "Init")
      initModule("Arrow", ns.UI.Arrow, "Init")
      initModule("MapPins", ns.UI.MapPins, "Init")
      initModule("Shell", ns.UI.Shell, "Init")
      initModule("Minimap", ns.UI.MinimapButton, "Init")
    end

    if ns.Collect and ns.Collect.Snapshot and ns.Sync and ns.Sync.WriteSavedVariables then
      pcall(function()
        local snap = ns.Collect:Snapshot()
        ns.Sync:WriteSavedVariables(ForeverLevelAIDB, snap)
      end)
    end

    -- the first plan, after the debounce; a title the client sends later redraws the labels
    if ns.Names and ns.Names.OnUpdate and not Route.namesHooked then
      Route.namesHooked = true
      ns.Names.OnUpdate(function() Route:RefreshTitles() end)
    end
    Route.ready = true
    Route:MarkDirty()
  elseif event == "PLAYER_ENTERING_WORLD" then
    if ns.Collect then ns.Collect.beforeLeave = nil end
    if ns.UI then initModule("Minimap", ns.UI.MinimapButton, "Init") end
    initModule("Guide", ns.Guide, "Sample")
    -- the strategy the companion wrote for this character, once per send (in combat it waits for PLAYER_REGEN_ENABLED,
    -- which the Shell handles); later entries into the world find it already applied
    if ns.UI and ns.UI.Shell and ns.UI.Shell.ApplyCompanionStrategy and (not ns.V5 or ns.V5.Enabled("companion")) then
      safeInit("CompanionStrategy", function() ns.UI.Shell:ApplyCompanionStrategy() end)
    end
  elseif event == "PLAYER_LEAVING_WORLD" then
    initModule("Collect", ns.Collect, "BeforeLeaving")
  elseif event == "PLAYER_LOGOUT" then
    initModule("Guide", ns.Guide, "Sample")
    pcall(LearnerFeed.Save, LearnerFeed)
    if ns.Collect and ns.Collect.AtLogout and ns.Sync and ns.Sync.WriteSavedVariables then
      pcall(function()
        local snap = ns.Collect:AtLogout(Route.lastSnapshot)
        ns.Sync:WriteSavedVariables(ForeverLevelAIDB, snap)
      end)
    end
  elseif event == "BANKFRAME_OPENED" then
    -- the bank can only be read while it is open: keep its contents for the snapshot (3E Collect:RecordBank)
    if ns.Collect and ns.Collect.RecordBank then
      local ok, err = pcall(ns.Collect.RecordBank, ns.Collect)
      if not ok then ns.ReportError("Bank", err) end
    end
  elseif event == "TAXIMAP_OPENED" then
    -- the open taxi map is the authoritative list of discovered flight points: keep their ids
    if ns.Collect and ns.Collect.RecordTaxiMap then
      pcall(ns.Collect.RecordTaxiMap, ns.Collect)
    end
  elseif event == "PLAYER_REGEN_ENABLED" then
    if ns.UI then initModule("Minimap", ns.UI.MinimapButton, "Init") end
    -- the same-title chain parts that were not recomputed in combat are now (a name may have arrived meanwhile)
    if Route._partsStale then
      safeInit("Route", function() Route:RefreshTitles() end)
    end
    -- what was held back in combat is replanned now (debounced; nothing happens when nothing is dirty)
    Route:Schedule()
  elseif event == "PLAYER_LEVEL_UP" then
    if ns.Guide then safeInit("Guide", ns.Guide.Record, ns.Guide, "level", arg1) end
    if ns.UI and ns.UI.Shell then initModule("Shell", ns.UI.Shell, "InvalidateReadiness") end
    Route:MarkDirty()
  elseif event == "QUEST_LOG_UPDATE" or event == "PLAYER_XP_UPDATE" or event == "ZONE_CHANGED_NEW_AREA"
    or event == "QUEST_TURNED_IN" then
    if event == "PLAYER_XP_UPDATE" then initModule("Guide", ns.Guide, "Sample") end
    -- the Shell dungeon readiness report is built from the quest log and the completed quests
    if (event == "QUEST_LOG_UPDATE" or event == "QUEST_TURNED_IN") and ns.UI and ns.UI.Shell
      and ns.UI.Shell.InvalidateReadiness then
      ns.UI.Shell:InvalidateReadiness()
    end
    Route:MarkDirty(event == "PLAYER_XP_UPDATE")
  end
end)

_G.ForeverLevelAI = ns
