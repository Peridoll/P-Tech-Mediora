// 実HUDスクリプトを最小DOMモックで検証。FiveM・ブラウザ描画の試験ではありません。
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const rootPath = path.resolve(__dirname, '../..');
const ui = path.join(rootPath, 'main/ui');
class Element {
  constructor(tag) {
    this.tagName = tag; this.children = []; this.style = {}; this.hidden = false;
    this.textContent = ''; this.attributes = {};
  }
  append(...children) {
    for (const child of children) { child.parent = this; this.children.push(child); }
  }
  replaceChildren(...children) { this.children = []; this.append(...children); }
  setAttribute(name, value) { this.attributes[name] = value; }
  remove() { this.parent.children = this.parent.children.filter(child => child !== this); }
}
const body = new Element('body');
const listeners = [];
const context = vm.createContext({
  document: { body, createElement: tag => new Element(tag) },
  window: { addEventListener(name, listener) { if (name === 'message') listeners.push(listener); } },
});
for (const file of ['helicam.js', 'helicam-scan.js']) {
  vm.runInContext(fs.readFileSync(path.join(ui, file), 'utf8'), context, { filename: file });
}
const send = data => listeners.forEach(listener => listener({ data }));
const hud = body.children.find(node => node.id === 'mediora-helicam');
const scan = body.children.find(node => node.id === 'mediora-helicam-scan');
const field = scan.children[0];
assert.equal(hud.hidden, true, '起動直後のHUDは非表示');
assert.equal(scan.hidden, true, '起動直後の黒背景は非表示');
send({ action: 'tablet:open' });
assert.equal(scan.hidden, true, '無関係なNUI通知では開かない');
for (const [vision, label] of ['通常映像', '暗視', 'サーマル', '人物透過スキャン'].entries()) {
  send({ action: 'helicam:show', data: { vision, zoom: 2, heading: 90, altitude: 120, mode: 'standard' } });
  assert.equal(hud.hidden, false);
  assert.equal(hud.children[0].children[1].textContent, label);
}
const point = { x: .5, y: .5, size: 3 };
send({ action: 'helicam:scan', active: true, points: [point] });
assert.equal(scan.hidden, false);
assert.equal(scan.attributes['data-overlay'], 'false', 'ヘリ第4モードは従来の背景');
send({ action: 'helicam:scan', active: true, overlay: true, points: [point] });
assert.equal(scan.attributes['data-overlay'], 'true', 'ヘルメットは透過オーバーレイ');
assert.equal(field.children.length, 1);
const orb = field.children[0];
send({ action: 'helicam:scan', active: true, points: [{ x: .6, y: .4, size: 2 }, { x: NaN, y: .2, size: 1 }] });
assert.equal(field.children.length, 1, '不正な座標は描画しない');
assert.equal(field.children[0], orb, '位置更新では既存の光を再利用');
assert.equal(orb.style.left, '60%');
send({ action: 'helicam:scan', active: true, points: [] });
assert.equal(field.children.length, 0, '古い対象の光を消去');
send({ action: 'helicam:scan', active: true, points: [point] });
send({ action: 'helicam:hide' });
assert.equal(hud.hidden, true);
assert.equal(scan.hidden, true, 'HUD終了で黒背景も消去');
assert.equal(field.children.length, 0);
send({ action: 'helicam:scan', active: true, points: [point] });
send({ action: 'helicam:scan', active: false });
assert.equal(scan.hidden, true, 'スキャン終了通知で黒背景を消去');
assert.equal(field.children.length, 0);
send({ action: 'helicam:scan', active: 'false', points: [point] });
assert.equal(scan.hidden, true, 'boolean true以外では開かない');
const html = fs.readFileSync(path.join(ui, 'index.html'), 'utf8');
assert.doesNotMatch(html, /<style>/, 'CSSをHTMLから分離');
assert.match(fs.readFileSync(path.join(ui, 'helicam.css'), 'utf8'), /background:\s*transparent\s*!important/);
assert.match(fs.readFileSync(path.join(ui, 'helicam-scan.css'), 'utf8'), /\[hidden\]\s*\{\s*display:\s*none\s*!important/);
assert.match(fs.readFileSync(path.join(ui, 'helicam-scan.css'), 'utf8'), /\[data-overlay="true"\]\s*\{\s*background:\s*transparent;/);
const manifest = fs.readFileSync(path.join(rootPath, 'fxmanifest.lua'), 'utf8');
for (const [, file] of manifest.matchAll(/'([^']+\.(?:lua|html|js|css))'/g)) {
  if (!file.includes('*') && !file.startsWith('@')) {
    assert.equal(fs.existsSync(path.join(rootPath, file)), true, 'manifest参照: ' + file);
  }
}
assert.ok(manifest.indexOf("'main/server/helicam.lua'") < manifest.indexOf("'main/server/helicam_scan.lua'"));
console.log('PASS: 初期非表示、4モード、座標更新・消去、終了時の黒背景消去、CSS分離、manifest参照');
