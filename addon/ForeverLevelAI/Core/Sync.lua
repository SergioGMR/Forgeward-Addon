-- ForeverLevelAI Core/Sync.lua
-- SavedVariables writer, LoadOnDemand ForeverLevelAI_Sync inbox loader,
-- and FLAI1: RFC 1951 raw DEFLATE + Base64URL + JSON Clipboard bridge
-- Clean-room GPL-3.0-or-later implementation (Strict WoW Lua 5.1).

local ADDON_NAME, ns = ...
ns = ns or {}

local Sanitize = ns.Sanitize
local Collect = ns.Collect
local Sync = {}
ns.Sync = Sync

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local error = error
local math_floor = math.floor
local string_byte = string.byte
local string_char = string.char
local string_sub = string.sub
local string_find = string.find
local string_format = string.format
local table_insert = table.insert
local table_concat = table.concat
local table_sort = table.sort

Sync.CLIPBOARD_PREFIX = "FLAI1:"
-- charKey -> the section hashes the session's deltas are against (see WriteSavedVariables)
Sync._sessionBase = {}
-- The companion inflates at most 1 MiB (packages/shared-schema/src/character.ts MAX_INFLATED_BYTES): a longer JSON could
-- never be imported, so EncodeClipboard refuses it instead of producing a payload that fails on the other side. A field so
-- the refusal can be tested without building a megabyte.
Sync.MAX_PAYLOAD_JSON_BYTES = 1024 * 1024
-- The longest text a decode accepts: the prefix plus base64url of 1 MiB of JSON in stored blocks (about 1,398,214 characters).
-- A longer paste cannot be something this addon exported, and is refused before any work (a decode costs time and memory
-- in proportion to its input, and the input is whatever the user pasted).
Sync.MAX_CLIPBOARD_CHARS = 1400000
-- decodeJson stops at this nesting: a snapshot is 5 levels deep, and an explicit cap beats a stack overflow.
local MAX_JSON_DEPTH = 64

-- Trims whitespace in one pass from each end (the pattern "^%s*(.-)%s*$" is quadratic on a long run of spaces).
local function trimLinear(s)
  local first = string_find(s, "%S")
  if not first then return "" end
  local last = #s
  while last > first do
    local b = string_byte(s, last)
    if b == 32 or (b >= 9 and b <= 13) then last = last - 1 else break end
  end
  return string_sub(s, first, last)
end

-- ============================================================================
-- Base64URL (RFC 4648 Section 5, unpadded)
-- ============================================================================
local B64_ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
local B64_ENC = {}
local B64_DEC = {}
for i = 0, 63 do
  local ch = string_sub(B64_ALPHABET, i + 1, i + 1)
  B64_ENC[i] = ch
  B64_DEC[string_byte(ch)] = i
end
-- Also accept standard base64 + / if pasted
B64_DEC[string_byte("+")] = 62
B64_DEC[string_byte("/")] = 63

local function base64UrlEncode(data)
  local out = {}
  local len = #data
  local i = 1
  while i <= len do
    local b1 = string_byte(data, i) or 0
    local b2 = string_byte(data, i + 1)
    local b3 = string_byte(data, i + 2)
    local n = b1 * 65536 + (b2 or 0) * 256 + (b3 or 0)
    local c1 = math_floor(n / 262144) % 64
    local c2 = math_floor(n / 4096) % 64
    local c3 = math_floor(n / 64) % 64
    local c4 = n % 64
    table_insert(out, B64_ENC[c1])
    table_insert(out, B64_ENC[c2])
    if b2 ~= nil then
      table_insert(out, B64_ENC[c3])
    end
    if b3 ~= nil then
      table_insert(out, B64_ENC[c4])
    end
    i = i + 3
  end
  return table_concat(out)
end

local function base64UrlDecode(str)
  local out = {}
  local vals = {}
  for i = 1, #str do
    local b = string_byte(str, i)
    if b ~= 61 and b ~= 32 and b ~= 10 and b ~= 13 and b ~= 9 then -- ignore '=' and whitespace
      local v = B64_DEC[b]
      if v == nil then
        error("Invalid base64url character at position " .. tostring(i))
      end
      table_insert(vals, v)
    end
  end
  local nvals = #vals
  local i = 1
  while i <= nvals do
    local v1 = vals[i] or 0
    local v2 = vals[i + 1]
    local v3 = vals[i + 2]
    local v4 = vals[i + 3]
    if v2 == nil then
      break
    end
    local triple = v1 * 262144 + v2 * 4096 + (v3 or 0) * 64 + (v4 or 0)
    table_insert(out, string_char(math_floor(triple / 65536) % 256))
    if v3 ~= nil then
      table_insert(out, string_char(math_floor(triple / 256) % 256))
    end
    if v4 ~= nil then
      table_insert(out, string_char(triple % 256))
    end
    i = i + 4
  end
  return table_concat(out)
end

