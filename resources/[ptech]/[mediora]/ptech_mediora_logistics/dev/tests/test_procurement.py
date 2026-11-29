import sys
from pathlib import Path
from lupa.lua54 import LuaRuntime
base=Path(__file__).resolve().parents[3]
lua=LuaRuntime(unpack_returned_tuples=True)
lua.execute(r'''
callbacks, handlers, hooks, threads = {}, {}, {}, {}
local vec = {}
vec.__sub=function(a,b) return vector3(a.x-b.x,a.y-b.y,a.z-b.z) end
vec.__len=function(a) return math.sqrt(a.x*a.x+a.y*a.y+a.z*a.z) end
function vector3(x,y,z) return setmetatable({x=x,y=y,z=z},vec) end
clock=10000
function GetGameTimer() return clock end
function GetPlayerPed(source) return source end
positions={}
function GetEntityCoords(ped) return positions[ped] or vector3(0,0,0) end
function GetEntityHeading() return 0 end
vehicles={}
function GetVehiclePedIsIn(ped) return vehicles[ped] or 0 end
function SetEntityCoords(ped,x,y,z) positions[ped]=vector3(x,y,z) end
function GetPlayerIdentifierByType(source) return 'license:'..source end
function GetHashKey(s) return s end
function GetResourcePath() return 'mock' end
function GetCurrentResourceName() return 'ptech_mediora_logistics' end
function GetPlayers() return {} end
function CreateThread(fn) threads[#threads+1]=fn end
function Wait() end
function TriggerClientEvent() end
function TriggerEvent(name,...) if handlers[name] then return handlers[name](...) end end
function RegisterNetEvent(name, fn) handlers[name]=fn end
function AddEventHandler(name,fn) handlers[name]=fn end
function RegisterCommand(name,fn) handlers[name]=fn end
kvps={}
function SetResourceKvp(k,v) kvps[k]=v end
function DeleteResourceKvp(k) kvps[k]=nil end
function GetResourceKvpString(k) return kvps[k] end
function GetResourceKvpInt(k) return kvps[k] or 0 end
function SetResourceKvpInt(k,v) kvps[k]=v end
local jsonValues={}
json={encode=function(t) jsonValues[#jsonValues+1]=t;return tostring(#jsonValues) end,
decode=function(k) return jsonValues[tonumber(k)] end}
players={ [1]={PlayerData={citizenid='alpha',job={name='ambulance',grade={level=7},onduty=true},money={bank=10000000,cash=10000000}}},
[2]={PlayerData={citizenid='beta',job={name='ambulance',grade={level=0},onduty=true},money={bank=10000000,cash=10000000}}} }
inventories={ [1]={items={},weight=0,maxWeight=1000000,slots=100},[2]={items={},weight=0,maxWeight=1000000,slots=100} }
definitions={ pmediora_tablet={weight=1}, tool={weight=1,stack=true}, pmediora_supplybox={weight=500,stack=true} }
stashes={}; grants=0; failAdd=false
local ox={}
function ox:Items(id) return definitions[id] end
function ox:GetItemCount(source,id) if id=='pmediora_tablet' then return 1 end;return 0 end
function ox:GetInventory(source,owner) if type(source)=='table' then return source end;return inventories[source] or (owner and stashes[owner..':'..source]) end
function ox:GetInventoryItems(source) return inventories[source].items end
function ox:GetSlot(source,slot) return inventories[source].items[slot] end
function ox:CanCarryItem() return true end
function ox:AddItem(source,id,count,metadata,requestedSlot)
  if failPlayerAddAt and type(source)=='number' then playerAddCalls=playerAddCalls+1;if playerAddCalls==failPlayerAddAt then return false,'inventory_full' end end
  if failPlayerAdd and type(source)=='number' then return false, 'inventory_full' end
  if failAdd then return false, 'inventory_full' end
  local inventory=type(source)=='table' and source or inventories[source];local slot=requestedSlot or (#inventory.items+1)
  inventory.items[slot]={slot=slot,name=id,count=count,metadata=metadata}; grants=grants+1
  return true
end
function ox:RemoveItem(source,id,count,metadata,slot)
  local inv=type(source)=='table' and source or inventories[source]
  for key,item in pairs(inv.items) do
    if item.name==id and (not slot or slot==key) and item.count>=count then item.count=item.count-count;if item.count==0 then inv.items[key]=nil end;return true end
  end
  return false
end
function ox:SetMetadata(source,slot,metadata) inventories[source].items[slot].metadata=metadata end
function ox:registerHook(name,fn) hooks[name]=fn end
function ox:RegisterStash() end
local qbx={}
function qbx:GetPlayer(source) return players[source] end
function qbx:GetQBPlayers() return players end
function qbx:RemoveMoney(source,account,amount) local m=players[source].PlayerData.money;if m[account]<amount then return false end;m[account]=m[account]-amount;return true end
function qbx:AddMoney(source,account,amount) local m=players[source].PlayerData.money;m[account]=m[account]+amount;return true end
function qbx:Save() end
exports=setmetatable({ox_inventory=ox,qbx_core=qbx,ptech_mediora_core={canManageLogisticsLockers=function(_,source) return source==1 end}},{__call=function(_,name,fn) handlers[name]=fn end})
lib={callback={register=function(name,fn) callbacks[name]=fn end}}
points,days,claims,orders={},{},{},{}
local db={}
function db.query(sql,args)
  if sql:find('CREATE TABLE') or sql:find('ALTER TABLE') then return {} end
  if sql:find('FROM mediora_logistics_points') then local r={};for _,p in pairs(points) do if p.deleted~=1 then r[#r+1]=p end end;return r end
  if sql:find('FROM mediora_logistics_claims') then local r={};for _,v in pairs(claims) do if v.day==args[1] and v.citizenid==args[2] then r[#r+1]={point_id=v.point_id} end end;return r end
  if sql:find('FROM mediora_logistics_orders') then
    local r={}
    for _,o in ipairs(orders) do
      local match=not args or o.citizenid==args[1]
      if sql:find("status = 'refund_due'") then match=match and o.status=='refund_due' end
      if sql:find("status IN %('paying', 'refunding'%)") then match=o.status=='paying' or o.status=='refunding' end
      if sql:find("status IN %('waiting', 'handed_over'%)") then match=match and (o.status=='waiting' or o.status=='handed_over') end
      if match then r[#r+1]={id=o.id,citizenid=o.citizenid,items=o.items,status=o.status,total=o.total,account=o.account,hospitalId=o.hospital_id,deliveryMethod=o.delivery_method} end
    end
    return r
  end
  error('query '..sql)
end
function db.scalar(sql,args)
  if sql:find('information_schema') then return 0 end
  if sql:find('SELECT weight FROM mediora_logistics_points') then return points[args[1]].weight end
  if sql:find('FROM mediora_logistics_days') then return days[args[1]] end
  if sql:find('FROM mediora_logistics_claims') then local v=claims[table.concat(args,':')];return v and v.status end
  if sql:find('SELECT money FROM players') then for _,p in pairs(players) do if p.PlayerData.citizenid==args[1] then return json.encode(p.PlayerData.money) end end end
  error('scalar '..sql)
end
function db.single(sql,args)
  if sql:find('request_key') then for _,o in ipairs(orders) do if o.citizenid==args[1] and o.request_key==args[2] then return o end end;return nil end
  if sql:find('FROM mediora_logistics_orders') then local o=orders[args[1]];return o and (not args[2] or o.citizenid==args[2]) and o or nil end
  error('single '..sql)
end
function db.insert(sql,args)
  local _,placeholders=sql:gsub('%?','')
  assert(placeholders==#args,'SQL placeholder/parameter count mismatch: '..sql)
  if sql:find('INTO mediora_logistics_points') then
    local id=args[1];if not points[id] then points[id]={id=id,label=args[2],grade=args[3],x=args[4],y=args[5],z=args[6],heading=args[7],deleted=0,weight=args[8] or 100} end;return 1
  end
  if sql:find('INTO mediora_logistics_days') then days[args[1]]=days[args[1]] or args[2];return 1 end
  if sql:find('INTO mediora_logistics_orders') then
    local id=#orders+1;orders[id]={id=id,citizenid=args[1],request_key=args[2],items=args[3],total=args[4],account=args[5],expires_at=args[6],hospital_id=args[7],delivery_method=args[8],status='paying'};return id
  end
  error('insert '..sql)
end
function db.update(sql,args)
  if sql:find('SET weight = GREATEST') then
    local p=points[args[4]]
    if p.deleted==0 and (not p.last_discovered_day or p.last_discovered_day<args[3]) then p.weight=math.max(args[1],p.weight-args[2]);p.last_discovered_day=args[3];return 1 end
    return 0
  end
  if sql:find('INSERT IGNORE INTO mediora_logistics_claims') then
    local k=table.concat(args,':');if claims[k] then return 0 end
    claims[k]={day=args[1],citizenid=args[2],point_id=args[3],status='granting'};return 1
  end
  if sql:find('DELETE FROM mediora_logistics_claims') then claims[table.concat(args,':')]=nil;return 1 end
  if sql:find('UPDATE mediora_logistics_claims') then claims[table.concat(args,':')].status='claimed';return 1 end
  if sql:find('SET status = %?') then local o=orders[args[2]];if o and o.status==args[3] then o.status=args[1];return 1 end;return 0 end
  if sql:find("SET status = 'delivery_review'") then orders[args[1]].status='delivery_review';return 1 end
  if sql:find('mediora_logistics_orders') then return 0 end
  if sql:find('SET deleted = 1') then points[args[1]].deleted=1;return 1 end
  if sql:find('SET label =') then points[args[3]].label=args[1];points[args[3]].grade=args[2];return 1 end
  error('update '..sql)
end
function db.transaction(statements)
  if statements[1].query:find("SET status = 'direct_done'") then
    for _,statement in ipairs(statements) do orders[statement.values[1]].status='direct_done' end
    return true
  end
  local inv,update=statements[1].values,statements[2].values
  stashes[inv[1]..':'..inv[2]]={items=json.decode(inv[3])}
  orders[update[1]].status='handed_over';return true
end
MySQL={ready=function(fn) fn() end}
for name,fn in pairs(db) do MySQL[name]={await=fn} end
function LoadResourceFile() return "['tool']={label='Tool', buyPrice=10000,sellPrice=1000}" end
''')
for path in ['config.lua','install/ox_inventory/items.lua','main/server/hospitals.lua','main/server/points.lua','main/server/server.lua','main/server/orders.lua','main/server/lockers.lua']:
    lua.execute((base/'ptech_mediora_logistics'/path).read_text(encoding='utf-8-sig'))
