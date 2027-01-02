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

-- Talent box: text stays after Apply, button follows the text.
unspent = 4
UI = VP.UI
UI.CreateWindow()
local S = VP.Start
local f = UI.window
S.talentsShown = true
local panel = S.BuildTalents(f)
S.FillTalents()
check(panel.scroll.edit:GetText() == T.Format(), "open writes current talents")
check(panel.applyOn == false and panel.status:GetText():find("такие, как сейчас", 1, true), "same text disables apply: " .. tostring(panel.status:GetText()))
local function protLine(bump)
  local t = trees[3].t
  return string.format("Защита\n%d %d %d / %d %d %d / %d %d x %d /",
    t[1][3], t[2][3], t[3][3], t[4][3], t[5][3], t[6][3], t[7][3], t[8][3] + (bump or 0), t[9][3])
end
local rank = trees[3].t[8][3]
local kept = protLine(1)
panel.scroll.edit:SetText(kept)
panel.scroll.edit:GetScript("OnTextChanged")(panel.scroll.edit)
check(panel.applyOn == true, "edited valid text enables apply: " .. tostring(panel.status:GetText()) .. " kind " .. tostring(panel.talentKind))
S.ApplyTalents()
check(panel.scroll.edit:GetText() == kept, "apply keeps pasted text")
check(trees[3].t[8][3] == rank + 1, "apply learned the new point")
panel.scroll.edit:SetText("Защита\nнет")
panel.scroll.edit:GetScript("OnTextChanged")(panel.scroll.edit)
check(panel.applyOn == false and panel.status:GetText():find("Текст неправильный", 1, true), "bad text: " .. tostring(panel.status:GetText()))
panel.scroll.edit:SetText("Защита\n0 4 2 / 1 1 1 / 0 0 x 4 /")
panel.scroll.edit:GetScript("OnTextChanged")(panel.scroll.edit)
check(panel.applyOn == false and panel.status:GetText():find("сбросить", 1, true), "lower rank needs reset: " .. tostring(panel.status:GetText()))
S.FillTalents()
check(panel.scroll.edit:GetText() == T.Format(), "refresh writes current again")
panel.scroll.edit:SetText(kept)
S.Layout(f)
check(panel.scroll.edit:GetText() == kept, "layout does not rewrite edited text")

-- Client accepted the click, rank arrives later. The box must stay.
local rankBefore = trees[3].t[8][3]
local delayed = true
local realLearn = LearnTalent
LearnTalent = function(tab, i)
  if delayed then return end
  realLearn(tab, i)
end
local line = protLine(1)
unspent = 3
panel.scroll.edit:SetText(line)
S.ApplyTalents()
check(S.talentPending == line, "async learn stays pending")
check(panel.scroll.edit:GetText() == line, "pending apply keeps text")
delayed = false
trees[3].t[8][3] = rankBefore + 1
unspent = unspent - 1
S.ContinueTalents()
check(trees[3].t[8][3] == rankBefore + 1, "continue sees the waiting point")
check(panel.scroll.edit:GetText() == line, "continue keeps text")
check(not S.talentPending, "pending cleared after the rank arrives")
LearnTalent = realLearn

-- Start mode: LMB does nothing.
UI = VP.UI
UI.SelectTab("start")
VP.Refresh()
check(VP.decision and VP.decision.click == "start" and VP.decision.label == "Нажми правой кнопкой, чтобы открыть настройки", "start decision: " .. tostring(VP.decision and VP.decision.label))
print("start130: " .. checks .. " checks")