-- ============================================================================
-- RFC 1951 Raw DEFLATE (Stored Blocks Encoder) & Full RFC 1951 Raw INFLATE Decoder
-- Pure WoW Lua 5.1: interops seamlessly with Node zlib deflateRawSync/inflateRawSync!
-- ============================================================================
local function deflateRawStored(data)
  local out = {}
  local len = #data
  if len == 0 then
    -- Single final empty stored block: BFINAL=1, BTYPE=00, LEN=0, NLEN=0xFFFF
    return string_char(1, 0, 0, 255, 255)
  end
  local pos = 1
  while pos <= len do
    local chunkEnd = pos + 65534
    if chunkEnd > len then
      chunkEnd = len
    end
    local chunkLen = chunkEnd - pos + 1
    local isFinal = (chunkEnd == len) and 1 or 0
    local lo = chunkLen % 256
    local hi = math_floor(chunkLen / 256)
    table_insert(out, string_char(isFinal, lo, hi, 255 - lo, 255 - hi))
    table_insert(out, string_sub(data, pos, chunkEnd))
    pos = chunkEnd + 1
  end
  return table_concat(out)
end

local LEN_BASE = {
  3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
  35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258,
}
local LEN_EXTRA = {
  0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
  3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0,
}
local DIST_BASE = {
  1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193,
  257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
}
local DIST_EXTRA = {
  0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
  7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13,
}
local CL_ORDER = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 }

local function buildHuffmanTree(lengths, numSyms)
  local blCount = {}
  local maxBits = 0
  for i = 0, numSyms - 1 do
    local l = lengths[i] or 0
    if l > 0 then
      blCount[l] = (blCount[l] or 0) + 1
      if l > maxBits then
        maxBits = l
      end
    end
  end

  local nextCode = {}
  local code = 0
  for bits = 1, maxBits do
    code = (code + (blCount[bits - 1] or 0)) * 2
    nextCode[bits] = code
  end

  local tableByLen = {}
  for bits = 1, maxBits do
    tableByLen[bits] = {}
  end

  for sym = 0, numSyms - 1 do
    local l = lengths[sym] or 0
    if l > 0 then
      local c = nextCode[l]
      nextCode[l] = c + 1
      tableByLen[l][c] = sym
    end
  end

  return { byLen = tableByLen, maxBits = maxBits }
end

local FIXED_LITLEN_TREE
local FIXED_DIST_TREE
do
  local ll = {}
  for i = 0, 143 do ll[i] = 8 end
  for i = 144, 255 do ll[i] = 9 end
  for i = 256, 279 do ll[i] = 7 end
  for i = 280, 287 do ll[i] = 8 end
  FIXED_LITLEN_TREE = buildHuffmanTree(ll, 288)

  local dl = {}
  for i = 0, 31 do dl[i] = 5 end
  FIXED_DIST_TREE = buildHuffmanTree(dl, 32)
end

