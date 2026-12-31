-- VibeProf 0.11.3: 3.3.5a enchanting recipes must be cast via DoTradeSkill + target-slot1, not /cast <recipe>.
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end

MOCK.skills = { { name = "Наложение чар", rank = 14, max = 75 } }
MOCK.bags = { [0] = { slots = 16, { id = 6218, count = 1 }, { id = 10940, count = 12 } } }
MOCK.load()
local VP = VibeProf
local EN, UI = VP.Enchant, VP.UI
local db = VP.InitDB()
db.workMode = "ench"
db.tab = "ench"

local eq = { [9] = { id = 37113, ench = 41, name = "Демонические тканые поручи", equipLoc = "INVTYPE_WRIST" } }
function GetInventoryItemLink(unit, slot)
  local it = eq[slot]
  if not it then return nil end
  return "|cff1eff00|Hitem:" .. it.id .. ":" .. (it.ench or 0) .. ":0:0:0:0:0:0:80|h[" .. it.name .. "]|h|r"
end
local baseGetItemInfo = GetItemInfo
function GetItemInfo(x)
  for _, it in pairs(eq) do
    if type(x) == "string" and x:find("item:" .. it.id .. ":", 1, true) then
      return it.name, x, 2, 20, 1, "Доспехи", "Ткань", 1, it.equipLoc, "tex", 0
    end
  end
  return baseGetItemInfo(x)
end
function GetSpellInfo(id)
  if id == 7411 then return "Наложение чар" end
  if id == 7418 then return "Чары для наручей - здоровье I" end
  return nil
end
function GetItemCount(id)
  if id == 10940 then return 12 end
  return 0
end

-- Real attribute storage on launcher button
local btn = UI.CreateButton()
btn._attrs = {}
btn.SetAttribute = function(self, k, v) self._attrs[k] = v end
btn.GetAttribute = function(self, k) return self._attrs[k] end

local d = EN.Decide(EN.Build())
check(d and d.click == "enchown", "decision is enchown")

-- 1. TradeSkillFrame closed: macro opens Enchanting then calls DoCast, target-slot1 = 9
TradeSkillFrame = MOCK.newRegion("frame", "TradeSkillFrame")
TradeSkillFrame:Hide()
local macro, tBag, tSlot = EN.Macro(d)
check(macro == "/cast Наложение чар\n/run VibeProf.Enchant.DoCast(7418)", "closed tradeskill macro: " .. tostring(macro))
check(tBag == nil and tSlot == 9, "target attributes for equipped wrists: bag=" .. tostring(tBag) .. " slot=" .. tostring(tSlot))
check(#macro <= 255, "macro <= 255 chars")

UI.UpdateSecure(d, VP.plan)
check(btn:GetAttribute("type1") == "macro", "type1=macro")
check(btn:GetAttribute("macrotext1") == macro, "macrotext1 armed")
check(btn:GetAttribute("target-bag1") == nil and btn:GetAttribute("target-slot1") == 9, "target-slot1=9 armed")

-- 2. TradeSkillFrame open for Enchanting: macro omits /cast Наложение чар (does not toggle closed)
TradeSkillFrame:Show()
MOCK.tradeLine = "Наложение чар"
MOCK.trade = {
  { spell = 7421, name = "Рунический медный жезл", colour = "trivial", avail = 1 },
  { spell = 7418, name = "Чары для наручей - здоровье I", colour = "optimal", avail = 12 },
}
local macroOpen, tBag2, tSlot2 = EN.Macro(d)
check(macroOpen == "/run VibeProf.Enchant.DoCast(7418)", "open tradeskill macro omits /cast: " .. tostring(macroOpen))
check(tBag2 == nil and tSlot2 == 9, "target-slot1 still 9 when open")

-- 3. DoCast calls DoTradeSkill on the found recipe index and reports targeting
local canTarget = false
function SpellCanTargetItem() return canTarget end
local origDo = DoTradeSkill
function DoTradeSkill(i, n)
  origDo(i, n)
  canTarget = true
end
MOCK.crafts = {}
local ok = EN.DoCast(7418)
check(ok == true and EN.lastCastResult == "ok", "DoCast succeeds and sees SpellCanTargetItem")
check(#MOCK.crafts == 1 and MOCK.crafts[1].i == 2 and MOCK.crafts[1].n == 1, "DoTradeSkill called with idx=2, count=1")

-- 4. DoCast when tradeskill list not yet loaded (async server): returns false, Perform tells to click again
MOCK.trade = {}
canTarget = false
ok = EN.DoCast(7418)
check(ok == false and EN.lastCastResult == "opened", "empty tradeskill sets lastCastResult=opened")
local msg = EN.Perform(d)
check(has(msg, "Открыл окно наложения чар"), "Perform hints to click again: " .. tostring(msg))

-- 5. Vellum enchant macro returns bag and slot of vellum
MOCK.bags[0][3] = { id = 38682, count = 5 }
local vm, vBag, vSlot = EN.Macro({ click = "enchenchant", spell = 7418, vellum = 38682 })
check(vm == "/run VibeProf.Enchant.DoCast(7418)" and vBag == 0 and vSlot == 3, "vellum macro targets bag 0 slot 3: " .. tostring(vm) .. " " .. tostring(vBag) .. ":" .. tostring(vSlot))

-- 6. Clearing secure macro clears target-bag1 and target-slot1
UI.UpdateSecure({ click = "window", label = "x" }, VP.plan)
check(btn:GetAttribute("target-bag1") == nil and btn:GetAttribute("target-slot1") == nil, "target attributes cleared")

-- 7. UNIT_SPELLCAST_FAILED is logged for player
db.debug = {}
MOCK.fire("UNIT_SPELLCAST_FAILED", "player", "Чары для наручей - здоровье I")
local foundFail = false
for _, line in ipairs(db.debug) do
  if has(line, "spell failed: Чары для наручей - здоровье I") then foundFail = true end
end
check(foundFail, "UNIT_SPELLCAST_FAILED logged to debug buffer")

print(string.format("v1130: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
