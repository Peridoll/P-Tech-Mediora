// ブラウザ試作品専用のサンプル応答・配色比較。実サーバーへ送信しない。
export function initializePreview() {
  const host = 'utility-tablet-preview';
  window.GetParentResourceName = () => host;
  const now = Date.parse('2026-11-30T09:00:00+09:00') / 1000;
  const announcement = {
    id: 1,
    title: 'タブレットUI・赤アクセントのプレビュー',
    body: 'ミントの落ち着いた色合いに、控えめな赤を加えました。\nロゴ、選択中のメニュー、見出しの目印、お知らせのテープで確認できます。\n\nこれはデザイン確認用のサンプルです。実際の院内情報は表示していません。',
    author: 'EMS デザインデモ',
    updatedAt: now,
  };
  const sampleImage = 'data:image/svg+xml,' + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64"><rect x="12" y="16" width="40" height="36" rx="7" fill="#d8ebe4"/><path d="M25 16v-5h14v5" fill="none" stroke="#d8ebe4" stroke-width="4"/><path d="M32 25v18m-9-9h18" stroke="#b4474f" stroke-width="6"/></svg>');
  // デモ内の合成マークを使用。外部画像の取得は行わない。
  const tables = {
    tabletAccess: {
      ok: true,
      admin: false,
      personnel: true,
      profile: {
        name: 'ととりお（デモ）',
        role: '医療統括 / EMS院長'
      }
    },
    tabletHome: {
      ok: true,
      announcements: [announcement],
      announcementRevision: 1,
      canEditAnnouncements: false
    },
    tabletCapabilities: { ok: true, revision: 0, features: { progress: { available: true, settings: { theme: { value: 'mediora', options: [
      { value: 'mediora', label: 'ミント（標準）' }, { value: 'blue', label: 'マリン' },
      { value: 'amber', label: 'バナナ' }, { value: 'violet', label: 'グレープ' },
      { value: 'peach', label: 'ピーチ' }, { value: 'lime', label: 'ライム' },
    ] } } } } },
    tabletRecoveries: { ok: true, recoveries: [] },
    tabletRequestAck: { ok: true },
    tabletChartPatients: {
      ok: true,
      patients: []
    },
    tabletCharts: {
      ok: false,
      error: 'デモ版では患者情報を照会できません。'
    },
    tabletIncidentSettings: { ok: true, first: 3, last: 20, minFrequency: 1, maxFrequency: 20, defaultName: '警察', defaultRadioTitle: '警察', canManage: true, revision: 0, names: Object.fromEntries(Array.from({ length: 20 }, (_, i) => [String(i + 1), '警察'])) },
    tabletIncidents: {
      ok: true,
      emsFrequency: 100,
      channels: Array.from({
        length: 20
      }, (_, i) => ({
        freq: i + 1,
        title: i === 0 ? 'コンビニ強盗（サンプル）' : i === 3 ? '現金輸送（サンプル）' : '',
        count: i === 0 ? 3 : i === 3 ? 2 : 0,
        restricted: false,
        locked: false,
        joinable: true,
        pd: i === 0 ? [{
          name: '警察隊員 A',
          id: 10
        }, {
          name: '警察隊員 B',
          id: 11
        }] : i === 3 ? [{
          name: '警察隊員 C',
          id: 12
        }] : [],
        ems: i === 0 || i === 3 ? [{
          name: 'EMS隊員（サンプル）',
          id: 20
        }] : [],
      }))
    },
    tabletExpenses: {
      ok: true,
      citizenid: 'demo',
      reviewer: false,
      records: [{
        id: 1,
        revision: 1,
        citizenid: 'demo',
        name: 'ととりお（デモ）',
        category: 'vehicle',
        state: 'paid',
        title: '救急車の車両整備（サンプル）',
        amount: 150000,
        occurred_at: now,
        body: 'デザイン確認用のサンプル明細です。',
        vehicle: 'EMS-01',
        history: []
      }],
      scales: [],
      crimes: []
    },
    tabletBonus: {
      ok: true,
      awards: []
    },
    tabletLogisticsState: {
      ok: true,
      manager: false
    },
    tabletPersonnel: {
      ok: true,
      grades: [],
      candidates: [],
      members: [{
        id: 'demo',
        name: 'ととりお（デモ）',
        grade: '院長',
        state: '出勤中',
        editable: false
      }, {
        id: 'sample',
        name: 'EMS隊員（サンプル）',
        grade: '救急救命士',
        state: '出勤中',
        editable: false
      }]
    },
    tabletShopCatalog: {
      ok: true,
      hospitals: [{
        id: 'pillbox',
        label: 'ピルボックス病院（サンプル）'
      }],
      orders: [],
      items: [{
        id: 'demo_kit',
        label: '救急キット',
        description: 'デザイン確認用のサンプル商品',
        treatment: '応急処置',
        price: 30000,
        owned: 2,
        image: sampleImage,
        available: true
      }, {
        id: 'demo_bandage',
        label: '医療用包帯',
        description: 'デザイン確認用のサンプル商品',
        treatment: '出血',
        price: 6000,
        owned: 5,
        image: sampleImage,
        available: true
      }]
    },
  };
  // このHTMLでは実ネットワークへ送信しない。
  window.fetch = async (url, options = {}) => {
    const route = String(url).split('/').pop();
    let result = tables[route];
    if (route === 'tabletIncidentSettingsSave') {
      const data = JSON.parse(options.body);
      const current = tables.tabletIncidentSettings;
      if (data.revision !== current.revision) result = { ok: false, error: '設定が更新されています。開き直してください。' };
      else {
        tables.tabletIncidentSettings = { ...current, ...data, names: { ...current.names, ...data.names }, revision: current.revision + 1 };
        result = tables.tabletIncidentSettings;
      }
    }
    if (['tabletReady', 'tabletOpened'].includes(route)) result = {
      ok: true
    };
    if (route === 'tabletClose') {
      window.postMessage({
        action: 'tablet:close'
      }, '*');
      result = {
        ok: true
      };
    }
    if (route === 'tabletProgressTheme') result = {
      ok: true,
      theme: JSON.parse(options.body).theme
    };
    if (!result) result = {
      ok: false,
      error: 'デザイン確認用のデモです。この操作は実行しません。'
    };
    return new Response(JSON.stringify(result), {
      status: 200,
      headers: {
        'Content-Type': 'application/json'
      }
    });
  };
  const openTablet = () => {
    const choices = document.querySelectorAll('[data-demo-theme]');
    for (const choice of choices) choice.addEventListener('click', () => {
      document.documentElement.classList.toggle('demo-original', choice.dataset.demoTheme !== 'red');
      for (const button of choices) button.setAttribute('aria-pressed', String(button === choice));
    });
    document.getElementById('demo-reopen').addEventListener('click', () => window.postMessage({
      action: 'tablet:open',
      generation: 1
    }, '*'));
    window.postMessage({
      action: 'tablet:open',
      generation: 1
    }, '*');
  };
  return openTablet;
}