local function inflateRaw(data)
  local dataLen = #data
  local pos = 1
  local bitBuf = 0
  local bitCount = 0

  local function readBits(n)
    if n == 0 then
      return 0
    end
    while bitCount < n do
      if pos > dataLen then
        error("Unexpected EOF in deflate stream")
      end
      local b = string_byte(data, pos)
      pos = pos + 1
      bitBuf = bitBuf + b * (2 ^ bitCount)
      bitCount = bitCount + 8
    end
    local mod = 2 ^ n
    local val = bitBuf % mod
    bitBuf = math_floor(bitBuf / mod)
    bitCount = bitCount - n
    return val
  end

  local function alignByte()
    bitBuf = 0
    bitCount = 0
  end

  local function decodeSym(tree)
    local code = 0
    local byLen = tree.byLen
    for len = 1, tree.maxBits do
      code = code * 2 + readBits(1)
      local bucket = byLen[len]
      if bucket then
        local sym = bucket[code]
        if sym ~= nil then
          return sym
        end
      end
    end
    error("Invalid Huffman code in deflate stream")
  end

  local outBytes = {}
  local outLen = 0
  local maxOut = 1024 * 1024

  local function emitByte(b)
    outLen = outLen + 1
    if outLen > maxOut then
      error("Inflate output exceeds safety limit")
    end
    outBytes[outLen] = string_char(b)
  end

  local function decodeBlock(litTree, distTree)
    while true do
      local sym = decodeSym(litTree)
      if sym < 256 then
        emitByte(sym)
      elseif sym == 256 then
        break
      elseif sym <= 285 then
        local lIdx = sym - 256
        local length = LEN_BASE[lIdx] + readBits(LEN_EXTRA[lIdx])
        local dSym = decodeSym(distTree)
        if dSym > 29 then
          error("Invalid distance symbol in deflate stream")
        end
        local dist = DIST_BASE[dSym + 1] + readBits(DIST_EXTRA[dSym + 1])
        if dist > outLen then
          error("Invalid LZ77 back-reference distance")
        end
        for _ = 1, length do
          outLen = outLen + 1
          if outLen > maxOut then
            error("Inflate output exceeds safety limit")
          end
          outBytes[outLen] = outBytes[outLen - dist]
        end
      else
        error("Invalid literal/length symbol in deflate stream")
      end
    end
  end

  local isFinal = 0
  while isFinal == 0 do
    isFinal = readBits(1)
    local btype = readBits(2)
    if btype == 0 then
      alignByte()
      if pos + 3 > dataLen then
        error("Truncated stored block header")
      end
      local b1, b2, b3, b4 = string_byte(data, pos, pos + 3)
      pos = pos + 4
      local len = b1 + b2 * 256
      local nlen = b3 + b4 * 256
      if len + nlen ~= 65535 then
        error("Corrupted stored block LEN/NLEN mismatch")
      end
      if pos + len - 1 > dataLen then
        error("Truncated stored block payload")
      end
      for i = pos, pos + len - 1 do
        emitByte(string_byte(data, i))
      end
      pos = pos + len
    elseif btype == 1 then
      decodeBlock(FIXED_LITLEN_TREE, FIXED_DIST_TREE)
    elseif btype == 2 then
      local hlit = readBits(5) + 257
      local hdist = readBits(5) + 1
      local hclen = readBits(4) + 4
      local clLengths = {}
      for i = 0, 18 do
        clLengths[i] = 0
      end
      for i = 1, hclen do
        clLengths[CL_ORDER[i]] = readBits(3)
      end
      local clTree = buildHuffmanTree(clLengths, 19)
      local totalCodes = hlit + hdist
      local allLengths = {}
      local idx = 0
      while idx < totalCodes do
        local sym = decodeSym(clTree)
        if sym < 16 then
          allLengths[idx] = sym
          idx = idx + 1
        elseif sym == 16 then
          local rep = readBits(2) + 3
          local prev = (idx > 0) and allLengths[idx - 1] or 0
          for _ = 1, rep do
            allLengths[idx] = prev
            idx = idx + 1
          end
        elseif sym == 17 then
          local rep = readBits(3) + 3
          for _ = 1, rep do
            allLengths[idx] = 0
            idx = idx + 1
          end
        elseif sym == 18 then
          local rep = readBits(7) + 11
          for _ = 1, rep do
            allLengths[idx] = 0
            idx = idx + 1
          end
        else
          error("Invalid code-length symbol")
        end
      end
      local litLengths = {}
      for i = 0, hlit - 1 do
        litLengths[i] = allLengths[i] or 0
      end
      local distLengths = {}
      for i = 0, hdist - 1 do
        distLengths[i] = allLengths[hlit + i] or 0
      end
      local dynLit = buildHuffmanTree(litLengths, hlit)
      local dynDist = buildHuffmanTree(distLengths, hdist)
      decodeBlock(dynLit, dynDist)
    else
      error("Invalid deflate block type 3")
    end
  end

  return table_concat(outBytes)
end

-- ============================================================================
-- Compact JSON Encoder & Decoder (Strict WoW Lua 5.1)
-- ============================================================================
local KNOWN_ARRAY_KEYS = {
  equippedGear = true,
  bags = true,
  bank = true,
  questLog = true,
  completedQuests = true,
  knownFlightNodes = true,
  professions = true,
  objectives = true,
  bonusIds = true,
  knownRecipes = true,
  knownAbilities = true,
  reasons = true,
  recommendations = true,
}

local function escapeJsonStr(s)
  local out = {}
  table_insert(out, "\"")
  for i = 1, #s do
    local b = string_byte(s, i)
    if b == 34 then
      table_insert(out, "\\\"")
    elseif b == 92 then
      table_insert(out, "\\\\")
    elseif b == 8 then
      table_insert(out, "\\b")
    elseif b == 12 then
      table_insert(out, "\\f")
    elseif b == 10 then
      table_insert(out, "\\n")
    elseif b == 13 then
      table_insert(out, "\\r")
    elseif b == 9 then
      table_insert(out, "\\t")
    elseif b < 32 then
      table_insert(out, string_format("\\u%04x", b))
    else
      table_insert(out, string_char(b))
    end
  end
  table_insert(out, "\"")
  return table_concat(out)
end

local function isLuaArray(tbl, keyHint)
  local count = 0
  local maxIdx = 0
  for k, _ in pairs(tbl) do
    if type(k) ~= "number" or k < 1 or k ~= math_floor(k) then
      return false, 0
    end
    count = count + 1
    if k > maxIdx then
      maxIdx = k
    end
  end
  if count == 0 then
    return keyHint ~= nil and KNOWN_ARRAY_KEYS[keyHint] == true, 0
  end
  return count == maxIdx, count
end

