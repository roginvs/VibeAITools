dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end

MOCK.skills = { { name = "Ювелирное дело", rank = 150, max = 225 } }
MOCK.bags = { [0] = {} }
MOCK.load()
local VP = VibeProf
local A = VP.Auction
local prof = VP.professions.jc
local db = VP.InitDB()
check(db.capPercent == 200, "default cap is 200%")

-- Outlier-cheap latest Auctionator price, normal history samples.
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Мифриловый слиток"] = 20000 } }
AUCTIONATOR_MEAN_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = { ["Мифриловый слиток"] = { 99000, 102499, 119000, 125000, 20000 } } }
A.market = {}
local ref, source, n = A.Reference(prof, 3860)
check(ref == 102499, "median ignores one ultra-cheap sample: " .. tostring(ref))
check(source == "history", "source is history: " .. tostring(source))
check(n == 5, "sample count: " .. tostring(n))
local cap = A.Cap(prof, 3860)
check(cap == 102499 * 2, "cap 200% of median: " .. tostring(cap))
local text = A.ReferenceText(prof, 3860)
check(text and text:find("обычная цена", 1, true) and text:find("медиана по 5", 1, true), "tooltip text names median: " .. tostring(text))

-- Current scan market above a pulled-down median raises the reference.
A.market[3860] = { lots = {
  { unit = 1000, count = 1 },
  { unit = 120000, count = 10 },
  { unit = 130000, count = 10 },
  { unit = 140000, count = 10 },
} }
ref, source = A.Reference(prof, 3860)
check(ref == 120000 and source == "scan", "scan market beats cheap median: " .. tostring(ref) .. " " .. tostring(source))
text = A.ReferenceText(prof, 3860)
check(text and text:find("по текущему поиску", 1, true), "tooltip names scan source: " .. tostring(text))

-- A normal median stays if the scan is cheaper.
A.market[3860] = { lots = { { unit = 30000, count = 20 } } }
ref, source = A.Reference(prof, 3860)
check(ref == 102499 and source == "history", "higher median is kept: " .. tostring(ref) .. " " .. tostring(source))

-- No history: fall back to current Auctionator price.
AUCTIONATOR_MEAN_PRICE_DATABASE = nil
A.market = {}
ref, source = A.Reference(prof, 3860)
check(ref == 20000 and source == "current", "fallback to current price: " .. tostring(ref) .. " " .. tostring(source))

-- Saved high cap is not changed, and the hint is shown once.
db.capPercent = 1000
db.capHintShown = nil
VP.Refresh()
check(db.capPercent == 1000, "saved cap 1000 is kept")
check(db.capHintShown == true, "high cap hint marked shown")
local hint = VP.UI.hint and VP.UI.hint.text and VP.UI.hint.text:GetText()
check(type(hint) == "string" and hint:find("1000%", 1, true) and hint:find("200%", 1, true), "hint suggests 200%: " .. tostring(hint))
VP.UI.ShowHint("другое")
VP.Refresh()
check(VP.UI.hint.text:GetText() == "другое", "hint is one-time")

print(string.format("%d checks, %d failures", checks, fails))
if fails > 0 then os.exit(1) end
