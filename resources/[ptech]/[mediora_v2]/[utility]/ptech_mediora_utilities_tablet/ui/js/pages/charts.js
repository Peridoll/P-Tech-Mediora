// charts画面専用。共通状態・処理はcontextを介して参照する。
export function createCharts(context) {
  let chartRequest = 0;

  let charts = [];

  let chartTargetId;

  let chartPatients = [];

  const patientChoice = patient => patient.name + '（ID ' + patient.id + '）';

  const normalizePatient = value => value.normalize('NFKC').toLowerCase().replace(/\s/g, '');

  const chartParts = {
    head: '頭部',
    upper_body: '上半身',
    lower_body: '下半身',
    left_arm: '左腕',
    right_arm: '右腕',
    left_leg: '左脚',
    right_leg: '右脚'
  };

  const injuryKinds = {
    blunt: '打ち身',
    bruise: '打撲',
    cut: '切り傷',
    burn: '火傷',
    fracture: '骨折',
    bleeding: '出血',
    shot: '銃創',
    stabbed: '刺創',
    beat: '打撲',
    burned: '火傷',
    pin: '通電ピン'
  };

  const injuryLevels = ['なし', '軽度', '中等度', '高度', '最重度'];

  function clearChartResults() {
    charts = [];
    chartTargetId = undefined;
    context.shell.element('chart-results').hidden = true;
    context.shell.element('chart-patient').textContent = '';
    context.shell.element('chart-history').replaceChildren();
    context.shell.element('chart-condition').textContent = '';
    context.shell.element('chart-injuries').replaceChildren();
  }

  function resetCharts() {
    chartRequest++;
    clearChartResults();
    chartPatients = [];
    context.shell.element('chart-patients').replaceChildren();
    context.shell.element('chart-search').reset();
    context.shell.element('chart-submit').disabled = false;
    context.shell.element('chart-status').textContent = '患者名またはサーバーIDを入力してください。';
  }

  function showChart() {
    const chart = charts[context.shell.element('chart-history').selectedIndex];
    if (!chart) return;
    context.shell.element('chart-condition').textContent = [chart.death, chart.deathCause, chart.observationStatus].filter(Boolean).join(' ／ ') || '状態の記録なし';
    const billing = chart.invoiceId ? '請求済' : '未請求';
    const amount = chart.invoiceTotal;
    context.shell.element('chart-billing').textContent = billing + (Number.isFinite(amount) ? ' ／ ￥' + amount.toLocaleString('ja-JP') : '');
    const list = context.shell.element('chart-injuries');
    list.replaceChildren();
    const injuries = Array.isArray(chart.injuries) ? chart.injuries : [];
    for (const injury of injuries) {
      const item = document.createElement('li');
      const part = injury.body || chartParts[injury.part] || injury.part || '部位不明';
      const kind = injuryKinds[injury.kind] || injury.kind || '種類不明';
      const level = injuryLevels[injury.severity];
      item.textContent = `${part} ／ ${kind}${level ? ` ／ ${level}` : ''}`;
      list.append(item);
    }
    if (!injuries.length) {
      const empty = document.createElement('li');
      empty.textContent = '負傷の記録はありません。';
      list.append(empty);
    }
  }

  async function searchCharts(event) {
    event.preventDefault();
    if (!context.shell.opened || context.shell.page !== 'charts' || context.shell.element('chart-submit').disabled) return;
    const query = normalizePatient(context.shell.element('chart-patient-id').value);
    let targetId = /^\d+$/.test(query) ? Number(query) : undefined;
    if (query && targetId === undefined) {
      const selected = chartPatients.find(patient => normalizePatient(patientChoice(patient)) === query);
      const matches = selected ? [selected] : chartPatients.filter(patient => normalizePatient(patient.name).includes(query));
      if (matches.length > 1) {
        context.shell.element('chart-status').textContent = '該当する患者が複数います。候補から選んでください。';
        return;
      }
      targetId = matches[0]?.id;
    }
    if (!Number.isSafeInteger(targetId) || targetId <= 0) {
      context.shell.element('chart-status').textContent = '接続中の患者名またはサーバーIDを入力してください。';
      return;
    }
    const version = ++chartRequest;
    clearChartResults();
    context.shell.element('chart-submit').disabled = true;
    context.shell.element('chart-status').textContent = '照会しています…';
    try {
      const result = context.shell.preview ? {
        error: 'ゲーム内でカルテを確認できます。'
      } : await context.shell.post('tabletCharts', {
        targetId
      });
      if (version !== chartRequest) return;
      if (result.error || !result.patient) {
        context.shell.element('chart-status').textContent = result.error || 'カルテを取得できませんでした。';
        return;
      }
      charts = Array.isArray(result.charts) ? result.charts : [];
      const patient = result.patient.name || '氏名未登録';
      if (!charts.length) {
        context.shell.element('chart-status').textContent = `${patient}のカルテはありません。`;
        return;
      }
      chartTargetId = targetId;
      context.shell.element('chart-open').disabled = false;
      context.shell.element('chart-patient').textContent = `${patient}（ID ${targetId}）`;
      const history = context.shell.element('chart-history');
      for (const chart of charts) {
        const option = document.createElement('option');
        const date = new Date(chart.issuedAt);
        const issued = Number.isFinite(date.getTime()) ? date.toLocaleString('ja-JP') : '日時未記録';
        option.textContent = `${issued} ／ 担当 ${chart.examinerName || '未記録'}`;
        history.append(option);
      }
      history.selectedIndex = 0;
      showChart();
      context.shell.element('chart-status').textContent = `${charts.length}件のカルテ`;
      context.shell.element('chart-results').hidden = false;
    } catch {
      if (version === chartRequest) context.shell.element('chart-status').textContent = 'カルテを取得できませんでした。';
    } finally {
      if (version === chartRequest) context.shell.element('chart-submit').disabled = false;
    }
  }

  async function openSelectedChart() {
    const button = context.shell.element('chart-open');
    const chart = charts[context.shell.element('chart-history').selectedIndex];
    if (!context.shell.opened || context.shell.page !== 'charts' || button.disabled || !chart?.chartId) return;
    button.disabled = true;
    const version = chartRequest;
    try {
      const result = await context.shell.post('tabletOpenChart', {
        targetId: chartTargetId,
        chartId: chart.chartId
      });
      if (!result.ok) throw new Error(result.error || 'カルテを開けませんでした。');
    } catch (error) {
      if (version === chartRequest) context.shell.element('chart-status').textContent = error.message || 'カルテを開けませんでした。';
    } finally {
      if (version === chartRequest) button.disabled = false;
    }
  }

  async function openChartPage() {
    context.shell.selectPage('charts');
    if (context.shell.preview || !context.shell.opened) return;
    const version = context.shell.request;
    try {
      const result = await context.shell.post('tabletChartPatients');
      if (!context.shell.opened || context.shell.page !== 'charts' || version !== context.shell.request) return;
      if (result.error) throw new Error(result.error);
      chartPatients = Array.isArray(result.patients) ? result.patients : [];
      context.shell.element('chart-patients').replaceChildren(...chartPatients.map(patient => new Option(patientChoice(patient))));
    } catch (error) {
      if (context.shell.opened && context.shell.page === 'charts' && version === context.shell.request) context.shell.element('chart-status').textContent = error.message;
    }
  }

  context.shell.element('chart-search').addEventListener('submit', searchCharts);

  context.shell.element('chart-history').addEventListener('change', showChart);

  context.shell.element('chart-open').addEventListener('click', openSelectedChart);
  return {
    resetCharts,
    openChartPage
  };
}
