-- A click can open the profession. Deferred work is limited to the visible
-- recipe list and its search box, while that same request is still current.
local _, ns = ...
local S, Trades = ns.Sanitize, ns.Trades
local Link = {}
ns.UI.RecipeLink = Link

local function L(key, fallback)
  return (ns.L or {})[key] or fallback
end

local function read(fn, ...)
  local ok, value = S.SafeCall(fn, ...)
  if ok then return S.Public(value) end
end

local function combat()
  return InCombatLockdown and InCombatLockdown()
end

local function message(text)
  local frame = _G.UIErrorsFrame
  if frame and frame.AddMessage then frame:AddMessage(text, 1, 0.8, 0.4) end
end

local function unavailable()
  message(L("CRAFT_OPEN_FAILED", "Could not show the recipe. Check your profession and its filters."))
end

function Link.Available(r)
  if not r or r.example or r.repair or not r.line or not r.spell then return false end
  if r.known ~= true and r.covered ~= true then return false end
  local api = _G.C_TradeSkillUI
  return type(api) == "table" and (type(api.OpenTradeSkill) == "function" or type(api.OpenRecipe) == "function")
end

-- TSM owns the visible window on some clients. Only look inside the frame
-- it publishes for CRAFTING. Its edit boxes are anonymous and recycled.
local tsmAPI, tsmFrame
local function listenTSM()
  local api = _G.TSM_API
  if not api or api == tsmAPI then return end
  if S.SafeCall(api.RegisterUICallback, "CRAFTING", "ForeverLevelAI:RecipeLink", function(shown, frame)
    tsmFrame = shown and frame or nil
  end) then tsmAPI = api end
end
listenTSM()

-- A labelled search input is essential. Other text inputs in this window
-- are for quantities and must never be treated as a fallback search box.
local patternHints = {
  ["Search Patterns"]=true, ["Buscar patrones"]=true, ["Rezepte durchsuchen"]=true,
  ["Motifs de recherche"]=true, ["Ricerca Ricette"]=true, ["Buscar Padrões"]=true,
  ["Поиск рецептов"]=true, ["도안 검색하기"]=true, ["搜索配方"]=true, ["搜尋配方"]=true,
}
-- TSM clears its input as it loads the recipe query, then replaces
-- "Select profession" with the selected profession and optional rank.
-- Only read the adjacent dropdown's visible label, never its hidden sizing text.
local function professionSelected(box, req)
  for _, sibling in ipairs({ box:GetParent():GetChildren() }) do
    if sibling:GetObjectType() == "Button" and sibling:IsVisible() then
      for _, region in ipairs({ sibling:GetRegions() }) do
        if region:GetObjectType() == "FontString" and region:IsShown() then
          local label = S.SafeStr(region:GetText(), ""):gsub(" %(%d+/%d+%)$", "")
          if req.book.byName[label] == req.line then return true end
        end
      end
    end
  end
end

local function patternBox(frame, depth, req)
  if depth == 0 or not frame:IsVisible() then return end
  if frame:GetObjectType() == "EditBox" then
    for _, region in ipairs({ frame:GetRegions() }) do
      if region:GetObjectType() == "FontString" and patternHints[S.SafeStr(region:GetText())] then
        if professionSelected(frame, req) then return frame, region end
      end
    end
    return
  end
  for _, child in ipairs({ frame:GetChildren() }) do
    local box, hint = patternBox(child, depth - 1, req)
    if box then return box, hint end
  end
end

local function filterTSM(req, name)
  if not tsmFrame then return end
  req.tsm = tsmFrame
  local ok, box, hint = S.SafeCall(patternBox, tsmFrame, 12, req)
  if not ok or not box then return end
  local text = S.SafeStr(read(box.GetText, box))
  if not text or read(box.HasFocus, box) or read(box.IsProtected, box) then return false end
  if req.search then
    return req.search == box and text == name and read(hint.IsShown, hint) == false
  end
  if text == name then return read(hint.IsShown, hint) == false end
  -- Insert uses the same edit-box path as a linked name in TSM. SetText
  -- alone only changes the display and leaves the recipe query untouched.
  if not box.Insert or not S.SafeCall(box.HighlightText, box) then return false end
  if not S.SafeCall(box.Insert, box, name) then return false end
  req.search = box
  S.SafeCall(box.SetCursorPosition, box, 0)
end

-- Daylight UI parks the Blizzard frame but leaves it shown. Only type into
-- the search of the window the player is actually using.
local function target(line)
  if tsmFrame or (tsmAPI and read(tsmAPI.IsUIVisible, "CRAFTING")) then return nil, nil, nil, true end
  local dui = _G.DaylightUI
  local api = dui and dui.API
  local current = api and S.SafeNum(read(api.GetCraftProfession))
  if current then
    if current ~= line then return end
    local list = dui.Craft and dui.Craft.List
    local pane = list and list.pane
    local box = pane and pane.search
    if box and read(box.IsVisible, box) then return box, api end
    return
  end
  local craft = dui and dui.Craft and dui.Craft.Window
  if dui and dui.craftOwnWindow and craft and not craft.handed then return end
  local frame = _G.ProfessionsFrame
  local page = frame and frame.CraftingPage
  local list = page and page.RecipeList
  local box = list and list.SearchBox
  if box and read(box.IsVisible, box) then return box, nil, list end
