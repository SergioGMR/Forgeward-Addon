-- Forgeward - Icons (Lua 5.1)
-- Rail and window icons come from the CLIENT's own atlases (SetAtlas), never from copied art. The atlas names below
-- are best guesses from the retail atlas set and are NOT verified for client 1.60.1: Icons.Apply tries each candidate
-- with C_Texture.GetAtlasInfo and falls back to a short text label when none exists. Icons.VerifyLines() gives the
-- `/run` lines that print which candidates the client really has.
-- The addon's own textures (Arrow, Compass, Dot, Lock, Unlock, White8) are TGA files made by scripts/gen-textures.ts.
local ADDON_NAME, ns = ...
ns = ns or {}
ns.UI = ns.UI or {}

local Icons = {}

local MEDIA_PATH = "Interface\\AddOns\\ForeverLevelAI\\Media\\"
local FONT_PATH = MEDIA_PATH .. "Fonts\\"
-- the chat edit box takes 255 characters; stay below
local MAX_LINE = 250

-- key -> { atlas = { candidate atlas names, best first } or file = own texture, text = fallback label (1-3 ASCII) }
-- Keys: the 11 ids of UI/Shell.lua SECTIONS, plus the four controls.
local SECTIONS = {
  dashboard = { atlas = { "UI-HUD-MicroMenu-AdventureGuide-Up", "poi-town", "worldquest-icon" }, text = "Hm" },
  route = { atlas = { "poi-traveldirections-arrow", "Waypoint-MapPin-Tracked", "UI-HUD-MicroMenu-Questlog-Up" }, text = "Rt" },
  chains = { atlas = { "UI-HUD-MicroMenu-Questlog-Up", "QuestNormal", "quest-recurring-turnin" }, text = "Ch" },
  gear = { atlas = { "UI-HUD-MicroMenu-CharacterInfo-Up", "Garr_ArmorUpgrade", "bag-main" }, text = "Gr" },
  classes = { atlas = { "UI-HUD-MicroMenu-SpellbookAbilities-Up", "UI-HUD-MicroMenu-Talents-Up", "poi-class-trainer" }, text = "Cl" },
  dungeons = { atlas = { "UI-HUD-MicroMenu-GroupFinder-Up", "Dungeon", "poi-dungeon" }, text = "Dg" },
  professions = { atlas = { "UI-HUD-MicroMenu-Professions-Up", "Mobile-Blacksmithing", "poi-workorders" }, text = "Pf" },
  economy = { atlas = { "UI-HUD-MicroMenu-Shop-Up", "auctionhouse-icon-coin-gold", "Coin-Gold" }, text = "Ec" },
  collectibles = { atlas = { "UI-HUD-MicroMenu-Collections-Up", "VignetteKill", "poi-rare" }, text = "Co" },
  chronicle = { atlas = { "UI-HUD-MicroMenu-Achievements-Up", "UI-HUD-MicroMenu-AdventureGuide-Up" }, text = "An" },
  coach = { atlas = { "UI-HUD-MicroMenu-Guild-Up", "communities-icon-chat", "UI-HUD-MicroMenu-GameMenu-Up" }, text = "AI" },
  -- client 1.60.1 has none of the open padlock atlases: both states are the addon's own
  lock = { file = "Lock", text = "Lk" },
  unlock = { file = "Unlock", text = "Ul" },
  close = { atlas = { "common-icon-redx", "RedButton-Exit", "UI-Panel-CloseButton-Up" }, text = "X" },
  reload = { atlas = { "UI-RefreshButton", "common-icon-undo", "Garr_Reset" }, text = "R" },
}

-- stable order for VerifyLines
local KEY_ORDER = {
  "dashboard", "route", "chains", "gear", "classes", "dungeons", "professions", "economy", "collectibles",
  "chronicle", "coach", "close", "reload",
}

Icons.SECTIONS = SECTIONS
Icons.KEY_ORDER = KEY_ORDER
Icons.MEDIA_PATH = MEDIA_PATH
Icons.FONT_PATH = FONT_PATH

-- Use the same client artwork in the sidebar, profession list and recipe book.
local professionArt = {
  [129] = "Spell_Holy_SealOfSacrifice", [164] = "Trade_BlackSmithing", [165] = "Trade_LeatherWorking",
  [171] = "Trade_Alchemy", [182] = "Trade_Herbalism", [185] = "INV_Misc_Food_15", [186] = "Trade_Mining",
  [197] = "Trade_Tailoring", [202] = "Trade_Engineering", [333] = "Trade_Engraving",
  [356] = "Trade_Fishing", [393] = "INV_Misc_Pelt_Wolf_01",
}

function Icons.Profession(line)
  return "Interface\\Icons\\" .. (professionArt[line] or "INV_Hammer_20")
end

-- key -> atlas name (found) or false (none exists). Only filled once the client answered, so an API that is not
-- there yet at load time is retried later.
local cache = {}

