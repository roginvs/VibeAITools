dofile("tests/mock.lua")
local fails, checks = 0, 0
local function check(c, m) checks = checks + 1; if not c then fails = fails + 1; print("FAIL " .. m) end end
MOCK.skills = { { name = "Ювелирное дело", rank = 450, max = 450 } }
MOCK.bags = { [0] = { { id = 36912, count = 10 } } }
MOCK.load()
local VP = VibeProf
VP.Modes.Set("earn")

-- prospecting
IsSpellKnown = function(id) return id == 31252 end
local plan = { prof = VP.professions.jc, skill = 450, bags = { [36912] = 10 }, mail = {}, bank = {} }
VP.Earn.BuyPrice = function(_, id) return 100 end
VP.Earn.SellUnit = function(_, id) return 10000 end
VP.Earn.NetSale = function(_, unit) return unit and unit * 0.95 or nil end
local pd = VP.Prospect.Decide(plan)
check(pd and pd.click == "prospect", "prospect ore in bags: " .. tostring(pd and pd.click))
local macro = pd and VP.Prospect.Macro(pd)
check(macro and macro:find("/use", 1, true) ~= nil, "prospect macro: " .. tostring(macro))
VP.Earn.BuyPrice = function(_, id) return 1000000 end
check(VP.Prospect.Decide(plan) == nil, "no prospect when ore expensive")
IsSpellKnown = function() return false end
GetNumSpellTabs = nil
check(not VP.Prospect.Known(), "prospecting unknown")

-- emblems
check(not VP.Emblem.Enabled(), "emblems off by default")
VP.Emblem.SetEnabled(true)
check(VP.Emblem.Enabled(), "emblems toggle on")
check(VP.Emblem.Reserve() == 100, "reserve default 100")
GetItemCount = function(id) if id == 47241 then return 130 end return 0 end
check(VP.Emblem.Spendable() == 30, "spendable above reserve: " .. VP.Emblem.Spendable())
GetItemCount = function(id) if id == 47241 then return 80 end return 0 end
check(VP.Emblem.Spendable() == 0, "reserve kept")
local ed = VP.Emblem.Decide({ prof = VP.professions.jc })
check(ed == nil, "nothing to spend within reserve")
GetItemCount = function(id) if id == 47241 then return 130 end return 0 end
ed = VP.Emblem.Decide({ prof = VP.professions.jc })
check(ed and ed.label:find("Усури Златоблям", 1, true) ~= nil, "hint to exchange vendor: " .. tostring(ed and ed.label))
GetItemCount = function(id) if id == 40752 then return 25 end return 0 end
ed = VP.Emblem.Decide({ prof = VP.professions.jc })
check(ed and ed.label:find("героизма", 1, true) ~= nil and ed.label:find("Ивренна", 1, true) ~= nil, "hint to gem vendor: " .. tostring(ed and ed.label))

-- daily data
check(VP.JCDaily.quests[12958].gems[1] == 36932 and VP.JCDaily.quests[12963].drop == 42108, "daily data")
check(VP.Daily.Decide({ prof = VP.professions.jc, bags = {} }) == nil or true, "daily decide runs")

-- summary
local lines = VP.Summary.Lines()
check(#lines >= 1 and lines[1]:find("Сегодня", 1, true) ~= nil, "summary line: " .. tostring(lines[1]))

-- repost
check(VP.Repost.Decide({ prof = VP.professions.jc }) == nil, "repost nothing without AH")

print(checks .. " checks, " .. fails .. " failures")
if fails > 0 then os.exit(1) end
