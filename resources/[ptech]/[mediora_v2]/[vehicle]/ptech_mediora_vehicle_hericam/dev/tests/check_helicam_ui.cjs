// 実ブラウザで既存Medical画面との共存・表示切替を確認する。ゲーム映像は含まない。
const assert = require('node:assert/strict');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const { chromium } = require(process.env.HELICAM_PLAYWRIGHT || 'playwright');

(async () => {
  const browser = await chromium.launch({ headless: true, args: ['--no-sandbox'],
    ...(process.env.HELICAM_CHROMIUM ? { executablePath: process.env.HELICAM_CHROMIUM } : {}) });
  try {
    const page = await browser.newPage();
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    await page.goto(pathToFileURL(path.resolve(__dirname, '../../main/ui/index.html')).href);
    for (const size of [{ width: 1280, height: 720 }, { width: 1920, height: 1080 }]) {
      await page.setViewportSize(size);
      assert.equal(await page.locator('#mediora-helicam').isVisible(), false);
      await page.evaluate(() => window.dispatchEvent(new MessageEvent('message', {
        data: { action: 'helicam:show', data: { vision: 2, zoom: 4.5, heading: 123,
          altitude: 250, mode: 'standard', keys: {} } },
      })));
      assert.equal(await page.locator('#mediora-helicam').isVisible(), true);
      assert.match(await page.locator('.hc-header span').textContent(), /サーマル/);
      assert.match(await page.locator('.hc-metrics').textContent(), /4.5×/);
      assert.match(await page.locator('.hc-help').textContent(), /FiveM/);
      assert.equal(await page.locator('#app').count(), 0);
      const box = await page.locator('#mediora-helicam').boundingBox();
      assert.ok(box.x >= 0 && box.y >= 0 && box.x + box.width <= size.width);
      await page.evaluate(() => window.dispatchEvent(new MessageEvent('message', {
        data: { action: 'helicam:show', data: { vision: 1, zoom: 2, mode: 'dedicated',
          keys: { toggle: 'G', vision: 'MOUSE_RIGHT', zoomIn: 'IOM_WHEEL_UP', zoomOut: 'IOM_WHEEL_DOWN' } } },
      })));
      assert.match(await page.locator('.hc-help').textContent(), /G：終了.*右クリック/);
      await page.evaluate(() => window.dispatchEvent(new MessageEvent('message', { data: { action: 'helicam:hide' } })));
      assert.equal(await page.locator('#mediora-helicam').isVisible(), false);
    }
    // 人物スキャン・ヘルメット表示、光の再利用、座標消去、HTML混入を確認。
    for (const vision of [0, 1, 2, 3]) {
      await page.evaluate(vision => window.dispatchEvent(new MessageEvent('message', {
        data: { action: 'helicam:show', data: { device: 'helmet', vision, mode: 'dedicated',
          keys: { toggle: 'E', vision: 'MOUSE_RIGHT' } } },
      })), vision);
      assert.match(await page.locator('.hc-header strong').textContent(), /HELMET/);
      assert.doesNotMatch(await page.locator('.hc-help').textContent(), /ズーム/);
    }
    const sendScan = data => page.evaluate(data => window.dispatchEvent(new MessageEvent('message', {
      data: { action: 'helicam:scan', ...data },
    })), data);
    await sendScan({ active: true, status: '<img src=x onerror=alert(1)>', points: [
      { x: 0.5, y: 0.5, size: 3 }, { x: -1, y: 0.5, size: 2 },
    ] });
    assert.equal(await page.locator('#mediora-helicam-scan').isVisible(), true);
    assert.equal(await page.locator('.hc-scan-orb').count(), 1);
    assert.equal(await page.locator('#mediora-helicam-scan img').count(), 0);
    assert.equal(await page.locator('#mediora-helicam-scan').evaluate(el => getComputedStyle(el).backgroundColor), 'rgb(2, 8, 10)');
    await page.locator('.hc-scan-orb').evaluate(el => { el.dataset.reused = 'yes'; });
    await sendScan({ active: true, points: [{ x: 0.6, y: 0.4, size: 2 }] });
    assert.equal(await page.locator('.hc-scan-orb').getAttribute('data-reused'), 'yes');
    await sendScan({ active: true, points: [] });
    assert.equal(await page.locator('.hc-scan-orb').count(), 0);
    await sendScan({ active: false });
    assert.equal(await page.locator('#mediora-helicam-scan').isVisible(), false);
    assert.deepEqual(errors, []);
    console.log('HeriCam HUD: 720p/1080p, modes, hide/show, helmet, scan, orb reuse/clear, safe text OK');
  } finally { await browser.close(); }
})().catch(error => { console.error(error); process.exitCode = 1; });
