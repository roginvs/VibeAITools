dofile("tests/mock.lua")
local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end

MOCK.skills = { { name = "Ювелирное дело", rank = 82, max = 150 } }
MOCK.bags = { [0] = { { id = 20817, count = 50 }, { id = 20816, count = 40 }, { id = 1210, count = 4 } } }
MOCK.load()
local VP = VibeProf
local UI, P, M = VP.UI, VP.Planner, VP.Mail
local prof = VP.professions.jc
local RING = 25287
local btn = UI.button

local tip = {}
GameTooltip.SetOwner = function(self, owner) self.owner = owner; tip = {} end
GameTooltip.AddLine = function(_, t) tip[#tip + 1] = t end
GameTooltip.IsOwned = function(self, owner) return self.owner == owner end
local function tipText()
  VP.Refresh()
  if not btn.hovered then btn._scripts.OnEnter(btn) end
  tip = UI.launcherTooltip and UI.launcherTooltip.lines or {}
  return table.concat(tip, "\n")
end
local function left() btn._scripts.PostClick(btn, "LeftButton") end
local function right() btn._scripts.PostClick(btn, "RightButton") end
local function row(id)
  for _, r in ipairs(VP.Tooltip.MaterialRows(VP.plan, false)) do
    if r.id == id then return r end
  end
end

-- General tooltip and left-click hint
VP.Refresh()
local t = tipText()
check(has(t, "Ювелирное дело: 82/150"), "general skill")
check(has(t, "Камень теней: нужно 36 | есть (сумки + банк) 4 | в пути 0 | купить 32"), "general material line: " .. t)
check(has(t, "Осталось сделать: ~18"), "general crafts left")
left()
check(not (UI.window and UI.window:IsShown()), "left click without action does not open window")
check(UI.hint and UI.hint:IsShown() and has(UI.hint.text:GetText(), "Главное (на выбор): Открой аукцион. Я куплю Камень теней x32 (аукцион) или проверь, изучен ли рецепт Мрачное кольцо (ювелирное дело)"), "left click shows hint")
UI.hint._scripts.OnUpdate(UI.hint, 16)
check(not UI.hint:IsShown(), "hint disappears")
right()
check(UI.window:IsShown(), "right click opens main window")
right()
check(not UI.window:IsShown(), "right click closes main window")

-- Auction
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Камень теней"] = 20000 } }
AuctionFrame = MOCK.newRegion("frame", "AuctionFrame")
MOCK.auctions = {
  { id = 1210, name = "Камень теней", count = 20, buyout = 400000 },
  { id = 1210, name = "Камень теней", count = 5, buyout = 1000000 },
  { id = 1210, name = "Камень теней", count = 1, buyout = 0 },
}
VP.Refresh()
left()
MOCK.fire("AUCTION_ITEM_LIST_UPDATE")
VP.Refresh()
t = tipText()
check(has(t, "Самый дешёвый лот: 20 шт."), "AH cheapest lot: " .. t)
check(has(t, "Потолок (200%)"), "AH cap")
check(has(t, "дороже потолка 1, без выкупа 1"), "AH skipped lots: " .. t)
check(#MOCK.bids == 0, "tooltip does not buy")

VP.db.mail[1210] = 0
left()
check(#MOCK.bids == 1, "launcher buys")
VP.Refresh()
check(VP.decision.click == "wait", "wait for purchase confirmation")
MOCK.money = 78000000 - 400000
MOCK.fire("PLAYER_MONEY")
MOCK.fire("CHAT_MSG_SYSTEM", "Вы выиграли торги по предмету Камень теней")
VP.Refresh()
check(VP.Mail.TransitPending()[1210] == 20, "purchase recorded in transit once")
check(has(tipText(), "Камень теней: нужно 36 | есть (сумки + банк) 4 | в пути 20"), "AH tooltip counts mail: " .. table.concat(tip, "\n"))
check(has(tipText(), "Потрачено на аукционе за сессию: 40з"), "AH spent")

-- Persistence across reload
local saved = VibeAIToolsDB
MOCK.load()
VP = VibeProf
UI, P, M = VP.UI, VP.Planner, VP.Mail
prof = VP.professions.jc
btn = UI.button
check(VibeAIToolsDB == saved and VP.Mail.TransitPending()[1210] == 20, "mail persists after reload")

AuctionFrame:Hide()
VP.Refresh()
check(VP.decision.click ~= "search" and VP.decision.click ~= "buy", "away from AH: in transit does not rebuy: " .. tostring(VP.decision.label))

-- Chat confirmation
M.BeginPurchase(1210, { name = "Камень теней", count = 12, buyout = 240000 })
MOCK.fire("CHAT_MSG_SYSTEM", "You won an auction for Камень теней")
VP.Refresh()
local r = row(1210)
check(r and r.need == 36 and r.have == 4 and (r.mail + (r.transit or 0)) == 32 and r.buy == 0, "enough with mail")
check(r and VP.Tooltip.RowColor(r) == "|cff40ff40", "complete row green")
check(VP.decision.click ~= "search" and VP.decision.click ~= "buy", "mail prevents rebuying")

-- Bank is included in "есть"
VP.db.bank = { updatedAt = 1, items = { [1210] = 2 } }
VP.Refresh()
check(row(1210).have == 6, "have includes bank")
VP.db.bank = nil

-- Main window table
UI.ShowWindow()
local cells = {}
for _, c in ipairs(UI.window.grid) do if c:IsShown() then cells[#cells + 1] = c:GetText() or "" end end
local grid = table.concat(cells, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
check(has(grid, "Материал\nнужно\nесть\nна почте\nкупить"), "main window table headers: " .. grid:sub(1, 200))
check(has(grid, "Камень теней\n36\n4\n0 + 32 в пути\n0"), "main window material values: " .. grid)
UI.window:Hide()

-- Open mailbox: actual inbox replaces stored estimate. Skip unrelated and COD.
MailFrame = MOCK.newRegion("frame", "MailFrame")
MOCK.mail = {
  { items = { { id = 1210, count = 20 } } },
  { items = { { id = 50070, count = 1 } } },
  { cod = 100, items = { { id = 1210, count = 3 } } },
  { items = { { id = 1210, count = 12 } } },
}
MOCK.fire("MAIL_SHOW")
VP.Refresh()
check(VP.db.mail[1210] == 32, "inbox scan records actual mail")
check(VP.db.mail[50070] == nil, "unrelated mail ignored")
check(VP.decision.click == "mail", "mailbox left click takes mail")
check(#MOCK.taken == 0, "no mail taken without click")

-- Inbox updates first, bags later
MOCK.deferMail = true
MOCK.mail[1].items[1] = false
MOCK.fire("MAIL_INBOX_UPDATE")
VP.Refresh()
check(VP.plan.owned[1210] >= 16, "owned after attachment leaves inbox: " .. tostring(VP.plan.owned[1210]))
MOCK.bags[0][#MOCK.bags[0] + 1] = { id = 1210, count = 20 }
MOCK.fire("BAG_UPDATE", 0)
VP.Refresh()
check(VP.plan.owned[1210] == 36 and VP.db.mail[1210] == 12, "first attachment moved to bags")
MOCK.deferMail = false

VP.Refresh()
left()
VP.Refresh()
check(#MOCK.taken == 1 and MOCK.taken[1].id == 1210, "launcher takes remaining plan mail")
check((VP.db.mail[1210] or 0) == 0, "mail empty after collection")
check(VP.plan.owned[1210] == 36, "no double count after collection")
check(MOCK.mail[2].items[1] ~= false and MOCK.mail[3].items[1] ~= false, "unrelated and COD attachments remain")
MailFrame:Hide()
MOCK.fire("MAIL_CLOSED")

-- Unknown recipe -> ask to open profession
VP.Refresh()
check(VP.decision.openJC and has(VP.decision.label, "проверить рецепты"), "unknown recipe asks to check: " .. tostring(VP.decision.label))
check(btn.secureOpen == true and btn.secureSpell ~= nil, "launcher armed to open Jewelcrafting")
left()
check(not UI.window:IsShown(), "unknown recipe left click does not open main window")

-- Trainer reports known recipe
ClassTrainerFrame = MOCK.newRegion("frame", "ClassTrainerFrame")
MOCK.trainer = {
  { name = "Мрачное кольцо", category = "available" },
  { name = "Кольцо сумеречных призраков", category = "unavailable" },
}
MOCK.fire("TRAINER_SHOW")
VP.Refresh()
t = tipText()
check(has(t, "Следующее: Мрачное кольцо"), "trainer tooltip: " .. t)
check(VP.decision.click == "learn", "launcher can learn")
left()
check(#MOCK.learns == 1 and MOCK.learns[1] == 1, "launcher left click learns")
MOCK.trainer[1].category = "used"
MOCK.fire("TRAINER_UPDATE")
VP.Refresh()
check(VP.db.recipes.jc[RING] == true, "trainer used marks recipe known")
ClassTrainerFrame:Hide()
MOCK.fire("TRAINER_CLOSED")
VP.Refresh()
check(has(VP.decision.label, "Сделать") or has(VP.decision.label, "сделать Мрачное кольцо"), "after learning: craft: " .. tostring(VP.decision.label))

-- System learning messages
ERR_LEARN_RECIPE_S = "Новый рецепт: [%s]."
MOCK.fire("CHAT_MSG_SYSTEM", "Новый рецепт: [Кольцо сумеречных призраков].")
check(VP.db.recipes.jc[25318] == true, "recipe chat message stored")
ERR_LEARN_SPELL_S = "Изучено: %s"
MOCK.fire("CHAT_MSG_SYSTEM", "Изучено: Бронзовая оправа")
check(VP.db.recipes.jc[25278] == true, "spell chat message stored")
MOCK.fire("CHAT_MSG_SYSTEM", "Изучено: Постороннее заклинание")
check(VP.db.recipes.jc[32807] == nil, "unrelated spell not stored")

-- Crafting from launcher
TradeSkillFrame = MOCK.newRegion("frame", "TradeSkillFrame")
MOCK.trade = { { spell = RING, name = "Мрачное кольцо", colour = "optimal", avail = 10 } }
MOCK.fire("TRADE_SKILL_SHOW")
VP.Refresh()
check(VP.decision.click == "craft", "launcher can craft")
t = tipText()
check(has(t, "нужно для шага: 18"), "craft tooltip: " .. t)
check(has(t, "Камень теней: нужно 36 | есть (сумки + банк) 36 | в пути 0 | купить 0"), "craft material line: " .. t)
check(has(t, "навык станет ~92"), "craft expected skill: " .. t)
left()
check(#MOCK.crafts == 1 and MOCK.crafts[1].i == 1 and MOCK.crafts[1].n == 10, "launcher left click crafts")

-- Read-only trade scan preserves filters
local expanded = false
local subclassOn, invOn, makeable = true, true, true
local nameFilter = "Мрачное"
local entries = {}
local scanEvents = 0
local function rebuild()
  entries = { { name = "Кольца", colour = "header", expanded = expanded } }
  if expanded then
    table.insert(entries, { spell = RING, name = "Мрачное кольцо", colour = "optimal", avail = 10 })
    if not subclassOn and nameFilter == "" and not makeable and invOn then
      table.insert(entries, { spell = 32807, name = "Массивная каменная статуя", colour = "optimal", avail = 1 })
    end
  end
end
function GetTradeSkillInfo(i)
  local e = entries[i]
  if e then return e.name, e.colour, e.avail or 0, e.expanded end
end
function GetNumTradeSkills() return #entries end
function GetTradeSkillRecipeLink(i)
  local e = entries[i]
  return e and e.spell and ("|Henchant:" .. e.spell .. "|h[x]|h") or nil
end
local selectedSubclass = "one"
function GetTradeSkillSubClasses() return "Кольца", "Разное" end
function GetTradeSkillInvSlots() return "Кольцо" end
function GetTradeSkillSubClassFilter(i)
  if selectedSubclass == "all" or i == 1 then return 1 end
  return nil
end
function SetTradeSkillSubClassFilter(i)
  if i == 0 then selectedSubclass = "all"; subclassOn = false
  else selectedSubclass = "one"; subclassOn = true end
  rebuild()
end
function GetTradeSkillInvSlotFilter() return invOn and 1 or nil end
function SetTradeSkillInvSlotFilter(i, on) invOn = (on == 1); rebuild() end
TradeSkillFrameAvailableFilterCheckButton = { GetChecked = function() return makeable end }
function TradeSkillOnlyShowMakeable(v) makeable = v and true or false; rebuild() end
TradeSkillFrameEditBox = { GetText = function() return "Мрачное" end }
function SetTradeSkillItemNameFilter(v)
  nameFilter = v or ""
  rebuild()
  scanEvents = scanEvents + 1
  assert(scanEvents < 100, "filter event loop")
  MOCK.fire("TRADE_SKILL_UPDATE")
end
function ExpandTradeSkillSubClass(i) expanded = true; rebuild() end
function CollapseTradeSkillSubClass(i) expanded = false; rebuild() end
rebuild()
MOCK.fire("TRADE_SKILL_UPDATE")
check(VP.db.recipes.jc[32807] == nil, "read-only scan skips recipe hidden by filters and collapsed header")
check(nameFilter == "Мрачное", "name filter restored")
check(not expanded, "collapsed header restored")
check(selectedSubclass == "one", "subclass filter restored")
check(makeable, "makeable filter restored")
check(not (VP.db.recipesScanned and VP.db.recipesScanned.jc), "partial scan is not stored as full")
-- The user opens the full list himself.
expanded = true
subclassOn, invOn, makeable = false, true, false
nameFilter = ""
selectedSubclass = "all"
TradeSkillFrameEditBox = { GetText = function() return "" end }
function GetTradeSkillSubClassFilter(i) return 1 end
function GetTradeSkillInvSlotFilter(i) return 1 end
rebuild()
MOCK.fire("TRADE_SKILL_UPDATE")
check(VP.db.recipes.jc[32807] == true, "recipe recorded when user makes it visible")
check(VP.db.recipesScanned.jc == true, "full scan persisted")

-- Linked profession must not add recipes
function IsTradeSkillLinked() return true end
entries = { { spell = 36524, name = "Тяжелое нефритовое кольцо", colour = "optimal", avail = 1 } }
MOCK.fire("TRADE_SKILL_UPDATE")
check(VP.db.recipes.jc[36524] == nil, "linked profession not recorded")
function IsTradeSkillLinked() return false end
TradeSkillFrame:Hide()

-- After full scan, absent recipe sends to trainer
VP.db.recipes.jc[RING] = nil
VP.Refresh()
check(has(VP.decision.label, "Иди к тренеру"), "verified missing recipe goes to trainer: " .. tostring(VP.decision.label))
VP.db.recipes.jc[RING] = true

-- No side panels in any context
ClassTrainerFrame:Show()
TradeSkillFrame:Show()
VP.Refresh()
check(UI.tsPanel == nil and UI.trPanel == nil and UI.ahPanel == nil and UI.mPanel == nil, "no side panels")
check(VibeAIToolsTSPanel == nil and VibeAIToolsTrainerPanel == nil, "side panel frames never created")
ClassTrainerFrame:Hide()
TradeSkillFrame:Hide()

-- Vendor tooltip
MOCK.prices = { [25439] = 50 }
MOCK.bags[0][#MOCK.bags[0] + 1] = { id = 25439, count = 4 }
VP.db.recipes.jc[32179] = true -- 0.11.2: leveling sells only products the character can craft
MerchantFrame = MOCK.newRegion("frame", "MerchantFrame")
VP.Refresh()
t = tipText()
check(has(t, "Кольцо с тигровым глазом x4"), "vendor tooltip: " .. t)
MerchantFrame:Hide()

-- Tooltip updater runs only during a wait countdown and stops in combat
VP.Refresh()
btn.hovered = false
local origWait = UI.WaitState
UI.WaitState = function() return { left = 3, why = "идёт поиск" } end
btn._scripts.OnEnter(btn)
check(VibeAIToolsTooltipUpdater and VibeAIToolsTooltipUpdater:IsShown(), "tooltip live updater runs while waiting and hovering")
MOCK.combat = true
MOCK.fire("PLAYER_REGEN_DISABLED")
check(not VibeAIToolsTooltipUpdater:IsShown(), "tooltip updater stops in combat")
if UI.hint then check(not UI.hint:IsShown(), "hint hidden in combat") end
UI.WaitState = origWait
MOCK.combat = false
MOCK.fire("PLAYER_REGEN_ENABLED")

-- Only Cyrillic and basic ASCII in addon source text
for _, file in ipairs({ "Core.lua", "Data_JC.lua", "Mail.lua", "Planner.lua", "Auction.lua", "Craft.lua", "Recipes.lua", "Sell.lua", "UI.lua", "Tooltip.lua" }) do
  local f = assert(io.open(file, "rb"))
  local data = f:read("*a")
  f:close()
  local bad
  for ch in data:gmatch("[\194-\244][\128-\191]*") do
    local b1 = ch:byte(1)
    if not (b1 == 208 or b1 == 209) then bad = ch; break end
  end
  check(not bad, file .. " has unsupported character " .. tostring(bad))
end
check(VP.Clean("Камень ×2 — «тест»") == 'Камень x2 - "тест"', "dynamic text cleaned")

check(#MOCK.chat == 0 or not table.concat(MOCK.chat, "\n"):find("Ошибка", 1, true), "no addon errors: " .. table.concat(MOCK.chat, "\n"))
print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then os.exit(1) end