local function encodeJsonValue(val, keyHint)
  if Sanitize.IsSecret(val) or val == nil then
    return "null"
  end
  local t = type(val)
  if t == "boolean" then
    return val and "true" or "false"
  elseif t == "number" then
    if val ~= val or val == math.huge or val == -math.huge then
      return "null"
    end
    if val == math_floor(val) then
      return string_format("%.0f", val)
    end
    return tostring(val)
  elseif t == "string" then
    return escapeJsonStr(val)
  elseif t == "table" then
    local isArr, len = isLuaArray(val, keyHint)
    if isArr then
      local parts = {}
      for i = 1, len do
        parts[i] = encodeJsonValue(val[i], nil)
      end
      return "[" .. table_concat(parts, ",") .. "]"
    end
    local keys = {}
    for k, v in pairs(val) do
      if not Sanitize.IsSecret(k) and not Sanitize.IsSecret(v) and v ~= nil then
        table_insert(keys, tostring(k))
      end
    end
    table_sort(keys)
    local parts = {}
    for i = 1, #keys do
      local k = keys[i]
      local v = val[k]
      if v == nil then
        local nk = tonumber(k)
        if nk ~= nil then v = val[nk] end
      end
      parts[i] = escapeJsonStr(k) .. ":" .. encodeJsonValue(v, k)
    end
    return "{" .. table_concat(parts, ",") .. "}"
  end
  return "null"
end

local function decodeJson(src)
  local len = #src
  local pos = 1
  local depth = 0
  if string_find(src, string_char(0), 1, true) then
    error("JSON contains a NUL byte", 0)
  end

  local function skipWs()
    while pos <= len do
      local b = string_byte(src, pos)
      if b == 32 or b == 9 or b == 10 or b == 13 then
        pos = pos + 1
      else
        break
      end
    end
  end

  local parseValue

  local function parseString()
    pos = pos + 1 -- skip opening '"'
    local out = {}
    while pos <= len do
      local b = string_byte(src, pos)
      pos = pos + 1
      if b == 34 then -- '"'
        return table_concat(out)
      elseif b == 92 then -- '\'
        local esc = string_byte(src, pos)
        pos = pos + 1
        if esc == 34 then table_insert(out, "\"")
        elseif esc == 92 then table_insert(out, "\\")
        elseif esc == 47 then table_insert(out, "/")
        elseif esc == 98 then table_insert(out, "\b")
        elseif esc == 102 then table_insert(out, "\f")
        elseif esc == 110 then table_insert(out, "\n")
        elseif esc == 114 then table_insert(out, "\r")
        elseif esc == 116 then table_insert(out, "\t")
        elseif esc == 117 then
          local hex = string_sub(src, pos, pos + 3)
          pos = pos + 4
          local cp = tonumber(hex, 16) or 63
          if cp < 128 then
            table_insert(out, string_char(cp))
          else
            table_insert(out, "?")
          end
        else
          error("Invalid JSON escape")
        end
      elseif b < 32 then
        error("Raw control character in a JSON string", 0)
      else
        table_insert(out, string_char(b))
      end
    end
    error("Unterminated JSON string")
  end

  local function parseNumber()
    local start = pos
    if string_byte(src, pos) == 45 then pos = pos + 1 end
    while pos <= len do
      local b = string_byte(src, pos)
      if (b >= 48 and b <= 57) or b == 46 or b == 101 or b == 69 or b == 43 or b == 45 then
        pos = pos + 1
      else
        break
      end
    end
    local num = tonumber(string_sub(src, start, pos - 1))
    if num == nil then
      error("Invalid JSON number at " .. tostring(start))
    end
    return num
  end

  local function parseArray()
    pos = pos + 1 -- skip '['
    local arr = {}
    skipWs()
    if string_byte(src, pos) == 93 then -- ']'
      pos = pos + 1
      return arr
    end
    while pos <= len do
      table_insert(arr, parseValue())
      skipWs()
      local b = string_byte(src, pos)
      if b == 44 then -- ','
        pos = pos + 1
        skipWs()
      elseif b == 93 then -- ']'
        pos = pos + 1
        return arr
      else
        error("Expected ',' or ']' in JSON array at " .. tostring(pos))
      end
    end
    error("Unterminated JSON array")
  end

  local function parseObject()
    pos = pos + 1 -- skip '{'
    local obj = {}
    skipWs()
    if string_byte(src, pos) == 125 then -- '}'
      pos = pos + 1
      return obj
    end
    while pos <= len do
      skipWs()
      if string_byte(src, pos) ~= 34 then
        error("Expected string key in JSON object at " .. tostring(pos))
      end
      local key = parseString()
      skipWs()
      if string_byte(src, pos) ~= 58 then -- ':'
        error("Expected ':' in JSON object at " .. tostring(pos))
      end
      pos = pos + 1
      obj[key] = parseValue()
      skipWs()
      local b = string_byte(src, pos)
      if b == 44 then -- ','
        pos = pos + 1
      elseif b == 125 then -- '}'
        pos = pos + 1
        return obj
      else
        error("Expected ',' or '}' in JSON object at " .. tostring(pos))
      end
    end
    error("Unterminated JSON object")
  end

  parseValue = function()
    skipWs()
    local b = string_byte(src, pos)
    if b == 123 or b == 91 then
      depth = depth + 1
      if depth > MAX_JSON_DEPTH then
        error("JSON is nested too deeply", 0)
      end
      local value
      if b == 123 then value = parseObject() else value = parseArray() end
      depth = depth - 1
      return value
    elseif b == 34 then
      return parseString()
    elseif b == 116 and string_sub(src, pos, pos + 3) == "true" then
      pos = pos + 4
      return true
    elseif b == 102 and string_sub(src, pos, pos + 4) == "false" then
      pos = pos + 5
      return false
    elseif b == 110 and string_sub(src, pos, pos + 3) == "null" then
      pos = pos + 4
      return nil
    else
      return parseNumber()
    end
  end

  local value = parseValue()
  skipWs()
  if pos <= len then
    error("Unexpected data after the JSON value", 0)
  end
  return value
