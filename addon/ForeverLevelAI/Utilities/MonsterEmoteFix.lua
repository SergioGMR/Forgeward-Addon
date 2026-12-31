-- Forever Leveling AI - Monster & Raid Boss Emote Format Fix (Lua 5.1)
-- Escapes malformed % tokens in monster/boss emotes while preserving valid %s and %%,
-- guarded with issecretvalue for Midnight 16001 safety.
local ADDON_NAME, ns = ...
ns = ns or {}
ns.Utilities = ns.Utilities or {}

local MonsterEmoteFix = {
  _initialized = false,
  _filterFn = nil,
}

local EMOTE_EVENTS = {
  "CHAT_MSG_MONSTER_EMOTE",
  "CHAT_MSG_RAID_BOSS_EMOTE",
  "CHAT_MSG_MONSTER_SAY",
  "CHAT_MSG_MONSTER_YELL",
  "CHAT_MSG_RAID_BOSS_WHISPER",
}

local function isSecret(v)
  return issecretvalue and issecretvalue(v) or false
end

function MonsterEmoteFix:SanitizeEmote(msg)
  if isSecret(msg) then
    return msg
  end
  if type(msg) ~= "string" then
    return msg
  end
  if not strfind(msg, "%", 1, true) then
    return msg
  end

  local out = {}
  local i = 1
  local len = strlen(msg)
  while i <= len do
    local ch = strsub(msg, i, i)
    if ch == "%" then
      local nextCh = (i < len) and strsub(msg, i + 1, i + 1) or ""
      if nextCh == "%" or nextCh == "s" then
        tinsert(out, "%" .. nextCh)
        i = i + 2
      else
        -- Escape malformed standalone or invalid-specifier '%'
        tinsert(out, "%%")
        i = i + 1
      end
    else
      tinsert(out, ch)
      i = i + 1
    end
  end
  return table.concat(out)
end

function MonsterEmoteFix:Init()
  if self._initialized then return end
  self._initialized = true

  local function emoteFilter(_, event, msg, ...)
    if isSecret(msg) then
      return false, msg, ...
    end
    local fixed = self:SanitizeEmote(msg)
    return false, fixed, ...
  end

  self._filterFn = emoteFilter
  if ChatFrame_AddMessageEventFilter then
    for _, ev in ipairs(EMOTE_EVENTS) do
      ChatFrame_AddMessageEventFilter(ev, emoteFilter)
    end
  end
end

ns.Utilities.MonsterEmoteFix = MonsterEmoteFix