end

-- Daylight shares its search between professions. Give back the preceding
-- text on close or tab change, but never undo an edit made by the player.
local pending, filter, watcher
local function restore()
  local f = filter
  filter = nil
  if f and not combat() and read(f.box.GetText, f.box) == f.text then
    S.SafeCall(f.box.SetText, f.box, f.previous)
  end
end

local function watch()
  if watcher then return end
  watcher = CreateFrame("Frame")
  for _, event in ipairs({ "TRADE_SKILL_CLOSE", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE",
      "TRADE_SKILL_DATA_SOURCE_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_LEAVING_WORLD" }) do
    S.SafeCall(watcher.RegisterEvent, watcher, event)
  end
  watcher:SetScript("OnEvent", function(_, event)
    if not pending and not filter then return end
    if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_LEAVING_WORLD" then
      pending, filter = nil, nil
    elseif event == "TRADE_SKILL_CLOSE" then
      pending = nil
      restore()
    elseif filter then
      local line, state = Trades.ActiveProfession(filter.book)
      if state == "blocked" then
        pending, filter = nil, nil
      elseif line and line ~= filter.line then
        if pending and pending.line ~= line then pending = nil end
        restore()
      end
    end
  end)
end

-- Wait for the list to settle before looking up the localized recipe name.
-- Matching the spell, rather than a result item's name or the first hit,
-- also distinguishes recipes with the same text and enchants with no item.
local function selectRecipe(req)
  local line, state = Trades.ActiveProfession(req.book)
  if state == "blocked" then return false end
  if line ~= req.line then
    if line and (req.box or req.tsm) then return false end
    return
  end
  local box, daylight, list, tsm = target(line)
  if req.tsm and req.tsm ~= tsmFrame then return false end
  if not box and not tsm then return end
  local api = _G.C_TradeSkillUI
  local info = api and S.SafeTable(read(api.GetRecipeInfo, req.spell))
  if not info or S.SafeNum(info.recipeID) ~= req.spell then return end
  if S.SafeBool(info.learned) == false or S.SafeBool(info.isDummyRecipe) then return false end
  local name = S.SafeStr(info.name)
  if not name or name == "" or name:find("[|%c]") then return end
  if tsm then return filterTSM(req, name) end
  local text = read(box.GetText, box)
  if type(text) ~= "string" then return end
  if req.box then
    if req.box ~= box or text ~= req.text then return false end
  elseif text ~= name then
    local previous = text
    if filter and filter.box == box and text == filter.text then previous = filter.previous end
    if not S.SafeCall(box.SetText, box, name) then return false end
    req.box, req.text = box, name
    filter = { box=box, text=name, previous=previous, line=line, book=req.book }
    if box.SetCursorPosition then S.SafeCall(box.SetCursorPosition, box, 0) end
    -- Blizzard rebuilds the list in response to OnTextChanged.
    if list then return end
  end
  if daylight then
    if read(daylight.SelectCraftRecipe, req.spell) == true then return true end
  elseif list then
    if read(list.SelectRecipe, list, info, true) then return true end
    local form = _G.ProfessionsFrame.CraftingPage.SchematicForm
    local current = form and S.SafeTable(read(form.GetRecipeInfo, form))
    if current and S.SafeNum(current.recipeID) == req.spell then return true end
  end
end

-- The profession frame loads on demand. A short, bounded wait is also
-- needed for a skin's list, which can arrive after TRADE_SKILL_LIST_UPDATE.
local delays = { 0, 0.05, 0.1, 0.2, 0.4, 0.6, 1 }
local function finish(req, step)
  if pending ~= req then return end
  local shell = req.shell
  if combat() or not shell:IsShown() or shell._activeSection ~= req.section then
    pending = nil
    if req.box then restore() end
    return
  end
  local done = selectRecipe(req)
  if done == nil and delays[step] and C_Timer and C_Timer.After then
    C_Timer.After(delays[step], function() finish(req, step + 1) end)
    return
  end
  pending = nil
  if done then
    if ns.V5 and ns.V5.live then ns.V5.Dock("craft",req) else shell:Hide() end
  else
    if req.box then restore() end
    unavailable()
  end
end

function Link.Open(shell, r)
  if not Link.Available(r) or not shell:IsShown() then return end
  if combat() then
    message(L("CRAFT_OPEN_COMBAT", "Open the recipe after combat."))
    return
  end
  local book = Trades.CharacterBook()
  local line, state = Trades.ActiveProfession(book)
  if not book.owned[r.line] or state == "blocked" or not Trades.RecipeKnown(book, r.line, r.spell, r.pattern) then
    unavailable()
    return
  end
  pending = nil
  watch()
  listenTSM()
  if line ~= r.line or not (tsmFrame or target(line)) then
    -- One direct call from the player's click. Never repeat it on a timer.
    local api = _G.C_TradeSkillUI
    local open = type(api.OpenTradeSkill) == "function"
    local ok, opened = S.SafeCall(open and api.OpenTradeSkill or api.OpenRecipe, open and r.line or r.spell)
    if not ok or S.SafeBool(opened) == false then unavailable(); return end
  end
  pending = { shell=shell, section=shell._activeSection, book=book, line=r.line, spell=r.spell }
  finish(pending, 1)
end