lua.execute(r'''
local state=callbacks['ptech_mediora_logistics:points:state']
local begin=callbacks['ptech_mediora_logistics:points:begin']
local collect=callbacks['ptech_mediora_logistics:server:collect']
local edit=callbacks['ptech_mediora_logistics:points:edit']
local originalChances={}
for grade,profile in pairs(Config.Procurement.gradeProfiles) do originalChances[grade]=profile.rarityChance;profile.rarityChance={C=100} end
local a,b=state(1,false),state(2,false)
assert(#a.points==19 and #a.points==#b.points,'daily quota/candidate shortage')
local selected={};for _,p in ipairs(a.points) do selected[p.id]=true end
for _,p in ipairs(b.points) do assert(selected[p.id],'daily shared') end
assert(state(1,true).debug and not state(2,true).debug,'manager access')
assert(not edit(2,{action='create',label='forbidden',grade=1}).ok,'unauthorized edit')
local point=a.points[1];positions[1]=point.coords;positions[2]=point.coords
assert(not collect(1,point.id).ok,'requires begin')
assert(begin(1,point.id).ok)
assert(not collect(1,point.id).ok,'duration enforced')
clock=clock+5000
assert(begin(1,point.id).ok);clock=clock+5000
Config.BoxContents={{item='tool',weight=1}}
local bank=players[1].PlayerData.money.bank
assert(collect(1,point.id).ok,'ranked collection')
assert(#state(1,false).points==18 and #state(2,false).points==19,'individual claimed')
assert(not begin(1,point.id).ok,'one claim per day')
local snapshot=json.encode(LogisticsPoints.active);LogisticsPoints.day=nil
assert(#state(1,false).points==18,'restart retains daily selection and claims')
assert(begin(2,point.id).ok);clock=clock+5000;assert(collect(2,point.id).ok,'other player still collects')
local slot=inventories[1].items[1]
assert(slot.metadata.characterId=='alpha' and slot.metadata.rank==nil,'rank concealed and character ownership')
for _,hospital in ipairs(Config.Hospitals) do assert(slot.metadata.description:find(hospital.label,1,true),'new box lists all destinations') end
local parcel
for k,v in pairs(kvps) do if type(v)=='string' then local q=json.decode(v);if type(q)=='table' and q[1] and q[1].kind=='ranked' then parcel=q[1];break end end end
local value=0;for _,e in ipairs(parcel.contents) do value=value+10000*e.count end
assert(parcel.baseValue==100000 and value==130000,'C value and opening value')
source=2;handlers['ptech_mediora_logistics:server:openDeliveryBox'](1)
assert(inventories[2].items[1].name=='tool' and inventories[2].items[1].count==13,'ranked box opening')
local count=callbacks['ptech_mediora_logistics:server:getDeliverableCount']
positions[1]=Config.Hospitals[2].coords
assert(count(1,Config.Hospitals[2].id)==1,'any hospital accepts ranked box')
local rate=callbacks['ptech_mediora_logistics:server:getHospitalMultiplier'](1,Config.Hospitals[2].id)
assert(rate>=0.75 and rate<=3)
source=1;handlers['ptech_mediora_logistics:server:deliver'](Config.Hospitals[2].id,1)
assert(count(1,Config.Hospitals[2].id)==0,'box consumed')
assert(players[1].PlayerData.money.cash==10000000+math.floor(100000*rate),'rank value payout')
players[1].PlayerData.citizenid='alpha-alt'
assert(#state(1,false).points==19,'separate character claims')
players[1].PlayerData.citizenid='alpha'
print('PASS daily shared / shortage / personal claims / character isolation / permissions / duration / box rank / value / sale')

local place=callbacks['ptech_mediora_logistics:orders:place']
local receive=callbacks['ptech_mediora_logistics:orders:receiveAll']
local catalog=callbacks['ptech_mediora_logistics:orders:catalog']
local lockerSave=callbacks['ptech_mediora_logistics:lockers:save']
assert(not lockerSave(2,'place').ok,'nonadmin placement denied')
positions[1]=vector3(10,20,30)
assert(lockerSave(1,'place').ok,'admin placement')
local originalBank=players[1].PlayerData.money.bank
local order=place(1,{key='hospital-1',cart={tool=2},total=20000,method='hospital',hospitalId='pillbox'})
assert(order.ok and orders[order.id].account=='bank' and orders[order.id].expires_at==0,'bank and no expiry')
assert(orders[order.id].status=='handed_over' and stashes['alpha:mediora_order_'..order.id],'internal storage')
assert(players[1].PlayerData.money.bank==originalBank-20000,'bank charged')
assert(place(1,{key='hospital-1',cart={tool=2},total=20000,method='hospital',hospitalId='pillbox'}).ok)
assert(players[1].PlayerData.money.bank==originalBank-20000,'idempotent payment')
players[1].PlayerData.job.onduty=false
assert(receive(1).ok and orders[order.id].status=='direct_done','off duty receive')
local grantCount=grants
assert(receive(1).ok and grants==grantCount,'no duplicate receipt')
positions[1]=Config.Hospitals[2].coords
assert(not receive(1).ok,'location enforced')
positions[2]=vector3(10,20,30)
assert(receive(2).ok and grants==grantCount,'other character cannot receive alpha orders')
assert(not place(1,{key='wrong-price',cart={tool=1},total=9999,hospitalId='pillbox'}).ok)
assert(not place(1,{key='instant',cart={tool=1},total=12000,method='instant'}).ok)
local large=place(1,{key='over-100',cart={tool=150},total=1500000})
assert(large.ok,'more than 100 items accepted')
players[1].PlayerData.money.bank=5000000000
local huge=place(1,{key='over-int-total',cart={tool=300000},total=3000000000})
assert(huge.ok and orders[huge.id].total==3000000000,'BIGINT total accepted')
assert(#stashes['alpha:mediora_order_'..huge.id].items==1,'stackable bulk does not allocate per-item slots')
assert(not place(1,{key='fraction',cart={tool=1.5},total=15000}).ok,'fractional count rejected')
assert(not place(1,{key='infinite',cart={tool=math.huge},total=1}).ok,'infinite count rejected')
assert(catalog(1).ok)
for i=1,55 do assert(place(1,{key='many-'..i,cart={tool=1},total=10000,hospitalId='pillbox'}).ok) end
positions[1]=vector3(10,20,30)
failPlayerAdd=true
local failure=receive(1)
assert(not failure.ok and orders[#orders].status=='handed_over','failed transfer keeps order')
local stored=stashes['alpha:mediora_order_'..orders[#orders].id]
assert(next(stored.items),'failed transfer restores source stash')
failPlayerAdd=false
local function toolCount()
 local n=0;for _,item in pairs(inventories[1].items) do if item.name=='tool' then n=n+item.count end end;return n
end
local beforeFailure=toolCount()
failPlayerAddAt=2;playerAddCalls=0
assert(not receive(1).ok,'second transfer failure reported')
assert(toolCount()==beforeFailure,'partial transfer rollback preserves prior inventory')
failPlayerAddAt=nil
local originalMax=inventories[1].maxWeight
inventories[1].maxWeight=0
assert(not receive(1).ok and orders[#orders].status=='handed_over','capacity failure keeps all orders')
inventories[1].maxWeight=originalMax
assert(receive(1).ok and orders[#orders].status=='direct_done','receive more than 50 orders')
local beforeRetry=grants
assert(receive(1).ok and grants==beforeRetry,'bulk receipt idempotent')
assert(not handlers['ptech_mediora_logistics:server:craftItem'] and not handlers['ptech_mediora_logistics:server:craftDailySpecial'],'craft handlers removed')
assert(callbacks['ptech_mediora_logistics:lockers:stash'](1).owner=='alpha','private locker owner')
assert(hooks.openInventory({source=1,inventoryId='mediora_personal_locker:alpha'})~=false,'own locker allowed')
assert(hooks.openInventory({source=2,inventoryId='mediora_personal_locker:alpha'})==false,'other owner locker denied')
assert(lockerSave(1,'remove').ok and not receive(1).ok,'removed locker denies receipt')
assert(lockerSave(1,'place').ok,'locker restored')
print('PASS bank / expiry / bulk receive / private ownership / capacity / duplicate / admin placement / craft removal')
''')

