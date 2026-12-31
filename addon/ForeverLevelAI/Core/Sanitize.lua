-- ForeverLevelAI Core/Sanitize.lua
-- Strict WoW Lua 5.1 Midnight (16001) Secret Value Sanitizer & 64-bit Race Mask Helpers
-- Clean-room GPL-3.0-or-later implementation.

local ADDON_NAME, ns = ...
ns = ns or {}

local Sanitize = {}
ns.Sanitize = Sanitize

local type = type
local tonumber = tonumber
local tostring = tostring
local pcall = pcall
local math_floor = math.floor
local math_huge = math.huge
local string_gsub = string.gsub
local string_sub = string.sub
local string_find = string.find
local string_lower = string.lower

local function trimString(s)
  if type(strtrim) == "function" then
    return strtrim(s)
  end
  return (string_gsub(s, "^%s*(.-)%s*$", "%1"))
end

-- Check Midnight 16001 secret value/table predicates BEFORE any comparison,
-- arithmetic, concatenation, or indexing.
function Sanitize.IsSecret(v)
  local checkVal = _G and _G.issecretvalue or issecretvalue
  if type(checkVal) == "function" then
    local ok, res = pcall(checkVal, v)
    if ok and res then
      return true
    end
  end
  local checkTbl = _G and _G.issecrettable or issecrettable
  if type(checkTbl) == "function" then
    local ok, res = pcall(checkTbl, v)
    if ok and res then
      return true
    end
  end
  return false
end

function Sanitize.Public(v, default)
  if Sanitize.IsSecret(v) then
    return default
  end
  if v == nil then
    return default
  end
  return v
end

function Sanitize.SafeNum(v, default)
  if Sanitize.IsSecret(v) then
    return default
  end
  local t = type(v)
  if t == "number" then
    if v ~= v or v == math_huge or v == -math_huge then
      return default
    end
    return v
  end
  if t == "string" then
    local ok, n = pcall(tonumber, v)
    if ok and type(n) == "number" and n == n and n ~= math_huge and n ~= -math_huge then
      return n
    end
  end
  return default
end

function Sanitize.SafeStr(v, default)
  if Sanitize.IsSecret(v) then
    return default
  end
  local t = type(v)
  if t == "string" then
    return v
  end
  if t == "number" or t == "boolean" then
    return tostring(v)
  end
  return default
end

function Sanitize.SafeBool(v, default)
  if Sanitize.IsSecret(v) then
    return default
  end
  if type(v) == "boolean" then
    return v
  end
  return default
end

function Sanitize.SafeTable(v, default)
  if Sanitize.IsSecret(v) then
    return default
  end
  if type(v) == "table" then
    return v
  end
  return default
end

function Sanitize.SafeCall(fn, ...)
  if type(fn) ~= "function" then
    return false, nil
  end
  return pcall(fn, ...)
end

-- IEEE-754 double-safe bit math (exact up to 2^53 - 1).
-- NEVER uses 32-bit bit.band so WoW Forever Skyborne Alliance (raceId=33, 2^32=4294967296)
-- and Skyborne Horde (raceId=34, 2^33=8589934592) evaluate cleanly without overflow.
function Sanitize.RaceBit(raceId)
  local r = Sanitize.SafeNum(raceId)
  if not r or r < 1 or r > 53 or r ~= math_floor(r) then
    return 0
  end
  return 2 ^ (r - 1)
end

-- UnitRace numbers the WoW Forever Skyborne 95 (Alliance) and 96 (Horde); race masks and the export
-- contract give them 33 and 34. Anything else outside 1-34, a secret value included, is nil.
function Sanitize.RaceId(raw)
  local r = Sanitize.SafeNum(raw)
  if r == 95 then return 33 end
  if r == 96 then return 34 end
  if not r or r < 1 or r > 34 or r ~= math_floor(r) then
    return nil
  end
  return r
end

function Sanitize.HasRaceBit(mask64, raceId)
  local mask = Sanitize.SafeNum(mask64)
  local r = Sanitize.SafeNum(raceId)
  if not mask or not r then
    return false
  end
  if mask < 1 or r < 1 or r > 53 or r ~= math_floor(r) then
    return false
  end
  local divisor = 2 ^ (r - 1)
  return (math_floor(mask / divisor) % 2) == 1
end

