-- The player model and item tooltips belong to the game. This panel never
-- changes the character, equipment, quest selection or the current plan.
local _, ns = ...
local S, Skin = ns.Sanitize, ns.UI.Skin
local Review, Profiles = ns.Engine.GearReview, ns.Engine.GearProfiles
local Recipes = ns.Engine.GearRecipes
local Gear = {}
ns.UI.Gear = Gear

local PAGESIZE = 4
local RIGHT_X = 318
local labels = {
  RECIPE_SPEC_DRAGONSCALE = { "GEAR_RECIPE_SPEC_DRAGONSCALE", "Specialization · Dragonscale Leatherworking" },
  RECIPE_SPEC_ELEMENTAL = { "GEAR_RECIPE_SPEC_ELEMENTAL", "Specialization · Elemental Leatherworking" },
  RECIPE_SPEC_TRIBAL = { "GEAR_RECIPE_SPEC_TRIBAL", "Specialization · Tribal Leatherworking" },
  RECIPE_SPEC_ARMOR = { "GEAR_RECIPE_SPEC_ARMOR", "Specialization · Armorsmith" },
  RECIPE_SPEC_WEAPON = { "GEAR_RECIPE_SPEC_WEAPON", "Specialization · Weaponsmith" },
  RECIPE_SPEC_GOBLIN = { "GEAR_RECIPE_SPEC_GOBLIN", "Specialization · Goblin Engineering" },
  RECIPE_SPEC_GNOME = { "GEAR_RECIPE_SPEC_GNOME", "Specialization · Gnomish Engineering" },
  RECIPE_SPEC_SHADOW = { "GEAR_RECIPE_SPEC_SHADOW", "Shadoweave trainer" },
  RECIPE_INSPECT = { "GEAR_RECIPE_INSPECT", "Hold Shift as you hover to inspect the recipe item." },
  RECIPE_DROP = { "GEAR_RECIPE_DROP", "This recipe can drop as loot." },
  RECIPE_HAVE = { "GEAR_RECIPE_HAVE", "Recipe learned" },
  RECIPE_NEED = { "GEAR_RECIPE_NEED", "Recipe not learned" },
  RECIPE_CHECK = { "GEAR_RECIPE_CHECK", "Recipe unconfirmed" },
  RECIPE_LOCKED = { "GEAR_RECIPE_LOCKED", "Recipe locked" },
  RECIPE_UNLISTED = { "GEAR_RECIPE_UNLISTED", "Not in last scan" },
  RECIPE_SKILL_ONE = { "GEAR_RECIPE_SKILL_ONE", "1 more skill point needed (%d/%d)." },
  RECIPE_RECHECK = { "GEAR_RECIPE_RECHECK", "Open %s without filters to check again." },
  RECIPE_IN_BAG = { "GEAR_RECIPE_IN_BAG", "Recipe in bags" },
  RECIPE_BAG_TIP = { "GEAR_RECIPE_BAG_TIP", "Check your bags before buying another." },
  RECIPE_OPEN = { "GEAR_RECIPE_OPEN", "Open %s to check your recipe book." },
  RECIPE_SKILL = { "GEAR_RECIPE_SKILL", "%d more skill points needed (%d/%d)." },
  RECIPE_HERE = { "GEAR_RECIPE_HERE", "You know how to craft this piece." },
  RECIPE_ITEM = { "GEAR_RECIPE_ITEM", "Recipe #%d" },
  RECIPE_FROM = { "GEAR_RECIPE_FROM", "Recipe source · %s" },
  RECIPE_NO_VENDOR = { "GEAR_RECIPE_NO_VENDOR", "No verified vendor for your faction." },
  RECIPE_NO_ORIGIN = { "GEAR_RECIPE_NO_ORIGIN", "No verified recipe source." },
  RECIPE_REPAIR = { "GEAR_RECIPE_REPAIR", "Repair with a broken blade" },
  RECIPE_REPAIR_TIP = { "GEAR_RECIPE_REPAIR_TIP", "Use the broken blade at an anvil. No plans needed." },
  RECIPE_KIND = { "GEAR_RECIPE_KIND", "Recipe · %s" },
  RECIPE_COST = { "GEAR_RECIPE_COST", "Merchant's Favor %s" },
  RECIPE_STANDING = { "GEAR_RECIPE_STANDING", "Requires %s · %s" },
  RECIPE_TRAINER_NOTE = { "GEAR_RECIPE_TRAINER_NOTE", "Check the trainer's available recipes." },
  RECIPE_RARE = { "GEAR_RECIPE_RARE", "Possible spawn · Rare vendor" },
  RECIPE_ENTRANCE = { "GEAR_RECIPE_ENTRANCE", "Entrance to %s · Vendor inside" },
  RECIPE_BRD = { "GEAR_RECIPE_BRD", "Blackrock Depths" },
  RECIPE_DM = { "GEAR_RECIPE_DM", "Dire Maul West" },
  RECIPE_SPECIALTY = { "GEAR_RECIPE_SPECIALTY", "Requires a specialty for this slot." },
  RECIPE_QUEST = { "GEAR_RECIPE_QUEST", "Quest #%d" },
  RECIPE_VENDOR_NOTE = { "GEAR_RECIPE_VENDOR_NOTE", "Check stock and requirements at the vendor." },
  RECIPE_VIA_TRAINER = { "GEAR_RECIPE_VIA_TRAINER", "Ask your profession trainer." },
  RECIPE_SPECIAL = { "GEAR_RECIPE_SPECIAL", "Check the additional requirements." },
  RECIPE_LOCATION = { "GEAR_RECIPE_LOCATION", "Location %d of %d" },
  RECIPE_RANK_5 = { "GEAR_RECIPE_RANK_5", "Friendly" },
  RECIPE_RANK_6 = { "GEAR_RECIPE_RANK_6", "Honored" },
  RECIPE_RANK_7 = { "GEAR_RECIPE_RANK_7", "Revered" },
  RECIPE_RANK_8 = { "GEAR_RECIPE_RANK_8", "Exalted" },
  RECIPE_REP_2586 = { "GEAR_RECIPE_REP_2586", "Azeroth Commerce Authority" },
  RECIPE_REP_2587 = { "GEAR_RECIPE_REP_2587", "Durotar Supply and Logistics" },
  RECIPE_REP_609 = { "GEAR_RECIPE_REP_609", "Cenarion Circle" },
  RECIPE_REP_529 = { "GEAR_RECIPE_REP_529", "Argent Dawn" },
  RECIPE_REP_576 = { "GEAR_RECIPE_REP_576", "Timbermaw Hold" },
  RECIPE_REP_2747 = { "GEAR_RECIPE_REP_2747", "Barkskin Burrow" },
  RECIPE_REP_2765 = { "GEAR_RECIPE_REP_2765", "Guardians of Hyjal" },
  RECIPE_REP_92 = { "GEAR_RECIPE_REP_92", "Gelkis Clan Centaur" },
  RECIPE_REP_93 = { "GEAR_RECIPE_REP_93", "Magram Clan Centaur" },
  RECIPE_TRAVEL = { "GEAR_RECIPE_TRAVEL", "Go to vendor" },
  RECIPE_TRAIN = { "GEAR_RECIPE_TRAIN", "Go to trainer" },
  RECIPE_SKILL_LEVEL = { "GEAR_RECIPE_SKILL_LEVEL", "Your skill · %d" },
  POINTS = { "GEAR_POINTS", "Points" },
  TRADE_LABEL = { "GEAR_TRADE_LABEL", "Gains and losses" },
  SPEC_hunter_1 = { "GEAR_SPEC_HUNTER_1", "Beast Mastery" },
  SPEC_hunter_2 = { "GEAR_SPEC_HUNTER_2", "Marksmanship" },
  SPEC_hunter_3 = { "GEAR_SPEC_HUNTER_3", "Survival" },
  SPEC_warrior_1 = { "GEAR_SPEC_WARRIOR_1", "Arms" },
  SPEC_warrior_2 = { "GEAR_SPEC_WARRIOR_2", "Fury" },
  SPEC_warrior_3 = { "GEAR_SPEC_WARRIOR_3", "Protection" },
  SPEC_rogue_1 = { "GEAR_SPEC_ROGUE_1", "Assassination" },
  SPEC_rogue_2 = { "GEAR_SPEC_ROGUE_2", "Combat" },
  SPEC_rogue_3 = { "GEAR_SPEC_ROGUE_3", "Subtlety" },
  SPEC_mage_1 = { "GEAR_SPEC_MAGE_1", "Arcane" },
  SPEC_mage_2 = { "GEAR_SPEC_MAGE_2", "Fire" },
  SPEC_mage_3 = { "GEAR_SPEC_MAGE_3", "Frost" },
  SPEC_shaman_1 = { "GEAR_SPEC_SHAMAN_1", "Elemental" },
  SPEC_shaman_2 = { "GEAR_SPEC_SHAMAN_2", "Enhancement" },
  SPEC_shaman_3 = { "GEAR_SPEC_SHAMAN_3", "Restoration" },
  SPEC_paladin_1 = { "GEAR_SPEC_PALADIN_1", "Holy" },
  SPEC_paladin_2 = { "GEAR_SPEC_PALADIN_2", "Protection" },
  SPEC_paladin_3 = { "GEAR_SPEC_PALADIN_3", "Retribution" },
  SPEC_priest_1 = { "GEAR_SPEC_PRIEST_1", "Discipline" },
  SPEC_priest_2 = { "GEAR_SPEC_PRIEST_2", "Holy" },
  SPEC_priest_3 = { "GEAR_SPEC_PRIEST_3", "Shadow" },
  SPEC_warlock_1 = { "GEAR_SPEC_WARLOCK_1", "Affliction" },
  SPEC_warlock_2 = { "GEAR_SPEC_WARLOCK_2", "Demonology" },
  SPEC_warlock_3 = { "GEAR_SPEC_WARLOCK_3", "Destruction" },
  SPEC_druid_1 = { "GEAR_SPEC_DRUID_1", "Balance" },
  SPEC_druid_2 = { "GEAR_SPEC_DRUID_2", "Feral Combat" },
  SPEC_druid_3 = { "GEAR_SPEC_DRUID_3", "Restoration" },
  WEIGHT_agility = { "GEAR_WEIGHT_AGILITY", "Agility" },
  WEIGHT_strength = { "GEAR_WEIGHT_STRENGTH", "Strength" },
  WEIGHT_intellect = { "GEAR_WEIGHT_INTELLECT", "Intellect" },
  WEIGHT_stamina = { "GEAR_WEIGHT_STAMINA", "Stamina" },
  WEIGHT_attackPower = { "GEAR_WEIGHT_ATTACKPOWER", "Attack power" },
  WEIGHT_spellPower = { "GEAR_WEIGHT_SPELLPOWER", "Spell power" },
  WEIGHT_spirit = { "GEAR_WEIGHT_SPIRIT", "Spirit" },
  WEIGHT_mp5 = { "GEAR_WEIGHT_MP5", "Mana per 5 seconds" },
  WEIGHT_armor = { "GEAR_WEIGHT_ARMOR", "Armor" },
  PROFILE = { "GEAR_PROFILE", "Gear profile" },
  PROFILE_GENERAL = { "GEAR_PROFILE_GENERAL", "Class profile" },
  PROFILE_TREE = { "GEAR_PROFILE_TREE", "Talent tree %d" },
  PROFILE_POINTS = { "GEAR_PROFILE_POINTS", "Talents  %s" },
  PROFILE_TIE = { "GEAR_PROFILE_TIE", "No single leading tree. Using general class weights." },
  PROFILE_UNKNOWN = { "GEAR_PROFILE_UNKNOWN", "Talent points unavailable. Using general class weights." },
  PROFILE_WEIGHTS = { "GEAR_PROFILE_WEIGHTS", "Estimated points for each unit" },
  PROFILE_SOURCE = { "GEAR_PROFILE_SOURCE", "Local WoW database and items checked in the game. Leveling estimates do not predict your DPS." },
  PROFILE_AIM = { "GEAR_PROFILE_AIM", "Intellect converted to attack power  ·  %d%%  ·  %d/5" },
  PROFILE_MAIN = { "GEAR_PROFILE_MAIN", "Main hand DPS" },
  PROFILE_OFF = { "GEAR_PROFILE_OFF", "Off hand DPS" },
  PROFILE_RANGED = { "GEAR_PROFILE_RANGED", "Ranged weapon DPS" },
  PROFILE_pet = { "GEAR_PROFILE_PET", "Agility and attack power weigh more for pet damage. Stamina also helps your pet survive." },
  PROFILE_shots = { "GEAR_PROFILE_SHOTS", "Prioritizes your shots, ranged weapon DPS, agility and attack power. Melee weapon DPS is excluded." },
  PROFILE_survival = { "GEAR_PROFILE_SURVIVAL", "Includes both weapons with more weight on melee damage. Agility and strength contribute." },
  PROFILE_tank = { "GEAR_PROFILE_TANK", "Prioritizes durability, stamina, armor and block value." },
  PROFILE_melee = { "GEAR_PROFILE_MELEE", "Melee damage, attack power, agility and strength drive this estimate." },
  PROFILE_healer = { "GEAR_PROFILE_HEALER", "Prioritizes healing, intellect and mana regeneration. A shared spell bonus counts once." },
  PROFILE_caster = { "GEAR_PROFILE_CASTER", "Prioritizes spell damage, intellect and mana. Weapon DPS is excluded." },
  PROFILE_feral = { "GEAR_PROFILE_FERAL", "General feral profile for cat and bear. Weapon DPS is excluded while valuing attributes." },
  PROFILE_CLOSE = { "GEAR_PROFILE_CLOSE", "Back" },
  PROFILE_EFFECTS = { "GEAR_PROFILE_EFFECTS", "Review ratings, procs and set bonuses manually." },
  VENDOR = { "GEAR_VENDOR", "Vendor" },
  REWARD = { "GEAR_REWARD", "Quest reward" },
  VENDOR_INFO = { "GEAR_VENDOR_INFO", "Check the vendor’s requirements and price." },
  OFF_ROLE = { "GEAR_OFF_ROLE", "This item does not provide key attributes for your profile." },
  STAT_healing = { "GEAR_STAT_HEALING", "Healing" },
  STAT_blockValue = { "GEAR_STAT_BLOCKVALUE", "Block value" },
  STAT_defense = { "GEAR_STAT_DEFENSE", "Defense" },
  STAT_parry = { "GEAR_STAT_PARRY", "Parry" },
  STAT_dodge = { "GEAR_STAT_DODGE", "Dodge" },
  STAT_block = { "GEAR_STAT_BLOCK", "Block" },
  STAT_haste = { "GEAR_STAT_HASTE", "Haste" },
  STAT_expertise = { "GEAR_STAT_EXPERTISE", "Expertise" },
  MIXED_SCORE = { "GEAR_MIXED_SCORE", "Mixed · %s pts" },
  RATING_INFO = { "GEAR_RATING_INFO", "Ratings change. Check their impact before switching." },
  MELEE_INFO = { "GEAR_MELEE_INFO", "Melee weapon DPS is excluded from this hunter’s ranged score." },
  HUNTER_INFO = { "GEAR_HUNTER_INFO", "Check the trade-off. This item adds no agility or attack power for your shots." },
  SECOND_WEAPON = { "GEAR_SECOND_WEAPON", "Your off-hand is free: this can be your second weapon. Forgeward does not work out damage with two weapons." },
  FILTER_all = { "GEAR_FILTER_ALL", "All (%d)" },
  FILTER_trade = { "GEAR_FILTER_TRADE", "Mixed (%d)" },
  FILTER_inspect = { "GEAR_FILTER_INSPECT", "Check (%d)" },
  FILTER_keep = { "GEAR_FILTER_KEEP", "Keep (%d)" },
  SEE_ALL = { "GEAR_SEE_ALL", "View all (%d)" },
  LOW_ONLY = { "GEAR_LOW_ONLY", "Low level (%d)" },
  LOW_LINK = { "GEAR_LOW_LINK", "Review low-level gear (%d)" },
  WORLD_DROP = { "GEAR_WORLD_DROP", "Drop" },
  INSTANCE_DROP = { "GEAR_INSTANCE_DROP", "Dungeon" },
  NO_CHOICE = { "GEAR_NO_CHOICE", "No known alternative" },
  SET_INFO = { "GEAR_SET_INFO", "Compare base stats here. Check set bonuses on the item." },
  UPGRADE_TITLE = { "GEAR_UPGRADE_TITLE", "Upgrades at your level" },
  GAIN_LABEL = { "GEAR_GAIN_LABEL", "Clear upgrade" },
  LOW_GROUP = { "GEAR_LOW_GROUP", "Low-level gear" },
  WISHES = { "GEAR_WISHES", "Wishes (%d)" },
  WISH_TITLE = { "GEAR_WISH_TITLE", "Wish list · This character" },
  WISH_EMPTY = { "GEAR_WISH_EMPTY", "Your wish list is empty.\n\nClick a slot to pin its comparison, then choose Save to wish list. You can also save items from the list." },
  WISH_ADD = { "GEAR_WISH_ADD", "Save to wish list" },
  WISH_REMOVE = { "GEAR_WISH_REMOVE", "Remove from list" },
  WISH_FULL = { "GEAR_WISH_FULL", "Full (%d)" },
  WISH_UNKNOWN = { "GEAR_WISH_UNKNOWN", "WoW has not confirmed this item’s details yet." },
  WISH_MISSING = { "GEAR_WISH_MISSING", "Saved item · Check its current source" },
  WISH_VARIANT = { "GEAR_WISH_VARIANT", "Saved variant · Waiting for the exact item" },
  WISH_OBTAINED = { "GEAR_WISH_OBTAINED", "You are wearing this item." },
  owned = { "GEAR_OWNED", "Equipped" },
  LOW = { "GEAR_LOW", "Low level" },
  LOW_BY = { "GEAR_LOW_BY", "%d levels below you" },
  CURRENT_LEVEL = { "GEAR_CURRENT_LEVEL", "Within range" },
  COSMETIC = { "GEAR_COSMETIC", "Cosmetic" },
  TWO_HANDS = { "GEAR_TWO_HANDS", "Two-handed weapon" },
  TWO_SHORT = { "GEAR_TWO_SHORT", "2H" },
  LOW_RULE = { "GEAR_LOW_RULE", "Item level at least %d below yours" },
  LOW_FIRST = { "GEAR_LOW_FIRST", "Lowest item levels first" },
  TOP_CHOICES = { "GEAR_TOP_CHOICES", "Best gains first · %d options" },
  NO_GAINS = { "GEAR_NO_GAINS", "No clear upgrades" },
  HIGHER = { "GEAR_HIGHER", "Higher estimated score with no detected stat losses." },
  MIXED = { "GEAR_MIXED", "Compare the gains and losses before switching." },
  LOWER = { "GEAR_LOWER", "This item does not improve your estimated score." },
  UNCERTAIN = { "GEAR_UNCERTAIN", "Check the effects and requirements in the item tooltip." },
  NO_ALTERNATIVE = { "GEAR_NO_ALTERNATIVE", "No alternatives for this slot among the items checked." },
  PIN = { "GEAR_PIN", "Click the slot to pin this comparison." },
  PREVIEW_HINT = { "GEAR_PREVIEW_HINT", "Hover to compare · Click to pin" },
  UNPIN = { "GEAR_UNPIN", "Return to list" },
  QUEST = { "GEAR_QUEST", "View quest" },
  ATTR = { "GEAR_ATTR", "Attribute" },
  NOW = { "GEAR_NOW", "Current" },
  NEW = { "GEAR_NEW", "New" },
  CHANGE = { "GEAR_CHANGE", "Change" },
  REQ = { "GEAR_REQ", "Requires level %d" },
  EST_POINTS = { "GEAR_EST_POINTS", "%s est. points" },
  STATS_MORE = { "GEAR_STATS_MORE", "Hover over each item for all its attributes." },
  STAT_UNKNOWN = { "GEAR_STAT_UNKNOWN", "No comparable attributes available." },
  CURRENT = { "GEAR_CURRENT", "Equipped gear" },
  CLOTH = { "GEAR_CLOTH", "Cloth" },
  LEATHER = { "GEAR_LEATHER", "Leather" },
  MAIL = { "GEAR_MAIL", "Mail" },
  PLATE = { "GEAR_PLATE", "Plate" },
  HUNTER_MAIL = { "GEAR_HUNTER_MAIL", "Mail and leather" },
  HUNTER_LEATHER = { "GEAR_HUNTER_LEATHER", "Leather" },
  NO_MODEL = { "GEAR_NO_MODEL", "3D view unavailable. Select a slot to compare." },
  EMPTY = { "GEAR_EMPTY", "Empty slot" },
  UNKNOWN = { "GEAR_UNKNOWN", "Equipment unavailable" },
  EMPTY_WORN = { "GEAR_EMPTY_WORN", "No equipped items to show." },
  RESET = { "GEAR_RESET", "Face forward" },
  DRAG = { "GEAR_DRAG", "Drag the character to rotate" },
  BAG = { "GEAR_BAG", "In your bags" },
  ACCEPTED = { "GEAR_ACCEPTED", "Quest log" },
  OFFER = { "GEAR_OFFER", "Available quest" },
  CHOICE = { "GEAR_CHOICE", "Choice" },
  ILVL = { "GEAR_ILVL", "ilvl %s" },
  WORN = { "GEAR_WORN", "Wearing %s" },
  SLOT_CLICK = { "GEAR_SLOT_CLICK", "Click to compare" },
  OPEN_QUEST = { "GEAR_OPEN_QUEST", "Click to see the quest" },
  upgrade = { "GEAR_UPGRADE", "Upgrade" },
  trade = { "GEAR_TRADE", "Mixed" },
  inspect = { "GEAR_INSPECT", "Inspect effects" },
  keep = { "GEAR_KEEP", "Keep current" },
  UPGRADES = { "GEAR_UPGRADES", "Upgrades (%d)" },
  EQUIPPED = { "GEAR_EQUIPPED", "Worn (%d)" },
  COMPARE = { "GEAR_COMPARE", "Compare" },
  ALL = { "GEAR_ALL", "All slots" },
  CRAFT_FROM = { "GEAR_CRAFT_FROM", "Crafted with %s" },
  RECIPE_LINK = { "GEAR_RECIPE_LINK", "Open %s" },
  CRAFT_1 = { "GEAR_CRAFT_1", "Alchemy" },
  CRAFT_2 = { "GEAR_CRAFT_2", "Blacksmithing" },
  CRAFT_3 = { "GEAR_CRAFT_3", "Enchanting" },
  CRAFT_4 = { "GEAR_CRAFT_4", "Engineering" },
  CRAFT_8 = { "GEAR_CRAFT_8", "Leatherworking" },
  CRAFT_11 = { "GEAR_CRAFT_11", "Tailoring" },
  NONE = { "GEAR_NONE", "No clear upgrades. Open Compare to review trade-offs and items with incomplete stats." },
  NO_ITEMS = { "GEAR_NO_ITEMS", "No comparable items found for your level in the available sources." },
  SUMMARY = { "GEAR_SUMMARY", "Level %d · %d equipped · %d low level · %d options" },
  CHECKING = { "GEAR_CHECKING", "Comparing equipment…" },
  TAB_PENDING = { "GEAR_TAB_PENDING", "Upgrades…" },
  LOADING = { "GEAR_LOADING", "Loading items · %d" },
  WAITING = { "GEAR_WAITING", "WoW is loading item data. The comparison will update as details arrive." },
  MISSING = { "GEAR_MISSING", "%d missing records" },
  ESTIMATE = { "GEAR_ESTIMATE", "Leveling estimate · %s" },
  NO_PROFILE = { "GEAR_NO_PROFILE", "No class profile for this level. Compare the attributes manually." },
  STAT_agility = { "GEAR_STAT_AGILITY", "Agi" },
  STAT_stamina = { "GEAR_STAT_STAMINA", "Sta" },
  STAT_strength = { "GEAR_STAT_STRENGTH", "Str" },
  STAT_intellect = { "GEAR_STAT_INTELLECT", "Int" },
  STAT_spirit = { "GEAR_STAT_SPIRIT", "Spi" },
  STAT_attackPower = { "GEAR_STAT_ATTACKPOWER", "AP" },
  STAT_spellPower = { "GEAR_STAT_SPELLPOWER", "SP" },
  STAT_crit = { "GEAR_STAT_CRIT", "crit" },
  STAT_hit = { "GEAR_STAT_HIT", "hit" },
  STAT_spellCrit = { "GEAR_STAT_SPELLCRIT", "spell crit" },
  STAT_spellHit = { "GEAR_STAT_SPELLHIT", "spell hit" },
  STAT_mp5 = { "GEAR_STAT_MP5", "MP5" },
  STAT_armor = { "GEAR_STAT_ARMOR", "armor" },
  STAT_dps = { "GEAR_STAT_DPS", "DPS" },
  SLOT_1 = { "GEAR_SLOT_1", "Head" },
  SLOT_2 = { "GEAR_SLOT_2", "Neck" },
  SLOT_3 = { "GEAR_SLOT_3", "Shoulders" },
  SLOT_4 = { "GEAR_SLOT_4", "Shirt" },
  SLOT_5 = { "GEAR_SLOT_5", "Chest" },
  SLOT_6 = { "GEAR_SLOT_6", "Waist" },
  SLOT_7 = { "GEAR_SLOT_7", "Legs" },
  SLOT_8 = { "GEAR_SLOT_8", "Feet" },
  SLOT_9 = { "GEAR_SLOT_9", "Wrists" },
  SLOT_10 = { "GEAR_SLOT_10", "Hands" },
  SLOT_11 = { "GEAR_SLOT_11", "Ring 1" },
  SLOT_12 = { "GEAR_SLOT_12", "Ring 2" },
  SLOT_13 = { "GEAR_SLOT_13", "Trinket 1" },
  SLOT_14 = { "GEAR_SLOT_14", "Trinket 2" },
  SLOT_15 = { "GEAR_SLOT_15", "Back" },
  SLOT_16 = { "GEAR_SLOT_16", "Main hand" },
  SLOT_17 = { "GEAR_SLOT_17", "Off hand" },
  SLOT_18 = { "GEAR_SLOT_18", "Ranged" },
  SLOT_19 = { "GEAR_SLOT_19", "Tabard" },
}
local function gearText(key, ...)
  local label = labels[key]
  local text = (ns.L or {})[label[1]] or label[2]
  if select("#", ...) == 0 then return text end
  return string.format(text, ...)
