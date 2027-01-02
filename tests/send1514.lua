dofile("tests/mock.lua")
local now=100
GetTime=function()return now end
UnitName=function()return "Булкобаба" end
MOCK.load()
local VP=VibeProf
local A=VP.Account
local realm="-WoW Circle 3.3.5a x1"
local owl="Булкодевка"..realm
local other="Булкабаба"..realm
VibeAIToolsAccountDB={enchNeedsByChar={
 [owl]={needs={[22446]=5}},[other]={needs={[10940]=3}},
}}
MOCK.bags={[0]={slots=10,{id=22446,count=5},{id=10940,count=3}}}
MailFrame=MOCK.newRegion("frame","MailFrame")
local sends,attached=0,0
ClearSendMail=function()end
PickupContainerItem=function()end
ClickSendMailItemButton=function()attached=attached+1 end
SendMail=function()sends=sends+1 end
local stacks,to=A.ReservedStacks()
assert(#stacks==1,"one recipient's materials per letter")
local d=A.SendDecision()
local msg=A.SendToOwl(d.stacks,d.to)
assert(sends==0 and msg:find("Подтверди",1,true),"first click confirms")
msg=A.SendToOwl(d.stacks,d.to)
assert(sends==1 and A.SendPending() and not msg:find("Отправлено",1,true),"request is not success")
A.SendToOwl(d.stacks,d.to)
assert(sends==1,"repeat click cannot send twice before server reply")
assert(A.SendDecision().click=="wait","UI waits for server")
local failure="Достигнуто максимально допустимое количество уникальных адресатов письма."
MOCK.fire("UI_ERROR_MESSAGE",failure)
assert(not A.SendPending() and A.sendError==failure,"recipient-limit failure preserved")
assert(A.SendDecision().label:find("не отправлено",1,true),"UI shows actual failure")
assert(VibeAIToolsAccountDB.enchNeedsByChar[d.to].needs[stacks[1].id]==stacks[1].count,"failure does not consume needs")
MOCK.fire("MAIL_FAILED")
assert(A.sendError==failure,"generic failure event keeps detailed reason")
MOCK.fire("MAIL_SHOW")
d=A.SendDecision()
A.SendToOwl(d.stacks,d.to);A.SendToOwl(d.stacks,d.to)
assert(sends==2 and A.SendPending(),"retry requires a new manual confirmation")
MOCK.fire("MAIL_SEND_SUCCESS")
assert(not A.SendPending() and not A.sendError,"success only after server event")
assert(VibeAIToolsAccountDB.enchNeedsByChar[d.to].needs[stacks[1].id]==0,"confirmed delivery reduces recipient's needs")
local nextLetter=A.SendDecision()
assert(nextLetter and nextLetter.to~=d.to,"another recipient gets a separate letter")
A.SendToOwl(nextLetter.stacks,nextLetter.to);A.SendToOwl(nextLetter.stacks,nextLetter.to)
now=116
assert(not A.SendPending() and A.sendError:find("не подтвердил",1,true),"timeout is not false success")
assert(sends==3,"no automatic retry after timeout")
print("OK: mail confirmation, server success/failure, recipient isolation and no duplicate send")
