"""Execute real Core Lua with a SQLite-backed MySQL adapter and mocked FiveM/Qbox APIs.
SQL dialect adaptation and API mocks do not replace live MySQL/FiveM testing.
"""
import re
import sqlite3
import uuid
import json
from datetime import datetime,timezone
import unittest
from pathlib import Path
from lupa.lua54 import LuaRuntime

ROOT = Path(__file__).resolve().parents[2]
RADIO = ROOT.parents[2] / "nova-radio"

class CoreTests(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime(unpack_returned_tuples=True)
        self.db=sqlite3.connect(':memory:',isolation_level=None)
        self.db.row_factory=sqlite3.Row
        self.db.create_function('UNIX_TIMESTAMP',1,lambda s:int(datetime.fromisoformat(s).replace(tzinfo=timezone.utc).timestamp()))
        self.db.create_function('UUID',0,lambda:str(uuid.uuid4()))
        self.db.create_function('LEAST',2,min);self.db.create_function('GREATEST',2,max)
        schema=(ROOT/'install/schema.sql').read_text(encoding='utf-8-sig')
        schema=re.sub(r'--[^\n]*','',schema)
        for statement in schema.split(';'):
            if not statement.strip():continue
            statement=re.sub(r'\) ENGINE=.*',')',statement,flags=re.S)
            auto='AUTO_INCREMENT' in statement
            statement=re.sub(r'`id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT','`id` INTEGER PRIMARY KEY AUTOINCREMENT',statement)
            if auto:statement=re.sub(r'\s*PRIMARY KEY \(`id`\),?','',statement)
            statement=re.sub(r'(?m)^[ \t]*KEY `[^`]+` \([^\n]*\),?','',statement)
            statement=re.sub(r'UNIQUE KEY `[^`]+`','UNIQUE',statement)
            statement=re.sub(r',\s*\)',')',statement)
            self.db.execute(statement)
        self.db.execute('CREATE TABLE okokbanking_societies(society TEXT,value INTEGER)')
        self.db.execute("INSERT INTO okokbanking_societies VALUES('ambulance',100000000)")
        self.fail_sql=None
        self.lua.globals().pyquery=self.query
        self.lua.globals().pyinsert=self.insert
        self.lua.globals().pyupdate=self.update
        self.lua.globals().pyscalar=self.scalar
        self.lua.globals().pytransaction=self.transaction
        self.lua.globals().pyencode=lambda value:json.dumps(self.native(value),ensure_ascii=False)
        self.lua.globals().pydecode=lambda value:self.lua.table_from(json.loads(value),recursive=True)
        self.lua.globals().pyschema=lambda *_:(ROOT/'install/schema.sql').read_text(encoding='utf-8-sig')
        self.lua.execute('''
now=2000000000;os.time=function()return now end
callbacks={};events={};commands={};api={};threads={};kvp={};bank=0;creditFails=false;itemCount=1;coreReady=nil
function GetCurrentResourceName()return 'ptech_mediora_core' end
function GetInvokingResource()return 'test_work' end
function GetResourceState()return 'started' end
function GetGameTimer()return now*1000 end
function GetPlayers()return {} end
function GetPlayerName(id)return 'Player'..id end
function LoadResourceFile(...)return pyschema(...) end
function TriggerClientEvent()end
function SetTimeout()end
function Wait()end
function CreateThread(f)threads[#threads+1]=f end
function AddEventHandler(n,f)events[n]=f end
function RegisterCommand(n,f)commands[n]=f end
function GetResourceKvpString(k)return kvp[k]end
function SetResourceKvp(k,v)kvp[k]=v end
Citizen={Await=function()error('unexpected wait')end};promise={new=function()error('unexpected lock contention')end}
lib={callback={register=function(n,f)callbacks[n]=f end}}
json={encode=pyencode,decode=pydecode}
players={}
for i=1,3 do
 players[i]={PlayerData={source=i,citizenid='c'..i,charinfo={firstname='Member',lastname=tostring(i)},job={name='ambulance',onduty=true,grade={level=i==2 and 6 or 0}}},Functions={AddMoney=function(_,amount)if creditFails then return false end;bank=bank+amount;return true end}}
end
exports=setmetatable({qbx_core={},ox_inventory={},ptech_mediora_core={}},{__call=function(_,n,f)api[n]=f;exports.ptech_mediora_core[n]=function(_,...)return f(...)end end})
function exports.qbx_core:GetPlayer(id)return players[id]end
function exports.qbx_core:GetPlayerByCitizenId(cid)for _,p in pairs(players)do if p.PlayerData.citizenid==cid then return p end end end
function exports.qbx_core:GetOfflinePlayer(cid)return self:GetPlayerByCitizenId(cid)end
function exports.ox_inventory:GetItemCount()return itemCount end
MySQL={query={await=pyquery},single={await=function(q,p)local r=pyquery(q,p);return r[1]end},scalar={await=pyscalar},insert={await=pyinsert},update={await=pyupdate},transaction={await=pytransaction},ready=function(f)coreReady=f end}
''')
        for f in ['config/config.lua','config/operations.lua','main/server/server.lua','main/server/operations.lua']:
            self.lua.execute((ROOT/f).read_text(encoding='utf-8-sig'))
        self.lua.execute("Config.Operations.bonusRecipients='active'")
        self.lua.globals().coreReady()
        self.assertTrue(self.lua.globals().MedioraCoreServer.ready())

    def native(self,value):
        if hasattr(value,'items'):
            keys=list(value.keys())
            if all(isinstance(k,int) for k in keys) and sorted(keys)==list(range(1,len(keys)+1)):
                return [self.native(value[i]) for i in range(1,len(keys)+1)]
            return {k:self.native(v) for k,v in value.items()}
        return value
    def params(self,p):
        return [p[i] for i in range(1,len(p)+1)] if p is not None else []
    def sql(self,q):
        if self.fail_sql and self.fail_sql in q:raise RuntimeError('injected database error')
        q=re.sub(r'FROM_UNIXTIME\(\?\)',"datetime(?,'unixepoch')",q,flags=re.I)
        q=q.replace('ON DUPLICATE KEY UPDATE','ON CONFLICT DO UPDATE SET')
        q=re.sub(r'VALUES\((\w+)\)',r'excluded.\1',q)
        return q
    def query(self,q,p=None):
        rows=self.db.execute(self.sql(q),self.params(p)).fetchall()
        return self.lua.table_from([self.lua.table_from(dict(r)) for r in rows])
    def scalar(self,q,p=None):
        if 'information_schema' in q:return 1
        row=self.db.execute(self.sql(q),self.params(p)).fetchone();return row[0] if row else None
    def insert(self,q,p=None):return self.db.execute(self.sql(q),self.params(p)).lastrowid
    def update(self,q,p=None):return self.db.execute(self.sql(q),self.params(p)).rowcount
    def transaction(self,queries):
        self.db.execute('BEGIN')
        try:
            for i in range(1,len(queries)+1):
                entry=queries[i];self.db.execute(self.sql(entry['query']),self.params(entry['values']))
            self.db.execute('COMMIT');return True
        except Exception:
            self.db.execute('ROLLBACK');return False
    def call(self,route,req=None,src=1):
        return self.lua.globals().callbacks['ptech_mediora_core:'+route](src,self.lua.table_from(req or {}))
    def expense(self,**extra):
        data=dict(category='incident',scale='special_large',body='救護対応',occurredAt=1999999000,amount=1)
        data.update(extra);result=self.call('tabletExpenseSave',data);self.assertTrue(result.ok);return int(result.id)
    def approve(self,id):
        result=self.call('tabletExpenseAction',dict(id=id,revision=1,action='approve'),2);self.assertTrue(result.ok)
    def row(self,table,id):return dict(self.db.execute('SELECT * FROM '+table+' WHERE id=?',[id]).fetchone())
    def test_access_and_authoritative_amount(self):
        id=self.expense();self.assertEqual(self.row('ptech_mediora_core_expenses',id)['amount'],6000000)
        self.lua.execute('itemCount=0');self.assertFalse(self.call('tabletExpenses').ok)
        self.lua.execute("itemCount=1;players[1].PlayerData.job.name='police'")
        self.assertFalse(self.call('tabletExpenses').ok)
    def test_incident_scale_selection_and_validation(self):
        for key, scale in self.lua.globals().Config.Operations.scales.items():
            id=self.expense(scale=key, amount=1)
            row=self.row('ptech_mediora_core_expenses',id)
            self.assertEqual((row['scale'],row['title'],row['amount'],row['metric'],row['crime']),
                             (key,scale.label,scale.amount,'incident_'+key,''))
        for invalid in ('unknown', '', 1, False):
            result=self.call('tabletExpenseSave',dict(category='incident',scale=invalid,body='救護',occurredAt=1999999000))
            self.assertFalse(result.ok)
        self.assertFalse(self.call('tabletExpenseSave',dict(category='incident',crime='casino',body='救護',occurredAt=1999999000)).ok)

    def test_review_requires_other_authorized_member(self):
        id=self.expense()
        self.assertFalse(self.call('tabletExpenseAction',dict(id=id,revision=1,action='approve'),3).ok)
        self.lua.execute('players[1].PlayerData.job.grade.level=7')
        self.assertFalse(self.call('tabletExpenseAction',dict(id=id,revision=1,action='approve')).ok)
        self.approve(id)
        self.assertFalse(self.call('tabletExpenseAction',dict(id=id,revision=1,action='approve'),2).ok)
        self.assertEqual(self.db.execute('SELECT COUNT(*) FROM ptech_mediora_core_activity_log').fetchone()[0],1)
        self.assertEqual(self.db.execute("SELECT mp_balance FROM ptech_mediora_core_accounts WHERE citizenid='c1'").fetchone()[0],240)
    def test_return_resubmit_withdraw_and_revision(self):
        id=self.expense()
        self.assertFalse(self.call('tabletExpenseAction',dict(id=id,revision=1,action='return',reason=''),2).ok)
        self.assertTrue(self.call('tabletExpenseAction',dict(id=id,revision=1,action='return',reason='追記'),2).ok)
        saved=self.call('tabletExpenseSave',dict(id=id,revision=2,category='vehicle',workKind='maintenance',vehicle='EMS01',title='修理',body='修理立替',occurredAt=1999999000,amount=150000))
        self.assertTrue(saved.ok)
        self.assertEqual(self.row('ptech_mediora_core_expenses',id)['state'],'pending')
        self.assertTrue(self.call('tabletExpenseAction',dict(id=id,revision=3,action='withdraw')).ok)
        self.assertFalse(self.call('tabletExpenseAction',dict(id=id,revision=4,action='approve'),2).ok)
    def test_payment_once_and_insufficient_funds_retry(self):
        id=self.expense();self.approve(id)
        self.db.execute('UPDATE okokbanking_societies SET value=0')
        self.assertFalse(self.call('tabletReceive',dict(kind='expense',id=id)).ok)
        self.assertEqual(self.row('ptech_mediora_core_expenses',id)['state'],'approved')
        self.db.execute('UPDATE okokbanking_societies SET value=6000000')
        self.assertFalse(self.call('tabletReceive',dict(kind='expense',id=id),3).ok)
        self.assertTrue(self.call('tabletReceive',dict(kind='expense',id=id)).ok)
        self.assertEqual(self.lua.globals().bank,6000000)
        self.assertFalse(self.call('tabletReceive',dict(kind='expense',id=id)).ok)
        self.assertEqual(self.lua.globals().bank,6000000)
        self.assertEqual(self.db.execute('SELECT value FROM okokbanking_societies').fetchone()[0],0)
    def test_unknown_credit_result_stays_blocked(self):
        id=self.expense();self.approve(id);self.lua.execute('creditFails=true')
        self.assertFalse(self.call('tabletReceive',dict(kind='expense',id=id)).ok)
        self.assertEqual(self.row('ptech_mediora_core_expenses',id)['state'],'paying')
        self.lua.execute('creditFails=false')
        self.assertFalse(self.call('tabletReceive',dict(kind='expense',id=id)).ok)
        self.assertEqual(self.lua.globals().bank,0)
    def test_credit_succeeds_but_settlement_fails_never_recredits(self):
        id=self.expense();self.approve(id);self.fail_sql="SET state='paid'"
        self.assertFalse(self.call('tabletReceive',dict(kind='expense',id=id)).ok)
        self.assertEqual(self.lua.globals().bank,6000000)
        self.fail_sql=None
        self.assertFalse(self.call('tabletReceive',dict(kind='expense',id=id)).ok)
        self.assertEqual(self.lua.globals().bank,6000000)
    def test_duty_boundary_and_failed_save_retry(self):
        self.lua.execute("events['QBCore:Server:SetDuty'](1,true);now=now+599;MedioraCoreServer.flushDuty()")
        self.assertEqual(self.db.execute("SELECT mp_balance FROM ptech_mediora_core_accounts WHERE citizenid='c1'").fetchone()[0],0)
        self.fail_sql='INSERT INTO ptech_mediora_core_duty_log'
        self.lua.execute('now=now+1;MedioraCoreServer.flushDuty()')
        self.assertEqual(self.db.execute("SELECT duty_seconds FROM ptech_mediora_core_accounts WHERE citizenid='c1'").fetchone()[0],599)
        self.fail_sql=None;self.lua.execute('MedioraCoreServer.flushDuty()')
        row=self.db.execute("SELECT duty_seconds,mp_balance FROM ptech_mediora_core_accounts WHERE citizenid='c1'").fetchone();self.assertEqual(tuple(row),(600,1))
        self.lua.execute("now=now+30;events['QBCore:Server:OnPlayerUnload'](1);now=now+100;MedioraCoreServer.flushDuty()")
        self.assertEqual(self.db.execute("SELECT duty_seconds FROM ptech_mediora_core_accounts WHERE citizenid='c1'").fetchone()[0],630)
    def test_work_overlap_and_clinical_activity(self):
        self.db.execute("INSERT INTO ptech_mediora_core_duty_log(citizenid,job,started_at,ended_at,seconds) VALUES('c1','ambulance',100,200,100)")
        result=self.call('tabletWork',dict(startAt=150,endAt=250));self.assertTrue(result.ok);self.assertEqual(result.rows[1].seconds,50)
        self.assertTrue(self.lua.globals().api.RecordWork(1,'treatment',1,'治療','c1'))
        self.assertEqual(self.db.execute("SELECT mp_balance FROM ptech_mediora_core_accounts WHERE citizenid='c1'").fetchone()[0],2)
    def test_bonus_rounding_confirmation_overlap_and_carry(self):
        for cid in ('c1','c3'):
            self.db.execute('INSERT INTO ptech_mediora_core_duty_log(citizenid,job,started_at,ended_at,seconds) VALUES(?,?,?,?,?)',(cid,'ambulance',1000,1600,600))
        req=dict(startAt=1000,endAt=1600,fixed=10,pool=1)
        self.assertFalse(self.call('tabletBonusPreview',req).ok)
        preview=self.call('tabletBonusPreview',req,2);self.assertTrue(preview.ok);self.assertEqual(preview.total,21)
        self.assertEqual((preview.rows[1].amount,preview.rows[2].amount),(11,10))
        req['fingerprint']=preview.fingerprint;self.assertTrue(self.call('tabletBonusConfirm',req,2).ok)
        self.assertFalse(self.call('tabletBonusConfirm',req,2).ok)
        following=self.call('tabletBonusPreview',dict(startAt=1600,endAt=1700,fixed=10,pool=0),2)
        self.assertTrue(following.ok);self.assertEqual(following.total,21)
        self.assertEqual(following.rows[1].fixed,0)
        req2=dict(startAt=1600,endAt=1700,fixed=10,pool=0,fingerprint=following.fingerprint)
        self.assertTrue(self.call('tabletBonusConfirm',req2,2).ok)
        self.assertEqual(self.db.execute("SELECT COUNT(*) FROM ptech_mediora_core_bonus_awards WHERE state='carried'").fetchone()[0],2)
        self.assertFalse(self.call('tabletReceive',dict(kind='bonus',id=1)).ok)

    def test_vehicle_refuel_approval_records_five_points_once(self):
        id=self.expense(category='vehicle',workKind='refuel',vehicle='EMS01',title='給油',amount=50000)
        self.approve(id)
        self.assertEqual(self.row('ptech_mediora_core_expenses',id)['metric'],'refuel')
        self.assertEqual(self.db.execute("SELECT mp_balance FROM ptech_mediora_core_accounts WHERE citizenid='c1'").fetchone()[0],5)
        history=json.loads(self.row('ptech_mediora_core_expenses',id)['history'])
        self.assertEqual([entry['action'] for entry in history],['申請を提出','承認'])
    def test_radio_frequency_authorization_and_bridge_requirement(self):
        self.assertTrue(self.call('tabletIncidentAccess',dict(freq=2)).ok)
        self.assertTrue(self.call('tabletIncidentAccess',dict(freq=2.5)).ok)
        self.assertTrue(self.call('tabletIncidentAccess',dict(freq=15.99)).ok)
        self.assertTrue(self.call('tabletIncidentAccess',dict(freq=16)).ok)
        self.assertTrue(self.call('tabletIncidentAccess',dict(freq=20.99)).ok)
        for freq in (0,1,21,3.001,float('inf')):
            self.assertFalse(self.call('tabletIncidentAccess',dict(freq=freq)).ok)
        self.assertFalse(self.call('tabletIncidents').ok)
        self.lua.execute("exports['nova-radio']={getMedioraChannels=function()return {{freq=3,title='銀行',members={{id=1,name='EMS'},{id=3,name='PD'}}},{freq=50,title='Private',members={}}}end};players[3].PlayerData.job.name='police'")
        result=self.call('tabletIncidents')
        self.assertTrue(result.ok);self.assertEqual(len(result.channels),1)
        self.assertEqual(len(result.channels[1].pd),1);self.assertEqual(len(result.channels[1].ems),1)
    def test_real_radio_bridge_lists_twenty_and_active_subchannels(self):
        self.lua.execute((RADIO/'config.lua').read_text(encoding='utf-8-sig'))
        self.lua.execute('''
Config.Names.UseCatsName=false
Config.Tablet={item='pmediora_tablet'}
function RegisterNetEvent(n,f)events[n]=f end
QBCore={Functions={GetPlayer=function(id)return players[id]end,HasPermission=function(id)return id==2 end,CreateUseableItem=function()end}}
exports['qb-core']={GetCoreObject=function()return QBCore end}
exports['pma-voice']={setPlayerRadio=function()end}
players[3].PlayerData.job.name='police'
''')
        thread_start=len(self.lua.globals().threads)
        self.lua.execute((RADIO/'server/main.lua').read_text(encoding='utf-8-sig'))
        join=self.lua.globals().callbacks['nova-radio:join']
        self.assertTrue(join(3,3,'secret','銀行強盗').ok)
        self.assertTrue(join(1,3,'secret',None).ok)
        self.assertTrue(join(2,20.25,None,'小数チャンネル').ok)
        result=self.lua.globals().api.getMedioraChannels(1)
        rows={r.freq:r for _,r in result.items()}
        self.assertEqual(len(rows),21)
        self.assertTrue(all(i in rows for i in range(1,21)))
        self.assertEqual(rows[3].title,'銀行強盗')
        self.assertEqual(len(rows[3].members),2)
        self.assertTrue(rows[3].locked)
        self.assertIsNone(rows[3].password)
        self.assertTrue(rows[20.25].active)
        self.assertFalse(rows[2].active)
        self.assertTrue(join(2,1,None,'管理者の非公開名').ok)
        rows={r.freq:r for _,r in self.lua.globals().api.getMedioraChannels(1).items()}
        self.assertTrue(rows[1].restricted)
        self.assertFalse(rows[1].active)
        self.assertEqual(rows[1].title,'管理者')
        self.assertEqual(len(rows[1].members),0)
        self.assertEqual(len(self.lua.globals().api.getMedioraChannels(3)),0)
        self.lua.execute("exports['nova-radio']={getMedioraChannels=function(_,source)return api.getMedioraChannels(source)end}")
        result=self.call('tabletIncidents')
        self.assertTrue(result.ok)
        rows={r.freq:r for _,r in result.channels.items()}
        self.assertEqual(len(rows),20)
        self.assertEqual(rows[3].count,2)
        self.assertEqual(len(rows[3].pd),1)
        self.assertEqual(len(rows[3].ems),1)
        self.assertFalse(rows[2].active)
        self.assertFalse(rows[1].joinable)
        # 退勤後は再参加不可。既存の5秒チェックで接続済みの隊員も切断する。
        self.lua.execute('players[1].PlayerData.job.onduty=false')
        self.assertFalse(join(1,2,None,None).ok)
        self.lua.execute('Wait=function(ms)return coroutine.yield(ms)end')
        worker=None
        for i in range(thread_start+1,len(self.lua.globals().threads)+1):
            self.lua.globals().radio_test_fn=self.lua.globals().threads[i]
            wait=self.lua.execute('radio_test_co=coroutine.create(radio_test_fn);local ok,ms=coroutine.resume(radio_test_co);return ms')
            if wait==5000:
                worker=True
                break
        self.assertTrue(worker)
        self.lua.execute('assert(coroutine.resume(radio_test_co))')
        rows={r.freq:r for _,r in self.lua.globals().api.getMedioraChannels(2).items()}
        self.assertEqual(len(rows[3].members),1)
        self.assertEqual(rows[3].members[1].id,3)
        self.lua.execute('players[2].PlayerData.job.onduty=false')
        self.assertFalse(join(2,2,None,None).ok)


    def test_bonus_rejects_changed_preview(self):
        self.db.execute("INSERT INTO ptech_mediora_core_duty_log(citizenid,job,started_at,ended_at,seconds) VALUES('c1','ambulance',1000,1600,600)")
        req=dict(startAt=1000,endAt=1700,fixed=10,pool=10)
        preview=self.call('tabletBonusPreview',req,2);self.assertTrue(preview.ok)
        self.db.execute("INSERT INTO ptech_mediora_core_duty_log(citizenid,job,started_at,ended_at,seconds) VALUES('c3','ambulance',1000,1600,600)")
        req['fingerprint']=preview.fingerprint
        self.assertFalse(self.call('tabletBonusConfirm',req,2).ok)
        self.assertEqual(self.db.execute('SELECT COUNT(*) FROM ptech_mediora_core_bonus_batches').fetchone()[0],0)

    def test_tablet_radio_join_requires_duty(self):
        self.lua.execute('players[1].PlayerData.job.onduty=false')
        self.assertFalse(self.call('tabletIncidentAccess',dict(freq=2)).ok)
        self.assertFalse(self.call('tabletIncidentAccess',dict(freq=20)).ok)
        self.lua.execute('players[1].PlayerData.job.onduty=true')
        self.assertTrue(self.call('tabletIncidentAccess',dict(freq=2)).ok)

    def test_unconfirmed_bonus_policy_blocks_creation(self):
        self.lua.execute('Config.Operations.bonusRecipients=false')
        self.assertFalse(self.call('tabletBonusPreview',dict(startAt=1000,endAt=1600,fixed=10,pool=0),2).ok)
        self.assertFalse(self.call('tabletBonusConfirm',dict(startAt=1000,endAt=1600,fixed=10,pool=0,fingerprint=''),2).ok)

if __name__=='__main__': unittest.main()