end

local function slotName(slot)
  return gearText("SLOT_" .. slot)
end

local function title(item)
  return item and (item.name or ("#" .. item.id)) or gearText("EMPTY")
end

local function slotTitle(data, slot)
  if data.count == 0 or data.unavailable[slot] then return gearText("UNKNOWN") end
  if slot == 17 and data.twoHanded then return gearText("TWO_HANDS") end
  return title(data.worn[slot])
end

local function anchor(frame, parent, x, y, w, h)
  frame:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  frame:SetSize(w, h)
  return frame
end

local function text(parent, x, y, width, size, color, weight)
  local f = anchor(Skin.Text(parent, size, weight or "regular", color), parent, x, y, width, size + 5)
  f:SetWordWrap(false)
  return f
end

local function button(parent, label, x, y, w, onClick, h)
  local btn = Skin.Button(parent, label, w, h or 28, "secondary")
  btn:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  btn:SetScript("OnClick", onClick)
  return btn
end

local function setShown(frame, visible)
  if visible then frame:Show() else frame:Hide() end
end

local function color(label, key)
  local c = Skin.Colors[key]
  label:SetTextColor(c[1], c[2], c[3])
end

local function showItem(tip, method, ...)
  if type(method) ~= "function" then return false end
  local ok, result = pcall(method, tip, ...)
  return ok and S.Public(result) ~= false
