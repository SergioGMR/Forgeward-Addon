-- Forgeward - Strict Lua Hyperlink Entity Firewall (Lua 5.1)
-- Verifies {{item:ID|Name}}, {{quest:ID|Name}}, {{waypoint:map:x:y|Label}} against
-- ForeverLevelAI_CompendiumData / C_Item / C_QuestLog / C_Map before emitting clickable WoW links.
-- Strips unverified or hallucinated IDs into safe plain text and tracks exact counts.
local ADDON_NAME, ns = ...
ns = ns or {}
ns.UI = ns.UI or {}

local EntityFirewall = {}

local QUALITY_COLORS = {
  [0] = "ff9d9d9d",
  [1] = "ffffffff",
  [2] = "ff1eff00",
  [3] = "ff0070dd",
  [4] = "ffa335ee",
  [5] = "ffff8000",
  [6] = "ffe6cc80",
}

local function isSecret(v)
  return issecretvalue and issecretvalue(v) or false
end

local function isSecretTbl(v)
  return issecrettable and issecrettable(v) or false
end

local function stripWoWEscapes(text)
  if isSecret(text) or type(text) ~= "string" then
    return ""
  end
  local s = text
  -- Unwrap raw hyperlinks |H...|h[text]|h -> [text]
  s = gsub(s, "|H.-|h(.-)|h", "%1")
  -- Remove embedded textures and battle.net escape tokens
  s = gsub(s, "|T.-|t", "")
  s = gsub(s, "|K.-|k", "")
  -- Strip raw color codes
  s = gsub(s, "|c%x%x%x%x%x%x%x%x", "")
  s = gsub(s, "|r", "")
  -- Neutralize any remaining pipe characters
  s = gsub(s, "|", "")
  return s
end

local function lookupCompendiumItem(id)
  if ForeverLevelAI_Compendium and ForeverLevelAI_Compendium.GetItem then
    local ok, item = pcall(ForeverLevelAI_Compendium.GetItem, ForeverLevelAI_Compendium, id)
    if ok and type(item) == "table" and not isSecretTbl(item) then
      return item
    end
  end
  if type(ForeverLevelAI_CompendiumData) == "table" then
    local itemsTbl = ForeverLevelAI_CompendiumData.items or ForeverLevelAI_CompendiumData.Items
    if type(itemsTbl) == "table" then
      local direct = itemsTbl[id]
      if type(direct) == "table" then
        return direct
      end
    end
  end
  return nil
end

-- What the firewall needs of a quest is its level and whether it is a placeholder, both in the compendium's quest INDEX:
-- verifying a link must not load a quest band (a sub-addon of a few hundred KB) for a chat link. The index entry has no
-- id (the caller has it) and no text; without the index (hand-built data) the lookup falls back to the body.
local function lookupCompendiumQuest(id)
  local comp = ForeverLevelAI_Compendium
  if comp and comp.GetQuestInfo then
    local ok, info = pcall(comp.GetQuestInfo, comp, id)
    if ok and type(info) == "table" and not isSecretTbl(info) then
      return info
    end
  end
  if comp and comp.GetQuest then
    local ok, q = pcall(comp.GetQuest, comp, id)
    if ok and type(q) == "table" and not isSecretTbl(q) then
      return q
    end
  end
  if type(ForeverLevelAI_CompendiumData) == "table" then
    local questsTbl = ForeverLevelAI_CompendiumData.quests or ForeverLevelAI_CompendiumData.Quests
    if type(questsTbl) == "table" then
      local direct = rawget(questsTbl, id)
      if type(direct) == "table" then
        return direct
      end
    end
  end
  return nil
end

-- The label of a compendium record through the shared name module (core/Names.lua): neither kind carries text. A
-- synthetic record reads "Kind #id" for good (its id is invented or unverified, so the client is never asked); a
-- sourced one reads the client and is labelled by id until the client has it.
local function recordLabel(kind, record, id)
  local Names = ns.Names
  if Names and Names.ForRecord then
    return (Names.ForRecord(kind, record, id))
  end
  return (kind == "quest" and "Quest #" or "Item #") .. tostring(id)
end

