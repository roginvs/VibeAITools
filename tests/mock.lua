-- Mock WoW 3.3.5a client for VibeProf tests (ruRU)
local frames = {}
MOCK = { events = {}, created = 0, combat = false, instance = nil, queries = {}, bids = {}, crafts = {}, learns = {}, chat = {} }

local function newRegion(kind, name)
  local r = { _kind = kind, _name = name, _scripts = {}, _shown = true, _text = nil, _points = {}, _events = {} }
  local methods = {}
  methods.SetWidth = function(self, w) self._width = w end
  methods.SetHeight = function(self, h) self._height = h end
  methods.SetSize = function(self, w, h) self._width = w; self._height = h end
  methods.GetWidth = function(self) return self._width end
  methods.GetHeight = function(self) return self._height end
  methods.GetPoint = function(self) local p = self._points[1]; if p then return unpack(p) end return "CENTER", nil, "CENTER", 0, 0 end
  methods.SetPoint = function(self, ...) self._points = { {...} } end
  methods.ClearAllPoints = function(self) self._points = {} end
  methods.GetText = function(self) return self._text end
  methods.SetText = function(self, v) self._text = v end
  methods.GetStringWidth = function(self) return string.len(self._text or "") * 3 end
  methods.IsShown = function(self) return self._shown end
  methods.IsVisible = methods.IsShown
  methods.Show = function(self) local was = self._shown; self._shown = true; if not was and self._scripts.OnShow then self._scripts.OnShow(self) end end
  methods.Hide = function(self) self._shown = false end
  methods.SetScript = function(self, n, f) self._scripts[n] = f end
  methods.GetScript = function(self, n) return self._scripts[n] end
  methods.RegisterEvent = function(self, e) self._events[e] = true end
  methods.UnregisterEvent = function(self, e) self._events[e] = nil end
  methods.IsEventRegistered = function(self, e) return self._events[e] or false end
  methods.CreateTexture = function() return newRegion("tex") end
  methods.CreateFontString = function() return newRegion("fs") end
  setmetatable(methods, { __index = function(_, k)
    -- Only WoW widget methods are stubbed; unknown data fields are nil as in game.
    if type(k) == "string" and k:match("^[A-Z]") then return function() end end
    return nil
  end })
  setmetatable(r, { __index = methods })
  if name then _G[name] = r end
  table.insert(frames, r)
  MOCK.created = MOCK.created + 1
  return r
end
MOCK.newRegion = newRegion

function CreateFrame(kind, name, parent, template) return newRegion(kind, name) end
UIParent = newRegion("frame", "UIParent")
GameTooltip = newRegion("tooltip", "GameTooltip")
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) table.insert(MOCK.chat, m) end }
UISpecialFrames = {}
SlashCmdList = {}

function GetAddOnMetadata() return "0.1.0" end
function GetRealmName() return "WoW Circle 3.3.5a x1" end
function UnitFactionGroup() return "Alliance" end
function GetMoney() return MOCK.money or 78000000 end
function time() return 1798600000 end
function InCombatLockdown() return MOCK.combat end
function UnitAffectingCombat() return MOCK.combat end
function IsInInstance()
  if MOCK.instance then return true, MOCK.instance end
  return false, "none"
end

