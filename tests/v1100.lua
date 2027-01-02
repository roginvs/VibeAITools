-- VibeProf 0.11.0: «Чарить свои вещи» (enchant own equipped items instead of vellum)
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, sub) return type(s) == "string" and s:find(sub, 1, true) ~= nil end
local clock = 6000
function GetTime() return clock end

MOCK.skills = { { name = "Наложение чар", rank = 20, max = 75 } }
MOCK.bags = { [0] = { slots = 16, { id = 6218, count = 1 }, { id = 10940, count = 5 } } }
MOCK.load()
local VP = VibeProf
local EN, UI = VP.Enchant, VP.UI
local db = VP.InitDB()
db.workMode = "ench"
db.tab = "ench"

-- Equipped items: slot -> { id, ench, name, sub, equipLoc }
local eq = {}
function GetInventoryItemLink(unit, slot)
  local it = eq[slot]
  if not it then return nil end
  return "|cff1eff00|Hitem:" .. it.id .. ":" .. (it.ench or 0) .. ":0:0:0:0:0:0:80|h[" .. it.name .. "]|h|r"
end
local baseGetItemInfo = GetItemInfo
function GetItemInfo(x)
  for _, it in pairs(eq) do
    if type(x) == "string" and x:find("item:" .. it.id .. ":", 1, true) then
      return it.name, x, 2, 20, 1, it.class or "Доспехи", it.sub or "Ткань", 1, it.equipLoc, "tex", 0
    end
  end
  return baseGetItemInfo(x)
end
EN.tooltipText = function(slot)
  local it = eq[slot]
  return it and it.enchText or nil
end

