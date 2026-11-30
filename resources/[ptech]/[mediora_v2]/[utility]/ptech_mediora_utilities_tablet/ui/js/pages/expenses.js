// expenses画面専用。共通状態・処理はcontextを介して参照する。
export function createExpenses(context) {
  let expenses, awards = [],
    expenseTab = 'mine',
    selected, composing = false,
    editing;

  const key = row => row.kind + ':' + row.id;

  const eligible = row => row.state === 'approved';

  function allRecords() {
    return [...(expenses?.records || []).map(r => ({
      ...r,
      kind: 'expense'
    })), ...awards.map(r => ({
      ...r,
      kind: 'bonus',
      category: 'bonus',
      title: 'ボーナス ' + r.batch,
      body: '固定 ' + context.shell.money(r.fixed_amount) + ' ＋ 按分 ' + context.shell.money(r.share) + ' ＋ 繰越 ' + context.shell.money(r.carry),
      occurred_at: r.ended_at,
      history: []
    }))];
  }

  function visibleExpenses() {
    const rows = allRecords();
    if (expenseTab === 'receive') return rows.filter(r => r.citizenid === expenses.citizenid && (['approved', 'paying'].includes(r.state) || (context.shell.$('op-expense-paid').checked && r.state === 'paid')));
    if (expenseTab === 'review') return rows.filter(r => r.kind === 'expense' && r.citizenid !== expenses.citizenid && r.state === 'pending');
    return rows.filter(r => r.kind === 'expense' && r.citizenid === expenses.citizenid);
  }

  async function loadExpenses(version = context.shell.generation) {
    const [result, bonus] = await Promise.all([context.shell.request('tabletExpenses'), context.shell.request('tabletBonus')]);
    if (version !== context.shell.generation || context.shell.page !== 'expenses') return;
    expenses = result;
    awards = bonus.awards;
    renderExpenses();
    context.shell.status('最新500件の申請を表示しています。');
  }

  function renderExpenses() {
    if (!expenses) return;
    if (!expenses.reviewer && expenseTab === 'review') expenseTab = 'mine';
    context.shell.$('op-expense-review').hidden = !expenses.reviewer;
    context.shell.$('op-expense-paid-label').hidden = expenseTab !== 'receive';
    context.shell.$('op-expense-all').hidden = expenseTab !== 'receive';
    document.querySelectorAll('[data-op-tab]').forEach(el => el.classList.toggle('selected', el.dataset.opTab === expenseTab));
    const rows = visibleExpenses();
    if (!rows.some(r => key(r) === selected)) selected = rows[0] && key(rows[0]);
    const unpaid = rows.filter(eligible);
    context.shell.$('op-expense-summary').textContent = expenseTab === 'receive' ? '受取待ち ' + unpaid.length + '件 / ' + context.shell.money(unpaid.reduce((s, r) => s + Number(r.amount), 0)) : rows.length + '件';
    context.shell.$('op-expense-all').disabled = !unpaid.length;
    const list = context.shell.$('op-expense-list');
    list.replaceChildren();
    for (const row of rows) {
      const el = context.shell.button('', () => {
        selected = key(row);
        composing = false;
        editing = undefined;
        renderExpenses();
      });
      el.className = 'op-row';
      el.classList.toggle('selected', key(row) === selected);
      el.append(context.shell.node('small', '#' + row.id + ' / ' + context.shell.labels[row.category] + ' / ' + context.shell.states[row.state]), context.shell.node('strong', row.title), context.shell.node('span', row.name + ' · ' + context.shell.money(row.amount)));
      list.append(el);
    }
    if (!rows.length) list.append(context.shell.node('p', '対象はありません。'));
    const detail = context.shell.$('op-expense-detail');
    detail.replaceChildren();
    if (composing) {
      expenseForm(detail);
      return;
    }
    const row = rows.find(r => key(r) === selected);
    if (!row) {
      detail.append(context.shell.node('p', '左の一覧から申請を選択してください。'));
      return;
    }
    detail.append(context.shell.node('small', context.shell.states[row.state]), context.shell.node('h2', row.title), context.shell.node('h2', context.shell.money(row.amount)), context.shell.node('p', '申請者：' + row.name), context.shell.node('p', '発生日時：' + context.shell.date(row.occurred_at)));
    if (row.vehicle) detail.append(context.shell.node('p', '対象公用車：' + row.vehicle));
    detail.append(context.shell.node('p', row.body, 'op-body'));
    if (row.reason) detail.append(context.shell.node('p', '差戻し理由：' + row.reason, 'op-reason'));
    if (expenseTab === 'mine' && ['pending', 'returned'].includes(row.state)) {
      if (row.state === 'returned') detail.append(context.shell.button('修正して再申請', () => {
        editing = row;
        composing = true;
        renderExpenses();
      }));
      detail.append(context.shell.button('申請を取り下げる', () => context.shell.confirmIn(detail, '申請履歴を残して取り下げます。', '取り下げる', async version => {
        await context.shell.request('tabletExpenseAction', {
          id: Number(row.id),
          revision: Number(row.revision),
          action: 'withdraw'
        });
        await loadExpenses(version);
      })));
    }
    if (expenseTab === 'review' && expenses.reviewer) {
      detail.append(context.shell.button('承認する', () => context.shell.confirmIn(detail, '申請者の受取待ちに追加します。', '承認を確定', async version => {
        await context.shell.request('tabletExpenseAction', {
          id: Number(row.id),
          revision: Number(row.revision),
          action: 'approve'
        });
        await loadExpenses(version);
      })));
      const reason = context.shell.node('textarea');
      reason.placeholder = '差戻し理由';
      reason.maxLength = 1000;
      reason.setAttribute('aria-label', '差戻し理由');
      detail.append(reason, context.shell.button('理由を添えて差戻し', () => {
        if (!reason.value.trim()) {
          context.shell.status('差戻し理由を入力してください。');
          return;
        }
        context.shell.act(async version => {
          await context.shell.request('tabletExpenseAction', {
            id: Number(row.id),
            revision: Number(row.revision),
            action: 'return',
            reason: reason.value
          });
          await loadExpenses(version);
        });
      }));
    }
    if (expenseTab === 'receive' && eligible(row)) detail.append(context.shell.button('この申請を受け取る', () => context.shell.confirmIn(detail, context.shell.money(row.amount) + 'を個人口座で受け取ります。', '受取を確定', version => receiveRows([row], version))));
    if (row.state === 'paying') detail.append(context.shell.node('p', '支払結果が未確認です。管理者に連絡してください。同じ対象は再送金されません。', 'op-reason'));
    detail.append(context.shell.node('h3', '申請履歴'));
    for (const entry of row.history || []) detail.append(context.shell.node('p', context.shell.date(entry.at) + ' / ' + entry.action));
  }

  async function receiveRows(rows, version) {
    let count = 0,
      failure;
    try {
      for (const row of rows) {
        if (version !== context.shell.generation) break;
        await context.shell.request('tabletReceive', {
          kind: row.kind,
          id: Number(row.id)
        });
        count++;
      }
    } catch (error) {
      failure = error;
    }
    await loadExpenses(version);
    if (version === context.shell.generation) context.shell.status(count + '件を受け取りました。' + (failure ? failure.message : ''));
  }

  function expenseForm(detail) {
    const form = context.shell.node('form', undefined, 'op-form');
    form.innerHTML = `<h2>${editing ? '申請内容を修正' : '新規申請'}</h2><label>区分<select name="category"><option value="incident">事件対応</option><option value="vehicle">車両整備</option><option value="other">その他</option></select></label><label id="op-form-incident">規模<select name="scale"></select><small id="op-form-scale"></small></label><details id="op-form-examples" class="op-examples"><summary>詳細：犯罪例一覧</summary><ul id="op-crime-examples"></ul></details><label id="op-form-title">件名・整備内容<input name="title" maxlength="120"></label><label id="op-form-vehicle">対象公用車<input name="vehicle" maxlength="120"><select name="workKind" aria-label="作業種別"><option value="maintenance">整備</option><option value="refuel">給油</option></select></label><label>発生日時<input name="occurredAt" type="datetime-local" required></label><label>申請金額（円）<input name="amount" type="number" min="1" max="2147483647" step="1" required></label><label>対応内容・申請理由<textarea name="body" maxlength="2000" required></textarea></label>`;
    const field = id => form.elements.namedItem(id);
    for (const id of ['small', 'semi_medium', 'medium', 'semi_large', 'large', 'extra_large', 'special_large']) {
      const scale = expenses.scales[id];
      if (!scale) continue;
      const option = context.shell.node('option', scale.label);
      option.value = id;
      field('scale').append(option);
    }
    field('occurredAt').value = context.shell.datetime(editing?.occurred_at || Date.now() / 1000);
    field('workKind').value = editing?.metric === 'refuel' ? 'refuel' : 'maintenance';
    if (editing) {
      for (const k of ['category', 'title', 'vehicle', 'amount', 'body']) field(k).value = editing[k] || '';
      field('scale').value = editing.scale || expenses.crimes.find(c => c.id === editing.crime)?.scale || field('scale').value;
    }
    const update = () => {
      const incident = field('category').value === 'incident',
        vehicle = field('category').value === 'vehicle';
      form.querySelector('#op-form-incident').hidden = !incident;
      form.querySelector('#op-form-examples').hidden = !incident;
      form.querySelector('#op-form-title').hidden = incident;
      form.querySelector('#op-form-vehicle').hidden = !vehicle;
      field('title').required = !incident;
      field('vehicle').required = vehicle;
      field('amount').readOnly = incident;
      if (incident) {
        const scaleId = field('scale').value,
          scale = expenses.scales[scaleId];
        field('amount').value = scale?.amount || '';
        form.querySelector('#op-form-scale').textContent = scale ? scale.label + ' / 申請者本人1人分' : '';
        const examples = form.querySelector('#op-crime-examples');
        examples.replaceChildren();
        for (const crime of expenses.crimes.filter(c => c.scale === scaleId)) examples.append(context.shell.node('li', crime.label));
        if (!examples.children.length) examples.append(context.shell.node('li', '登録された犯罪例はありません。'));
      }
    };
    field('category').addEventListener('change', update);
    field('scale').addEventListener('change', update);
    update();
    const submit = context.shell.node('button', editing ? '再申請する' : '申請する');
    submit.type = 'submit';
    form.append(context.shell.button('キャンセル', () => {
      composing = false;
      editing = undefined;
      renderExpenses();
    }), submit);
    form.addEventListener('submit', event => {
      event.preventDefault();
      if (!form.reportValidity()) return;
      const payload = Object.fromEntries(new FormData(form));
      payload.amount = Number(payload.amount);
      payload.occurredAt = Math.floor(new Date(payload.occurredAt).getTime() / 1000);
      if (editing) {
        payload.id = Number(editing.id);
        payload.revision = Number(editing.revision);
      }
      context.shell.act(async version => {
        await context.shell.request('tabletExpenseSave', payload);
        if (version !== context.shell.generation) return;
        composing = false;
        editing = undefined;
        await loadExpenses(version);
      });
    });
    detail.append(form);
  }

  context.shell.$('op-expense-new').addEventListener('click', () => {
    if (!expenses || context.shell.busy) return;
    expenseTab = 'mine';
    composing = true;
    editing = undefined;
    renderExpenses();
  });

  context.shell.$('op-expense-refresh').addEventListener('click', () => context.shell.act(loadExpenses));

  context.shell.$('op-expense-paid').addEventListener('change', renderExpenses);

  document.querySelectorAll('[data-op-tab]').forEach(el => el.addEventListener('click', () => {
    if (context.shell.busy || !expenses) return;
    expenseTab = el.dataset.opTab;
    composing = false;
    editing = undefined;
    renderExpenses();
  }));

  context.shell.$('op-expense-all').addEventListener('click', () => {
    const rows = visibleExpenses().filter(eligible);
    if (!rows.length) return;
    composing = false;
    renderExpenses();
    context.shell.confirmIn(context.shell.$('op-expense-detail'), rows.length + '件・合計' + context.shell.money(rows.reduce((s, r) => s + Number(r.amount), 0)) + 'を受け取ります。', '一括受取を確定', version => receiveRows(rows, version));
  });
  return {
    get expenses() {
      return expenses;
    },
    set expenses(value) {
      expenses = value;
    },
    get awards() {
      return awards;
    },
    set awards(value) {
      awards = value;
    },
    get composing() {
      return composing;
    },
    set composing(value) {
      composing = value;
    },
    get editing() {
      return editing;
    },
    set editing(value) {
      editing = value;
    },
    loadExpenses
  };
}
