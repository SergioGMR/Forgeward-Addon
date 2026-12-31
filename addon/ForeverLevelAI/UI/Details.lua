-- Body of the shell's information pages. Only the visible buttons and text
-- are frames. Paging, refreshing names and changing section reuse them.
local _, ns = ...
ns.UI = ns.UI or {}
local Details = {}
ns.UI.Details = Details
local Book, PetBook, ClassBook = ns.UI.RecipeBook, ns.UI.PetBook, ns.UI.ClassBook

local labels = {
  SPELL_LABEL = { "DETAIL_ID_SPELL", "Spell #%s" },
  ITEM_LABEL = { "DETAIL_ID_ITEM", "Item #%s" },
  INDEX = { "VIEW_INDEX", "Catalogue" },
  RECORDED_AT = { "VIEW_RECORDED_AT", "Last recorded · %s" },
  OBJ_DONE = { "VIEW_OBJ_DONE", "Completed" },
  LEVEL_ETA = { "VIEW_LEVEL_ETA", "Estimated time to level · %s" },
  BACK_DETAIL = { "VIEW_BACK_DETAIL", "Back to details" },
  RAIDS = { "VIEW_RAIDS", "Raids" },
  RAID_NAME = { "VIEW_RAID_NAME", "Raid #%d" },
  STAT_BONUS = { "VIEW_STAT_BONUS", "Base %d · Modifier %s" },
  SPELL_MAX = { "VIEW_SPELL_MAX", "Highest damage bonus" },
  RUN_ONE = { "VIEW_RUN_ONE", "%d players · 1 boss" },
  SKILL_LAST = { "VIEW_SKILL_LAST", "1 point to the current cap" },
  FILTER = { "VIEW_FILTER", "Filter this list…" },
  NO_MATCH = { "VIEW_NO_MATCH", "No matches. Try a shorter name or clear the filter." },
  BOOK_HINT = { "VIEW_BOOK_HINT", "Click a recipe to open it in your profession. Click a column to sort." },
  RECIPE_LINK = { "VIEW_RECIPE_LINK", "Open" },
  BOOK_NUMBER = { "VIEW_BOOK_NUMBER", "%d recorded recipes" },
  BOOK_ONE = { "VIEW_BOOK_ONE", "1 recorded recipe" },
  PET_GUIDE = { "VIEW_PET_GUIDE", "Pet ability catalogue" },
  PET_VIEW = { "VIEW_PET_VIEW", "View catalogue" },
  PET_DESC = { "VIEW_PET_DESC", "Ranks, pet trainers and beasts that teach each ability." },
  PET_HAPPY = { "VIEW_PET_HAPPY", "Happy" },
  PET_CONTENT = { "VIEW_PET_CONTENT", "Content" },
  PET_UNHAPPY = { "VIEW_PET_UNHAPPY", "Unhappy" },
  RANGE_POWER = { "VIEW_RANGE_POWER", "Ranged attack power" },
  RANGE_CRIT = { "VIEW_RANGE_CRIT", "Ranged critical strike" },
  MELEE = { "VIEW_MELEE", "Melee · %s" },
  INLOG = { "VIEW_INLOG", "In log" },
  HANDIN = { "VIEW_HANDIN", "Ready to turn in" },
  GROUP = { "VIEW_GROUP", "Group content" },
  JOURNAL_COUNT = { "VIEW_JOURNAL_COUNT", "%d in log · %d ready to turn in" },
  CAT_SUFFIX = { "VIEW_CAT_SUFFIX", "Browse the loaded records. Search by name or #ID with Ctrl+K." },
  GROUP_HINT = { "VIEW_GROUP_HINT", "Group, dungeon and raid quests stay in your log." },
  QUEST_OPEN = { "VIEW_QUEST_OPEN", "View quest" },
  OBJ_COUNT = { "VIEW_OBJ_COUNT", "Objectives %d/%d" },
  OBJ_PENDING = { "VIEW_OBJ_PENDING", "In progress" },
  READY_LOG = { "VIEW_READY_LOG", "Ready to turn in" },
  NO_HANDIN = { "VIEW_NO_HANDIN", "No quests are ready to turn in yet." },
  NO_GROUP = { "VIEW_NO_GROUP", "No group quests in your log." },
  NO_INSTANCE = { "VIEW_NO_INSTANCE", "No dungeon or raid quests in your log." },
  INSTANCE_LOG = { "VIEW_INSTANCE_LOG", "Dungeon and raid quests from your log" },
  NEAR = { "VIEW_NEAR", "Near my level" },
  NEAR_LEVELS = { "VIEW_NEAR_LEVELS", "Recommended levels from %d to %d" },
  BROWSE_ALL = { "VIEW_BROWSE_ALL", "Dungeons" },
  RUN = { "VIEW_RUN", "%d players · %d bosses" },
  VIEW_RUN = { "VIEW_VIEW_RUN", "Preparation" },
  SAMPLE_NOTE = { "VIEW_SAMPLE_NOTE", "Sample data. Check the details in game before using them." },
  NO_NEAR = { "VIEW_NO_NEAR", "No dungeon records for this level range." },
  OPEN_LOG = { "VIEW_OPEN_LOG", "Current objectives and requirements" },
  LOG_ACTIVITY = { "VIEW_LOG_ACTIVITY", "Character activity" },
  ALL_EVENTS = { "VIEW_ALL_EVENTS", "Activity" },
  TURN_INS = { "VIEW_TURN_INS", "Turn-ins" },
  DECISIONS = { "VIEW_DECISIONS", "Route changes" },
  NO_EVENTS = { "VIEW_NO_EVENTS", "No events in this category yet." },
  SHEET = { "VIEW_SHEET", "Character" },
  LESSONS = { "VIEW_LESSONS", "Trainer" },
  COMPANION = { "VIEW_COMPANION", "Pet" },
  CHAR_STATS = { "VIEW_CHAR_STATS", "%s · Level %d" },
  MY_STATS = { "VIEW_MY_STATS", "Current attributes" },
  MAIN = { "VIEW_MAIN", "Attributes" },
  DAMAGE = { "VIEW_DAMAGE", "Offense" },
  RESIST = { "VIEW_RESIST", "Defense" },
  STRENGTH = { "VIEW_STRENGTH", "Strength" },
  AGILITY = { "VIEW_AGILITY", "Agility" },
  STAMINA = { "VIEW_STAMINA", "Stamina" },
  INTELLECT = { "VIEW_INTELLECT", "Intellect" },
  SPIRIT = { "VIEW_SPIRIT", "Spirit" },
  POWER = { "VIEW_POWER", "Melee attack power" },
  MAGIC = { "VIEW_MAGIC", "Spell power" },
  ARMOR = { "VIEW_ARMOR", "Armor" },
  CRIT = { "VIEW_CRIT", "Melee critical strike" },
  ACTIVE_PET = { "VIEW_ACTIVE_PET", "Active pet" },
  PET_NONE = { "VIEW_PET_NONE", "No active pet" },
  TRAINER_LIST = { "VIEW_TRAINER_LIST", "Training costs by level and rank" },
  NO_SKILL = { "VIEW_NO_SKILL", "No entries for this class." },
  MINE = { "VIEW_MINE", "My professions" },
  KNOWN = { "VIEW_KNOWN", "Recipe book" },
  PROF_LIST = { "VIEW_PROF_LIST", "Progress towards your current skill limits" },
  SKILL_LEFT = { "VIEW_SKILL_LEFT", "%d points to the current cap" },
  SKILL_FULL = { "VIEW_SKILL_FULL", "Current skill cap reached" },
  BOOK_KNOWN = { "VIEW_BOOK_KNOWN", "Recipes recorded for this character" },
  BOOK_EMPTY = { "VIEW_BOOK_EMPTY", "Open a crafting profession to record the recipes you know." },
  BOOK_SEEN = { "VIEW_BOOK_SEEN", "Recorded recipes" },
  BOOK_LINK = { "VIEW_BOOK_LINK", "View recipes" },
  BOOK_UPDATE = { "VIEW_BOOK_UPDATE", "Open your profession to update the list of known recipes." },
  MATERIALS = { "VIEW_MATERIALS", "Reagents per craft" },
  CRAFTS = { "VIEW_CRAFTS", "Recipes and materials" },
  GOLD = { "VIEW_GOLD", "Money on hand" },
  BAGS = { "VIEW_BAGS", "In bags" },
  GRAY = { "VIEW_GRAY", "Poor quality" },
  BOXES = { "VIEW_BOXES", "Crates" },
  CAMP = { "VIEW_CAMP", "Supply camp" },
  SELL_TOTAL = { "VIEW_SELL_TOTAL", "Vendor value · %s" },
  SELL_SOME = { "VIEW_SELL_SOME", "Known vendor value · %s" },
  SELL_HINT = { "VIEW_SELL_HINT", "Vendor prices for the quantities in your bags." },
  SELL_NONE = { "VIEW_SELL_NONE", "No sell price" },
  SELL_WAIT = { "VIEW_SELL_WAIT", "Price unavailable" },
  NO_GREY = { "VIEW_NO_GREY", "No poor-quality items with a known sell price." },
  UNITS = { "VIEW_UNITS", "Quantity · %d" },
  PER_UNIT = { "VIEW_PER_UNIT", "%s each" },
  RARE_ORDER = { "VIEW_RARE_ORDER", "Your zone first · Closest to level %d next" },
  RARE_SOURCE = { "VIEW_RARE_SOURCE", "Forever Guide · Possible spawn points. Current presence is unknown." },
  RARE_POINTS = { "VIEW_RARE_POINTS", "View points (%d)" },
  RARE_POSITION = { "VIEW_RARE_POSITION", "Point %d  ·  %.1f, %.1f" },
  RARE_POSSIBLE = { "VIEW_RARE_POSSIBLE", "Possible spawn" },
  RARE_HERE = { "VIEW_RARE_HERE", "Your zone" },
  TURNINS = { "HOME_TURNINS", "View turn-ins" },
  READY_COUNT = { "HOME_READY_COUNT", "%d ready to turn in" },
  RARE = { "VIEW_RARE", "Rare creatures" },
  LIBRARY = { "VIEW_LIBRARY", "Books" },
  REWARDS = { "VIEW_REWARDS", "Rewards" },
  RARE_RESPAWN = { "VIEW_RARE_RESPAWN", "%d–%d min" },
  RARE_ELITE = { "VIEW_RARE_ELITE", "Elite" },
  BOOKLIST = { "VIEW_BOOKLIST", "Library collection" },
  LOOT = { "VIEW_LOOT", "Quest rewards" },
  ALLIANCE = { "VIEW_ALLIANCE", "Alliance" },
  HORDE = { "VIEW_HORDE", "Horde" },
  NEUTRAL = { "VIEW_NEUTRAL", "Neutral" },
  NO_ROWS = { "VIEW_NO_ROWS", "No matching entries." },
  REQ_ONLY = { "VIEW_REQ_ONLY", "%d × item #%d · %d reputation · %d XP" },
  LOOT_SOURCE = { "VIEW_LOOT_SOURCE", "Quest #%d" },
  BAG_BLANK = { "VIEW_BAG_BLANK", "Your bags are empty." },
  RARE_TIMES = { "VIEW_RARE_TIMES", "Respawn times · Nearest to level %d first" },
  EMPTY = { "DETAIL_EMPTY", "No records for this character yet." },
  PREV = { "DETAIL_PREV", "Previous" },
  NEXT = { "DETAIL_NEXT", "Next" },
  PAGE = { "DETAIL_PAGE", "%d of %d" },
  SHOW = { "DETAIL_SHOW", "Details" },
  BACK = { "DETAIL_BACK", "Back to list" },
  PLACEHOLDER = { "DETAIL_PLACEHOLDER", "Sample data" },
  EXAMPLE = { "VIEW_EXAMPLE", "Sample" },
  LEVEL = { "DETAIL_LEVEL", "Level %s" },
  MAP = { "DETAIL_MAP", "Map %d" },
  READY = { "DETAIL_READY", "Ready" },
  PREP = { "DETAIL_PREP", "Preparation" },
  RANGE = { "DETAIL_RANGE", "Outside level range" },
  AVAIL = { "DETAIL_AVAIL", "%d in log · %d available · %d prerequisites" },
  ACCEPTED = { "DETAIL_ACCEPTED", "Accepted" },
  AVAILABLE = { "DETAIL_AVAILABLE", "Available" },
  REQUIRED = { "DETAIL_REQUIRED", "Prerequisite" },
  ONE_OF = { "DETAIL_ONE_OF", "Any prerequisite" },
  DONE = { "DETAIL_DONE", "Completed" },
  START = { "DETAIL_START", "Start" },
  END = { "DETAIL_END", "Turn in" },
  OBJECTIVE = { "DETAIL_OBJECTIVE", "Objective %d" },
  NOLOCATION = { "DETAIL_NOLOCATION", "No known location" },
  NAVIGATE = { "DETAIL_NAVIGATE", "Point arrow" },
  SLOT = { "DETAIL_SLOT", "Slot %d · item level %s" },
  GEAR = { "DETAIL_GEAR", "Item level %d · requires level %d" },
  SCORE = { "DETAIL_SCORE", "Weighted score %.1f · %s" },
  MATS = { "DETAIL_MATS", "Materials" },
  SKILL = { "DETAIL_SKILL", "%s · skill %d" },
  CRATE = { "DETAIL_CRATE", "%d/%d of item #%d · %d reputation · %d XP" },
  TRAINER = { "DETAIL_TRAINER", "Level %d · rank %d · %s" },
  RATE = { "DETAIL_RATE", "Session · %d XP in %d min" },
  TIME = { "HOME_TIME", "Session time" },
  SECONDS = { "FMT_ETA_S", "%d s" },
  GAINED = { "HOME_XP", "XP gained" },
  ACTUAL = { "HOME_RATE", "Actual XP/hr" },
  MEASURING = { "HOME_MEASURING", "Measuring…" },
  DEATHS = { "HOME_DEATHS", "Deaths" },
  VIEW_ROUTE = { "HOME_ROUTE", "View route" },
  VIEW_LOG = { "HOME_LOG", "View log" },
  VIEW_GEAR = { "HOME_GEAR", "View gear" },
  INBOX = { "HOME_INBOX", "Open inbox" },
  ADVICE = { "HOME_ADVICE", "%d suggestions in your inbox" },
  ONE_ADVICE = { "HOME_ONE_ADVICE", "1 suggestion in your inbox" },
  NO_ADVICE = { "HOME_NO_ADVICE", "No suggestions yet." },
  JOURNAL = { "HOME_JOURNAL", "Quest log" },
  WAIT_DATA = { "HOME_WAIT", "Waiting for character data." },
  NO_INBOX = { "SYNC_STATUS_UNLOADED", "Inbox not loaded · /flai sync" },
  NO_ROUTE = { "STEPS_EMPTY", "No route yet." },
  STEP = { "HUD_STEP_FALLBACK", "Step" },
  GAIN = { "DETAIL_GAIN", "%s XP/h · %d deaths" },
  WAIT = { "DETAIL_WAIT", "Measuring XP for the first minute · %d deaths" },
  PACE = { "DETAIL_PACE", "Observed kill times" },
  SAMPLES = { "DETAIL_SAMPLES", "%.1f s on average · %d samples" },
  UNDO = { "DETAIL_UNDO", "Restore" },
  AVOID = { "DETAIL_AVOID", "Avoid new quests" },
  AVOID_INFO = { "DETAIL_AVOID_INFO", "Avoid new offers in these zones. Quests in your log stay on the route." },
  AVOID_MAX = { "DETAIL_AVOID_MAX", "Zone limit reached. Restore a zone first." },
  CURRENT = { "DETAIL_CURRENT", "Current zone" },
  HISTORY = { "DETAIL_HISTORY", "Recent changes for this character" },
  HISTORY_EMPTY = { "DETAIL_HISTORY_EMPTY", "Your turn-ins, levels and route decisions will appear here." },
  EVENT_TURNIN = { "DETAIL_EVENT_TURNIN", "Quest turned in" },
  EVENT_LEVEL = { "DETAIL_EVENT_LEVEL", "Level reached" },
  EVENT_DEATH = { "DETAIL_EVENT_DEATH", "Death" },
  EVENT_SKIP = { "DETAIL_EVENT_SKIP", "Skipped this session" },
  EVENT_BLOCK = { "DETAIL_EVENT_BLOCK", "Quest skipped" },
  EVENT_WAIT = { "DETAIL_EVENT_WAIT", "Quest paused" },
  EVENT_RESUME = { "DETAIL_EVENT_RESUME", "Quest resumed automatically" },
  EVENT_UNBLOCK = { "DETAIL_EVENT_UNBLOCK", "Quest restored" },
  EVENT_ALL = { "DETAIL_EVENT_ALL", "All quests restored" },
  EVENT_AVOID = { "DETAIL_EVENT_AVOID", "Zone avoided" },
  EVENT_RESTORE = { "DETAIL_EVENT_RESTORE", "Zone restored" },
  SYNC = { "DETAIL_SYNC", "Coach suggestions" },
  ROUTE = { "DETAIL_ROUTE", "Next steps" },
  QUESTS = { "DETAIL_QUESTS", "Quest log · %d" },
  NOQUEST = { "DETAIL_NOQUEST", "No quests in your log." },
  MONEY = { "DETAIL_MONEY", "%dg %ds %dc" },
  PACK = { "DETAIL_PACK", "Bags · %s" },
  PLANNED = { "DETAIL_PLANNED", "Planned pace" },
  UNKNOWN = { "DETAIL_UNKNOWN", "No matching record in this compendium." },
  SEARCH_EMPTY = { "DETAIL_SEARCH_EMPTY", "Nothing found. Try a number with #, for example #335." },
  CLASSES = { "DETAIL_CLASSES", "Class quests" },
  EQUIPPED = { "DETAIL_EQUIPPED", "Equipped items" },
  READ_ADVICE = { "DETAIL_READ_ADVICE", "Read advice" },
  COACH_STEPS = { "DETAIL_COACH_STEPS", "View steps (%d)" },
  COACH_READ = { "DETAIL_COACH_READ", "Read step" },
  COACH_STEP = { "DETAIL_COACH_STEP", "Step %d of %d" },
  COACH_TO_STEPS = { "DETAIL_COACH_TO_STEPS", "Back to steps" },
  COACH_TO_STEP = { "DETAIL_COACH_TO_STEP", "Back to step" },
  COACH_BACK = { "DETAIL_COACH_BACK", "Back to advice" },
  COACH_ONE = { "DETAIL_COACH_ONE", "One step from the coach. Your route is unchanged." },
  COACH_ORDER = { "DETAIL_COACH_ORDER", "%d steps in the coach's order. Your route is unchanged." },
  COACH_EMPTY = { "DETAIL_COACH_EMPTY", "Paste advice with /flai import or reload to read the inbox." },
  POINTS = { "DETAIL_POINTS", "%s · %.1f, %.1f" },
  BOOK = { "DETAIL_BOOK", "Book #%d · %d XP" },
  GEAR_COMPARE = { "DETAIL_GEAR_COMPARE", "Compared with %s · %+.1f points" },
  XP = { "DETAIL_XP", "%d XP" },
}
local function detailText(key, ...)
  local pair = labels[key]
  if not pair then return "" end
  local template = (ns.L or {})[pair[1]] or pair[2]
  if select("#", ...) == 0 then return template end
  return string.format(template, ...)