end

local function tooltip(owner)
  local recipe, book = owner.recipe, ns.UI.RecipeBook
  if recipe and book and book.GearTooltip then
    local inspect = recipe.pattern and IsShiftKeyDown and IsShiftKeyDown()
    if not inspect and not (InCombatLockdown and InCombatLockdown()) then
      local ok, shown = pcall(book.GearTooltip, owner, recipe, owner.recipeSummary)
      if ok and shown then return end
    end
    book.HideTooltip(owner)
  end
  local tip, item = _G.GameTooltip, owner.item
  if not tip then return end
  -- Keep tall tooltips with pricing extensions to the left of the model.
  -- All list rows and both comparison pieces start at the same offset.
  tip:SetOwner(owner, "ANCHOR_LEFT", -(owner.slotX or RIGHT_X) - 6, 0)
  local shown = false
  if owner.equipped and item and tip.SetInventoryItem then
    shown = showItem(tip, tip.SetInventoryItem, "player", owner.slotId)
  elseif item and item.link and tip.SetHyperlink then
    shown = showItem(tip, tip.SetHyperlink, item.link)
  end
  if not shown and item and item.id and item.loc and tip.SetItemByID then
    shown = showItem(tip, tip.SetItemByID, item.id)
  end
  if not shown and item and item.id and item.loc and not item.link then
    shown = showItem(tip, tip.SetHyperlink, "item:" .. item.id)
  end
  if not shown and tip.SetText then
    tip:SetText(owner.fallback or title(item))
  end
  if tip.AddLine then
    if not shown and owner.baseStats then tip:AddLine(owner.baseStats, 1, 1, 1, true) end
    if owner.details then
      local info = owner.details
      tip:AddLine(" ")
      tip:AddLine(info.current, 0.90, 0.90, 0.97, true)
      if info.delta ~= "" then tip:AddLine(info.delta, 1, 1, 1, true) end
      tip:AddLine(info.result, 0.80, 0.80, 0.83, true)
      if info.source ~= "" then tip:AddLine(info.source, 1, 0.82, 0.42, true) end
      if info.priceId and not (InCombatLockdown and InCombatLockdown()) then
        local quote = ns.UI.UnitPrice(ns.Crafting.Market()(info.priceId))
        if quote then tip:AddLine(ns.L.PRICE_REPLACE.." "..quote, 0.90, 0.90, 0.97, true) end
      end
      tip:AddLine(info.click, 0.66, 0.76, 0.95, true)
    else
      if not owner.source and owner.slotId then tip:AddLine(slotName(owner.slotId), 0.92, 0.77, 0.48) end
      if owner.hint then tip:AddLine(owner.hint, 0.85, 0.85, 0.85, true) end
    end
  end
  tip:Show()
end

local function hover(btn)
  btn:SetScript("OnEnter", function(self)
    self.hovered = true
    if self.hover then self.hover:Show() end
    if self.preview then self.preview(self.slotId) end
    pcall(tooltip, self)
  end)
  local function leave(self)
    if not self.hovered then return end
    self.hovered = nil
    if self.hover then self.hover:Hide() end
    if self.recipe and ns.UI.RecipeBook then ns.UI.RecipeBook.HideTooltip(self) end
    if GameTooltip and (not GameTooltip.IsOwned or GameTooltip:IsOwned(self)) then GameTooltip:Hide() end
    if self.preview then self.preview(nil) end
  end
  btn:SetScript("OnLeave", leave)
  btn:SetScript("OnHide", leave)
end

local function badge(parent, x, y, size)
  local border = anchor(parent:CreateTexture(nil, "BACKGROUND"), parent, x, y, size, size)
  local field = anchor(parent:CreateTexture(nil, "BORDER"), parent, x+1, y+1, size-2, size-2)
  field:SetColorTexture(0.09, 0.11, 0.14, 1)
  local icon = anchor(parent:CreateTexture(nil, "ARTWORK"), parent, x+2, y+2, size-4, size-4)
  if icon.SetTexCoord then icon:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
  parent.border, parent.icon = border, icon
end

local function paintIcon(btn, item)
  btn.item = item
  local quality = item and item.quality
  local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
  if c and c.r and c.g and c.b then
    btn.border:SetColorTexture(c.r, c.g, c.b, 1)
  else
    btn.border:SetColorTexture(0.29, 0.32, 0.37, 1)
  end
  if btn.name then
    if btn.useQuality and c and c.r and c.g and c.b then
      -- Lift dark rarity colours against the charcoal panel.
      btn.name:SetTextColor(0.23 + 0.77*c.r, 0.23 + 0.77*c.g, 0.23 + 0.77*c.b)
    else
      color(btn.name, "value")
    end
  end
  setShown(btn.icon, item ~= nil)
  if item then btn.icon:SetTexture(item.icon or 134400) end
end

local function rotate(p, radians)
  p.angle = radians % (2 * math.pi)
  local m = p.model
  if m then
    local fn = m.SetFacing or m.SetRotation
    if fn then pcall(fn, m, p.angle) end
  end
end

local function stopDrag(model)
  model:SetScript("OnUpdate", nil)
end

local function buildModel(p)
  local stage = p.stage
  p.noModel = text(stage, 53, 166, 198, 13, "muted")
  p.noModel:SetJustifyH("CENTER")
  p.noModel:SetWordWrap(true)
  p.noModel:SetHeight(84)
  p.noModel:SetText(gearText("NO_MODEL"))
  local ok, model = pcall(CreateFrame, "PlayerModel", nil, stage)
  if not ok or not model then return end
  if type(model.SetUnit) ~= "function" then model:Hide(); return end
  p.model = anchor(model, stage, 50, 37, 204, 349)
  model:EnableMouse(true)
  model:SetScript("OnMouseDown", function(self, key)
    if key ~= "LeftButton" or type(GetCursorPosition) ~= "function" then return end
    local x = S.SafeNum((GetCursorPosition()))
    if not x then return end
    local angle = p.angle
    self:SetScript("OnUpdate", function(m)
      if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then stopDrag(m); return end
      local current = S.SafeNum((GetCursorPosition()))
      if current then rotate(p, angle + (current - x) / 80) end
    end)
  end)
  model:SetScript("OnMouseUp", stopDrag)
  model:SetScript("OnHide", stopDrag)
end

local function displayModel(p)
  local m = p.model
  local loaded = false
  if m then
    m:Show()
    local ok, result = pcall(m.SetUnit, m, "player")
    loaded = ok and S.Public(result) ~= false
    if loaded then
      if m.SetPortraitZoom then pcall(m.SetPortraitZoom, m, 0) end
      rotate(p, p.angle)
    else
      m:Hide()
    end
  end
  setShown(p.noModel, not loaded)
  setShown(p.drag, loaded)
  for _, btn in ipairs(p.rotate) do btn:SetEnabled(loaded) end
end

