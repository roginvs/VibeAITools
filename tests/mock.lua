-- Mock WoW 3.3.5a environment for VibeExport smoke test (ruRU client)
local frames = {}
local function newRegion(kind, name)
  local r = { _kind = kind, _name = name, _scripts = {}, _shown = true, _text = nil, _points = {} }
  local mt = { __index = function(t, k)
    if k == "GetPoint" then return function(self) local p = self._points[1]; if p then return unpack(p) end return "CENTER", nil, "CENTER", 0, 0 end end
    if k == "SetPoint" then return function(self, ...) self._points = { {...} } end end
    if k == "ClearAllPoints" then return function(self) self._points = {} end end
    if k == "GetText" then return function(self) return self._text end end
    if k == "SetText" then return function(self, v) self._text = v end end
    if k == "GetTextColor" then return function(self) return self._r or 1, self._g or 1, self._b or 1 end end
    if k == "NumLines" then return function(self) return #(self._lines or {}) end end
    if k == "IsShown" then return function(self) return self._shown end end
    if k == "Show" then return function(self) self._shown = true; local s = self._scripts.OnShow; if s then s(self) end end end
    if k == "Hide" then return function(self) self._shown = false end end
    if k == "SetScript" then return function(self, n, f) self._scripts[n] = f end end
    if k == "RegisterEvent" then return function() end end
    if k == "CreateTexture" or k == "CreateFontString" then return function() return newRegion("tex") end end
    if k == "SetInventoryItem" then return function(self, unit, slot) self._lines = MOCK.invTip[slot] or {}; MOCK.fillTip(self) end end
    if k == "SetHyperlink" then return function(self, link) self._lines = MOCK.linkTip[link] or {}; MOCK.fillTip(self) end end
    if k == "SetBagItem" then return function(self) self._lines = {}; MOCK.fillTip(self) end end
    return function() end
  end }
  setmetatable(r, mt)
  if name then _G[name] = r end
  return r
end

MOCK = { invTip = {}, linkTip = {} }
function MOCK.fillTip(tip)
  for i = 1, 40 do
    local l = _G[(tip._name or "") .. "TextLeft" .. i]
    if l then
      local ln = tip._lines[i]
      if ln then l._text = ln[1]; l._r, l._g, l._b = ln[2] or 1, ln[3] or 1, ln[4] or 1
      else l._text = nil end
    end
  end
end

function CreateFrame(kind, name, parent, template)
  local f = newRegion(kind, name)
  if template == "GameTooltipTemplate" and name then
    for i = 1, 40 do
      newRegion("fs", name .. "TextLeft" .. i)
      newRegion("fs", name .. "TextRight" .. i)
    end
  end
  return f
end

UIParent = newRegion("frame", "UIParent")
WorldFrame = newRegion("frame", "WorldFrame")
GameTooltip = newRegion("tooltip", "GameTooltip")
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) print("[chat] " .. m) end }
UISpecialFrames = {}
SlashCmdList = {}

function GetAddOnMetadata() return "0.1.0" end
function GetLocale() return "ruRU" end
function GetRealmName() return "TestRealm" end
function GetBuildInfo() return "3.3.5", "12340", "Jun 24 2010", 30300 end
function UnitName() return "Тестик" end
function UnitLevel() return 80 end
function UnitRace() return "Человек", "Human" end
function UnitClass() return "Паладин", "PALADIN" end
function UnitFactionGroup() return "Alliance", "Альянс" end
function UnitSex() return 2 end
function GetGuildInfo() return "Ги", "Офицер", 1 end
function GetRealZoneText() return "Даларан" end
function GetSubZoneText() return "" end
function GetMoney() return 12345678 end
function UnitXP() return 0 end
function UnitXPMax() return 1000 end

