// FiveM NUIのモック。実ブラウザの描画・実サーバー接続を検証するものではない。
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const assert = require('node:assert/strict');
const modules = process.env.MEDIORA_TEST_NODE_MODULES;
const dependency = (name) => require(modules ? path.join(modules, name) : name);
const { parseHTML } = dependency('linkedom');
const acorn = dependency('acorn');
const postcss = dependency('postcss');
const root = path.resolve(__dirname, '../../ui');
const resource = 'ptech_mediora_utilities_tablet';
const files = (dir) => fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
  const file = path.join(dir, entry.name);
  return entry.isDirectory() ? files(file) : [file];
});
for (const file of files(root)) {
  if (file.endsWith('.js')) acorn.parse(fs.readFileSync(file, 'utf8'), { ecmaVersion: 'latest', sourceType: 'module' });
  if (file.endsWith('.css')) postcss.parse(fs.readFileSync(file, 'utf8'), { from: file });
  if (file.endsWith('.html')) {
    const { document } = parseHTML(fs.readFileSync(file, 'utf8'));
    assert.equal(document.querySelectorAll('script:not([src])').length, 0);
    for (const el of document.querySelectorAll('*')) {
      for (const attr of el.attributes) assert.ok(!/^on/i.test(attr.name), file + ':' + attr.name);
    }
  }
}