end

-- ============================================================================
-- Public Sync API
-- ============================================================================
function Sync:WriteSavedVariables(db, snapshot, prevHashes)
  local targetDb = Sanitize.SafeTable(db)
  if not targetDb then
    if type(_G.ForeverLevelAIDB) ~= "table" then
      _G.ForeverLevelAIDB = {}
    end
    targetDb = _G.ForeverLevelAIDB
  end

  local snap = Sanitize.SafeTable(snapshot)
  if not snap and Collect then
    snap = Collect:Snapshot()
  end
  if not snap then
    return targetDb, nil
  end

  targetDb.schemaVersion = 1
  targetDb.characters = Sanitize.SafeTable(targetDb.characters) or {}

  local charKey = Sanitize.CanonicalName(snap.name, snap.realm) or "Unknown-UnknownRealm"
  local hashes = Collect and Collect:ComputeSectionHashes(snap) or {}
  -- the delta is against what this character had stored (read before it is overwritten below); an explicit argument wins
  -- The base is fixed for the session: the hashes on disk when this session's first write came (the previous session's), so
  -- the login write and the logout write both describe what changed since the file the companion last read, not since each
  -- other. With nothing on disk the session's first capture is the base (and that first write has no delta).
  if prevHashes == nil then
    local base = Sync._sessionBase[charKey]
    if base == nil then
      local previous = Sanitize.SafeTable(targetDb.characters[charKey])
      base = previous and Sanitize.SafeTable(previous.hashes) or nil
      Sync._sessionBase[charKey] = base or hashes
    end
    if base ~= nil and base ~= hashes then prevHashes = base end
  end
  local entry = {
    schemaVersion = 1,
    updatedAt = snap.capturedAt or 0,
    snapshot = snap,
    hashes = hashes,
  }
  if prevHashes and Collect then
    entry.delta = Collect:DeltaSnapshot(prevHashes, snap)
  end
  if ns.Guide and ns.Guide.Export then
    local ok, guide = pcall(ns.Guide.Export, ns.Guide, snap)
    if ok then entry.guide = guide end
  end
  local advisor = ns.Engine and ns.Engine.GearAdvisor
  if Collect and snap == Collect.beforeLeave and Collect.beforeLeaveGear then
    entry.gearScan = Collect.beforeLeaveGear
  elseif advisor and advisor.Export then
    local ok, scan = pcall(advisor.Export, snap)
    if ok then entry.gearScan = scan end
  end

  -- The recipes the character knows (Core/Trades.lua), kept like gearScan outside the hashed sections: this entry is
  -- built fresh each write, so the previous scan is carried over (and repaired) and the lines read this session go on top.
  local previousEntry = Sanitize.SafeTable(targetDb.characters[charKey])
  local previousScan = previousEntry and previousEntry.recipeScan or nil
  local trades = ns.Trades
  if trades and trades.MergeRecipeScan then
    local ok, scan = pcall(trades.MergeRecipeScan, previousScan, charKey)
    if ok then entry.recipeScan = scan end
  elseif Sanitize.SafeTable(previousScan) then
    entry.recipeScan = previousScan
  end

  targetDb.characters[charKey] = entry
  targetDb.lastCharacter = charKey
  return targetDb, charKey
end

function Sync.PlayerKey()
  if type(UnitName) ~= "function" then return nil end
  local ok, name, realm = pcall(UnitName, "player")
  if not ok or not Sanitize.SafeStr(name) then return nil end
  realm = Sanitize.SafeStr(realm)
  if (not realm or realm == "") and type(GetRealmName) == "function" then
    local got, value = pcall(GetRealmName)
    if got then realm = Sanitize.SafeStr(value) end
  end
  return Sanitize.CanonicalName(name, realm)
end

-- Read-only view shared by the HUD, route card and coach list. A legacy v1
-- tray can be unaddressed. An addressed tray belongs to exactly one character.
function Sync.PlayerInbox()
  local raw = Sanitize.SafeTable(_G and _G.ForeverLevelAI_SyncData)
  if not raw or Sanitize.IsSecret(raw.characterKey) then return nil end
  if Sanitize.IsSecret(raw.schemaVersion) or Sanitize.IsSecret(raw.version) or Sanitize.IsSecret(raw.recommendations) then return nil end
  if raw.schemaVersion ~= nil and raw.version ~= nil and raw.schemaVersion ~= raw.version then return nil end
  local version = raw.schemaVersion
  if version == nil then version = raw.version end
  if version == nil then version = 1 end
  if version ~= 1 and version ~= 2 then return nil end
  if raw.characterKey == nil and version == 1 then return raw end
  if type(raw.characterKey) == "string" and raw.characterKey == Sync.PlayerKey() then
    return raw
  end
