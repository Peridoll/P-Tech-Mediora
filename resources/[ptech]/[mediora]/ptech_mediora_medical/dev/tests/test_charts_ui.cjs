'use strict';
// 実際のHTML/JSをChromiumで開く。FiveMのNUI応答だけを置き換える。
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const http = require('node:http');
const { chromium } = require('playwright');
const ui = path.resolve(__dirname, '../../main/ui');
const fontRoot = process.env.MEDICAL_TEST_FONT_ROOT;
const chart = (id, severity = 2) => ({
  chartId: id, issuedAt: '2026-11-02T12:00:00Z', examinerName: '診察者 ' + id,
  death: '死亡・瀕死フラグなし', observationStatus: 'クライアント観察記録',
  injuries: [{ part: 'left_arm', kind: 'beat', severity, bleed: 1 }],
});
const records = {
  2: { patient: {serverId: 2, name: '患者 二郎'}, charts: [chart('new'), chart('old', 4)] },
  3: { patient: {serverId: 3, name: '患者 三郎'}, charts: [] },
  4: { error: '勤務中の医療職のみ利用できます' },
  5: { patient: {serverId: 5, name: '<img src=x onerror="window.injected=true">'}, charts: [chart('safe')] },
};

async function main() {
  const server = http.createServer((req, res) => {
    const name = decodeURIComponent(req.url.split('?')[0]);
    const root = name.startsWith('/fonts/') ? fontRoot : ui;
    const file = path.resolve(root || ui, '.' + (name.startsWith('/fonts/') ? name.slice(6) : name));
    if (!root || !file.startsWith(root + path.sep) || !fs.existsSync(file)) { res.writeHead(404).end(); return; }
    const types = {'.html': 'text/html; charset=utf-8', '.css': 'text/css', '.js': 'text/javascript', '.woff2': 'font/woff2'};
    res.writeHead(200, {'Content-Type': types[path.extname(file)] || 'application/octet-stream'});
    fs.createReadStream(file).pipe(res);
  });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  let browser;
  try {
    browser = await chromium.launch({
      executablePath: process.env.CHROMIUM_EXECUTABLE_PATH || undefined,
      headless: true, args: ['--no-sandbox', '--disable-dev-shm-usage'],
    });
    const page = await browser.newPage({viewport: {width: 1280, height: 720}});
    page.setDefaultTimeout(10000);
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    await page.addInitScript(() => { window.GetParentResourceName = () => 'ptech_mediora_medical'; });
    let searches = [], delayed, sentBill;
    await page.route('https://ptech_mediora_medical/**', async route => {
      const data = route.request().postDataJSON();
      let result;
      if (route.request().url().endsWith('/getCharts')) {
        searches.push(data.targetId);
        if (data.targetId === 99) { delayed = route; return; }
        result = records[data.targetId] || {error: 'そのIDのプレイヤーは現在接続していません'};
      } else if (route.request().url().endsWith('/billingRecipients')) {
        result={recipients:[{serverId:2,citizenId:'patient-2',name:'患者本人',distance:0.8,isPatient:true},{serverId:3,citizenId:'payer-3',name:'代理支払者',distance:1.4}]};
      } else if (route.request().url().endsWith('/billChart')) {
        sentBill=data;result={ok:true};
      } else {
        result = {ok: true};
        await page.evaluate(action => {
          if (action === 'close') window.postMessage({action: 'close'}, '*');
          if (action === 'charts') window.postMessage({action: 'charts:open', data: {targetId: 2}}, '*');
        }, data.action);
      }
      await route.fulfill({json: result});
    });
    if (process.env.MEDICAL_TEST_OFFLINE === '1') {
      // ローカル通信を使えない環境では同じHTML/CSS/JSをメモリから読み込む。
      await page.setContent(fs.readFileSync(path.join(ui,'index.html'),'utf8').replace(/<script[^>]*src=[^>]*><\/script>/g,'').replace(/<link[^>]*>/g,''));
      await page.evaluate(() => {window.GetParentResourceName=()=> 'ptech_mediora_medical';});
      for (const name of ['style.css','examination.css','charts.css','private-billing.css']) await page.addStyleTag({content:fs.readFileSync(path.join(ui,name),'utf8')});
      for (const name of ['app.js','private-billing.js']) await page.addScriptTag({content:fs.readFileSync(path.join(ui,name),'utf8')});
    } else await page.goto('http://127.0.0.1:' + server.address().port + '/index.html');
    if (fontRoot) {
      await page.addStyleTag({url: 'http://127.0.0.1:' + server.address().port + '/fonts/japanese-400.css'});
      await page.addStyleTag({content: "body{font-family:'Noto Sans JP',sans-serif}"});
    }
    const message = async (action, data) => page.evaluate(payload => window.postMessage(payload, '*'), {action, data});
    const hidden = id => page.locator('#' + id).isHidden();
    const contains = async (id, value) => assert((await page.locator('#' + id).innerText()).includes(value));
    const waitPatient = name => page.waitForFunction(name => document.querySelector('#chart-sidebar-patient').textContent === name && !document.querySelector('#chart-sidebar-patient').hidden, name);
    const search = async id => {
      await page.locator('#chart-patient-id').fill(String(id));
      await page.locator('#chart-search').evaluate(form => form.requestSubmit());
    };
    assert(await hidden('app') && await hidden('chart-app') && await hidden('examination-status'));
    await message('examination:status', {active: true});
    await page.locator('#examination-status').waitFor({state: 'visible'});
    assert(await hidden('chart-app'));
    await message('charts:open', {targetId: 2, chartId: 'old'});
    await waitPatient('患者 二郎');
    assert.equal(await page.locator('#chart-patient-id').inputValue(), '2');
    assert.equal(await page.locator('.chart-choice').count(), 2);
    await contains('chart-examiner', 'old');
    await contains('chart-injuries', '最重度');
    await page.locator('.chart-choice').first().click();
    await contains('chart-examiner', 'new');
    await contains('chart-injuries', '左腕');
    assert(await hidden('app'));
    await search(3);
    await waitPatient('患者 三郎');
    await contains('chart-notice', 'カルテはありません');
    assert(await hidden('chart-detail'));
    await search(4);
    await page.waitForFunction(() => document.querySelector('#chart-notice').textContent.includes('勤務中'));
    assert(await hidden('chart-sidebar-patient') && await hidden('chart-detail'));
    const before = searches.length;
    await page.locator('#chart-patient-id').fill('-1');
    await page.locator('#chart-search').evaluate(form => form.dispatchEvent(new Event('submit', {cancelable: true})));
    await contains('chart-notice', 'サーバーID');
    assert.equal(searches.length, before);
    await search(5);
    await waitPatient(records[5].patient.name);
    assert.equal(await page.locator('#chart-patient-name img').count(), 0);
    assert.equal(await page.evaluate(() => window.injected), undefined);
    await search(99);
    await page.waitForFunction(() => document.querySelector('#chart-notice').textContent.includes('取得しています'));
    await search(2);
    await waitPatient('患者 二郎');
    await delayed.fulfill({json: records[3]}).catch(() => {});
    await contains('chart-patient-name', '患者 二郎');
    await search(99);
    await page.waitForFunction(() => document.querySelector('#chart-notice').textContent.includes('取得しています'));
    await page.keyboard.press('Escape');
    await page.locator('#chart-app').waitFor({state: 'hidden'});
    await delayed.fulfill({json: records[2]}).catch(() => {});
    assert(await hidden('chart-app'));
    // 形式エラー画面から既存カルテへ移動できる。
    await message('open', {mode: 'unsupported', title: '診察 — ID 2', details: 'injuries.raw: test', canOpenCharts: true});
    await page.locator('#raw summary').click();
    await contains('raw-text', 'injuries.raw: test');
    await page.locator('#open-charts').click();
    await waitPatient('患者 二郎');
    // 新しい傷別の道具配置・治療履歴・再診状態を実DOMで確認する。
    const legacy=records[2];
    const clinical={...chart('clinical'),findingStates:{'1':'active','2':'treated','3':'reviewed'},
      injuries:[{part:'left_arm',kind:'burn',severity:1,bleed:0},{part:'right_leg',kind:'cut',severity:1,bleed:0},{part:'head',kind:'pin',severity:1,bleed:0}],
      canTreat:true,events:[{kind:'treatment',actor:'医師',label:'縫合',at:'2026-11-26T12:00:00Z',amount:100000}]};
    records[2]={patient:legacy.patient,charts:[clinical],canBill:true,treatment:true,
      currentInjuries:[{part:'left_arm',kind:'burn',severity:1,bleed:1},{part:'left_arm',kind:'bleeding',severity:1,bleed:1}],
      vitals:{health:70,hunger:60,thirst:50,stress:20,down:false},
      itemDefinitions:{pmediora_medicatedbandage:{kinds:['burn'],bleeding:true},pmediora_firstaidkit:{heal:100}},
      treatmentItems:[{name:'pmediora_medicatedbandage',label:'薬品包帯'},{name:'pmediora_firstaidkit',label:'救急キット'}],
      treatmentPlans:{'pmediora_medicatedbandage:left_arm':{count:2}},statusInterval:60000};
    await message('charts:open',{targetId:2,chartId:'clinical'});await waitPatient('患者 二郎');
    await page.waitForFunction(()=>document.querySelectorAll('.treatment-tool-group').length===3);
    assert.equal(await page.locator('#chart-injuries .finding-active').count(),1);
    assert.equal(await page.locator('#chart-injuries .finding-treated').count(),1);
    assert.equal(await page.locator('#chart-injuries .finding-reviewed').count(),1);
    assert.equal(await page.locator('#treatment-tools .treatment-tool[data-kind="pmediora_medicatedbandage"]').count(),2);
    assert((await page.locator('#treatment-tools .treatment-tool').first().getAttribute('title')).includes('体力100%回復'));
    assert((await page.locator('#chart-history').innerText()).includes('未請求'));
    assert.equal(await page.locator('#chart-body-map [data-part="right_leg"]').getAttribute('class'),'healed');
    await page.locator('#chart-treat').click();
    const card=page.locator('.treatment-tool[data-kind="pmediora_medicatedbandage"]').first();
    const start=await card.boundingBox(),target=await page.locator('#chart-body-map [data-part="left_arm"]').boundingBox();
    await page.mouse.move(start.x+start.width/2,start.y+start.height/2);await page.mouse.down();
    await page.mouse.move(target.x+target.width/2,target.y+target.height/2,{steps:10});
    assert((await page.locator('.treatment-required').innerText()).includes('2個'));
    await page.keyboard.press('Escape');await page.mouse.up();
    clinical.invoiceId=900;clinical.invoiceTotal=100000;clinical.unbilledCount=1;
    clinical.pendingBilling={hasPending:true,amount:400000,unpriced:false,revives:0};
    await message('charts:open',{targetId:2,chartId:'clinical'});await waitPatient('患者 二郎');
    await page.waitForFunction(()=>document.querySelector('#chart-bill').classList.contains('has-unbilled'));
    assert(await page.locator('#chart-bill').isEnabled());await page.locator('#chart-bill').click();
    assert((await page.locator('#chart-billing-total').innerText()).includes('400,000'));
    await page.locator('#chart-billing-patient').hover();
    assert.equal(await page.locator('#chart-billing-recipient-tooltip').evaluate(el=>getComputedStyle(el).opacity),'1');
    await page.locator('#chart-billing-patient').click();
    await page.getByRole('button',{name:/代理支払者/}).click();
    assert.equal(await page.locator('#chart-billing-patient').innerText(),'代理支払者');
    assert((await page.locator('#chart-billing-original-patient').innerText()).includes(records[2].patient.name));
    await page.locator('#chart-billing-patient').click();
    await page.locator('.billing-recipient-option').first().waitFor();
    await page.keyboard.press('Escape');
    assert(await page.locator('#chart-billing-window').isVisible());
    assert(await page.locator('#chart-billing-recipients').isHidden());
    await page.locator('#chart-billing-close').click();
    clinical.pendingBilling={hasPending:true,amount:200000,unpriced:false,revives:1};clinical.revived=true;
    await message('charts:open',{targetId:2,chartId:'clinical'});await waitPatient('患者 二郎');
    await page.locator('#chart-bill').click();await page.locator('#chart-billing-mode').selectOption('manual');
    await page.locator('#chart-billing-amount').fill('1000000');
    assert(await page.locator('#chart-billing-submit').isDisabled());
    assert(await page.locator('#chart-billing-revive-field').isVisible());
    await page.locator('#chart-billing-revive').selectOption('field');
    assert(await page.locator('#chart-billing-submit').isEnabled());await page.locator('#chart-billing-close').click();
    // Patient charges are halved; nominal manual amounts remain the payout basis.
    clinical.invoicePercent=50;
    await message('charts:open',{targetId:2,chartId:'clinical'});await waitPatient(records[2].patient.name);
    await page.locator('#chart-bill').click();
    assert((await page.locator('#chart-billing-revive option[value="field"]').innerText()).includes('400,000'));
    await page.locator('#chart-billing-revive').selectOption('field');
    await page.locator('#chart-billing-mode').selectOption('manual');
    await page.locator('#chart-billing-amount').fill('1000000');
    assert((await page.locator('#chart-billing-total').innerText()).includes('500,000'));
    assert((await page.locator('#chart-billing-cash').innerText()).includes('500,000'));
    assert(await page.locator('#chart-billing-submit').isEnabled());
    await page.locator('#chart-billing-close').click();
    delete clinical.invoicePercent;
    clinical.needsReview=true;clinical.canTreat=false;
    await message('charts:open',{targetId:2,chartId:'clinical'});await waitPatient('患者 二郎');
    await page.waitForFunction(()=>document.querySelector('#chart-review-status').textContent.includes('状態が変わ'));
    assert(await page.locator('#chart-treat').isDisabled());
    records[2]=legacy;
    // 長い一覧・詳細でもパネルと閉じるボタンが画面内に収まる。
    records[2].charts = Array.from({length: 35}, (_, i) => ({...chart(String(i)), injuries: [
      ...['head', 'upper_body', 'lower_body', 'left_arm', 'right_arm', 'left_leg', 'right_leg']
        .map(part => ({part, kind: 'shot', severity: 3, bleed: 2})),
    ]}));
    for (const viewport of [{width:1280,height:720}, {width:1920,height:1080}]) {
      await message('close');await page.locator('#chart-app').waitFor({state:'hidden'});
      await page.setViewportSize(viewport);
      await message('charts:open', {targetId: 2, chartId:'0'});
      await page.waitForFunction(() => document.querySelectorAll('.chart-choice').length === 35);
      const box = await page.locator('.chart-panel').boundingBox();
      assert(box.x >= 0 && box.y >= 0 && box.x + box.width <= viewport.width && box.y + box.height <= viewport.height);
      const closeBox = await page.locator('#close-charts').boundingBox();
      assert(closeBox.y + closeBox.height <= viewport.height);
      assert.equal(await page.locator('#chart-injuries .injury-card').count(), 7);
      assert(await page.locator('.chart-list').evaluate(el => el.scrollHeight > el.clientHeight));
      assert(await page.locator('.chart-content').evaluate(el => el.scrollHeight > el.clientHeight));
      await message('private-billing:open',{patient:'患者 二郎',doctor:'個人医',maxAmount:100000000,presets:{none:0,heal:400000,revive:1200000},noCrutchFee:2800000});
      await page.locator('#private-billing').waitFor({state:'visible'});
      assert.equal(await page.locator('#pb-history,#pb-tabs,#pb-bonus').count(),0);
      assert(!(await page.locator('#private-billing').innerText()).includes('ボーナス'));
      await page.locator('#pb-preset').selectOption('revive');await page.locator('#pb-no-crutch').check();await page.locator('#pb-amount').fill('25000');
      assert((await page.locator('#pb-formatted').innerText()).includes('4,025,000'));
      const privateBox=await page.locator('#private-billing .pb-card').boundingBox();
      assert(privateBox.x>=0 && privateBox.y>=0 && privateBox.x+privateBox.width<=viewport.width && privateBox.y+privateBox.height<=viewport.height);
      await page.locator('#pb-close').click();
      if (process.env.MEDICAL_TEST_SCREENSHOT) await page.screenshot({path: process.env.MEDICAL_TEST_SCREENSHOT + '-' + viewport.width + '.png'});
    }
    await message('close');
    await page.locator('#chart-app').waitFor({state:'hidden'});
    await message('examination:status', {active:false});
    await page.locator('#examination-status').waitFor({state:'hidden'});

    clinical.needsReview=false;clinical.used=false;clinical.expired=false;clinical.archived=false;
    clinical.pendingBilling={hasPending:true,amount:120000,revives:0};
    records[2]={patient:{serverId:2,citizenId:'patient-2',name:'患者本人'},charts:[clinical]};
    await message('charts:open',{targetId:2,chartId:'clinical'});await waitPatient('患者本人');
    await page.locator('#chart-bill').click();
    await page.locator('#chart-billing-patient').click();
    await page.getByRole('button',{name:/代理支払者/}).click();
    await page.locator('#chart-billing-submit').click();
    await page.waitForFunction(()=>document.querySelector('#chart-app').hidden);
    assert.equal(sentBill.targetId,2);assert.equal(sentBill.payerId,3);assert.equal(sentBill.payerCitizenId,'payer-3');
    assert.deepEqual(errors, []);
    console.log('PASS: chart search / selection / permissions / empty / invalid ID / XSS / stale response / close / raw-data entry / 7 parts / 720p and 1080p layout / wound groups / compound tools / effects / required count / history colors / staged billing');
  } finally {
    if (browser) await browser.close();
    await new Promise(resolve => server.close(resolve));
  }
}
main().catch(error => { console.error(error); process.exitCode = 1; });