lua.execute(r'''
local state=callbacks['ptech_mediora_logistics:points:state']
local discover=callbacks['ptech_mediora_logistics:points:discover']
local point=state(2,false).points[1]
positions[1]=point.coords;positions[2]=point.coords
players[1].PlayerData.job.onduty=true
assert(points[point.id].weight==100)
assert(discover(1,{point.id}).ok and points[point.id].weight==80,'first discovery -20')
assert(discover(1,{point.id}).ok and points[point.id].weight==80,'repeat discovery no deduction')
assert(discover(2,{point.id}).ok and points[point.id].weight==80,'shared once per day')
positions[1]=vector3(999999,999999,999999)
local another=state(1,false).points[2]
assert(#discover(1,{another.id}).accepted==0 and points[another.id].weight==100,'server validates distance')
players[1].PlayerData.job.onduty=false
positions[1]=another.coords
assert(not discover(1,{another.id}).ok,'off duty discovery denied')
players[1].PlayerData.job.onduty=true
-- UTC08:00 = JST17:00。16:59:59と17:00:00で回収日が変わる。
local realTime=os.time
-- ホストのタイムゾーンに依存しない固定Unix値: 2030-01-01 08:00:00 UTC。
local boundary=1893484800
os.time=function() return boundary-1 end
local before=state(1,false).day
os.time=function() return boundary end
local after=state(1,false).day
assert(before=='2029-12-31' and after=='2030-01-01','JST17 reset')
assert(points[point.id].weight==80,'weight persists across days')
positions[1]=point.coords
assert(discover(1,{point.id}).ok and points[point.id].weight==60,'new day discovery deduction')
LogisticsPoints.day=nil
assert(state(1,false).day==after and points[point.id].weight==60,'restart retains day and weight')
-- デバッグ参照は発見減算を起こさない。
local weight=points[another.id].weight
state(1,true)
assert(points[another.id].weight==weight,'debug does not discover')
-- ランクEの設定値が実際の箱へ反映され、開封価値も1.3倍になる。
for _,profile in pairs(Config.Procurement.gradeProfiles) do profile.rarityChance={E=100} end
positions[1]=another.coords
assert(callbacks['ptech_mediora_logistics:points:begin'](1,another.id).ok)
clock=clock+5000
assert(callbacks['ptech_mediora_logistics:server:collect'](1,another.id).ok)
local foundE=false
for _,raw in pairs(kvps) do
 if type(raw)=='string' then local q=json.decode(raw);local parcel=q and q[1]
  if parcel and parcel.rank=='E' then
   local value=0;for _,item in ipairs(parcel.contents) do value=value+10000*item.count end
   assert(parcel.baseValue==200000 and value==260000);foundE=true
  end
 end
end
assert(foundE,'E box emitted')
-- 同難易度内の実際の日次抽選を反復し、低重みの候補が選ばれにくいことを確認。
LogisticsPoints.points={}
Config.Procurement.dailyCounts={[1]=1}
for i=1,5 do
 local id='weighted_'..i
 local p={id=id,label=id,grade=1,coords=vector3(0,0,0),heading=0,weight=i==1 and 1 or 100}
 LogisticsPoints.points[id]=p;points[id]={id=id,weight=p.weight,deleted=0}
end
math.randomseed(42)
local rare=0
for i=1,1000 do
 os.time=function() return boundary+i*86400 end
 local result=state(1,false)
 assert(#result.points==1,'quota without duplicates')
 if result.points[1].id=='weighted_1' then rare=rare+1 end
end
assert(rare<20,'weighted selection distribution')
-- 下限まで減らしても抽選対象から消えない。
positions[1]=vector3(0,0,0)
local selected=state(1,false).points[1].id
points[selected].weight=5;LogisticsPoints.points[selected].weight=5
assert(discover(1,{selected}).ok and points[selected].weight==1,'weight floor')
os.time=realTime
print('PASS discovery once/shared/day/distance/duty / JST17 boundary / persistence / rank E / weighted sampling / floor')
''')