local popups = {}
StaticPopupDialogs = StaticPopupDialogs or {}
StaticPopup_Show = function(which, text) popups[#popups + 1] = { which = which, text = text } end

-- 1. Default on and one-time migration.
check(EN.OwnGearOn(), "own gear is on by default")
check(db.enchOwnDefault110 == true, "migration flag set")
db.enchOwnGear = false
db.enchOwnDefault110 = nil
check(VP.InitDB().enchOwnGear == true, "migration turns existing SV on once")
db.enchOwnGear = false
check(VP.InitDB().enchOwnGear == false and not EN.OwnGearOn(), "turning it off later is respected")
db.enchOwnGear = true

local function decide()
  local plan = EN.Build()
  return EN.Decide(plan), plan
end

-- 2. Empty wrists: enchant own wrists, no vellum.
eq = { [9] = { id = 100, ench = 0, name = "Тканевые наручи", equipLoc = "INVTYPE_WRIST" } }
local d, plan = decide()
check(plan.spell == 7418, "route step at skill 20 is 7418: " .. tostring(plan.spell))
check(d and d.click == "enchown", "empty wrists -> own gear click: " .. tostring(d and d.click) .. " / " .. tostring(d and d.label))
check(d and has(d.label, "я наложу чары: Наручи") and not has(d.label, "свитка"), "hint names the slot and does not mention vellum: " .. tostring(d and d.label))
check(d and d.replace == false, "empty slot needs no replace")
local macro, tBag, tSlot; if d then macro, tBag, tSlot = EN.Macro(d) end
check(macro and has(macro, "DoCast(7418)") and tBag == nil and tSlot == 9, "secure macro casts 7418 via TradeSkill and targets inventory slot 9: " .. tostring(macro) .. " / " .. tostring(tSlot))

-- 3. Wrists with an enchant this character can craft (41 = здоровье I, spell 7418 auto-known): overwrite.
eq[9].ench = 41
d = decide()
check(d and d.click == "enchown" and d.replace == true, "own craftable enchant is overwritten without asking: " .. tostring(d and d.click))
if d and d.click == "enchown" then
  EN.Perform(d)
  check(EN.autoReplace ~= nil, "replace confirmation will be accepted automatically")
end

-- 4. Wrists with a foreign enchant (9999): ask, do not overwrite.
eq[9].ench = 9999
eq[9].enchText = "+40 к силе заклинаний"
d = decide()
check(d and d.click == "enchownask", "foreign enchant -> ask: " .. tostring(d and d.click) .. " / " .. tostring(d and d.label))
check(d and has(d.label, "+40 к силе заклинаний"), "ask hint shows current enchant: " .. tostring(d and d.label))
popups = {}
local msg = d and EN.Perform(d)
check(#popups == 1 and popups[1].which == "VIBEPROF_ENCH_REPLACE", "click shows confirmation popup")
check(popups[1] and has(popups[1].text, "Тканевые наручи") and has(popups[1].text, "+40 к силе заклинаний"), "popup shows item and current enchant: " .. tostring(popups[1] and popups[1].text))
check(EN.Macro({ click = "enchownask" }) == nil, "ask click has no secure enchant macro")

-- 4a. Accept: next decision enchants and auto-confirms replacement.
local dlg = StaticPopupDialogs["VIBEPROF_ENCH_REPLACE"]
check(dlg ~= nil, "popup dialog registered")
if dlg then dlg.OnAccept() end
d = decide()
check(d and d.click == "enchown" and d.target and d.target.approved, "after accept the enchant is applied: " .. tostring(d and d.click))

-- 4b. Decline: fall back to scroll path, which names the auction house.
eq[9].ench = 8888
db.enchOwnApproved = nil
d = decide()
check(d and d.click == "enchownask", "another foreign enchant asks again: " .. tostring(d and d.click))
EN.Perform(d)
if dlg then dlg.OnCancel(nil, nil, "clicked") end
d = decide()
check(d and d.click ~= "enchown" and d.click ~= "enchownask", "after decline no own-gear enchant: " .. tostring(d and d.click))
check(d and has(d.label, "Материал для свитка брони") and has(d.label, "аукционе"), "scroll fallback names vellum and auction: " .. tostring(d and d.label))

-- 5. No wrists equipped: scroll path with auction hint.
eq = {}
db.enchOwnDeclined = nil
d = decide()
check(d and d.click ~= "enchown", "no equipped wrists -> not own gear: " .. tostring(d and d.click))
check(d and has(d.label, "Материал для свитка брони") and has(d.label, "аукционе"), "no slot fallback says buy vellum at auction: " .. tostring(d and d.label))

-- 6. Option off: scroll path as before.
eq = { [9] = { id = 100, ench = 0, name = "Тканевые наручи", equipLoc = "INVTYPE_WRIST" } }
db.enchOwnGear = false
d = decide()
check(d and d.click ~= "enchown", "option off -> scroll path: " .. tostring(d and d.click))
check(d and has(d.label, "Материал для свитка брони"), "option off asks for vellum: " .. tostring(d and d.label))
db.enchOwnGear = true

-- 7. Shield enchant needs a shield.
local t, why = EN.OwnTarget(20017)
check(t == nil, "shield enchant without shield has no target: " .. tostring(why))
eq[17] = { id = 200, ench = 0, name = "Щит", sub = "Щит", equipLoc = "INVTYPE_SHIELD", class = "Доспехи" }
t = EN.OwnTarget(20017)
check(t and t.slot == 17, "shield enchant targets the shield")
eq[17] = { id = 201, ench = 0, name = "Меч", sub = "Меч", equipLoc = "INVTYPE_WEAPONOFFHAND", class = "Оружие" }
t = EN.OwnTarget(20017)
check(t == nil, "offhand weapon is not a shield")
t = EN.OwnTarget(60621)
check(t and t.slot == 17, "weapon enchant can use offhand sword")
eq[16] = { id = 202, ench = 0, name = "Жезл", sub = "Жезл", equipLoc = "INVTYPE_RANGEDRIGHT", class = "Оружие" }
eq[17] = nil
t = EN.OwnTarget(60621)
check(t == nil, "wand cannot take weapon enchant могущество")

-- 8. Combat: no own enchant.
eq = { [9] = { id = 100, ench = 0, name = "Тканевые наручи", equipLoc = "INVTYPE_WRIST" } }
local oldCombat = VP.InCombat
VP.InCombat = function() return true end
d = decide()
check(d and d.click ~= "enchown", "in combat own enchant is not armed: " .. tostring(d and d.label))
VP.InCombat = oldCombat

-- 9. Options window has the toggle on the enchanting tab.
UI.CreateWindow()
check(UI.window and UI.window.ownGearToggle ~= nil, "ownGearToggle exists in options window")

print(string.format("v1100: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