function Sanitize.MatchesRaceMask(mask64, raceId)
  if Sanitize.IsSecret(mask64) then
    return false
  end
  if mask64 == nil then
    return true
  end
  local mask = Sanitize.SafeNum(mask64)
  if not mask or mask <= 0 then
    return true
  end
  return Sanitize.HasRaceBit(mask, raceId)
end

function Sanitize.HasClassBit(mask, classId)
  local m = Sanitize.SafeNum(mask)
  local c = Sanitize.SafeNum(classId)
  if not m or not c then
    return false
  end
  if m < 1 or c < 1 or c > 32 or c ~= math_floor(c) then
    return false
  end
  local divisor = 2 ^ (c - 1)
  return (math_floor(m / divisor) % 2) == 1
end

function Sanitize.MatchesClassMask(mask, classId)
  if Sanitize.IsSecret(mask) then
    return false
  end
  if mask == nil then
    return true
  end
  local m = Sanitize.SafeNum(mask)
  if not m or m <= 0 then
    return true
  end
  return Sanitize.HasClassBit(m, classId)
end

-- Canonicalize WoW Forever two-part character names (e.g. "Artur Pupa-Shadowstrike")
-- and hyphenated realms (e.g. "Artur Pupa-Forever-PvP").
-- Character names in Forever may contain spaces, never hyphens; realms may contain hyphens.
function Sanitize.CanonicalName(name, realm)
  local cleanName = Sanitize.SafeStr(name)
  if not cleanName then
    return nil
  end
  cleanName = string_gsub(trimString(cleanName), "%s+", " ")
  if cleanName == "" then
    return nil
  end

  local cleanRealm = Sanitize.SafeStr(realm)
  if cleanRealm then
    cleanRealm = string_gsub(trimString(cleanRealm), "%s+", " ")
    if cleanRealm == "" then
      cleanRealm = nil
    end
  end

  local dashPos = string_find(cleanName, "-", 1, true)
  local charPart = cleanName
  local embeddedRealm = nil
  if dashPos then
    charPart = trimString(string_sub(cleanName, 1, dashPos - 1))
    embeddedRealm = trimString(string_sub(cleanName, dashPos + 1))
    if embeddedRealm == "" then
      embeddedRealm = nil
    end
  end

  if charPart == "" then
    return nil
  end

  local finalRealm = cleanRealm or embeddedRealm
  if not finalRealm then
    local getRealm = _G and _G.GetRealmName or GetRealmName
    if type(getRealm) == "function" then
      local ok, r = pcall(getRealm)
      if ok then
        local safeR = Sanitize.SafeStr(r)
        if safeR then
          safeR = string_gsub(trimString(safeR), "%s+", " ")
          if safeR ~= "" then
            finalRealm = safeR
          end
        end
      end
    end
  end

  -- If both embeddedRealm and explicit cleanRealm were supplied and differ only in casing, prefer cleanRealm
  if embeddedRealm and cleanRealm then
    if string_lower(embeddedRealm) == string_lower(cleanRealm) then
      finalRealm = cleanRealm
    else
      finalRealm = cleanRealm
    end
  end

  if finalRealm then
    return charPart .. "-" .. finalRealm
  end
  return charPart
end

-- The bundled Manrope has no emoji and few symbols: the client draws an empty box for each missing one.
-- Of U+2100-2BFF and U+1F000-1FAFF these are all the three TTFs have (nav-and-firewall.test.ts reads them).
local FONT_SYMBOLS = {}
for _, r in ipairs({ { 0x2116 }, { 0x2122 }, { 0x2190, 0x2193 }, { 0x21B5 }, { 0x2202 }, { 0x2205 }, { 0x220F },
  { 0x2211, 0x2212 }, { 0x2215 }, { 0x221A }, { 0x221E }, { 0x222B }, { 0x2248 }, { 0x2260 }, { 0x2264, 0x2265 },
  { 0x25CA } }) do
  for u = r[1], r[2] or r[1] do FONT_SYMBOLS[u] = true end
end

-- Missing symbols that carry a meaning; true / false stand for the player's "yes" / "no".
local SYMBOL_TEXT = {}
for text, list in pairs({
  [true] = { 0x2713, 0x2714, 0x2705, 0x2611 }, [false] = { 0x2717, 0x2718, 0x274C, 0x2716 },
  ["!"] = { 0x26A0 }, ["*"] = { 0x2605, 0x2B50 }, ["•"] = { 0x25CF, 0x25A0, 0x25AA, 0x25C6, 0x25BA, 0x25B6 },
  ["→"] = { 0x279C, 0x2794, 0x27A1, 0x21D2, 0x27F6 }, ["↑"] = { 0x25B2 }, ["↓"] = { 0x25BC },
}) do
  for _, u in ipairs(list) do SYMBOL_TEXT[u] = text end