lua.execute(r'''
-- 前の統計試験で作った候補を、DB読込に使う完全な行へ戻す。
local isolated={}
for id,p in pairs(points) do if id:match('^weighted_') then isolated[id]=p end end
points=isolated
for id,p in pairs(points) do
 p.x,p.y,p.z=p.x or 0,p.y or 0,p.z or 0
 p.label,p.grade,p.heading=p.label or id,p.grade or 1,p.heading or 0
end
local list=callbacks['ptech_mediora_logistics:points:manageList']
local edit=callbacks['ptech_mediora_logistics:points:edit']
local teleport=callbacks['ptech_mediora_logistics:points:teleport']
assert(not list(2).ok and not teleport(2,'weighted_1').ok,'ordinary member denied')
positions[1]=vector3(123,456,79)
assert(edit(1,{action='create',label='New point',grade=3}).ok,'new point saved')
local created
for id,p in pairs(points) do if p.label=='New point' then created=id end end
assert(created and points[created].x==123 and points[created].y==456 and points[created].z==78,'server position saved')
assert(points[created].grade==3 and points[created].weight==100,'new point initial values')
assert(LogisticsPoints.points[created] and #list(1).points==6,'new point immediately listed')
assert(edit(1,{action='delete',id=created}).ok,'test new point removed')
local current=list(1)
assert(current.ok and #current.points==5,'all registered points listed independent of active selection')
for i=2,#current.points do assert(current.points[i-1].label<=current.points[i].label,'name order') end
positions[1]=vector3(999999,999999,999999)
assert(edit(1,{id='weighted_1',action='update',label='Renamed point',grade=4}).ok,'remote setting change')
assert(points.weighted_1.label=='Renamed point' and points.weighted_1.grade==4,'DB changed')
assert(not edit(1,{id='weighted_1',action='update',label='Invalid',grade=9}).ok,'grade bounds')
local moved=teleport(1,'weighted_1')
assert(moved.ok and positions[1].x==0 and positions[1].y==0 and positions[1].z==1,'server registered destination')
vehicles[1]=42
positions[1]=vector3(100,100,100)
assert(not teleport(1,'weighted_1').ok and positions[1].x==100,'vehicle occupant not moved')
vehicles[1]=nil
assert(not teleport(1,{}).ok and not teleport(1,'missing').ok,'invalid or stale target denied')
players[1].PlayerData.job.grade.level=5
assert(not list(1).ok and not edit(1,{id='weighted_1',action='delete'}).ok,'manager rank rechecked')
players[1].PlayerData.job.grade.level=6
assert(list(1).ok,'deputy allowed')
assert(edit(1,{id='weighted_1',action='delete'}).ok,'remote deletion')
assert(points.weighted_1.deleted==1 and #list(1).points==4,'deleted point excluded')
assert(not teleport(1,'weighted_1').ok and not edit(1,{id='weighted_1',action='delete'}).ok,'stale menu cannot act')
print('PASS point menu / name sorting / manager permissions / remote update and delete / registered teleport / vehicle guard / stale target')
''')