local function sourceText(source)
  if source.kind == "bag" then return gearText("BAG") end
  if source.kind == "craft" then return gearText("CRAFT_FROM", gearText("CRAFT_" .. source.profession)) end
  if source.kind == "dungeon" or source.kind == "drop" or source.kind == "vendor" then
    local parts = { gearText(source.kind == "vendor" and "VENDOR" or source.kind == "dungeon" and "INSTANCE_DROP" or "WORLD_DROP") }
    if source.zone and C_Map and C_Map.GetAreaInfo then
      local ok, area = pcall(C_Map.GetAreaInfo, source.zone)
      if ok and S.SafeStr(area) and area ~= "" then parts[#parts+1] = area end
    end
    parts[#parts+1] = ns.Names.LocalNpc(source.npc, true) or ns.Names.Label("npc", source.npc)
    return table.concat(parts, " · ")
  end
  local name = source.title or ns.Names.QuestTitle(source.questId)
  local kind = gearText(source.kind == "log" and "ACCEPTED" or source.kind == "reward" and "REWARD" or "OFFER")
  if source.activity and source.activity ~= "pvp" then kind = ns.UI.HUD.OffRouteReasonText(source.activity) end
  return kind .. (source.choice and (" · " .. gearText("CHOICE")) or "") .. " · " .. name
end

local statOrder = { "agility", "attackPower", "strength", "intellect", "spellPower", "stamina", "spirit",
  "healing", "crit", "hit", "spellCrit", "spellHit", "haste", "expertise", "mp5", "defense", "block", "blockValue", "dodge", "parry", "dps", "armor" }
local function decimal(n)
  local text = string.format("%+.1f", n)
  if ns.activeLocale == "esES" then text = text:gsub("%.", ",") end
  return text
end
local function statValue(item, field)
  if item and item.known then
    local v = item.stats[field] or item[field]
    -- A set bonus is outside GetItemStats. Its base values can still be
    -- shown, while missing/protected stats must never become zero gains.
    if v ~= nil or (not item.incompleteStats and not item.enchanted) then return v or 0 end
  end
end
local function statLine(item, old, colored)
  local details = {}
  for _, key in ipairs(statOrder) do
    local before = not old and 0 or statValue(old, key)
    local after = statValue(item, key)
    local v = after and before and (after - before)
    if v and v ~= 0 then
      local number = v == math.floor(v) and string.format("%+d", v) or decimal(v)
      local stat = number .. " " .. gearText("STAT_" .. key)
      if colored then stat = (v > 0 and "|cff9fe7a5" or "|cffff9383") .. stat .. "|r" end
      details[#details+1] = stat
    end
  end
  return table.concat(details, "  ")
end

local materials = { "CLOTH", "LEATHER", "MAIL", "PLATE" }

local function profession(r)
  return gearText("CRAFT_" .. r.profession)
end

local function recipeStatus(r)
  if r.repair then return gearText("RECIPE_REPAIR") end
  if r.known then return gearText("RECIPE_HAVE") end
  if r.inBags then return gearText("RECIPE_IN_BAG") end
  if r.known == false then return gearText("RECIPE_NEED") end
  if r.shortfall then return gearText("RECIPE_LOCKED") end
  return gearText(r.scanned and "RECIPE_UNLISTED" or "RECIPE_CHECK")
end

local RECIPE_OK, RECIPE_MISSING, RECIPE_INFO = "|cff9fe7a5", "|cffffca72", "|cffb7d9ff"

local function recipeTitle(r)
  local name = profession(r)
  if r.required then name = name .. " " .. r.required end
  local tint = r.known and RECIPE_OK or (r.shortfall or r.known == false) and RECIPE_MISSING or RECIPE_INFO
  return name .. "  ·  " .. tint .. recipeStatus(r) .. "|r"
end

local function recipeSkill(r)
  if r.shortfall == 1 then return gearText("RECIPE_SKILL_ONE", r.level, r.required) end
  if r.shortfall then return gearText("RECIPE_SKILL", r.shortfall, r.level, r.required) end
  if r.inBags then return gearText("RECIPE_BAG_TIP") end
  if not r.repair and r.known == nil then
    return gearText(r.scanned and "RECIPE_RECHECK" or "RECIPE_OPEN", profession(r))
  end
  if r.level then return gearText("RECIPE_SKILL_LEVEL", r.level) end
end

local function recipeItem(r)
  local id = r.repair or r.pattern
  if id then
    local name, loaded, quality = ns.Names.ItemName(id)
    return loaded and name or gearText("RECIPE_ITEM", id), id, quality
  end
  return ns.Names.SpellInfo(r.spell) or profession(r)
end

local function recipeOrigin(r)
  if r.repair then return gearText("RECIPE_REPAIR_TIP") end
  if r.known then return gearText("RECIPE_HERE") end
  if r.inBags then return gearText("RECIPE_BAG_TIP") end
  if r.drop and r.sources == "d" then return gearText("RECIPE_DROP") end
  if r.quest then
    local name, loaded = ns.Names.QuestTitle(r.quest)
    return loaded and name or gearText("RECIPE_QUEST", r.quest)
  end
  if r.otherSide and (r.sources or ""):find("t", 1, true) then return gearText("RECIPE_VIA_TRAINER") end
  if r.otherSide then return gearText("RECIPE_NO_VENDOR") end
  local how = ns.UI.RecipeBook.Acquisition(r)
  if how then return gearText("RECIPE_FROM", how) end
  return gearText("RECIPE_NO_ORIGIN")
end

local function recipeExtra(r)
  if r.quest then return gearText("REWARD") .. (r.choice and (" · " .. gearText("CHOICE")) or "") end
  if r.drop then
    local npc = ns.Names.LocalNpc(r.drop[1], true)
    local ok, area = S.SafeCall(C_Map and C_Map.GetAreaInfo, r.drop[2])
    area = ok and S.SafeStr(area) or nil
    if npc and area and area ~= "" then return npc .. " · " .. area end
    return npc or area
  end
end

local function locationName(place)
  return ns.Names.LocalNpc(place.id, true) or place.fallback
end

local function positionText(place)
  local point = place.position
  local xy = string.format("%.1f / %.1f", point.x, point.y)
  if ns.activeLocale == "esES" then xy = xy:gsub("%.", ",") end
  return ns.Names.MapName(point.mapId) .. "  ·  " .. xy
end

local function requirements(place, full)
  if place.specialty then return gearText("RECIPE_SPEC_" .. place.specialty) end
  if place.kind == "trainer" then return gearText("RECIPE_TRAINER_NOTE") end
  if place.kind == "brd" or place.kind == "dm" then
    return gearText("RECIPE_ENTRANCE", gearText(place.kind == "brd" and "RECIPE_BRD" or "RECIPE_DM"))
  end
  if place.kind == "rare" then return gearText("RECIPE_RARE") end
  if place.kind == "slot" then return gearText("RECIPE_SPECIALTY") end
  local parts = {}
  if place.favor then
    local n = place.balance and (place.balance .. "/" .. place.favor) or tostring(place.favor)
    local tint = place.balance and (place.balance < place.favor and RECIPE_MISSING or RECIPE_OK)
    parts[#parts+1] = gearText("RECIPE_COST", tint and tint .. n .. "|r" or n)
  end
  if place.rank then
    local name = place.repName or gearText("RECIPE_REP_" .. place.faction)
    local rank = gearText("RECIPE_RANK_" .. place.rank)
    if place.standing then
      rank = (place.standing >= place.rank and RECIPE_OK or RECIPE_MISSING) .. rank .. "|r"
    end
    parts[#parts+1] = (place.favor or place.kind == "advice") and not full and rank
      or gearText("RECIPE_STANDING", rank, name)
  end
  if place.kind == "advice" then
    local name, ok = ns.Names.QuestTitle(96344)
    parts[#parts+1] = ok and name or gearText("RECIPE_QUEST", 96344)
  end
  return #parts > 0 and table.concat(parts, "  ·  ") or gearText("RECIPE_VENDOR_NOTE")
end

local function recipeHint(r, place)
  local lines = { recipeTitle(r) }
  local function line(t) if t and t ~= "" then lines[#lines+1] = t end end
  line(recipeSkill(r))
  line(recipeItem(r))
  if place then
    line(locationName(place))
    if #r.locations > 1 then
      for i, other in ipairs(r.locations) do
        if other == place then line(gearText("RECIPE_LOCATION", i, #r.locations)); break end
      end
    end
    line(positionText(place))
    line(requirements(place, true))
  elseif not r.inBags then
    line(recipeOrigin(r))
    line(recipeExtra(r))
  end
  return table.concat(lines, "\n")
end

local function optionSource(row)
  local source = row.source
  if source.kind == "worn" then return gearText("WISH_OBTAINED") end
  if source.kind == "saved" then
    return gearText(row.wish.suffix and "WISH_VARIANT" or "WISH_MISSING")
  end
  return sourceText(source)
end

local function verdictColor(verdict)
  if verdict == "upgrade" then return "successFg" end
  if verdict == "keep" then return "negative" end
  if verdict == "owned" then return "positive" end
  return "label"
end

local function levelStatus(data, slot)
  if data.count == 0 or data.unavailable[slot] then return gearText("UNKNOWN") end
  if slot == 4 or slot == 19 then return gearText("COSMETIC") end
  if not data.worn[slot] then return slotTitle(data, slot) end
  if data.below[slot] then return "! " .. gearText("LOW_BY", data.below[slot]) end
  if not data.worn[slot].level or data.worn[slot].level <= 0 then return gearText("ILVL", "?") end
  return gearText("CURRENT_LEVEL")
end

local function paintSave(btn, data, row)
  btn.row = row
  if not row or not row.source then btn:Hide(); return end
  local saved = Review.Saved(data, row)
  if not saved and not Review.CanSave(row) then btn:Hide(); return end
  local full = not saved and #data.wishes >= Review.MAX_WISHES
  btn:SetEnabled(not full)
  btn:SetText(full and gearText("WISH_FULL", Review.MAX_WISHES)
    or gearText(saved and "WISH_REMOVE" or "WISH_ADD"))
  btn:Show()
end

local function paintRow(btn, entry, data)
  local item, slot, old = entry.item, entry.slot, entry.old
  btn.slotId, btn.equipped, btn.source = slot, not entry.source, entry.source
  btn.fallback, btn.details, btn.baseStats = nil, nil, nil
  btn.entry = entry
  paintIcon(btn, item)
  paintSave(btn.save, data, entry)
  local identified = entry.source and item.id and item.loc
  local hasLevel = item.id and item.level and item.level > 0
  setShown(btn.level, hasLevel)
  btn.level:SetText(hasLevel and tostring(item.level) or "")
  setShown(btn.verdict, identified or entry.gap)
  btn.compare:SetWidth(hasLevel and 324 or 366)
  btn.origin:SetWidth(btn.save:IsShown() and (366 - btn.save:GetWidth() - 8) or 366)
  local material = materials[item.material]
  btn.name:SetText(title(item))
  local delta = item.known and (not old or old.known) and statLine(item, old, identified) or ""
  if entry.source then
    if data.count == 0 or data.unavailable[slot] or (entry.wish and entry.wish.suffix and entry.source.kind == "saved") then
      delta = ""
    end
    local recipe = Recipes.For(data, entry)
    local source = optionSource(entry)
    if recipe then
      local prefix = entry.source.kind == "bag" and (gearText("BAG") .. " · ") or ""
      source = prefix .. recipeTitle(recipe)
    end
    local current = slotName(slot) .. " · " .. (old and gearText("WORN", title(old)) or slotTitle(data, slot))
    local value = gearText(entry.verdict)
    if entry.delta then value = value .. " · " .. gearText("EST_POINTS", decimal(entry.delta)) end
    if identified then
      local verdict = gearText(entry.verdict)
      if entry.verdict == "trade" and entry.delta then
        local points = gearText("MIXED_SCORE", decimal(entry.delta))
        btn.verdict:SetText(points)
        if btn.verdict:GetStringWidth() > 105 then btn.verdict:SetText(verdict) end
        btn.verdict:SetTextColor(1, 0.79, 0.44)
      else
        btn.verdict:SetText(verdict)
        color(btn.verdict, verdictColor(entry.verdict))
      end
      btn.baseStats = item.known and statLine(item) or nil
      btn.details = { current=current, delta=delta, result=value,
        source=recipe and recipeHint(recipe, recipe.locations[recipe.first]) or source,
        click=gearText(entry.wish and "SLOT_CLICK" or entry.source.questId and "OPEN_QUEST" or "SLOT_CLICK") }
      if recipe and (entry.source.kind == "dungeon" or entry.source.kind == "drop") then
        btn.details.source = btn.details.source .. "\n" .. optionSource(entry)
      end
      if not item.suffix and not (entry.wish and entry.wish.suffix) then
        btn.details.priceId = item.id
      end
    end
    btn.stats:SetText(identified and delta ~= "" and delta or (value .. (delta ~= "" and ("  ·  " .. delta) or "")))
    color(btn.stats, verdictColor(entry.verdict))
    btn.compare:SetText(current)
    btn.origin:SetText(source)
    color(btn.origin, identified and "label" or "text")
    btn.hint = current .. "\n" .. value .. "  " .. delta .. "\n" .. source
    if entry.source.questId then btn.hint = btn.hint .. "\n" .. gearText("OPEN_QUEST") end
  else
    btn.verdict:SetText("! " .. gearText("LOW"))
    btn.verdict:SetTextColor(1, 0.79, 0.44)
    local status = entry.gap and gearText("LOW_BY", entry.gap) or levelStatus(data, slot)
    btn.stats:SetText(slotName(slot) .. (material and (" · " .. gearText(material)) or "") .. " · " .. status)
    if entry.gap then btn.stats:SetTextColor(1, 0.79, 0.44) else color(btn.stats, "label") end
    btn.compare:SetText(delta)
    local best = data.bySlot[slot][1]
    btn.origin:SetText(best and (gearText(best.verdict) .. " · " .. title(best.item)) or gearText("NO_CHOICE"))
    color(btn.origin, best and verdictColor(best.verdict) or "muted")
    btn.hint = levelStatus(data, slot) .. "\n" .. gearText("SLOT_CLICK")
  end
  local labelWidth = btn.verdict:IsShown() and math.min(105, btn.verdict:GetStringWidth()) + 8 or 0
  btn.name:SetWidth(324 - labelWidth)
  -- The status of a suggestion and its stat changes may need two lines.
  -- Give them the spare line from the source without moving the next row.
  btn.stats:SetHeight(31)
  local extra = btn.stats:GetStringHeight() > 17 and 14 or 0
  btn.stats:SetHeight(17 + extra)
  btn.compare:ClearAllPoints()
  btn.compare:SetPoint("TOPLEFT", btn, "TOPLEFT", hasLevel and 46 or 4, -43 - extra)
  btn.origin:ClearAllPoints()
  btn.origin:SetPoint("TOPLEFT", btn, "TOPLEFT", 4, -61 - extra)
  btn.origin:SetHeight(31 - extra)
  -- A cache fill can turn a text hint into an item underneath the cursor.
  if btn.hovered then pcall(tooltip, btn) end
end

local function itemInfo(item)
  if not item then return "" end
  local info = { gearText("ILVL", tostring(item.level or "?")) }
  if materials[item.material] then info[#info+1] = gearText(materials[item.material]) end
  if item.required and item.required > 0 then info[#info+1] = gearText("REQ", item.required) end
  return table.concat(info, "  ·  ")
end

local function showPiece(b, slot, item, name, source)
  b.slotId, b.source, b.equipped, b.fallback = slot, source, not source, name
  paintIcon(b, item)
  b.name:SetText(name)
  b.info:SetText(itemInfo(item))
  b.baseStats = item and item.known and statLine(item) or nil
  if b.hovered then pcall(tooltip, b) end
end

local function statNumber(value)
  if value == nil then return "–" end
  if value == math.floor(value) then return tostring(value) end
  return (decimal(value):gsub("^%+", ""))
end

local function changeColor(n)
  return n and n > 0 and "successFg" or n and n < 0 and "negative" or "muted"
end

local function compareStats(q, data, slot, candidate)
  local current = data.worn[slot]
  local visible = 0
  local empty = not current and data.count > 0 and not data.unavailable[slot] and not (slot == 17 and data.twoHanded)
  -- Show changes first, then common stats. An unknown value isn't a zero.
  for pass=1,2 do
    for _, field in ipairs(statOrder) do
      local old = empty and 0 or statValue(current, field)
      local new = statValue(candidate, field)
      if ((old or 0) ~= 0 or (new or 0) ~= 0) and (old ~= new) == (pass == 1) then
        visible = visible + 1
        local r = q.stats[visible]
        if r then
          local d = old and new and new - old
          local points = d and q.entry and q.entry.delta
          if points then
            points = Profiles.StatPoints(candidate, data.profile, field, slot)
              - Profiles.StatPoints(current, data.profile, field, slot)
            if math.abs(points) < .05 then points = 0 end
          end
          local label = "WEIGHT_" .. field
          if field == "mp5" or field == "spellPower" or not labels[label] then label = "STAT_" .. field end
          r.label:SetText(gearText(label))
          r.old:SetText(statNumber(old))
          r.new:SetText(statNumber(new))
          r.delta:SetText(d and d > 0 and ("+" .. statNumber(d)) or statNumber(d))
          color(r.delta, changeColor(d))
          r.points:SetText(points and (points == 0 and "0" or decimal(points)) or "–")
          color(r.points, changeColor(points))
        end
      end
    end
  end
  for i, r in ipairs(q.stats) do setShown(r.frame, i <= visible) end
  setShown(q.head, visible > 0)
  setShown(q.blank, visible == 0)
  setShown(q.more, visible > #q.stats)
  return visible > #q.stats and 348 or (211 + visible * 17)
end

local function profileName(spec)
  if spec and spec.tree then
    local key = "SPEC_" .. spec.classSlug .. "_" .. spec.tree
    return spec.name or (labels[key] and gearText(key)) or gearText("PROFILE_TREE", spec.tree)
  end
  return gearText("PROFILE_GENERAL")
end
Gear.ProfileName = profileName
function Gear.StatName(key)
  local field = "WEIGHT_" .. key
  return gearText(labels[field] and field or "STAT_" .. key)
end

local function paintProfile(p)
  local panel, data = p.weights, p.data
  local spec = data.profile
  setShown(p.profile, spec)
  if not spec then p.profileOpen = false; return end
  local totals = spec.points and table.concat(spec.points, "/")
  local name = profileName(spec)
  local buttonName = name
  if totals and #name + #totals <= 23 then buttonName = name .. "  ·  " .. totals end
  p.profile:SetText(buttonName .. (p.profileOpen and "  <" or "  >"))
  panel.title:SetText(gearText("PROFILE") .. "  ·  " .. name)
  panel.talents:SetText(totals and gearText("PROFILE_POINTS", totals) or gearText("PROFILE_GENERAL"))
  local filter = data.class == "hunter" and (data.mail and "HUNTER_MAIL" or "HUNTER_LEATHER")
  p.caption:SetText(gearText(filter or "CURRENT"))
  local role = spec.tree and "PROFILE_" .. spec.role or (totals and "PROFILE_TIE" or "PROFILE_UNKNOWN")
  panel.role:SetText(gearText(role))
  panel.aim:SetText((spec.carefulAim or 0) > 0 and gearText("PROFILE_AIM", 20 * spec.carefulAim, spec.carefulAim) or "")
  local weights = {}
  local function add(label, value)
    if value and value > 0 then weights[#weights+1] = { label=gearText(label), value=value } end
  end
  add("PROFILE_RANGED", spec.ranged)
  add("PROFILE_MAIN", spec.main)
  if data.worn[17] and data.worn[17].kind == 2 then add("PROFILE_OFF", spec.main * .5) end
  for _, key in ipairs(statOrder) do
    local field = "WEIGHT_" .. key
    add(labels[field] and field or "STAT_" .. key, spec.statWeights[key])
  end
  add("WEIGHT_armor", spec.armorWeight)
  table.sort(weights, function(a,b)
    if a.value ~= b.value then return a.value > b.value end
    return a.label < b.label
  end)
  for i, line in ipairs(panel.rows) do
    local weight = weights[i]
    setShown(line.frame, weight)
    if weight then
      line.name:SetText(weight.label)
      local value = string.format("%.2f", weight.value)
      if ns.activeLocale == "esES" then value = value:gsub("%.", ",") end
      line.value:SetText(value)
    end
  end
end

local reasons = { upgrade="HIGHER", trade="MIXED", inspect="UNCERTAIN", keep="LOWER" }
-- Leave the recipe immediately below the last visible stat. Long stat
-- lists still leave room for the seller, map, cost and route button.
local function paintRecipe(p, row, r, fixed, statEnd)
  local q, card = p.preview, p.preview.recipe
  q.guide, card.location, card.record = nil, nil, r
  setShown(card.frame, r)
  local link = fixed and ns.UI.RecipeLink.Available(r)
  setShown(q.profession, link)
  if link then q.profession:SetText(gearText("RECIPE_LINK", profession(r))) end
  if not r then return end
  local index = p.sellers[r.spell] or r.first
  local place = r.locations[index]
  card.location = place
  local count = #r.locations
  local multiple = count > 1 and fixed
  setShown(card.next, multiple)
  if multiple then card.next:SetText(index .. "/" .. count .. "  >") end
  -- An eighth attribute is still available in the item tooltip.
  local overflow = q.more:IsShown()
  if overflow then q.more:Hide() end
  local top = math.min(334, math.max(212, statEnd + 4))
  card.frame:ClearAllPoints()
  card.frame:SetPoint("TOPLEFT", q.frame, "TOPLEFT", 0, -top)
  local name, id, quality = recipeItem(r)
  local icon = ns.Crafting.Icon(id)
  if not icon then
    local _, spellIcon = ns.Names.SpellInfo(r.spell)
    icon = spellIcon or 134939
  end
  local box = card.box
  paintIcon(box, { id=id, name=name, loc=id and "recipe", icon=icon, quality=quality })
  box.fallback, box.source = name, true
  box.name:SetWidth(multiple and 255 or 320)
  box.name:SetText(name)
  box.hint = recipeHint(r, place)
  if overflow then box.hint = box.hint .. "\n" .. gearText("STATS_MORE") end
  q.candidate.hint = box.hint
  local sub = recipeSkill(r)
  q.source:SetText(recipeTitle(r) .. (sub and ("\n" .. sub) or ""))
  local first, second, third
  if place then
    first = locationName(place)
    second = positionText(place)
    third = requirements(place)
    if fixed then
      local guide = { guideKey="recipe:" .. r.spell .. ":" .. place.id, guideIcon=icon, guideTitle=first }
      local label = first .. " · " .. title(row.item)
      if place.kind == "brd" or place.kind == "dm" then
        guide.guideTitle = gearText(place.kind == "brd" and "RECIPE_BRD" or "RECIPE_DM")
        label = guide.guideTitle .. " · " .. first
      end
      local arrow = ns.UI.Arrow
      if arrow and arrow.GuideRow then
        arrow:GuideRow(p.shell, guide, place.position, label, gearText("RECIPE_KIND", profession(r)))
      end
      if guide.click then
        q.guide = guide
        q.open:SetText(guide.guiding and guide.action or gearText(r.trainer and "RECIPE_TRAIN" or "RECIPE_TRAVEL"))
        q.open:Show()
      end
    end
  else
    first = recipeOrigin(r)
    if r.inBags then first = gearText("RECIPE_IN_BAG") end
    second = recipeExtra(r)
    if r.cardId and fixed then q.open:Show() end
    if not second and not r.known and not r.inBags and not r.repair and not r.otherSide
      and r.sources and r.sources:find("r", 1, true) then
      second = gearText("RECIPE_SPECIAL")
    end
  end
  if row.source.kind == "dungeon" or row.source.kind == "drop" then
    local drop = optionSource(row)
    if not second then second = drop end
    box.hint = box.hint .. "\n" .. drop
    q.candidate.hint = box.hint
  end
  card.person:SetText(first)
  box.recipe = r
  box.recipeSummary = {
    product=title(row.item), icon=row.item.icon,
    source=recipeTitle(r) .. "  ·  " .. first,
    detail=place and requirements(place, true) or second or sub,
    hint=r.pattern and gearText("RECIPE_INSPECT"),
  }
  card.person:SetWidth(place and multiple and 255 or 320)
  color(card.person, r.known and "successFg" or "text")
  card.position:SetText(second or "")
  card.price:SetText(third or "")
  local height = third and 75 or second and 57 or 42
  card.frame:SetHeight(height)
  if top + height > 346 then
    -- Keep both explanations in the hover text when the card needs the space.
    box.hint = box.hint .. "\n" .. q.reason:GetText()
    if q.estimate:IsShown() then box.hint = box.hint .. "\n" .. q.estimate:GetText() end
    q.candidate.hint = box.hint
    q.reason:Hide()
    if top + height > 378 then q.estimate:Hide() end
  end
  if box.hovered then pcall(tooltip, box) end
end

local function preview(p)
  local q, data = p.preview, p.data
  local slot = p.hoverSlot or (not p.profileOpen and p.pinned and p.focus)
  if not q or not data then return end
  setShown(q.frame, slot)
  setShown(p.weights.frame, not slot and p.profileOpen)
  setShown(p.body, not slot and not p.profileOpen)
  q.slot = slot
  if not slot then q.guide = nil; return end
  local fixed = p.pinned and slot == p.focus
  local list = fixed and p.single and { p.single } or data.bySlot[slot]
  local index = math.max(1, math.min(fixed and p.choice or 1, #list))
  local row = list[index]
  if fixed then
    p.choice = index
    p.choiceKey = row and Review.OptionKey(row)
  end
  q.entry = row
  q.slotName:SetText(slotName(slot))
  q.status:SetText(levelStatus(data, slot))
  if data.below[slot] then q.status:SetTextColor(1,0.79,0.44) else color(q.status, "text") end
  showPiece(q.current, slot, data.worn[slot], slotTitle(data, slot))
  setShown(q.candidate, row)
  setShown(q.source, row)
  setShown(q.open, fixed and row and row.source.questId)
  setShown(q.back, fixed)
  setShown(q.pin, not fixed)
  setShown(q.prev, fixed and #list > 1)
  setShown(q.next, fixed and #list > 1)
  setShown(q.pager, #list > 1)
  q.prev:SetEnabled(index > 1)
  q.next:SetEnabled(index < #list)
  q.pager:SetText(string.format("%d / %d", index, #list))
  q.reason:Show()
  q.candidate.hint = nil
  if row then
    local item = row.item
    local identified = item.id and item.loc
    q.verdict:SetText(identified and gearText(row.verdict) or gearText("inspect"))
    color(q.verdict, verdictColor(row.verdict))
    q.points:SetText(row.delta and gearText("EST_POINTS", decimal(row.delta)) or "")
    showPiece(q.candidate, slot, item, title(item), row.source)
    q.source:SetText(optionSource(row))
    local reason = reasons[row.verdict]
    if row.verdict == "inspect" and (item.setBonus or (row.old and row.old.setBonus)) then reason = "SET_INFO" end
    if row.second then reason = "SECOND_WEAPON"
    elseif row.ratingChange then reason = "RATING_INFO"
    elseif row.meleeChange then reason = "MELEE_INFO"
    elseif row.offRole then reason = data.class == "hunter" and data.profile.main == 0 and "HUNTER_INFO" or "OFF_ROLE" end
    q.reason:SetText(identified and gearText(reason) or gearText("WISH_UNKNOWN"))
    q.open:SetText(gearText("QUEST"))
  else
    q.verdict:SetText(gearText(data.pendingCount > 0 and "CHECKING" or "NO_GAINS"))
    color(q.verdict, "muted")
    q.points:SetText("")
    q.reason:SetText(gearText(data.pendingCount > 0 and "WAITING" or "NO_ALTERNATIVE"))
  end
  q.reason:ClearAllPoints()
  q.reason:SetPoint("TOPLEFT", q.frame, "TOPLEFT", 4, row and -350 or -114)
  setShown(q.estimate, row and (row.delta or not data.profile))
  local estimate = data.profile and gearText("ESTIMATE", profileName(data.profile)) or gearText("NO_PROFILE")
  if row and row.source.kind == "vendor" then
    q.estimate:Show()
    estimate = (row.delta and (estimate .. "\n") or "") .. gearText("VENDOR_INFO")
  end
  q.estimate:SetText(estimate)
  local statEnd = compareStats(q, data, slot, row and not row.unverified and row.item)
  paintRecipe(p, row, Recipes.For(data, row), fixed, statEnd)
  paintSave(q.save, data, fixed and row)
end

local function unpin(p)
  if p.origin then
    p.mode, p.focus, p.page, p.filter = p.origin.mode, p.origin.focus, p.origin.page, p.origin.filter
  end
  p.pinned, p.choice, p.choiceKey, p.single, p.origin = false, 1, nil, nil, nil
end

local function paint(p)
  if p.pinned and p.choiceKey then
    p.choice, p.single = Review.Locate(p.data, p.focus, p.choiceKey)
    if not p.choice then unpin(p) end
  end
  local data, mode = p.data, p.mode
  if p.filter and #data.groups[p.filter] == 0 then p.filter, p.page = nil, 1 end
  local list = p.filter and data.groups[p.filter] or mode == "worn" and data.current or mode == "wish" and data.wishes
    or mode == "upgrade" and data.gains
    or p.focus and data.bySlot[p.focus] or data.comparisons
  for slot, b in ipairs(p.slots) do
    local item = data.worn[slot]
    local best = data.bySlot[slot][1]
    local low = data.below[slot]
    paintIcon(b, item)
    b.fallback = slotTitle(data, slot)
    b.hint = levelStatus(data, slot) .. "\n" .. gearText("PIN")
    local level = item and tostring(item.level or "?") or (slot == 17 and data.twoHanded and gearText("TWO_SHORT") or "–")
    b.level:SetText(level)
    if low then b.level:SetTextColor(1,0.79,0.44) else color(b.level, "value") end
    setShown(b.low, low)
    setShown(b.lowBg, low)
    local mixed = best and best.verdict == "trade" and not best.offRole
    setShown(b.plus, best and best.verdict == "upgrade")
    setShown(b.mixed, mixed)
    setShown(b.plusBg, mixed or (best and best.verdict == "upgrade"))
    if mixed then b.plusBg:SetColorTexture(.12,.2,.34,1) else b.plusBg:SetColorTexture(.06,.24,.14,1) end
    setShown(b.selected, p.focus == slot)
    if b.hovered then pcall(tooltip, b) end
  end
  for key, tab in pairs(p.tabs) do setShown(tab.line, key == mode) end
  local waiting = data.pendingCount > 0 and #data.gains == 0
  p.tabs.upgrade:SetText(waiting and gearText("TAB_PENDING") or gearText("UPGRADES", #data.gains))
  p.tabs.worn:SetText(gearText("EQUIPPED", data.count))
  p.tabs.wish:SetText(gearText("WISHES", #data.wishes))
  paintProfile(p)
  setShown(p.recent, p.hasRecent)
  local hasFilters = mode == "compare" and not p.focus and #data.comparisons > 0
  for key, btn in pairs(p.filters) do
    setShown(btn, hasFilters)
    if hasFilters then
      local total = #data.groups[key]
      btn:SetText(gearText("FILTER_" .. key, total))
      btn:SetEnabled(total > 0)
      setShown(btn.line, (p.filter or "all") == key)
    end
  end
  local low = mode == "worn" and data.lowCount > 0
  local alternatives = mode == "upgrade" and #data.groups.trade > 0
  setShown(p.mixedLink, alternatives)
  if alternatives then p.mixedLink:SetText("±  " .. gearText("FILTER_trade", #data.groups.trade)) end
  setShown(p.low, low)
  if low then p.low:SetText(p.filter and gearText("SEE_ALL", data.count) or gearText("LOW_ONLY", data.lowCount)) end
  setShown(p.all, p.focus)
  setShown(p.title, not hasFilters)
  p.title:SetWidth((low or alternatives) and 224 or p.focus and 258 or 370)
  p.title:SetText(p.focus and (slotName(p.focus) .. " · " .. slotTitle(data, p.focus))
    or mode == "worn" and gearText(p.filter and "LOW_GROUP" or "LOW_FIRST")
    or mode == "wish" and gearText("WISH_TITLE")
    or data.pendingCount > 0 and #list == 0 and gearText("CHECKING")
    or mode == "compare" and gearText("TOP_CHOICES", #list)
    or gearText(#list > 0 and "UPGRADE_TITLE" or "NO_GAINS"))
  p.pages = math.max(1, math.ceil(#list / PAGESIZE))
  p.page = math.max(1, math.min(p.page, p.pages))
  p.pager:SetText(string.format("%d / %d", p.page, p.pages))
  Skin.SetPageButton(p.prev, p.pages > 1, p.page > 1)
  Skin.SetPageButton(p.next, p.pages > 1, p.page < p.pages)
  setShown(p.pager, p.pages > 1)
  local shortcut = mode == "upgrade" and p.pages == 1 and data.lowCount > 0
  setShown(p.lowLink, shortcut)
  if shortcut then p.lowLink:SetText("!  " .. gearText("LOW_LINK", data.lowCount)) end
  setShown(p.empty, #list == 0)
  if #list == 0 then
    local message = mode == "worn" and gearText("EMPTY_WORN") or mode == "wish" and gearText("WISH_EMPTY") or
      data.pendingCount > 0 and gearText("WAITING") or
      mode == "upgrade" and #data.options > 0 and gearText("NONE") or gearText("NO_ITEMS")
    p.empty:SetText(message)
  end
  for i, btn in ipairs(p.rows) do
    local entry = list[(p.page - 1) * PAGESIZE + i]
    if entry and mode == "wish" then entry = Review.WishRow(data, entry) end
    setShown(btn, entry)
    if entry then paintRow(btn, entry, data) else btn.item, btn.source, btn.entry, btn.save.row = nil, nil, nil, nil end
  end
  preview(p)
end

local function choose(p, mode, slot, entry)
  p.profileOpen = false
  p.origin = entry and { mode=p.mode, focus=p.focus, page=p.page, filter=p.filter }
  p.single, p.choiceKey = nil, entry and entry.source and entry.verdict ~= "owned" and Review.OptionKey(entry) or nil
  p.mode, p.focus, p.page, p.filter = mode, slot, 1, nil
  p.pinned, p.choice = slot ~= nil, 1
  paint(p)
end

local function saveWish(p, btn)
  if Review.Toggle(p.data, btn.row) then paint(p) end
end

local function slotButton(p, slot, x, y)
  local btn = anchor(CreateFrame("Button", nil, p.stage), p.stage, x, y, 36, 36)
  p.slots[slot] = btn
  btn.slotId, btn.equipped, btn.slotX = slot, true, x
  badge(btn, 0, 0, 36)
  btn.level = text(btn, 0, 34, 36, 11, "value", "semibold")
  btn.level:SetJustifyH("CENTER")
  btn.lowBg = anchor(btn:CreateTexture(nil, "OVERLAY"), btn, -4, -3, 14, 15)
  btn.lowBg:SetColorTexture(0.33, 0.18, 0.04, 1)
  btn.low = text(btn, -4, -4, 14, 13, "value", "bold")
  btn.low:SetJustifyH("CENTER")
  btn.low:SetTextColor(1,0.79,0.44)
  btn.low:SetText("!")
  btn.plusBg = anchor(btn:CreateTexture(nil, "OVERLAY"), btn, 25, -3, 15, 15)
  btn.plusBg:SetColorTexture(0.06, 0.24, 0.14, 1)
  btn.plus = text(btn, 25, -6, 15, 15, "successFg", "bold")
  btn.plus:SetJustifyH("CENTER")
  btn.plus:SetText("+")
  btn.mixed = text(btn, 25, -5, 15, 14, "value", "bold")
  btn.mixed:SetJustifyH("CENTER")
  btn.mixed:SetTextColor(.65,.84,1)
  btn.mixed:SetText("±")
  btn.selected = anchor(btn:CreateTexture(nil, "OVERLAY"), btn, -3, 0, 3, 36)
  Skin.PaintTexture(btn.selected, "accent")
  btn.preview = function(id)
    if not id and p.hoverSlot ~= slot then return end
    p.hoverSlot = id
    preview(p)
  end
  btn:SetScript("OnClick", function() choose(p, "compare", (not p.pinned or p.focus ~= slot) and slot or nil) end)
  hover(btn)
end

-- Dress-up scenery bundled with the client. Each scene is split into four
-- textures. Crop one continuous 252 x 324 portrait around the central floor
-- and leave the slot rails and captions on their own dark backgrounds.
local scenery = { [1]=131093, [2]=131101, [3]=131089, [4]=131097, [5]=131105,
  [6]=131109, [7]=455998, [8]=456006, [9]=456002, [10]=131081, [11]=131085, [22]=456010 }
local function buildBackdrop(p)
  local stage = p.stage
  p.scenery = {}
  local function tile(x, y, w, h, left, right, bottom)
    local t = anchor(stage:CreateTexture(nil, "BORDER"), stage, 1+x*1.2, 1+y*1.2, w*1.2+0.4, h*1.2+0.4)
    if t.SetTexCoord then t:SetTexCoord(left, right, 0, bottom) end
    if t.SetVertexColor then t:SetVertexColor(0.74, 0.77, 0.81) end
    p.scenery[#p.scenery+1] = t
  end
  tile(0, 0, 224, 256, 32/256, 1, 1)
  tile(224, 0, 28, 256, 0, 28/64, 1)
  tile(0, 256, 224, 68, 32/256, 1, 68/128)
  tile(224, 256, 28, 68, 0, 28/64, 68/128)
  local function shade(x, y, w, h, opacity)
    anchor(stage:CreateTexture(nil, "ARTWORK"), stage, x,y,w,h):SetColorTexture(0.04,0.06,0.09,opacity)
  end
  shade(1,1,51,389,0.78)
  shade(252,1,51,389,0.78)
  shade(52,1,200,34,0.67)
end

local function backdrop(p, raceId)
  if p.raceId == raceId and p.backgroundSet then return end
  p.raceId, p.backgroundSet = raceId, true
  local first = scenery[raceId]
  local visible = first ~= nil
  if first then
    for i, t in ipairs(p.scenery) do
      local ok, loaded = pcall(t.SetTexture, t, first + i - 1)
      if not ok or S.Public(loaded) == false then visible = false; break end
    end
  end
  for _, t in ipairs(p.scenery) do setShown(t, visible) end
end

local function buildStage(p)
  p.stage = anchor(CreateFrame("Frame", nil, p.frame, "BackdropTemplate"), p.frame, 0, 0, 304, 520)
  local stage = p.stage
  Skin.Panel(stage, "sunken")
  buildBackdrop(p)
  p.profile = button(stage, "", 53, 4, 198, function()
    p.profileOpen = not p.profileOpen
    paint(p)
  end, 28)
  buildModel(p)
  for i, slot in ipairs({1, 2, 3, 15, 5, 4, 19, 9}) do slotButton(p, slot, 10, 10 + (i-1)*49) end
  for i, slot in ipairs({10, 6, 7, 8, 11, 12, 13, 14}) do slotButton(p, slot, 258, 10 + (i-1)*49) end
  for i, slot in ipairs({16, 17, 18}) do slotButton(p, slot, 80 + (i-1)*54, 394) end
  p.rotate = {
    button(stage, "<", 44, 454, 42, function() rotate(p, p.angle - math.pi/6) end),
    button(stage, gearText("RESET"), 94, 454, 116, function() rotate(p, 0) end),
    button(stage, ">", 218, 454, 42, function() rotate(p, p.angle + math.pi/6) end),
  }
  p.drag = text(stage, 4, 491, 296, 12, "text")
  p.drag:SetText(gearText("PREVIEW_HINT"))
  p.drag:SetJustifyH("CENTER")
  if p.model then
    p.model:SetScript("OnEnter", function() p.drag:SetText(gearText("DRAG")) end)
    p.model:SetScript("OnLeave", function() p.drag:SetText(gearText("PREVIEW_HINT")) end)
  end
end

local function openSource(p, shell, row)
  if not row then return end
  if GameTooltip then GameTooltip:Hide() end
  if row.wish then
    choose(p, "compare", row.slot, row)
  elseif row.source and row.source.questId then
    shell:SelectSection("chains", {cardKind="quest", cardId=row.source.questId})
  else
    choose(p, "compare", row.slot, row)
  end
end

local function buildPreview(p, right, shell)
  local frame = anchor(CreateFrame("Frame", nil, right), right, 0, 40, 370, 480)
  local q = {frame=frame, stats={}}
  p.preview = q
  local function line(y)
    anchor(frame:CreateTexture(nil, "BACKGROUND"),frame,0,y,370,1):SetColorTexture(0.52,0.6,0.74,0.23)
  end
  local function block(y, size, key)
    local f = text(frame, 4, y, 362, size, key)
    f:SetWordWrap(true)
    f:SetJustifyV("TOP")
    f:SetHeight(32)
    return f
  end
  local function piece(y)
    local b = anchor(CreateFrame("Button", nil, frame), frame, 0, y, 370, 45)
    badge(b, 4, 2, 40)
    b.useQuality = true
    b.name = text(b, 53, 2, 313, 14, "value", "semibold")
    b.info = text(b, 53, 23, 313, 12, "text")
    hover(b)
    return b
  end
  q.slotName = text(frame, 4, 0, 151, 14, "value", "bold")
  q.status = text(frame, 155, 1, 211, 13, "text", "semibold")
  q.status:SetJustifyH("RIGHT")
  q.current = piece(24)
  line(76)
  q.verdict = text(frame, 4, 84, 182, 14, "successFg", "bold")
  q.points = text(frame, 183, 85, 183, 12, "label", "semibold")
  q.points:SetJustifyH("RIGHT")
  q.candidate = piece(107)
  q.source = block(155, 12, "label")
  local function columns(y, heading)
    local f = anchor(CreateFrame("Frame", nil, frame), frame, 0, y, 370, 18)
    local r = {frame=f}
    for _, col in ipairs({ {"label",4,108,"ATTR"}, {"old",114,49,"NOW"},
      {"new",166,51,"NEW"}, {"delta",221,60,"CHANGE"}, {"points",286,78,"POINTS"} }) do
      local key = col[1]
      local v = text(f, col[2], 0, col[3], 12, heading and "label" or "text", (heading or key == "delta" or key == "points") and "semibold" or "regular")
      r[key] = v
      if key ~= "label" then v:SetJustifyH("RIGHT") end
      if heading then v:SetText(gearText(col[4])) end
    end
    return r
  end
  q.head = columns(188, true).frame
  line(207)
  for i=1,7 do
    local r = columns(211+(i-1)*17)
    q.stats[i] = r
    if i % 2 == 1 then
      anchor(r.frame:CreateTexture(nil, "BACKGROUND"), r.frame, 0,0,370,17):SetColorTexture(0.55,0.68,0.93,0.06)
    end
  end
  q.blank = block(223, 13, "muted")
  q.blank:SetText(gearText("STAT_UNKNOWN"))
  q.more = text(frame, 4, 331, 362, 11, "label")
  q.more:SetText(gearText("STATS_MORE"))
  q.reason = block(350, 12, "text")
  q.estimate = block(381, 11, "muted")
  q.pin = text(frame, 0, 423, 370, 13, "value", "semibold")
  q.pin:SetJustifyH("CENTER")
  q.pin:SetText(gearText("PIN"))
  q.save = button(frame, "", 0, 412, 193, function(self) saveWish(p,self) end)
  q.profession = button(frame, "", 201, 412, 169, function(self)
    if self:IsVisible() and p.pinned and p.focus == q.slot then
      ns.UI.RecipeLink.Open(shell, q.recipe.record)
    end
  end)
  q.open = button(frame, "", 201, 412, 169, function()
    if q.guide then
      if not p.pinned or p.focus ~= q.slot or (InCombatLockdown and InCombatLockdown()) then return end
      q.guide.click()
    elseif q.recipe.record and q.recipe.record.cardId and p.pinned and p.focus == q.slot then
      shell:SelectSection("chains", {cardKind="quest", cardId=q.recipe.record.cardId})
    elseif q.entry and q.entry.source.questId then
      openSource(p,shell,q.entry)
    end
  end)
  local card = { frame=anchor(CreateFrame("Frame", nil, frame), frame, 0, 224, 370, 75) }
  q.recipe = card
  local bg = card.frame:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(card.frame)
  bg:SetColorTexture(0.35,0.56,0.86,0.11)
  local box = anchor(CreateFrame("Button", nil, card.frame), card.frame, 0, 0, 370, 40)
  card.box = box
  badge(box, 4, 3, 34)
  box.useQuality = true
  box.name = text(box, 44, 3, 320, 12, "value", "semibold")
  card.person = text(box, 44, 20, 320, 12, "text")
  card.position = text(card.frame, 5, 39, 360, 12, "text")
  card.price = text(card.frame, 5, 56, 360, 12, "value")
  hover(box)
  card.next = button(card.frame, "", 302, 6, 65, function()
    local r = card.record
    if not r or #r.locations < 2 or not p.pinned then return end
    p.sellers[r.spell] = (p.sellers[r.spell] or r.first) % #r.locations + 1
    preview(p)
  end, 26)
  card.next:SetFrameLevel(box:GetFrameLevel() + 2)
  card.frame:Hide()
  q.prev = button(frame, "<", 0, 450, 41, function() p.choice=p.choice-1; preview(p) end)
  q.pager = text(frame, 45, 455, 76, 12, "text")
  q.pager:SetJustifyH("CENTER")
  q.next = button(frame, ">", 125, 450, 41, function() p.choice=p.choice+1; preview(p) end)
  q.back = button(frame, gearText("UNPIN"), 180, 450, 190, function()
    unpin(p)
    paint(p)
  end)
  frame:Hide()
end

local function buildWeights(p, right)
  local frame = anchor(CreateFrame("Frame", nil, right), right, 0, 40, 370, 480)
  local panel = { frame=frame, rows={} }
  p.weights = panel
  local function block(y, height, size, key)
    local f = text(frame, 4, y, 362, size, key)
    f:SetWordWrap(true)
    f:SetJustifyV("TOP")
    f:SetHeight(height)
    return f
  end
  panel.title = text(frame, 4, 2, 362, 15, "value", "bold")
  panel.talents = text(frame, 4, 27, 194, 13, "label", "semibold")
  p.caption = text(frame, 200, 27, 166, 13, "text")
  p.caption:SetJustifyH("RIGHT")
  panel.role = block(54, 46, 13, "text")
  panel.aim = text(frame, 4, 102, 362, 12, "successFg", "semibold")
  text(frame, 4, 128, 362, 12, "label", "semibold"):SetText(gearText("PROFILE_WEIGHTS"))
  for i=1,10 do
    local line = anchor(CreateFrame("Frame", nil, frame), frame, 0, 151+(i-1)*20, 370, 20)
    if i % 2 == 1 then
      anchor(line:CreateTexture(nil, "BACKGROUND"), line, 0,0,370,20):SetColorTexture(.55,.68,.93,.06)
    end
    local label = text(line, 6, 1, 268, 13, "text")
    local value = text(line, 276, 1, 88, 13, "value", "semibold")
    value:SetJustifyH("RIGHT")
    panel.rows[i] = { frame=line, name=label, value=value }
  end
  block(356, 47, 12, "text"):SetText(gearText("PROFILE_SOURCE"))
  block(405, 39, 12, "label"):SetText(gearText("PROFILE_EFFECTS"))
  panel.back = button(frame, gearText("PROFILE_CLOSE"), 180, 450, 190, function()
    p.profileOpen = false
    paint(p)
  end)
  frame:Hide()
end

local function buildChoices(p, shell)
  p.recent = button(p.frame, (ns.L or {}).NAV_RECENT or "Recent Items", 546, -44, 142, function()
    shell:SelectSection("gear", {cardKind="recent"})
  end)
  local right = anchor(CreateFrame("Frame", nil, p.frame), p.frame, RIGHT_X, 0, 370, 520)
  local x = 0
  for i, key in ipairs({"upgrade", "compare", "worn", "wish"}) do
    local width = ({97, 82, 87, 89})[i]
    local b = button(right, key == "compare" and gearText("COMPARE") or "", x, 0, width, function()
      choose(p, key)
    end)
    p.tabs[key] = b
    b.line = anchor(b:CreateTexture(nil, "OVERLAY"), b, 0, 28, width, 2)
    Skin.PaintTexture(b.line, "accent")
    x = x + width + 5
  end
  buildPreview(p, right, shell)
  buildWeights(p, right)
  right = anchor(CreateFrame("Frame", nil, right), right, 0, 0, 370, 520)
  p.body = right
  p.title = text(right, 0, 46, 370, 13, "value", "semibold")
  p.all = button(right, gearText("ALL"), 268, 41, 102, function() choose(p, "compare") end)
  local function lowest()
    if p.filter == "low" then p.filter = nil else p.filter = "low" end
    p.mode, p.page = "worn", 1
    paint(p)
  end
  p.mixedLink = button(right, "", 232, 41, 138, function()
    p.mode, p.page, p.filter = "compare", 1, "trade"
    paint(p)
  end)
  p.low = button(right, "", 232, 41, 138, lowest)
  p.lowLink = button(right, "", 0, 485, 370, lowest)
  p.filters = {}
  x = 0
  for i, key in ipairs({"all", "trade", "inspect", "keep"}) do
    local width = ({78, 84, 89, 107})[i]
    local b = button(right, "", x, 41, width, function()
      p.filter, p.page = key ~= "all" and key or nil, 1
      paint(p)
    end, 26)
    p.filters[key] = b
    b.line = anchor(b:CreateTexture(nil, "OVERLAY"), b, 0, 26, width, 2)
    Skin.PaintTexture(b.line, "accent")
    x = x + width + 4
  end
  p.empty = text(right, 10, 128, 350, 14, "text")
  p.empty:SetHeight(130)
  p.empty:SetWordWrap(true)
  p.empty:SetJustifyH("CENTER")
  for i=1,PAGESIZE do
    local b = anchor(CreateFrame("Button", nil, right), right, 0, 78 + (i-1)*98, 370, 94)
    p.rows[i] = b
    local line = anchor(b:CreateTexture(nil, "BACKGROUND"), b, 0, 0, 370, 1)
    line:SetColorTexture(0.52, 0.6, 0.74, 0.18)
    b.hover = anchor(b:CreateTexture(nil, "BACKGROUND"), b, 0, 1, 370, 93)
    b.hover:SetColorTexture(0.65, 0.74, 0.94, 0.07)
    b.hover:Hide()
    badge(b, 3, 8, 34)
    b.level = text(b, 1, 43, 38, 11, "text", "semibold")
    b.level:SetJustifyH("CENTER")
    b.verdict = text(b, 265, 6, 105, 11, "label", "semibold")
    b.verdict:SetJustifyH("RIGHT")
    b.name = text(b, 46, 5, 324, 13, "value", "semibold")
    b.useQuality = true
    b.stats = text(b, 46, 24, 324, 12, "label", "semibold")
    b.stats:SetWordWrap(true)
    b.stats:SetJustifyV("TOP")
    if b.stats.SetMaxLines then b.stats:SetMaxLines(2) end
    b.compare = text(b, 4, 43, 366, 12, "text")
    b.origin = text(b, 4, 61, 366, 12, "muted")
    b.origin:SetHeight(31)
    b.origin:SetJustifyV("TOP")
    b.origin:SetWordWrap(true)
    b.save = button(b, "", 232, 64, 138, function(self) saveWish(p,self) end, 24)
    hover(b)
    b:SetScript("OnClick", function(self) openSource(p, shell, self.entry) end)
  end
  local function turn(delta) p.page = p.page + delta; paint(p) end
  p.prev = button(right, (ns.L or {}).DETAIL_PREV or "Previous", 0, 485, 116, function() turn(-1) end)
  p.next = button(right, (ns.L or {}).DETAIL_NEXT or "Next", 254, 485, 116, function() turn(1) end)
  p.pager = text(right, 120, 488, 130, 13, "muted")
  p.pager:SetJustifyH("CENTER")
  if right.EnableMouseWheel then
    right:EnableMouseWheel(true)
    right:SetScript("OnMouseWheel", function(_, d) turn(-d) end)
  end
end

-- Coalesce bag bursts and cache fills. Never touch the model (or rebuild
-- the page) from a combat event. A hidden panel refreshes on its next open.
local function watch(p, shell)
  local frame = p.frame
  for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED", "PLAYER_LEVEL_UP",
    "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_SPECIALIZATION_CHANGED",
    "TRAIT_CONFIG_UPDATED", "ACTIVE_COMBAT_CONFIG_CHANGED", "ACTIVE_SPEC_GROUP_CHANGED",
    "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED", "PLAYER_REGEN_ENABLED", "UNIT_MODEL_CHANGED", "SKILL_LINES_CHANGED",
    "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED", "TRADE_SKILL_UPDATE",
    "CRAFT_SHOW", "CRAFT_UPDATE",
    "NEW_RECIPE_LEARNED", "LEARNED_SPELL_IN_SKILL_LINE", "CURRENCY_DISPLAY_UPDATE", "UPDATE_FACTION",
    "UPDATE_SHAPESHIFT_FORM" }) do
    pcall(frame.RegisterEvent, frame, event)
  end
  local function active()
    return shell:IsShown() and frame:IsShown() and shell._activeSection == "gear"
  end
  local function refresh()
    p.queued = nil
    if not active() or (InCombatLockdown and InCombatLockdown()) then return end
    shell:RenderSection("gear", nil, true)
  end
  frame:SetScript("OnEvent", function(_, event, id, success)
    if not active() or not p.data then return end
    if (event == "UNIT_MODEL_CHANGED" or event == "PLAYER_SPECIALIZATION_CHANGED") and S.SafeStr(id) ~= "player" then return end
    if event == "CURRENCY_DISPLAY_UPDATE" and S.SafeNum(id) and S.SafeNum(id) ~= 3402 then return end
    -- Only a druid's profile follows the form.
    if event == "UPDATE_SHAPESHIFT_FORM" and p.data.class ~= "druid" then return end
    if event == "ITEM_DATA_LOAD_RESULT" or event == "GET_ITEM_INFO_RECEIVED" then
      local itemId = S.SafeNum(id)
      if not p.data.missing[itemId] then return end
      local loaded = S.SafeBool(success)
      if loaded == nil or (not loaded and not p.data.pendingItems[itemId]) then return end
    elseif event == "PLAYER_EQUIPMENT_CHANGED" or event == "UNIT_MODEL_CHANGED" or event == "PLAYER_REGEN_ENABLED" then
      p.refreshModel = true
    end
    if p.queued then return end
    p.queued = true
    local book = event:match("^TRADE_SKILL") or event:match("^CRAFT_")
    if C_Timer and C_Timer.After then C_Timer.After(book and 0.65 or 0.15, refresh) else refresh() end
  end)
  frame:SetScript("OnHide", function() p.refreshModel = true end)
end

function Gear.Prepare(vm, comp)
  if type(GetInventoryItemID) ~= "function" or not ns.Collect.Inventory then return end
  local inv = ns.Collect:Inventory()
  local data = ns.Engine.GearAdvisor.Review(inv, comp, ns.Route and ns.Route.candidates)
  ns.Engine.GearAdvisor.AddSources(data)
  Review.Prepare(data)
  Recipes.Prepare(data, inv, comp)
  local missing = 0
  data.pendingCount, data.pendingItems = 0, {}
  for id in pairs(data.missing) do
    if ns.Names and ns.Names.ItemPending and ns.Names.ItemPending(id) then
      data.pendingItems[id] = true
      data.pendingCount = data.pendingCount + 1
    else
      missing = missing + 1
    end
  end
  vm.summary = gearText("SUMMARY", data.level, data.count, data.lowCount, #data.options)
  if data.pendingCount > 0 then vm.summary = vm.summary .. " · " .. gearText("LOADING", data.pendingCount) end
  if missing > 0 then vm.summary = vm.summary .. " · " .. gearText("MISSING", missing) end
  vm.summary = vm.summary .. "\n|cffffca72!  " .. gearText("LOW_RULE", Review.LEVEL_GAP)
    .. "|r    |cff9fe7a5+  " .. gearText("GAIN_LABEL") .. "|r    |cffa5d6ff±  " .. gearText("TRADE_LABEL") .. "|r"
  vm.gear = data
  vm.rows = {}
end

function Gear.Update(shell, vm)
  local p = shell.gearPanel
  if not vm.gear then
    if p then
      shell.contentBody:SetWidth(688)
      p.frame:Hide()
    end
    return
  end
  if not p then
    local card = shell.genericCard
    p = { frame=anchor(CreateFrame("Frame", nil, card), card, 16, 58, 688, 520),
      angle=0, slots={}, rows={}, tabs={}, page=1, mode="upgrade", refreshModel=true, shell=shell, sellers={} }
    buildStage(p)
    buildChoices(p, shell)
    watch(p, shell)
    shell.gearPanel = p
  end
  p.hasRecent = vm.recentItems and #vm.recentItems > 0
  shell.contentBody:SetWidth(p.hasRecent and 534 or 688)
  p.data = vm.gear
  backdrop(p, p.data.raceId)
  if vm.showUpgrades then
    p.profileOpen = false
    unpin(p)
    p.mode, p.focus, p.page, p.filter = "upgrade", nil, 1, nil
  end
  p.frame:Show()
  if p.refreshModel and not (InCombatLockdown and InCombatLockdown()) then
    displayModel(p)
    p.refreshModel = false
  end
  paint(p)
end

return Gear