end

-- Figures and units the font lacks are written with letters it has, wherever they stand: no number gets lost.
local SPELLED = { [0x2103] = "°C", [0x2109] = "°F", [0x24EA] = "0", [0x24FF] = "0", [0x1F51F] = "10" }
for i, t in ipairs({ "1/7", "1/9", "1/10", "1/3", "2/3", "1/5", "2/5", "3/5", "4/5", "1/6", "5/6", "1/8", "3/8",
  "5/8", "7/8", "1/" }) do SPELLED[0x214F + i] = t end
for i, t in ipairs({ "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII", "L", "C", "D", "M" }) do
  SPELLED[0x215F + i], SPELLED[0x216F + i] = t, string.lower(t)
end
for i = 1, 20 do -- circled, in parentheses, with a full stop
  local t = tostring(i)
  SPELLED[0x245F + i], SPELLED[0x2473 + i], SPELLED[0x2487 + i] = t, t, t .. "."
end
for i = 1, 10 do -- double circled, white on black, and the three rows of dingbats
  local t = tostring(i)
  SPELLED[0x24F4 + i], SPELLED[0x24EA + i] = t, tostring(i + 10)
  SPELLED[0x2775 + i], SPELLED[0x277F + i], SPELLED[0x2789 + i] = t, t, t
end
for i = 1, 26 do -- letters in parentheses and circled
  local small, capital = string.char(96 + i), string.char(64 + i)
  SPELLED[0x249B + i], SPELLED[0x24B5 + i], SPELLED[0x24CF + i] = small, capital, small
end
SYMBOL_TEXT[0x2194] = "-"

local function codepoint(c)
  local n = string.byte(c, 1)
  n = n % (n >= 240 and 8 or n >= 224 and 16 or 32)
  for i = 2, #c do n = n * 64 + string.byte(c, i) % 64 end
  return n
end

-- Zero-width characters, variation selectors, keycap, skin tones and tags: dropped. Unusual spaces: a plain one.
local function plainCharacter(c)
  local u = codepoint(c)
  if (u >= 0x200B and u <= 0x200D) or u == 0x2060 or u == 0x20E3 or (u >= 0xFE00 and u <= 0xFE0F)
    or (u >= 0x1F3FB and u <= 0x1F3FF) or (u >= 0xE0000 and u <= 0xE007F) then
    return ""
  end
  if (u >= 0x2000 and u <= 0x200A) or u == 0x202F or u == 0x205F or u == 0x3000 then return " " end
end

-- Whether only markdown markers ("#", "-", "*", "+", ">", a bullet, "1.", "1)", a check box) stand before this point.
local function onlyMarkers(head)
  local before
  repeat
    before = head
    head = string_gsub(head, "^%s+", "")
    head = string_gsub(head, "^[#%*%-%+>]+", "")
    head = string_gsub(head, "^•", "")
    head = string_gsub(head, "^%d+[%.%)]", "")
    head = string_gsub(head, "^%[[ xX]?%]", "")
  until head == before
  return head == ""
end

-- A letter or figure of any language. The lead bytes left out are those of « » ¿ ¡ ° and of “ ” ’ … —.
local WORD_START, WORD_END = "^[%w\195-\225\227-\244]", "[\195-\225\227-\244][\128-\191]+$"
local OPENING, CLOSING = { "(", "[", "¡", "¿", "«", "“" }, { ")", "]", "»", "”", "…" }

-- Whether the text ends in a letter or figure, bold or quoted too; those of a colour code do not count.
local function endsInWord(out)
  local tail = string_gsub(string_sub(out, -20), "[%*_\"]+$", "")
  return not string_find(tail, "|c%x%x%x%x%x%x%x%x$") and (string_find(tail, "%w$") or string_find(tail, WORD_END)) ~= nil
end

local function startsWord(line, pos)
  local first = string_find(line, "[^%*_\"]", pos)
  return first ~= nil and string_find(line, WORD_START, first) ~= nil
end

