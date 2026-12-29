-- Run from the repository root: lua5.1 tests/items.lua
dofile("tests/mock.lua")
function GetAddOnMetadata() return "0.4.0" end

local function L(id, enchant, g1, g2, g3, g4, suffix, unique)
  return string.format("|cffa335ee|Hitem:%d:%d:%d:%d:%d:%d:%d:%d:80|h[Item %d]|h|r",
    id, enchant or 0, g1 or 0, g2 or 0, g3 or 0, g4 or 0, suffix or 0, unique or 0, id)
end

local RU_HINT = "<Нажмите Shift и щелкните правой кнопкой мыши, чтобы инкрустировать предмет.>"
local EN_HINT = "<Shift Right Click to Socket>"
local defs = {
  [50404] = { name = "Пепельное кольцо безграничной отваги", loc = "INVTYPE_FINGER", sockets = { "prismatic" } },
  [60001] = { name = "Фури-шлем", loc = "INVTYPE_HEAD", sockets = { "red", "yellow", "blue" }, bonus = "При соответствии цвета: +8 к силе" },
  [60002] = { name = "Банковский нагрудник", loc = "INVTYPE_CHEST", sockets = { "meta", "blue" }, bonus = "Socket Bonus: +6 Strength" },
  [60003] = { name = "Noise ring", loc = "INVTYPE_FINGER", sockets = { "red" } },
  [60004] = { name = "Belt", loc = "INVTYPE_WAIST", sockets = {} },
  [40119] = { name = "Цельный величественный циркон", loc = "" },
  [40125] = { name = "Прочный царский янтарь", loc = "" },
  [33470] = { name = "Ледяная ткань", loc = "" },
  [52020] = { name = "Патроны", loc = "INVTYPE_AMMO" },
}
local gems = { [3532] = 40119, [3528] = 40125 }
local socketNames = {
  meta = "Особое гнездо", red = "Красное гнездо", yellow = "Жёлтое гнездо",
  blue = "Синее гнездо", prismatic = "Бесцветное гнездо",
}
local textureNames = { meta = "Meta", red = "Red", yellow = "Yellow", blue = "Blue", prismatic = "Prismatic" }
local mode = {} -- per item: text, hidden, stats, texture
local containers, equipped = {}, {}
local calls = { bag = {}, hyperlink = 0 }

