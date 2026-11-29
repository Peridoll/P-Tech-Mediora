// node dev/tests/test_point_counts.cjs: 実際のCore描画関数をDOM模擬で検証する。
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const source = fs.readFileSync(path.resolve(__dirname, '../../../ptech_mediora_core/main/ui/tablet.js'), 'utf8');
const start = source.indexOf('    let logisticsRequest =');
const end = source.indexOf("    element('logistics-debug').addEventListener", start);
assert(start >= 0 && end > start, 'Core取得/描画関数が見つかりません');
const node = () => ({ children: [], textContent: '', hidden: false,
    append(...children) { this.children.push(...children); },
    replaceChildren(...children) { this.children = children; } });
const nodes = {};
const pending = [];
const context = vm.createContext({ opened: true, request: 1, logisticsDebug: false,
    document: { createElement: node }, element: id => nodes[id] ??= node(),
    post: () => new Promise(resolve => pending.push(resolve)) });
vm.runInContext(source.slice(start, end) + '\nglobalThis.refresh = loadLogisticsSettings;', context);
const value = (counts, dailyCounts) => ({ ok: true, manager: true, counts, dailyCounts });
const cells = column => nodes['logistics-counts'].children.map(row => row.children[column].textContent);
async function run() {
    // 画像のケース: 登録数は欠番ありobject、抽選枠は連番array。
    let refresh = context.refresh(1);
    pending.shift()(value({ 1: 15, 2: 17, 3: 4, 4: 3 }, [10, 9, 6, 3, 2]));
    await refresh;
    assert.deepEqual(cells(1), ['15か所', '17か所', '4か所', '3か所', '0か所', '39か所']);
    assert.deepEqual(cells(2), ['10か所', '9か所', '6か所', '3か所', '2か所', '30か所']);
    // 難易度5の登録により登録数自体がarrayへ変わってもずれない。
    refresh = context.refresh(1);
    assert.equal(nodes['logistics-counts'].children.length, 0, '古い数値を消す');
    pending.shift()(value([15, 17, 4, 3, 1], { 1: 10, 2: 9, 3: 6, 4: 3, 5: 2 }));
    await refresh;
    assert.deepEqual(cells(1), ['15か所', '17か所', '4か所', '3か所', '1か所', '40か所']);
    assert.equal(cells(2)[5], '30か所');
    const old = context.refresh(1), latest = context.refresh(1);
    const oldResolve = pending.shift(), latestResolve = pending.shift();
    latestResolve(value({ 1: 20 }, [10, 9, 6, 3, 2]));
    await latest;
    oldResolve(value({ 1: 1 }, [10, 9, 6, 3, 2]));
    await old;
    assert.equal(cells(1)[0], '20か所', '遅れた応答は新しい数を上書きしない');
    console.log('PASS point counts: mixed object/array / grade 5 / totals / refresh / stale response');
}
run().catch(error => { console.error(error); process.exitCode = 1; });