function EntityFirewall:VerifyItem(itemId)
  local id = tonumber(itemId)
  if not id or id <= 0 or math.floor(id) ~= id then
    return false, nil
  end

  local compItem = lookupCompendiumItem(id)
  if compItem then
    return true, {
      id = id,
      name = stripWoWEscapes(recordLabel("item", compItem, id)),
      quality = tonumber(compItem.quality) or 1,
    }
  end

  -- An id the compendium does not know is verified by the client alone and no load is requested for it
  -- (noRequest). Note that GetItemInfo / GetItemNameByID may still query the server for an item that is not cached.
  local Names = ns.Names
  if Names then
    local name, loaded, quality = Names.ItemName(id, { noRequest = true })
    if loaded then
      return true, {
        id = id,
        name = stripWoWEscapes(name),
        quality = tonumber(quality) or 1,
      }
    end
  end

  return false, nil
end

function EntityFirewall:VerifyQuest(questId)
  local id = tonumber(questId)
  if not id or id <= 0 or math.floor(id) ~= id then
    return false, nil
  end

  local compQuest = lookupCompendiumQuest(id)
  if compQuest then
    -- Sourced quests carry no title (Blizzard text is not distributed): the client's title, else "Quest #id".
    return true, {
      id = id,
      title = stripWoWEscapes(recordLabel("quest", compQuest, id)),
      level = tonumber(compQuest.level) or 1,
    }
  end

  -- An id the compendium does not know is verified by the client alone, and the client is not asked to load the
  -- quest (noRequest).
  local Names = ns.Names
  if Names then
    local title, loaded = Names.QuestTitle(id, { noRequest = true })
    if loaded then
      return true, {
        id = id,
        title = stripWoWEscapes(title),
        level = 1,
      }
    end
  end

  if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
    local ok, done = pcall(C_QuestLog.IsQuestFlaggedCompleted, id)
    if ok and not isSecret(done) and done == true then
      return true, {
        id = id,
        title = "Quest #" .. tostring(id),
        level = 1,
      }
    end
  end

  return false, nil
end

function EntityFirewall:VerifyWaypoint(mapId, x, y)
  local mid = tonumber(mapId)
  local nx = tonumber(x)
  local ny = tonumber(y)
  if not mid or mid <= 0 or math.floor(mid) ~= mid then
    return false, nil
  end
  if not nx or not ny or nx < 0 or nx > 100 or ny < 0 or ny > 100 then
    return false, nil
  end

  local Names = ns.Names
  if Names then
    local mapName, loaded = Names.MapName(mid)
    if loaded then
      return true, {
        mapId = mid,
        x = nx,
        y = ny,
        zoneName = stripWoWEscapes(mapName),
      }
    end
  end

  return false, nil
end