end

-- Battle.net never sees a character. The desktop computes bounded decisions
-- locally. Expire them after a day, a level-up or a change of character.
local function hintInt(n, max)
  if Sanitize.IsSecret(n) or type(n) ~= "number" or n ~= n or n < 1 or n > max or n ~= math_floor(n) then return nil end
  return n
end

-- A character may have enchanted the same item since the last export.
-- Recheck the comparison exclusions before giving a reward any extra score.
local function comparableGear(item)
  if Sanitize.IsSecret(item.enchantId) or Sanitize.IsSecret(item.bonusIds) or Sanitize.IsSecret(item.itemLink) then
    return false
  end
  if item.enchantId ~= nil and item.enchantId ~= 0 then return false end
  if item.bonusIds ~= nil and (type(item.bonusIds) ~= "table" or next(item.bonusIds) ~= nil) then return false end
  if item.itemLink ~= nil then
    if type(item.itemLink) ~= "string" then return false end
    local id, enchant = string.match(item.itemLink, "item:(%d+):([^:]*)")
    if tonumber(id) ~= item.itemId or (enchant ~= "" and enchant ~= "0") then return false end
  end
  return true
end

function Sync.RouteHints(snapshot)
  local raw = Sync.PlayerInbox()
  if not raw or not raw.characterKey or not Sanitize.SafeTable(snapshot) then return nil end
  local h = Sanitize.SafeTable(raw.routeHints)
  if not h or not hintInt(h.playerLevel, 70) or h.playerLevel ~= Sanitize.SafeNum(snapshot.level) then return nil end
  local now = type(GetServerTime) == "function" and GetServerTime() or (type(time) == "function" and time())
  local at = hintInt(h.createdAt, 9007199254740991)
  if not at or not Sanitize.SafeNum(now) or at > now or now - at >= 86400 then return nil end
  local quests = Sanitize.SafeTable(h.quests)
  if not quests or #quests < 1 or #quests > 40 then return nil end
  local equipped, result = {}, {}
  for _, item in ipairs(Sanitize.SafeTable(snapshot.equippedGear) or {}) do
    if Sanitize.SafeTable(item) and hintInt(item.slotId, 19) and hintInt(item.itemId, 2147483647) and comparableGear(item) then
      equipped[item.slotId] = item.itemId
    end
  end
  for i = 1, #quests do
    local q = Sanitize.SafeTable(quests[i])
    if not q or not hintInt(q.questId, 2147483647) or result[q.questId] then return nil end
    if Sanitize.IsSecret(q.defer) or type(q.defer) ~= "boolean" or Sanitize.IsSecret(q.xpEstimate)
      or (q.xpEstimate ~= nil and not hintInt(q.xpEstimate, 1000000)) or Sanitize.IsSecret(q.upgrade) then return nil end
    local row = { defer = q.defer, xp = q.xpEstimate }
    if q.upgrade ~= nil then
      local u = Sanitize.SafeTable(q.upgrade)
      if not u or not hintInt(u.slotId, 19) or not hintInt(u.equippedId, 2147483647)
        or not hintInt(u.rewardId, 2147483647) or not hintInt(u.levels, 20) then return nil end
      if equipped[u.slotId] == u.equippedId then row.levels, row.rewardId = u.levels, u.rewardId end
    end
    result[q.questId] = row
  end
  return result, at
end

-- The inbox the client has loaded (ForeverLevelAI_SyncData), cleaned, without asking the client to load anything. The second
-- result tells whether there is such data. LoadCompanionInbox loads the LoadOnDemand addon first.
function Sync:ReadCompanionInbox()
  local raw = Sanitize.SafeTable(_G and _G.ForeverLevelAI_SyncData)
  if not raw then
    return {
      version = 1,
      recommendations = {},
    }, false
  end

  -- strategyWeights keeps only what is a plain finite number under a text key (no secrets, no nested tables, no strings):
  -- the caller clamps the values to its limits
  local weights = Sanitize.SafeTable(raw.strategyWeights)
  local cleanWeights = nil
  if weights then
    cleanWeights = {}
    for key, value in pairs(weights) do
      local k = type(key) == "string" and Sanitize.SafeStr(key) or nil
      if k and type(value) == "number" and not Sanitize.IsSecret(value) and value == value
        and value ~= math.huge and value ~= -math.huge then
        cleanWeights[k] = value
      end
    end
  end

  return {
    version = Sanitize.SafeNum(raw.schemaVersion, Sanitize.SafeNum(raw.version, 1)),
    generatedAt = Sanitize.SafeNum(raw.generatedAt, Sanitize.SafeNum(raw.syncedAt, 0)),
    recommendations = Sanitize.SafeTable(raw.recommendations) or {},
    characterKey = Sanitize.SafeStr(raw.characterKey),
    strategyPreset = Sanitize.SafeStr(raw.strategyPreset),
    strategyWeights = cleanWeights,
    syncedAt = Sanitize.SafeNum(raw.syncedAt, 0),
  }, true
end

