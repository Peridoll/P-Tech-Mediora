from pathlib import Path
import unittest
from lupa.lua54 import LuaRuntime
ROOT=Path(__file__).resolve().parents[1]
if not (ROOT/'fxmanifest.lua').exists():ROOT=ROOT.parent

class MedicalBagStorageTest(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime()
        self.lua.execute('''
        jobs={};events={};hooks={};slots={};metadataWrites=0;weightWrites=0
        bagContents={ {name='pmediora_supplybox',count=2,metadata={deliveryId='kept'}}, {name='pmediora_tablet',count=1} }
        slots[5]={name='pmediora_medicalbag',count=1,metadata={container='saved-bag',size={24,30000},medicalBagVariant=3,imageurl='kept.png',weight=42}}
        characters={[1]='alpha',[2]='beta'};otherSlots={};containers={};reopens=0
        function TriggerClientEvent(name,source,slot)assert(name=='ptech_mediora_medical:reopenPersonalBag');reopens=reopens+1 end
        function CreateThread(fn)jobs[#jobs+1]=fn end
        function Wait()end
        function AddEventHandler(name,fn)events[name]=fn end
        function GetResourceState()return 'started'end
        function GetConvar(_,default)return default end
        function PerformHttpRequest(url,callback,method)callback(404,'',{})end
        exports={qbx_core={GetPlayer=function(_,source)
          if characters[source] then return {PlayerData={citizenid=characters[source]}}end
        end},ox_inventory={
          setContainerProperties=function(_,name,settings)assert(name=='pmediora_medicalbag');properties=settings end,
          registerHook=function(_,event,fn,options)hooks[event]=fn;return event end,
          removeHooks=function()end,
          GetInventory=function(_,id)return containers[id]end,
          GetSlot=function(_,source,slot)return (source==1 and slots or otherSlots)[slot]end,
          SetMetadata=function(_,source,slot,metadata)metadataWrites=metadataWrites+1;(source==1 and slots or otherSlots)[slot].metadata=metadata end,
          GetContainerFromSlot=function(_,source,slot)
            local id=(source==1 and slots or otherSlots)[slot].metadata.container
            containers[id]=containers[id] or {id=id,type='container',weight=0,items={}}
            return containers[id]
          end,
          SetMaxWeight=function(_,id,weight)assert(id=='mediora_personal_bag_alpha');assert(weight==1000000);weightWrites=weightWrites+1 end,
        }}
        function runJobs()while #jobs>0 do table.remove(jobs,1)()end end
        function openBag(id)return hooks.openInventory({source=1,slot=5,inventoryId=id or slots[5].metadata.container,inventoryType='container'})end
        ''')
        config='config.lua' if (ROOT/'config.lua').exists()else 'config/config.lua'
        self.lua.execute((ROOT/config).read_text(encoding='utf-8'))
        self.lua.execute((ROOT/'main/server/containers.lua').read_text(encoding='utf-8'))
        self.lua.execute('runJobs()')
    def test_one_tonne_and_only_medical_tools_or_logistics_boxes(self):
        self.lua.execute("assert(properties.slots==24 and properties.maxWeight==1000000);for name in pairs(Config.Wounds.Items)do assert(properties.whitelist[name])end;for _,name in ipairs({'pmediora_phoenixkit','pmediora_supplybox','pmediora_specialbox','pmediora_iv','pmediora_ivdrip'})do assert(properties.whitelist[name])end;for _,name in ipairs({'pmediora_tablet','pmediora_medicalbag','WEAPON_PISTOL','water','burger','pmediora_herb'})do assert(not properties.whitelist[name])end")
    def test_legacy_storage_is_preserved_and_open_retries_with_personal_storage(self):
        self.lua.execute("assert(openBag()==false);local m=slots[5].metadata;assert(m.size[1]==24 and m.size[2]==1000000);assert(m.container=='mediora_personal_bag_alpha' and m.medicalBagLegacyContainer=='saved-bag');assert(m.medicalBagVariant==3 and m.imageurl=='kept.png' and m.weight==0);assert(bagContents[1].metadata.deliveryId=='kept' and bagContents[2].name=='pmediora_tablet');assert(reopens==1 and weightWrites==0);assert(openBag()~=false);assert(weightWrites==1 and reopens==1)")
    def test_shared_metadata_and_transfer_cannot_open_original_owners_storage(self):
        self.lua.execute('''
        otherSlots[5]={name='pmediora_medicalbag',count=1,metadata=slots[5].metadata}
        MedicalBags.ensure(1,5);MedicalBags.ensure(2,5)
        assert(slots[5].metadata.container=='mediora_personal_bag_alpha')
        assert(otherSlots[5].metadata.container=='mediora_personal_bag_beta')
        containers.mediora_personal_bag_alpha.items[1]={name='pmediora_bandage',count=7}
        assert(next(containers.mediora_personal_bag_beta.items)==nil)
        otherSlots[5]=slots[5];slots[5]=nil
        assert(hooks.openInventory({source=2,slot=5,inventoryId='mediora_personal_bag_alpha'})==false)
        assert(otherSlots[5].metadata.container=='mediora_personal_bag_beta')
        assert(containers.mediora_personal_bag_alpha.items[1].count==7)
        -- 再ログイン・別キャラクターでも収納を共有しない。
        characters[2]='gamma';MedicalBags.ensure(2,5)
        assert(otherSlots[5].metadata.container=='mediora_personal_bag_gamma')
        characters[2]='beta';MedicalBags.ensure(2,5)
        assert(otherSlots[5].metadata.container=='mediora_personal_bag_beta')
        ''')
    def test_nonmedical_container_cannot_open_personal_bag_storage(self):
        self.lua.execute("slots[5].name='otherbag';assert(openBag('mediora_personal_bag_alpha')==false);assert(metadataWrites==0);characters[1]=nil;slots[5].name='pmediora_medicalbag';assert(openBag()==false)")
    def test_creation_assigns_separate_ids_without_mutating_shared_input(self):
        self.lua.execute('''
        local shared={container='cloned',medicalBagVariant=2}
        local a=hooks.createItem({inventoryId=1,metadata=shared})
        local b=hooks.createItem({inventoryId=2,metadata=shared})
        assert(a.container=='mediora_personal_bag_alpha' and b.container=='mediora_personal_bag_beta')
        assert(shared.container=='cloned' and a~=b and a~=shared)
        ''')
    def test_tool_counts_use_only_personal_storage_and_do_not_double_count_two_bags(self):
        self.lua.execute('''
        lib={callback={register=function()end}}
        exports.ox_inventory.GetInventoryItems=function(_,id)
          if id==1 then return slots elseif id==2 then return otherSlots end
          return containers[id] and containers[id].items
        end
        otherSlots[5]={name='pmediora_medicalbag',count=1,metadata=slots[5].metadata}
        slots[6]={name='pmediora_medicalbag',count=1,metadata=slots[5].metadata}
        MedicalBags.ensure(1,5);MedicalBags.ensure(2,5)
        containers.mediora_personal_bag_alpha.items[1]={name='pmediora_bandage',count=7}
        containers.mediora_personal_bag_beta.items[1]={name='pmediora_bandage',count=3}
        ''')
        self.lua.execute((ROOT/'main/server/inventory.lua').read_text(encoding='utf-8'))
        self.lua.execute('''
        assert(MedicalInventory.count(1,'pmediora_bandage')==7)
        assert(MedicalInventory.count(2,'pmediora_bandage')==3)
        -- 開き直し・再読込でも個人収納を維持。
        MedicalBags.ensure(1,5)
        assert(MedicalInventory.count(1,'pmediora_bandage')==7)
        ''')
    def test_custom_existing_slot_count_is_preserved(self):
        self.lua.execute("slots[5].metadata.size[1]=40;openBag();assert(slots[5].metadata.size[1]==40)")