async function start({ preview = false, missing = false, manager = false, radioTitle = 'ばんじぇ', configName = '警察' } = {}) {
  const { window } = parseHTML(fs.readFileSync(path.join(root, 'index.html'), 'utf8'));
  const sent = [];
  const timers = [];
  let revision = 0;
  const feature = (available = false, value = 'mediora') => ({
    ok: true,
    revision,
    features: { progress: { available, settings: { theme: {
      value,
      options: [{ value: 'mediora', label: 'ミント' }, { value: 'blue', label: 'マリン' }],
    } } } },
  });
  const responses = {
    tabletAccess: { ok: true, admin: true, personnel: true, guideUrl: 'https://example.test/guide', profile: { name: '隊員', role: '院長' } },
    tabletHome: { ok: true, announcements: [{ id: 1, title: 'お知らせ', body: '本文', author: '院長' }], announcementRevision: 1, canEditAnnouncements: false },
    tabletLogisticsState: { ok: true, manager: false },
    tabletChartPatients: { ok: true, patients: [] },
    tabletIncidentSettings: { ok: true, first: 3, last: 20, minFrequency: 1, maxFrequency: 20, defaultName: '警察', defaultRadioTitle: '警察', canManage: manager, revision: 0, names: Object.fromEntries(Array.from({ length: 20 }, (_, i) => [String(i + 1), i === 2 ? configName : '警察'])) },
    tabletIncidents: { ok: true, emsFrequency: 2, channels: Array.from({ length: 20 }, (_, i) => ({
      freq: i + 1, title: i === 2 ? radioTitle : '警察', count: i === 2 ? 2 : 0, restricted: false, joinable: true,
      pd: i === 2 ? [{ name: 'PD', id: 10 }] : [], ems: i === 2 ? [{ name: 'EMS', id: 20 }] : [],
    })) },
    tabletExpenses: { ok: true, citizenid: 'CHAR_A', reviewer: false, records: [], scales: [], crimes: [] },
    tabletBonus: { ok: true, awards: [], batches: [], manager: false },
    tabletShopCatalog: { ok: true, hospitals: [{ id: 'pillbox', label: '病院' }], items: [{ id: 'kit', label: 'キット', price: 100, owned: 1, available: true, image: 'https://example.test/kit.png' }], orders: [] },
    tabletPersonnel: { ok: true, members: [{ id: 'CHAR_A', name: '隊員', grade: '院長', state: '出勤中', editable: false }], candidates: [], grades: [] },
    tabletResources: { ok: true, resources: [{ name: 'backend_core', state: 'started', consoleOnly: true }, { name: 'some_module', state: 'started' }] },
    tabletRecoveries: { ok: true, recoveries: [] },
  };
  Object.assign(window, {
    console, Response, AbortController, URL, URLSearchParams, TextEncoder,
    location: { protocol: 'https:', href: `https://cfx-nui-${resource}/ui/index.html` },
    setTimeout, clearTimeout,
    setInterval: (fn, delay) => { timers.push({ fn, delay }); return timers.length; },
    clearInterval() {},
    requestAnimationFrame: (fn) => setTimeout(fn, 0), cancelAnimationFrame: clearTimeout,
    matchMedia: () => ({ matches: true, addEventListener() {} }),
    ResizeObserver: class { observe() {} disconnect() {} },
    getComputedStyle: () => ({ getPropertyValue: () => '', transform: 'none' }),
  });
  window.GetParentResourceName = preview ? undefined : () => resource;
  window.Option = function (label, value) {
    const option = window.document.createElement('option'); option.textContent = label; option.value = value; return option;
  };
  Object.defineProperty(window.HTMLSelectElement.prototype, 'value', {
    configurable: true,
    get() { return this.querySelector('option[selected]')?.value ?? this.querySelector('option')?.value ?? ''; },
    set(value) { for (const option of this.querySelectorAll('option')) option.toggleAttribute('selected', option.value === String(value)); },
  });
  Object.assign(window.HTMLElement.prototype, {
    focus() {}, reset() {}, reportValidity() { return true; }, scrollIntoView() {},
    animate() { return { cancel() {} }; },
    getBoundingClientRect() { return { left: 0, top: 0, right: 1120, bottom: 720, width: 1120, height: 720 }; },
    getClientRects() { return this.closest('[hidden]') ? [] : [this.getBoundingClientRect()]; },
  });
  window.window = window;
  window.parent = window;
  window.postMessage = (data) => {
    const event = new window.Event('message'); event.data = data; window.dispatchEvent(event);
  };
  window.fetch = async (url, options = {}) => {
    const text = String(url);
    if (!text.startsWith('https://')) {
      if (missing && text === 'pages/incidents.html') return new Response('', { status: 404 });
      return new Response(fs.readFileSync(path.join(root, text)), { status: 200 });
    }
    const target = new URL(text);
    assert.equal(target.host, resource, 'NUI must only call its own resource');
    const route = target.pathname.slice(1);
    const body = JSON.parse(options.body || '{}');
    sent.push({ route, body });
    let value = responses[route] || { ok: true };
    if (route === 'tabletCapabilities') value = feature();
    if (route === 'tabletIncidentSettingsSave') {
      const current = responses.tabletIncidentSettings;
      if (!manager) value = { ok: false, error: 'forbidden' };
      else if (body.revision !== current.revision) value = { ok: false, error: '別の上官が設定を更新しました。' };
      else {
        value = { ...current, ...body, names: { ...current.names, ...body.names }, revision: current.revision + 1 };
        responses.tabletIncidentSettings = value;
      }
    }
    if (route === 'tabletProgressTheme') {
      assert.equal(body.revision, revision);
      revision += 1;
      value = { ...feature(true, body.theme), theme: body.theme };
    }
    if (route === 'tabletClose') window.postMessage({ action: 'tablet:close' });
    if (!['tabletReady', 'tabletOpened', 'tabletClose', 'tabletRequestAck', 'tabletRecoveries'].includes(route)) {
      value = { ...value, requestId: 'job:' + sent.length, requestStatus: 'complete' };
    }
    return new Response(JSON.stringify(value), { status: 200 });
  };
  const context = vm.createContext(window);
  const cache = new Map();
  async function get(file) {
    if (cache.has(file)) return cache.get(file);
    const module = new vm.SourceTextModule(fs.readFileSync(file, 'utf8'), {
      context, identifier: file,
      importModuleDynamically: async (specifier, parent) => {
        const loaded = await get(path.resolve(path.dirname(parent.identifier), specifier));
        await loaded.evaluate(); return loaded;
      },
    });
    cache.set(file, module);
    await module.link((specifier, parent) => get(path.resolve(path.dirname(parent.identifier), specifier)));
    return module;
  }
  const bootstrap = await get(path.join(root, 'js/bootstrap.js'));
  await bootstrap.evaluate();
  const wait = () => new Promise((resolve) => setTimeout(resolve, 20));
  for (let i = 0; i < 10; i += 1) {
    await wait();
    if (window.document.querySelectorAll('.tablet-page').length === 12 || missing) break;
  }
  return { window, document: window.document, sent, wait, feature, timers, cache, responses };
}

