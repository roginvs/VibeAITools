-- VibeProf - Store: owner of per-profession SavedVariables (spent, bulk).
-- db.spentByProf[profKey] and db.bulkByProf[profKey] hold the data.
-- db.spent / db.bulk are re-pointed to the current profession's tables after every
-- InitDB and tab change, so existing readers keep working unchanged.

local VP = _G.VibeProf
local ST = {}
VP.Store = ST

ST.OWNERS = {
  Core = { "schema", "capPercent", "prof", "button", "window", "hidden", "capMigrated200", "launcherShown041", "capHintShown", "sellAH", "sellFirst", "auction48h", "sellPriceMode", "autoBags", "autoBagsEvict", "evictDefault108", "sellFirstDefault109", "enchOwnGear", "enchOwnDefault110", "enchOwnApproved", "enchOwnDeclined", "sellKeep" },
  Modes = { "tab", "workMode", "optionsGeneral" },
  Planner = { "choices", "bank", "milestones", "shoppingSteps" },
  Recipes = { "recipes", "recipesUnknown", "recipesScanned" },
  Mail = { "mail", "mailMeta", "mailPending", "mailBuys", "mailBuysMigrated", "moneyMail", "mailScannedAt" },
  Store = { "spentByProf", "bulkByProf", "spent", "bulk" },
  Earn = { "earnLimit", "earnBatch", "earnMax", "earnRoundRobin1519", "earnStats", "earnStrategies" },
  Auction = { "ahPosted" },
  Enchant = { "enchBought", "enchJunk", "enchDEConfirmed", "enchDEOff", "enchBuyGreensOff", "enchDEBlueOff", "enchDEEpicOff" },
  Daily = { "jcDailyDone", "jcDailyReminded", "jcDailyOn", "jcDailyQuests", "cookDailyOn", "cookDailyQuests", "cookDailyDone", "jcNecklaceOn" },
  Debug = { "debug", "lastError" },
  Account = { "VibeAIToolsAccountDB.enchNeeds" },
}

for owner, fields in pairs(VP.settingOwners or {}) do ST.OWNERS[owner] = fields end

function ST.ProfKey()
  local db = VibeAIToolsDB
  local id = type(db) == "table" and db.tab or nil
  local m = id and VP.Modes and VP.Modes.byId[id] or nil
  if m and m.prof then return m.prof end
  return "jc"
end

local function migrate(db)
  if type(db.spentByProf) ~= "table" then db.spentByProf = {} end
  if type(db.bulkByProf) ~= "table" then db.bulkByProf = {} end
  -- 0.8.x/0.9.0 stored one spent/bulk for jewelcrafting.
  if not db.perProfMigrated then
    if type(db.spent) == "table" and db.spentByProf.jc == nil then db.spentByProf.jc = db.spent end
    if type(db.bulk) == "table" and db.bulkByProf.jc == nil then db.bulkByProf.jc = db.bulk end
    db.perProfMigrated = true
  end
end

function ST.Spent(key)
  local db = VibeAIToolsDB
  migrate(db)
  key = key or ST.ProfKey()
  if type(db.spentByProf[key]) ~= "table" then
    db.spentByProf[key] = { purchases = 0, training = 0, sales = 0, steps = {} }
  end
  return db.spentByProf[key]
end

function ST.Bulk(key)
  local db = VibeAIToolsDB
  migrate(db)
  key = key or ST.ProfKey()
  if type(db.bulkByProf[key]) ~= "table" then db.bulkByProf[key] = {} end
  return db.bulkByProf[key]
end

-- Point the legacy fields at the current profession.
function ST.Bind()
  local db = VibeAIToolsDB
  if type(db) ~= "table" then return end
  migrate(db)
  -- Adopt a legacy field that was replaced from outside (older code paths, tests).
  local prev = ST.boundKey
  if prev then
    if type(db.spent) == "table" and db.spent ~= db.spentByProf[prev] then db.spentByProf[prev] = db.spent end
    if type(db.bulk) == "table" and db.bulk ~= db.bulkByProf[prev] then db.bulkByProf[prev] = db.bulk end
  end
  local key = ST.ProfKey()
  db.spent = ST.Spent(key)
  db.bulk = ST.Bulk(key)
  ST.boundKey = key
end

function ST.ResetSpent(key)
  local db = VP.InitDB()
  db.spentByProf[key or ST.ProfKey()] = { purchases = 0, training = 0, sales = 0, steps = {} }
  db.spent = db.spentByProf[key or ST.ProfKey()]
  ST.Bind()
end