end

local function list(value)
  return type(value) == "table" and value or {}
end

local function number(n)
  return ns.Sanitize.SafeNum(n, 0)
end

local function coin(n)
  n = number(n)
  local formatCoins = C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString or _G.GetCoinTextureString
  local ok, raw = ns.Sanitize.SafeCall(formatCoins, n, 13)
  local text = ok and ns.Sanitize.SafeStr(raw)
  if text and text ~= "" then return text end
  return detailText("MONEY", math.floor(n / 10000), math.floor(n / 100) % 100, n % 100)
end
Details.Coin = coin

local function name(kind, rec, id)
  if not ns.Names then return tostring(id or rec and rec.id or "?") end
  local text, resolved
  if rec and rec.template and not rec.synthetic then
    text = ns.Names.Label(kind, id or rec.id)
  else
    text, resolved = ns.Names.ForRecord(kind, rec, id, { noRequest = true })
  end
  -- Localize only the generated identifier. Never treat a sample id as a
  -- real item, or replace a resolved title that happens to end in a number.
  local suffix = not resolved and text:match("#(%d+)$")
  local template = suffix and (ns.L or {})["DETAIL_ID_" .. kind:upper()]
  return template and string.format(template, suffix) or text
end

local function sample(rec)
  return rec and (rec.synthetic or rec.template)
end

local function mapName(id)
  if ns.Names and ns.Names.MapName then return (ns.Names.MapName(id)) end
  return detailText("MAP", id)
end

local function location(pt, rec)
  if not (pt and pt.mapId and pt.x and pt.y) then return detailText("NOLOCATION") end
  local label = sample(rec) and detailText("MAP", pt.mapId) or mapName(pt.mapId)
  return detailText("POINTS", label, pt.x, pt.y)
end

