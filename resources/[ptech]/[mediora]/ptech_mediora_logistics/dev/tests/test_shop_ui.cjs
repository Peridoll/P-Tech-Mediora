// node dev/tests/test_shop_ui.cjs: Coreの実際の通販処理をDOM模擬で確認する。
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const source = fs.readFileSync(path.resolve(__dirname, '../../../ptech_mediora_core/main/ui/tablet.js'), 'utf8');
const start = source.indexOf('    const shopCart =');
const end = source.indexOf('    let announcementRevision', start);
assert(start >= 0 && end > start);
function node(tag = 'div') {
    return { tag, children: [], listeners: {}, dataset: {}, style: {}, value: '', hidden: false,
        classList: { toggle() {}, remove() {} },
        get childElementCount() { return this.children.length; },
        get valueAsNumber() { return Number(this.value); },
        append(...children) { this.children.push(...children); },
        replaceChildren(...children) {
            this.children = children;
            if (this.tag === 'select') this.value = children[0]?.value || '';
        },
        setAttribute(key, value) { this[key] = value; },
        addEventListener(name, fn) { (this.listeners[name] ??= []).push(fn); },
        contains() { return false; }, remove() {}, blur() {},
    };
}
const nodes = {};
const element = id => nodes[id] ??= node(['shop-method', 'shop-hospital'].includes(id) ? 'select' : 'div');
element('shop-method').value = 'hospital';
const purchases = [];
let failPurchase = false;
const context = vm.createContext({ opened: true, request: 1, page: 'shop', element,
    document: { createElement: node, addEventListener() {} }, window: { addEventListener() {} },
    Option: function(label, value) { return { label, value }; },
    post: async (route, data) => {
        if (route === 'tabletShopPlace') {
            purchases.push(data);
            return failPurchase ? { ok: false, error: '試験用決済エラー' } : { ok: true, id: purchases.length };
        }
        // limitフィールドを返さなくても商品追加・購入を止めない。
        return { ok: true, items: [{ id: 'tool', label: '包帯', price: 10000, available: true }],
            hospitals: [{ id: 'pillbox', label: '個人ロッカー' }], orders: [], instantMultiplier: 1 };
    },
});
vm.runInContext(source.slice(start, end) + '\nglobalThis.shop = { loadShop, updateShopQuantity, quantity: shopQuantity };', context);
async function run() {
    await context.shop.loadShop();
    assert.equal(element('shop-place').disabled, true, '空カートは購入不可');
    context.shop.updateShopQuantity('tool', 150);
    assert.equal(context.shop.quantity(), 150, '100個を超えて追加できる');
    assert.equal(element('shop-place').disabled, false, '有効な注文で購入ボタンが有効');
    const collectInputs = n => [n, ...n.children.flatMap(collectInputs)].filter(n => n.tag === 'input');
    const quantityInput = collectInputs(element('shop-cart'))[0];
    assert.equal(quantityInput.max, undefined, '数量欄に購入上限を設定しない');
    quantityInput.value = '300000';
    quantityInput.listeners.change[0]();
    assert.equal(context.shop.quantity(), 300000, '数量入力を反映');
    assert.equal(element('shop-place').disabled, false, '大量入力後も購入ボタン有効');
    context.shop.updateShopQuantity('tool', Infinity);
    assert.equal(context.shop.quantity(), 300000, '非数値で有効なカートを壊さない');
    const buy = element('shop-place').listeners.click[0];
    const buying = buy();
    await buy();
    await buying;
    assert.equal(purchases.length, 1, '連打で二重送信しない');
    assert.equal(purchases[0].cart.tool, 300000);
    assert.equal(purchases[0].total, 3000000000, '21億円超の合計も送信できる');
    assert.equal(context.shop.quantity(), 0, '成功後にカートを空にする');
    context.shop.updateShopQuantity('tool', 200);
    failPurchase = true;
    await buy();
    assert.equal(context.shop.quantity(), 200, '決済失敗時はカートを維持');
    assert.equal(element('shop-place').disabled, false, '決済失敗後も操作可能');
    assert.equal(element('shop-status').textContent, '試験用決済エラー');
    console.log('PASS shop UI: unlimited quantity / quantity input / checkout enabled / no duplicate / error recovery');
}
run().catch(error => { console.error(error); process.exitCode = 1; });
