// bonus画面専用。共通状態・処理はcontextを介して参照する。
export function createBonus(context) {
  let bonusSnapshot;

  async function loadBonus(version = context.shell.generation) {
    const result = await context.shell.request('tabletBonus');
    if (version !== context.shell.generation || context.shell.page !== 'bonus') return;
    context.shell.$('op-bonus-management').hidden = !result.manager;
    context.shell.$('op-bonus-batches').replaceChildren(context.shell.table(['期間', '固定額', '按分原資'], result.batches.map(b => [context.shell.date(b.started_at) + ' ～ ' + context.shell.date(b.ended_at), context.shell.money(b.fixed_amount), context.shell.money(b.pool)])));
    const area = context.shell.$('op-bonus-awards');
    area.replaceChildren();
    for (const award of result.awards) {
      const card = context.shell.node('div', undefined, 'op-detail');
      card.append(context.shell.node('p', context.shell.date(award.started_at) + ' ～ ' + context.shell.date(award.ended_at)), context.shell.node('strong', context.shell.money(award.amount) + ' / ' + context.shell.states[award.state]), context.shell.node('p', '固定 ' + context.shell.money(award.fixed_amount) + ' ＋ 按分 ' + context.shell.money(award.share) + ' ＋ 繰越 ' + context.shell.money(award.carry)));
      if (award.state === 'approved') card.append(context.shell.button('受け取る', () => context.shell.confirmIn(card, context.shell.money(award.amount) + 'を個人口座へ入金します。', '受取を確定', async version => {
        await context.shell.request('tabletReceive', {
          kind: 'bonus',
          id: Number(award.id)
        });
        await loadBonus(version);
      })));
      area.append(card);
    }
    context.shell.status('更新しました。');
  }

  context.shell.$('op-bonus-refresh').addEventListener('click', () => context.shell.act(loadBonus));

  context.shell.$('op-bonus-calculate').addEventListener('click', () => context.shell.act(async version => {
    const input = {
      ...context.shell.periodValues('op-bonus'),
      fixed: Number(context.shell.$('op-bonus-fixed').value),
      pool: Number(context.shell.$('op-bonus-pool').value)
    };
    const result = await context.shell.request('tabletBonusPreview', input);
    if (version !== context.shell.generation) return;
    bonusSnapshot = {
      ...input,
      fingerprint: result.fingerprint
    };
    const area = context.shell.$('op-bonus-preview');
    area.replaceChildren(context.shell.node('h3', '配分合計 ' + context.shell.money(result.total)), context.shell.table(['隊員', 'ポイント', '固定', '按分', '繰越', '受取額'], result.rows.map(r => [r.name, String(r.points), context.shell.money(r.fixed), context.shell.money(r.share), context.shell.money(r.carry), context.shell.money(r.amount)])));
    area.append(context.shell.button('この配分で確定', () => context.shell.confirmIn(area, '未受取分をこの回へ繰り越して配分を確定します。確定期間の再集計はできません。', '配分を確定する', async version => {
      await context.shell.request('tabletBonusConfirm', bonusSnapshot);
      if (version !== context.shell.generation) return;
      bonusSnapshot = undefined;
      area.replaceChildren();
      await loadBonus(version);
    })));
    context.shell.status('配分を確認してから確定してください。');
  }));

  for (const id of ['start', 'end', 'fixed', 'pool']) context.shell.$('op-bonus-' + id).addEventListener('input', () => {
    bonusSnapshot = undefined;
    context.shell.$('op-bonus-preview').replaceChildren();
  });
  return {
    get bonusSnapshot() {
      return bonusSnapshot;
    },
    set bonusSnapshot(value) {
      bonusSnapshot = value;
    },
    loadBonus
  };
}