local function sortedKeys(set)
  local ids = {}
  for id, enabled in pairs(set) do
    if type(id) == "number" and enabled == true then ids[#ids + 1] = id end
  end
  table.sort(ids)
  return ids
end

local Safe = ns.Sanitize
local function row(rows, title, detail, action, callback, rec)
  local note = tostring(detail or "")
  if sample(rec) then note = detailText("PLACEHOLDER") .. " · " .. note end
  local entry = { title = tostring(title or ""), detail = note, action = action, click = callback, example = sample(rec) }
  rows[#rows + 1] = entry
  return entry
end

-- Groups share row objects, never frames. Keep the selected view in the
-- existing navigation stack, not in SavedVariables or the route plan.
local function group(vm, id, key, rows, heading, hint, empty)
  vm.groups = vm.groups or {}
  local g = { id = id, label = detailText(key), entries = rows, heading = heading, hint = hint, empty = empty }
  vm.groups[#vm.groups + 1] = g
  return g
end

local function catalogue(vm, id, key, rows, heading)
  local examples = #rows > 0
  for _, item in ipairs(rows) do
    if not item.example then examples = false; break end
  end
  local g = group(vm, id, key, rows, heading, examples and detailText("SAMPLE_NOTE") or nil)
  g.example = examples
  return g
end

local function selectGroup(vm, kind)
  local default = vm.groups[1]
  for _, g in ipairs(vm.groups) do
    if kind == "view:" .. g.id then default = g; break end
    if #default.entries == 0 and #g.entries > 0 then default = g end
  end
  vm.group = default
  vm.summary = default.heading or default.label
  if #default.entries > 0 then return default.entries end
  return { { title = default.empty or detailText("NO_ROWS"), detail = "", empty = true } }
end

local function icon(file)
  return "Interface\\Icons\\" .. file
end

local function factionText(faction)
  if faction == "Alliance" then return detailText("ALLIANCE") end
  if faction == "Horde" then return detailText("HORDE") end
  if faction == "Neutral" then return detailText("NEUTRAL") end
end

local function profile(shell, section, kind, id)
  return function() shell:SelectSection(section, { cardKind = kind, cardId = id }) end
end

local function showPoint(shell, rows, title, pt, rec, goal)
  local point = list(pt)
  local valid = not sample(rec) and point.mapId and point.x and point.y and ns.UI.Arrow
  if ns.Journey and ns.V5.live and not ns.Journey.Point(point) then valid=false end
  local item = row(rows, title, location(pt, rec), valid and detailText("NAVIGATE"), valid and function()
    if ns.UI.Arrow:SetWaypointFromPoint(point, goal and goal.label or title) then
      shell:Hide()
    end
  end, rec)
  if valid and ns.Journey then ns.Journey.Link(shell, item, point, title, nil, goal) end
  return item
end

local function activityText(comp, id, rec, entry)
  local kind = ns.Engine.Episodes.QuestActivity(id, rec, comp, entry)
  if kind and kind ~= "pvp" then return ns.UI.HUD.OffRouteReasonText(kind) end
end

-- The client's log headings include instances and professions as well as
-- zones. Use them as labels only, never as coordinates or route inputs.
local function journalHeaders()
  local headers, heading = {}, nil
  local api = C_QuestLog
  if not (api and api.GetInfo) then return headers end
  local ok, count = Safe.SafeCall(api.GetNumQuestLogEntries)
  count = ok and number(count) or 0
  if count < 1 or count > 200 then return headers end
  for i = 1, count do
    local success, raw = Safe.SafeCall(api.GetInfo, i)
    local info = success and Safe.SafeTable(raw)
    if not info or Safe.IsSecret(info.isHeader) then
      heading = nil
    elseif Safe.SafeBool(info.isHeader) then
      heading = Safe.SafeStr(info.title)
    elseif heading and heading ~= "" then
      local id = Safe.SafeNum(info.questID) or Safe.SafeNum(info.questId)
      if id then headers[id] = heading end
    end
  end
  return headers
end

Details.JournalHeaders = journalHeaders

-- A character may have dropped the profession after accepting or turning
-- in the quest. Give the journal and the completed flag precedence in
-- search results and prerequisite links as well as on the quest card.
function Details.QuestSkill(id, snap)
  if not (ns.QuestSkills and ns.QuestSkills.Rule(id)) then return end
  snap = snap or ns.Route and ns.Route.lastSnapshot or {}
  for _, q in ipairs(list(snap.questLog)) do
    if q.questId == id then return { title = detailText("ACCEPTED"), allowed = true } end
  end
  local done = ns.Guide and ns.Guide.turnedIn and ns.Guide.turnedIn[id]
  if not done then
    for _, qid in ipairs(list(snap.completedQuests)) do
      if qid == id then done = true; break end
    end
  end
  if done then return { title = ns.L.CLASS_DELIVERED, delivered = true } end
  local title, allowed, line, note = ns.QuestSkills.Describe(id, snap.professions)
  if title then return { title = title, allowed = allowed, line = line, note = note } end
end

local function questRow(shell, rows, comp, id, label, rec, ready)
  if not id then return end
  local idx = comp and comp.GetQuestInfo and comp:GetQuestInfo(id)
  local q = rec or idx or { id = id }
  local lvl = q.questId and ns.Engine.Episodes.QuestLevel(idx, q) or q.level
  local level = ns.UI.Skin.QuestLevelText(lvl, q.minLevel)
  local info = (label or "#" .. id) .. (level and (" · " .. level) or "")
  local activity = activityText(comp, id, q, q)
  local real = not sample(q) and not sample(idx)
  local skill = real and not q.questId and Details.QuestSkill(id)
  if skill then info = skill.title .. " · " .. info end
  if activity then info = activity .. " · " .. info end
  if number(q.xp) > 0 then info = info .. " · " .. detailText("XP", q.xp) end
  local objectives, finished = Safe.SafeTable(q.objectives), 0
  if q.questId and objectives and #objectives > 0 and not ready then
    for _, obj in ipairs(objectives) do
      if Safe.SafeTable(obj) and Safe.SafeBool(obj.finished) then finished = finished + 1 end
    end
    info = info .. " · " .. detailText("OBJ_COUNT", finished, #objectives)
  end
  local item = row(rows, name("quest", q, id), info, detailText("QUEST_OPEN"), profile(shell, "chains", "quest", id), q)
  if real and (not skill or skill.allowed) then item.routeQuest = id end
  item.icon = icon(ready and "INV_Misc_Note_01" or activity and "INV_BannerPVP_02" or "INV_Scroll_03")
  if ready or skill and skill.delivered then item.tone = "successFg" end
  return item, activity
end

local function loggedQuest(shell, rows, comp, q, headers)
  local id = Safe.SafeNum(q.questId)
  if not id then return end
  local ready = ns.UI.HUD.LogReady(id, Safe.SafeBool(q.isComplete, false))
  local label = headers[id] or (not ready and detailText("ACCEPTED"))
  if ready then label = label and (label .. " · " .. detailText("READY_LOG")) or detailText("READY_LOG") end
  local item, activity = questRow(shell, rows, comp, id, label, q, ready)
  return item, activity, ready
end

local eventArt = { turnin = "INV_Misc_Note_01", level = "Spell_Holy_GreaterHeal", death = "INV_Misc_Bone_HumanSkull_01",
  block = "Spell_Shadow_SacrificialShield", unblock = "INV_Misc_Key_03", skip = "Ability_Rogue_Sprint",
  wait = "INV_Misc_PocketWatch_01", resume = "INV_Misc_Note_01",
  avoid = "INV_Misc_Map_01", restore = "INV_Misc_Map_01" }

local function history(rows, turns, changes)
  local now = time and time() or 0
  for _, e in ipairs(ns.Guide:History()) do
    local text = detailText("EVENT_" .. string.upper(e.kind))
    local id = e.id
    if e.kind == "avoid" or e.kind == "restore" then
      text = text .. " · " .. mapName(id)
    elseif e.kind == "level" then
      text = detailText("LEVEL", id)
    elseif id then
      text = text .. " · " .. name("quest", { id = id })
    elseif e.kind == "unblock" then
      text = detailText("EVENT_ALL")
    end
    local item = row(rows, text, ns.UI.Skin.RelativeTime((now - e.at) / 60))
    -- Several events can share the same relative minute. Preserve every
    -- original event and distinguish them by their local time.
    local ok, clock = Safe.SafeCall(_G.date, now - e.at >= 86400 and "%Y-%m-%d  %H:%M" or "%H:%M:%S", e.at)
    if ok then item.value = Safe.SafeStr(clock) end
    item.icon = icon(eventArt[e.kind] or "INV_Misc_Book_07")
    if e.kind == "turnin" or e.kind == "level" then item.tone = "successFg"
    elseif e.kind == "death" then item.tone = "negative" end
    if turns and e.kind == "turnin" then turns[#turns + 1] = item end
    if changes and e.kind ~= "turnin" and e.kind ~= "level" and e.kind ~= "death" then changes[#changes + 1] = item end
  end
end

local function avoidance(shell, rows)
  local current = ns.Guide:CurrentZone()
  local zones = ns.Guide:Zones()
  local function addMap(id, label)
    row(rows, mapName(id), label, zones[id] and detailText("UNDO") or detailText("AVOID"), function()
      if ns.Guide:ToggleZone(id) then
        shell:RefreshRoute()
      else
        shell.contentBody:SetText(detailText("AVOID_MAX"))
      end
    end)
  end
  if current then addMap(current, detailText("CURRENT")) end
  for _, id in ipairs(sortedKeys(zones)) do
    if id ~= current then addMap(id, detailText("EVENT_AVOID")) end
  end
  local waiting = ns.RouteBlock.Waiting() or {}
  for _, id in ipairs(sortedKeys(ns.RouteBlock.Get() or {})) do
    local reason = waiting[id] and ns.L.QUEST_WAIT_STATE or ns.L.QUEST_EXCLUDED or detailText("EVENT_BLOCK")
    row(rows, name("quest", { id = id }), reason .. " · #" .. id, detailText("UNDO"), function()
      if ns.RouteBlock.Remove(id) > 0 then ns.Route:MarkDirty() end
      shell:RefreshRoute()
    end)
  end
end

local function chronicle(vm, rows)
  local turns, changes = {}, {}
  vm.session = ns.Guide:Session()
  local stats = list(vm.learnerStats)
  local hud = ns.UI.HUD
  if number(hud._xph) > 0 then
    local forecast = row(rows, detailText("PLANNED"), detailText("LEVEL_ETA", hud.FormatDuration(hud._eta)))
    forecast.icon = ns.UI.Icons.Path("Compass")
    forecast.value = hud.FormatXpPerHour(hud._xph) .. " " .. ((ns.L or {}).HUD_XP_HR or "XP/hr")
  end
  if number(stats.sampleCount) > 0 then
    row(rows, detailText("PACE"), detailText("SAMPLES", number(stats.avgKillSeconds), stats.sampleCount)).icon = icon("INV_Misc_PocketWatch_01")
  end
  history(rows, turns, changes)
  group(vm, "activity", "ALL_EVENTS", rows, detailText("LOG_ACTIVITY"), nil, detailText("HISTORY_EMPTY")).hideCount = true
  group(vm, "turnin", "TURN_INS", turns, detailText("TURN_INS"), nil, detailText("NO_EVENTS"))
  group(vm, "changes", "DECISIONS", changes, detailText("DECISIONS"), nil, detailText("NO_EVENTS"))
end

local function elapsedTime(seconds)
  if seconds < 60 then return detailText("SECONDS", seconds) end
  -- ETA rounds to the nearest minute. Elapsed time counts full minutes.
  return ns.UI.HUD.FormatDuration(math.floor(seconds / 60) * 60)
end

local function dashboard(shell, rows, vm, snap)
  local hud = ns.UI.HUD
  vm.session = ns.Guide:Session()
  row(rows, detailText("TIME"), elapsedTime(vm.session.seconds))

  local step = list(ns.Route and ns.Route.steps)[1]
  local kind = step and hud.StepKind(step)
  local heading = step and hud.CurrentStepLabel(kind) or ns.UI.Skin.Upper(detailText("ROUTE"))
  vm.stepInfo = step and hud.StepSubtitle(step, kind, vm.character.level) or ""
  local title = step and (step.title or step.label or detailText("STEP")) or detailText("NO_ROUTE")
  row(rows, heading, title, detailText("VIEW_ROUTE"), function()
    shell._routeTab = "steps"
    shell:SelectSection("route")
  end)
  -- A missing snapshot during login is different from empty bags or a
  -- cleared quest log. A plan refresh replaces these temporary labels.
  local log = ns.Sanitize.SafeTable(snap.questLog)
  local ready, first = 0, nil
  for _, q in ipairs(log or {}) do
    local id = Safe.SafeTable(q) and Safe.SafeNum(q.questId)
    if id and hud.LogReady(id, Safe.SafeBool(q.isComplete, false)) then
      ready, first = ready + 1, first or q
    end
  end
  first = first or (log and Safe.SafeTable(log[1]))
  local journal = log and detailText("QUESTS", #log) or detailText("JOURNAL")
  if ready > 0 then journal = journal .. "  ·  |cff9fe7a5" .. detailText("READY_COUNT", ready) .. "|r" end
  local quest = first and (Safe.SafeStr(first.title) or name("quest", first, first.questId))
  row(rows, journal, quest or detailText(log and "NOQUEST" or "WAIT_DATA"),
    detailText(ready > 0 and "TURNINS" or "VIEW_LOG"), profile(shell, "chains", ready > 0 and "view:turnin" or nil))
  local gear, money = ns.Sanitize.SafeTable(snap.equippedGear), ns.Sanitize.SafeNum(snap.copper)
  local equipped = detailText("EQUIPPED") .. (gear and (" · " .. #gear) or "")
  row(rows, equipped, money and detailText("PACK", coin(money)) or detailText("WAIT_DATA"), detailText("VIEW_GEAR"), profile(shell, "gear"))
  local status = shell:GetSyncStatus()
  local count = status.recommendations
  local advice = status.notLoaded and detailText("NO_INBOX") or count == 0 and detailText("NO_ADVICE")
    or count == 1 and detailText("ONE_ADVICE") or detailText("ADVICE", count)
  row(rows, detailText("SYNC"), advice, detailText("INBOX"), profile(shell, "coach"))
end

-- Only enrich real class objectives with names already known locally.
-- A hunter taming objective may be encoded as "kill", so keep the game's
-- own objective verb when logged and never invent one from its type.
local function classTarget(rec, objective)
  if sample(rec) or number(rec.classMask) <= 0 then return end
  local id = objective and number(objective.targetId) or number(rec.enderNpcId)
  if id <= 0 then return end
  if not objective or objective.type == "kill" or objective.type == "talk" then
    return ns.Names.LocalNpc(id)
  end
  if objective.type == "collect" then
    local item, ready = ns.Names.ItemName(id, { noRequest = true })
    if ready then return item end
  end
end

local function chains(shell, rows, vm, comp, snap, selected)
  if selected then
    local rec = comp and comp.GetQuest and comp:GetQuest(selected)
    local logged
    for _, q in ipairs(list(snap.questLog)) do
      if q.questId == selected then logged = q; break end
    end
    local activity = activityText(comp, selected, rec, logged)
    local fields = {}
    if activity then fields[#fields + 1] = activity end
    local complete = logged and ns.UI.HUD.LogReady(selected, Safe.SafeBool(logged.isComplete, false))
    if logged then
      fields[#fields + 1] = journalHeaders()[selected]
      fields[#fields + 1] = detailText(complete and "READY_LOG" or "ACCEPTED")
    end
    if rec then
      fields[#fields + 1] = ns.UI.Skin.QuestLevelText(ns.Engine.Episodes.QuestLevel(rec, logged), rec.minLevel)
      if number(rec.xp) > 0 then fields[#fields + 1] = detailText("XP", number(rec.xp)) end
    else
      fields[#fields + 1] = detailText("UNKNOWN")
    end
    fields[#fields + 1] = "#" .. selected
    vm.summary = detailText("OPEN_LOG")
    local head = row(rows, name("quest", logged or rec or { id = selected }, selected), table.concat(fields, " · "), nil, nil, rec)
    local locked = false
    local skill = not logged and not sample(rec) and Details.QuestSkill(selected, snap)
    if skill and skill.delivered then
      head.detail, head.tone, locked = skill.title .. " · " .. head.detail, "successFg", true
    elseif skill then
      local gate = row(rows, skill.title, skill.note or detailText("REQUIRED"))
      gate.icon = skill.line and ns.UI.Icons.Profession(skill.line) or icon("INV_Misc_PocketWatch_01")
      gate.tone = skill.allowed and "successFg" or "negative"
      locked = not skill.allowed
      local level = Safe.SafeNum(snap.level) or Safe.SafeNum(vm.character and vm.character.level)
      if level and rec and level < number(rec.minLevel) then
        local low = row(rows, string.format(ns.L.QUEST_LEVEL_REQUIRED, rec.minLevel), detailText("REQUIRED"))
        low.tone, locked = "negative", true
      end
    end
    if not locked and not sample(rec) and (logged or rec) then head.routeQuest = selected end
    head.icon = icon(complete and "INV_Misc_Note_01" or "INV_Scroll_03")
    if complete then head.tone = "successFg" end
    -- Prefer the actual log's objective names and progress. Keep coordinates
    -- separate, since the compendium can use a different objective order.
    local objectives = logged and Safe.SafeTable(logged.objectives) or {}
    for i, raw in ipairs(objectives) do
      local obj = Safe.SafeTable(raw) or {}
      local text = Safe.SafeStr(obj.text, "")
      local done = Safe.SafeBool(obj.finished)
      local have, need = number(obj.fulfilled), number(obj.required)
      if need > 0 then text = ns.UI.HUD.ObjectiveLabel(text) end
      local line = row(rows, text ~= "" and text or detailText("OBJECTIVE", i), detailText(done and "OBJ_DONE" or "OBJ_PENDING"))
      line.value = need > 0 and string.format("%d / %d", have, need) or nil
      line.tone = done and "successFg" or "text"
      line.icon = icon(done and "INV_Misc_Note_01" or "INV_Misc_Note_06")
    end
    if not rec then return end
    for _, pid in ipairs(list(rec.prereqAll)) do questRow(shell, rows, comp, pid, detailText("REQUIRED")) end
    for _, pid in ipairs(list(rec.prereqAny)) do questRow(shell, rows, comp, pid, detailText("ONE_OF")) end
    -- Class quests share the reversible guide used by beasts and trainers.
    -- Keep the journal's usual link behaviour for other quests.
    local classQuest = not sample(rec) and number(rec.classMask) > 0
    local function questPoint(title, pt, actor, phase, index)
      -- Blocked quests remain reference cards, without a pickup or a waypoint.
      if locked then return row(rows, title, location(pt, rec), nil, nil, rec) end
      local arrow = ns.UI.Arrow
      local goal
      if ns.Journey and ns.V5.live and not sample(rec) and pt then
        goal = ns.Journey.QuestGoal(rec, head.title, phase, index, phase ~= "objective" and pt or nil)
        if goal then
          pt = goal
          if (not logged and phase=="start") or (complete and phase=="end")
            or (logged and not complete and phase=="objective") then title="› "..title end
        end
      end
      if not classQuest or not (arrow and arrow.GuideRow) then
        return showPoint(shell, rows, title, pt, rec, goal)
      end
      local point = ns.Geo and ns.Geo.ResolvePoint(pt) or pt
      local caption = title .. (actor and (" · " .. actor) or "")
      local item = row(rows, caption, location(point, rec), nil, nil, rec)
      local label = actor and caption or (title .. " · " .. head.title)
      item.questGoal=goal
      arrow:GuideRow(shell, item, point, label, (ns.L or {}).NAV_QUEST or "Class quest")
    end
    local point, starterName
    if not logged then
      if classQuest and ClassBook then point, starterName = ClassBook.QuestStart(rec, snap) end
      point = point or list(rec.starterCoords)[1]
      if point then questPoint(detailText("START"), point, starterName, "start") end
    end
    for i, obj in ipairs(list(rec.objectives)) do
      local pt = list(obj.coords)[1]
      if pt or #objectives == 0 then
        local count = number(obj.count)
        local title = detailText("OBJECTIVE", i) .. (count > 0 and " ×" .. count or "")
        questPoint(title, pt, classTarget(rec, obj), "objective", i)
      end
    end
    point = list(rec.enderCoords)[1]
    if point then questPoint(detailText("END"), point, classTarget(rec), "end") end
    return
  end
  local seen, ready, parties, library, headers = {}, {}, {}, {}, journalHeaders()
  for _, q in ipairs(list(snap.questLog)) do
    local item, activity, complete = loggedQuest(shell, rows, comp, q, headers)
    if item then seen[q.questId] = true end
    if complete then ready[#ready + 1] = item end
    if activity then parties[#parties + 1] = item end
  end
  for _, q in ipairs(list(vm.quests)) do
    if not seen[q.id] then questRow(shell, library, comp, q.id, nil, q) end
  end
  local summary = detailText("JOURNAL_COUNT", #rows, #ready)
  group(vm, "journal", "INLOG", rows, summary, nil, detailText("NOQUEST"))
  group(vm, "turnin", "HANDIN", ready, summary, nil, detailText("NO_HANDIN"))
  group(vm, "party", "GROUP", parties, detailText("GROUP_HINT"), nil, detailText("NO_GROUP"))
  group(vm, "other", "INDEX", library, detailText("INDEX"), detailText("CAT_SUFFIX"))
end

local function dungeon(shell, rows, vm, comp, snap, kind, selected)
  local pilot = ns.Catalog and ns.Catalog.zulFarrak
  local function bossName(id)
    return ns.Names.LocalNpc(id, true) or (id == 7267 and ns.L.PRICE_BOSS) or ns.Names.Label("npc",id)
  end
  if pilot and kind == "zulFarrak" then
    vm.summary = "Zul'Farrak"
    for _,npc in ipairs(pilot.bosses) do
      row(rows, bossName(npc), ns.L.PRICE_PILOT .. " · " .. #pilot.loot[npc],
        detailText("SHOW"), profile(shell,"dungeons","bossLoot",npc))
    end
    local entry = row(rows, vm.summary, location(pilot.entrance))
    entry.guideKey = "dungeon:209"
    ns.UI.Arrow:GuideRow(shell,entry,pilot.entrance,vm.summary,detailText("VIEW_RUN"))
    local entrance = table.remove(rows)
    table.insert(rows,2,entrance)
    return
  end
  local npc = tonumber(selected)
  local source = kind=="bossLoot" and ns.Engine.InstanceGuide.ForBoss(npc)
  if source then
    local advisor, review = ns.Engine.GearAdvisor, ns.Engine.GearReview
    local data = advisor.Review(ns.Collect:Inventory(), comp)
    review.Prepare(data)
    local spec = data.profile
    vm.summary = bossName(npc) .. " · " .. (spec and ns.UI.Gear.ProfileName(spec) or "?")
    for _,id in ipairs(source.loot[npc]) do
      local option, reason = advisor.DungeonOption(data, id, npc, source.area)
      local title = ns.Names.ItemName(id)
      local note, action, click
      if option then
        local old = option.old
        note = ns.L["PRICE_"..option.verdict:upper()] or "?"
        if option.delta and option.verdict ~= "inspect" then note = note .. string.format(" %+.1f",option.delta) end
        if old then note = note .. " · " .. (old.name or tostring(old.id)) end
        if review.CanSave(option) then
          action = review.Saved(data,option) and ns.L.PRICE_REMOVE or ns.L.PRICE_WISH
          click = function()
            if review.Toggle(data,option) then shell:RefreshRoute() end
          end
        end
      else note = ns.L["PRICE_"..reason] end
      local entry = row(rows, title or ("#"..id),note,action,click)
      entry.itemId, entry.icon = id, ns.Crafting.Icon(id)
    end
    return
  end
  local sources = Safe.SafeTable(_G.ForeverLevelAI_CompendiumData) or {}
  local raidIndex = Safe.SafeTable(sources.Raids) or Safe.SafeTable(sources.raids) or {}
  local function instanceName(d)
    if raidIndex[d.id] == d and sample(d) then return detailText("RAID_NAME", d.id) end
    return name("dungeon", d)
  end
  local r = vm.selectedReadiness
  if r then
    local d = comp:GetDungeon(vm.selectedDungeonId)
    local label = r.readyToRun and detailText("READY") or (r.inLevelRange and detailText("PREP") or detailText("RANGE"))
    vm.summary = sample(d) and detailText("SAMPLE_NOTE") or detailText("VIEW_RUN")
    row(rows, instanceName(d) .. (sample(d) and "" or " · " .. label), detailText("AVAIL", #r.activeQuests, #r.availableQuests, #r.missingPrereqs), nil, nil, d)
    if d.entranceCoords then showPoint(shell, rows, instanceName(d), d.entranceCoords, d) end
    for _, category in ipairs({ {r.missingPrereqs, "REQUIRED"}, {r.availableQuests, "AVAILABLE"}, {r.activeQuests, "ACCEPTED"}, {r.completedQuests, "DONE"} }) do
      for _, id in ipairs(category[1]) do questRow(shell, rows, comp, id, detailText(category[2])) end
    end
    return
  end
  -- Put the player's accepted instances before the sample catalogue.
  local headers = journalHeaders()
  for _, q in ipairs(list(snap.questLog)) do
    local kind = ns.Engine.Episodes.QuestActivity(q.questId, q, comp, q)
    if kind == "dungeon" or kind == "raid" then
      loggedQuest(shell, rows, comp, q, headers)
    end
  end
  local near, nearby, all, raids = {}, {}, {}, {}
  for _, ready in ipairs(list(vm.readiness)) do near[ready.dungeonId] = ready end
  for _, d in ipairs(list(vm.dungeons)) do
    local ready = near[d.id]
    local low, high = tostring(d.minLevel or "?"), tostring(d.maxLevel or "?")
    local info = detailText("LEVEL", low == high and low or low .. "–" .. high)
    if d.partySize and d.bossCount then
      local bosses = d.bossCount == 1 and detailText("RUN_ONE", d.partySize) or detailText("RUN", d.partySize, d.bossCount)
      info = info .. " · " .. bosses
    end
    if ready and not sample(d) then info = info .. " · " .. detailText(ready.readyToRun and "READY" or "PREP") end
    local bucket = raidIndex[d.id] == d and raids or all
    local entry = row(bucket, instanceName(d), info, detailText("VIEW_RUN"), profile(shell, "dungeons", "dungeon", d.id), d)
    entry.legacyPilot = pilot and d.id == 15 and d.instanceMapId == pilot.instance
    entry.icon = icon("INV_Misc_Key_03")
    entry.value = d.estimatedDurationMin and ns.UI.HUD.FormatDuration(d.estimatedDurationMin * 60)
    if ready and not entry.legacyPilot then nearby[#nearby + 1] = entry end
  end
  if pilot then
    local link = profile(shell,"dungeons","zulFarrak",pilot.instance)
    local entry = {title="Zul'Farrak",detail=ns.L.PRICE_PILOT,action=detailText("SHOW"),click=link}
    table.insert(all,1,entry)
    for i=#all,2,-1 do
      if all[i].example and all[i].legacyPilot then table.remove(all,i) end
    end
    -- Its own record has no dungeon level: the required levels of its sourced loot are the real range.
    local low, high
    for _,ids in pairs(pilot.loot) do
      for _,id in ipairs(ids) do
        local source = ns.GearSourcesByID and ns.GearSourcesByID[id]
        local required = source and source.required
        if required and required > 0 then
          low, high = math.min(low or required, required), math.max(high or required, required)
        end
      end
    end
    local window = vm.readinessWindow
    if low and low <= window.maxLevel and high >= window.minLevel then table.insert(nearby,1,entry) end
  end
  group(vm, "journal", "INLOG", rows, detailText("INSTANCE_LOG"), nil, detailText("NO_INSTANCE"))
  local window = vm.readinessWindow
  local levels = detailText("NEAR_LEVELS", math.max(1, window.minLevel), window.maxLevel)
  catalogue(vm, "near", "NEAR", nearby, levels).empty = detailText("NO_NEAR")
  catalogue(vm, "all", "BROWSE_ALL", all, detailText("BROWSE_ALL"))
  if #raids > 0 then catalogue(vm, "raids", "RAIDS", raids, detailText("RAIDS")) end
end

local slots = { head=1, neck=2, shoulder=3, shirt=4, chest=5, waist=6, legs=7, feet=8, wrist=9,
  hands=10, finger=11, trinket=13, back=15, mainhand=16, twohand=16, onehand=16, offhand=17,
  shield=17, ranged=18, relic=18, tabard=19 }

local function gear(shell, rows, vm, comp, snap, selected)
  local item = vm.selectedItem
  if item then
    row(rows, name("item", item), detailText("GEAR", number(item.itemLevel), number(item.requiredLevel)), nil, nil, item)
    local profiles = ns.Engine and ns.Engine.GearProfiles
    local spec = not sample(item) and profiles and profiles.For(snap)
    if spec then
      local slot = slots[item.slot]
      local score = profiles.Score(item, spec, slot)
      row(rows, detailText("SCORE", score, ns.UI.Gear.ProfileName(spec)), item.slot, nil, nil, spec)
      for _, eq in ipairs(list(snap.equippedGear)) do
        if slot and (eq.slotId == slot or ((slot == 11 or slot == 13 or item.slot == "onehand") and eq.slotId == slot + 1)) then
          local old = comp:GetItem(eq.itemId)
          if old and not sample(old) then
            local delta = profiles.Score(item, spec, eq.slotId) - profiles.Score(old, spec, eq.slotId)
            row(rows, detailText("GEAR_COMPARE", name("item", old), delta), detailText("SLOT", eq.slotId, old.itemLevel or "?"))
          end
        end
      end
    end
    return
  end
  if selected then
    row(rows, name("item", { id = selected }), detailText("UNKNOWN"))
    return
  end
  local seen = {}
  for _, eq in ipairs(vm.recentOnly and {} or list(snap.equippedGear)) do
    seen[eq.itemId] = true
    row(rows, name("item", eq, eq.itemId), detailText("SLOT", eq.slotId, eq.itemLevel or "?"), detailText("SHOW"), profile(shell, "gear", "item", eq.itemId))
  end
  for _, recent in ipairs(list(vm.recentItems)) do
    local id = recent.id or recent.itemId
    if id and not seen[id] then
      row(rows, name("item", recent, id), "#" .. id, detailText("SHOW"), profile(shell, "gear", "item", id))
    end
  end
end

-- Core totals come from the last player snapshot.
local attributeRows = {
  { "strength", "STRENGTH", "MAIN", "Ability_GolemThunderClap" },
  { "agility", "AGILITY", "MAIN", "Ability_Rogue_Sprint" },
  { "stamina", "STAMINA", "MAIN", "Spell_Nature_UnyeildingStamina" },
  { "intellect", "INTELLECT", "MAIN", "Spell_Holy_MagicalSentry" },
  { "spirit", "SPIRIT", "MAIN", "Spell_Holy_DivineSpirit" },
  { "attackPower", "POWER", "DAMAGE", "Ability_MeleeDamage" },
  { "spellPower", "MAGIC", "DAMAGE", "Spell_Arcane_Arcane01" },
  { "critChance", "CRIT", "DAMAGE", "Ability_CriticalStrike" },
  { "armor", "ARMOR", "RESIST", "INV_Shield_06" },
}

-- If the live base and total refer to the displayed reading, show the
-- modifier separately. Mixed readings could imply a change that never occurred.
local function baseValue(i, value)
  local ok, raw, effective = Safe.SafeCall(_G.UnitStat, "player", i)
  local base = ok and Safe.SafeNum(raw)
  if not base or Safe.SafeNum(effective) ~= value then return end
  if base == value then return "" end
  return detailText("STAT_BONUS", base, string.format("%+d", value - base))
end

local function rangedValue(stat)
  if stat == "attackPower" then
    local ok, a, b, c = Safe.SafeCall(_G.UnitRangedAttackPower, "player")
    if ok and Safe.SafeNum(a) and Safe.SafeNum(b) and Safe.SafeNum(c) then
      return detailText("RANGE_POWER"), tostring(number(a) + number(b) + number(c)), icon("Ability_Marksmanship")
    end
  elseif stat == "critChance" then
    local ok, raw = Safe.SafeCall(_G.GetRangedCritChance)
    local crit = ok and Safe.SafeNum(raw)
    if crit then return detailText("RANGE_CRIT"), string.format("%.1f%%", crit), icon("Ability_Hunter_SniperShot") end
  end
end

local function classes(shell, rows, vm, comp, snap, kind, selected)
  if not vm.classSlug then row(rows, detailText("UNKNOWN")) return end
  if kind == "classtrainers" and ClassBook then
    ClassBook.Locations(shell, rows, vm, snap)
    return
  end
  local hunter = vm.classSlug == "hunter"
  local pet = ns.PetTraining and ns.PetTraining.Pet(snap.petState) or Safe.SafeTable(snap.petState) or {}
  if PetBook and hunter and (kind == "petguide" or kind == "petspell" or kind == "petteachers") then
    PetBook.Details(shell, rows, vm, ns.PetTraining.Inspect(pet, true), kind, selected)
    return
  end
  local stats, quests, training, pets = Safe.SafeTable(snap.stats) or {}, {}, {}, {}
  local canRead = not (InCombatLockdown and InCombatLockdown())
  local positions = { 0, 0 }
  for i, stat in ipairs(attributeRows) do
    local n = Safe.SafeNum(stats[stat[1]])
    if n and (stat[1] ~= "spellPower" or n > 0) then
      local desc = canRead and i <= 5 and baseValue(i, n)
      if stat[1] == "spellPower" then desc = detailText("SPELL_MAX") end
      local item = row(rows, detailText(stat[2]), desc or detailText(stat[3]))
      item.icon = icon(stat[4])
      item.value = stat[1] == "critChance" and string.format("%.1f%%", n) or tostring(n)
      if canRead and vm.classSlug == "hunter" then
        local title, value, art = rangedValue(stat[1])
        if title then
          item.detail = detailText("MELEE", item.value)
          item.title, item.value, item.icon = title, value, art
        end
      end
      local col = i <= 5 and 1 or 2
      positions[col] = positions[col] + 1
      item.column, item.slot = col, positions[col]
    end
  end
  local active = Safe.SafeBool(pet.hasPet)
  local petHeader, petAbout, passives
  if active then
    local about = Safe.SafeStr(pet.family) or detailText("ACTIVE_PET")
    local mood = ({ "PET_UNHAPPY", "PET_CONTENT", "PET_HAPPY" })[Safe.SafeNum(pet.happiness)]
    if mood then about = about .. " · " .. detailText(mood) end
    local lvl = Safe.SafeNum(pet.level)
    local title = Safe.SafeStr(pet.name) or detailText("ACTIVE_PET")
    if hunter and PetBook then
      petHeader, petAbout, passives = title .. (lvl and " · " .. detailText("LEVEL", lvl) or ""), about, {}
    else
      local item = row(pets, title, about)
      item.icon, item.portrait = icon("Ability_Hunter_BeastCall"), true
      item.value = lvl and detailText("LEVEL", lvl)
    end
    if PetBook and (kind == "view:pet" or #rows == 0) then
      PetBook.Known(shell, pets, ns.PetTraining.Inspect(pet, hunter), passives)
    end
  elseif hunter and PetBook then
    local guide = row(pets, detailText("PET_GUIDE"), detailText("PET_DESC"), detailText("PET_VIEW"),
      profile(shell, "classes", "petguide", "petguide"))
    guide.icon = icon("INV_Misc_Book_07")
  end
  local title = detailText("CHAR_STATS", vm.className, vm.playerLevel)
  if #rows > 0 then
    local sheet = group(vm, "stats", "SHEET", rows, title, detailText("MY_STATS"))
    sheet.hideCount = true
    sheet.grid = positions[1] > 0 and positions[2] > 0
  end
  -- Keep the tab in the same position while travelling or dismissing a pet.
  if active or (vm.classSlug == "hunter" and #rows > 0) then
    local g = group(vm, "pet", "COMPANION", pets, detailText(active and "ACTIVE_PET" or "PET_NONE"),
      nil, detailText("NO_SKILL"))
    g.hideCount = true
    if petHeader then PetBook.Attach(shell, g, petHeader, petAbout, pets, passives) end
  end
  local q = group(vm, "quest", "CLASSES", quests, title, nil, detailText("NO_SKILL"))
  local t = group(vm, "trainer", "LESSONS", training, detailText("TRAINER_LIST"), nil, detailText("NO_SKILL"))
  if ClassBook then ClassBook.Fill(shell, vm, snap, q, t, kind, coin, #rows == 0 and not active) end
  if not active and vm.classSlug == "hunter" and #rows == 0 then
    group(vm, "pet", "COMPANION", pets, detailText("PET_NONE"), nil, detailText("NO_SKILL")).hideCount = true
  end
end

local recordedBooks = ns.Trades.RecordedBooks

local function skillRows(shell, vm, snap, selected, book, scans)
  local skills, learned = {}, {}
  for _, raw in ipairs(Safe.SafeTable(snap.professions) or {}) do
    local skill = Safe.SafeTable(raw) or {}
    local line, label = Safe.SafeNum(skill.skillLineId), Safe.SafeStr(skill.name)
    local rank, max = Safe.SafeNum(skill.rank), Safe.SafeNum(skill.maxRank)
    if label and label ~= "" and rank and rank >= 0 and max and max > 0 then
      local art = ns.UI.Icons.Profession(line)
      local spells = scans[line] and scans[line].spells or {}
      local left = math.max(0, max - rank)
      local title = left == 1 and detailText("SKILL_LAST") or left > 0 and detailText("SKILL_LEFT", left) or detailText("SKILL_FULL")
      local recorded = #spells == 1 and detailText("BOOK_ONE") or detailText("BOOK_NUMBER", #spells)
      if #spells > 0 then title = title .. " · " .. recorded end
      local item = row(skills, label, title, #spells > 0 and detailText("BOOK_LINK"),
        #spells > 0 and profile(shell, "professions", "book", line))
      item.icon, item.value, item.fraction = art, string.format("%d / %d", rank, max), math.min(1, rank / max)
      if not selected or line == selected then
        if selected then
          local ok, rawTime = Safe.SafeCall(_G.GetServerTime or _G.time)
          local now = ok and Safe.SafeNum(rawTime)
          local seen = scans[line] and Safe.SafeNum(scans[line].seen)
          local age = seen and seen > 0 and now and seen <= now and ns.UI.Skin.RelativeTime((now - seen) / 60)
          local updated = age and (" · " .. detailText("RECORDED_AT", age)) or ""
          vm.summary = label .. " · " .. recorded .. updated .. "\n" .. detailText("BOOK_HINT")
          vm.recipeBook = true
        end
        for _, spell in ipairs(spells) do
          -- Resolve names on the current page only. These IDs come from
          -- Trades, never from unverified example recipes.
          local entry = row(learned, detailText("SPELL_LABEL", tostring(spell)), selected and "" or label)
          entry.spell, entry.icon = spell, art
          entry.line, entry.rank, entry.cap, entry.known = line, rank, max, true
        end
      end
    end
  end
  if selected then
    for _, item in ipairs(learned) do book[#book + 1] = item end
    return
  end
  local hint = #learned == 0 and detailText("BOOK_EMPTY") or detailText("BOOK_UPDATE")
  group(vm, "mine", "MINE", skills, detailText("PROF_LIST"), hint, detailText("EMPTY"))
  group(vm, "learned", "KNOWN", learned, detailText("BOOK_KNOWN"), #learned > 0 and detailText("BOOK_HINT") or hint, detailText("NO_ROWS"))
end

local function professions(shell, rows, vm, selected, snap, kind)
  if kind == "catalogue" and Book then
    Book.Catalogue(shell, rows, vm, snap, selected, recordedBooks())
    return
  end
  if not selected or kind == "book" then
    local scans = recordedBooks()
    skillRows(shell, vm, snap, selected, rows, scans)
    if selected then return end
    if Book then
      local heading, hint = Book.Catalogue(shell, rows, vm, snap, nil, scans)
      group(vm, "index", "INDEX", rows, heading, hint)
      return
    end
  end
  -- Older search results may explicitly open an individual compendium
  -- record. They stay labelled and never enter the real recipe catalogue.
  for _, r in ipairs(vm.recipes) do
    if not selected or selected == r.id then
      local profession = r.profession or "?"
      local key = "PROF_" .. profession:upper():gsub(" ", "_")
      local skill = detailText("SKILL", (ns.L or {})[key] or profession, number(r.requiredSkill))
      -- Names attached to a recipe belong to it, not to all its reagents.
      local item = { synthetic = r.synthetic, template = r.template }
      -- Enchantments can have reagents but no item to display.
      local title = name("recipe", r)
      if number(r.createsItemId) > 0 then
        title = title .. " · " .. name("item", item, r.createsItemId)
      end
      if sample(r) then title, skill = skill, title end
      local itemRow = row(rows, title, skill,
        not selected and detailText("MATS"), not selected and profile(shell, "professions", "recipe", r.id), r)
      itemRow.icon = icon("INV_Scroll_05")
      if selected then
        vm.summary = detailText("MATERIALS")
        for _, reagent in ipairs(list(r.reagents)) do
          row(rows, name("item", item, reagent.itemId), "× " .. number(reagent.count), nil, nil, r)
        end
      end
    end
  end
  if not selected then
    catalogue(vm, "index", "INDEX", rows, detailText("CRAFTS"))
  end
end

-- Count only items in the current snapshot. Vendor amounts are read
-- from the client for bag links, without opening a service or an auction.
local function bagRows(vm, snap)
  local stacks, byRef = {}, {}
  for _, raw in ipairs(Safe.SafeTable(snap.bags) or {}) do
    local entry = Safe.SafeTable(raw) or {}
    local id, qty = Safe.SafeNum(entry.itemId), number(entry.count)
    if id and id > 0 and qty > 0 then
      local link = Safe.SafeStr(entry.itemLink)
      local ref = link and link ~= "" and link or id
      if not byRef[ref] then
        local stack = { ref = ref, id = id, count = 0 }
        stacks[#stacks + 1], byRef[ref] = stack, stack
      end
      byRef[ref].count = byRef[ref].count + qty
    end
  end
  local api = C_Item and C_Item.GetItemInfo or _G.GetItemInfo
  -- Individual copies can carry different unique links. Merge copies
  -- only when their identity, displayed name, quality and price match.
  local buckets, merged = {}, {}
  for _, stack in ipairs(stacks) do
    local ok, rawName, _, rawQuality, _, _, _, _, _, _, rawIcon, rawSell = Safe.SafeCall(api, stack.ref)
    local label = ok and Safe.SafeStr(rawName) or nil
    local price = ok and Safe.SafeNum(rawSell) or nil
    local quality = ok and Safe.SafeNum(rawQuality) or nil
    local key = table.concat({ stack.id, quality or "?", price or "?", label or "" }, ":")
    local group = buckets[key]
    if group then
      group.count = group.count + stack.count
    else
      stack.price, stack.quality, stack.label = price, quality, label
      stack.icon = ok and Safe.SafeNum(rawIcon) or icon("INV_Misc_Bag_08")
      buckets[key] = stack
      merged[#merged + 1] = stack
    end
  end
  local items, poor, total, grey, missing = {}, {}, 0, 0, 0
  local market = ns.Crafting.Market()
  for _, stack in ipairs(merged) do
    local price = stack.price
    local desc = detailText("UNITS", stack.count)
    if price and price > 0 and stack.count > 1 then
      desc = desc .. " · " .. detailText("PER_UNIT", coin(price))
    elseif not price then
      missing = missing + 1
    end
    local quote = ns.UI.UnitPrice(market(stack.id))
    if quote then desc = desc.."\n"..ns.L.PRICE_REPLACE.." "..quote end
    local item = row(items, stack.label or detailText("ITEM_LABEL", tostring(stack.id)), desc)
    item.twoLines = quote ~= nil
    item.icon, item.bagRef, item.quality = stack.icon, stack.ref, stack.quality
    item.amount = price and math.max(0, price) * stack.count or 0
    item.value = item.amount > 0 and coin(item.amount) or detailText(price and "SELL_NONE" or "SELL_WAIT")
    item.tone = item.amount > 0 and "value" or "muted"
    item.poor = stack.quality == 0 and item.amount > 0
    total = total + item.amount
  end
  table.sort(items, function(a, b)
    if a.amount ~= b.amount then return a.amount > b.amount end
    return a.title < b.title
  end)
  for _, item in ipairs(items) do
    if item.poor then poor[#poor + 1], grey = item, grey + item.amount end
  end
  local cash = Safe.SafeNum(snap.copper)
  local heading = cash and (detailText("GOLD") .. " · " .. coin(cash)) or detailText("WAIT_DATA")
  local function value(amount)
    if #items == 0 or missing == #items then return detailText("SELL_WAIT") end
    return detailText(missing > 0 and "SELL_SOME" or "SELL_TOTAL", coin(amount))
  end
  local bags = group(vm, "bags", "BAGS", items, heading, value(total), detailText("BAG_BLANK"))
  bags.shortcut = {label=ns.L.PRICE_TITLE, click=ns.UI.OpenPrices}
  group(vm, "poor", "GRAY", poor, value(grey), detailText("SELL_HINT"), detailText("NO_GREY"))
end

local function crates(shell, rows, vm, snap, selected)
  if not selected then bagRows(vm, snap) end
  local have = {}
  for _, raw in ipairs(Safe.SafeTable(snap.bags) or {}) do
    local stack = Safe.SafeTable(raw) or {}
    local id = Safe.SafeNum(stack.itemId)
    if id then have[id] = (have[id] or 0) + number(stack.count) end
  end
  local market = ns.Crafting.Market()
  local camp = ns.SupplyCamps and ns.SupplyCamps[snap.faction]
  if not selected and camp then
    for i,pt in ipairs(camp) do
      local role = ns.L["CAMP_ROLE_"..i]
      local label = ns.Names.LocalNpc(pt.npcId,true) or ns.Names.Label("npc",pt.npcId)
      local entry = row(rows, label .. " · " .. role, location(pt))
      entry.guideKey = "supply:" .. pt.npcId
      ns.UI.Arrow:GuideRow(shell,entry,pt,label,role)
    end
  end
  for _, c in ipairs(vm.crates) do
    if c.alternatives and not sample(c) and (not selected or selected == c.id)
      and (c.turnInFaction == "Neutral" or c.turnInFaction == snap.faction) then
      local options, best = ns.Engine.ProfessionSolver:CrateOptions(c, have, function(id) return market(id).buy end)
      for _, option in ipairs(options) do
        local parts = {}
        for _, mat in ipairs(option.materials) do
          parts[#parts+1] = mat.need .. "/" .. mat.count .. " " .. ns.Names.ItemName(mat.id)
        end
        local entry = row(rows, name("crate",c,c.itemId) .. " #" .. option.index, table.concat(parts, " · "))
        entry.value = option.cost and coin(option.cost) or ns.L.CRATE_INCOMPLETE
        if option == best then entry.tone = "successFg" end
      end
    elseif not c.alternatives and (not selected or selected == c.id) then
      local qty, id = number(c.requiredCount), number(c.requiredItemId)
      local rep, xp = number(c.reputationReward), number(c.xpReward)
      local contents = sample(c) and detailText("REQ_ONLY", qty, id, rep, xp)
        or detailText("CRATE", have[id] or 0, qty, id, rep, xp)
      local faction = factionText(c.turnInFaction)
      local title = name("crate", c, c.itemId) .. (faction and " · " .. faction or "")
      local item = row(rows, title, contents, nil, nil, c)
      item.icon, item.value = icon("INV_Crate_01"), coin(c.copperReward)
    end
  end
  if not selected then
    local key = camp and #vm.crates == 0 and "CAMP" or "BOXES"
    catalogue(vm, "crates", key, rows, detailText(key))
  else vm.summary = detailText("BOXES") end
end

local function collectibles(shell, rows, vm, comp, selected, kind, snap)
  local book = ns.UI.RareBook
  if kind == "rareSpawns" and selected then
    vm.summary = detailText("RARE_POSSIBLE")
    if book then book.Fill(shell, rows, vm, selected, snap, detailText) end
    return
  end
  local loot, books = {}, {}
  if not selected then
    questRow(shell, loot, comp, 82208, nil, vm.q82208)
    for _, item in ipairs(vm.q82208Rewards) do
      row(loot, name("item", item), detailText("LOOT_SOURCE", 82208) .. " · " .. (vm.libraryVerified and ns.L.LIBRARY_ONE or ns.L.LIBRARY_CHECK), detailText("SHOW"), profile(shell, "gear", "item", item.id), item)
    end
  end
  -- Keep real compendium records and links from search distinct from guide IDs.
  local useGuide = book and not selected
  for _, r in ipairs(vm.rares) do
    if not sample(r) then useGuide = false; break end
  end
  local guide = useGuide and book.Fill(shell, rows, vm, nil, snap, detailText)
  for _, r in ipairs(vm.rares) do
    if not guide and (not selected or (kind == "rare" and selected == r.id)) then
      local title = name("npc", r, r.npcId) .. " · " .. detailText("LEVEL", r.level or "?")
      if r.isElite then title = title .. " · " .. detailText("RARE_ELITE") end
      local entry = showPoint(shell, rows, title, list(r.coords)[1], r)
      entry.level, entry.npcId = Safe.SafeNum(r.level), number(r.npcId)
      entry.icon = icon(r.isElite and "INV_Misc_MonsterHead_01" or "Ability_Hunter_SniperShot")
      if not sample(r) and r.respawnMinMinutes and r.respawnMaxMinutes then
        entry.value = detailText("RARE_RESPAWN", r.respawnMinMinutes, r.respawnMaxMinutes)
      end
    end
  end
  local held, total, delivered = {}, 0, 0
  for _, stack in ipairs(list(snap.bags)) do
    local id = Safe.SafeNum(list(stack).itemId)
    if id and number(stack.count) > 0 then held[id] = true end
  end
  for _, b in ipairs(vm.books) do
    if b.questId and b.itemId and not sample(b) and (not selected or (kind == "book" and selected == b.id)) then
      local status = ns.LibraryStatus(b,held)
      total = total + 1
      if status == "LIBRARY_DONE" then delivered = delivered + 1 end
      local title = ns.Names.QuestTitle(b.questId)
      local note = ns.L[status] .. " · #" .. b.itemId
      local entry = row(selected and rows or books, title, note, not selected and detailText("SHOW"),
        not selected and profile(shell,"collectibles","book",b.id))
      entry.icon, entry.itemId = icon("INV_Misc_Book_09"), b.itemId
      if selected then
        vm.summary = title .. " · " .. ns.L[status]
        row(rows, ns.Names.ItemName(b.itemId), detailText("NOLOCATION"))
        local desk = ns.Catalog.librarians[snap.faction]
        if desk and status ~= "LIBRARY_DONE" then
          local label = ns.L.LIBRARY_DESK
          local target = row(rows, label, location(desk))
          target.guideKey = "library:" .. desk.npcId
          ns.UI.Arrow:GuideRow(shell,target,desk,label,label)
        end
      end
    elseif not selected or (kind == "book" and selected == b.id) then
      local entry = showPoint(shell, selected and rows or books, detailText("BOOK", number(b.id), number(b.xpReward)), b.coords, b)
      entry.icon, entry.value = icon("INV_Misc_Book_09"), factionText(b.faction)
      if selected and not sample(b) then
        for _,pt in ipairs(b.additionalLocations or {}) do showPoint(shell,rows,entry.title,pt,b) end
      end
    end
  end
  if not selected then
    -- Sort the visible rows only. Never change the compendium or route order.
    table.sort(rows, function(a, b)
      if a.here ~= b.here then return a.here end
      local left = a.level and math.abs(a.level - vm.playerLevel) or math.huge
      local right = b.level and math.abs(b.level - vm.playerLevel) or math.huge
      if left ~= right then return left < right end
      if a.level ~= b.level then return a.level < b.level end
      return a.npcId < b.npcId
    end)
    if guide then
      local sources = vm.externalRares and "Polestar + Forever Guide" or "Polestar"
      group(vm, "rare", "RARE", rows, detailText("RARE_ORDER", vm.playerLevel), vm.localRares and sources .. " · " .. detailText("RARE_POSSIBLE") or detailText("RARE_SOURCE"))
    else
      local category = catalogue(vm, "rare", "RARE", rows, detailText("RARE_TIMES", vm.playerLevel))
      if category.example then category.heading = detailText("RARE") .. " · " .. detailText("PLACEHOLDER") end
    end
    catalogue(vm, "books", "LIBRARY", books, total > 0 and string.format(ns.L.LIBRARY_PROGRESS,delivered,total) or detailText("BOOKLIST"))
    catalogue(vm, "loot", "REWARDS", loot, detailText("LOOT"))
  end
end

-- Only consume the post-firewall text. The complete answer stays in the reader.
-- The optional index is a second view in source order, never a planner input.
local function plainLabel(text)
  return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|H[^|]*|h%[([^|]-)%]|h", "%1")
    :gsub("|r", ""):gsub("%*%*", ""):gsub("~~", ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function guideSteps(text)
  local steps, current, heading = {}, nil, nil
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    local chapter = line:match("^#+%s+(.+)")
    local marker, body = line:match("^(%d+[.)])%s+(.+)")
    if not marker then
      body = line:match("^[-*+]%s+(.+)") or line:match("^•%s+(.+)")
      if body then marker = "•" end
    end
    if chapter then
      current, heading = nil, plainLabel(chapter)
    elseif body then
      local position, rest = body:match("^(%d+)%.?%s+·%s+(.+)")
      if position then marker, body = position .. ".", rest end
      local title, note = body:match("^(.-)%s+—%s+(.+)")
      if not title then title, note = body:match("^(.-)%s+·%s+(.+)") end
      if not title then title, note = body:match("^(%*%*.-%*%*):%s+(.+)") end
      if not title then title, note = body:match("^(.-%(#%d+%)):%s+(.+)") end
      if not title then title, note = body:match("^(.-)%s+%-%s+(.+)") end
      current = {
        marker = marker, title = plainLabel(title or body), lines = note and { plainLabel(note) } or {},
        heading = heading, quest = tonumber(body:match("|Hquest:(%d+)")),
        item = body:find("|Hitem:", 1, true) ~= nil,
      }
      steps[#steps + 1] = current
    elseif current and line:match("^%s+%S") then
      current.lines[#current.lines + 1] = plainLabel(line)
    elseif line ~= "" then
      current = nil
    end
  end
  return steps
end

local function titleKey(text)
  local key = ns.UI.Skin.Upper((text:gsub("^%[[ xX]%]%s*", ""):gsub("%s+", " "):gsub("%s+$", "")))
  -- A group tag is metadata, not part of the journal title.
  for _, tag in ipairs({ "MAZMORRA", "DUNGEON", "GRUPO", "GROUP", "BANDA", "RAID" }) do
    key = key:gsub("^%[" .. tag .. "%]%s*", ""):gsub("%s*%(" .. tag .. "%)$", "")
  end
  return key
end

-- Resolve only explicit quest references, or an exact unique journal title.
-- An unknown ID, an item or a conflicting known title stays ordinary advice.
local function guideQuest(step, comp, journal, titles)
  if step.item then return end
  local title = step.title
  local id = step.quest or tonumber(title:match("%(#(%d+)%)") or title:match("^#(%d+)%f[%D]"))
  if not id then return titles[titleKey(title)] or nil end
  if id <= 0 or id > 2147483647 then return end
  local entry = journal[id]
  local info = comp and comp.GetQuestInfo and comp:GetQuestInfo(id)
  if not entry and (not info or info.synthetic) then return end
  if not step.quest then
    local known = entry and entry.title
    if not known and ns.Names then
      local cached, loaded = ns.Names.QuestTitle(id, { noRequest = true })
      if loaded then known = cached end
    end
    local label = titleKey(title:gsub("%(#%d+%)", ""):gsub("^#%d+%s*", ""))
    if known and known ~= "" and label ~= "" and label ~= titleKey(known) then return end
  end
  return id
end

local function stepRows(shell, rows, steps, comp, snap)
  local journal, titles, done = {}, {}, {}
  for _, q in ipairs(list(snap.questLog)) do
    if q.questId then
      journal[q.questId] = q
      if q.title and q.title ~= "" then
        local key = titleKey(q.title)
        if titles[key] == nil then titles[key] = q.questId else titles[key] = false end
      end
    end
  end
  for _, id in ipairs(list(snap.completedQuests)) do done[id] = true end
  for _, step in ipairs(steps) do
    local id = guideQuest(step, comp, journal, titles)
    local notes, action, open = {}
    if id then
      local entry = journal[id]
      local activity = activityText(comp, id, nil, entry)
      if activity then notes[#notes + 1] = activity end
      if done[id] or entry then notes[#notes + 1] = detailText(done[id] and "DONE" or "ACCEPTED") end
      action, open = detailText("SHOW") .. " #" .. id, profile(shell, "chains", "quest", id)
    end
    local context = table.concat(notes, " · ")
    for _, line in ipairs(step.lines) do notes[#notes + 1] = line:gsub("^[-*+]%s+", "") end
    if step.heading then notes[#notes + 1] = step.heading end
    row(rows, step.marker .. " " .. step.title, table.concat(notes, " · "), action, open)
    local item = rows[#rows]
    item.context, item.chapter, item.lines = context, step.heading, step.lines
  end
end

local function coach(shell, rows, vm, selected, kind, comp, snap, stepIndex)
  -- Card 0 is the last reading copy pasted this session. Keep inbox indices
  -- stable so /flai and the minimap still refer to the correct saved card.
  for i = vm.paste and 0 or 1, #vm.cards do
    local card = i == 0 and vm.paste or vm.cards[i]
    if selected == i then
      vm.advice = card
      local steps = guideSteps(card.renderedText)
      if (kind == "steps" or kind == "step") and #steps > 0 then
        if kind == "step" and steps[stepIndex] then
          vm.stepIndex = stepIndex
          vm.summary = detailText("COACH_STEP", stepIndex, #steps)
        else
          vm.stepList = true
          vm.summary = #steps == 1 and detailText("COACH_ONE") or detailText("COACH_ORDER", #steps)
        end
        stepRows(shell, rows, steps, comp, snap)
      else
        vm.reader, vm.stepCount = card, #steps
      end
      return
    elseif not selected then
      local heading = card.renderedText:match("^#+%s+([^\n]+)")
      local preview = card.renderedText:gsub("^#+%s+[^\n]+\n", ""):gsub("%s+", " ")
      local title = heading and plainLabel(heading) or card.title
      if heading and (card.proposedWeightDelta or i == 0) then title = card.title .. " · " .. title end
      row(rows, title, plainLabel(preview), detailText("READ_ADVICE"), profile(shell, "coach", "recommendation", i))
    end
  end
end

-- Each navigation entry owns its filter. This also keeps Back from resetting
-- a player's choice when they inspect a rank, a teacher or a recipe.
local function visibleRows(vm, rows)
  local option = vm.option or (vm.group and vm.group.option)
  if not option then return rows end
  vm.option = option
  local entry = ns.UI.Nav and ns.UI.Nav:Current()
  option.checked = entry and entry.showCovered
  if option.checked == nil then option.checked = option.initial or false end
  if option.checked then return rows end
  local visible = {}
  for _, item in ipairs(rows) do
    if not item.covered then visible[#visible + 1] = item end
  end
  if #visible == 0 then visible[1] = { title = option.empty, detail = "", empty = true } end
  return visible
end

function Details.Rows(shell, vm, comp, params)
  local rows, section = {}, vm.section
  local selected, kind = params and params.cardId, params and params.cardKind
  local snap = ns.Sanitize.SafeTable(ns.Route and ns.Route.lastSnapshot) or {}
  if section == "route" then
    if shell._routeTab == "avoid" then
      vm.summary = detailText("AVOID_INFO")
      avoidance(shell, rows)
    elseif shell._routeTab == "history" then
      vm.summary = detailText("HISTORY")
      history(rows)
    else
      return
    end
  elseif section == "dashboard" then
    dashboard(shell, rows, vm, snap)
  elseif section == "chronicle" then
    chronicle(vm, rows)
  elseif section == "chains" then
    chains(shell, rows, vm, comp, snap, selected)
  elseif section == "gear" then
    if vm.gear then return end
    gear(shell, rows, vm, comp, snap, selected)
  elseif section == "dungeons" then
    dungeon(shell, rows, vm, comp, snap, kind, selected)
  elseif section == "classes" then
    classes(shell, rows, vm, comp, snap, kind, selected)
  elseif section == "professions" then
    professions(shell, rows, vm, selected, snap, kind)
  elseif section == "economy" then
    crates(shell, rows, vm, snap, selected)
  elseif section == "collectibles" then
    collectibles(shell, rows, vm, comp, selected, kind, snap)
  elseif section == "coach" then
    coach(shell, rows, vm, selected, kind, comp, snap, params and params.stepIndex)
  elseif section == "search" then
    for i, hit in ipairs(shell._omniboxResults) do
      local activity = hit.kind == "quest" and activityText(comp, hit.id, hit.record)
      row(rows, hit.name, (activity and (activity .. " · ") or "") .. (hit.subtitle or hit.kind), detailText("SHOW"), function() shell:SelectOmniboxResult(i) end, hit.record)
    end
  end
  vm.rich = not vm.reader and not vm.gear and section ~= "dashboard" and section ~= "coach"
  if vm.groups then rows = selectGroup(vm, kind) end
  rows = visibleRows(vm, rows)
  if #rows == 0 and not vm.reader then
    local why = selected and "UNKNOWN" or section == "coach" and "COACH_EMPTY" or section == "search" and "SEARCH_EMPTY"
      or (section == "route" and shell._routeTab == "history") and "HISTORY_EMPTY" or "EMPTY"
    row(rows, detailText(why))
  end
  vm.detailId, vm.rows = vm.recentOnly and "recent" or selected, rows
end

local ROW_H, MAX_ROWS, COACH_ROWS = 52, 9, 7

local function singleLine(frame, w, size, kind, color, y)
  local label = ns.UI.Skin.Text(frame, size, kind, color)
  label:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, y)
  label:SetWidth(w)
  label:SetHeight(size + 5)
  label:SetWordWrap(false)
  return label
end

local function setShown(frame, visible)
  if visible then frame:Show() else frame:Hide() end
end

local function paintSession(frame, stats)
  local values = frame.values
  local function value(index, text)
    if values[index]:GetText() ~= text then values[index]:SetText(text) end
  end
  value(1, elapsedTime(stats.seconds))
  value(2, tostring(stats.xp))
  value(3, stats.xpPerHour and ns.UI.HUD.FormatXpPerHour(stats.xpPerHour) or detailText("MEASURING"))
  value(4, tostring(stats.deaths))
end

local function surface(parent, x, y, w, h, key)
  local t = parent:CreateTexture(nil, "BACKGROUND")
  t:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  t:SetSize(w, h)
  ns.UI.Skin.PaintTexture(t, key)
  return t
end
local function label(parent, x, y, w, size, weight, color, lines)
  local fs = ns.UI.Skin.Text(parent, size, weight, color)
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  fs:SetSize(w, (size + 5) * (lines or 1))
  fs:SetJustifyV("TOP")
  fs:SetWordWrap(lines ~= nil)
  if lines and fs.SetMaxLines then fs:SetMaxLines(lines) end
  return fs
end

local function buildSession(session, width)
  local Skin = ns.UI.Skin
  session.values = {}
  -- The session keeps running while the player reads the dashboard. Only
  -- touch its four labels, and only while this panel is visible.
  local elapsed = 0
  session:SetScript("OnUpdate", function(self, dt)
    elapsed = elapsed + dt
    if elapsed < 1 then return end
    elapsed = 0
    paintSession(self, ns.Guide:Session())
  end)
  local column = math.floor(width / 4)
  for i, key in ipairs({ "TIME", "GAINED", "ACTUAL", "DEATHS" }) do
    local x = (i - 1) * column
    if i > 1 then surface(session, x, 18, 1, 48, "borderStrong") end
    local title = label(session, x + 8, 15, column - 16, 10, "semibold", "label")
    title:SetJustifyH("CENTER")
    title:SetText(Skin.Upper(detailText(key)))
    local value = label(session, x + 8, 38, column - 16, 17, "semibold", "value")
    value:SetJustifyH("CENTER")
    session.values[i] = value
    if i == 1 then session.title, session.subtitle = title, value end
  end
end

-- The dashboard has a fixed composition. Its frames are created once,
-- separate from the paged lists and the scrollable coach reader.
local function buildHome(card, width)
  local Skin, Icons = ns.UI.Skin, ns.UI.Icons
  local home = CreateFrame("Frame", nil, card)
  home:SetSize(width, 520)
  home:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -58)
  home.frames = {}
  local function block(index, top, height)
    local frame = CreateFrame("Frame", nil, home)
    frame:SetPoint("TOPLEFT", home, "TOPLEFT", 0, -top)
    frame:SetSize(width, height)
    home.frames[index] = frame
    return frame
  end
  local route = block(2, 0, 144)
  surface(route, 0, 0, width, 144, "sunken")
  local stripe = route:CreateTexture(nil, "BORDER")
  stripe:SetPoint("TOPLEFT", route, "TOPLEFT", 0, 0)
  stripe:SetSize(3, 144)
  Skin.PaintTexture(stripe, "accent")
  local compass = route:CreateTexture(nil, "ARTWORK")
  route.compass=compass
  compass:SetTexture(Icons.Path("Compass"))
  compass:SetSize(56, 56)
  compass:SetPoint("LEFT", route, "LEFT", 20, 0)
  route.title = label(route, 94, 19, width - 260, 11, "bold", "accent")
  route.subtitle = label(route, 94, 42, width - 260, 19, "bold", "value", 2)
  route.meta = label(route, 94, 96, width - 260, 12, "regular", "text", 2)
  route.action = Skin.Button(route, "", 132, 34, "accent")
  route.action:SetPoint("RIGHT", route, "RIGHT", -18, 0)

  local session = block(1, 158, 88)
  buildSession(session, width)

  for i, key in ipairs({ "chains", "gear", "coach" }) do
    local frame = block(i + 2, 250 + (i - 1) * 90, 90)
    surface(frame, 0, 0, width, 1, "borderStrong")
    local icon = frame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(30, 30)
    icon:SetPoint("LEFT", frame, "LEFT", 20, 0)
    local fallback = Skin.Text(frame, 14, "bold", "label")
    fallback:SetPoint("CENTER", icon, "CENTER", 0, 0)
    Icons.ApplySection(icon, fallback, key)
    frame.title = label(frame, 68, 23, width - 240, 14, "semibold", "value")
    frame.subtitle = label(frame, 68, 47, width - 240, 12, "regular", "text")
    frame.action = Skin.Button(frame, "", 132, 30, "secondary")
    frame.action:SetPoint("RIGHT", frame, "RIGHT", -18, 0)
  end
  home:Hide()
  return home
end

local function paintHome(home, vm)
  local session, route = home.frames[1], home.frames[2]
  paintSession(session, vm.session)
  for i = 2, #home.frames do
    local frame, item = home.frames[i], vm.rows[i]
    frame.title:SetText(item.title)
    frame.subtitle:SetText(item.detail)
    frame.action:SetText(item.action)
    frame.action:SetScript("OnClick", item.click)
  end
  route.meta:SetText(vm.stepInfo)
  -- Centre the whole text group against the compass and the route button.
  route.subtitle:SetHeight(48)
  local height = route.subtitle:GetStringHeight() > 26 and 48 or 24
  route.subtitle:SetHeight(height)
  local meta = vm.stepInfo ~= "" and (route.meta:GetStringHeight() > 17 and 34 or 17) or 0
  local top = math.floor((route:GetHeight() - 23 - height - (meta > 0 and meta + 8 or 0)) / 2)
  route.title:ClearAllPoints()
  route.title:SetPoint("TOPLEFT", route, "TOPLEFT", 94, -top)
  route.subtitle:ClearAllPoints()
  route.subtitle:SetPoint("TOPLEFT", route, "TOPLEFT", 94, -top - 23)
  route.meta:ClearAllPoints()
  route.meta:SetPoint("TOPLEFT", route, "TOPLEFT", 94, -top - 23 - height - 8)
  setShown(route.meta, meta > 0)
end

local function textColor(font, key)
  local c = ns.UI.Skin.Color(key)
  font:SetTextColor(c[1], c[2], c[3], c[4] or 1)
end

local function tabState(btn)
  textColor(btn.label, btn.active and "accent" or btn.hover and "value" or "text")
  setShown(btn.underline, btn.active)
  setShown(btn.fill, btn.active or btn.hover)
end

local function buildGroups(shell, panel, card, width)
  local toolbar = CreateFrame("Frame", nil, card)
  toolbar:SetSize(width, 108)
  toolbar:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -10)
  toolbar.buttons = {}
  surface(toolbar, 0, 32, width, 1, "borderStrong")
  for i = 1, 4 do
    local btn = CreateFrame("Button", nil, toolbar)
    btn:SetHeight(34)
    btn:EnableMouse(true)
    btn.fill = btn:CreateTexture(nil, "BACKGROUND")
    btn.fill:SetAllPoints(btn)
    ns.UI.Skin.PaintTexture(btn.fill, "button")
    btn.underline = btn:CreateTexture(nil, "ARTWORK")
    btn.underline:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
    btn.underline:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
    btn.underline:SetHeight(2)
    ns.UI.Skin.PaintTexture(btn.underline, "accent")
    btn.label = ns.UI.Skin.Text(btn, 12, "semibold", "text")
    btn.label:SetPoint("CENTER", btn, "CENTER", 0, 1)
    btn.label:SetWordWrap(false)
    btn.label:SetJustifyH("CENTER")
    btn:SetScript("OnEnter", function(self) self.hover = true; tabState(self) end)
    btn:SetScript("OnLeave", function(self) self.hover = false; tabState(self) end)
    btn:SetScript("OnClick", function(self)
      if self.active or not self.view then return end
      shell:SelectSection(panel.vm.section, { cardKind = "view:" .. self.view })
    end)
    toolbar.buttons[i] = btn
  end
  local info = CreateFrame("Frame", nil, toolbar)
  info:SetSize(width, 60)
  info:SetPoint("TOPLEFT", toolbar, "TOPLEFT", 0, -44)
  surface(info, 0, 0, width, 60, "sunken")
  surface(info, 0, 0, 3, 60, "accent")
  info.icon = info:CreateTexture(nil, "ARTWORK")
  info.icon:SetPoint("LEFT", info, "LEFT", 14, 0)
  info.icon:SetSize(34, 34)
  info.alt = ns.UI.Skin.Text(info, 13, "bold", "label")
  info.alt:SetPoint("CENTER", info.icon, "CENTER", 0, 0)
  info.heading = label(info, 60, 10, width - 72, 15, "semibold", "value")
  info.hint = label(info, 60, 30, width - 72, 11, "regular", "text", 2)
  info.hint:SetHeight(28)
  toolbar.info = info
  toolbar.session = CreateFrame("Frame", nil, toolbar)
  toolbar.session:SetSize(width, 84)
  toolbar.session:SetPoint("TOPLEFT", toolbar, "TOPLEFT", 0, -38)
  buildSession(toolbar.session, width)
  toolbar:Hide()
  panel.toolbar, panel.summary = toolbar, shell.contentBody
end

local function buildOption(shell, panel)
  local skin = ns.UI.Skin
  local button = CreateFrame("Button", nil, panel.card)
  panel.option = button
  local info = panel.toolbar.info
  if info.GetFrameLevel and button.SetFrameLevel then button:SetFrameLevel(info:GetFrameLevel() + 3) end
  info.shortcut = skin.Button(info, "", 202, 24, "secondary")
  info.shortcut:Hide()
  button:SetSize(216, 26)
  button:EnableMouse(true)
  local fill = button:CreateTexture(nil, "HIGHLIGHT")
  fill:SetAllPoints(button)
  fill:SetColorTexture(0.7, 0.8, 1, 0.09)
  button.box = skin.Checkbox(button, false)
  button.box:SetPoint("LEFT", button, "LEFT", 6, 0)
  button.text = skin.Text(button, 12, "semibold", "text")
  button.text:SetPoint("LEFT", button.box, "RIGHT", 7, 0)
  button.text:SetWidth(185)
  button.text:SetWordWrap(false)
  button:SetScript("OnClick", function(self)
    local entry = panel.entry
    if not entry or not panel.vm.option or entry ~= ns.UI.Nav:Current() then return end
    entry.showCovered = not self.box:IsDone()
    panel.page, entry.listPage = 1, 1
    shell:RefreshRoute()
  end)
  button:Hide()
end

local function paintOption(panel, vm)
  local b, option, info = panel.option, vm.option, panel.toolbar.info
  setShown(b, option ~= nil)
  panel.summary:SetWidth(panel.width - (option and not vm.group and 226 or 0))
  local shortcut = vm.group and vm.group.shortcut
  setShown(info.shortcut, shortcut ~= nil)
  info.shortcut:SetScript("OnClick", shortcut and shortcut.click or nil)
  if shortcut then
    info.shortcut:ClearAllPoints()
    info.shortcut:SetPoint("RIGHT", info, "RIGHT", -13, option and 13 or 0)
    info.shortcut:SetText(shortcut.label)
  end
  local space = vm.group and (option or shortcut) and 228 or 0
  info.heading:SetWidth(panel.width - 72 - space)
  info.hint:SetWidth(panel.width - 72 - space)
  if not option then return end
  b:ClearAllPoints()
  if vm.group then
    b:SetPoint("RIGHT", info, "RIGHT", -6, vm.group.shortcut and -13 or 0)
  else
    b:SetPoint("TOPRIGHT", panel.card, "TOPRIGHT", -16, -14)
  end
  b.box:SetDone(option.checked)
  b.text:SetText(option.label)
  textColor(b.text, option.checked and "value" or "text")
end

local function paintGroups(panel, vm)
  local bar, current = panel.toolbar, vm.group
  setShown(bar, current ~= nil)
  setShown(panel.summary, current == nil)
  if not current then return end
  local n = #vm.groups
  local width = math.floor(bar:GetWidth() / n)
  for i, btn in ipairs(bar.buttons) do
    local g = vm.groups[i]
    setShown(btn, g ~= nil)
    if g then
      btn:ClearAllPoints()
      btn:SetPoint("TOPLEFT", bar, "TOPLEFT", (i - 1) * width, 0)
      btn:SetWidth(width)
      btn.label:SetWidth(width - 6)
      local total = tostring(#g.entries)
      if current == g and panel.matches then total = panel.matches .. "/" .. total end
      if g.example then total = "· " .. detailText("EXAMPLE") end
      btn.label:SetText(g.hideCount and g.label or g.label .. "  " .. total)
      btn.active, btn.view, btn.hover = current == g, g.id, false
      tabState(btn)
    end
  end
  local chronicle = vm.section == "chronicle"
  setShown(bar.session, chronicle)
  setShown(bar.info, not chronicle)
  if chronicle then
    paintSession(bar.session, vm.session)
    return
  end
  local info = bar.info
  if PetBook then PetBook.Header(info, current.pet) end
  if current.pet then return end
  local hint = vm.notice or current.hint
  local portrait = vm.section == "classes" and not (InCombatLockdown and InCombatLockdown())
    and Safe.SafeCall(_G.SetPortraitTexture, info.icon, "player")
  if portrait then
    info.alt:Hide()
    info.icon:Show()
  else
    ns.UI.Icons.Apply(info.icon, info.alt, vm.section)
  end
  info.heading:ClearAllPoints()
  info.heading:SetPoint("TOPLEFT", info, "TOPLEFT", 60, hint and -9 or -20)
  info.heading:SetText(vm.summary)
  info.hint:SetText(hint or "")
  textColor(info.hint, current.example and "label" or "text")
end

-- Limit hover cards to real inventory, recorded recipes and verified IDs.
-- Never look up an example ID from a catalogue row.
local function rowEnter(self)
  local item = self.entry
  if not item then return end
  self.hover:Show()
  if InCombatLockdown and InCombatLockdown() then return end
  local product = item.estimate and item.estimate.product
  local inspectItem = product and IsShiftKeyDown and IsShiftKeyDown()
  if item.spell and Book and not inspectItem and Book.Tooltip(self, item, coin) then return end
  local tip = _G.GameTooltip
  if not tip or not tip.SetOwner then return end
  local display, ref
  if inspectItem and tip.SetHyperlink then
    display, ref = tip.SetHyperlink, "item:" .. product
  elseif item.spell or item.petSpell or item.spellRef then
    display, ref = tip.SetSpellByID, item.spell or item.petSpell or item.spellRef
  elseif item.bagRef then
    display = tip.SetHyperlink
    ref = type(item.bagRef) == "number" and "item:" .. item.bagRef or item.bagRef
  elseif item.itemId and not item.example then
    display, ref = tip.SetItemByID, item.itemId
  end
  if display and ref then
    tip:SetOwner(self, "ANCHOR_RIGHT")
    if pcall(display, tip, ref) then tip:Show() else tip:Hide() end
  end
end

local function rowLeave(self)
  self.hover:Hide()
  if Book then Book.HideTooltip(self) end
  local tip = _G.GameTooltip
  if tip and tip.IsOwned and tip:IsOwned(self) then tip:Hide() end
end

local function buildRowExtras(frame)
  local Skin = ns.UI.Skin
  frame.tile = frame:CreateTexture(nil, "BACKGROUND")
  frame.tile:SetAllPoints(frame)
  Skin.PaintTexture(frame.tile, "sunken")
  frame.tile:Hide()
  frame.art = frame:CreateTexture(nil, "ARTWORK")
  frame.art:SetPoint("LEFT", frame, "LEFT", 8, 0)
  if frame.art.SetTexCoord then frame.art:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
  frame.value = Skin.Text(frame, 13, "semibold", "value")
  frame.value:SetJustifyH("RIGHT")
  frame.value:SetWordWrap(false)
  frame.meterBase = surface(frame, 0, 0, 1, 4, "sunken")
  frame.meter = frame:CreateTexture(nil, "ARTWORK")
  frame.meter:SetPoint("LEFT", frame.meterBase, "LEFT", 0, 0)
  Skin.PaintTexture(frame.meter, "accent")
  frame.hover = frame:CreateTexture(nil, "BACKGROUND")
  frame.hover:SetColorTexture(0.65, 0.74, 0.94, 0.08)
  frame.hover:SetAllPoints(frame)
  frame.hover:Hide()
  frame:SetScript("OnEnter", rowEnter)
  frame:SetScript("OnLeave", rowLeave)
  frame:SetScript("OnHide", rowLeave)
end

-- The book and the catalogue share one client lookup per displayed spell.
-- Sorting by price or difficulty should not look up hundreds of spell icons.
local function recipeName(item)
  if item.spell and not item.localized then
    item.localized, item.spellIcon = ns.Names.SpellInfo(item.spell)
  end
  return item.localized or item.title
end

local function renderRow(frame, item, page, showRead, preview, height)
  local visual = page.group or page.rich
  local title = recipeName(item)
  if Book then Book.Paint(frame, item, page, coin) end
  local art = item.icon
  local wide = height >= 60
  local size = item.portrait and math.min(56, height - 6) or wide and 36 or 28
  local x = (visual and art) and (size + 21) or 0
  -- All professions use the same scale, including skills with no book.
  local actionColumn = item.click or item.fraction
  local right = (actionColumn and 164 or 0) + (showRead and 100 or 0)
  if item.spell and Book then right = Book.width end
  if item.petSpell and item.click then right = 122 end
  frame.action:SetWidth(item.spell and Book.openWidth or item.petSpell and 114 or 156)
  if item.directions then
    frame.action:SetWidth(118)
    right=258
  elseif item.routeQuest then
    frame.action:SetWidth(118)
    right=actionColumn and 258 or 132
  end
  local grid = page.group and page.group.grid
  local valueW = item.value and (grid and 66 or actionColumn and 100 or page.section == "economy" and 200 or 148) or 0
  local width = frame:GetWidth() - x - 12 - right - valueW
  setShown(frame.art, x > 0)
  if x > 0 then
    frame.art:SetTexture(art)
    if frame.art.SetDesaturated then frame.art:SetDesaturated(not not item.dim) end
    if frame.art.SetAlpha then frame.art:SetAlpha(item.dim and 0.55 or 1) end
    frame.art:SetSize(size, size)
    if frame.art.SetTexCoord then
      local inset = item.portrait and 0 or 0.07
      frame.art:SetTexCoord(inset, 1 - inset, inset, 1 - inset)
    end
    if item.portrait and not (InCombatLockdown and InCombatLockdown()) then
      Safe.SafeCall(_G.SetPortraitTexture, frame.art, "pet")
    end
  end
  -- Two-line details (bag quotes) need the whole row: the amount moves up beside the title.
  local two = item.twoLines
  local twoTop = two and math.floor((height - 48) / 2)
  setShown(frame.value, item.value ~= nil)
  if item.value then
    frame.value:ClearAllPoints()
    if two then frame.value:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -right - 6, -twoTop)
    else frame.value:SetPoint("RIGHT", frame, "RIGHT", -right - 6, 0) end
    frame.value:SetWidth(valueW - 8)
    frame.value:SetText(item.value)
    textColor(frame.value, item.tone or "value")
  end
  local meter = item.fraction and wide
  setShown(frame.meterBase, meter)
  setShown(frame.meter, meter and item.fraction > 0)
  if meter then
    frame.meterBase:ClearAllPoints()
    frame.meterBase:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -math.floor(height / 2) - 20)
    frame.meterBase:SetWidth(width)
    frame.meter:SetSize(math.max(1, width * item.fraction), 4)
  end
  local top = visual and math.floor((height - (meter and 47 or 35)) / 2) or 8
  local multiline = preview or (visual and height >= 72 and not grid and not meter and not item.empty and item.detail ~= "")
  if visual and multiline then top = top - 4 end
  if item.empty or (visual and item.detail == "") then top = math.floor((height - 18) / 2) end
  if two then top, multiline = twoTop, true end
  local wrapTitle = item.spell and item.detail == ""
  frame.title:SetWordWrap(not not wrapTitle)
  frame.title:SetHeight(wrapTitle and 36 or 18)
  if frame.title.SetMaxLines then frame.title:SetMaxLines(wrapTitle and 2 or 1) end
  if wrapTitle then top = math.floor((height - 36) / 2) end
  frame.title:ClearAllPoints()
  frame.title:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -top)
  frame.title:SetWidth(width)
  frame.title:SetText(title)
  textColor(frame.title, item.dim and "muted" or item.empty and "label" or item.tone == "successFg" and "successFg" or "value")
  local color = item.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[item.quality]
  if color and color.r and color.g and color.b then
    frame.title:SetTextColor(0.23 + 0.77 * color.r, 0.23 + 0.77 * color.g, 0.23 + 0.77 * color.b)
  end
  frame.subtitle:ClearAllPoints()
  frame.subtitle:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -top - (two and 18 or 19))
  frame.subtitle:SetWidth(two and width + valueW or width)
  frame.subtitle:SetWordWrap(not not multiline)
  frame.subtitle:SetHeight(multiline and 32 or 17)
  if frame.subtitle.SetMaxLines then frame.subtitle:SetMaxLines(multiline and 2 or 1) end
  textColor(frame.subtitle, item.dim and "muted" or item.example and "label" or "text")
  frame.subtitle:SetText(item.detail)
  setShown(frame.subtitle, item.detail ~= "")
  local refreshTip = Book and Book.tip and Book.tip.owner == frame and item.spell
    and frame.entry and frame.entry.spell == item.spell and frame.entry.line == item.line
  if frame.entry ~= item and not refreshTip then rowLeave(frame) end
  frame.entry = item
  if refreshTip and not (InCombatLockdown and InCombatLockdown()) then Book.Tooltip(frame, item, coin) end
  frame:EnableMouse(not not (item.bagRef or item.spell or item.petSpell or item.spellRef
    or item.itemId and not item.example))
end

-- The query belongs to the navigation entry. It never goes to the global
-- search, SavedVariables, or a service, and survives returning from a card.
local function filterRows(panel, vm, perPage)
  local box, clear = panel.filter, panel.clear
  panel.matches = nil
  local allowed = vm.group or vm.recipeBook or vm.petBook or vm.classBook
  if not allowed or (#vm.rows <= perPage and panel.query == "") then
    box:Hide()
    clear:Hide()
    return vm.rows
  end
  local left = vm.detailId and 172 or 16
  if panel.filterLeft ~= left then
    panel.filterLeft = left
    box:ClearAllPoints()
    box:SetPoint("BOTTOMLEFT", panel.card, "BOTTOMLEFT", left, 14)
    box:SetWidth(vm.detailId and 170 or 234)
  end
  box:Show()
  if Safe.SafeStr(box:GetText(), "") ~= panel.query then
    panel.settingFilter = true
    box:SetText(panel.query)
    panel.settingFilter = nil
  end
  setShown(clear, panel.query ~= "")
  local needle = ns.UI.Skin.SearchKey(panel.query):match("^%s*(.-)%s*$")
  if needle == "" then return vm.rows end
  local found = {}
  for _, item in ipairs(vm.rows) do
    if not item.empty then
      local label = recipeName(item)
      if item.matchedLabel ~= label then
        local detail = item.detail:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("\n", " ")
        item.matchedLabel = label
        local id = item.npcId or item.petSpell or item.spell or item.spellRef or item.questId
        item.matchText = ns.UI.Skin.SearchKey(label .. " " .. detail .. (id and " #" .. id or "") .. (item.searchZones or ""))
      end
      if item.matchText:find(needle, 1, true) then found[#found + 1] = item end
    end
  end
  panel.matches = #found
  if #found == 0 then return { { title = detailText("NO_MATCH"), detail = "", empty = true } } end
  return found
end

local function paint(panel)
  local vm, page = panel.vm, panel.page
  local book = Book and Book.Prepare(panel)
  local perPage = vm.section == "coach" and COACH_ROWS or MAX_ROWS
  if vm.group and (book or (vm.section ~= "professions" and vm.section ~= "classes")) then perPage = 8 end
  local rows = filterRows(panel, vm, perPage)
  paintOption(panel, vm)
  paintGroups(panel, vm)
  local pages = math.max(1, math.ceil(#rows / perPage))
  page = math.max(1, math.min(pages, page))
  panel.page = page
  if panel.entry then
    panel.entry.listView = panel.key
    panel.entry.listPage = page
    panel.entry.listQuery = panel.query
  end
  if not vm.detailId then panel.listKey, panel.listPage = panel.key, page end
  local step = vm.stepIndex and vm.rows[vm.stepIndex]
  if vm.stepList then panel.position.page = page end
  if step then
    panel.position.page = math.ceil(vm.stepIndex / perPage)
    page, pages = vm.stepIndex, #vm.rows
  end
  panel.count:SetText(not step and pages > 1 and detailText("PAGE", page, pages) or "")
  ns.UI.Skin.SetPageButton(panel.prev, pages > 1, page > 1)
  ns.UI.Skin.SetPageButton(panel.next, pages > 1, page < pages)
  -- The advice reader and gear pane have their own scrolling controls.
  panel.paged = pages > 1 and not step and not vm.reader and not vm.gear
  if panel.card.EnableMouseWheel then panel.card:EnableMouseWheel(not not panel.paged) end
  panel.back:SetText(detailText(vm.coachReturn or (step and "COACH_TO_STEPS") or (vm.stepList and "COACH_BACK")
    or (panel.returnToDetail and "BACK_DETAIL") or "BACK"))
  setShown(panel.back, vm.detailId ~= nil)
  setShown(panel.steps, (vm.stepCount or 0) > 0 or (step and step.click))
  if step then panel.steps:SetText(step.action or "")
  elseif vm.stepCount then panel.steps:SetText(detailText("COACH_STEPS", vm.stepCount)) end
  local dashboard = vm.section == "dashboard"
  setShown(panel.home, dashboard)
  if dashboard then
    for _, frame in ipairs(panel.listFrames) do frame:Hide() end
    panel.frames = panel.home.frames
    paintHome(panel.home, vm)
    return
  end
  panel.frames = panel.listFrames
  -- Six two-line previews fit above the footer. Longer lists keep the
  -- original page size, so reading positions and step links stay stable.
  local preview = vm.section == "coach" and not vm.detailId and #vm.rows <= 6
  local height = preview and 67 or ROW_H
  local top = 58
  if book then
    top = panel.columns.top + 30
    height = math.min(59, math.floor((540 - top) / math.max(1, math.min(perPage, #vm.rows))))
  elseif vm.group then
    top = vm.section == "chronicle" and 132 or 124
    height = math.min(82, math.floor((540 - top) / math.max(1, math.min(perPage, #vm.rows))))
  elseif vm.rich then
    height = math.min(72, math.floor((540 - top) / math.max(1, math.min(perPage, #vm.rows))))
  end
  for i, frame in ipairs(panel.frames) do
    local index = (page - 1) * perPage + i
    local item = not step and i <= perPage and rows[index]
    setShown(frame, not not item)
    if item then
      local showRead = vm.stepList == true
      local grid = vm.group and vm.group.grid
      local width, left, y, h = panel.width, 16, top + (i - 1) * height, height
      if grid then
        width, h = math.floor((width - 12) / 2), 74
        left, y = 16 + (item.column - 1) * (width + 12), top + (item.slot - 1) * 84
      end
      setShown(frame.tile, grid)
      setShown(frame.divider, not grid)
      if frame:GetHeight() ~= h or frame.listTop ~= y or frame.listLeft ~= left then
        frame.listTop, frame.listLeft = y, left
        frame:SetSize(width, h)
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", panel.card, "TOPLEFT", left, -y)
      end
      renderRow(frame, item, vm, showRead, preview, h)
      setShown(frame.read, showRead)
      if showRead then
        frame.read:ClearAllPoints()
        frame.read:SetPoint("RIGHT", frame, "RIGHT", item.click and -164 or 0, 0)
        frame.read.stepIndex = index
      end
      local link = item.spell and ns.UI.RecipeLink.Available(item)
      frame:SetScript("OnClick", link and frame.openRecipe or nil)
      frame:RegisterForClicks("LeftButtonUp")
      setShown(frame.questHit,item.routeQuest)
      if item.routeQuest then
        frame.questHit:SetSize(math.max(1,frame:GetWidth()-(item.click and 258 or 132)),h)
        frame.questHit:SetScript("OnClick", function(b, mouse)
          if mouse=="RightButton" or not item.click then ns.UI.Shell:QuestOptions(b, { id=item.routeQuest, title=item.title })
          elseif item.click then item.click(b) end
        end)
      elseif ns.V5 and ns.V5.live and item.line and item.spell and not item.example and not item.repair then
        frame:RegisterForClicks("LeftButtonUp","RightButtonUp")
        frame:SetScript("OnClick",function(self,button)
          if button=="RightButton" then ns.V5.AddRecipe(item)
          elseif not link then return
          else frame.openRecipe(self) end
        end)
      end
      setShown(frame.action, link or item.click)
      setShown(frame.options, item.routeQuest)
      if item.routeQuest then
        frame.options:ClearAllPoints()
        frame.options:SetPoint("RIGHT", frame, "RIGHT", item.click and -126 or 0, 0)
        local id = item.routeQuest
        local blocked = (ns.RouteBlock.Get() or {})[id]
        frame.options:SetText(blocked and ns.L.QUEST_RESTORE or ns.L.QUEST_ROUTE_OPTIONS)
        frame.options:SetScript("OnClick", function(b)
          ns.UI.Shell:QuestOptions(b, { id=id, title=item.title })
        end)
      end
      setShown(frame.directions,item.directions)
      frame.directions:SetScript("OnClick",item.directions)
      if frame.action.SetAlpha then frame.action:SetAlpha(item.dim and 0.68 or 1) end
      frame.action:SetText(link and detailText("RECIPE_LINK") or item.action or "")
      frame.action:SetScript("OnClick", link and frame.openRecipe or item.click or nil)
    else
      frame.entry = nil
      frame:SetScript("OnClick", nil)
      frame.action:SetScript("OnClick", nil)
      frame.directions:SetScript("OnClick",nil)
      frame.directions:Hide()
      frame.options:Hide()
      frame.questHit:Hide()
    end
  end
end

local function updateScrollButton(button, arrow, visible, enabled)
  setShown(button, visible)
  button:SetEnabled(enabled)
  local color = ns.UI.Skin.Color(enabled and "value" or "muted")
  arrow:SetVertexColor(color[1], color[2], color[3])
end

local function scroll(panel, direction)
  local limit = math.max(0, panel.paper:GetHeight() - panel.scroll:GetHeight())
  panel.offset = math.max(0, math.min(limit, (panel.offset or 0) - direction * 52))
  if panel.position then
    if panel.vm.stepIndex then panel.position.stepOffset = panel.offset
    else panel.position.offset = panel.offset end
  end
  if panel.scroll.SetVerticalScroll then panel.scroll:SetVerticalScroll(panel.offset) end
  updateScrollButton(panel.up, panel.upArrow, limit > 0, panel.offset > 0)
  updateScrollButton(panel.down, panel.downArrow, limit > 0, panel.offset < limit)
end

local function scrollButton(panel, card, direction, y)
  local button = ns.UI.Skin.Button(card, "", 32, 28, "secondary")
  button:SetPoint("TOPRIGHT", card, "TOPRIGHT", -16, y)
  -- The button font supplied by a skin may lack the triangle glyphs.
  local arrow = button:CreateTexture(nil, "OVERLAY")
  arrow:SetTexture(ns.UI.Icons.Path("Arrow"))
  arrow:SetSize(24, 16)
  arrow:SetPoint("CENTER", button, "CENTER", 0, 0)
  if direction < 0 then arrow:SetRotation(math.pi) end
  button:SetScript("OnClick", function() scroll(panel, direction) end)
  return button, arrow
end

function Details.Build(shell, card, w)
  local Skin = ns.UI.Skin
  local panel = { card = card, width = w - 32, frames = {}, page = 1, positions = {} }
  shell.details = panel
  panel.listFrames = panel.frames
  panel.home = buildHome(card, w - 32)
  buildGroups(shell, panel, card, w - 32)
  buildOption(shell, panel)
  if PetBook then PetBook.Watch(shell, panel) end
  if ClassBook then ClassBook.Watch(shell, panel) end
  if Book then Book.Build(panel, paint, recipeName) end
  panel.query = ""
  panel.filter = Skin.Input(card, 234, 28, detailText("FILTER"))
  panel.filter:Hide()
  if panel.filter.SetMaxLetters then panel.filter:SetMaxLetters(80) end
  panel.filter:HookScript("OnHide", function(self) self:ClearFocus() end)
  panel.filter:HookScript("OnTextChanged", function(self)
    if panel.settingFilter or not panel.vm or not self:IsShown() then return end
    local query = Safe.SafeStr(self:GetText(), "")
    if query == panel.query then return end
    panel.query, panel.page = query, 1
    paint(panel)
  end)
  panel.clear = Skin.Button(card, "×", 28, 28, "secondary")
  panel.clear:SetPoint("LEFT", panel.filter, "RIGHT", 6, 0)
  panel.clear:SetScript("OnClick", function()
    panel.filter:ClearFocus()
    panel.page, panel.query = 1, ""
    paint(panel)
  end)
  panel.clear:Hide()
  local function readStep(index)
    local vm = panel.vm
    if not (vm.stepList or vm.stepIndex) or not vm.rows[index] then return end
    shell:SelectSection("coach", { cardKind = "step", cardId = vm.detailId, stepIndex = index })
  end
  local function turn(delta)
    if panel.vm.stepIndex then return readStep(panel.vm.stepIndex + delta) end
    panel.page = panel.page + delta
    paint(panel)
  end
  card:SetScript("OnMouseWheel", function(_, delta)
    if not panel.paged then return end
    if delta > 0 and panel.prev:IsEnabled() then turn(-1)
    elseif delta < 0 and panel.next:IsEnabled() then turn(1) end
  end)
  for i = 1, MAX_ROWS do
    local frame = CreateFrame("Button", nil, card)
    frame.openRecipe = function()
      if frame:IsVisible() then ns.UI.RecipeLink.Open(shell, frame.entry) end
    end
    panel.frames[i] = frame
    frame:SetSize(w - 32, ROW_H)
    buildRowExtras(frame)
    frame:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -58 - (i - 1) * ROW_H)
    local line = frame:CreateTexture(nil, "BACKGROUND")
    frame.divider = line
    line:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    line:SetSize(w - 32, 1)
    line:SetColorTexture(0.52, 0.6, 0.74, 0.18)
    frame.title = singleLine(frame, w - 208, 13, "semibold", "value", -8)
    frame.subtitle = singleLine(frame, w - 208, 12, "regular", "text", -27)
    frame.subtitle:SetJustifyV("TOP")
    frame.action = Skin.Button(frame, "", 156, 26, "secondary")
    frame.action:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
    frame.directions=Skin.Button(frame,ns.V5 and ns.V5.T("Cómo llegar","Directions") or "Directions",124,26,"accent")
    frame.directions:SetPoint("RIGHT",frame,"RIGHT",-126,0)
    frame.directions:Hide()
    frame.options = Skin.Button(frame, "", 124, 26, "secondary")
    frame.options:Hide()
    frame.questHit = CreateFrame("Button",nil,frame)
    frame.questHit:SetPoint("TOPLEFT",frame,"TOPLEFT",0,0)
    frame.questHit:RegisterForClicks("LeftButtonUp","RightButtonUp")
    frame.questHit:Hide()
    frame.read = Skin.Button(frame, detailText("COACH_READ"), 92, 26, "secondary")
    frame.read:SetScript("OnClick", function(self) readStep(self.stepIndex) end)
    frame.read:Hide()
  end
  panel.count = Skin.Text(card, 12, "semibold", "muted")
  panel.count:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -270, 22)
  panel.prev = Skin.Button(card, detailText("PREV"), 110, 28, "secondary")
  panel.prev:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -136, 14)
  panel.prev:SetScript("OnClick", function() turn(-1) end)
  panel.next = Skin.Button(card, detailText("NEXT"), 110, 28, "secondary")
  panel.next:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -16, 14)
  panel.next:SetScript("OnClick", function() turn(1) end)
  panel.back = Skin.Button(card, detailText("BACK"), 148, 28, "secondary")
  panel.back:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 16, 14)
  panel.back:SetScript("OnClick", function()
    if panel.vm.coachReturn or panel.returnToList or panel.returnToDetail then
      local prev = ns.UI.Nav:Back()
      if prev then shell:RenderSection(prev.section, prev, true) end
    elseif panel.vm.stepIndex then
      shell:SelectSection("coach", { cardKind = "steps", cardId = panel.vm.detailId })
    elseif panel.vm.stepList then
      shell:SelectSection("coach", { cardKind = "recommendation", cardId = panel.vm.detailId })
    else
      shell:SelectSection(panel.vm.section)
    end
  end)
  panel.steps = Skin.Button(card, "", 168, 28, "secondary")
  panel.steps:SetPoint("LEFT", panel.back, "RIGHT", 8, 0)
  panel.steps:SetScript("OnClick", function()
    if panel.vm.stepIndex then
      local step = panel.vm.rows[panel.vm.stepIndex]
      if step and step.click then step.click() end
      return
    end
    shell:SelectSection("coach", { cardKind = "steps", cardId = panel.vm.detailId })
  end)

  panel.scroll = CreateFrame("ScrollFrame", nil, card)
  panel.scroll:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -72)
  panel.scroll:SetSize(w - 84, 356)
  panel.paper = CreateFrame("Frame", nil, panel.scroll)
  panel.paper:SetSize(w - 84, 356)
  panel.scroll:SetScrollChild(panel.paper)
  panel.text = Skin.Text(panel.paper, 14, "regular", "text")
  panel.text:SetPoint("TOPLEFT", panel.paper, "TOPLEFT", 0, 0)
  panel.text:SetWidth(w - 88)
  panel.text:SetWordWrap(true)
  panel.text:SetJustifyV("TOP")
  panel.blocks = { panel.text }
  if panel.scroll.EnableMouseWheel then panel.scroll:EnableMouseWheel(true) end
  panel.scroll:SetScript("OnMouseWheel", function(_, d) scroll(panel, d) end)
  panel.up, panel.upArrow = scrollButton(panel, card, 1, -72)
  panel.down, panel.downArrow = scrollButton(panel, card, -1, -108)
  panel.apply = Skin.Button(card, "", 164, 28, "accent")
  panel.apply:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -16, 14)
  panel.apply:SetScript("OnClick", function()
    if panel.vm.reader then shell:ApplyCoachSuggestion(panel.vm.reader) end
  end)
  panel.undo = Skin.Button(card, (ns.L or {}).COACH_UNDO or "Undo changes", 164, 28, "secondary")
  panel.undo:SetPoint("RIGHT", panel.apply, "LEFT", -8, 0)
  panel.undo:SetScript("OnClick", function()
    if panel.vm.reader then shell:UndoCoach(panel.vm.reader) end
  end)
end

-- Keep the usual two decimals, but don't hide a small adjustment behind
-- identical rounded numbers on both sides of the arrow.
local function previewWeight(value)
  local rounded = string.format("%.2f", value)
  if math.abs(value - (tonumber(rounded) or value)) < 1e-10 then return rounded end
  return string.format("%.6g", value)
end

local function styledLine(line, accent)
  local heading = line:match("^#+%s+(.+)")
  if heading then return accent .. heading:gsub("%*%*", "") .. "|r" end
  -- Trusted colours are added only after the entity firewall. Keep the
  -- contents of a verified link together, including its closing reset.
  line = line:gsub("%*%*([^*|]+)%*%*", "|cfff4f1ec%1|r"):gsub("%*%*", "")
  line = line:gsub("~~([^~|]+)~~", "|cff8d8a84%1|r")
  line = line:gsub("^(%s*)[-*+]%s+", "%1• ")
  line = line:gsub("^>%s+", "   › ")
  return (line:gsub("^(%s*)(%d+[.)])%s+", "%1" .. accent .. "%2|r "))
end

-- The route preview receives the same filtered text as the reader.
-- Reuse its heading and emphasis styling without rebuilding any links.
function Details.CoachPreview(text)
  local _, _, _, hex = ns.UI.Skin.GetAccent()
  local lines, accent = {}, "|cff" .. hex:sub(2)
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    if line:find("%S") then lines[#lines + 1] = styledLine(line, accent) end
    if #lines == 16 then break end
  end
  return table.concat(lines, "\n")
end

-- Keep scroll text in reusable blocks. No byte cut across a UTF-8 glyph,
-- colour escape or hyperlink, even for a very long unbroken paragraph.
local function paintAnswer(panel, text)
  local _, _, _, hex = ns.UI.Skin.GetAccent()
  local accent = "|cff" .. hex:sub(2)
  local blocks, height, count, pending = panel.blocks, 0, 0, ""
  local function flush()
    if pending == "" then return end
    count = count + 1
    local fs = blocks[count]
    if not fs then
      fs = ns.UI.Skin.Text(panel.paper, 14, "regular", "text")
      fs:SetWidth(panel.paper:GetWidth() - 4)
      fs:SetWordWrap(true)
      fs:SetJustifyV("TOP")
      blocks[count] = fs
    end
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", panel.paper, "TOPLEFT", 0, -height)
    fs:SetText(pending)
    fs:Show()
    height = height + fs:GetStringHeight() + 4
    pending = ""
  end
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    local formatted = styledLine(line, accent)
    if #formatted > 3000 then
      formatted = plainLabel(line)
      if #pending > 2000 then flush() end
      if pending ~= "" then
        formatted = pending .. "\n" .. formatted
        pending = ""
      end
      while #formatted > 3000 do
        local cut = 3001
        while formatted:byte(cut) >= 128 and formatted:byte(cut) < 192 do cut = cut - 1 end
        local space = formatted:sub(1, cut - 1):match(".*()%s")
        if space and space > 2400 then cut = space + 1 end
        pending, formatted = formatted:sub(1, cut - 1), formatted:sub(cut)
        flush()
      end
    end
    if #pending + #formatted + 1 > 3000 then flush() end
    pending = pending == "" and formatted or (pending .. "\n" .. formatted)
  end
  flush()
  for i = count + 1, #blocks do blocks[i]:Hide() end
  panel.paper:SetHeight(math.max(356, height + 12))
end

function Details.Update(shell, vm)
  local p = shell.details
  if not p or not vm.rows then return end
  local tab = vm.group and vm.group.id or (vm.section == "route" and shell._routeTab or "")
  if vm.group and vm.group.pet and vm.group.pet.passives then tab = tab .. ":passive" end
  local key = vm.section .. ":" .. tab .. ":" .. tostring(vm.detailId or "") .. (vm.stepList and ":steps" or "")
  if vm.recipeBook and vm.detailId then key = key .. (vm.rows[1].catalogue and ":catalogue" or ":book") end
  local nav = ns.UI.Nav
  local current = nav and nav:Current()
  local entry = (vm.group or (vm.rich and vm.detailId)) and current and current.section == vm.section and current or nil
  if key ~= p.key or p.entry ~= entry then
    p.filter:ClearFocus()
    local restore = entry and entry.listView == key
    p.query = restore and entry.listQuery or ""
    p.page = restore and entry.listPage or (not entry and not vm.detailId and p.listKey == key and p.listPage) or 1
    p.offset = 0
    p.key, p.entry = key, entry
  end
  -- Keep one reading position per inbox slot plus the current paste.
  -- Replacing a card resets its page, even if it occupies the same slot.
  p.position = nil
  if vm.advice then
    local pos = p.positions[vm.detailId]
    if not pos or pos.id ~= vm.advice.id or pos.text ~= vm.advice.renderedText then
      pos = { id = vm.advice.id, text = vm.advice.renderedText, page = 1 }
      p.positions[vm.detailId] = pos
    end
    p.position, p.page = pos, pos.page
    if vm.stepIndex then
      if pos.index ~= vm.stepIndex then pos.index, pos.stepOffset = vm.stepIndex, 0 end
      p.offset = pos.stepOffset or 0
    else
      p.offset = pos.offset or 0
    end
  end
  local prev = nav and nav.Previous and nav:Previous()
  p.returnToDetail = vm.detailId and prev and prev.cardId and
    ((vm.section == "chains" and (prev.section == "dungeons" or prev.section == "chains"))
    or (vm.petBook and prev.section == "classes"))
  p.returnToList = vm.rich and vm.detailId and prev and not prev.cardId and
    (prev.section == vm.section or prev.section == "classes" or prev.section == "dungeons"
      or prev.section == "collectibles" or prev.section == "search")
  if prev and prev.section == "coach" then
    if vm.section == "chains" and vm.detailId then
      if prev.cardKind == "steps" then vm.coachReturn = "COACH_TO_STEPS"
      elseif prev.cardKind == "step" then vm.coachReturn = "COACH_TO_STEP" end
    elseif vm.stepIndex and prev.cardKind == "steps" and prev.cardId == vm.detailId then
      vm.coachReturn = "COACH_TO_STEPS"
    elseif vm.stepList and prev.cardKind == "recommendation" and prev.cardId == vm.detailId then
      vm.coachReturn = "COACH_BACK"
    end
  end
  p.vm = vm
  paint(p)
  local card = vm.reader
  local step = vm.stepIndex and vm.rows[vm.stepIndex]
  setShown(p.scroll, card ~= nil or step ~= nil)
  p.up:Hide()
  p.down:Hide()
  p.apply:Hide()
  p.undo:Hide()
  if step then
    local paragraphs = { "## " .. step.title }
    if step.chapter then paragraphs[#paragraphs + 1] = step.chapter end
    if step.context ~= "" then paragraphs[#paragraphs + 1] = step.context end
    if #step.lines > 0 then paragraphs[#paragraphs + 1] = table.concat(step.lines, "\n") end
    paintAnswer(p, table.concat(paragraphs, "\n\n"))
    scroll(p, 0)
  elseif card then
    local changes = shell:CoachChanges(card)
    local sections = { card.title }
    if #changes > 0 then
      local label, canApply = shell:CoachAction(card, changes)
      local preview = {}
      for _, change in ipairs(changes) do
        local name = shell:WeightLabel(change.key)
        local before, after = previewWeight(change.before), previewWeight(change.after)
        if canApply and before ~= after then
          preview[#preview + 1] = string.format("%s  %s → %s", name, before, after)
        elseif canApply and change.before == change.after then
          preview[#preview + 1] = string.format("%s  %s (%s)", name, before, (ns.L or {}).COACH_UNCHANGED or "No change")
        else
          preview[#preview + 1] = string.format("%s %+.5g", name, change.delta)
        end
      end
      if canApply then
        sections[#sections + 1] = (ns.L or {}).COACH_REVIEW or "Proposed changes to the account's route priorities"
      end
      sections[#sections + 1] = table.concat(preview, "  ·  ")
      if shell:CanUndoCoach(card) then p.undo:Show() end
      p.apply:SetText(label)
      p.apply:SetEnabled(canApply)
      p.apply:Show()
    end
    sections[#sections + 1] = card.renderedText
    paintAnswer(p, table.concat(sections, "\n\n"))
    scroll(p, 0)
  end
end