function Sync:LoadCompanionInbox()
  local loaded = false
  if type(C_AddOns) == "table" and type(C_AddOns.LoadAddOn) == "function" then
    local ok, res = pcall(C_AddOns.LoadAddOn, "ForeverLevelAI_Sync")
    if ok and Sanitize.SafeBool(res, false) then
      loaded = true
    end
  end

  local inbox, present = Sync:ReadCompanionInbox()
  if not present then return inbox, loaded end
  return inbox, true
end

-- What the user can be told, as data. Core stays UI-free: a failure is a code (a locale key) and its arguments; the English
-- text below is the format a locale file may replace (same placeholders, same order), and it is the message the functions
-- here return next to the code. UI/Shell.lua looks the code up in the language of the client.
Sync.ERROR_TEXT = {
  SYNC_ERR_UNREADABLE = "The text cannot be read.",
  SYNC_ERR_TOO_LARGE = "The payload is too large (%d characters; the addon exports at most %d).",
  SYNC_ERR_EMPTY = "The box is empty: paste a FLAI1: payload first.",
  SYNC_ERR_NO_PREFIX = "That is not a Forgeward payload: it must start with FLAI1:.",
  SYNC_ERR_EMPTY_BODY = "The payload is empty after FLAI1:.",
  SYNC_ERR_DAMAGED = "The payload is damaged or incomplete (%s).",
  SYNC_ERR_ADVICE_OWNER = "This advice belongs to another character.",
  SYNC_ERR_ADVICE = "Invalid advice. Copy the reply again in the companion.",
  SYNC_ERR_NOT_SNAPSHOT = "The payload decoded but is not a character snapshot (%s).",
  SYNC_ERR_EXPORT_TOO_LARGE = "The snapshot is too large to export (%d bytes of JSON; the companion accepts up to %d).",
  SYNC_ERR_NO_COLLECTOR = "the snapshot collector is not available",
  SYNC_WHY_NOT_TABLE = "it is not a table",
  SYNC_WHY_NO_NAME = "no valid character name",
  SYNC_WHY_NO_REALM = "no valid realm",
  SYNC_WHY_NO_LEVEL = "no valid level",
  SYNC_WHY_NOT_LIST = "%s is not a list",
}

-- false, the English message, the code and the arguments.
local function failure(code, ...)
  return false, string_format(Sync.ERROR_TEXT[code], ...), code, { ... }
end

