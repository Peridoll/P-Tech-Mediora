from pathlib import Path
from lupa.lua54 import LuaRuntime

root = Path(__file__).resolve().parents[2]
source = (root / 'main/server/orders.lua').read_text(encoding='utf-8-sig')

for scenario in ('success', 'remove_failure', 'add_failure', 'capacity', 'empty'):
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.globals().scenario = scenario
    lua.execute('''
callbacks={}; completed=false; removed=0; restored=0
Config={AllowedJobs={ambulance=true},Economy={},Items={}}
LogisticsLockers={near=function()return true end}
function GetResourcePath()return '/test'end
function GetCurrentResourceName()return 'logistics'end
function CreateThread()end
function RegisterCommand()end
function Wait()end
lib={callback={register=function(n,f)callbacks[n]=f end}}
local player={PlayerData={citizenid='ems',job={name='ambulance'}}}
local stashId='mediora_order_8:ems'
local stash={id=stashId,owner='ems',items={
 {slot=1,name='bandage',count=2,weight=2,metadata={}},
 {slot=2,name='spray',count=1,weight=1,metadata={}},
}}
if scenario=='empty' then stash.items={} end
local playerInventory={id=1,items={},slots=50,weight=0,maxWeight=100}
exports={qbx_core={GetPlayer=function()return player end},ox_inventory={
 registerHook=function()end,
 Items=function()return {weight=1,stack=true}end,
 RegisterStash=function()end,
 GetInventory=function(_,id)if id==1 then return playerInventory end return stash end,
 CanCarryItem=function()return scenario~='capacity'end,
 RemoveItem=function(_,id,name,count)
  -- Across exports a copied stash table has owner + suffixed id but no metatable.
  -- ox resolves that as an unregistered stash; only its scalar id resolves the instance.
  if type(id)=='table' then return false,'invalid_inventory' end
  if id==stashId then
   if scenario=='remove_failure' and name=='spray' then return false,'not_enough_items'end
   for slot,item in pairs(stash.items)do if item.name==name then stash.items[slot]=nil;removed=removed+count;return true end end
   return false,'not_enough_items'
  end
  assert(id==1)
  playerInventory.items[name]=nil
  return true
 end,
 AddItem=function(_,id,name,count,metadata,slot)
  if type(id)=='table' then return false,'invalid_inventory'end
  if id==stashId then
   restored=restored+count;stash.items[slot]={slot=slot,name=name,count=count,metadata=metadata,weight=count};return true
  end
  assert(id==1)
  if scenario=='add_failure' and name=='spray' then return false,'inventory_full'end
  playerInventory.items[name]={name=name,count=count};return true
 end,
}}
json={decode=function()return {{name='bandage',count=2},{name='spray',count=1}}end}
MySQL={ready=function(f)startup=f end,
 query={await=function(q)
  if q:find('SELECT id, items',1,true)then return {{id=8,items='saved'}}end
  return {}
 end},
 scalar={await=function()return 'bigint'end},
 single={await=function()return {items='saved',status='handed_over',hospital_id='pillbox'}end},
 update={await=function()return 1 end},
 transaction={await=function()completed=true;return true end},
}
''')
    lua.execute(source)
    lua.execute('''
startup()
local result=callbacks['ptech_mediora_logistics:orders:receiveAll'](1)
if scenario=='success' then
 assert(result.ok and completed and removed==3)
 assert(exports.ox_inventory:GetInventory(1).items.bandage.count==2)
 assert(exports.ox_inventory:GetInventory(1).items.spray.count==1)
 local again=callbacks['ptech_mediora_logistics:orders:receiveAll'](1)
 assert(again.ok and removed==3,'repeated pickup cannot grant twice')
elseif scenario=='empty' then assert(result.ok and not completed and removed==0)
elseif scenario=='capacity' then assert(not result.ok and removed==0 and not completed)
else
 assert(not result.ok and not completed)
 local items=exports.ox_inventory:GetInventory('mediora_order_8','ems').items
 assert(items[1].count==2 and items[2].count==1,'failed pickup must preserve the order contents')
 assert(next(exports.ox_inventory:GetInventory(1).items)==nil,'rollback must remove earlier grants')
 assert(restored>=2,'rollback must restore to the stash by id')
end
''')
    print('PASS:', scenario)
