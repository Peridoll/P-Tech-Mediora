// 実際の業務UIをモックDOMとNUI応答で動かす。描画レイアウトの実機検証とは別。
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),path=require('node:path');
const nodes=new Map(),events={},requests=[];
class Element {
    constructor(tag='div',id=''){this.tagName=tag;this.id=id;this.children=[];this.listeners={};this.dataset={};this.hidden=false;this.value='';this.checked=false;this.style={};this.classes=new Set();this.fields=new Map();this.elements={namedItem:n=>this.fields.get(n)};this.classList={toggle:(n,v)=>v?this.classes.add(n):this.classes.delete(n),contains:n=>this.classes.has(n)};}
    set className(v){this.classes=new Set(v.split(/\s+/).filter(Boolean));} get className(){return [...this.classes].join(' ');}
    set innerHTML(html){this.children=[];this.fields.clear();
        for(const m of html.matchAll(/<([a-z]+)\b([^>]*)>/g)){
            const el=new Element(m[1]);const attrs={};for(const a of m[2].matchAll(/([\w-]+)="([^"]*)"/g))attrs[a[1]]=a[2];
            if(attrs.id){el.id=attrs.id;nodes.set(el.id,el);}if(attrs.class)el.className=attrs.class;
            if(attrs.name){el.name=attrs.name;this.fields.set(el.name,el);}if(attrs.value)el.value=attrs.value;
            if(attrs['data-op-tab'])el.dataset.opTab=attrs['data-op-tab'];
            el.hidden=/\bhidden\b/.test(m[2]);this.append(el);
        }
        const category=this.fields.get('category');if(category)category.value='incident';
    }
    append(...items){for(const el of items){el.parent=this;this.children.push(el);if(this.tagName==='select'&&!this.value&&el.tagName==='option')this.value=el.value;}}
    replaceChildren(...items){this.children=[];this.append(...items);}
    addEventListener(k,f){this.listeners[k]=f;}
    setAttribute(){} scrollIntoView(){} focus(){} reportValidity(){return true;}
    querySelector(q){if(q.startsWith('#'))return nodes.get(q.slice(1))||null;return this.descendants().find(el=>q.startsWith('.')&&el.classes.has(q.slice(1)))||null;}
    descendants(){return this.children.flatMap(el=>[el,...el.descendants()]);}
    remove(){if(this.parent)this.parent.children=this.parent.children.filter(x=>x!==this);}
    get textContent(){return this._text||'';}set textContent(v){this._text=String(v);}
}
for(const name of ['expenses','incidents','work','bonus'])nodes.set('tablet-'+name,new Element('section','tablet-'+name));
const document={getElementById:id=>nodes.get(id)||null,createElement:tag=>new Element(tag),addEventListener:(name,f)=>events[name]=f,
 querySelectorAll:q=>q==='[data-op-tab]'?[...nodes.values()].filter(el=>el.dataset.opTab):[]};
const expense={id:1,citizenid:'c1',name:'隊員1',category:'incident',title:'カジノ',crime:'casino',scale:'special_large',occurred_at:1700000000,body:'救護',amount:6000000,state:'pending',revision:1,history:[]};
let reviewer=false;let pendingFetch;
const replies={
 tabletExpenses:()=>({ok:true,citizenid:'c1',reviewer,records:[expense,{...expense,id:2,citizenid:'c2',name:'隊員2'}],crimes:[{id:'casino',label:'カジノ',scale:'special_large'},{id:'atm',label:'ATM',scale:'small'}],scales:{special_large:{label:'特殊大型',amount:6000000},small:{label:'小型',amount:300000}}}),
 tabletBonus:()=>({ok:true,awards:[],batches:[],manager:true}),
 tabletIncidents:()=>({ok:true,channels:Array.from({length:20},(_,i)=>({freq:i+1,title:i===2?'銀行':'未使用',locked:i===2,count:i===2?2:0,active:i===2,restricted:i===0,joinable:i>0,pd:i===2?[{id:2,name:'PD'}]:[],ems:i===2?[{id:1,name:'EMS'}]:[]})),emsFrequency:2}),
 tabletWork:()=>({ok:true,rows:[],segments:[],profile:{points:{balance:1,totalEarned:2},dutySeconds:600},manager:true}),
 tabletBonusPreview:()=>({ok:true,total:100,points:1,fingerprint:'server-preview',rows:[{name:'隊員1',points:1,fixed:0,share:100,carry:0,amount:100}]}),
};
const context={console,document,Date,FormData:class{constructor(form){this.form=form;}*[Symbol.iterator](){for(const [key,el]of this.form.fields)yield[key,el.value];}},AbortController,GetParentResourceName:()=> 'ptech_mediora_core',setTimeout:()=>1,clearTimeout(){},setInterval:()=>1,clearInterval(){},
 fetch:async(url,options)=>{const route=url.split('/').pop(),payload=JSON.parse(options.body);requests.push({route,payload});if(pendingFetch)await pendingFetch;return{ok:true,json:async()=>replies[route]?replies[route]():{ok:true}};}};