local function atlasExists(name)
  local api = _G.C_Texture and _G.C_Texture.GetAtlasInfo
  if type(api) ~= "function" then return nil end -- API missing: unknown, do not cache
  local ok, info = pcall(api, name)
  if ok and info then return true end
  return false
end

-- Icons.Resolve(key) -> atlas name | nil (cached)
function Icons.Resolve(key)
  local cached = cache[key]
  if cached ~= nil then return cached or nil end
  local entry = SECTIONS[key]
  if not (entry and entry.atlas) then return nil end
  for _, name in ipairs(entry.atlas) do
    local exists = atlasExists(name)
    if exists == nil then return nil end
    if exists then
      cache[key] = name
      return name
    end
  end
  cache[key] = false
  return nil
end

-- Icons.Apply(texture, fontString, key) -> "atlas", name | "file", name | "text", label | nil
-- An own texture (entry.file) goes on `texture`, painted with the colour of the label it replaces.
-- Else the first existing atlas goes on `texture`. Both hide `fontString`.
-- Else `texture` is hidden and the text fallback shows on `fontString`. Either widget may be nil.
function Icons.Apply(texture, fontString, key)
  local entry = SECTIONS[key]
  if not entry then
    if texture and texture.Hide then texture:Hide() end
    if fontString and fontString.Hide then fontString:Hide() end
    return nil
  end
  if entry.file and texture and texture.SetTexture then
    texture:SetTexture(Icons.Path(entry.file))
    if texture.SetVertexColor and fontString and fontString.GetTextColor then
      texture:SetVertexColor(fontString:GetTextColor())
    end
    if texture.Show then texture:Show() end
    if fontString and fontString.Hide then fontString:Hide() end
    return "file", entry.file
  end
  local name = Icons.Resolve(key)
  if name and texture and texture.SetAtlas then
    local ok = pcall(texture.SetAtlas, texture, name)
    if ok then
      if texture.Show then texture:Show() end
      if fontString and fontString.Hide then fontString:Hide() end
      return "atlas", name
    end
    cache[key] = false -- SetAtlas refused it: do not try again
  end
  if texture and texture.Hide then texture:Hide() end
  if fontString then
    if fontString.SetText then fontString:SetText(entry.text) end
    if fontString.Show then fontString:Show() end
  end
  return "text", entry.text
end

-- Use the same artwork in the permanent rail and the dashboard.
function Icons.ApplySection(texture, fallback, key)
  if key ~= "dashboard" and key ~= "coach" then return Icons.Apply(texture, fallback, key) end
  texture:SetTexture(key == "dashboard" and Icons.Path("Compass") or "Interface\\Icons\\INV_Letter_15")
  if key == "coach" and texture.SetTexCoord then texture:SetTexCoord(.07, .93, .07, .93) end
  texture:Show()
  fallback:Hide()
end

-- Icons.Path(name) -> "Interface\\AddOns\\ForeverLevelAI\\Media\\<name>" (e.g. "Arrow", "Dot", "White8")
function Icons.Path(name)
  if type(name) ~= "string" or name == "" then return nil end
  return MEDIA_PATH .. name
end

-- Icons.ClearCache() forgets resolved atlases (tests, or after the client loaded more atlases)
function Icons.ClearCache()
  for k in pairs(cache) do cache[k] = nil end
end

-- One chat line per key (split when it would pass MAX_LINE): prints each candidate and whether the client has it.
local function atlasLines(key, entry)
  local head = '/run local g=C_Texture.GetAtlasInfo print("' .. key .. '"'
  local lines = {}
  local line = head
  for _, name in ipairs(entry.atlas) do
    local part = ',"' .. name .. '",g("' .. name .. '")~=nil'
    if #line + #part + 1 > MAX_LINE and line ~= head then
      lines[#lines + 1] = line .. ")"
      line = head
    end
    line = line .. part
  end
  lines[#lines + 1] = line .. ")"
  return lines
end

-- Icons.VerifyLines() -> list of `/run` lines (each under 255 characters) to paste in game:
-- atlas lines print "<key>", then each candidate with true/false; the font line prints whether SetFont accepts each
-- Manrope file; the texture line draws the arrow in the centre of the screen (/reload removes it).
function Icons.VerifyLines()
  local lines = {}
  for _, key in ipairs(KEY_ORDER) do
    local more = atlasLines(key, SECTIONS[key])
    for i = 1, #more do lines[#lines + 1] = more[i] end
  end
  lines[#lines + 1] = '/run local f=UIParent:CreateFontString() for _,n in ipairs({"Regular","SemiBold","Bold"}) do print(n,f:SetFont("'
    .. string.gsub(FONT_PATH, "\\", "\\\\") .. 'Manrope-"..n..".ttf",12,"")) end'
  lines[#lines + 1] = '/run local t=UIParent:CreateTexture(nil,"OVERLAY") t:SetSize(64,64) t:SetPoint("CENTER") t:SetTexture("'
    .. string.gsub(MEDIA_PATH, "\\", "\\\\") .. 'Arrow") t:SetVertexColor(0.3,0.7,1)'
  return lines
end

ns.UI.Icons = Icons
return Icons