lua.execute(r'''
local collect=callbacks['ptech_mediora_logistics:server:collect']
local definition=definitions.pmediora_supplybox
definitions.pmediora_supplybox=nil
local missing=collect(1,'weighted_2')
assert(not missing.ok and missing.error:find('未登録'),'unregistered box explicit error')
definitions.pmediora_supplybox=definition
LogisticsPoints.day=nil;days={}
local state=callbacks['ptech_mediora_logistics:points:state']
local point=state(1,false).points[1]
assert(point,'test active point')
positions[1]=point.coords
assert(callbacks['ptech_mediora_logistics:points:begin'](1,point.id).ok)
clock=clock+5000;failAdd=true
local failed=collect(1,point.id)
assert(not failed.ok and failed.error:find('スロット'),'inventory failure reason propagated')
assert(#state(1,false).points==1,'failed grant does not consume daily claim')
failAdd=false
assert(callbacks['ptech_mediora_logistics:points:begin'](1,point.id).ok)
clock=clock+5000
assert(collect(1,point.id).ok,'retry after failure grants box')
assert(#state(1,false).points==0,'successful retry consumes claim once')
print('PASS unregistered box / inventory error / claim released / successful retry')
''')

lua.execute(r'''
local edit=callbacks['ptech_mediora_logistics:hospitals:edit']
local state=callbacks['ptech_mediora_logistics:hospitals:state']
local trade=callbacks['ptech_mediora_logistics:server:getTradeCatalog']
local rate=callbacks['ptech_mediora_logistics:server:getHospitalMultiplier']
players[1].PlayerData.job.onduty=true
positions[1]=vector3(121,222,30)
assert(not edit(2,{action='create',label='Denied',canSellTools=true}).ok,'nonadmin cannot create supply menu')
assert(edit(1,{action='create',label='Supply test',canSellTools=false}).ok,'supply menu created')
local id
for _,point in ipairs(state(1).points) do if point.label=='Supply test' then id=point.id end end
assert(id,'new point immediately visible')
local firstRate=rate(1,id)
assert(type(firstRate)=='number' and firstRate>=0.75 and firstRate<=3,'new point has multiplier')
inventories[1].items={{slot=1,name='tool',count=5,metadata={}}}
local cash=players[1].PlayerData.money.cash
source=1
handlers['ptech_mediora_logistics:server:tradeItem'](id,'sell','tool',1)
assert(players[1].PlayerData.money.cash==cash and inventories[1].items[1].count==5,'tool sell disabled on server')
assert(#trade(1,id,'sell')==0,'disabled sell catalog hidden')
assert(edit(1,{action='update',id=id,label='Renamed supply',canSellTools=true}).ok)
assert(rate(1,id)==firstRate,'permission/name update preserves multiplier')
assert(#trade(1,id,'sell')>0 and #trade(1,id,'buy')==0,'new point sells tools without enabling purchase')
handlers['ptech_mediora_logistics:server:tradeItem'](id,'sell','tool',1)
assert(players[1].PlayerData.money.cash==cash+1000 and inventories[1].items[1].count==4,'tool sold at enabled point')
assert(edit(1,{action='update',id=id,label='Renamed supply',canSellTools=false}).ok)
-- 道具売却OFFのメニューでもランク箱は売却できる。
local candidate={id='supply_menu_collection',label='test',grade=1,coords=positions[1],heading=0,weight=100}
LogisticsPoints.points[candidate.id]=candidate;LogisticsPoints.active[candidate.id]=true
points[candidate.id]={id=candidate.id,label='test',grade=1,x=121,y=222,z=30,heading=0,weight=100,deleted=0}
assert(callbacks['ptech_mediora_logistics:points:begin'](1,candidate.id).ok)
clock=clock+5000
assert(callbacks['ptech_mediora_logistics:server:collect'](1,candidate.id).ok)
assert(callbacks['ptech_mediora_logistics:server:getDeliverableCount'](1,id)==1)
local before=players[1].PlayerData.money.cash
handlers['ptech_mediora_logistics:server:deliver'](id,1)
assert(players[1].PlayerData.money.cash==before+math.floor(200000*firstRate),'supply sale uses per-point multiplier with tool sell OFF')
assert(edit(1,{action='delete',id=id}).ok)
assert(not rate(1,id) and #trade(1,id,'sell')==0,'deleted point denies service')
assert(LogisticsHospitals.byId[id] and LogisticsHospitals.byId[id].deleted,'archive retained for old box metadata')
assert(not edit(1,{action='update',id=id,label='stale',canSellTools=true}).ok,'stale edit denied')
-- 物資メニューの削除が、別管理のロッカー通販を止めない。
assert(edit(1,{action='delete',id='pillbox'}).ok)
assert(callbacks['ptech_mediora_logistics:orders:catalog'](1).ok,'locker shop independent of menu deletion')
assert(callbacks['ptech_mediora_logistics:orders:place'](1,{key='after-menu-removal',cart={tool=1},total=10000}).ok,'order storage independent of menu deletion')
print('PASS supply menu create/delete / admin gate / tool sell ON-OFF / supply sale unchanged / rate stable / locker independence')
''')
lua.execute((base/'ptech_mediora_logistics/main/server/hospitals.lua').read_text(encoding='utf-8-sig'))
lua.execute(r'''
assert(LogisticsHospitals.byId.pillbox.deleted,'removed seed stays removed after reload')
local active=callbacks['ptech_mediora_logistics:hospitals:state'](1).points
for _,point in ipairs(active) do assert(point.label~='Renamed supply','deleted added point stays removed') end
print('PASS supply menu persisted deletion/reload')
''')

