"""Pillbox-only order collection against actual orders.lua, with FiveM/DB mocks."""
from pathlib import Path
from lupa.lua54 import LuaRuntime
root=Path(__file__).resolve().parents[2]
lua=LuaRuntime(unpack_returned_tuples=True)
lua.execute('''
callbacks={};hooks={};updates={};registrations={};transactions=0;charges=0;position=0
Config={AllowedJobs={ambulance=true},Economy={orderPickupHospitalId='pillbox',maxTransactionItems=100},Procurement={interactDistance=2},Items={bandage={buyPrice=10,label='Bandage'}}}
local mt={__sub=function(a,b)return setmetatable({x=a.x-b.x},getmetatable(a))end,__len=function(a)return math.abs(a.x)end}
Config.Hospitals={{id='pillbox',label='Pillbox',coords=setmetatable({x=0},mt)},{id='paleto_bay',label='Paleto',coords=setmetatable({x=100},mt)}}
function GetPlayerPed()return 1 end
function GetEntityCoords()return setmetatable({x=position},mt)end
function GetCurrentResourceName()return 'ptech_mediora_logistics'end
function GetResourcePath()return '/test'end
function CreateThread()end
function RegisterCommand()end
function Wait()end
lib={callback={register=function(n,f)callbacks[n]=f end}}
local player={PlayerData={citizenid='ems',job={name='ambulance'},money={bank=100}}}
exports={qbx_core={GetPlayer=function()return player end,RemoveMoney=function()charges=charges+1;return true end},ox_inventory={
 Items=function()return {weight=1,stack=true}end,GetItemCount=function()return 0 end,
 registerHook=function(_,n,f)hooks[n]=f end,
 RegisterStash=function(_,id,label,slots,weight,owner,groups,coords)registrations[#registrations+1]={id=id,coords=coords}end,
 GetInventory=function()return {items={{name='bandage',count=2}}}end,
}}
json={encode=function()return '[]'end,decode=function()return {{name='bandage',count=2}}end}
MySQL={ready=function(f)startup=f end,
 scalar={await=function()return 1 end},
 query={await=function(q)
  if q:find('SELECT id, items',1,true)then return {{id=8,status='handed_over',hospitalId='pillbox',deliveryMethod='hospital',items='saved'}}end
  return {}
 end},
 single={await=function(q)
  if q:find('SELECT items, status',1,true)then return {items='saved',status='handed_over',hospital_id='pillbox'}end
  return nil
 end},
 update={await=function(q,p)updates[#updates+1]={q=q,p=p};return 1 end},
 transaction={await=function()transactions=transactions+1;return true end},
}
function invoke(name,...)return callbacks['ptech_mediora_logistics:orders:'..name](1,...)end
''')
lua.execute((root/'main/server/orders.lua').read_text(encoding='utf-8-sig'))
lua.execute('''
startup()
local migrated=false
for _,u in ipairs(updates)do
 if u.q:find('SET hospital_id = ?',1,true)then migrated=true;assert(u.p[1]=='pillbox');assert(u.q:find("'waiting', 'handed_over'",1,true))end
end
assert(migrated,'pending destinations must migrate without re-creating contents')
local catalog=invoke('catalog')
assert(catalog.ok and #catalog.hospitals==1 and catalog.hospitals[1].id=='pillbox')
assert(not invoke('place',{key='instant',cart={bandage=1},method='instant',hospitalId='pillbox',total=12}).ok)
assert(not invoke('place',{key='paleto',cart={bandage=1},method='hospital',hospitalId='paleto_bay',total=10}).ok)
assert(charges==0,'invalid destination/method cannot charge')
position=100
assert(not invoke('pickupList','paleto_bay').ok)
assert(not invoke('pickupList','pillbox').ok,'must physically be at Pillbox')
position=0
local list=invoke('pickupList','pillbox')
assert(list.ok and #list.orders==1)
assert(transactions==0,'a handed-over order must not create another stash item payload')
assert(registrations[1].id=='mediora_order_8' and registrations[1].coords.x==0)
assert(hooks.openInventory({inventoryId='mediora_order_8',source=1})~=false)
position=100
assert(hooks.openInventory({inventoryId='mediora_order_8',source=1})==false)
assert(not invoke('pickup',8,'paleto_bay').ok)
''')
print('PASS: one catalog destination, reject instant/other hospital before charging, location guards, existing stash preserved and registered at Pillbox')