-- Bold, italics and quotes open and close by turns: whether one is still open at the end of the text. A mark between
-- spaces, a bullet or a times sign, is neither.
local function isOpen(text, mark)
  local run = "%" .. mark .. "+"
  text = string_gsub(" " .. text, "%s" .. run .. "%s", "  ")
  local _, runs = string_gsub(text, run, "")
  return runs % 2 == 1
end

-- Nothing stands between an opening mark and its words. A mark right after a word or its punctuation closes, however
-- many there are before: one may be loose or come from another line.
local function opens(out)
  local last = string_sub(out, -1)
  if string_find(last, "[%*_\"]") then
    return not endsInWord(out) and not string_find(string_sub(out, -20), "[%.,;:!%?%)%]][%*_\"]+$") and isOpen(out, last)
  end
  for _, mark in ipairs(OPENING) do
    if string_sub(out, -#mark) == mark then return true end
  end
  return false
end

-- Nor between the words and what comes to close them: the end, a space, punctuation or a closing mark.
local function closes(out, line, pos)
  local char = string_sub(line, pos, pos)
  if char == "" or string_find(char, "[%s%.,;:!%?]") then return true end
  if string_find(char, "[%*_\"]") then return not startsWord(line, pos) and isOpen(out, char) end
  for _, mark in ipairs(CLOSING) do
    if string_sub(line, pos, pos + #mark - 1) == mark then return true end
  end
  return false
end

local function cleanLine(line, yes, no)
  local out, pos = "", 1
  while true do
    -- both symbol ranges start with one of these two UTF-8 lead bytes
    local s, e = string_find(line, "[\226\240][\128-\191]+", pos)
    if not s then break end
    local c = string_sub(line, s, e)
    local u = codepoint(c)
    out = out .. string_sub(line, pos, s - 1)
    pos = e + 1
    if not ((u >= 0x2100 and u <= 0x2BFF) or (u >= 0x1F000 and u <= 0x1FAFF)) or FONT_SYMBOLS[u] then
      out = out .. c
    elseif SPELLED[u] then
      local text = SPELLED[u]
      -- "2⅓" is "2 1/3", never "21/3"
      if string_find(string_sub(out, -1), "%d") and string_find(text, "^%d") then out = out .. " " end
      out = out .. text
      -- "①Uno" and "①**Uno**" are "1 Uno"; "1/" waits for its figure
      if text ~= "1/" and startsWord(line, pos) then out = out .. " " end
    elseif onlyMarkers(out) then
      -- a decoration at the start of a line, title or bullet goes with the space after it
      pos = string_find(line, "[^ \t]", pos) or #line + 1
      if pos <= #line and string_find(string_sub(out, -1), "[^%s%*]") then out = out .. " " end -- "1.✨ Uno"
    else
      local text = SYMBOL_TEXT[u]
      if text == true then text = yes elseif text == false then text = no end
      if text == yes or text == no then
        -- a word, apart from those on either side
        if endsInWord(out) then out = out .. " " end
        out = out .. text
        if startsWord(line, pos) then out = out .. " " end
      elseif text then
        out = out .. text
      elseif opens(out) then
        pos = string_find(line, "[^ \t]", pos) or #line + 1
      elseif closes(out, line, pos) then
        out = string_gsub(out, "[ \t]+$", "")
      elseif string_find(string_sub(out, -1), "%S") and string_find(line, "^[^%s|]", pos)
        and not string_find(string_sub(out, -10), "|c%x%x%x%x%x%x%x%x$") then
        out = out .. " " -- the symbol was all that kept the two apart
      end
    end
  end
  return out .. string_sub(line, pos)
end

-- Sanitize.FontText(text, yes, no) -> text the bundled font can draw. Letters, digits, {{...}} tokens and WoW link
-- and colour codes are left as they are.
function Sanitize.FontText(text, yes, no)
  if Sanitize.IsSecret(text) or type(text) ~= "string" then return "" end
  local tokens = {}
  local s = string_gsub(text, "{{.-}}", function(token)
    tokens[#tokens + 1] = token
    return "\001" .. #tokens .. "\002"
  end)
  s = string_gsub(s, "[\194-\244][\128-\191]+", plainCharacter)
  s = string_gsub(s, "[^\n]+", function(line) return cleanLine(line, yes or "yes", no or "no") end)
  return (string_gsub(s, "\001(%d+)\002", function(i) return tokens[tonumber(i)] end))
end

return Sanitize
