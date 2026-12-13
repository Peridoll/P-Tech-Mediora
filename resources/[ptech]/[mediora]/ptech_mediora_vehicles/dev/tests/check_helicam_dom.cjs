// 描画エンジンを使わず、実HTMLとHUDスクリプトのDOM・イベント動作を確認する。
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { parseHTML } = require(process.env.HELICAM_LINKEDOM || 'linkedom');
const postcss = require(process.env.HELICAM_POSTCSS || 'postcss');
const ui = path.resolve(__dirname, '../../main/ui');
const { document } = parseHTML(fs.readFileSync(path.join(ui, 'index.html'), 'utf8'));
const messages = [];
const context = vm.createContext({ document, window: {
  addEventListener(name, fn) { if (name === 'message') messages.push(fn); },
} });
vm.runInContext(fs.readFileSync(path.join(ui, 'helicam.js'), 'utf8'), context);
vm.runInContext(fs.readFileSync(path.join(ui, 'helicam-scan.js'), 'utf8'), context);
const send = data => messages.forEach(fn => fn({ data }));
const root = document.getElementById('mediora-helicam');
assert.ok(root.hidden);
send({ action: 'helicam:show', data: { vision: 2, zoom: 3.4, heading: 120, altitude: 300, mode: 'standard' } });
assert.equal(root.hidden, false);
assert.match(root.querySelector('.hc-header span').textContent, /サーマル/);
assert.match(root.querySelector('.hc-metrics').textContent, /3.4×.*120°.*300 m/);
assert.match(root.querySelector('.hc-help').textContent, /FiveM/);
assert.equal(document.getElementById('app'), null);
send({ action: 'helicam:show', data: { vision: 1, zoom: NaN, mode: 'dedicated',
  keys: { toggle: '<img src=x onerror=alert(1)>', vision: 'MOUSE_RIGHT', zoomIn: 'IOM_WHEEL_UP', zoomOut: 'IOM_WHEEL_DOWN' } } });
assert.match(root.querySelector('.hc-header span').textContent, /暗視/);
assert.equal(root.querySelectorAll('img').length, 0);
assert.match(root.querySelector('.hc-metrics').textContent, /0.0×/);
assert.match(root.querySelector('.hc-help').textContent, /右クリック.*ホイール上/);
send({ action: 'charts:open', data: {} });
assert.equal(root.hidden, false);
send({ action: 'helicam:hide' });
assert.equal(root.hidden, true);
send({ action: 'helicam:show', data: { device: 'helmet', vision: 3, mode: 'dedicated',
  keys: { toggle: 'E', vision: 'MOUSE_RIGHT' } } });
assert.match(root.querySelector('.hc-header strong').textContent, /HELMET/);
assert.match(root.querySelector('.hc-header span').textContent, /人物透過/);
assert.doesNotMatch(root.querySelector('.hc-help').textContent, /ズーム/);
const scan = document.getElementById('mediora-helicam-scan');
assert.ok(scan.hidden);
send({ action: 'helicam:scan', active: true, points: [{ x: 0.5, y: 0.5, size: 3 }], status: '<b>検出</b>' });
assert.equal(scan.hidden, false);
assert.equal(scan.querySelectorAll('.hc-scan-orb').length, 1);
assert.equal(scan.querySelectorAll('b').length, 0);
const orb = scan.querySelector('.hc-scan-orb');
send({ action: 'helicam:scan', active: true, points: [{ x: 0.6, y: 0.4, size: 2 }, { x: NaN, y: 0.5, size: 1 }] });
assert.equal(scan.querySelectorAll('.hc-scan-orb').length, 1);
assert.equal(scan.querySelector('.hc-scan-orb'), orb);
assert.equal(orb.style.left, '60%');
send({ action: 'helicam:scan', active: true, points: [] });
assert.equal(scan.querySelectorAll('.hc-scan-orb').length, 0);
send({ action: 'helicam:scan', active: false });
assert.ok(scan.hidden);
postcss.parse(fs.readFileSync(path.join(ui, 'helicam.css'), 'utf8'));
postcss.parse(fs.readFileSync(path.join(ui, 'helicam-scan.css'), 'utf8'));
const scriptFiles = Array.from(document.querySelectorAll('script[src]'), node => node.getAttribute('src'));
assert.equal(scriptFiles.filter(file => file === 'helicam.js').length, 1);
console.log('HeriCam/Helmet HUD DOM: modes, markers, node reuse, stale clear, safe text, CSS syntax OK (no browser rendering)');
