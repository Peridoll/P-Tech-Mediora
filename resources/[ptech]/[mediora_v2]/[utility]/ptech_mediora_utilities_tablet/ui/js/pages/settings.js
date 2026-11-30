// settings画面専用。共通状態・処理はcontextを介して参照する。
export function createSettings(context) {
  const progressThemes = new Set(['mediora', 'blue', 'amber', 'violet', 'peach', 'lime']);

  let progressTheme = 'mediora';
  let settingsRevision = 0;

  function applyCapabilities(value) {
    const feature = value?.features?.progress;
    context.shell.element('progress-settings').hidden = feature?.available !== true;
    if (value?.ok !== true) { settingsRevision = 0; return; }
    if (value.revision < settingsRevision) return;
    settingsRevision = value.revision;
    const setting = feature?.settings?.theme;
    if (setting) {
      progressThemes.clear();
      const select = context.shell.element('progress-theme');
      select.disabled = false;
      select.replaceChildren();
      for (const option of setting.options || []) {
        progressThemes.add(option.value);
        select.append(new Option(option.label, option.value));
      }
      applyProgressTheme(setting.value);
    }
  }

  function applyProgressTheme(theme) {
    progressTheme = progressThemes.has(theme) ? theme : 'mediora';
    document.documentElement.dataset.progressTheme = progressTheme;
    context.shell.element('progress-theme').value = progressTheme;
  }

  const rescueForm = context.shell.element('rescue-settings');

  const rescueGroups = ['pd', 'other'];

  rescueForm.addEventListener('submit', async event => {
    event.preventDefault();
    const save = context.shell.element('rescue-save');
    if (!context.shell.opened || context.shell.page !== 'settings' || !context.shell.isAdmin || save.disabled || !rescueForm.reportValidity()) return;
    const version = context.shell.request;
    const settings = Object.fromEntries(rescueGroups.map(group => [group, {
      enabled: context.shell.element('rescue-' + group + '-enabled').checked,
      minutes: context.shell.element('rescue-' + group + '-minutes').valueAsNumber,
    }]));
    save.disabled = true;
    try {
      const result = await context.shell.post('tabletRescueSave', settings);
      if (context.shell.opened && context.shell.request === version) {
        context.shell.element('rescue-status').textContent = result?.ok ? '保存しました。' : '設定を保存できませんでした。';
        if (result?.error === 'forbidden') rescueForm.hidden = true;
      }
    } catch {
      if (context.shell.opened && context.shell.request === version) context.shell.element('rescue-status').textContent = '設定を保存できませんでした。';
    } finally {
      save.disabled = false;
    }
  });

  async function loadAccess(version) {
    rescueForm.hidden = true;
    context.shell.element('logistics-settings').hidden = true;
    loadLogisticsSettings(version);
    context.shell.post('tabletCapabilities').then(value => {
      if (context.shell.opened && context.shell.request === version) applyCapabilities(value);
    }).catch(() => { context.shell.element('progress-settings').hidden = true; });
    try {
      const result = context.shell.preview ? {
        ok: true,
        admin: false
      } : await context.shell.post('tabletAccess');
      if (!context.shell.opened || version !== context.shell.request) return;
      if (!result.ok) throw new Error(result.error || 'unavailable');
      context.shell.isAdmin = result.admin === true;
      if (context.shell.page === 'settings' && context.shell.isAdmin && result.rescue) {
        for (const group of rescueGroups) {
          context.shell.element('rescue-' + group + '-enabled').checked = result.rescue[group].enabled;
          context.shell.element('rescue-' + group + '-minutes').value = result.rescue[group].minutes;
        }
        context.shell.element('rescue-status').textContent = '';
        rescueForm.hidden = false;
      }
      context.pages.town.setGuideUrl(result.guideUrl);
      context.shell.element('profile-name').textContent = result.profile?.name || '—';
      context.shell.element('profile-role').textContent = result.profile?.role || '—';
      context.pages.personnel.canManagePersonnel = result.personnel === true;
      context.shell.element('personnel-link').hidden = !context.pages.personnel.canManagePersonnel;
      context.shell.element('admin-link').hidden = !context.shell.isAdmin;
      context.shell.element('logistics-locker').hidden = !context.shell.isAdmin;
      context.shell.element('logistics-supply-menus').hidden = !context.shell.isAdmin;
    } catch {
      if (context.shell.opened && version === context.shell.request) {
        context.shell.isAdmin = false;
        context.pages.personnel.canManagePersonnel = false;
        context.shell.element('personnel-link').hidden = true;
        context.shell.element('admin-link').hidden = true;
        context.shell.element('logistics-locker').hidden = true;
        context.shell.element('logistics-supply-menus').hidden = true;
        context.shell.status('管理者権限を確認できませんでした。タブレットを開き直してください。');
      }
    }
  }

  context.shell.element('logistics-locker').addEventListener('click', async () => {
    const button = context.shell.element('logistics-locker');
    button.disabled = true;
    try {
      const result = await context.shell.post('tabletLogisticsLocker');
      if (!result.ok) context.shell.status(result.error || 'ロッカー設定を開けませんでした。');
    } catch {
      context.shell.status('ロッカー設定を開けませんでした。');
    } finally {
      button.disabled = false;
    }
  });

  context.shell.element('logistics-supply-menus').addEventListener('click', async () => {
    const button = context.shell.element('logistics-supply-menus');
    button.disabled = true;
    try {
      const result = await context.shell.post('tabletLogisticsSupplyMenus');
      if (!result.ok) context.shell.status(result.error || '医療物資メニュー設定を開けませんでした。');
    } catch {
      context.shell.status('医療物資メニュー設定を開けませんでした。');
    } finally {
      button.disabled = false;
    }
  });

  let logisticsDebug = false;

  let logisticsRequest = 0;

  async function loadLogisticsSettings(version) {
    const refresh = ++logisticsRequest;
    context.shell.element('logistics-counts').replaceChildren();
    context.shell.element('logistics-counts-caption').textContent = '回収地点の登録数（取得中…）';
    try {
      const result = await context.shell.post('tabletLogisticsState');
      if (!context.shell.opened || version !== context.shell.request || refresh !== logisticsRequest) return;
      context.shell.element('logistics-settings').hidden = !result.ok || !result.manager;
      if (!result.ok || !result.manager) return;
      context.shell.element('logistics-debug').checked = logisticsDebug;
      const rows = [];
      let registered = 0,
        daily = 0;
      // Luaの1〜5連番テーブルはJSON配列（0始まり）になる場合がある。
      // 欠番のあるテーブルはキー付きオブジェクトになるため、両方を扱う。
      const gradeCount = (values, grade) => Number(values?.[Array.isArray(values) ? grade - 1 : grade]) || 0;
      for (const grade of [1, 2, 3, 4, 5]) {
        const count = gradeCount(result.counts, grade);
        const quota = gradeCount(result.dailyCounts, grade);
        registered += count;
        daily += quota;
        const row = document.createElement('tr');
        for (const text of ['難易度 ' + grade, count + 'か所', quota + 'か所']) {
          const cell = document.createElement('td');
          cell.textContent = text;
          row.append(cell);
        }
        rows.push(row);
      }
      const total = document.createElement('tr');
      total.className = 'tablet-logistics-counts-total';
      for (const text of ['合計', registered + 'か所', daily + 'か所']) {
        const cell = document.createElement('td');
        cell.textContent = text;
        total.append(cell);
      }
      context.shell.element('logistics-counts').replaceChildren(...rows, total);
      context.shell.element('logistics-counts-caption').textContent = '回収地点の登録数';
    } catch {
      if (context.shell.opened && version === context.shell.request && refresh === logisticsRequest) context.shell.element('logistics-settings').hidden = true;
    }
  }

  context.shell.element('logistics-debug').addEventListener('change', async event => {
    const control = event.target;
    control.disabled = true;
    try {
      const result = await context.shell.post('tabletLogisticsDebug', {
        enabled: control.checked
      });
      if (!result.ok) throw new Error('権限またはリソースの状態を確認してください。');
      logisticsDebug = control.checked;
      context.shell.element('logistics-status').textContent = logisticsDebug ? 'デバッグを有効にしました。' : 'デバッグを無効にしました。';
    } catch (error) {
      control.checked = logisticsDebug;
      context.shell.element('logistics-status').textContent = error.message;
    } finally {
      control.disabled = false;
    }
  });

  context.shell.element('logistics-list').addEventListener('click', async () => {
    const button = context.shell.element('logistics-list');
    button.disabled = true;
    try {
      const result = await context.shell.post('tabletLogisticsList');
      if (!result.ok) context.shell.element('logistics-status').textContent = result.error || '地点一覧を開けませんでした。';
    } catch {
      context.shell.element('logistics-status').textContent = '地点一覧を開けませんでした。';
    } finally {
      button.disabled = false;
    }
  });

  context.shell.element('logistics-place').addEventListener('click', async () => {
    const button = context.shell.element('logistics-place');
    button.disabled = true;
    try {
      const result = await context.shell.post('tabletLogisticsPlace');
      if (!result.ok) context.shell.element('logistics-status').textContent = '設置を開始できませんでした。';
    } finally {
      button.disabled = false;
    }
  });

  context.shell.element('progress-theme').addEventListener('change', async (event) => {
    const select = event.currentTarget;
    const version = context.shell.request;
    select.disabled = true;
    try {
      const result = context.shell.preview ? {
        ok: true,
        theme: select.value
      } : await context.shell.post('tabletProgressTheme', {
        theme: select.value, revision: settingsRevision
      });
      if (!result.ok) throw new Error('save_failed');
      if (version !== context.shell.request) return;
      if (result.features) applyCapabilities(result);
      applyProgressTheme(result.theme);
      if (version === context.shell.request) context.shell.element('progress-status').textContent = context.shell.preview ? 'プレビュー' : '色テーマを保存しました。';
    } catch {
      select.value = progressTheme;
      if (version === context.shell.request) context.shell.element('progress-status').textContent = '色テーマを保存できませんでした。';
    } finally {
      select.disabled = false;
    }
  });
  return {
    applyCapabilities,
    applyProgressTheme,
    loadAccess
  };
}
