// パネル全体を読み込めなくした、短いLua文字列内の改行とコールバック重複を検出する。
// Luaパーサーの代替ではない。実機またはLua実行環境での検証は別途必要。
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const source = fs.readFileSync(path.join(__dirname, '../../main/client/action_panel.lua'), 'utf8');
let quote = null;
for (let i = 0; i < source.length; i++) {
    const ch = source[i];
    if (quote) {
        if (ch === '\\') { i++; continue; }
        assert(ch !== '\n' && ch !== '\r', 'Unescaped newline in Lua short string');
        if (ch === quote) quote = null;
    } else if (ch === '-' && source[i + 1] === '-') {
        while (i < source.length && source[i] !== '\n') i++;
    } else if (ch === "'" || ch === '"') quote = ch;
}
assert.equal(quote, null, 'Unterminated Lua short string');
const routes = [...source.matchAll(/RegisterNUICallback\('([^']+)'/g)].map(match => match[1]);
assert.equal(new Set(routes).size, routes.length, 'Duplicate NUI callback registration');
assert.equal((source.match(/local positionEditing = false/g) || []).length, 1);
assert(source.includes("send('panelInventory', { open = inventoryOpen })"));
console.log('PASS: Lua short-string scan, unique NUI callbacks, position state and inventory notification');
