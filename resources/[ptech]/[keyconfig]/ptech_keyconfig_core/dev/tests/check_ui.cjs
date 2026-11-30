// 実ブラウザでNUI通信をモックする確認。FiveM実機試験ではありません。
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const runtimeModules = path.resolve(path.dirname(process.execPath), '../node_modules');
const { chromium } = require(require.resolve('playwright', { paths: [runtimeModules] }));
const ui = path.resolve(__dirname, '../../main/ui');

(async () => {
  const browser = await chromium.launch({
    executablePath: process.env.KEYCONFIG_BROWSER || 'C:/Program Files/Google/Chrome/Application/chrome.exe',
    headless: true,
  });
  try {
    const page = await browser.newPage({ viewport: { width: 1280, height: 720 } });
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    const requests = [];
    let revision = 0;
    let rejectSave = false;
    let keys = {
      toggle: { mapper: 'keyboard', key: '' }, vision: { mapper: 'keyboard', key: '' },
      zoomIn: { mapper: 'keyboard', key: '' }, zoomOut: { mapper: 'keyboard', key: '' },
    };
    const defaults = structuredClone(keys);
    const descriptor = () => ({ revision, keys, actions: Object.keys(keys), labels: {
      toggle: 'カメラ起動・終了', vision: '映像モード切替', zoomIn: '拡大', zoomOut: '縮小',
    } });
    const group = () => ({ id: 'mediora.helicam', title: '<img src=x> ヘリカメラ', token: 1, data: descriptor() });
    await page.addInitScript(() => { window.GetParentResourceName = () => 'ptech_keyconfig_core'; });
    await page.route('https://keyconfig.test/**', route => {
      const file = new URL(route.request().url()).pathname.slice(1) || 'index.html';
      const type = file.endsWith('.js') ? 'application/javascript' : file.endsWith('.css') ? 'text/css' : 'text/html';
      return route.fulfill({ contentType: type, body: fs.readFileSync(path.join(ui, file)) });
    });
    await page.route('https://ptech_keyconfig_core/**', async route => {
      const action = new URL(route.request().url()).pathname;
      const request = route.request().postDataJSON();
      requests.push({ action, request });
      let result = {};
      if (action === '/save') {
        if (rejectSave || request.revision !== revision) result = { error: '設定が更新されています。' };
        else {
          keys = request.reset ? structuredClone(defaults) : request.keys;
          revision++;
          result = descriptor();
        }
      } else if (action === '/refresh') result = { groups: [group()] };
      else if (action === '/close') await page.evaluate(() => window.postMessage({ type: 'close' }, '*'));
      await route.fulfill({ contentType: 'application/json', body: JSON.stringify(result) });
    });
    await page.goto('https://keyconfig.test/');
    assert.equal(await page.locator('#panel').isVisible(), false);
    const send = data => page.evaluate(data => window.postMessage(data, '*'), data);
    await send({ type: 'open', groups: [group()] });
    await page.locator('select').first().waitFor();
    assert.equal(await page.locator('#panel img').count(), 0, '表示名はHTMLとして実行しない');
    await page.locator('select').first().selectOption({ label: 'G' });
    await page.getByRole('button', { name: '保存', exact: true }).click();
    await page.getByText('保存しました。', { exact: true }).waitFor();
    assert.equal(keys.toggle.key, 'G');
    await page.locator('select').first().selectOption({ label: 'H' });
    await send({ type: 'changed' });
    await page.getByRole('status').first().getByText('連携状態・設定が変わりました。', { exact: false }).waitFor();
    assert.equal(await page.locator('select').first().inputValue(), String((await page.locator('select').first().locator('option').allTextContents()).indexOf('H')));
    await page.getByRole('button', { name: '保存', exact: true }).click();
    await page.waitForFunction(() => document.querySelector('.status').textContent === '保存しました。');
    assert.equal(revision, 2, '連続保存に最新revisionを使用する');
    assert.equal(requests.filter(item => item.action === '/save')[1].request.revision, 1);
    rejectSave = true;
    await page.getByRole('button', { name: '保存', exact: true }).click();
    await page.getByText('設定が更新されています。', { exact: true }).waitFor();
    rejectSave = false;
    await page.getByRole('button', { name: '初期値に戻す', exact: true }).click();
    await page.getByText('初期値に戻しました。', { exact: true }).waitFor();
    assert.equal(keys.toggle.key, '');
    await page.getByRole('button', { name: '再取得', exact: true }).click();
    await page.waitForFunction(() => document.getElementById('notice').textContent === '');
    await page.keyboard.press('Escape');
    await page.locator('#panel').waitFor({ state: 'hidden' });
    await send({ type: 'open', groups: [] });
    await page.getByText('利用できる連携機能がありません。').waitFor();
    await page.setViewportSize({ width: 640, height: 480 });
    const box = await page.locator('#panel').boundingBox();
    assert(box.x >= 0 && box.x + box.width <= 640);
    assert.deepEqual(errors, []);
    console.log('PASS: 初期非表示、4操作、保存、連続revision、競合拒否、入力保持、初期化、再取得、Esc、空一覧、狭い画面、表示名の無害化');
  } finally { await browser.close(); }
})().catch(error => { console.error(error); process.exitCode = 1; });