(async () => {
  const r = await start(); const { document: d, window: w, wait } = r;
  assert.equal(d.getElementById('tablet-bootstrap-status').hidden, true, d.getElementById('tablet-bootstrap-status').textContent);
  assert.equal(d.getElementById('tablet').hidden, true, 'NUI must not open by itself');
  assert.equal([...r.cache.keys()].some((file) => file.endsWith('/preview.js')), false, 'Production must never initialize the mock backend');
  assert.equal(d.documentElement.classList.contains('in-game'), true);
  w.postMessage({ action: 'tablet:open', generation: 'session:1' }); await wait();
  assert.equal(d.getElementById('tablet').hidden, false);
  assert.equal(d.getElementById('tablet-progress-settings').hidden, true, 'Missing progress module must hide its setting');
  assert.ok(r.sent.some((call) => call.route === 'tabletOpened' && call.body.generation === 'session:1'));
  assert.ok(r.sent.some((call) => call.route === 'tabletRequestAck'));
  d.querySelector('[data-page="incidents"]').click(); await wait();
  assert.equal(d.querySelectorAll('.op-radio-entry').length, 18);
  assert.equal(d.querySelectorAll('#op-incident-list .op-radio-entry').length, 1);
  assert.equal(d.querySelectorAll('#op-incident-idle-list .op-radio-entry').length, 17);
  assert.equal(d.getElementById('op-incident-idle').hasAttribute('open'), false);
  assert.equal(d.getElementById('op-incident-settings-toggle').hidden, true);
  assert.equal(d.querySelector('#op-incident-list .op-radio-summary > span').textContent, 'ばんじぇ ( 警察 )');
  assert.equal(d.querySelectorAll('details.op-radio-entry').length, 1);
  assert.deepEqual([...d.querySelectorAll('.op-radio-members h3')].map((el) => el.textContent), ['PD（1人）', 'EMS（1人）']);
  d.getElementById('op-incident-return').click(); await wait();
  assert.ok(r.sent.some((call) => call.route === 'tabletIncidentJoin' && call.body.freq === 2));
  for (const page of ['expenses', 'charts', 'shop', 'personnel', 'settings']) {
    d.querySelector(`[data-page="${page}"]`).click(); await wait();
    assert.equal(d.getElementById('tablet-' + page).hidden, false, page);
  }
  assert.equal(d.querySelectorAll('#tablet-shop-items article').length, 1);
  assert.equal(d.querySelector('#tablet-shop-items img').src, 'https://example.test/kit.png');
  w.postMessage({ action: 'tablet:capabilities', capabilities: r.feature(true, 'blue') });
  assert.equal(d.getElementById('tablet-progress-settings').hidden, false);
  assert.equal(d.getElementById('tablet-progress-theme').value, 'blue');
  d.getElementById('tablet-progress-theme').dispatchEvent(new w.Event('change')); await wait();
  assert.ok(r.sent.some((call) => call.route === 'tabletProgressTheme' && call.body.theme === 'blue' && call.body.revision === 0));
  d.getElementById('tablet-admin-link').click(); await wait();
  assert.equal(d.querySelectorAll('#tablet-resource-list li')[0].querySelectorAll('button').length, 0, 'Protection is supplied by the provider');
  d.getElementById('tablet-home-button').click(); await wait(); assert.equal(d.getElementById('tablet').hidden, true);
  const officer = await start({ manager: true, configName: '宝石店強盗' });
  const od = officer.document;
  officer.window.postMessage({ action: 'tablet:open', generation: 'officer:1' }); await officer.wait();
  od.querySelector('[data-page="incidents"]').click(); await officer.wait();
  assert.equal(od.getElementById('op-incident-settings-toggle').hidden, false);
  assert.equal(od.querySelector('#op-incident-list .op-radio-summary > span').textContent, 'ばんじぇ ( 宝石店強盗 )');
  od.getElementById('op-incident-settings-toggle').click();
  assert.equal(od.querySelectorAll('#op-incident-names input').length, 18);
  od.querySelector('#op-incident-names input[data-frequency="3"]').value = '銀行';
  od.getElementById('op-incident-idle').setAttribute('open', '');
  od.getElementById('op-incident-refresh').click(); await officer.wait();
  assert.equal(od.querySelector('#op-incident-names input[data-frequency="3"]').value, '銀行', 'Refresh must retain draft input');
  assert.equal(od.getElementById('op-incident-idle').hasAttribute('open'), true, 'Refresh must retain idle-menu state');
  od.getElementById('op-incident-settings-form').dispatchEvent(new officer.window.Event('submit', { cancelable: true })); await officer.wait();
  assert.ok(officer.sent.some((call) => call.route === 'tabletIncidentSettingsSave' && call.body.revision === 0 && call.body.names['3'] === '銀行'));
  assert.equal(od.querySelector('#op-incident-list .op-radio-summary > span').textContent, 'ばんじぇ ( 銀行 )');
  // 保存後の再保存は新revisionを使う。
  od.querySelector('#op-incident-names input[data-frequency="3"]').value = '宝石店強盗';
  od.getElementById('op-incident-settings-form').dispatchEvent(new officer.window.Event('submit', { cancelable: true })); await officer.wait();
  assert.ok(officer.sent.some((call) => call.route === 'tabletIncidentSettingsSave' && call.body.revision === 1));
  // 無線側の通常名なら設定名だけ。使用中でなくなったら右側へ移る。
  officer.responses.tabletIncidents.channels[2].title = '警察';
  od.getElementById('op-incident-refresh').click(); await officer.wait();
  assert.equal(od.querySelector('#op-incident-list .op-radio-summary > span').textContent, '宝石店強盗');
  // 別の上官の更新を受け取っても入力を壊さず、古いrevisionでの保存エラーを表示する。
  officer.responses.tabletIncidentSettings.revision += 1;
  od.getElementById('op-incident-refresh').click(); await officer.wait();
  od.getElementById('op-incident-settings-form').dispatchEvent(new officer.window.Event('submit', { cancelable: true })); await officer.wait();
  assert.match(od.getElementById('op-incident-settings-status').textContent, /別の上官/);
  officer.responses.tabletIncidents.channels[2].count = 0;
  od.getElementById('op-incident-refresh').click(); await officer.wait();
  assert.equal(od.querySelectorAll('#op-incident-list .op-radio-entry').length, 0);
  assert.equal(od.querySelectorAll('#op-incident-idle-list .op-radio-entry').length, 18);
  // 使用中の小数番号は独立表示し、設定名は所属する整数帯を使う。
  officer.responses.tabletIncidents.channels.push({ freq: 3.1, title: '別班', count: 1, pd: [], ems: [], joinable: true });
  od.getElementById('op-incident-refresh').click(); await officer.wait();
  assert.equal(od.querySelector('#op-incident-list .op-radio-summary > span').textContent, '別班 ( 宝石店強盗 )');
  officer.responses.tabletIncidents.channels[2].restricted = true;
  officer.responses.tabletIncidents.channels[2].title = 'PRIVATE_TITLE';
  officer.responses.tabletIncidents.channels[2].count = 9;
  od.getElementById('op-incident-refresh').click(); await officer.wait();
  assert.equal(od.getElementById('op-incident-idle-list').textContent.includes('PRIVATE_TITLE'), false);
  officer.responses.tabletIncidentSettings.canManage = false;
  od.getElementById('op-incident-refresh').click(); await officer.wait();
  assert.equal(od.getElementById('op-incident-settings-toggle').hidden, true);
  assert.equal(od.getElementById('op-incident-settings').hidden, true);
  const preview = await start({ preview: true });
  assert.equal(preview.document.documentElement.classList.contains('is-preview'), true);
  assert.equal(preview.document.getElementById('tablet').hidden, false);
  const missing = await start({ missing: true });
  assert.equal(missing.document.getElementById('tablet-bootstrap-status').hidden, false);
  assert.equal(missing.document.querySelectorAll('.tablet-page').length, 0);
  assert.equal(missing.sent.length, 0, 'No native calls before all HTML fragments load');
  console.log('UI checks passed: syntax, CSS parsing, JS isolation, NUI/preview separation, route forwarding, settings capability, acknowledgments, navigation, error handling');
})().catch((error) => { console.error(error.stack); process.exitCode = 1; });
