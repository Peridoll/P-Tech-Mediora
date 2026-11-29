// 実際のCore UIをモックDOM・仮想時計で動かし、3秒の更新と通常表示の復元を検証する。
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const path = require('node:path');
const elements = new Map();
function element(id) {
    if (elements.has(id)) return elements.get(id);
    const value = {
        className: id === 'action-panel' ? 'action-panel is-hidden' : '',
        style: { setProperty() {} },
        addEventListener() {}, replaceChildren() {}, appendChild() {}, setAttribute() {},
        getBoundingClientRect() { return { left: 0, top: 0, right: 400, bottom: 200, width: 400, height: 200 }; },
    };
    const classes = () => new Set(value.className.split(/\s+/).filter(Boolean));
    value.classList = {
        contains(name) { return classes().has(name); },
        add(name) { const c = classes(); c.add(name); value.className = [...c].join(' '); },
        remove(name) { const c = classes(); c.delete(name); value.className = [...c].join(' '); },
        toggle(name, force) { this[force ?? !this.contains(name) ? 'add' : 'remove'](name); },
    };
    elements.set(id, value);
    return value;
}
let now = 0, timerId = 0;
const timers = new Map();
function advance(ms) {
    now += ms;
    for (const [id, timer] of [...timers]) {
        if (timer.at <= now) { timers.delete(id); timer.fn(); }
    }
}
const listeners = {};
const window = { innerWidth: 1920, innerHeight: 1080, addEventListener(name, fn) { listeners[name] = fn; } };
window.parent = window;
const context = vm.createContext({
    window, console,
    document: { getElementById: element, createElement: () => element('new-' + elements.size) },
    ResizeObserver: class { observe() {} }, matchMedia: () => ({ matches: true }),
    setTimeout(fn, ms) { const id = ++timerId; timers.set(id, { fn, at: now + ms }); return id; },
    clearTimeout(id) { timers.delete(id); },
});
vm.runInContext(fs.readFileSync(path.join(__dirname, '../../main/ui/app.js'), 'utf8'), context);
const send = data => listeners.message({ data });
const panel = element('action-panel');
const voice = text => send({ action: 'voiceRange', text });
const hidden = () => panel.classList.contains('is-hidden');
const minimized = () => panel.classList.contains('is-minimized');
const setPanel = (id, text, temporaryExpand = false) => send({ action: 'setPanel', id, panel: { title: id, text, temporaryExpand } });
voice('通常（3 m）');
assert(!hidden() && !minimized());
assert.equal(element('switchHint').textContent, '/voicecheck で表示切替');
advance(2000);
voice('叫び（10 m）');
assert.equal(element('message').textContent, '叫び（10 m）');
advance(1000); // 最初の変更から3秒でも、再変更からは1秒なので閉じない。
assert(!hidden());
advance(1999);
assert(!hidden());
advance(1);
assert(hidden());
setPanel('marine', '待機中');
assert(minimized());
voice('ミュート（0 m）');
advance(3000);
assert(minimized() && !hidden());
assert.equal(element('message').textContent, '待機中');
setPanel('rescue', '救助待機');
send({ action: 'nextTab' });
const originalTitle = element('title').textContent;
voice('ささやき（1.5 m）');
advance(3000);
assert(!minimized());
assert.equal(element('title').textContent, originalTitle);
send({ action: 'clearPanels' });
setPanel('marine', '待機中');
voice('通常（3 m）');
setPanel('rescue', '救助可能', true);
assert.equal(element('title').textContent, 'ボイス範囲');
advance(3000);
assert(!minimized());
assert.equal(element('message').textContent, '救助可能');
voice('通常（3 m）');
send({ action: 'voiceRange', clear: true });
assert.equal(element('message').textContent, '救助可能');
voice('通常（3 m）');
send({ action: 'clearPanels' });
advance(3000);
assert(hidden());
console.log('PASS: voice updates, resettable 3-second expiry, hidden/minimized/expanded restoration, concurrent Rescue panel, clear');

// 通常パネルがなくても、インベントリ内で位置調整へ入れるサンプルを表示する。
send({ action: 'panelInventory', open: true });
assert(!hidden() && minimized());
assert(panel.classList.contains('is-position-marker'));
assert(panel.classList.contains('is-position-preview'));
assert.equal(panel.style.left, '3.2vh');
assert.equal(panel.style.right, 'auto');
assert.equal(element('title').textContent, 'パネルの位置調整');
voice('通常（3 m）');
assert.equal(element('title').textContent, 'ボイス範囲');
assert.equal(panel.style.left, '');
advance(3000);
assert(panel.classList.contains('is-position-preview'));
assert(minimized());
send({ action: 'panelPosition', position: { right: .2, top: .3 }, editing: true, inventory: true, session: 1 });
assert(!minimized() && panel.classList.contains('is-position-compact'));
assert.equal(element('message').textContent, 'ドラッグして移動');
assert.equal(panel.style.left, '');
assert.equal(panel.style.right, '384px');
assert.equal(panel.style.top, '324px');
send({ action: 'panelPosition', position: { right: .2, top: .3 }, editing: false });
assert(minimized() && panel.classList.contains('is-position-marker'));
assert(!panel.classList.contains('is-position-compact'));
send({ action: 'panelInventory', open: false });
assert(hidden());
send({ action: 'panelInventory', open: true });
assert.equal(panel.style.right, '384px');
setPanel('marine', '実際のパネル');
assert(!panel.classList.contains('is-position-preview'));
assert.equal(element('title').textContent, 'marine');
assert(minimized() && panel.classList.contains('is-position-marker'));
send({ action: 'panelPosition', position: { right: .2, top: .3 }, editing: true, inventory: true, session: 2 });
assert(!minimized() && panel.classList.contains('is-position-compact'));
assert.equal(element('message').textContent, 'ドラッグして移動');
send({ action: 'panelPosition', position: { right: .2, top: .3 }, editing: false });
assert(minimized());
assert.equal(element('message').textContent, '実際のパネル');
send({ action: 'nextTab' });
assert(!minimized());
send({ action: 'panelPosition', position: { right: .2, top: .3 }, editing: true, inventory: true, session: 3 });
assert(!panel.classList.contains('is-position-compact'));
assert.equal(element('message').textContent, '実際のパネル');
send({ action: 'panelPosition', position: { right: .2, top: .3 }, editing: false });
assert(!minimized());
send({ action: 'panelInventory', open: false });
assert(!hidden());
assert(!panel.classList.contains('is-position-marker'));
console.log('PASS: inventory marker, compact hover editing, minimized/expanded restoration, saved position, voice coexistence, real-panel replacement, close');