local function parse(link)
  local out = {}
  local data = tostring(link):match("item:([^|]+)") or ""
  for v in (data .. ":"):gmatch("([^:]*):") do out[#out + 1] = tonumber(v) or 0 end
  return out
end

function GetItemInfo(link)
  local p = parse(link)
  local d = defs[p[1]]
  if not d then return nil end
  return d.name, link, 4, 264, 80, d.loc ~= "" and "Доспехи" or "Хозяйственные товары",
    "Латные", 1, d.loc, "icon", 100
end

function GetItemGem(link, i)
  local p = parse(link)
  local gid = gems[p[i + 2] or 0]
  if gid then return defs[gid].name, L(gid) end
end

function GetItemStats(link)
  local p = parse(link)
  local d = defs[p[1]]
  local stats = {}
  if not d then return stats end
  for _, color in ipairs(d.sockets or {}) do
    local key = "EMPTY_SOCKET_" .. color:upper()
    stats[key] = (stats[key] or 0) + 1
  end
  return stats
end

local extraSockets = {}
local function makeTip(link, actual)
  local p = parse(link)
  local d = defs[p[1]]
  if not d then return {}, {} end
  local lines, textures = { { d.name } }, {}
  local m = mode[p[1]] or "text"
  if (p[2] or 0) == 3827 then
    table.insert(lines, { "+30 к силе и +20 к рейтингу критического удара", 0, 1, 0 })
  elseif (p[2] or 0) == 3833 then
    table.insert(lines, { "+20 к силе", 0, 1, 0 })
  end
  for i, color in ipairs(d.sockets or {}) do
    local gid = gems[p[i + 2] or 0]
    if (p[i + 2] or 0) ~= 0 then
      table.insert(lines, { gid and defs[gid].name or "Uncached gem" })
    elseif m == "text" then
      table.insert(lines, { socketNames[color] })
    elseif m == "texture" then
      table.insert(lines, { "Unrecognized socket label" })
      table.insert(textures, "Interface\\ItemSocketingFrame\\UI-EmptySocket-" .. textureNames[color])
    elseif m == "base" and not actual and p[2] == 0 and p[3] == 0 and p[4] == 0 and p[5] == 0 then
      table.insert(lines, { socketNames[color] })
    end
  end
  if actual and extraSockets[link] then
    table.insert(lines, { "Prismatic Socket" })
  end
  if d.bonus then table.insert(lines, { d.bonus, 0.5, 0.5, 0.5 }) end
  if d.sockets and #d.sockets > 0 then
    table.insert(lines, { p[1] == 60002 and EN_HINT or RU_HINT, 0, 1, 0 })
  end
  return lines, textures
end

for i = 1, 10 do
  _G["VibeExportScanTooltipTexture" .. i] = {
    texture = "",
    SetTexture = function(self, t) self.texture = t end,
    GetTexture = function(self) return self.texture end,
  }
end

local originalCreateFrame = CreateFrame
function CreateFrame(kind, name, parent, template)
  local f = originalCreateFrame(kind, name, parent, template)
  if name == "VibeExportScanTooltip" then
    local function fill(self, link, actual)
      local lines, textures = {}, {}
      if link then lines, textures = makeTip(link, actual) end
      self._lines = lines
      for i, t in ipairs(textures) do
        _G["VibeExportScanTooltipTexture" .. i]:SetTexture(t)
      end
      MOCK.fillTip(self)
    end
    f.SetInventoryItem = function(self, _, slot) fill(self, equipped[slot], true) end
    f.SetBagItem = function(self, bag, slot)
      calls.bag[#calls.bag + 1] = bag .. ":" .. slot
      fill(self, containers[bag] and containers[bag][slot], true)
    end
    f.SetHyperlink = function(self, link)
      calls.hyperlink = calls.hyperlink + 1
      fill(self, link, false)
    end
  end
  return f
end

function GetInventoryItemLink(_, slot) return equipped[slot] end
function GetContainerNumSlots(b) return containers[b] and #containers[b] or 0 end
function GetContainerItemLink(b, s) return containers[b] and containers[b][s] end
function GetContainerItemInfo(b, s)
  local link = GetContainerItemLink(b, s)
  local id = link and parse(link)[1]
  return "tex", (id == 33470 or id == 52020) and 5 or 1
end

for _, file in ipairs({ "Core.lua", "BankCache.lua", "Collectors.lua", "Formatter.lua" }) do
  assert(loadfile(file))()
end
local VE = VibeExport
local C = VE.Collectors

local count, fails = 0, 0
local function check(cond, msg)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(text, needle) return text:find(needle, 1, true) ~= nil end
local function sockets(d) return table.concat(d and d.emptySockets or {}, ",") end
local function blocks(section, id)
  local out = {}
  local current
  for line in (section .. "\n"):gmatch("(.-)\n") do
    if line:sub(1, 2) == "- " then
      current = nil
      if has(line, "[itemID: " .. id .. "]") then
        current = #out + 1
        out[current] = line
      end
    elseif current then
      out[current] = out[current] .. "\n" .. line
    end
  end
  return out
end

local ring = L(50404)
local fury = L(60001, 3827, 3532)
local furyOtherGem = L(60001, 3827, 3528)
local furyOtherEnchant = L(60001, 3833, 3532)
local bankChest = L(60002, 3833, 0, 3532)
local noise = L(60003, 0, 3532)

equipped[11] = ring
mode[50404] = "texture"
mode[60002] = "stats"
containers[0] = { fury, furyOtherGem, furyOtherEnchant, L(60001, 3827, 3532, 0, 0, 0, 0, 99),
  L(33470), L(33470), L(52020), L(52020), ring }
containers[-1] = { bankChest, ring, noise, L(33470), L(33470) }
containers[5] = { L(60001, 3833) }

-- Existing 0.3.0 bank cache: only the original links are needed.
VibeExportDB = { bank = { updatedAt = time(), mainSlots = 28, main = {}, bags = {}, bagItems = {} } }
for i, link in ipairs(containers[-1]) do
  table.insert(VibeExportDB.bank.main, { bag = -1, slot = i, link = link, itemID = parse(link)[1], count = 1 })
end
VibeExportDB.bank.bagItems[1] = { bag = 5, slot = 1, link = containers[5][1], itemID = 60001, count = 1 }
-- Closed bank: live slots are empty and must never be used.
containers[-1], containers[5] = nil, nil

local data = C.CollectAll()
local text = VE.Formatter.Format(data)
local eq = text:match("## 3%. Equipped Gear(.-)## 4%.") or ""
local bag = text:match("## 8%. Bags(.-)## 9%.") or ""
local bank = text:match("## 9%. Bank(.-)## 10%.") or ""

check(#data.errors == 0, "full export has no collector errors: " .. table.concat(data.errors, "; "))
local prism = "Empty sockets: 1 (Бесцветное гнездо / Prismatic)"
check(has(eq, prism), "equipped 50404 detects prismatic socket from separate tooltip texture")
check(has(bag, prism), "bag item detects empty prismatic socket")
check(has(bank, prism), "cached bank item detects empty prismatic socket")

local fh = blocks(bag, 60001)
check(#fh == 3, "bag gear with different gems or enchants is separated")
local foundFury, foundOtherGem, foundOtherEnchant = false, false, false
for _, b in ipairs(fh) do
  if has(b, "[enchantID: 3827]") and has(b, "[gemID: 40119]") then
    foundFury = true
    check(b:sub(1, 3) == "- 2", "identical gear instances remain grouped")
    check(has(b, "+30 к силе"), "bag enchant name exported")
  end
  if has(b, "[gemID: 40125]") then foundOtherGem = true end
  if has(b, "[enchantID: 3833]") then foundOtherEnchant = true end
  check(has(b, "Цельный величественный циркон") or has(b, "Прочный царский янтарь"), "bag gem name exported")
  check(has(b, "Empty sockets: 2 (Желтое гнездо / Yellow, Синее гнездо / Blue)"), "bag empty sockets and colors exported")
  check(has(b, "При соответствии цвета: +8 к силе"), "inactive socket bonus exported")
end
check(foundFury and foundOtherGem and foundOtherEnchant, "all bag gear variants exported")
check(has(table.concat(calls.bag, ","), "0:1"), "bags scanned with SetBagItem")

for _, call in ipairs(calls.bag) do
  check(call:sub(1, 2) ~= "-1" and call:sub(1, 2) ~= "5:", "closed bank does not scan live bank slots")
end
local bc = blocks(bank, 60002)
check(#bc == 1, "cached bank gear exported")
local b = bc[1] or ""
check(has(b, "+20 к силе [enchantID: 3833]"), "bank enchant derived from cached link")
check(has(b, "Цельный величественный циркон [gemID: 40119]"), "bank gem derived from cached link")
check(has(b, "Empty sockets: 1 (Особое гнездо / Meta)"), "bank positional empty socket derived from stats")
check(has(b, "Socket Bonus: +6 Strength"), "bank socket bonus exported")
local bb = blocks(bank, 60001)
check(#bb == 1 and has(bb[1], "[enchantID: 3833]") and has(bb[1], "Empty sockets: 3"), "bank bag gear exported")

check(has(bag, "- 10x Ледяная ткань [itemID: 33470]"), "non-equippable bag items aggregated")
check(has(bank, "- 2x Ледяная ткань [itemID: 33470]"), "cached non-equippable bank items aggregated")
check(has(bag, "- 10x Патроны [itemID: 52020]"), "ammunition aggregated")
local cloth = blocks(bag, 33470)[1] or ""
check(not has(cloth, "\n  - "), "non-equippable items stay compact")

check(not has(text, RU_HINT) and not has(text, EN_HINT), "Russian and English socketing hints removed")
local nr = blocks(bank, 60003)[1] or ""
check(nr ~= "" and not has(nr, "Enchant"), "noise-only enchant/effect line omitted")
check(not has(nr, "Empty sockets"), "filled socket is not reported as empty")
local ringBlocks = blocks(bag, 50404)
check(ringBlocks[1] and not has(ringBlocks[1], "Enchant"), "prismatic ring has no noise-only line")

local clean = VE.RemoveSocketHint("+30 к силе; " .. RU_HINT .. "; " .. EN_HINT)
check(clean == "+30 к силе", "inline hints removed without losing enchant text")
local formatted = VE.Formatter.Format({ equipment = {
  { slotID = 1, slot = "Head", name = "Test", enchantID = 3827, enchantLines = { RU_HINT } },
  { slotID = 2, slot = "Neck", name = "Test", enchantID = 0, enchantLines = { EN_HINT } },
} })
check(has(formatted, "Enchant: (name unavailable) [enchantID: 3827]"), "formatter preserves enchant ID after removing noise")
check(not has(formatted, "Enchant/Effect:"), "formatter omits noise-only effect")

for _, m in ipairs({ "text", "stats", "texture", "base" }) do
  mode[50404] = m
  for _, source in ipairs({ "equipped", "bag", "bank" }) do
    local d
    if source == "equipped" then
      d = C.ItemDetails(ring, "inventory", 11)
    elseif source == "bag" then
      d = C.ItemDetails(ring, "bag", 0, 9)
    else
      d = C.ItemDetails(ring, "link", ring)
    end
    check(sockets(d) == "prismatic", source .. " prismatic socket detected in " .. m .. " mode")
  end
  local filled = C.ItemDetails(L(50404, 0, 3532), "link", L(50404, 0, 3532))
  check(#filled.emptySockets == 0, "filled prismatic socket remains filled in " .. m .. " mode")
end

-- Text-only and stats-only operation, without GetItemStats.
mode[50404] = "text"
local savedStats = GetItemStats
GetItemStats = nil
check(sockets(C.ItemDetails(ring, "link", ring)) == "prismatic", "tooltip-only detection works without GetItemStats")
mode[60001] = "text"
local positional = L(60001, 0, 0, 3532, 0)
check(sockets(C.ItemDetails(positional, "link", positional)) == "red,blue", "empty sockets preserve positions around a filled gem")
GetItemStats = savedStats

-- Additional sockets supplied by the actual item must survive base-item comparison.
extraSockets[L(60004)] = true
equipped[6] = L(60004)
check(sockets(C.ItemDetails(equipped[6], "inventory", 6)) == "prismatic", "profession-added socket preserved")
check(sockets(C.ItemDetails(L(60004), "link", L(60004))) == "", "next item does not inherit previous socket textures")

-- Gem remains present even when its name is not cached.
local unknown = L(60003, 0, 9999)
local ud = C.ItemDetails(unknown, "link", unknown)
check(#ud.gems == 1 and #ud.emptySockets == 0, "uncached gem retained from item link")
local unknownText = VE.Formatter.Format({ bags = { items = C.AggregateItems({ { link = unknown, count = 1 } }, false) } })
check(has(unknownText, "[gemEnchantID: 9999]"), "uncached gem encoded ID exported distinctly")

-- Pre-existing cache was not modified by exporting.
check(VibeExportDB.bank.main[1].link == bankChest and VibeExportDB.bank.main[1].details == nil,
  "export leaves existing bank cache unchanged")

-- Full open-bank snapshot.
containers[-1] = { bankChest }
VE.Bank.isOpen = true
check(VE.Bank.Snapshot(), "bank snapshot taken")
VE.Bank.isOpen = false
containers[-1] = nil
local refreshed = C.Bank()
check(#refreshed.items == 1 and refreshed.items[1].details and refreshed.items[1].details.enchantID == 3833,
  "newly cached bank snapshot exports details after closing")

if os.getenv("VIBE_PRINT") then print(eq .. "\n## BAGS" .. bag .. "\n## BANK" .. bank) end
print(string.format("%d checks, %d failures", count, fails))
if fails > 0 then os.exit(1) end