function UnitStat(_, i) return 100 * i, 100 * i + 20, 20, 0 end
function UnitHealthMax() return 25000 end
function UnitManaMax() return 12000 end
function UnitPowerType() return 0, "MANA" end
function UnitArmor() return 20000, 22000 end
function UnitAttackPower() return 1000, 200, -50 end
function UnitRangedAttackPower() return 0, 0, 0 end
function GetCritChance() return 25.123 end
function GetRangedCritChance() return 5 end
function GetCombatRating(id) return id * 10 end
function GetCombatRatingBonus(id) return id * 0.5 end
function GetExpertise() return 20, 0 end
function GetExpertisePercent() return 5 end
function GetArmorPenetration() return 12.34 end
function UnitDamage() return 1000.5, 1500.2 end
function UnitAttackSpeed() return 3.5, nil end
function UnitRangedDamage() return 0, 0, 0 end
function GetSpellBonusDamage(i) return i * 100 end
function GetSpellBonusHealing() return 1500 end
function GetSpellCritChance(i) return i * 3 end
function GetSpellPenetration() return 0 end
function GetManaRegen() return 100, 30 end
function UnitDefense() return 400, 40 end
function GetDodgeChance() return 10 end
function GetParryChance() return 10 end
function GetBlockChance() return 15 end
function GetShieldBlock() return 300 end
function UnitResistance(_, i) return 0, (i == 4 and 50 or 0) end

local items = {
  [1] = "|cffa335ee|Hitem:40574:3817:3628:3520:0:0:0:0|h[Шлем доблести]|h|r",
  [5] = "|cffa335ee|Hitem:40579:0:0:0:0:0:0:0|h[Кираса]|h|r",
  [16] = "|cffa335ee|Hitem:40384:3789:0:0:0:0:0:0|h[Предатель человечества]|h|r",
  [17] = "|cffa335ee|Hitem:40400:0:0:0:0:0:0:0|h[Стена террора]|h|r",
}
function GetInventoryItemLink(_, slot) return items[slot] end
function GetInventoryItemDurability(slot) return 50, 100 end
function GetItemInfo(link)
  local id = tonumber(tostring(link):match("item:(%d+)"))
  local db = {
    [40574] = { "Шлем доблести", 4, 213, "Доспехи", "Латы", "INVTYPE_HEAD" },
    [40579] = { "Кираса", 4, 200, "Доспехи", "Латы", "INVTYPE_CHEST" },
    [40384] = { "Предатель человечества", 4, 226, "Оружие", "Мечи", "INVTYPE_2HWEAPON" },
    [40400] = { "Стена террора", 4, 213, "Доспехи", "Щиты", "INVTYPE_SHIELD" },
    [36919] = { "Багровый рубин", 4, 80, "Самоцветы", "Красный", "" },
    [33470] = { "Ледяная ткань", 1, 70, "Хозяйственные товары", "Ткань", "" },
    [43102] = { "Ледяной шар", 3, 80, "Доспехи", "Разное", "INVTYPE_HOLDABLE" },
  }
  local d = db[id]
  if not d then return nil end
  return d[1], link, d[2], d[3], 80, d[4], d[5], 20, d[6], "icon", 100
end
function GetItemGem(link, i)
  if link == items[1] and i == 1 then return "Багровый рубин", "|cff0070dd|Hitem:36919:0:0:0:0:0:0:0|h[Багровый рубин]|h|r" end
  return nil
end
function GetWeaponEnchantInfo() return true, 1800000, 0, false, 0, 0 end
MOCK.invTip[1] = {
  { "Шлем доблести" },
  { "Уровень предмета: 213" },
  { "Особое гнездо", 0.5, 0.5, 0.5 },
  { "|TInterface\\Icons\\inv_jewelcrafting_gem_01:0|t Багровый рубин", 1, 1, 1 },
  { "При соответствии цвета: +4 к силе", 0, 1, 0 },
  { "+50 к выносливости" },
  { "Если на персонаже: +20", 0, 1, 0 },
}
MOCK.invTip[1][3][1] = "|TInterface\\ItemSocketingFrame\\UI-EmptySocket-Meta:0|tОсобое гнездо"
MOCK.invTip[16] = {
  { "Предатель человечества" },
  { "Уровень предмета: 226" },
  { "Чары для оружия - Берсерк", 0, 1, 0 },
}

-- Talents
function GetNumTalentGroups() return 2 end
function GetActiveTalentGroup() return 1 end
function GetNumTalentTabs() return 3 end
local tabNames = { "Свет", "Защита", "Воздаяние" }
function GetTalentTabInfo(t, inspect, pet, group)
  local pts = { { 5, 10, 56 }, { 0, 53, 18 } }
  return tabNames[t], "icon", pts[group][t]
end
function GetNumTalents(t) return 3 end
function GetTalentInfo(t, i, inspect, pet, group)
  local rank = (i == 1) and 3 or 0
  return "Талант" .. t .. "_" .. i, "icon", i, 1, rank, 5
