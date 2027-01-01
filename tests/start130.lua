-- VibeAITools 0.13.0: mode "Начало", talent text format print/parse, apply order.
dofile("tests/mock.lua")
local checks = 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then print("FAIL: " .. tostring(msg)) end
end
MOCK.load()
local VP = VibeProf
local T = VP.Talents
VP.InitDB()

-- Warrior-like trees. tier, column, rank, maxRank, prereq
local trees = {
  { name = "Оружие", t = {} },
  { name = "Неистовство", t = {} },
  { name = "Защита", t = {
    { 1, 1, 0, 3 }, { 1, 2, 4, 5 }, { 1, 3, 2, 2 },
    { 2, 1, 1, 2 }, { 2, 2, 1, 3 }, { 2, 3, 1, 3 },
    { 3, 1, 0, 2 }, { 3, 2, 0, 3 }, { 3, 4, 4, 5 },
    { 4, 2, 0, 1 },
  } },
}
GetNumTalentTabs = function() return #trees end
GetActiveTalentGroup = function() return 1 end
GetTalentTabInfo = function(tab) return trees[tab].name end
GetNumTalents = function(tab) return #trees[tab].t end
GetTalentInfo = function(tab, i)
  local t = trees[tab].t[i]
  return "T" .. tab .. "_" .. i, "icon", t[1], t[2], t[3], t[4]
end
local unspent = 5
GetUnspentTalentPoints = function() return unspent end
local learned = {}
LearnTalent = function(tab, i)
  local t = trees[tab].t[i]
  t[3] = t[3] + 1
  unspent = unspent - 1
  learned[#learned + 1] = tab .. ":" .. t[1] .. ":" .. t[2]
end

local text = T.Format()
check(text == "Оружие\nНеистовство\nЗащита\n0 4 2 / 1 1 1 / 0 0 x 4 /", "format: " .. text:gsub("\n", " | "))

local plan, err = T.Parse("Защита\n0 5 2 / 1 1 1 / 0 0 x 4 / x 0 x /")
check(plan ~= nil, "parse ok: " .. tostring(err))
local ok, msg
ok, msg = T.Apply("Защита\n0 4 2 / 1 1 1 / 0 0 x 4 / x 1 /")
check(not ok and msg:find("предыдущих рядах", 1, true), "tier requirement: " .. tostring(msg))
local ok, msg = T.Apply("Защита\n0 5 2 / 1 2 1 / 1 0 x 4 /")
check(ok, "apply ok: " .. tostring(msg))
check(table.concat(learned, ",") == "3:1:2,3:2:2,3:3:1", "tier order: " .. table.concat(learned, ","))
check(unspent == 2, "spent 3 points: " .. unspent)

learned = {}
ok, msg = T.Apply("Защита\n0 4 2 / 1 1 1 / 0 0 x 4 /")
check(not ok and msg:find("снимать", 1, true), "cannot remove points: " .. tostring(msg))
ok, msg = T.Apply("Баланс\n1 1 1 /")
check(not ok and msg:find("Неизвестная ветка", 1, true), "unknown tree: " .. tostring(msg))
ok, msg = T.Apply("Защита\n0 5 2 / 1 2 1 / 1 0 3 4 /")
check(not ok, "number where no talent: " .. tostring(msg))
unspent = 0
ok, msg = T.Apply("Защита\n0 5 2 / 1 3 1 / 1 0 x 4 /")
check(not ok and msg:find("свободно", 1, true), "not enough points: " .. tostring(msg))

-- Start mode: LMB does nothing.
UI = VP.UI
UI.SelectTab("start")
VP.Refresh()
check(VP.decision and VP.decision.click == "start" and VP.decision.label == "Нажми правой кнопкой, чтобы открыть настройки", "start decision: " .. tostring(VP.decision and VP.decision.label))
print("start130: " .. checks .. " checks")