vm.runInNewContext(fs.readFileSync(path.join(__dirname,'../../main/ui/operations.js'),'utf8'),context);
const el=id=>nodes.get(id);const settle=()=>new Promise(resolve=>setImmediate(resolve));
async function open(page){events['mediora:page']({detail:page});await settle();await settle();}
function findButton(root,label){return root.descendants().find(n=>n.tagName==='button'&&n.textContent===label);}
(async()=>{
 await open('expenses');assert(el('op-expense-review').hidden);assert.equal(el('op-expense-list').children.length,1);
 el('op-expense-new').listeners.click();const form=el('op-expense-detail').children.find(n=>n.tagName==='form');
 assert.deepEqual(form.elements.namedItem('scale').children.map(n=>n.textContent),['小型','特殊大型']);
 assert.equal(form.elements.namedItem('amount').value,300000);assert(form.elements.namedItem('amount').readOnly);
 assert.equal(el('op-crime-examples').children[0].textContent,'ATM');
 form.elements.namedItem('scale').value='special_large';form.elements.namedItem('scale').listeners.change();
 assert.equal(form.elements.namedItem('amount').value,6000000);
 assert.equal(el('op-crime-examples').children[0].textContent,'カジノ');
 form.elements.namedItem('category').value='other';form.elements.namedItem('category').listeners.change();
 assert(el('op-form-examples').hidden);assert(!form.elements.namedItem('amount').readOnly);
 form.elements.namedItem('category').value='incident';form.elements.namedItem('category').listeners.change();
 assert(!el('op-form-examples').hidden);
 form.elements.namedItem('body').value='対応しました';await form.listeners.submit({preventDefault(){}});await settle();
 const save=requests.find(r=>r.route==='tabletExpenseSave');assert.equal(save.payload.scale,'special_large');assert.equal(save.payload.crime,undefined);assert.equal(save.payload.amount,6000000);
 reviewer=true;await open('expenses');assert(!el('op-expense-review').hidden);
 document.querySelectorAll('[data-op-tab]').find(n=>n.dataset.opTab==='review').listeners.click();
 assert.equal(el('op-expense-list').children.length,1);assert(el('op-expense-list').children[0].children.some(n=>n.textContent==='カジノ'));
 await open('incidents');assert.equal(el('op-incident-list').children.length,20);
 let radioCard=el('op-incident-list').children[2];assert.equal(radioCard.tagName,'details');
 assert.equal(el('op-incident-list').children[0].tagName,'article');
 assert.equal(el('op-incident-list').children[1].tagName,'article');
 assert.equal(radioCard.children[0].children[2].textContent,'2人');
 assert.deepEqual(radioCard.children[1].children.filter(n=>n.tagName==='h3').map(n=>n.textContent),['PD（1人）','EMS（1人）']);
 radioCard.open=true;radioCard.listeners.toggle();
 const pass=radioCard.descendants().find(n=>n.tagName==='input');pass.value='pass';pass.listeners.input();
 el('op-incident-refresh').listeners.click();await settle();
 radioCard=el('op-incident-list').children[2];assert(radioCard.open);
 assert.equal(radioCard.descendants().find(n=>n.tagName==='input').value,'pass');
 findButton(radioCard,'無線に参加').listeners.click();await settle();assert(requests.some(r=>r.route==='tabletIncidentJoin'&&r.payload.freq===3&&r.payload.password==='pass'));
 el('op-incident-return').listeners.click();await settle();assert(requests.some(r=>r.route==='tabletIncidentJoin'&&r.payload.freq===2));
 await open('work');assert(el('op-work-summary').textContent.includes('MP残高 1'));
 await open('bonus');assert(!el('op-bonus-management').hidden);
 el('op-bonus-pool').value='100';el('op-bonus-calculate').listeners.click();await settle();
 assert(findButton(el('op-bonus-preview'),'この配分で確定'));
 findButton(el('op-bonus-preview'),'この配分で確定').listeners.click();
 findButton(el('op-bonus-preview'),'配分を確定する').listeners.click();await settle();
 assert.equal(requests.find(r=>r.route==='tabletBonusConfirm').payload.fingerprint,'server-preview');
 // 前画面の取得完了が次画面を書き換えない。
 let release;pendingFetch=new Promise(r=>release=r);events['mediora:page']({detail:'expenses'});events['mediora:page']({detail:null});release();pendingFetch=undefined;await settle();
 assert.equal(el('op-expense-list').children.length,0);
 console.log('PASS: expenses role/form, scale selection/examples and server amount, reviewer filtering, radio join/return, work summary, bonus preview/confirm, stale response guard');
})().catch(error=>{console.error(error);process.exitCode=1;});