end
function GetTalentLink(t, i, inspect, pet, group) return "|cff4e96f7|Htalent:" .. (1000 + t * 10 + i) .. ":3|h[Талант]|h|r" end
function GetUnspentTalentPoints() return 0 end

function GetNumGlyphSockets() return 6 end
function GetGlyphSocketInfo(i, group)
  local kind = (i % 2 == 1) and 1 or 2
  if i == 5 then return true, kind, 0, nil end
  return true, kind, 50000 + i + group * 100, "icon"
end
function GetGlyphLink(i, group) return "|cffffffff|Hglyph:1:2|h[Символ " .. i .. "]|h|r" end
function GetSpellInfo(id) return "Заклинание " .. tostring(id) end

-- Skills
local skills = {
  { "Профессии", true }, { "Кузнечное дело", false, 450, 0, 450 }, { "Горное дело", false, 400, 10, 450 },
  { "Вторичные навыки", true }, { "Кулинария", false, 300, 0, 450 }, { "Верховая езда", false, 300, 0, 300 },
  { "Оружейные навыки", true }, { "Двуручные мечи", false, 400, 0, 400 }, { "Защита", false, 380, 0, 400 },
  { "Класс брони", true }, { "Латы", false, 1, 0, 1 },
}
function GetNumSkillLines() return #skills end
function GetSkillLineInfo(i) local s = skills[i]; return s[1], s[2], false, s[3], 0, s[4], s[5] end

function GetHonorCurrency() return 1234 end
function GetArenaCurrency() return 50 end
function GetCurrencyListSize() return 4 end
local cur = { { "Подземелья и рейды", true }, { "Эмблема льда", false, 23 }, { "Эмблема триумфа", false, 0 }, { "Печать чемпиона", false, 5 } }
function GetCurrencyListInfo(i) local c = cur[i]; return c[1], c[2], false, false, false, c[3] or 0, "icon" end

-- Bags
local containers = {
  [0] = { "|cffffffff|Hitem:33470:0:0:0:0:0:0:0|h[Ледяная ткань]|h|r", "|cffffffff|Hitem:33470:0:0:0:0:0:0:0|h[Ледяная ткань]|h|r", nil, "|cff0070dd|Hitem:43102:0:0:0:0:0:0:0|h[Ледяной шар]|h|r" },
  [-1] = { "|cff0070dd|Hitem:43102:0:0:0:0:0:0:0|h[Ледяной шар]|h|r", nil },
  [5] = { "|cffffffff|Hitem:33470:0:0:0:0:0:0:0|h[Ледяная ткань]|h|r" },
  [-2] = {},
}
function GetContainerNumSlots(b) local c = containers[b]; return c and #c or 0 end
function GetContainerNumFreeSlots(b) return 2, 0 end
function GetContainerItemLink(b, s) return containers[b] and containers[b][s] end
function GetContainerItemInfo(b, s) return "tex", (s == 1 and b == 0) and 20 or 5 end
function ContainerIDToInventoryID(b) return 100 + b end
BankFrame = { IsShown = function() return false end }

-- Reputations
local reps = {
  { "Альянс", true, false }, { "Штормград", false, 5, 3000, 9000, 4500 },
  { "Запределье", true, true }, { "Кенарийская экспедиция", false, 7, 21000, 42000, 30000 },
}
local expanded = false
function GetNumFactions()
  if expanded then return 4 else return 3 end
end
function GetFactionInfo(i)
  local idx = i
  if not expanded and i >= 3 then idx = nil end
  if not expanded and i == 3 then return "Запределье", "", 0, 0, 0, 0, false, false, true, true, false end
  local r = reps[idx]
  if not r then return nil end
  if r[2] then return r[1], "", 0, 0, 0, 0, false, false, true, (r[1] == "Запределье" and not expanded) or false, false end
  return r[1], "", r[3], r[4], r[5], r[6], false, false, false, false, false
end
function ExpandFactionHeader(i) expanded = true end
function CollapseFactionHeader(i) expanded = false end
FACTION_STANDING_LABEL5 = "Дружелюбие"
FACTION_STANDING_LABEL7 = "Превознесение"

function GetNumSavedInstances() return 1 end
function GetSavedInstanceInfo(i) return "Цитадель Ледяной Короны", 1234, 90000, 3, true, false, 0, true, 10, "10 игроков (героич.)" end
function RequestRaidInfo() end
function time() return os.time() end
function date(f, t) return os.date(f, t) end