function EntityFirewall:Process(rawText)
  if isSecret(rawText) or type(rawText) ~= "string" then
    return {
      text = "",
      verifiedCount = 0,
      strippedCount = 0,
      verified = {},
      stripped = {},
    }
  end

  -- First extract {{...}} tokens via placeholder replacement so raw pipe escapes
  -- outside tokens are neutralized without corrupting token syntax {{kind:id|Label}}.
  local tokens = {}
  local withPlaceholders = gsub(rawText, "{{(.-)}}", function(inner)
    local idx = #tokens + 1
    tokens[idx] = inner
    return "\001FLAITOK" .. tostring(idx) .. "\002"
  end)

  local sanitizedBase = stripWoWEscapes(withPlaceholders)

  local verifiedCount = 0
  local strippedCount = 0
  local verified = {}
  local stripped = {}

  local finalText = gsub(sanitizedBase, "\001FLAITOK(%d+)\002", function(idxStr)
    local inner = tokens[tonumber(idxStr)] or ""
    local spec, label = strmatch(inner, "^([^|]+)|(.*)$")
    if not spec then
      spec = inner
      label = ""
    end
    local safeLabel = stripWoWEscapes(strtrim(label or ""))

    -- {{item:ID|Name}}
    local itemIdStr = strmatch(spec, "^item:(%d+)$")
    if itemIdStr then
      local ok, meta = self:VerifyItem(itemIdStr)
      if ok and meta then
        verifiedCount = verifiedCount + 1
        local display = (safeLabel ~= "") and safeLabel or meta.name
        local color = QUALITY_COLORS[meta.quality] or QUALITY_COLORS[1]
        tinsert(verified, { kind = "item", id = meta.id, label = display })
        return "|c" .. color .. "|Hitem:" .. tostring(meta.id) .. "|h[" .. display .. "]|h|r"
      else
        strippedCount = strippedCount + 1
        local fallback = (safeLabel ~= "") and safeLabel or "Unknown Item"
        tinsert(stripped, { kind = "item", id = tonumber(itemIdStr), label = fallback })
        return fallback
      end
    end

    -- {{quest:ID|Name}}
    local questIdStr = strmatch(spec, "^quest:(%d+)$")
    if questIdStr then
      local ok, meta = self:VerifyQuest(questIdStr)
      if ok and meta then
        verifiedCount = verifiedCount + 1
        local display = (safeLabel ~= "") and safeLabel or meta.title
        tinsert(verified, { kind = "quest", id = meta.id, label = display })
        return "|cffffff00|Hquest:" .. tostring(meta.id) .. ":" .. tostring(meta.level) .. "|h[" .. display .. "]|h|r"
      else
        strippedCount = strippedCount + 1
        local fallback = (safeLabel ~= "") and safeLabel or "Unknown Quest"
        tinsert(stripped, { kind = "quest", id = tonumber(questIdStr), label = fallback })
        return fallback
      end
    end

    -- {{waypoint:map:x:y|Label}}
    local mapStr, xStr, yStr = strmatch(spec, "^waypoint:(%-?%d+):(%-?[%d%.]+):(%-?[%d%.]+)$")
    if mapStr and xStr and yStr then
      local ok, meta = self:VerifyWaypoint(mapStr, xStr, yStr)
      if ok and meta then
        verifiedCount = verifiedCount + 1
        local display = (safeLabel ~= "") and safeLabel or meta.zoneName
        tinsert(verified, { kind = "waypoint", mapId = meta.mapId, x = meta.x, y = meta.y, label = display })
        return "|cff33ccff|Hflai:waypoint:" .. mapStr .. ":" .. xStr .. ":" .. yStr .. "|h[" .. display .. " (" .. xStr .. ", " .. yStr .. ")]|h|r"
      else
        strippedCount = strippedCount + 1
        local fallback = (safeLabel ~= "") and safeLabel or "Unverified Waypoint"
        tinsert(stripped, { kind = "waypoint", mapId = tonumber(mapStr), label = fallback })
        return fallback
      end
    end

    -- Unknown or malformed token: strip safely to plain text
    strippedCount = strippedCount + 1
    local fallback = (safeLabel ~= "") and safeLabel or stripWoWEscapes(spec)
    tinsert(stripped, { kind = "unknown", raw = spec, label = fallback })
    return fallback
  end)

  return {
    text = finalText,
    verifiedCount = verifiedCount,
    strippedCount = strippedCount,
    verified = verified,
    stripped = stripped,
  }
end

-- Every piece of advice passes here before it is shown: the symbols the font lacks are removed or spelled out.
local function fontText(text)
  local Sanitize, T = ns.Sanitize, ns.V5 and ns.V5.T
  if not (Sanitize and Sanitize.FontText) then return text end
  if T then return Sanitize.FontText(text, T("sí", "yes"), "no") end
  return Sanitize.FontText(text)
end

function EntityFirewall:FilterRecommendation(rec)
  if type(rec) ~= "table" then
    return nil
  end
  local md = rec.summaryMarkdown or rec.text or ""
  local processed = self:Process(md)
  local title = rec.title
  local provider = ns.Sanitize and ns.Sanitize.SafeStr(rec.providerId)
  if not title and (provider == "flai-coach" or provider == "flai-mcp") then
    local labels = ns.L or {}
    title = rec.proposedWeightDelta and (labels.COACH_ADJUSTMENT or "Route adjustment")
      or (labels.COACH_ADVICE or "Coach advice")
  end
  title = fontText(stripWoWEscapes(title or "Recommendation"))
  return {
    id = rec.id,
    providerId = provider,
    createdAt = rec.createdAt,
    title = string.find(title, "%S") and title or "Recommendation",
    renderedText = fontText(processed.text),
    verifiedCount = processed.verifiedCount,
    strippedCount = processed.strippedCount,
    verified = processed.verified,
    stripped = processed.stripped,
    confidence = tonumber(rec.confidence) or 0,
    proposedWeightDelta = rec.proposedWeightDelta,
  }
end

ns.UI.EntityFirewall = EntityFirewall
ns.EntityFirewall = EntityFirewall