-- Bags: MOCK.bags[bag] = { {id=, count=} , ... }; bag -1 main bank, 5.. bank bags
MOCK.bags = {}
function GetContainerNumSlots(bag) local b = MOCK.bags[bag]; return b and (b.slots or math.max(#b, 1)) or 0 end
function GetContainerItemLink(bag, slot) local b = MOCK.bags[bag]; local it = b and b[slot]; if it then return "|cffffffff|Hitem:" .. it.id .. ":0:0:0:0:0:0:0|h[x]|h|r" end end
function GetContainerItemInfo(bag, slot) local b = MOCK.bags[bag]; local it = b and b[slot]; if it then return "tex", it.count, it.locked end end

-- Skills
MOCK.skills = {}
function GetNumSkillLines() return #MOCK.skills end
function GetSkillLineInfo(i) local s = MOCK.skills[i]; return s.name, s.header, nil, s.rank, 0, 0, s.max end

function GetNumPartyMembers() return MOCK.party or 0 end
function GetNumRaidMembers() return MOCK.raid or 0 end

MOCK.itemNames = {}
function GetItemInfo(id) return MOCK.itemNames[id], nil, nil, nil, nil, nil, nil, nil, nil, nil, MOCK.prices and MOCK.prices[id] or 0 end
function IsSpellKnown(id) return MOCK.known and MOCK.known[id] or false end

-- Trade skill
MOCK.trade = nil -- list of {spell=, colour=, avail=}
function GetTradeSkillLine() return MOCK.tradeLine or "Ювелирное дело" end
function IsTradeSkillLinked() return false end
function GetNumTradeSkills() return MOCK.trade and #MOCK.trade or 0 end
function GetTradeSkillInfo(i) local t = MOCK.trade[i]; return t.name or "r", t.colour, t.avail or 0, true end
function GetTradeSkillRecipeLink(i) local t = MOCK.trade[i]; return t.spell and ("|Henchant:" .. t.spell .. "|h[x]|h") or nil end
function DoTradeSkill(i, n) table.insert(MOCK.crafts, { i = i, n = n }) end
function SelectTradeSkill() end

-- Auction
MOCK.auctions = {}
MOCK.canQuery = true
function CanSendAuctionQuery() return MOCK.canQuery, false end
function QueryAuctionItems(name, minLevel, maxLevel, invType, classIndex, subclassIndex, page, usable, quality, getAll)
  table.insert(MOCK.queries, { name = name, page = page, usable = usable, invType = invType })
  MOCK.queryPage = tonumber(page) or 0
  if MOCK.auctionPages then
    MOCK.auctions = MOCK.auctionPages[MOCK.queryPage + 1] or {}
    MOCK.auctionTotal = 0
    for _, pg in ipairs(MOCK.auctionPages) do MOCK.auctionTotal = MOCK.auctionTotal + #pg end
  end
end
function GetNumAuctionItems()
  local batch = MOCK.auctions and #MOCK.auctions or 0
  local total = MOCK.auctionTotal or batch
  return batch, total
end
function GetAuctionItemInfo(_, i) local a = MOCK.auctions[i]; if a then return a.name, "tex", a.count, 1, 1, 1, 1, 1, a.buyout end end
function GetAuctionItemLink(_, i) local a = MOCK.auctions[i]; if a and a.id then return "|Hitem:" .. a.id .. ":0|h[x]|h" end end
function PlaceAuctionBid(_, i, bid) table.insert(MOCK.bids, { i = i, bid = bid }) end

-- Trainer
MOCK.trainer = {}
MOCK.sold = {}
function UseContainerItem(bag, slot) local it = MOCK.bags[bag][slot]; table.insert(MOCK.sold, { bag = bag, slot = slot, id = it.id, count = it.count }); MOCK.bags[bag][slot] = false end
function GetNumTrainerServices() return #MOCK.trainer end
function GetTrainerServiceInfo(i) local t = MOCK.trainer[i]; return t.name, t.rank, t.category end
function BuyTrainerService(i) table.insert(MOCK.learns, i) end

function MOCK.fire(event, ...)
  local f = VibeAIToolsEventFrame
  if f._events[event] then f._scripts.OnEvent(f, event, ...) end
end
function MOCK.tick(dt)
  local f = VibeAIToolsUpdateFrame
  if f._shown and f._scripts.OnUpdate then f._scripts.OnUpdate(f, dt or 1) end
end
function MOCK.load()
  for _, file in ipairs({ "Core.lua", "Store.lua", "Prices.lua", "Inventory.lua", "Trade.lua", "Debug.lua", "Data_JC.lua", "Data_Earn.lua", "Data_Enchant.lua", "Data_Blacksmith.lua", "Data_Extra.lua", "Modes.lua", "Enchant.lua", "Blacksmith.lua", "Account.lua", "Mail.lua", "Planner.lua", "Auction.lua", "Craft.lua", "Earn.lua", "Recipes.lua", "Sell.lua", "SellRules.lua", "Spend.lua", "Space.lua", "Decision.lua", "Text.lua", "Actions.lua", "UI.lua", "Options.lua", "Tooltip.lua", "Prospect.lua", "Daily.lua", "Emblem.lua", "Repost.lua", "Summary.lua", "Export_Core.lua", "Export_BankCache.lua", "Export_RecipeCache.lua", "Export_Collectors.lua", "Export_Formatter.lua", "Export_FileExport.lua", "Export_UI.lua", "Talents.lua", "NPCMap.lua", "Start.lua" }) do
    assert(loadfile(file))()
  end
  MOCK.fire("ADDON_LOADED", "VibeAITools")
  MOCK.fire("PLAYER_LOGIN")
end

-- Mailbox mock
MOCK.mail = {} -- { { cod=, items={ {id=,count=}, ... } } }
MOCK.taken = {}
function GetInboxNumItems() return #MOCK.mail, #MOCK.mail end
function GetInboxHeaderInfo(i)
  local m = MOCK.mail[i]
  if not m then return end
  return nil, nil, m.sender or "Аукционный дом", m.subject or "Аукцион выигран: предмет", m.money or 0, m.cod or 0, 30, #m.items > 0, nil, nil, nil, nil, m.gm
end
function GetInboxItem(i, a)
  local m = MOCK.mail[i]
  local it = m and m.items[a]
  if not it then return end
  local prof = VibeProf and VibeProf.professions.jc
  local name = MOCK.itemNames[it.id] or (prof and prof.items[it.id]) or ("item:" .. it.id)
  return name, "tex", it.count, 1, true
end
function GetInboxItemLink(i, a)
  local m = MOCK.mail[i]
  local it = m and m.items[a]
  if it then return "|Hitem:" .. it.id .. ":0|h[x]|h" end
end
function TakeInboxItem(i, a)
  local it = MOCK.mail[i].items[a]
  table.insert(MOCK.taken, { id = it.id, count = it.count })
  if MOCK.deferMail then return end
  MOCK.mail[i].items[a] = false
  local b = MOCK.bags[0] or {}
  MOCK.bags[0] = b
  b[#b + 1] = { id = it.id, count = it.count }
  MOCK.fire("MAIL_INBOX_UPDATE")
  MOCK.fire("BAG_UPDATE", 0)
end
