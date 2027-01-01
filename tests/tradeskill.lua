dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end

local RING, STATUE = 25287, 32807
MOCK.skills = { { name = "Ювелирное дело", rank = 82, max = 150 } }
MOCK.bags = { [0] = { { id = 20817, count = 50 }, { id = 20816, count = 40 }, { id = 1210, count = 36 } } }

local changes = {}
local entries = {}
local subAll, invAll = false, false -- invalid state left by 0.2.4
local nameFilter = "скрытый поиск"
local minLevel, maxLevel = 10, 14
local makeable = true
local ringsExpanded, otherExpanded = true, false
local selected, selections = 0, 0
SEARCH = "Поиск"
ALL_SUBCLASSES = "Все подклассы"
ALL_INVENTORY_SLOTS = "Все ячейки"

local function rebuild()
  entries = {}
  if not subAll or not invAll or nameFilter ~= "" or minLevel > 0 or makeable then
    entries[1] = { name = "Все", kind = "header", expanded = false }
    return
  end
  entries[#entries + 1] = { name = "Кольца", kind = "header", expanded = ringsExpanded }
  if ringsExpanded then
    entries[#entries + 1] = { name = "Мрачное кольцо", kind = "optimal", spell = RING, avail = 10 }
  end
  entries[#entries + 1] = { name = "Разное", kind = "header", expanded = otherExpanded }
  if otherExpanded then
    entries[#entries + 1] = { name = "Массивная каменная статуя", kind = "optimal", spell = STATUE, avail = 1 }
  end
end
local function changed(what, ...)
  local args = { ... }
  local parts = {}
  for i = 1, select("#", ...) do parts[#parts + 1] = tostring(args[i]) end
  changes[#changes + 1] = what .. "(" .. table.concat(parts, ",") .. ")"
  rebuild()
  assert(#changes < 100, "trade skill event loop")
  if VibeAIToolsEventFrame then MOCK.fire("TRADE_SKILL_UPDATE") end
end

function GetNumTradeSkills() return #entries end
function GetTradeSkillInfo(i)
  local e = entries[i]
  if e then return e.name, e.kind, e.avail or 0, e.expanded end
end
function GetTradeSkillRecipeLink(i)
  local e = entries[i]
  return e and e.spell and ("|Henchant:" .. e.spell .. "|h[x]|h") or nil
end
function GetTradeSkillSubClasses() return "Кольца", "Разное" end
function GetTradeSkillInvSlots() return "Шея", "Палец" end
function GetTradeSkillSubClassFilter(i) return subAll and 1 or nil end
function GetTradeSkillInvSlotFilter(i) return invAll and 1 or nil end
function SetTradeSkillSubClassFilter(i, on, exclusive)
  subAll = (i == 0 and on == 1 and exclusive == 1)
  changed("subclass", i, on, exclusive)
end
function SetTradeSkillInvSlotFilter(i, on, exclusive)
  invAll = (i == 0 and on == 1 and exclusive == 1)
  changed("invslot", i, on, exclusive)
end
function GetTradeSkillItemLevelFilter() return minLevel, maxLevel end
function SetTradeSkillItemLevelFilter(a, b) minLevel, maxLevel = a, b; changed("level", a, b) end
function SetTradeSkillItemNameFilter(v) nameFilter = v or ""; changed("name", v) end
function TradeSkillOnlyShowMakeable(v) makeable = v and true or false; changed("makeable", v) end
function ExpandTradeSkillSubClass(i)
  if i == 0 then ringsExpanded, otherExpanded = true, true end
  changed("expand", i)
end
function CollapseTradeSkillSubClass(i) ringsExpanded, otherExpanded = false, false; changed("collapse", i) end
function GetTradeSkillSelectionIndex() return selected end
function SelectTradeSkill(i) selected = i; selections = selections + 1 end

TradeSkillSubClassDropDown = { label = "subclass" }
TradeSkillInvSlotDropDown = { label = "invslot" }
function UIDropDownMenu_SetSelectedID(dd, id) dd.id = id end
function UIDropDownMenu_SetText(dd, text) dd.text = text end
local checkButton = { checked = true }
function checkButton:GetChecked() return self.checked end
function checkButton:SetChecked(v) self.checked = v end
TradeSkillFrameAvailableFilterCheckButton = checkButton
TradeSkillFrameEditBox = MOCK.newRegion("edit", "TradeSkillFrameEditBox")
TradeSkillFrameEditBox:SetText(SEARCH)

rebuild()
VibeAIToolsDB = { schema = 2 }
MOCK.load()
local VP = VibeProf
local prof = VP.professions.jc
TradeSkillFrame = MOCK.newRegion("frame", "TradeSkillFrame")

local linked = false
function IsTradeSkillLinked() return linked end

-- Cooking and linked windows are never repaired or changed.
MOCK.tradeLine = "Кулинария"
MOCK.fire("TRADE_SKILL_SHOW")
check(#changes == 0, "cooking does not trigger repair")
MOCK.tradeLine = "Ювелирное дело"
linked = true
MOCK.fire("TRADE_SKILL_SHOW")
check(#changes == 0, "linked profession does not trigger repair")
linked = false

-- One-time repair
MOCK.fire("TRADE_SKILL_SHOW")
check(changes[1] == "subclass(0,1,1)", "subclass repair signature: " .. tostring(changes[1]))
check(changes[2] == "invslot(0,1,1)", "inventory slot repair signature: " .. tostring(changes[2]))
check(subAll and invAll, "both filters show all")
check(nameFilter == "" and minLevel == 0 and maxLevel == 0, "search and level filters cleared")
check(not makeable and not checkButton.checked, "makeable filter cleared")
check(TradeSkillSubClassDropDown.id == 1 and TradeSkillInvSlotDropDown.id == 1, "dropdown selections reset")
check(TradeSkillSubClassDropDown.text == ALL_SUBCLASSES and TradeSkillInvSlotDropDown.text == ALL_INVENTORY_SLOTS, "dropdown text reset")
check(VP.db.recipes.jc[RING] == true, "visible recipe recorded after repair")
check(VP.db.recipes.jc[STATUE] == nil, "collapsed recipe not scanned")
check(not otherExpanded and #changes == 5, "single repair without changing mixed headers: " .. table.concat(changes, " "))
check(VP.lastError == nil, "repair without errors: " .. tostring(VP.lastError))

-- Every later opening, update, refresh and craft preserves user state.
changes = {}
VP.db.recipes.jc[STATUE] = true
for _ = 1, 3 do
  TradeSkillFrame:Hide()
  MOCK.fire("TRADE_SKILL_CLOSE")
  TradeSkillFrame:Show()
  MOCK.fire("TRADE_SKILL_SHOW")
  MOCK.fire("TRADE_SKILL_UPDATE")
  VP.Refresh()
  MOCK.tick(1)
end
check(#changes == 0, "no UI changes after repair: " .. table.concat(changes, " "))
check(ringsExpanded and not otherExpanded, "header state unchanged after opening and scanning")
check(VP.db.recipes.jc[STATUE] == true, "recipe hidden in collapsed header remains known")

VP.Refresh()
check(VP.decision.click == "craft", "visible recipe can be crafted: " .. tostring(VP.decision.label))
local btn = VP.UI.button
selected = 0
btn._scripts.PostClick(btn, "LeftButton")
check(#MOCK.crafts == 1 and MOCK.crafts[1].i == 2, "crafting uses visible recipe")
check(selections == 1 and selected == 2, "recipe selected for crafting")
btn._scripts.PostClick(btn, "LeftButton")
check(#MOCK.crafts == 2 and selections == 1, "already selected recipe is not selected again")

-- Hidden recipe: do not change filters or headers.
ringsExpanded = false
rebuild()
VP.Refresh()
local msg = VP.Craft.DoCraft(VP.plan)
check(#MOCK.crafts == 2 and has(msg, "скрыт"), "hidden known recipe gives a message: " .. tostring(msg))
check(#changes == 0 and not ringsExpanded and not otherExpanded, "hidden recipe leaves headers unchanged")

-- User filters and search remain as chosen.
subAll, invAll = true, false
nameFilter = "Шея"
TradeSkillFrameEditBox:SetText("Шея")
rebuild()
MOCK.fire("TRADE_SKILL_SHOW")
MOCK.fire("TRADE_SKILL_UPDATE")
VP.Refresh()
check(#changes == 0 and subAll and not invAll and nameFilter == "Шея", "user filters and search preserved")
check(VP.db.recipes.jc[RING] == true, "filtered list does not remove known recipes")

-- Incremental learning
MOCK.fire("CHAT_MSG_SYSTEM", "Вы получили новый рецепт: Тяжелое нефритовое кольцо.")
check(VP.db.recipes.jc[36524] == true or prof.recipes[36524] == nil, "incremental learning still works")

-- Reloading does not repeat the persisted repair.
MOCK.load()
VP = VibeProf
VP.Refresh()
MOCK.fire("PLAYER_ENTERING_WORLD")
MOCK.fire("TRADE_SKILL_SHOW")
check(#changes == 0, "repair remains one-time after reload")

-- Complete unfiltered list is authoritative without changing anything.
subAll, invAll, nameFilter = true, true, ""
TradeSkillFrameEditBox:SetText(SEARCH)
ringsExpanded, otherExpanded = true, true
rebuild()
MOCK.fire("TRADE_SKILL_UPDATE")
check(VP.db.recipesScanned and VP.db.recipesScanned.jc == true, "already complete list is a full scan")
check(VP.db.recipes.jc[36524] == nil, "complete list corrects a recipe that is absent")
check(#changes == 0, "complete scan does not change UI")
check(VP.lastError == nil, "no errors: " .. tostring(VP.lastError))

-- A second fresh repair expands a single collapsed header once.
VibeAIToolsDB.tradeFilterRepair025 = nil
local oldInfo, oldNum = GetTradeSkillInfo, GetNumTradeSkills
local onlyCollapsed = true
function GetNumTradeSkills() if onlyCollapsed then return 1 end return oldNum() end
function GetTradeSkillInfo(i)
  if onlyCollapsed then return "Все", "header", 0, false end
  return oldInfo(i)
end
local oldExpand = ExpandTradeSkillSubClass
function ExpandTradeSkillSubClass(i)
  onlyCollapsed = false
  oldExpand(i)
end
MOCK.load()
VP = VibeProf
local expands = 0
for _, c in ipairs(changes) do if c == "expand(0)" then expands = expands + 1 end end
check(expands == 1 and not onlyCollapsed, "single collapsed header expanded once during repair")
MOCK.fire("TRADE_SKILL_SHOW")
expands = 0
for _, c in ipairs(changes) do if c == "expand(0)" then expands = expands + 1 end end
check(expands == 1, "expansion is not repeated")

print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then os.exit(1) end
