'use strict';
// NUI応答とDOMだけを置換し、実際の画面スクリプトの計算・送信を検証する。
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const nodes = new Map(), messages = {}, requests = [];
function element(id) {
  if (!nodes.has(id)) nodes.set(id, {
    id, hidden:false, value:'', checked:false, disabled:false, textContent:'',
    classList:{toggle(){}}, append(){}, replaceChildren(){},
    addEventListener(name, fn) { this[name] = fn; },
  });
  return nodes.get(id);
}
const context = {
  Intl, console, GetParentResourceName: () => 'ptech_mediora_medical',
  document:{createElement: () => element('root'), body:{append(){}},
    getElementById: element, addEventListener(){}},
  window:{addEventListener: (name, fn) => { messages[name] = fn; }},
  fetch:async (url, options) => {
    requests.push({url, body:JSON.parse(options.body)});
    return {ok:true, json:async () => ({ok:true})};
  },
};
vm.runInNewContext(fs.readFileSync(path.join(__dirname,'../../main/ui/private-billing.js'),'utf8'),context);
const $ = name => element('pb-' + name);
const open = () => messages.message({data:{action:'private-billing:open',data:{
  token:'test', patient:'患者', doctor:'個人医', maxAmount:100000000,
  presets:{none:0,heal:400000,revive:1200000},noCrutchFee:2800000,bonus:3600000,
}}});
(async () => {
  open();
  assert(!element('root').innerHTML.includes('pb-history'));
  assert(element('root').innerHTML.includes('松葉杖なし ＋280万')); 
  assert(!element('root').innerHTML.includes('pb-bonus'));
  assert.equal($('formatted').textContent,'合計 0円');
  $('preset').value='heal'; $('amount').value='25000'; $('amount').oninput();
  assert.equal($('formatted').textContent,'合計 425,000円');
  $('preset').value='revive'; $('no-crutch').checked=true; $('preset').onchange();
  assert.equal($('formatted').textContent,'合計 4,025,000円');
  $('reset').onclick();
  assert.equal($('formatted').textContent,'合計 4,000,000円');
  await $('form').submit({preventDefault(){}});
  assert.deepEqual(requests[0].body,{preset:'revive',extra:0,noCrutch:true,note:'個人医療費'});
  await $('form').submit({preventDefault(){}});
  assert.equal(requests.length,1,'送信済みの再送を防止');
  open();
  assert.equal($('no-crutch').checked,false);
  $('amount').value='-1';
  await $('form').submit({preventDefault(){}});
  assert.equal(requests.length,1,'負の追加金額を拒否');
  console.log('Private billing UI calculations and send checks passed');
})().catch(error => {console.error(error);process.exitCode=1;});
