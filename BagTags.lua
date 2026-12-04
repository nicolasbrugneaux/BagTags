-- BagTags: small category icons in the top-left corner of bag and bank slots.
-- Categories: junk, bind-on-equip (not yet bound), equipment set, quest items
-- (needed by an active quest / starts a quest / needed by a quest later / generic quest item).
-- Quest knowledge comes from QuestieDB (LibQuestieDB) when it is loaded.

local ADDON = ...
local BagTags = {}
_G.BagTags = BagTags

--------------------------------------------------------------------------------
-- Categories (order = display priority, left to right)
--------------------------------------------------------------------------------

-- `questie` = texture from Questie's Icons folder, used when Questie is loaded; `texture` is the fallback.
local QUESTIE_ICONS = "Interface\\AddOns\\Questie\\Icons\\"
local WHITE = { 1, 1, 1 }
-- `desaturate` + `color` tints an icon (questLater/questLaterHigh: Questie's grey "!",
-- tinted green / red). `modifier` categories are not drawn: they change other icons.
local QUEST_BANG = "Interface\\GossipFrame\\AvailableQuestIcon" -- the game's "!" (used without Questie)
-- Items only needed by repeatable quests (turn-ins) get their quest icon tinted blue instead,
-- like Questie's blue repeatable-quest marks.
local REPEATABLE_COLOR = { 0.35, 0.65, 1 }
local CATEGORIES = {
  -- Quest items: a "!" (gold = in your log; the grey "!" tinted for the other states)
  { key = "questActive", label = "Needed by a quest in your log",     quest = true, questie = "available.blp",      texture = QUEST_BANG },
  { key = "questStart",  label = "Starts a quest",                    quest = true, questie = "QuestBook.png",      texture = "Interface\\Icons\\INV_Misc_Book_08", crop = true },
  { key = "questLater",  label = "Needed later: a quest you can do now", quest = true, questie = "available_gray.blp", texture = QUEST_BANG, desaturate = true, color = { 0.45, 1, 0.4 } },
  { key = "questLaterHigh", label = "Needed later: quest level too high for now", quest = true, questie = "available_gray.blp", texture = QUEST_BANG, desaturate = true, color = { 1, 0.4, 0.35 } },
  { key = "questItem",   label = "Quest item (no known open quest)",  quest = true, questie = "available_gray.blp", texture = QUEST_BANG, desaturate = true, alpha = 0.6 },
  { key = "repeatable",  label = "Repeatable turn-in: quest icon tinted blue", modifier = true, questie = "available_gray.blp", texture = QUEST_BANG, desaturate = true, color = REPEATABLE_COLOR },
  { key = "questSellable", label = "Coin: quest-used item you can sell on the Auction House", badge = true, texture = "Interface\\AddOns\\BagTags\\Media\\Coin" },
  { key = "equipSet",    label = "Part of an equipment set",       texture = "Interface\\Icons\\INV_Sword_04", crop = true },
  { key = "boe",         label = "Bind on Equip (not bound yet)",  texture = "Interface\\GroupFrame\\UI-Group-MasterLooter" },
  -- Not drawn as an icon: the item's own icon is greyed out instead (texture is only the menu sample)
  { key = "junk",        label = "Junk (poor quality): greyed out", grayout = true, texture = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01", crop = true, desaturate = true },
}
local CATEGORY_BY_KEY = {}
local NUM_ICON_CATEGORIES = 0 -- categories drawn as their own icon (badges excluded)
for _, c in ipairs(CATEGORIES) do
  CATEGORY_BY_KEY[c.key] = c
  if not (c.badge or c.grayout or c.modifier) then NUM_ICON_CATEGORIES = NUM_ICON_CATEGORIES + 1 end
end

local DEFAULTS = { size = 13, maxIcons = 3, tooltip = true, sellJunk = false, openReagent = true, disabled = {}, minimap = {}, pins = {} }

-- Pins: your own tags, set with Alt+right-click, saved per item (account-wide).
-- db.pins[itemID] = { kind = "keep" | "alt" | "sell" | "custom", label = "text" (custom only) }
local PIN_TEXTURE = "Interface\\AddOns\\BagTags\\Media\\Ribbon" -- bookmark ribbon, centred in a square texture
local PIN_KINDS = {
  { key = "keep",   label = "Keep",    color = { 0.35, 0.9, 0.35 },  note = "never sold by junk selling" },
  { key = "alt",    label = "For alt", color = { 0.35, 0.65, 1 },    note = "never sold by junk selling" },
  { key = "sell",   label = "Sell",    color = { 1, 0.78, 0.15 },    note = "sold by junk selling" },
  { key = "custom", label = "Custom",  color = { 0.85, 0.5, 1 },     note = "never sold by junk selling" },
}
local PIN_BY_KEY = {}
for _, k in ipairs(PIN_KINDS) do PIN_BY_KEY[k.key] = k end

local function PinLabel(pin)
  local kind = PIN_BY_KEY[pin.kind] or PIN_BY_KEY.custom
  return (pin.kind == "custom" and pin.label and pin.label ~= "") and pin.label or kind.label, kind
end
local db

--------------------------------------------------------------------------------
-- API compatibility (this client mixes classic and modern APIs)
--------------------------------------------------------------------------------

local C_Container = C_Container
local GetContainerItemInfoRaw = (C_Container and C_Container.GetContainerItemInfo) or GetContainerItemInfo
local GetContainerItemQuestInfo = (C_Container and C_Container.GetContainerItemQuestInfo) or GetContainerItemQuestInfo
local GetContainerItemEquipmentSetInfo = (C_Container and C_Container.GetContainerItemEquipmentSetInfo) or GetContainerItemEquipmentSetInfo
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local band = bit.band

local BANK_BAG = BANK_CONTAINER or (Enum and Enum.BagIndex and Enum.BagIndex.Bank) or -1
local ITEM_CLASS_QUEST = (Enum and Enum.ItemClass and Enum.ItemClass.Questitem) or 12
local BIND_ON_EQUIP = 2

-- Returns a normalized table: { itemID, quality, isBound, hasNoValue } or nil
local function GetSlotInfo(bag, slot)
  if not GetContainerItemInfoRaw then return nil end
  local a, _, _, quality, _, _, link, _, noValue, itemID = GetContainerItemInfoRaw(bag, slot)
  if type(a) == "table" then
    return a.itemID and { itemID = a.itemID, quality = a.quality, isBound = a.isBound, hasNoValue = a.hasNoValue } or nil
  end
  if not a then return nil end
  if not itemID and link then itemID = tonumber(link:match("item:(%d+)")) end
  if not itemID then return nil end
  local isBound
  if C_Item and C_Item.IsBound and ItemLocation then
    local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
    if loc and loc:IsValid() then isBound = C_Item.IsBound(loc) end
  end
  return { itemID = itemID, quality = quality, isBound = isBound, hasNoValue = noValue }
end

local function SlotQuestInfo(bag, slot)
  if not GetContainerItemQuestInfo then return nil end
  local a, questID, isActive = GetContainerItemQuestInfo(bag, slot)
  if type(a) == "table" then return a.isQuestItem, a.questID, a.isActive end
  return a, questID, isActive
end

local function IsQuestCompleted(questID)
  if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
    if C_QuestLog.IsQuestFlaggedCompleted(questID) then return true end
  elseif IsQuestFlaggedCompleted then
    if IsQuestFlaggedCompleted(questID) then return true end
  end
  -- Questie keeps its own completed list (also covers some edge cases)
  local q = _G.Questie
  local complete = q and q.db and q.db.char and q.db.char.complete
  return complete and complete[questID] and true or false
end

--------------------------------------------------------------------------------
-- Quest log snapshot
--------------------------------------------------------------------------------

local questLog = {} -- [questID] = true

local function ScanQuestLog()
  wipe(questLog)
  if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
    local n = C_QuestLog.GetNumQuestLogEntries()
    for i = 1, n do
      local info = C_QuestLog.GetInfo(i)
      if info and not info.isHeader and info.questID and info.questID > 0 then
        questLog[info.questID] = true
      end
    end
  elseif GetNumQuestLogEntries and GetQuestLogTitle then
    local n = GetNumQuestLogEntries()
    for i = 1, n do
      local _, _, _, isHeader, _, _, _, questID = GetQuestLogTitle(i)
      if not isHeader and questID and questID > 0 then questLog[questID] = true end
    end
  end
end

--------------------------------------------------------------------------------
-- Equipment sets (fallback when the per-slot API is missing)
--------------------------------------------------------------------------------

local setItemIDs = {}  -- [itemID] = icon of the first set containing it (or true)
local setIconByName = {} -- [set name] = icon

local setNamesByItem = {} -- [itemID] = { set name, ... }

local function ScanEquipmentSets()
  wipe(setItemIDs)
  wipe(setIconByName)
  wipe(setNamesByItem)
  local sets = C_EquipmentSet
  if not (sets and sets.GetEquipmentSetIDs) then return end
  for _, setID in ipairs(sets.GetEquipmentSetIDs() or {}) do
    local name, icon = nil, nil
    if sets.GetEquipmentSetInfo then name, icon = sets.GetEquipmentSetInfo(setID) end
    icon = icon or true
    if name then setIconByName[name] = icon end
    if sets.GetItemIDs then
      for _, id in pairs(sets.GetItemIDs(setID) or {}) do
        if type(id) == "number" and id > 0 then
          if not setItemIDs[id] then setItemIDs[id] = icon end
          if name then
            setNamesByItem[id] = setNamesByItem[id] or {}
            table.insert(setNamesByItem[id], name)
          end
        end
      end
    end
  end
end

-- Returns (icon, setNames): icon of the (first) equipment set this slot belongs to (true if
-- unknown), or false when the item is in no set; setNames is a readable list of set names.
local function InEquipmentSet(bag, slot, itemID)
  local fallbackNames = setNamesByItem[itemID] and table.concat(setNamesByItem[itemID], ", ")
  if GetContainerItemEquipmentSetInfo then
    local ok, inSet, setList = pcall(GetContainerItemEquipmentSetInfo, bag, slot)
    if ok and inSet ~= nil then
      if not inSet then return false end
      -- setList is a comma-separated list of set names
      local first = type(setList) == "string" and setList:match("^%s*([^,]-)%s*,") or setList
      if type(first) == "string" then first = first:match("^%s*(.-)%s*$") end
      local names = (type(setList) == "string" and setList ~= "") and setList or fallbackNames
      return (first and setIconByName[first]) or setItemIDs[itemID] or true, names
    end
  end
  return setItemIDs[itemID] or false, fallbackNames
end

--------------------------------------------------------------------------------
-- QuestieDB lookups
--------------------------------------------------------------------------------

local playerRaceBit, playerClassBit

local function PlayerBits()
  if not playerRaceBit then
    local _, _, raceID = UnitRace("player")
    local _, _, classID = UnitClass("player")
    playerRaceBit = raceID and 2 ^ (raceID - 1) or 0
    playerClassBit = classID and 2 ^ (classID - 1) or 0
  end
  return playerRaceBit, playerClassBit
end

local function QDB()
  local lib = _G.LibQuestieDB
  if lib and lib.Item and lib.Quest then return lib end
end

-- Calls fn(itemID) for every item a quest needs: item objectives, required source items,
-- and the item handed out by the quest giver.
local function ForEachQuestItem(lib, questID, fn)
  local objectives = lib.Quest.Get(questID, "objectives")
  if type(objectives) == "table" and type(objectives[3]) == "table" then
    for _, entry in pairs(objectives[3]) do
      local id = type(entry) == "table" and entry[1] or entry
      if type(id) == "number" and id > 0 then fn(id) end
    end
  end
  local sourceItems = lib.Quest.Get(questID, "requiredSourceItems")
  if type(sourceItems) == "table" then
    for _, id in pairs(sourceItems) do
      if type(id) == "number" and id > 0 then fn(id) end
    end
  end
  local src = lib.Quest.Get(questID, "sourceItemId")
  if type(src) == "number" and src > 0 then fn(src) end
end

local function QuestAvailableToPlayer(lib, questID)
  local raceBit, classBit = PlayerBits()
  local races = lib.Quest.Get(questID, "requiredRaces")
  if races and races ~= 0 and raceBit ~= 0 and band(races, raceBit) == 0 then return false end
  local classes = lib.Quest.Get(questID, "requiredClasses")
  if classes and classes ~= 0 and classBit ~= 0 and band(classes, classBit) == 0 then return false end
  return true
end

-- Items needed by quests currently in the log.
local activeItems = {}     -- [itemID] = { questID, ... }   (from QuestieDB objectives)
local activeItemNames = {} -- [lowercased item name] = { questID, ... } (from the game's objective text, no DB needed)

local function AddToList(map, key, questID)
  local list = map[key]
  if not list then list = {}; map[key] = list end
  for _, q in ipairs(list) do if q == questID then return end end
  list[#list + 1] = questID
end

local function ScanActiveQuestItems()
  wipe(activeItems)
  wipe(activeItemNames)
  local lib = QDB()
  for questID in pairs(questLog) do
    if lib then
      pcall(ForEachQuestItem, lib, questID, function(itemID) AddToList(activeItems, itemID, questID) end)
    end
    if C_QuestLog and C_QuestLog.GetQuestObjectives then
      for _, obj in ipairs(C_QuestLog.GetQuestObjectives(questID) or {}) do
        if obj.type == "item" and type(obj.text) == "string" then
          -- "Linen Cloth: 3/10" or "3/10 Linen Cloth" depending on locale
          local name = obj.text:match("^(.-):%s*%d+%s*/%s*%d+%s*$") or obj.text:match("^%d+%s*/%s*%d+%s+(.+)$")
          if name and name ~= "" then AddToList(activeItemNames, name:lower(), questID) end
        end
      end
    end
  end
end

-- Reverse index of every quest in QuestieDB: [itemID] = { questID, ... }, limited to quests
-- your race and class can take. Built once in the background, a few hundred quests per frame.
local itemToQuests, indexBuilding
-- [itemID] = { questIDs } for items any quest uses (any faction/class, done or not): AH demand signal
local anyQuestItems
-- [questID] = { questIDs that come after it }: prerequisites reversed, next-in-chain, child quests
local questNext

local function BuildQuestIndex(onDone)
  local lib = QDB()
  if not lib or itemToQuests or indexBuilding then return end
  indexBuilding = true
  local ids = lib.Quest.GetAllIds() or {}
  local building, anyBuilding, nextBuilding, i = {}, {}, {}, 1
  local function link(lib2, questID)
    for _, key in ipairs({ "preQuestSingle", "preQuestGroup" }) do
      local pre = lib2.Quest.Get(questID, key)
      if type(pre) == "table" then
        for _, p in pairs(pre) do
          if type(p) == "number" and p > 0 then AddToList(nextBuilding, p, questID) end
        end
      end
    end
    local nxt = lib2.Quest.Get(questID, "nextQuestInChain")
    if type(nxt) == "number" and nxt > 0 then AddToList(nextBuilding, questID, nxt) end
    local children = lib2.Quest.Get(questID, "childQuests")
    if type(children) == "table" then
      for _, c in pairs(children) do
        if type(c) == "number" and c > 0 then AddToList(nextBuilding, questID, c) end
      end
    end
  end
  local function markAny(questID)
    return function(itemID) AddToList(anyBuilding, itemID, questID) end
  end
  local function add(questID)
    return function(itemID)
      local list = building[itemID]
      if not list then list = {}; building[itemID] = list end
      if list[#list] ~= questID then list[#list + 1] = questID end
    end
  end
  local function step()
    local last = math.min(i + 249, #ids)
    for j = i, last do
      local questID = ids[j]
      pcall(ForEachQuestItem, lib, questID, markAny(questID))
      pcall(link, lib, questID)
      local ok, available = pcall(QuestAvailableToPlayer, lib, questID)
      if ok and available then pcall(ForEachQuestItem, lib, questID, add(questID)) end
    end
    i = last + 1
    if i <= #ids then
      C_Timer.After(0, step)
    else
      itemToQuests, anyQuestItems, questNext, indexBuilding = building, anyBuilding, nextBuilding, false
      if onDone then onDone() end
    end
  end
  step()
end

-- Per-item quest classification, cached until the quest log changes.
-- Returns { active = bool, activeQuests = {questIDs}, later = {questIDs}, starts = questID|nil }
local questCache = {}

local function QuestInfoForItem(itemID)
  local cached = questCache[itemID]
  if cached then return cached end
  local result = { later = {}, activeQuests = {} }
  local seen = {}
  local function addActive(questID)
    if seen[questID] then return end
    seen[questID] = true
    result.active = true
    table.insert(result.activeQuests, questID)
  end

  for _, questID in ipairs(activeItems[itemID] or {}) do addActive(questID) end
  local itemName = GetItemInfo(itemID)
  if itemName then
    for _, questID in ipairs(activeItemNames[itemName:lower()] or {}) do addActive(questID) end
  end

  local lib = QDB()
  if lib and lib.Item.Exists(itemID) then
    local function consider(questID)
      if seen[questID] then return end
      if questLog[questID] then
        addActive(questID)
        return
      end
      seen[questID] = true
      if not IsQuestCompleted(questID) then
        table.insert(result.later, questID)
      end
    end
    for _, questID in ipairs((itemToQuests and itemToQuests[itemID]) or {}) do consider(questID) end
    -- relatedQuests is sparse in this data set, but include it when present
    for _, questID in ipairs(lib.Item.Get(itemID, "relatedQuests") or {}) do
      if QuestAvailableToPlayer(lib, questID) then consider(questID) end
    end
    local startQuest = lib.Item.Get(itemID, "startQuest")
    if startQuest and startQuest > 0 and not questLog[startQuest] and not IsQuestCompleted(startQuest) then
      result.starts = startQuest
    end

    -- Quest items with no direct use left (e.g. Extra-Dimensional Ghost Revealer): QuestieDB
    -- doesn't list them on the later steps that need them, so follow the quest chain onward
    -- from every quest that gives or uses the item.
    if not result.active and #result.later == 0 and questNext then
      local classID = select(6, GetItemInfoInstant(itemID))
      local bindType = select(14, GetItemInfo(itemID))
      if classID == ITEM_CLASS_QUEST or bindType == 4 then
        local starts = {}
        for _, q in ipairs(lib.Item.Get(itemID, "questRewards") or {}) do starts[#starts + 1] = q end
        for _, q in ipairs((anyQuestItems and anyQuestItems[itemID]) or {}) do starts[#starts + 1] = q end

        -- Breadth-first walk: pass through finished quests, stop at the first unfinished step
        -- of each branch (that's where the item is still needed).
        local visited, queue, head = {}, {}, 1
        for _, q in ipairs(starts) do queue[#queue + 1] = { q, 0, true } end
        while head <= #queue and head <= 400 do
          local q, depth, isStart = queue[head][1], queue[head][2], queue[head][3]
          head = head + 1
          if not visited[q] then
            visited[q] = true
            if questLog[q] and not isStart then
              addActive(q)
              result.chain = true
            elseif not isStart and not IsQuestCompleted(q) then
              if QuestAvailableToPlayer(lib, q) then
                table.insert(result.later, q)
                result.chain = true
              end
            elseif depth < 25 then
              for _, nxt in ipairs(questNext[q] or {}) do queue[#queue + 1] = { nxt, depth + 1, false } end
            end
          end
        end
      end
    end
  end
  questCache[itemID] = result
  return result
end

-- Repeatable (QuestieDB specialFlags bit 1), or daily/weekly/monthly (questFlags)
local REPEAT_QUEST_FLAGS = 4096 + 32768 + 65536
local function IsRepeatableQuest(questID)
  local lib = QDB()
  if not lib then return false end
  local special = lib.Quest.Get(questID, "specialFlags") or 0
  local flags = lib.Quest.Get(questID, "questFlags") or 0
  return bit.band(special, 1) ~= 0 or bit.band(flags, REPEAT_QUEST_FLAGS) ~= 0
end

--------------------------------------------------------------------------------
-- Slot classification
--------------------------------------------------------------------------------

-- Returns tags ([category key] = true or icon) and why ([category key] = reason data):
--   why.questActive / why.questLater = { questIDs }, why.questStart = questID, why.equipSet = "set names"
local function Classify(bag, slot)
  local info = GetSlotInfo(bag, slot)
  if not info then return nil end
  local itemID = info.itemID
  local tags, why = {}, { itemID = itemID }

  local _, _, _, _, _, classID = GetItemInfoInstant(itemID)
  local bindType = select(14, GetItemInfo(itemID)) -- nil until cached; GET_ITEM_INFO_RECEIVED refreshes

  -- Quests
  local q = QuestInfoForItem(itemID)
  local isQuestItem, startsQuestID, startsActive = SlotQuestInfo(bag, slot)
  why.chain = q.chain
  if q.active then tags.questActive = true; why.questActive = q.activeQuests end
  if (q.starts) or (startsQuestID and startsQuestID > 0 and not startsActive and not IsQuestCompleted(startsQuestID)) then
    tags.questStart = true
    why.questStart = q.starts or startsQuestID
  end
  if not tags.questActive and #q.later > 0 then
    -- Split by level: quests you could do now vs. ones you're too low for.
    -- Too high = below its required level, or the quest is "red" in the quest log
    -- (5+ levels above you; requiredLevel is often missing or very low in the data).
    -- Only one of the two tags is shown; "can do now" wins.
    local lib, level = QDB(), UnitLevel("player") or 0
    local now, high = {}, {}
    for _, questID in ipairs(q.later) do
      local req = lib and lib.Quest.Get(questID, "requiredLevel") or 0
      local qlevel = lib and lib.Quest.Get(questID, "questLevel") or 0
      local tooHigh = req > level or (qlevel > 0 and qlevel - level >= 5)
      table.insert(tooHigh and high or now, questID)
    end
    if #now > 0 then
      tags.questLater = true
      why.questLater = now
    else
      tags.questLaterHigh = true
    end
    if #high > 0 then why.questLaterHigh = high end
  end
  if not (tags.questActive or tags.questStart or tags.questLater or tags.questLaterHigh)
    and (classID == ITEM_CLASS_QUEST or isQuestItem) then
    tags.questItem = true
  end
  -- Repeatable turn-ins (e.g. cloth donations): only when every quest that needs it repeats,
  -- so a one-off quest need keeps its normal colour. Not drawn itself: it tints the quest icon.
  local needs = why.questActive or why.questLater or why.questLaterHigh
  if needs and #needs > 0 then
    local allRepeatable = true
    for _, questID in ipairs(needs) do
      if not IsRepeatableQuest(questID) then allRepeatable = false; break end
    end
    tags.repeatable = allRepeatable or nil
  end
  -- Quest-related but tradeable on the Auction House (e.g. Goretusk Liver): coin badge on the
  -- quest icon. Tradeable = not bound to you, and not bind-on-pickup (1) or quest-bound (4).
  -- Also covers items only used by quests you've already done (or another faction's): other
  -- players still need them, so they're worth listing.
  local questRelated = tags.questActive or tags.questStart or tags.questLater or tags.questLaterHigh or tags.questItem
    or (anyQuestItems and anyQuestItems[itemID])
  if questRelated then
    -- bindType 0 = never binds, so it's tradeable even when the bound flag isn't reported
    if bindType == 0 or (info.isBound == false and bindType and bindType ~= 1 and bindType ~= 4) then
      tags.questSellable = true
      why.questSellable = anyQuestItems and anyQuestItems[itemID]
    end
  end

  -- Gear
  local setIcon, setNames = InEquipmentSet(bag, slot, itemID)
  if setIcon then tags.equipSet = setIcon; why.equipSet = setNames end -- icon (fileID/path) or true
  if bindType == BIND_ON_EQUIP and info.isBound == false then tags.boe = true end

  -- Junk
  if info.quality == 0 and not info.hasNoValue then tags.junk = true end

  -- Your own pin (not a category: drawn in the top-right corner)
  tags.pin = db.pins[itemID]

  return tags, why
end

--------------------------------------------------------------------------------
-- Overlay rendering
--------------------------------------------------------------------------------

local overlays = setmetatable({}, { __mode = "k" }) -- [button] = overlay frame

local function GetOverlay(button)
  local o = overlays[button]
  if o then return o end
  o = CreateFrame("Frame", nil, button)
  o:SetAllPoints(button)
  o:SetFrameLevel(button:GetFrameLevel() + 5)
  o:EnableMouse(false)
  o.icons = {}
  overlays[button] = o
  return o
end

local function GetIcon(o, i)
  local t = o.icons[i]
  if t then return t end
  local bg = o:CreateTexture(nil, "ARTWORK")
  bg:SetColorTexture(0, 0, 0, 0.6)
  t = o:CreateTexture(nil, "OVERLAY")
  t.bg = bg
  o.icons[i] = t
  return t
end

-- Junk look: grey out the button's own item icon. Only undo what we applied, so Blizzard's
-- own desaturation (e.g. a locked item being moved) is left alone.
local grayed = setmetatable({}, { __mode = "k" })

local function ButtonIcon(button)
  local name = button:GetName()
  return button.icon or button.Icon or (name and _G[name .. "IconTexture"])
end

local function ApplyJunkLook(button, on)
  local icon = ButtonIcon(button)
  if not icon then return end
  if on then
    icon:SetDesaturated(true)
    icon:SetVertexColor(0.6, 0.6, 0.6)
    grayed[button] = true
  elseif grayed[button] then
    icon:SetDesaturated(false)
    icon:SetVertexColor(1, 1, 1)
    grayed[button] = nil
  end
end

local function Render(button, tags, ignorePause)
  local o = overlays[button]
  if db.paused and not ignorePause then tags = nil end -- right-click on the minimap button pauses all tags
  ApplyJunkLook(button, tags and tags.junk and not db.disabled.junk or false)
  if not tags or not next(tags) then
    if o then o:Hide() end
    return
  end
  o = o or GetOverlay(button)
  local size = db.size
  local n = 0
  local questIcon
  for _, cat in ipairs(CATEGORIES) do
    if not (cat.badge or cat.grayout or cat.modifier) and tags[cat.key] and not db.disabled[cat.key] and n < db.maxIcons then
      n = n + 1
      local t = GetIcon(o, n)
      t:ClearAllPoints()
      t:SetSize(size, size)
      t:SetPoint("TOPLEFT", o, "TOPLEFT", 1 + (n - 1) * (size + 1), -1)
      local value = tags[cat.key]
      t:SetTexture((type(value) == "number" or type(value) == "string") and value or cat.texture)
      if cat.crop then t:SetTexCoord(0.08, 0.92, 0.08, 0.92) else t:SetTexCoord(0, 1, 0, 1) end
      if tags.repeatable and not db.disabled.repeatable
        and (cat.key == "questActive" or cat.key == "questLater" or cat.key == "questLaterHigh") then
        t:SetDesaturated(true)
        t:SetVertexColor(unpack(REPEATABLE_COLOR))
      else
        t:SetDesaturated(cat.desaturate and true or false)
        t:SetVertexColor(unpack(cat.color or WHITE))
      end
      t:SetAlpha(cat.alpha or 1)
      t:Show()
      t.bg:ClearAllPoints()
      t.bg:SetPoint("TOPLEFT", t, "TOPLEFT", -1, 1)
      t.bg:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", 1, -1)
      t.bg:SetShown(cat.crop and true or false) -- backing only for square icons
      if cat.quest and not questIcon then questIcon = t end
    end
  end
  local badgeCat = CATEGORY_BY_KEY.questSellable
  -- No quest icon to sit on (e.g. quest already done): show the coin as its own icon
  if tags.questSellable and not questIcon and not db.disabled.questSellable and n < db.maxIcons then
    n = n + 1
    local t = GetIcon(o, n)
    t:ClearAllPoints()
    t:SetSize(size, size)
    t:SetPoint("TOPLEFT", o, "TOPLEFT", 1 + (n - 1) * (size + 1), -1)
    t:SetTexture(badgeCat.texture)
    t:SetTexCoord(0, 1, 0, 1)
    t:SetDesaturated(false)
    t:SetVertexColor(1, 1, 1)
    t:SetAlpha(1)
    t:Show()
    t.bg:Hide()
  end
  for i = n + 1, #o.icons do
    o.icons[i]:Hide()
    o.icons[i].bg:Hide()
  end

  -- Coin badge on the quest icon for quest items that can be sold
  if questIcon and tags.questSellable and not db.disabled.questSellable then
    if not o.badge then o.badge = o:CreateTexture(nil, "OVERLAY", nil, 2) end
    local b = o.badge
    local bs = math.max(6, math.floor(size * 0.6 + 0.5))
    b:ClearAllPoints()
    b:SetSize(bs, bs)
    b:SetPoint("CENTER", questIcon, "BOTTOMRIGHT", -1, 1)
    b:SetTexture(badgeCat.texture)
    b:Show()
  elseif o.badge then
    o.badge:Hide()
  end

  -- Pin: a bookmark ribbon hanging from the top-right edge (not counted against "max icons").
  -- The ribbon fills the middle of its texture, so draw it larger and shift it right.
  local pin = tags.pin
  if pin then
    if not o.pin then o.pin = o:CreateTexture(nil, "OVERLAY", nil, 3) end
    local _, kind = PinLabel(pin)
    local ps = math.floor(size * 1.4 + 0.5)
    o.pin:ClearAllPoints()
    o.pin:SetSize(ps, ps)
    o.pin:SetPoint("TOPRIGHT", o, "TOPRIGHT", math.floor(ps * 0.22 + 0.5), 0)
    o.pin:SetTexture(PIN_TEXTURE)
    o.pin:SetVertexColor(unpack(kind.color))
    o.pin:Show()
  elseif o.pin then
    o.pin:Hide()
  end
  o:SetShown(n > 0 or pin ~= nil)
end

local buttonSlots = setmetatable({}, { __mode = "k" }) -- [button] = { bag, slot } (for tooltips)

local pinHooked = setmetatable({}, { __mode = "k" })

local function UpdateButton(button, bag, slot)
  if not (button and bag and slot) then return end
  local pos = buttonSlots[button]
  if pos then pos[1], pos[2] = bag, slot else buttonSlots[button] = { bag, slot } end
  -- Alt+right-click opens the pin menu. With a modifier held the game treats it as a
  -- modified click, so the item is not used.
  if not pinHooked[button] and button.HookScript then
    pinHooked[button] = true
    button:HookScript("OnClick", function(self, mouseButton)
      if mouseButton == "RightButton" and IsAltKeyDown() and BagTags.OpenPinMenu then
        local p = buttonSlots[self]
        if p then BagTags.OpenPinMenu(self, p[1], p[2]) end
      end
    end)
  end
  Render(button, (Classify(bag, slot)))
end

--------------------------------------------------------------------------------
-- Finding bag / bank item buttons (classic-style and modern-style frames)
--------------------------------------------------------------------------------

local function ButtonFromIter(a, b)
  if type(b) == "table" then return b end
  if type(a) == "table" then return a end
end

local function BagSlotOf(button)
  if button.GetBankTabID and button.GetContainerSlotID then
    local ok, bag = pcall(button.GetBankTabID, button)
    if ok and bag then return bag, button:GetContainerSlotID() end
  end
  if button.GetBagID then
    local ok, bag = pcall(button.GetBagID, button)
    if ok and bag then return bag, button:GetID() end
  end
  local parent = button:GetParent()
  if parent and parent.GetID then return parent:GetID(), button:GetID() end
end

local function ForEachInContainerFrame(frame, fn)
  if frame.EnumerateValidItems then
    for a, b in frame:EnumerateValidItems() do
      local button = ButtonFromIter(a, b)
      if button then
        local bag, slot = BagSlotOf(button)
        fn(button, bag, slot)
      end
    end
    return
  end
  local name = frame:GetName()
  if not name then return end
  local bag = frame:GetID()
  for i = 1, frame.size or 0 do
    local button = _G[name .. "Item" .. i]
    if button then fn(button, bag, button:GetID()) end
  end
end

local function ForEachButton(fn)
  for i = 1, (NUM_CONTAINER_FRAMES or 13) do
    local frame = _G["ContainerFrame" .. i]
    if frame and frame:IsShown() then ForEachInContainerFrame(frame, fn) end
  end
  if ContainerFrameCombinedBags and ContainerFrameCombinedBags:IsShown() then
    ForEachInContainerFrame(ContainerFrameCombinedBags, fn)
  end
  -- Classic bank main slots
  if BankFrame and BankFrame:IsShown() then
    for i = 1, (NUM_BANKGENERIC_SLOTS or 28) do
      local button = _G["BankFrameItem" .. i]
      if button then fn(button, BANK_BAG, button:GetID()) end
    end
  end
  -- Modern bank panel
  if BankPanel and BankPanel:IsShown() and BankPanel.EnumerateValidItems then
    for a, b in BankPanel:EnumerateValidItems() do
      local button = ButtonFromIter(a, b)
      if button then
        local bag, slot = BagSlotOf(button)
        fn(button, bag, slot)
      end
    end
  end
end

local function RefreshAll()
  ForEachButton(UpdateButton)
end

local refreshPending = false
local function RequestRefresh()
  if refreshPending then return end
  refreshPending = true
  C_Timer.After(0.05, function()
    refreshPending = false
    RefreshAll()
  end)
end
BagTags.Refresh = RequestRefresh

local function InvalidateQuests()
  wipe(questCache)
  ScanQuestLog()
  ScanActiveQuestItems()
  RequestRefresh()
end

--------------------------------------------------------------------------------
-- Reagent bag follows the backpack
--------------------------------------------------------------------------------

-- Opening the backpack (B, the bag button, a vendor or the bank) also opens the reagent bag,
-- and closing it closes the reagent bag. Only acts when the backpack opens or closes, so
-- closing the reagent bag by hand keeps it closed until the backpack is opened again.
local REAGENT_BAG = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
local backpackWasOpen = false
local reagentSyncPending = false

local function BackpackOpen()
  if ContainerFrameCombinedBags and ContainerFrameCombinedBags:IsShown() then return true end
  return IsBagOpen and IsBagOpen(0) and true or false
end

local function SyncReagentBag()
  reagentSyncPending = false
  local open = BackpackOpen()
  if open == backpackWasOpen then return end
  backpackWasOpen = open
  if not (db.openReagent and REAGENT_BAG and IsBagOpen and OpenBag and CloseBag) then return end
  if (C_Container.GetContainerNumSlots(REAGENT_BAG) or 0) == 0 then return end -- no reagent bag equipped
  if open and not IsBagOpen(REAGENT_BAG) then
    OpenBag(REAGENT_BAG)
  elseif not open and IsBagOpen(REAGENT_BAG) then
    CloseBag(REAGENT_BAG)
  end
end

local function RequestReagentSync()
  if reagentSyncPending then return end
  reagentSyncPending = true
  C_Timer.After(0, SyncReagentBag) -- next frame: let the bag frames settle first
end

--------------------------------------------------------------------------------
-- Hooks
--------------------------------------------------------------------------------

local function InstallHooks()
  -- Classic-style container frames
  if ContainerFrame_Update then
    hooksecurefunc("ContainerFrame_Update", function(frame)
      ForEachInContainerFrame(frame, UpdateButton)
    end)
  end
  if BankFrameItemButton_Update then
    hooksecurefunc("BankFrameItemButton_Update", function(button)
      if button and not button.isBag then
        local parent = button:GetParent()
        local bag = (parent == BankFrame or parent == (BankSlotsFrame or false)) and BANK_BAG or (parent and parent:GetID())
        UpdateButton(button, bag, button:GetID())
      end
    end)
  end
  -- Modern-style container frames: hook instances, they own copies of mixin methods
  local function HookFrame(frame)
    if not frame or frame.BagTagsHooked then return end
    frame.BagTagsHooked = true
    if frame.UpdateItems then hooksecurefunc(frame, "UpdateItems", RequestRefresh) end
    frame:HookScript("OnShow", RequestRefresh)
  end
  for i = 1, (NUM_CONTAINER_FRAMES or 13) do HookFrame(_G["ContainerFrame" .. i]) end
  HookFrame(ContainerFrameCombinedBags)
  -- Reagent bag follows the backpack
  local function HookSync(frame)
    if not frame then return end
    frame:HookScript("OnShow", RequestReagentSync)
    frame:HookScript("OnHide", RequestReagentSync)
  end
  for i = 1, (NUM_CONTAINER_FRAMES or 13) do HookSync(_G["ContainerFrame" .. i]) end
  HookSync(ContainerFrameCombinedBags)
  if BankFrame then BankFrame:HookScript("OnShow", RequestRefresh) end
  if BankPanel then HookFrame(BankPanel) end
end

--------------------------------------------------------------------------------
-- Slash command
--------------------------------------------------------------------------------

local function Print(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99BagTags|r: " .. msg) end

-- Inline |T markup for a category icon, cropped and/or tinted like in the bags
-- (markup can't desaturate, so tints on gold icons come out a little warmer)
local function IconMarkup(texture, cat, color)
  color = color or cat.color
  if not (cat.crop or color) then return ("|T%s:14:14|t"):format(texture) end
  local lo, hi = cat.crop and 5 or 0, cat.crop and 59 or 64
  local s = ("|T%s:14:14:0:0:64:64:%d:%d:%d:%d"):format(texture, lo, hi, lo, hi)
  if color then
    s = s .. (":%d:%d:%d"):format(math.floor(color[1] * 255), math.floor(color[2] * 255), math.floor(color[3] * 255))
  end
  return s .. "|t"
end

local function IconString(cat)
  local texture = cat.texture
  if cat.key == "equipSet" then
    for _, icon in pairs(setIconByName) do
      if icon ~= true then texture = icon; break end
    end
  end
  return IconMarkup(texture, cat)
end

-- Swap in Questie's icons when Questie is loaded (they match its map/tracker icons).
local function ResolveTextures()
  local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
  if not (isLoaded and isLoaded("Questie")) then return end
  for _, cat in ipairs(CATEGORIES) do
    if cat.questie then
      cat.texture = QUESTIE_ICONS .. cat.questie
      cat.crop = nil
    end
  end
end

local function PrintHelp()
  Print("categories (/bagtags toggle <key>):")
  for _, cat in ipairs(CATEGORIES) do
    local state = db.disabled[cat.key] and "|cffff4040off|r" or "|cff40ff40on|r"
    Print(("  %s |cffffd100%s|r - %s [%s]"):format(IconString(cat), cat.key, cat.label, state))
  end
  Print(("/bagtags size <8-24> (now %d), /bagtags max <1-%d> (now %d)"):format(db.size, NUM_ICON_CATEGORIES, db.maxIcons))
  Print("/bagtags (no argument) opens the options menu.")
  Print("/bagtags why <item> explains why an item in your bags has (or lacks) a tag.")
  Print("/bagtags minimap shows/hides the minimap button, /bagtags pause pauses all tags.")
  Print("Alt+right-click an item to pin it (Keep, For alt, Sell, or your own label). /bagtags pins lists them, /bagtags unpin all clears them.")
  Print(("/bagtags sell sells your junk at an open vendor, /bagtags autosell (now %s) does it on every visit.")
    :format(db.sellJunk and "on" or "off"))
  Print(("/bagtags reagent (now %s): open the reagent bag along with your backpack.")
    :format(db.openReagent and "on" or "off"))
  Print(QDB() and "QuestieDB detected: quest tags active." or "|cffff8040QuestieDB not loaded|r: only basic quest tags.")
end

--------------------------------------------------------------------------------
-- Options panel (Esc > Options > AddOns > BagTags)
--------------------------------------------------------------------------------

local optionsPanel, optionsCategory

local function ApplyIconLook(tex, cat)
  local texture = cat.texture
  if cat.key == "equipSet" then
    for _, icon in pairs(setIconByName) do
      if icon ~= true then texture = icon; break end
    end
  end
  tex:SetTexture(texture)
  if cat.crop then tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) else tex:SetTexCoord(0, 1, 0, 1) end
  tex:SetDesaturated(cat.desaturate and true or false)
  tex:SetVertexColor(unpack(cat.color or WHITE))
  tex:SetAlpha(cat.alpha or 1)
end

local function CreateSlider(parent, label, minV, maxV, get, set)
  local s = CreateFrame("Slider", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  s:SetOrientation("HORIZONTAL")
  s:SetSize(220, 17)
  s:SetHitRectInsets(0, 0, -10, -10)
  if s.SetBackdrop then
    s:SetBackdrop({
      bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
      edgeFile = "Interface\\Buttons\\UI-SliderBar-Border",
      tile = true, tileSize = 8, edgeSize = 8,
      insets = { left = 3, right = 3, top = 6, bottom = 6 },
    })
  end
  s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
  s:SetMinMaxValues(minV, maxV)
  s:SetValueStep(1)
  if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end

  local text = s:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  text:SetPoint("BOTTOMLEFT", s, "TOPLEFT", 0, 4)
  local low = s:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  low:SetPoint("TOPLEFT", s, "BOTTOMLEFT", 2, -2)
  low:SetText(minV)
  local high = s:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  high:SetPoint("TOPRIGHT", s, "BOTTOMRIGHT", -2, -2)
  high:SetText(maxV)

  s:SetScript("OnValueChanged", function(self, v)
    v = math.floor(v + 0.5)
    text:SetText(label .. ": |cffffffff" .. v .. "|r")
    if v ~= get() then set(v) end
  end)
  function s:Refresh()
    local v = get()
    self:SetValue(v)
    text:SetText(label .. ": |cffffffff" .. v .. "|r")
  end
  return s
end

-- Short name + one-line explanation per category, for the options page
local OPTION_TEXT = {
  questActive   = { "Quest in your log",  "Needed by a quest you're on right now" },
  questStart    = { "Starts a quest",     "Use it to pick up a quest you haven't done" },
  questLater    = { "Needed later",       "A quest or chain step you can do now (green)" },
  questLaterHigh = { "Needed later, level too high", "Only for quests 5+ levels above you (red)" },
  questItem     = { "Unused quest item",  "No open quest needs it: usually safe to destroy" },
  repeatable    = { "Repeatable turn-ins", "Quest icon turns blue if only repeatable quests need it" },
  questSellable = { "Sellable on the AH", "Coin on tradeable items that quests use" },
  equipSet      = { "Equipment set",      "Shows the set's own icon" },
  boe           = { "Bind on Equip",      "Not bound yet, so it can still be traded" },
  junk          = { "Junk",               "Grey items: their icon is greyed out" },
}

local COLUMN_LEFT, COLUMN_RIGHT, COLUMN_WIDTH = 16, 330, 290

local function CreateSectionHeader(panel, text, x, y)
  local label = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  label:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y)
  label:SetText(text)
  local line = panel:CreateTexture(nil, "ARTWORK")
  line:SetColorTexture(1, 0.82, 0, 0.25)
  line:SetHeight(1)
  line:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -4)
  line:SetWidth(COLUMN_WIDTH - 10)
  return label
end

local function CreateCheckRow(panel, x, y, name, desc, onClick)
  local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  cb:SetSize(24, 24)
  cb:SetPoint("TOPLEFT", panel, "TOPLEFT", x - 4, y)
  if cb.Text then cb.Text:SetText("") end
  if cb.text then cb.text:SetText("") end

  local icon = panel:CreateTexture(nil, "ARTWORK")
  icon:SetSize(20, 20)
  icon:SetPoint("LEFT", cb, "RIGHT", 2, 0)

  local label = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  label:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, 2)
  label:SetText(name)

  local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  sub:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -2)
  sub:SetWidth(COLUMN_WIDTH - 60)
  sub:SetJustifyH("LEFT")
  sub:SetText(desc)

  cb:SetScript("OnClick", onClick)
  -- clicking the text toggles too
  local hit = CreateFrame("Button", nil, panel)
  hit:SetPoint("TOPLEFT", icon, "TOPLEFT")
  hit:SetPoint("BOTTOMRIGHT", sub, "BOTTOMRIGHT")
  hit:SetScript("OnClick", function() cb:Click() end)

  cb.icon = icon
  return cb
end

-- A fake bag slot that BagTags renders exactly like a real one
local function CreatePreviewSlot(panel, texture, caption)
  local slot = CreateFrame("Frame", nil, panel)
  slot:SetSize(37, 37)
  local icon = slot:CreateTexture(nil, "BORDER")
  icon:SetAllPoints()
  icon:SetTexture(texture)
  icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  slot.icon = icon
  local border = slot:CreateTexture(nil, "ARTWORK")
  border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
  border:SetSize(62, 62)
  border:SetPoint("CENTER")
  local text = slot:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  text:SetPoint("LEFT", slot, "RIGHT", 14, 0)
  text:SetWidth(COLUMN_WIDTH - 70)
  text:SetJustifyH("LEFT")
  text:SetText(caption)
  return slot
end

local function CreateOptionsPanel()
  local panel = CreateFrame("Frame")
  panel.name = "BagTags"

  -- Header ------------------------------------------------------------------
  local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", COLUMN_LEFT, -16)
  title:SetText("BagTags")

  local version = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  version:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 6, 1)
  local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  version:SetText(getMeta and ("v" .. (getMeta(ADDON, "Version") or "?")) or "")

  local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
  sub:SetText("Small icons in the corner of bag and bank slots, so you can sort your items at a glance.")

  local status = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  status:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -16, -20)

  local checks = {}
  local function OnCategoryClick(self)
    db.disabled[self.cat.key] = (not self:GetChecked()) or nil
    panel.RefreshPreview()
    RequestRefresh()
  end
  local function AddCategoryRows(keys, x, y, step)
    for _, key in ipairs(keys) do
      local cat = CATEGORY_BY_KEY[key]
      local text = OPTION_TEXT[key]
      local cb = CreateCheckRow(panel, x, y, text[1], text[2], OnCategoryClick)
      cb.cat = cat
      checks[#checks + 1] = cb
      y = y - (step or 38)
    end
    return y
  end

  -- Left column: quest tags, then preview -----------------------------------
  CreateSectionHeader(panel, "Quest tags", COLUMN_LEFT, -76)
  local leftY = AddCategoryRows({ "questActive", "questStart", "questLater", "questLaterHigh", "questItem", "repeatable" },
    COLUMN_LEFT, -98, 35)

  -- Right column: item tags, display, tooltip --------------------------------
  CreateSectionHeader(panel, "Item tags", COLUMN_RIGHT, -76)
  local rightY = AddCategoryRows({ "questSellable", "equipSet", "boe", "junk" }, COLUMN_RIGHT, -98, 35)

  CreateSectionHeader(panel, "Display", COLUMN_RIGHT, rightY - 10)
  local sizeSlider = CreateSlider(panel, "Icon size", 8, 24,
    function() return db.size end,
    function(v) db.size = v; panel.RefreshPreview(); RequestRefresh() end)
  sizeSlider:SetPoint("TOPLEFT", panel, "TOPLEFT", COLUMN_RIGHT + 4, rightY - 56)

  local maxSlider = CreateSlider(panel, "Max icons per slot", 1, NUM_ICON_CATEGORIES,
    function() return db.maxIcons end,
    function(v) db.maxIcons = v; panel.RefreshPreview(); RequestRefresh() end)
  maxSlider:SetPoint("TOPLEFT", sizeSlider, "BOTTOMLEFT", 0, -40)

  local tooltipCheck = CreateCheckRow(panel, COLUMN_RIGHT, rightY - 160, "Show tags in tooltips",
    "With the reason: quest names, set names", function(self)
      db.tooltip = self:GetChecked() and true or false
    end)
  tooltipCheck.icon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
  tooltipCheck.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

  local minimapCheck = CreateCheckRow(panel, COLUMN_RIGHT, rightY - 194, "Minimap button",
    "Left-click: options. Right-click: pause tags", function(self)
      BagTags.SetMinimapShown(self:GetChecked() and true or false)
    end)
  minimapCheck.icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_08")
  minimapCheck.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

  local pauseCheck = CreateCheckRow(panel, COLUMN_RIGHT, rightY - 228, "Pause all tags",
    "Hide every icon and tooltip line for now", function(self)
      db.paused = self:GetChecked() and true or nil
      RequestRefresh()
    end)
  pauseCheck.icon:SetTexture("Interface\\TimeManager\\PauseButton")

  local sellCheck = CreateCheckRow(panel, COLUMN_RIGHT, rightY - 262, "Sell junk at vendors",
    "Grey and \"Sell\"-pinned items, when you open a vendor", function(self)
      db.sellJunk = self:GetChecked() and true or false
    end)
  sellCheck.icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_02")
  sellCheck.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

  local reagentCheck = CreateCheckRow(panel, COLUMN_RIGHT, rightY - 296, "Open reagent bag with backpack",
    "Opening or closing your bags does the reagent bag too", function(self)
      db.openReagent = self:GetChecked() and true or false
    end)
  reagentCheck.icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_HerbPouch")
  reagentCheck.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

  -- Preview -------------------------------------------------------------------
  CreateSectionHeader(panel, "Preview", COLUMN_LEFT, leftY - 10)
  local samples = {
    { "Interface\\Icons\\INV_Misc_Pelt_Wolf_01",       "Quest in your log, also sellable on the AH",  { questActive = true, questSellable = true } },
    { "Interface\\Icons\\INV_Misc_Bomb_05",            "Needed later, you can do it now",             { questLater = true } },
    { "Interface\\Icons\\INV_Misc_Gem_Variety_01",     "Needed later, level too high for now",        { questLaterHigh = true } },
    { "Interface\\Icons\\INV_Fabric_Wool_01",          "Repeatable turn-in, also sellable on the AH", { questActive = true, repeatable = true, questSellable = true } },
    { "Interface\\Icons\\INV_Sword_04",                "Equipment set, Bind on Equip, pinned Keep",   { equipSet = true, boe = true, pin = { kind = "keep" } } },
  }
  local previews = {}
  for i, s in ipairs(samples) do
    local slot = CreatePreviewSlot(panel, s[1], s[2])
    slot:SetPoint("TOPLEFT", panel, "TOPLEFT", COLUMN_LEFT + 8, leftY - 34 - (i - 1) * 40)
    slot.sampleTags = s[3]
    previews[i] = slot
  end
  function panel.RefreshPreview()
    for _, slot in ipairs(previews) do
      local tags = {}
      for k, v in pairs(slot.sampleTags) do tags[k] = v end
      if tags.equipSet then
        for _, icon in pairs(setIconByName) do
          if icon ~= true then tags.equipSet = icon; break end
        end
      end
      Render(slot, tags, true)
    end
  end

  -- Footer --------------------------------------------------------------------
  local reset = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  reset:SetSize(140, 22)
  reset:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", COLUMN_LEFT, 16)
  reset:SetText("Reset to defaults")

  local hint = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  hint:SetPoint("LEFT", reset, "RIGHT", 12, 0)
  hint:SetText("|cffffffffAlt+right-click|r an item to pin it.  |cffffffff/bagtags why <item>|r explains its tags.")

  local function RefreshPanel()
    status:SetText(QDB() and "|cff40ff40QuestieDB connected|r"
      or "|cffff8040QuestieDB not loaded|r: basic quest tags only")
    for _, cb in ipairs(checks) do
      cb:SetChecked(not db.disabled[cb.cat.key])
      ApplyIconLook(cb.icon, cb.cat)
    end
    sizeSlider:Refresh()
    maxSlider:Refresh()
    tooltipCheck:SetChecked(db.tooltip and true or false)
    minimapCheck:SetChecked(not db.minimap.hide)
    pauseCheck:SetChecked(db.paused and true or false)
    sellCheck:SetChecked(db.sellJunk and true or false)
    reagentCheck:SetChecked(db.openReagent and true or false)
    panel.RefreshPreview()
  end

  reset:SetScript("OnClick", function()
    wipe(db.disabled)
    db.size, db.maxIcons, db.tooltip = DEFAULTS.size, DEFAULTS.maxIcons, DEFAULTS.tooltip
    db.sellJunk, db.openReagent = DEFAULTS.sellJunk, DEFAULTS.openReagent
    RefreshPanel()
    RequestRefresh()
  end)

  panel:SetScript("OnShow", RefreshPanel)
  panel.OnRefresh = RefreshPanel -- legacy Interface Options callback

  if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
    optionsCategory = Settings.RegisterCanvasLayoutCategory(panel, "BagTags")
    Settings.RegisterAddOnCategory(optionsCategory)
  elseif InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(panel)
  end
  optionsPanel = panel
end

function BagTags.OpenOptions()
  if optionsCategory and Settings and Settings.OpenToCategory then
    local id = (optionsCategory.GetID and optionsCategory:GetID()) or optionsCategory.ID
    Settings.OpenToCategory(id)
  elseif optionsPanel and InterfaceOptionsFrame_OpenToCategory then
    -- called twice: a known Blizzard quirk where the first call only opens the frame
    InterfaceOptionsFrame_OpenToCategory(optionsPanel)
    InterfaceOptionsFrame_OpenToCategory(optionsPanel)
  else
    PrintHelp()
  end
end

--------------------------------------------------------------------------------
-- Tooltips: list the item's tags and the reason for each
--------------------------------------------------------------------------------

local function QuestLabel(questID)
  local lib = QDB()
  local name = lib and lib.Quest.Get(questID, "name")
  if not name and C_QuestLog and C_QuestLog.GetTitleForQuestID then name = C_QuestLog.GetTitleForQuestID(questID) end
  name = name or ("Quest #" .. questID)
  local level = lib and lib.Quest.Get(questID, "questLevel")
  local color = "ffd100"
  if type(level) == "number" and level > 0 and GetQuestDifficultyColor then
    local c = GetQuestDifficultyColor(level)
    if c then color = ("%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255) end
  end
  local levelText = (type(level) == "number" and level > 0) and (" (%d)"):format(level) or ""
  return ("|cff%s%s%s|r"):format(color, name, levelText)
end

local function QuestList(ids, max)
  local parts = {}
  for i, id in ipairs(ids or {}) do
    if i > max then
      parts[#parts + 1] = ("|cffaaaaaaand %d more|r"):format(#ids - max)
      break
    end
    parts[#parts + 1] = QuestLabel(id)
  end
  return table.concat(parts, ", ")
end

local function TagIcon(cat, value, color)
  local texture = (type(value) == "number" or type(value) == "string") and value or cat.texture
  return IconMarkup(texture, cat, color) .. " "
end

local function TagLines(tags, why)
  local lines = {}
  local repeatTint = tags.repeatable and not db.disabled.repeatable
  local REPEAT_NOTE = " |cff59a6ff(repeatable)|r"
  for _, cat in ipairs(CATEGORIES) do
    local value = tags[cat.key]
    if value and not db.disabled[cat.key] then
      local text, color
      if cat.key == "questActive" then
        text = "Needed for: " .. (#(why.questActive or {}) > 0 and QuestList(why.questActive, 4) or "a quest in your log")
        if why.chain then text = text .. " |cffaaaaaa(step of its quest chain)|r" end
        if repeatTint then text = text .. REPEAT_NOTE; color = REPEATABLE_COLOR end
      elseif cat.key == "questStart" then
        text = "Starts: " .. (why.questStart and QuestLabel(why.questStart) or "a quest")
      elseif cat.key == "questLater" then
        text = "Needed later for: " .. QuestList(why.questLater, 3)
        if why.chain then text = text .. " |cffaaaaaa(later step of its quest chain)|r" end
        if repeatTint then text = text .. REPEAT_NOTE; color = REPEATABLE_COLOR end
      elseif cat.key == "questLaterHigh" then
        text = "Needed later (level too high for now): " .. QuestList(why.questLaterHigh, 3)
        if why.chain then text = text .. " |cffaaaaaa(later step of its quest chain)|r" end
        if repeatTint then text = text .. REPEAT_NOTE; color = REPEATABLE_COLOR end
      elseif cat.key == "questItem" then
        text = "|cffaaaaaaQuest item: no open quest uses it|r"
      elseif cat.key == "questSellable" then
        -- Quests not already listed by another line, marked done / not for you
        local listed = {}
        for _, id in ipairs(why.questActive or {}) do listed[id] = true end
        for _, id in ipairs(why.questLater or {}) do listed[id] = true end
        if tags.questLaterHigh then
          for _, id in ipairs(why.questLaterHigh or {}) do listed[id] = true end
        end
        if why.questStart then listed[why.questStart] = true end
        local lib, extra = QDB(), {}
        for _, id in ipairs(why.questSellable or {}) do
          if not listed[id] then
            local note = ""
            if IsQuestCompleted(id) then
              note = " |cff888888[done]|r"
            elseif lib and not QuestAvailableToPlayer(lib, id) then
              note = " |cff888888[not for you]|r"
            end
            extra[#extra + 1] = QuestLabel(id) .. note
          end
        end
        text = "Can be sold on the Auction House"
        if #extra > 0 then
          local shown = {}
          for i = 1, math.min(3, #extra) do shown[i] = extra[i] end
          if #extra > 3 then shown[#shown + 1] = ("|cffaaaaaaand %d more|r"):format(#extra - 3) end
          text = text .. ", used by: " .. table.concat(shown, ", ")
        end
      elseif cat.key == "equipSet" then
        text = "Equipment set: |cffffffff" .. (why.equipSet or "yes") .. "|r"
      elseif cat.key == "boe" then
        text = "Bind on Equip, not bound yet: can be traded"
      elseif cat.key == "junk" then
        text = "|cff9d9d9dJunk: safe to sell|r"
      end
      if text then lines[#lines + 1] = TagIcon(cat, value, color) .. text end
    end
  end
  if tags.pin then
    local label, kind = PinLabel(tags.pin)
    local c = kind.color
    local icon = ("|T%s:14:14:0:0:64:64:0:64:0:64:%d:%d:%d|t "):format(PIN_TEXTURE,
      math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255))
    lines[#lines + 1] = icon .. "Pinned: |cffffffff" .. label .. "|r |cffaaaaaa(" .. kind.note .. ")|r"
  end
  return lines
end

local function AddTagLines(tooltip, bag, slot, skipShow)
  if not (db and db.tooltip) or db.paused or not (bag and slot) then return end
  local tags, why = Classify(bag, slot)
  if not tags or not next(tags) then return end
  local lines = TagLines(tags, why)
  if #lines == 0 then return end
  tooltip:AddLine(" ")
  tooltip:AddLine("|cff33ff99BagTags|r")
  for _, line in ipairs(lines) do tooltip:AddLine(line, 1, 0.82, 0, true) end
  if not skipShow then tooltip:Show() end
end

local function InstallTooltipHooks()
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    -- Modern tooltip system: works out the slot from the hovered bag/bank button
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip)
      if tooltip ~= GameTooltip then return end
      local owner = tooltip:GetOwner()
      local pos = owner and buttonSlots[owner]
      if pos then AddTagLines(tooltip, pos[1], pos[2], true) end
    end)
  else
    hooksecurefunc(GameTooltip, "SetBagItem", function(tooltip, bag, slot)
      AddTagLines(tooltip, bag, slot)
    end)
    -- Classic bank main slots use SetInventoryItem with a bank inventory slot
    hooksecurefunc(GameTooltip, "SetInventoryItem", function(tooltip, unit, invSlot)
      if unit ~= "player" or not BankButtonIDToInvSlotID or not (BankFrame and BankFrame:IsShown()) then return end
      local slot = invSlot - BankButtonIDToInvSlotID(1) + 1
      if slot >= 1 and slot <= (NUM_BANKGENERIC_SLOTS or 28) then AddTagLines(tooltip, BANK_BAG, slot) end
    end)
  end
end

--------------------------------------------------------------------------------
-- /bagtags why <item link | name | id>: explain how an item was classified
--------------------------------------------------------------------------------

local function FindInBags(itemID)
  local bags = {}
  for b = 0, (NUM_BAG_SLOTS or 4) do bags[#bags + 1] = b end
  if (BankFrame and BankFrame:IsShown()) or (BankPanel and BankPanel:IsShown()) then
    bags[#bags + 1] = BANK_BAG
    for b = (NUM_BAG_SLOTS or 4) + 1, (NUM_BAG_SLOTS or 4) + (NUM_BANKBAGSLOTS or 6) do bags[#bags + 1] = b end
  end
  local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  for _, bag in ipairs(bags) do
    for slot = 1, (numSlots(bag) or 0) do
      local info = GetSlotInfo(bag, slot)
      if info and info.itemID == itemID then return bag, slot end
    end
  end
end

local function ResolveItemID(query)
  local id = tonumber(query:match("item:(%d+)")) or tonumber(query)
  if id then return id end
  query = query:lower()
  local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    for slot = 1, (numSlots(bag) or 0) do
      local info = GetSlotInfo(bag, slot)
      local name = info and GetItemInfo(info.itemID)
      if name and name:lower() == query then return info.itemID end
    end
  end
end

local function Explain(query)
  local itemID = query and query ~= "" and ResolveItemID(query)
  if not itemID then
    Print("usage: /bagtags why <shift-click an item, or type its name or ID> (item must be in your bags)")
    return
  end
  local name, _, quality, _, _, _, _, _, _, _, sellPrice, classID, _, bindType = GetItemInfo(itemID)
  Print(("%s (id %d) quality=%s class=%s bindType=%s sellPrice=%s"):format(
    name or "?", itemID, tostring(quality), tostring(classID), tostring(bindType), tostring(sellPrice)))
  local bag, slot = FindInBags(itemID)
  if bag then
    local info = GetSlotInfo(bag, slot)
    Print(("  slot bag %d / slot %d: isBound=%s hasNoValue=%s"):format(bag, slot, tostring(info.isBound), tostring(info.hasNoValue)))
  else
    Print("  not found in your bags")
  end
  local lib = QDB()
  if not lib then
    Print("  QuestieDB not loaded")
  else
    local q = QuestInfoForItem(itemID)
    local function qname(id)
      local req, qlevel = lib.Quest.Get(id, "requiredLevel"), lib.Quest.Get(id, "questLevel")
      return ("%s (%d%s%s%s)"):format(tostring(lib.Quest.Get(id, "name") or "?"), id,
        qlevel and (", level " .. qlevel) or "", req and (", req. " .. req) or "",
        IsRepeatableQuest(id) and ", repeatable" or "")
    end
    Print("  quest index: " .. (itemToQuests and "ready" or (indexBuilding and "still building" or "not built")))
    local active = {}
    for _, id in ipairs(q.activeQuests) do active[#active + 1] = qname(id) end
    Print("  in quest log: " .. (q.active and "yes" or "no") .. (#active > 0 and (" via " .. table.concat(active, ", ")) or ""))
    local later = {}
    for _, id in ipairs(q.later) do later[#later + 1] = qname(id) end
    Print("  needed later by: " .. (#later > 0 and table.concat(later, ", ") or "none"))
    local all = {}
    for _, id in ipairs((itemToQuests and itemToQuests[itemID]) or {}) do
      all[#all + 1] = qname(id) .. (IsQuestCompleted(id) and " [done]" or "")
    end
    Print("  all quests using it (your race/class): " .. (#all > 0 and table.concat(all, ", ") or "none"))
    if q.starts then Print("  starts: " .. qname(q.starts)) end
    if q.chain then Print("  found by following its quest chain (QuestieDB doesn't list it on that step)") end
    local rewards = {}
    for _, id in ipairs(lib.Item.Get(itemID, "questRewards") or {}) do rewards[#rewards + 1] = qname(id) end
    if #rewards > 0 then Print("  rewarded by: " .. table.concat(rewards, ", ")) end
  end
  if bag then
    local tags, list = Classify(bag, slot), {}
    for key in pairs(tags or {}) do list[#list + 1] = key end
    table.sort(list)
    Print("  tags: " .. (#list > 0 and table.concat(list, ", ") or "none"))
  end
end

--------------------------------------------------------------------------------
-- Minimap button (LibDBIcon, bundled in Libs\)
--------------------------------------------------------------------------------

local minimapIcon

local function SetPaused(paused)
  db.paused = paused or nil
  Print(paused and "tags paused (right-click the minimap button or /bagtags pause to resume)" or "tags resumed")
  RequestRefresh()
end

--------------------------------------------------------------------------------
-- Junk selling (at an open vendor)
--------------------------------------------------------------------------------

local SELL_PER_TICK = 8 -- the server drops sales sent too fast; sell in small batches
local sellToken = 0     -- bumped to cancel a run (vendor closed, new run started)

local function SellJunk(manual)
  if not (MerchantFrame and MerchantFrame:IsShown()) then
    if manual then Print("open a vendor first.") end
    return
  end
  local useItem = (C_Container and C_Container.UseContainerItem) or UseContainerItem
  local getInfo = (C_Container and C_Container.GetContainerItemInfo) or GetContainerItemInfo
  local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  local lastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4

  -- Grey items and items pinned "Sell", with a vendor price. Never anything a quest needs,
  -- an equipment-set item, or a grey item you pinned with another pin (Keep, For alt...).
  local queue, total = {}, 0
  for bag = 0, lastBag do
    for slot = 1, numSlots(bag) or 0 do
      local tags = Classify(bag, slot)
      local pin = tags and tags.pin
      local wanted = tags and ((tags.junk and not pin) or (pin and pin.kind == "sell"))
      if wanted and not (tags.questActive or tags.questStart or tags.questLater
          or tags.questLaterHigh or tags.questItem or tags.equipSet) then
        local info = getInfo(bag, slot)
        local count, locked
        if type(info) == "table" then
          count, locked = info.stackCount, info.isLocked
        else
          count, locked = select(2, getInfo(bag, slot)), select(3, getInfo(bag, slot))
        end
        local price = select(11, GetItemInfo(GetSlotInfo(bag, slot).itemID)) or 0
        if not locked and price > 0 then
          queue[#queue + 1] = { bag, slot }
          total = total + price * (count or 1)
        end
      end
    end
  end
  if #queue == 0 then
    if manual then Print("no junk to sell.") end
    return
  end

  sellToken = sellToken + 1
  local token, i, startMoney = sellToken, 1, GetMoney()
  local function tick()
    if token ~= sellToken or not (MerchantFrame and MerchantFrame:IsShown()) then return end
    for _ = 1, SELL_PER_TICK do
      local item = queue[i]
      if not item then break end
      useItem(item[1], item[2])
      i = i + 1
    end
    if i <= #queue then
      C_Timer.After(0.2, tick)
    else
      -- Report what actually came in (a vendor can refuse an item), once the last sale lands
      C_Timer.After(0.6, function()
        local gained = GetMoney() - startMoney
        if gained <= 0 then gained = total end
        local money = (GetCoinTextureString and GetCoinTextureString(gained)) or (gained .. "c")
        Print(("sold %d item%s for %s."):format(#queue, #queue == 1 and "" or "s", money))
      end)
    end
  end
  tick()
end
BagTags.SellJunk = SellJunk

--------------------------------------------------------------------------------
-- Pins (Alt+right-click menu)
--------------------------------------------------------------------------------

local function ItemNameOf(itemID)
  return GetItemInfo(itemID) or ("item " .. itemID)
end

local function SetPin(itemID, kind, label)
  if not itemID then return end
  if kind then
    db.pins[itemID] = { kind = kind, label = (kind == "custom") and label or nil }
    Print(("pinned %s: %s"):format(ItemNameOf(itemID), (PinLabel(db.pins[itemID]))))
  else
    db.pins[itemID] = nil
    Print("unpinned " .. ItemNameOf(itemID))
  end
  RequestRefresh()
end
BagTags.SetPin = SetPin

StaticPopupDialogs.BAGTAGS_PIN_LABEL = {
  text = "Pin label for %s:",
  button1 = ACCEPT or "Accept",
  button2 = CANCEL or "Cancel",
  hasEditBox = true,
  maxLetters = 24,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
  OnShow = function(self, itemID)
    local eb = self.editBox or self.EditBox
    local pin = db.pins[itemID or self.data or 0]
    eb:SetText(pin and pin.kind == "custom" and pin.label or "")
    eb:SetFocus()
  end,
  OnAccept = function(self, itemID)
    local text = strtrim((self.editBox or self.EditBox):GetText() or "")
    if text ~= "" then SetPin(itemID, "custom", text) end
  end,
  EditBoxOnEnterPressed = function(self)
    local popup = self:GetParent()
    StaticPopupDialogs.BAGTAGS_PIN_LABEL.OnAccept(popup, popup.data)
    popup:Hide()
  end,
  EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
}

local function AskCustomLabel(itemID)
  local popup = StaticPopup_Show("BAGTAGS_PIN_LABEL", ItemNameOf(itemID), nil, itemID)
  if popup then popup.data = itemID end
end

local dropdown -- fallback menu for clients without MenuUtil

function BagTags.OpenPinMenu(owner, bag, slot)
  local info = GetSlotInfo(bag, slot)
  if not info then return end
  local itemID = info.itemID
  local current = db.pins[itemID]

  if MenuUtil and MenuUtil.CreateContextMenu then
    MenuUtil.CreateContextMenu(owner, function(_, root)
      root:CreateTitle("Pin " .. ItemNameOf(itemID))
      for _, kind in ipairs(PIN_KINDS) do
        if kind.key ~= "custom" then
          root:CreateRadio(kind.label,
            function() return current and current.kind == kind.key end,
            function() SetPin(itemID, kind.key) end)
        end
      end
      root:CreateButton("Custom label...", function() AskCustomLabel(itemID) end)
      if current then root:CreateButton("|cffff6060Remove pin|r", function() SetPin(itemID, nil) end) end
    end)
    return
  end

  -- Older menu API
  if not dropdown then
    dropdown = CreateFrame("Frame", "BagTagsPinMenu", UIParent, "UIDropDownMenuTemplate")
  end
  UIDropDownMenu_Initialize(dropdown, function()
    local i = UIDropDownMenu_CreateInfo()
    i.text, i.isTitle, i.notCheckable = "Pin " .. ItemNameOf(itemID), true, true
    UIDropDownMenu_AddButton(i)
    for _, kind in ipairs(PIN_KINDS) do
      if kind.key ~= "custom" then
        i = UIDropDownMenu_CreateInfo()
        i.text = kind.label
        i.checked = current and current.kind == kind.key
        i.func = function() SetPin(itemID, kind.key) end
        UIDropDownMenu_AddButton(i)
      end
    end
    i = UIDropDownMenu_CreateInfo()
    i.text, i.notCheckable = "Custom label...", true
    i.func = function() AskCustomLabel(itemID) end
    UIDropDownMenu_AddButton(i)
    if current then
      i = UIDropDownMenu_CreateInfo()
      i.text, i.notCheckable = "|cffff6060Remove pin|r", true
      i.func = function() SetPin(itemID, nil) end
      UIDropDownMenu_AddButton(i)
    end
  end, "MENU")
  ToggleDropDownMenu(1, nil, dropdown, "cursor", 0, 0)
end

local function ListPins()
  local n = 0
  for itemID, pin in pairs(db.pins) do
    n = n + 1
    local label, kind = PinLabel(pin)
    local c = kind.color
    Print(("  |cff%02x%02x%02x%s|r: %s"):format(math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255), label,
      select(2, GetItemInfo(itemID)) or ItemNameOf(itemID)))
  end
  if n == 0 then Print("no pins yet: Alt+right-click an item in your bags to pin it.") end
end

local function CreateMinimapButton()
  local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
  local DBIcon = LibStub and LibStub("LibDBIcon-1.0", true)
  if not (LDB and DBIcon) then return end
  local launcher = LDB:NewDataObject("BagTags", {
    type = "launcher",
    text = "BagTags",
    icon = "Interface\\Icons\\INV_Misc_Bag_08",
    OnClick = function(_, mouseButton)
      if mouseButton == "RightButton" then
        SetPaused(not db.paused)
      else
        BagTags.OpenOptions()
      end
    end,
    OnTooltipShow = function(tooltip)
      tooltip:AddLine("BagTags")
      tooltip:AddLine(db.paused and "|cffff8040Tags paused|r" or "|cff40ff40Tags shown|r")
      tooltip:AddLine(" ")
      tooltip:AddLine("|cffffffffLeft-click|r: options", 0.8, 0.8, 0.8)
      tooltip:AddLine("|cffffffffRight-click|r: pause / resume tags", 0.8, 0.8, 0.8)
      tooltip:AddLine("|cffffffffDrag|r: move around the minimap", 0.8, 0.8, 0.8)
    end,
  })
  if launcher then
    DBIcon:Register("BagTags", launcher, db.minimap)
    minimapIcon = DBIcon
  end
end

function BagTags.SetMinimapShown(show)
  db.minimap.hide = not show
  if minimapIcon then
    if show then minimapIcon:Show("BagTags") else minimapIcon:Hide("BagTags") end
  end
end

SLASH_BAGTAGS1 = "/bagtags"
SlashCmdList.BAGTAGS = function(msg)
  local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  if cmd == "why" then
    -- keep original case/links for the item argument
    return Explain((msg or ""):match("^%s*%S+%s*(.-)%s*$"))
  elseif cmd == "toggle" then
    local key
    for _, cat in ipairs(CATEGORIES) do if cat.key:lower() == arg then key = cat.key end end
    if not key then Print("unknown category '" .. arg .. "'"); return PrintHelp() end
    db.disabled[key] = not db.disabled[key] or nil
    Print(key .. (db.disabled[key] and " disabled" or " enabled"))
  elseif cmd == "size" and tonumber(arg) then
    db.size = math.max(8, math.min(24, tonumber(arg)))
  elseif cmd == "max" and tonumber(arg) then
    db.maxIcons = math.max(1, math.min(NUM_ICON_CATEGORIES, tonumber(arg)))
  elseif cmd == "minimap" then
    BagTags.SetMinimapShown(db.minimap.hide and true or false)
    Print(db.minimap.hide and "minimap button hidden" or "minimap button shown")
    return
  elseif cmd == "pause" then
    return SetPaused(not db.paused)
  elseif cmd == "pins" then
    return ListPins()
  elseif cmd == "unpin" and arg == "all" then
    local n = 0
    for _ in pairs(db.pins) do n = n + 1 end
    wipe(db.pins)
    Print(("removed %d pin%s."):format(n, n == 1 and "" or "s"))
  elseif cmd == "sell" then
    return SellJunk(true)
  elseif cmd == "autosell" then
    db.sellJunk = not db.sellJunk
    Print(db.sellJunk and "junk is sold automatically at vendors" or "automatic junk selling off")
    return
  elseif cmd == "reagent" then
    db.openReagent = not db.openReagent
    Print(db.openReagent and "the reagent bag opens with your backpack" or "the reagent bag opens on its own")
    return
  elseif cmd == "" or cmd == "options" or cmd == "config" then
    return BagTags.OpenOptions()
  else
    return PrintHelp()
  end
  RequestRefresh()
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 == ADDON then
      BagTagsDB = BagTagsDB or {}
      db = BagTagsDB
      for k, v in pairs(DEFAULTS) do
        if db[k] == nil then db[k] = type(v) == "table" and {} or v end
      end
    end
  elseif event == "PLAYER_LOGIN" then
    ResolveTextures()
    ScanQuestLog()
    ScanActiveQuestItems()
    ScanEquipmentSets()
    BuildQuestIndex(function()
      wipe(questCache)
      RequestRefresh()
    end)
    CreateOptionsPanel()
    InstallTooltipHooks()
    CreateMinimapButton()
    InstallHooks()
    for _, e in ipairs({
      "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "PLAYERBANKSLOTS_CHANGED", "ITEM_LOCK_CHANGED",
      "GET_ITEM_INFO_RECEIVED", "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "QUEST_ACCEPTED",
      "EQUIPMENT_SETS_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "BAG_OPEN", "PLAYER_LEVEL_UP",
      "MERCHANT_SHOW", "MERCHANT_CLOSED",
    }) do
      pcall(self.RegisterEvent, self, e) -- some events don't exist on every client
    end
  elseif event == "QUEST_LOG_UPDATE" or event == "QUEST_TURNED_IN" or event == "QUEST_ACCEPTED" then
    InvalidateQuests()
  elseif event == "EQUIPMENT_SETS_CHANGED" or event == "PLAYER_EQUIPMENT_CHANGED" then
    ScanEquipmentSets()
    RequestRefresh()
  elseif event == "MERCHANT_SHOW" then
    -- next frame: MerchantFrame:IsShown() is not true yet while the event fires
    if db.sellJunk then C_Timer.After(0.1, function() SellJunk(false) end) end
  elseif event == "MERCHANT_CLOSED" then
    sellToken = sellToken + 1 -- stop a run in progress
  elseif event == "PLAYER_LEVEL_UP" then
    -- UnitLevel can lag behind the event: re-check "level too high" quests a moment later
    C_Timer.After(1, RequestRefresh)
  else
    RequestRefresh()
  end
end)
