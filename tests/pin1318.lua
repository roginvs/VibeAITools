-- VibeAITools 0.13.18: minimap pin through HBD; sold-out vendor formulas.
dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(c, m) checks = checks + 1; if not c then fails = fails + 1; print("FAIL " .. m) end end

Minimap = MOCK.newRegion("frame", "Minimap")
MOCK.skills = { { name = "Наложение чар", rank = 110, max = 150 } }
MOCK.bags = { [0] = { slots = 16, { id = 6339, count = 1 } } }
MOCK.money = 100000
MOCK.load()
local VP = VibeProf
local N, EN = VP.NPCMap, VP.Enchant
VP.Modes.Set("ench")
VP.InitDB().enchDEOff = true

local text = N.Apply("Главное: купи у Дальрии: формула x1")
check(text:find("Ясеневый лес 35.1, 52.1", 1, true) ~= nil, "coordinates remain without a library")
check(not (N.miniPin and N.miniPin:IsShown()), "no minimap pin without a library")
N.Clear()

local registered = {}
local adds = 0
local px, py = 5000, 5000
local HBD = {}
function HBD:GetWorldCoordinatesFromZone(x, y, map) return 1699 - 5766 * x, 4672 - 3843 * y, 1 end
function HBD:GetPlayerWorldPosition() return px, py, 1 end
local Pins = {}
function Pins:AddMinimapIconMap(ref, icon, map, x, y)
  adds = adds + 1
  registered[icon] = { map = map, x = x, y = y }
  icon:Show()
end
function Pins:RemoveMinimapIcon(ref, icon) registered[icon] = nil; icon:Hide() end
QuestieCompat = { HBD = HBD, HBDPins = Pins }

N.Apply("Главное: купи у Дальрии: формула x1")
local pin = N.miniPin
check(pin and registered[pin] and registered[pin].map == 1440, "pin registered with Questie HBD")
check(pin and registered[pin] and math.abs(registered[pin].x - 0.351) < 0.0001, "fixed target coordinate")
px, py = px + 100, py + 100
N.UpdateMiniPin()
check(adds == 1 and registered[pin] and math.abs(registered[pin].x - 0.351) < 0.0001, "target stays fixed when player moves")
px, py = HBD:GetWorldCoordinatesFromZone(0.351, 0.521, 1440)
N.UpdateMiniPin()
check(N.Target() == nil and registered[pin] == nil and not pin:IsShown(), "arrival within 5 yards removes pin")
px, py = 5000, 5000
N.Apply("что-то другое")
N.Apply("Главное: купи у Дальрии: формула x1")
check(registered[N.miniPin] ~= nil, "pin returns for new hint")
N.Apply("что-то другое")
check(registered[N.miniPin] == nil, "hint change removes pin")

MerchantFrame = MOCK.newRegion("frame", "MerchantFrame")
MerchantFrame:Show()
local stock = { { id = 11039, price = 500, available = 0 }, { id = 11101, price = 700, available = -1 } }
function GetMerchantNumItems() return #stock end
function GetMerchantItemLink(i) local x = stock[i]; return x and ("|Hitem:" .. x.id .. ":0:0:0:0:0:0:0|h[x]|h") end
function GetMerchantItemInfo(i) local x = stock[i]; if x then return "f" .. x.id, "tex", x.price, 1, x.available, 1, 1, nil end end
local bought = {}
function BuyMerchantItem(i) bought[#bought + 1] = stock[i].id end
local function decide() return EN.Decide(EN.Build()) end

local d = decide()
check(d.click == "enchformulabuy" and d.formula == 11101, "sold-out formula skipped, unlimited bought: " .. tostring(d.label))
EN.Perform(d)
MOCK.fire("UI_ERROR_MESSAGE", "Этого предмета нет в наличии.")
d = decide()
check(d.click ~= "enchformulabuy", "error marks formula sold out: " .. tostring(d.label))
local sp = EN.Build()
local st = EN.CacheTooltip(sp, d)
check(sp.spell ~= 13419 and tostring(st.formulaNote):find("формула 11039 распродана", 1, true) ~= nil, "sold-out formula falls back and leaves tooltip note: " .. tostring(d.label) .. " / " .. tostring(st.formulaNote))
check(#bought == 1, "no repeated purchase attempt")

MOCK.fire("MERCHANT_SHOW")
stock[1].available = 1
d = decide()
check(d.click == "enchformulabuy" and d.formula == 11039, "new merchant visit allows purchase again: " .. tostring(d.label))

print(string.format("pin1318: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
