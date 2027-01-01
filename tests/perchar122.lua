-- VibeProf 0.12.2: per-character state; alternating logins of three characters
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end

local JC = { { name = "Ювелирное дело", rank = 300, max = 375 } }
local ENCH = { { name = "Наложение чар", rank = 200, max = 375 } }
local NONE = { { name = "Кулинария", rank = 100, max = 150 } }

-- Saved data of each character (VibeAIToolsDB is SavedVariablesPerCharacter).
local chars = {
  warrior = { db = { tab = "ench", workMode = "level", choices = { jc = { a = "w" } }, bank = { items = { [1] = 1 } } }, skills = JC },
  druid = { db = { tab = "ench", workMode = "level", choices = { ench = { b = "d" } } }, skills = ENCH },
  paladin = { db = { tab = "jc", workMode = "level" }, skills = NONE },
}
VibeAIToolsAccountDB = { enchNeedsByChar = {} }

local function login(name)
  local c = chars[name]
  VibeAIToolsDB = c.db
  MOCK.skills = c.skills
  MOCK.load()
  MOCK.fire("PLAYER_ENTERING_WORLD")
  return VibeProf
end

local VP = login("warrior")
check(VP.Modes.Current() == "jc", "warrior with ench tab falls back to jc, got " .. tostring(VP.Modes.Current()))
check(chars.warrior.db.tab == "jc", "warrior saved tab corrected")
check(chars.warrior.db.workMode == "level", "warrior workMode level")
VP.Modes.Set("earn")
check(chars.warrior.db.tab == "earn", "warrior chose earn")

VP = login("druid")
check(VP.Modes.Current() == "ench", "druid keeps ench, got " .. tostring(VP.Modes.Current()))
VP.Modes.Set("ench")

VP = login("paladin")
check(VP.Modes.Current() == "earn", "paladin without professions falls back to earn, got " .. tostring(VP.Modes.Current()))

VP = login("warrior")
check(VP.Modes.Current() == "earn", "warrior keeps own earn choice, got " .. tostring(VP.Modes.Current()))
check(chars.warrior.db.choices.jc and chars.warrior.db.choices.jc.a == "w", "warrior choices intact")
check(chars.druid.db.choices.ench and chars.druid.db.choices.ench.b == "d", "druid choices intact")
check(chars.druid.db.choices.jc == nil or chars.druid.db.choices.jc.a == nil, "druid has no warrior choices")

VP = login("druid")
check(VP.Modes.Current() == "ench", "druid still ench after warrior earn, got " .. tostring(VP.Modes.Current()))

-- Skills not loaded yet: do not change the saved tab.
chars.paladin.db.tab = "jc"
VibeAIToolsDB = chars.paladin.db
MOCK.skills = {}
MOCK.load()
VibeProf.Modes.Current()
check(chars.paladin.db.tab == "jc", "empty skill list leaves tab untouched")

-- Account table holds no tab/mode.
check(VibeAIToolsAccountDB.tab == nil and VibeAIToolsAccountDB.workMode == nil, "account db has no tab")

if fails == 0 then print("OK perchar122: " .. checks) end