lua.execute(r'''
GetPlayers=function() return {'1'} end
inventories[1].items={
 {slot=1,name='pmediora_supplybox',count=1,metadata={boxKind='ranked',characterId='alpha',stackKey='v2:description-test',description='old'}},
 {slot=2,name='pmediora_specialbox',count=1,metadata={boxKind='special',description='legacy destination'}},
}
handlers['QBCore:Server:OnPlayerLoaded']({PlayerData={source=1}})
local first=inventories[1].items[1].metadata
assert(first.description:find('売却先:',1,true) and first.stackKey=='v2:description-test','existing box description refreshed without changing queue key')
local edit=callbacks['ptech_mediora_logistics:hospitals:edit']
assert(edit(1,{action='create',label='Description destination',canSellTools=false}).ok)
local id
for _,point in ipairs(Config.Hospitals) do if point.label=='Description destination' then id=point.id end end
assert(inventories[1].items[1].metadata.description:find('Description destination',1,true),'new destination updates existing box')
assert(edit(1,{action='update',id=id,label='Renamed destination',canSellTools=false}).ok)
local description=inventories[1].items[1].metadata.description
assert(description:find('Renamed destination',1,true) and not description:find('Description destination',1,true),'rename updates description')
assert(edit(1,{action='delete',id=id}).ok)
assert(not inventories[1].items[1].metadata.description:find('Renamed destination',1,true),'deleted destination removed')
assert(inventories[1].items[1].metadata.characterId=='alpha' and inventories[1].items[1].metadata.rank==nil,'owner preserved and rank hidden')
assert(inventories[1].items[2].metadata.description=='legacy destination','legacy destination unchanged')
print('PASS box destination descriptions / existing boxes / point rename-delete / owner and hidden rank')
''')
