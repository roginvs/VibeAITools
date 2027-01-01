dofile("tests/mock.lua")
local fails, checks = 0, 0
local function check(c, m) checks = checks + 1; if not c then fails = fails + 1; print("FAIL " .. m) end end
local player = "Булкобаба"
UnitName = function() return player end
MOCK.skills = { { name = "Ювелирное дело", rank = 300, max = 375 }, { name = "Наложение чар", rank = 20, max = 75 } }
-- 10940 Странная пыль: needed by enchanting 2-90
MOCK.bags = { [0] = { { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 10940, count = 1 }, { id = 34054, count = 5 } } }
MOCK.load()
local VP = VibeProf
VibeAIToolsAccountDB = {}

local function soldDust()
  local n = 0
  for _, s in ipairs(VP.Earn.EnchantingStacks()) do if s.id == 10940 then n = n + s.count end end
  return n
end

-- (a) same character: own enchanting needs are reserved in earn mode
VP.Modes.Set("ench")
VP.Refresh()
local own = VP.Account.OwnNeed(10940)
print("dbg", VP.plan.enchMode, VP.plan.learned, VP.plan.skill, VP.plan.state, VP.Modes.Current(), VP.plan.bags[10940], VP.Enchant.Build().bags[10940]); for k,v in pairs(VibeAIToolsAccountDB.enchNeedsByChar or {}) do print("rec", k); for i,n in pairs(v.needs) do print(" need", i, n) end end
check(own > 0, "own need recorded for warrior: " .. tostring(own))
VP.Modes.Set("earn")
VP.Refresh()
check(VP.Account.OwnNeed(10940) == own, "own need kept on earn tab")
local sold = soldDust()
check(sold <= 100 - own, "earn sells only surplus dust: sold " .. sold .. " own need " .. own)
check(sold > 0 or own >= 100, "surplus above own need is still sold")

-- (b) never mail to yourself
SendMail = function() end
MailFrame = MOCK.newRegion("frame", "MailFrame")
MailFrame:Show()
check(VP.Account.SendDecision() == nil, "no send-to-self at mailbox")
local msg = VP.Account.SendToOwl({}, VP.Account.Me())
check(tostring(msg):find("этому же персонажу", 1, true) ~= nil, "send refuses self: " .. tostring(msg))

-- other character needs: recorded under its own key, warrior keeps them and can send
player = "Булкабаба"
VP.Modes.Set("ench")
VP.Refresh()
local palNeed = VP.Account.OwnNeed(10940)
player = "Булкобаба"
VP.Modes.Set("earn")
VP.Refresh()
local total = 0
for _, s in ipairs(VP.Earn.EnchantingStacks()) do if s.id == 10940 then total = total + s.count end end
check(total <= math.max(0, 100 - own - palNeed), "other enchanter reserved too: sold " .. total)
local stacks, who = VP.Account.ReservedStacks()
check(who and who:find("Булкабаба", 1, true) ~= nil, "recipient is the other enchanter: " .. tostring(who))
local sd = VP.Account.SendDecision()
check(sd and sd.label:find("Булкабаба", 1, true) ~= nil and not sd.label:find("сове", 1, true), "send label names recipient: " .. tostring(sd and sd.label))
MailFrame:Hide()

-- (c) JC bag organizer never moves enchanting items
local items = VP.Bags.Items(VP.professions.jc)
check(not items[10940] and not items[6218] and not items[38682] and not items[22463], "ench items excluded from JC bag moves")
check(items[20815] ~= nil, "JC kit still organized")

-- (e) spending goes to the profession of the bought item
VP.Modes.Set("jc")
local enchBefore = VP.Store.Spent("ench").purchases
local jcBefore = VP.Store.Spent("jc").purchases
VP.Spend.AuctionConfirmed(1000, VP.Spend.ProfForItem(10940))
VP.Spend.AuctionConfirmed(2000, VP.Spend.ProfForItem(2840))
check(VP.Store.Spent("ench").purchases == enchBefore + 1000, "dust purchase -> ench")
check(VP.Store.Spent("jc").purchases == jcBefore + 2000, "bar purchase -> jc")
check(VP.Spend.ProfForItem(38682) == "ench", "vellum -> ench")

-- (d) disenchant keeps enchanting rods
local ench = VP.professions.ench
check(VP.Enchant.KeepFromDisenchant(6218) == true, "rod kept from disenchant")
for id in pairs(VP.professions.jc.crafted or {}) do
  check(VP.Enchant.KeepFromDisenchant(id) == true, "jc crafted kept " .. id)
  break
end
check(VP.Enchant.KeepFromDisenchant(123456) == false, "unrelated item not kept")

print(checks .. " checks, " .. fails .. " failures")
if fails > 0 then os.exit(1) end
