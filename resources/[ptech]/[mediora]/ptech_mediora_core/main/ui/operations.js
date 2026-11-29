/* Core業務画面。金額・権限・状態はすべてサーバーから受け取り、表示側で権限を確定しない。 */
(() => {
    const $ = id => document.getElementById(id);
    const money = value => '¥' + Number(value || 0).toLocaleString('ja-JP');
    const date = value => new Date(Number(value) * 1000).toLocaleString('ja-JP');
    const labels = { incident: '事件対応', vehicle: '車両整備', other: 'その他', bonus: 'ボーナス' };
    const states = { pending: '審査待ち', returned: '差戻し', approved: '受取待ち', paid: '受取済み', withdrawn: '取下げ', paying: '支払結果の確認が必要', carried: '次回へ繰越済み' };
    const node = (tag, text, cls) => {
        const value = document.createElement(tag);
        if (text !== undefined) value.textContent = text;
        if (cls) value.className = cls;
        return value;
    };
    const button = (text, handler, cls) => {
        const value = node('button', text, cls || 'op-button'); value.type = 'button'; value.addEventListener('click', handler); return value;
    };
    const workLabels = { treatment: '治療', revive: '蘇生', maintenance: '整備', refuel: '給油', hospital: '院内作業', incident_small: '小型対応', incident_semi_medium: '準中型対応', incident_medium: '中型対応', incident_semi_large: '準大型対応', incident_large: '大型対応', incident_extra_large: '超大型対応', incident_special_large: '特殊大型対応' };
    let page, generation = 0, busy = false, timer;
    const status = message => { const el = $('op-' + page + '-status'); if (el) el.textContent = message; };
    const responseError = result => new Error(result?.error || '処理結果を確認できませんでした。更新して確認してください。');
    async function request(route, data = {}) {
        if (typeof GetParentResourceName !== 'function') throw new Error('この業務画面はFiveM内で利用してください。');
        const controller = new AbortController();
        const timeout = setTimeout(() => controller.abort(), 20000);
        try {
            const res = await fetch('https://' + GetParentResourceName() + '/' + route, {
                method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data), signal: controller.signal,
            });
            if (!res.ok) throw new Error('通信に失敗しました。');
            const result = await res.json();
            if (!result?.ok) throw responseError(result);
            return result;
        } finally { clearTimeout(timeout); }
    }
    async function act(fn) {
        if (busy) return;
        busy = true; const version = generation; status('処理中…');
        try { await fn(version); } catch (error) { if (version === generation) status(error.message); }
        finally { if (version === generation) busy = false; }
    }
    function confirmIn(container, text, label, fn) {
        container.querySelector('.op-confirm')?.remove();
        const box = node('section', undefined, 'op-confirm');
        box.append(node('p', text), button('キャンセル', () => box.remove()), button(label, () => act(fn), 'op-button op-primary'));
        container.append(box); box.scrollIntoView({ block: 'nearest' });
    }
    function datetime(value) {
        const d = new Date(value * 1000); return new Date(d - d.getTimezoneOffset() * 60000).toISOString().slice(0, 16);
    }
    function periodValues(prefix) {
        return { startAt: Math.floor(new Date($(prefix + '-start').value).getTime() / 1000), endAt: Math.floor(new Date($(prefix + '-end').value).getTime() / 1000) };
    }
    function setPeriod(prefix) {
        const now = new Date(), today = new Date(now); today.setHours(0, 0, 0, 0);
        $(prefix + '-start').value = datetime(today / 1000); $(prefix + '-end').value = datetime(now / 1000);
    }
    function mount(id, html) { $('tablet-' + id).innerHTML = html; }
    mount('expenses', `
        <div class="op-heading"><div><small>MEDIORA / EXPENSES</small><h1>経費申請</h1><p>申請から審査、受取まで</p></div><button id="op-expense-new" type="button">＋ 新規申請</button><button id="op-expense-refresh" type="button">更新</button></div>
        <nav class="op-tabs" aria-label="経費表示"><button data-op-tab="mine" type="button">自分の申請</button><button data-op-tab="review" id="op-expense-review" type="button" hidden>審査</button><button data-op-tab="receive" type="button">受取</button></nav>
        <div class="op-heading"><span id="op-expense-summary"></span><label id="op-expense-paid-label" hidden><input id="op-expense-paid" type="checkbox">受取済みを表示</label><button id="op-expense-all" type="button" hidden>一括受取</button></div>
        <p id="op-expenses-status" role="status"></p><div class="op-layout"><div id="op-expense-list" class="op-list"></div><article id="op-expense-detail" class="op-detail"></article></div>`);
    mount('incidents', `
        <div class="op-heading"><div><h1>事件対応</h1><p>1〜20番の無線一覧・タイトル・PD／EMS参加者</p></div><button id="op-incident-return" type="button">EMS無線へ戻る</button><button id="op-incident-refresh" type="button">更新</button></div>
        <p id="op-incidents-status" role="status"></p><div id="op-incident-list" class="op-radio-list"></div>`);
    mount('work', `
        <div class="op-heading"><h1>勤務記録・実績</h1><button id="op-work-refresh" type="button">集計</button></div>
        <div class="op-controls"><label>開始<input id="op-work-start" type="datetime-local" required></label><label>終了<input id="op-work-end" type="datetime-local" required></label><label id="op-work-all-label" hidden><input id="op-work-all" type="checkbox">所属隊員全員</label></div>
        <p id="op-work-status" role="status"></p><div id="op-work-summary" class="op-summary"></div><div id="op-work-rows"></div><h2>自分の勤務区間（最新200件）</h2><div id="op-work-segments"></div><h2>自分のMP履歴（最新200件）</h2><div id="op-work-points"></div>`);
    mount('bonus', `
        <div class="op-heading"><h1>ボーナス</h1><button id="op-bonus-refresh" type="button">更新</button></div><p id="op-bonus-status" role="status"></p>
        <div id="op-bonus-management" hidden><h2>期間と配分</h2><div class="op-controls"><label>開始<input id="op-bonus-start" type="datetime-local" required></label><label>終了<input id="op-bonus-end" type="datetime-local" required></label><label>1人あたり固定額<input id="op-bonus-fixed" type="number" min="0" max="2147483647" step="1" value="0"></label><label>按分原資（固定額とは別）<input id="op-bonus-pool" type="number" min="0" max="2147483647" step="1" value="0"></label><button id="op-bonus-calculate" type="button">配分を計算</button></div><div id="op-bonus-preview"></div><h2>確定した集計期間</h2><div id="op-bonus-batches"></div></div>
        <h2>自分のボーナス・受取履歴</h2><p>経費申請の「受取」タブからも受け取れます。</p><div id="op-bonus-awards"></div>`);
    let expenses, awards = [], expenseTab = 'mine', selected, composing = false, editing;
    const key = row => row.kind + ':' + row.id;
    const eligible = row => row.state === 'approved';
    function allRecords() { return [...(expenses?.records || []).map(r => ({ ...r, kind: 'expense' })), ...awards.map(r => ({ ...r, kind: 'bonus', category: 'bonus', title: 'ボーナス ' + r.batch, body: '固定 ' + money(r.fixed_amount) + ' ＋ 按分 ' + money(r.share) + ' ＋ 繰越 ' + money(r.carry), occurred_at: r.ended_at, history: [] }))]; }
    function visibleExpenses() {
        const rows = allRecords();
        if (expenseTab === 'receive') return rows.filter(r => r.citizenid === expenses.citizenid && (['approved', 'paying'].includes(r.state) || ($('op-expense-paid').checked && r.state === 'paid')));
        if (expenseTab === 'review') return rows.filter(r => r.kind === 'expense' && r.citizenid !== expenses.citizenid && r.state === 'pending');
        return rows.filter(r => r.kind === 'expense' && r.citizenid === expenses.citizenid);
    }
    async function loadExpenses(version = generation) {
        const [result, bonus] = await Promise.all([request('tabletExpenses'), request('tabletBonus')]);
        if (version !== generation || page !== 'expenses') return;
        expenses = result; awards = bonus.awards; renderExpenses(); status('最新500件の申請を表示しています。');
    }
    function renderExpenses() {
        if (!expenses) return;
        if (!expenses.reviewer && expenseTab === 'review') expenseTab = 'mine';
        $('op-expense-review').hidden = !expenses.reviewer;
        $('op-expense-paid-label').hidden = expenseTab !== 'receive'; $('op-expense-all').hidden = expenseTab !== 'receive';
        document.querySelectorAll('[data-op-tab]').forEach(el => el.classList.toggle('selected', el.dataset.opTab === expenseTab));
        const rows = visibleExpenses();
        if (!rows.some(r => key(r) === selected)) selected = rows[0] && key(rows[0]);
        const unpaid = rows.filter(eligible);
        $('op-expense-summary').textContent = expenseTab === 'receive' ? '受取待ち ' + unpaid.length + '件 / ' + money(unpaid.reduce((s, r) => s + Number(r.amount), 0)) : rows.length + '件';
        $('op-expense-all').disabled = !unpaid.length;
        const list = $('op-expense-list'); list.replaceChildren();
        for (const row of rows) {
            const el = button('', () => { selected = key(row); composing = false; editing = undefined; renderExpenses(); });
            el.className = 'op-row'; el.classList.toggle('selected', key(row) === selected);
            el.append(node('small', '#' + row.id + ' / ' + labels[row.category] + ' / ' + states[row.state]), node('strong', row.title), node('span', row.name + ' · ' + money(row.amount))); list.append(el);
        }
        if (!rows.length) list.append(node('p', '対象はありません。'));
        const detail = $('op-expense-detail'); detail.replaceChildren();
        if (composing) { expenseForm(detail); return; }
        const row = rows.find(r => key(r) === selected);
        if (!row) { detail.append(node('p', '左の一覧から申請を選択してください。')); return; }
        detail.append(node('small', states[row.state]), node('h2', row.title), node('h2', money(row.amount)), node('p', '申請者：' + row.name), node('p', '発生日時：' + date(row.occurred_at)));
        if (row.vehicle) detail.append(node('p', '対象公用車：' + row.vehicle));
        detail.append(node('p', row.body, 'op-body'));
        if (row.reason) detail.append(node('p', '差戻し理由：' + row.reason, 'op-reason'));
        if (expenseTab === 'mine' && ['pending', 'returned'].includes(row.state)) {
            if (row.state === 'returned') detail.append(button('修正して再申請', () => { editing = row; composing = true; renderExpenses(); }));
            detail.append(button('申請を取り下げる', () => confirmIn(detail, '申請履歴を残して取り下げます。', '取り下げる', async version => {
                await request('tabletExpenseAction', { id: Number(row.id), revision: Number(row.revision), action: 'withdraw' }); await loadExpenses(version);
            })));
        }
        if (expenseTab === 'review' && expenses.reviewer) {
            detail.append(button('承認する', () => confirmIn(detail, '申請者の受取待ちに追加します。', '承認を確定', async version => {
                await request('tabletExpenseAction', { id: Number(row.id), revision: Number(row.revision), action: 'approve' }); await loadExpenses(version);
            })));
            const reason = node('textarea'); reason.placeholder = '差戻し理由'; reason.maxLength = 1000; reason.setAttribute('aria-label', '差戻し理由');
            detail.append(reason, button('理由を添えて差戻し', () => {
                if (!reason.value.trim()) { status('差戻し理由を入力してください。'); return; }
                act(async version => { await request('tabletExpenseAction', { id: Number(row.id), revision: Number(row.revision), action: 'return', reason: reason.value }); await loadExpenses(version); });
            }));
        }
        if (expenseTab === 'receive' && eligible(row)) detail.append(button('この申請を受け取る', () => confirmIn(detail, money(row.amount) + 'を個人口座で受け取ります。', '受取を確定', version => receiveRows([row], version))));
        if (row.state === 'paying') detail.append(node('p', '支払結果が未確認です。管理者に連絡してください。同じ対象は再送金されません。', 'op-reason'));
        detail.append(node('h3', '申請履歴'));
        for (const entry of row.history || []) detail.append(node('p', date(entry.at) + ' / ' + entry.action));
    }
    async function receiveRows(rows, version) {
        let count = 0, failure;
        try {
            for (const row of rows) {
                if (version !== generation) break;
                await request('tabletReceive', { kind: row.kind, id: Number(row.id) }); count++;
            }
        } catch (error) { failure = error; }
        await loadExpenses(version);
        if (version === generation) status(count + '件を受け取りました。' + (failure ? failure.message : ''));
    }
    function expenseForm(detail) {
        const form = node('form', undefined, 'op-form');
        form.innerHTML = `<h2>${editing ? '申請内容を修正' : '新規申請'}</h2><label>区分<select name="category"><option value="incident">事件対応</option><option value="vehicle">車両整備</option><option value="other">その他</option></select></label><label id="op-form-incident">規模<select name="scale"></select><small id="op-form-scale"></small></label><details id="op-form-examples" class="op-examples"><summary>詳細：犯罪例一覧</summary><ul id="op-crime-examples"></ul></details><label id="op-form-title">件名・整備内容<input name="title" maxlength="120"></label><label id="op-form-vehicle">対象公用車<input name="vehicle" maxlength="120"><select name="workKind" aria-label="作業種別"><option value="maintenance">整備</option><option value="refuel">給油</option></select></label><label>発生日時<input name="occurredAt" type="datetime-local" required></label><label>申請金額（円）<input name="amount" type="number" min="1" max="2147483647" step="1" required></label><label>対応内容・申請理由<textarea name="body" maxlength="2000" required></textarea></label>`;
        const field = id => form.elements.namedItem(id);
        for (const id of ['small', 'semi_medium', 'medium', 'semi_large', 'large', 'extra_large', 'special_large']) {
            const scale = expenses.scales[id];
            if (!scale) continue;
            const option = node('option', scale.label); option.value = id; field('scale').append(option);
        }
        field('occurredAt').value = datetime(editing?.occurred_at || Date.now() / 1000);
        field('workKind').value = editing?.metric === 'refuel' ? 'refuel' : 'maintenance';
        if (editing) {
            for (const k of ['category', 'title', 'vehicle', 'amount', 'body']) field(k).value = editing[k] || '';
            field('scale').value = editing.scale || expenses.crimes.find(c => c.id === editing.crime)?.scale || field('scale').value;
        }
        const update = () => {
            const incident = field('category').value === 'incident', vehicle = field('category').value === 'vehicle';
            form.querySelector('#op-form-incident').hidden = !incident; form.querySelector('#op-form-examples').hidden = !incident; form.querySelector('#op-form-title').hidden = incident; form.querySelector('#op-form-vehicle').hidden = !vehicle;
            field('title').required = !incident; field('vehicle').required = vehicle; field('amount').readOnly = incident;
            if (incident) {
                const scaleId = field('scale').value, scale = expenses.scales[scaleId];
                field('amount').value = scale?.amount || '';
                form.querySelector('#op-form-scale').textContent = scale ? scale.label + ' / 申請者本人1人分' : '';
                const examples = form.querySelector('#op-crime-examples'); examples.replaceChildren();
                for (const crime of expenses.crimes.filter(c => c.scale === scaleId)) examples.append(node('li', crime.label));
                if (!examples.children.length) examples.append(node('li', '登録された犯罪例はありません。'));
            }
        };
        field('category').addEventListener('change', update); field('scale').addEventListener('change', update); update();
        const submit = node('button', editing ? '再申請する' : '申請する'); submit.type = 'submit';
        form.append(button('キャンセル', () => { composing = false; editing = undefined; renderExpenses(); }), submit);
        form.addEventListener('submit', event => {
            event.preventDefault(); if (!form.reportValidity()) return;
            const payload = Object.fromEntries(new FormData(form)); payload.amount = Number(payload.amount); payload.occurredAt = Math.floor(new Date(payload.occurredAt).getTime() / 1000);
            if (editing) { payload.id = Number(editing.id); payload.revision = Number(editing.revision); }
            act(async version => { await request('tabletExpenseSave', payload); if (version !== generation) return; composing = false; editing = undefined; await loadExpenses(version); });
        }); detail.append(form);
    }
    $('op-expense-new').addEventListener('click', () => { if (!expenses || busy) return; expenseTab = 'mine'; composing = true; editing = undefined; renderExpenses(); });
    $('op-expense-refresh').addEventListener('click', () => act(loadExpenses));
    $('op-expense-paid').addEventListener('change', renderExpenses);
    document.querySelectorAll('[data-op-tab]').forEach(el => el.addEventListener('click', () => { if (busy || !expenses) return; expenseTab = el.dataset.opTab; composing = false; editing = undefined; renderExpenses(); }));
    $('op-expense-all').addEventListener('click', () => {
        const rows = visibleExpenses().filter(eligible); if (!rows.length) return;
        composing = false; renderExpenses(); confirmIn($('op-expense-detail'), rows.length + '件・合計' + money(rows.reduce((s, r) => s + Number(r.amount), 0)) + 'を受け取ります。', '一括受取を確定', version => receiveRows(rows, version));
    });
    let emsFrequency;
    const expandedIncidents = new Set();
    const incidentPasswords = new Map();
    async function loadIncidents(version = generation) {
        const result = await request('tabletIncidents'); if (version !== generation || page !== 'incidents') return;
        emsFrequency = result.emsFrequency; const list = $('op-incident-list'); list.replaceChildren();
        const activeFrequencies = new Set();
        for (const channel of result.channels) {
            const key = String(channel.freq), count = Number(channel.count) || 0;
            const active = count > 0 && !channel.restricted;
            const card = node(active ? 'details' : 'article', undefined, 'op-radio-entry' + (active ? ' is-active' : ' is-inactive'));
            const summary = node(active ? 'summary' : 'div', undefined, 'op-radio-summary');
            summary.append(node('strong', String(channel.freq)), node('span', active ? channel.title : channel.restricted ? '利用制限あり' : '未使用'), node('span', channel.restricted ? '—' : count + '人', 'op-radio-count'));
            card.append(summary);
            if (!active) { list.append(card); continue; }
            activeFrequencies.add(key);
            card.open = expandedIncidents.has(key);
            card.addEventListener('toggle', () => { if (card.open) expandedIncidents.add(key); else expandedIncidents.delete(key); });
            const membersArea = node('div', undefined, 'op-radio-members');
            for (const [label, members] of [['PD', channel.pd], ['EMS', channel.ems]]) {
                membersArea.append(node('h3', label + '（' + members.length + '人）'));
                const names = node('ul');
                for (const member of members) names.append(node('li', member.name + '（' + member.id + '）'));
                if (!members.length) names.append(node('li', '参加者なし'));
                membersArea.append(names);
            }
            const joinable = channel.joinable !== false;
            const pass = node('input'); pass.type = 'password'; pass.placeholder = '無線パスワード'; pass.maxLength = 16; pass.hidden = !channel.locked || !joinable; pass.setAttribute('aria-label', '無線パスワード');
            pass.value = incidentPasswords.get(key) || '';
            pass.addEventListener('input', () => incidentPasswords.set(key, pass.value));
            const join = button(joinable ? '無線に参加' : '参加できません', () => act(async version => {
                await request('tabletIncidentJoin', { freq: Number(channel.freq), password: pass.value });
                if (version === generation) { incidentPasswords.delete(key); pass.value = ''; status('周波数 ' + channel.freq + ' に参加しました。'); }
            }));
            join.disabled = !joinable;
            membersArea.append(pass, join); card.append(membersArea); list.append(card);
        }
        for (const key of expandedIncidents) if (!activeFrequencies.has(key)) expandedIncidents.delete(key);
        for (const key of incidentPasswords.keys()) if (!activeFrequencies.has(key)) incidentPasswords.delete(key);
        if (!result.channels.length) list.append(node('p', '無線情報を取得できませんでした。'));
        status('5秒ごとに更新 / 最終取得 ' + new Date().toLocaleTimeString('ja-JP'));
    }
    $('op-incident-refresh').addEventListener('click', () => act(loadIncidents));
    $('op-incident-return').addEventListener('click', () => act(async version => {
        if (emsFrequency === undefined) await loadIncidents(version);
        if (version !== generation) return;
        await request('tabletIncidentJoin', { freq: Number(emsFrequency) }); if (version === generation) status('EMS無線に戻りました。');
    }));
    function table(headers, rows) {
        const el = node('table', undefined, 'op-table'), head = node('tr'); headers.forEach(h => head.append(node('th', h))); el.append(head);
        for (const cells of rows) { const tr = node('tr'); cells.forEach(c => tr.append(node('td', c))); el.append(tr); } return el;
    }
    async function loadWork(version = generation) {
        const result = await request('tabletWork', { ...periodValues('op-work'), all: $('op-work-all').checked });
        if (version !== generation || page !== 'work') return;
        $('op-work-all-label').hidden = !result.manager;
        const profile = result.profile;
        $('op-work-summary').textContent = profile ? 'MP残高 ' + profile.points.balance + ' / 累計獲得 ' + profile.points.totalEarned + ' / 累計消費 ' + profile.points.totalSpent + ' / 累積勤務 ' + (profile.dutySeconds / 3600).toFixed(2) + '時間' : '個人プロフィールを取得できませんでした。';
        $('op-work-rows').replaceChildren(table(['隊員', '期間内の勤務', 'ボーナスポイント', '業務実績'], result.rows.map(r => [r.name, (r.seconds / 3600).toFixed(2) + '時間', String(r.points), Object.entries(r.activities).map(([k, v]) => (workLabels[k] || 'その他業務') + ' ' + v + '回').join(' / ')])));
        $('op-work-segments').replaceChildren(table(['開始', '終了', '保存秒数'], result.segments.map(r => [date(r.started_at), date(r.ended_at), String(r.seconds)])));
        $('op-work-points').replaceChildren(table(['日時', '増減', '残高', '理由'], (result.pointLog || []).map(r => [date(r.at), String(r.delta), String(r.balance_after), r.reason])));
        status('集計しました。過去の累積勤務時間は、勤務区間記録の導入前には期間別に分解できません。');
    }
    $('op-work-refresh').addEventListener('click', () => act(loadWork));
    let bonusSnapshot;
    async function loadBonus(version = generation) {
        const result = await request('tabletBonus'); if (version !== generation || page !== 'bonus') return;
        $('op-bonus-management').hidden = !result.manager;
        $('op-bonus-batches').replaceChildren(table(['期間', '固定額', '按分原資'], result.batches.map(b => [date(b.started_at) + ' ～ ' + date(b.ended_at), money(b.fixed_amount), money(b.pool)])));
        const area = $('op-bonus-awards'); area.replaceChildren();
        for (const award of result.awards) {
            const card = node('div', undefined, 'op-detail'); card.append(node('p', date(award.started_at) + ' ～ ' + date(award.ended_at)), node('strong', money(award.amount) + ' / ' + states[award.state]), node('p', '固定 ' + money(award.fixed_amount) + ' ＋ 按分 ' + money(award.share) + ' ＋ 繰越 ' + money(award.carry)));
            if (award.state === 'approved') card.append(button('受け取る', () => confirmIn(card, money(award.amount) + 'を個人口座へ入金します。', '受取を確定', async version => { await request('tabletReceive', { kind: 'bonus', id: Number(award.id) }); await loadBonus(version); })));
            area.append(card);
        } status('更新しました。');
    }
    $('op-bonus-refresh').addEventListener('click', () => act(loadBonus));
    $('op-bonus-calculate').addEventListener('click', () => act(async version => {
        const input = { ...periodValues('op-bonus'), fixed: Number($('op-bonus-fixed').value), pool: Number($('op-bonus-pool').value) };
        const result = await request('tabletBonusPreview', input); if (version !== generation) return;
        bonusSnapshot = { ...input, fingerprint: result.fingerprint };
        const area = $('op-bonus-preview'); area.replaceChildren(node('h3', '配分合計 ' + money(result.total)), table(['隊員', 'ポイント', '固定', '按分', '繰越', '受取額'], result.rows.map(r => [r.name, String(r.points), money(r.fixed), money(r.share), money(r.carry), money(r.amount)])));
        area.append(button('この配分で確定', () => confirmIn(area, '未受取分をこの回へ繰り越して配分を確定します。確定期間の再集計はできません。', '配分を確定する', async version => {
            await request('tabletBonusConfirm', bonusSnapshot); if (version !== generation) return; bonusSnapshot = undefined; area.replaceChildren(); await loadBonus(version);
        }))); status('配分を確認してから確定してください。');
    }));
    for (const id of ['start', 'end', 'fixed', 'pool']) $('op-bonus-' + id).addEventListener('input', () => { bonusSnapshot = undefined; $('op-bonus-preview').replaceChildren(); });
    document.addEventListener('mediora:page', event => {
        page = event.detail; generation++; busy = false; clearInterval(timer); bonusSnapshot = undefined;
        expandedIncidents.clear(); incidentPasswords.clear();
        const version = generation;
        if (page === 'expenses') { expenses = undefined; awards = []; composing = false; editing = undefined; $('op-expense-list').replaceChildren(); $('op-expense-detail').replaceChildren(); act(loadExpenses); }
        if (page === 'incidents') { emsFrequency = undefined; $('op-incident-list').replaceChildren(); act(loadIncidents); timer = setInterval(() => { if (!busy) act(loadIncidents); }, 5000); }
        if (page === 'work') { setPeriod('op-work'); $('op-work-all').checked = false; act(loadWork); }
        if (page === 'bonus') { setPeriod('op-bonus'); $('op-bonus-preview').replaceChildren(); act(loadBonus); }
        if (!['expenses', 'incidents', 'work', 'bonus'].includes(page)) return;
        status('読み込み中…');
    });
})();
