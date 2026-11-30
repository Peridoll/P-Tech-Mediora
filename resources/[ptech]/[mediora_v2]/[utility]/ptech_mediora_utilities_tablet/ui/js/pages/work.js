// work画面専用。共通状態・処理はcontextを介して参照する。
export function createWork(context) {
  async function loadWork(version = context.shell.generation) {
    const result = await context.shell.request('tabletWork', {
      ...context.shell.periodValues('op-work'),
      all: context.shell.$('op-work-all').checked
    });
    if (version !== context.shell.generation || context.shell.page !== 'work') return;
    context.shell.$('op-work-all-label').hidden = !result.manager;
    const profile = result.profile;
    context.shell.$('op-work-summary').textContent = profile ? 'MP残高 ' + profile.points.balance + ' / 累計獲得 ' + profile.points.totalEarned + ' / 累計消費 ' + profile.points.totalSpent + ' / 累積勤務 ' + (profile.dutySeconds / 3600).toFixed(2) + '時間' : '個人プロフィールを取得できませんでした。';
    context.shell.$('op-work-rows').replaceChildren(context.shell.table(['隊員', '期間内の勤務', 'ボーナスポイント', '業務実績'], result.rows.map(r => [r.name, (r.seconds / 3600).toFixed(2) + '時間', String(r.points), Object.entries(r.activities).map(([k, v]) => (context.shell.workLabels[k] || 'その他業務') + ' ' + v + '回').join(' / ')])));
    context.shell.$('op-work-segments').replaceChildren(context.shell.table(['開始', '終了', '保存秒数'], result.segments.map(r => [context.shell.date(r.started_at), context.shell.date(r.ended_at), String(r.seconds)])));
    context.shell.$('op-work-points').replaceChildren(context.shell.table(['日時', '増減', '残高', '理由'], (result.pointLog || []).map(r => [context.shell.date(r.at), String(r.delta), String(r.balance_after), r.reason])));
    context.shell.status('集計しました。過去の累積勤務時間は、勤務区間記録の導入前には期間別に分解できません。');
  }

  context.shell.$('op-work-refresh').addEventListener('click', () => context.shell.act(loadWork));
  return {
    loadWork
  };
}