-- EncodeClipboard without raising: the FLAI1: text, or nil plus the English message, the code and the arguments.
function Sync:EncodeClipboardChecked(payload)
  local tbl = Sanitize.SafeTable(payload)
  if not tbl then
    return nil, "Sync:EncodeClipboard requires a non-secret table payload"
  end
  local json = encodeJsonValue(tbl, nil)
  if #json > Sync.MAX_PAYLOAD_JSON_BYTES then
    local _, msg, code, args = failure("SYNC_ERR_EXPORT_TOO_LARGE", #json, Sync.MAX_PAYLOAD_JSON_BYTES)
    return nil, msg, code, args
  end
  local deflated = deflateRawStored(json)
  return Sync.CLIPBOARD_PREFIX .. base64UrlEncode(deflated)
end

function Sync:EncodeClipboard(payload)
  local encoded, msg = Sync:EncodeClipboardChecked(payload)
  if not encoded then
    error(msg, 0)
  end
  return encoded
end

function Sync:DecodeClipboard(encoded)
  local s = Sanitize.SafeStr(encoded)
  if not s then
    error("Sync:DecodeClipboard requires a non-secret string")
  end
  if #s > Sync.MAX_CLIPBOARD_CHARS then
    error(string_format("The payload is too large (%d characters; at most %d).", #s, Sync.MAX_CLIPBOARD_CHARS), 0)
  end
  s = trimLinear(s)
  local prefixLen = #Sync.CLIPBOARD_PREFIX
  if string_sub(s, 1, prefixLen) ~= Sync.CLIPBOARD_PREFIX then
    error("Invalid clipboard payload: missing FLAI1: prefix")
  end
  local body = string_sub(s, prefixLen + 1)
  if #body == 0 then
    error("Invalid clipboard payload: empty body")
  end
  local raw = base64UrlDecode(body)
  local inflated = inflateRaw(raw)
  return decodeJson(inflated)
end

-- A string that may be shown in chat: not empty, not long, and without | (the client reads |T, |H, |c, |n... in a chat line as
-- texture, link, colour and newline codes) or a control character. Bytes of 128 and up are UTF-8 letters and pass.
local MAX_NAME_CHARS = 24
local MAX_REALM_CHARS = 64
local function displayable(s, maxChars)
  if type(s) ~= "string" or s == "" or #s > maxChars * 4 then return false end -- a UTF-8 letter is at most 4 bytes
  local chars = 0
  for i = 1, #s do
    local b = string_byte(s, i)
    if b < 32 or b == 127 or b == 124 then return false end
    if b < 128 or b >= 192 then chars = chars + 1 end -- count the bytes that are not 0x80-0xBF continuation bytes
  end
  return chars <= maxChars
end

local SNAPSHOT_LIST_FIELDS = { "equippedGear", "bags", "bank", "questLog", "completedQuests", "knownFlightNodes", "professions" }

-- true, or false plus why the table is not a character snapshot. Only what an import needs to name the character and trust its
-- lists; the companion's schema is the full check.
-- (The 2nd to 4th results are the English reason, its code (SYNC_WHY_*) and its arguments.)
function Sync.ValidateSnapshot(snap)
  if type(snap) ~= "table" then return failure("SYNC_WHY_NOT_TABLE") end
  if not displayable(snap.name, MAX_NAME_CHARS) then return failure("SYNC_WHY_NO_NAME") end
  if not displayable(snap.realm, MAX_REALM_CHARS) then return failure("SYNC_WHY_NO_REALM") end
  local level = snap.level
  if type(level) ~= "number" or level ~= math_floor(level) or level < 1 or level > 70 then return failure("SYNC_WHY_NO_LEVEL") end
  for _, key in ipairs(SNAPSHOT_LIST_FIELDS) do
    if snap[key] ~= nil and type(snap[key]) ~= "table" then return failure("SYNC_WHY_NOT_LIST", key) end
  end
  return true
end

-- A message for a person: the Lua file position of an error() is dropped.
local function plainError(err)
  local msg = tostring(err)
  msg = msg:gsub("^.-%.lua:%d+:%s*", "")
  return msg
end

-- DecodeClipboard for a typed or pasted text, without raising: true plus the snapshot, or false plus a plain English message,
-- the code of the failure (a SYNC_ERR_* key of Sync.ERROR_TEXT) and its arguments. The argument of SYNC_ERR_DAMAGED is the
-- technical detail of the decoder (English); those of SYNC_ERR_NOT_SNAPSHOT are the SYNC_WHY_* code of the reason and its
-- own argument.
-- Snapshot-only callers stay strict. The Coach import box can also read a
-- short-lived text card. No weights, commands or inbox fields are accepted.
local function checkedAdvice(res)
  for key in pairs(res) do
    if key ~= "kind" and key ~= "characterKey" and key ~= "summaryMarkdown" then
      return failure("SYNC_ERR_ADVICE")
    end
  end
  if type(res.characterKey) ~= "string" or res.characterKey ~= Sync.PlayerKey() then
    return failure("SYNC_ERR_ADVICE_OWNER")
  end
  local body = res.summaryMarkdown
  if type(body) ~= "string" or #body > 96000 or not body:find("%S")
    or body:find("[%z\001-\008\011-\031\127]") then return failure("SYNC_ERR_ADVICE") end
  local _, chars = body:gsub("[^\128-\191]", "")
  if chars > 24000 then return failure("SYNC_ERR_ADVICE") end
  return true, res
end

function Sync:TryDecodeClipboard(text, allowAdvice)
  local s = Sanitize.SafeStr(text)
  if not s then return failure("SYNC_ERR_UNREADABLE") end
  if #s > Sync.MAX_CLIPBOARD_CHARS then
    return failure("SYNC_ERR_TOO_LARGE", #s, Sync.MAX_CLIPBOARD_CHARS)
  end
  s = trimLinear(s)
  if s == "" then return failure("SYNC_ERR_EMPTY") end
  local prefixLen = #Sync.CLIPBOARD_PREFIX
  if string_sub(s, 1, prefixLen) ~= Sync.CLIPBOARD_PREFIX then
    return failure("SYNC_ERR_NO_PREFIX")
  end
  if #s == prefixLen then return failure("SYNC_ERR_EMPTY_BODY") end
  local ok, res = pcall(Sync.DecodeClipboard, Sync, s)
  if not ok then
    return failure("SYNC_ERR_DAMAGED", plainError(res))
  end
  if allowAdvice == true and type(res) == "table" and res.kind == "flai-advice-v1" then
    return checkedAdvice(res)
  end
  local valid, why, whyCode, whyArgs = Sync.ValidateSnapshot(res)
  if not valid then
    local _, msg, code = failure("SYNC_ERR_NOT_SNAPSHOT", why)
    return false, msg, code, { whyCode, whyArgs and whyArgs[1] }
  end
  return true, res
end

-- EncodeClipboard of a snapshot (the fresh Collect:Snapshot() when none is given), without raising: the FLAI1: text, or nil
-- plus a plain English message, the code of the failure (a SYNC_ERR_* key of Sync.ERROR_TEXT; none for an unexpected error
-- of the collector) and its arguments.
function Sync:ExportSnapshot(snapshot)
  local snap = snapshot
  if snap == nil then
    if not (Collect and Collect.Snapshot) then
      local _, msg, code, args = failure("SYNC_ERR_NO_COLLECTOR")
      return nil, msg, code, args
    end
    local ok, res = pcall(Collect.Snapshot, Collect)
    if not ok then return nil, plainError(res) end
    snap = res
  end
  local ok, encoded, msg, code, args = pcall(Sync.EncodeClipboardChecked, Sync, snap)
  if not ok then return nil, plainError(encoded) end
  if not encoded then return nil, msg, code, args end
  return encoded
end

return Sync
