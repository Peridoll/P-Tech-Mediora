// 無線の実名・参加者は接続先、表示番号帯・設定名はCore v2の共通設定を使う。
export function createIncidents(context) {
  const $ = context.shell.$;
  const node = context.shell.node;
  let emsFrequency;
  let settings;
  let editorRevision = 0;
  let editorOpen = false;
  let saving = false;
  let draftNames = {};
  const expandedIncidents = new Set();
  const incidentPasswords = new Map();

  function closeEditor() {
    editorOpen = false;
    $('op-incident-settings').hidden = true;
    $('op-incident-settings-toggle').setAttribute('aria-expanded', 'false');
  }

  function collectNames() {
    for (const input of $('op-incident-names').querySelectorAll('input[data-frequency]')) {
      draftNames[input.dataset.frequency] = input.value;
    }
  }

  function renderNameInputs() {
    collectNames();
    const first = Number($('op-incident-first').value);
    const last = Number($('op-incident-last').value);
    if (!settings || !Number.isInteger(first) || !Number.isInteger(last) || first > last
      || first < settings.minFrequency || last > settings.maxFrequency) return;
    const list = $('op-incident-names');
    list.replaceChildren();
    for (let frequency = first; frequency <= last; frequency += 1) {
      const key = String(frequency);
      const label = node('label', key + '番');
      const input = node('input');
      input.type = 'text';
      input.maxLength = 40;
      input.required = true;
      input.dataset.frequency = key;
      input.value = draftNames[key] ?? settings.defaultName;
      label.append(input);
      list.append(label);
    }
  }

  function openEditor(force = false) {
    if (!settings?.canManage || (saving && !force)) return;
    editorOpen = true;
    editorRevision = settings.revision;
    draftNames = { ...settings.names };
    $('op-incident-names').replaceChildren();
    for (const id of ['first', 'last']) {
      const input = $('op-incident-' + id);
      input.min = String(settings.minFrequency);
      input.max = String(settings.maxFrequency);
      input.value = String(settings[id]);
    }
    renderNameInputs();
    $('op-incident-settings-status').textContent = '';
    $('op-incident-settings').hidden = false;
    $('op-incident-settings-toggle').setAttribute('aria-expanded', 'true');
  }

  function displayName(channel) {
    if (channel.restricted) return '利用制限あり';
    const base = settings.names[String(Math.floor(Number(channel.freq)))] || settings.defaultName;
    const live = String(channel.title || '').trim();
    return live && live !== settings.defaultRadioTitle && live !== base ? `${live} ( ${base} )` : base;
  }

  function renderChannel(channel) {
    const key = String(channel.freq);
    const count = Number(channel.count) || 0;
    const active = count > 0 && !channel.restricted;
    const card = node(active ? 'details' : 'article', undefined, 'op-radio-entry' + (active ? ' is-active' : ' is-inactive'));
    const summary = node(active ? 'summary' : 'div', undefined, 'op-radio-summary');
    summary.append(node('strong', key), node('span', displayName(channel)), node('span', channel.restricted ? '—' : count + '人', 'op-radio-count'));
    card.append(summary);
    if (!active) return card;
    card.open = expandedIncidents.has(key);
    card.addEventListener('toggle', () => {
      if (card.open) expandedIncidents.add(key); else expandedIncidents.delete(key);
    });
    const membersArea = node('div', undefined, 'op-radio-members');
    for (const [label, members] of [['PD', channel.pd || []], ['EMS', channel.ems || []]]) {
      membersArea.append(node('h3', label + '（' + members.length + '人）'));
      const names = node('ul');
      for (const member of members) names.append(node('li', member.name + '（' + member.id + '）'));
      if (!members.length) names.append(node('li', '参加者なし'));
      membersArea.append(names);
    }
    const joinable = channel.joinable !== false;
    const pass = node('input');
    pass.type = 'password';
    pass.placeholder = '無線パスワード';
    pass.maxLength = 16;
    pass.hidden = !channel.locked || !joinable;
    pass.setAttribute('aria-label', '無線パスワード');
    pass.value = incidentPasswords.get(key) || '';
    pass.addEventListener('input', () => incidentPasswords.set(key, pass.value));
    const join = context.shell.button(joinable ? '無線に参加' : '参加できません', () => context.shell.act(async (version) => {
      await context.shell.request('tabletIncidentJoin', { freq: Number(channel.freq), password: pass.value });
      if (version === context.shell.generation) {
        incidentPasswords.delete(key);
        pass.value = '';
        context.shell.status('周波数 ' + channel.freq + ' に参加しました。');
      }
    }));
    join.disabled = !joinable;
    membersArea.append(pass, join);
    card.append(membersArea);
    return card;
  }

  async function loadIncidents(version = context.shell.generation) {
    const applyPermission = (value) => {
      if (version === context.shell.generation && context.shell.page === 'incidents') {
        settings = value;
        $('op-incident-settings-toggle').hidden = value?.canManage !== true;
        if (value?.canManage !== true) closeEditor();
      }
    };
    let result;
    let display;
    try {
      [result, display] = await Promise.all([
        context.shell.request('tabletIncidents'),
        context.shell.request('tabletIncidentSettings').then((value) => {
          applyPermission(value);
          return value;
        }).catch((error) => { applyPermission(null); throw error; }),
      ]);
    } catch (error) {
      if (version === context.shell.generation && context.shell.page === 'incidents') {
        $('op-incident-list').replaceChildren();
        $('op-incident-idle-list').replaceChildren();
        $('op-incident-idle-summary').textContent = '未使用の無線';
      }
      throw error;
    }
    if (version !== context.shell.generation || context.shell.page !== 'incidents') return;
    settings = display;
    emsFrequency = result.emsFrequency;
    $('op-incident-range').textContent = `${settings.first}〜${settings.last}番 / 使用中の無線・PD／EMS参加者`;
    $('op-incident-settings-toggle').hidden = settings.canManage !== true;
    if (!settings.canManage) closeEditor();
    // 定期更新で入力値・保存時のrevisionを上書きしない。競合はサーバーで拒否する。
    const channels = new Map();
    for (let frequency = settings.first; frequency <= settings.last; frequency += 1) {
      channels.set(frequency, { freq: frequency, count: 0, title: '' });
    }
    for (const channel of result.channels || []) {
      const frequency = Number(channel.freq);
      const band = Math.floor(frequency);
      if (Number.isFinite(frequency) && band >= settings.first && band <= settings.last) channels.set(frequency, channel);
    }
    const list = $('op-incident-list');
    const idle = $('op-incident-idle-list');
    list.replaceChildren();
    idle.replaceChildren();
    const activeFrequencies = new Set();
    let idleCount = 0;
    for (const [frequency, channel] of [...channels].sort((a, b) => a[0] - b[0])) {
      const active = Number(channel.count) > 0 && !channel.restricted;
      if (active) {
        activeFrequencies.add(String(frequency));
        list.append(renderChannel(channel));
      } else {
        idleCount += 1;
        idle.append(renderChannel(channel));
      }
    }
    $('op-incident-idle-summary').textContent = `未使用の無線（${idleCount}）`;
    if (!activeFrequencies.size) list.append(node('p', '現在、使用中の無線はありません。', 'tablet-muted'));
    for (const key of expandedIncidents) if (!activeFrequencies.has(key)) expandedIncidents.delete(key);
    for (const key of incidentPasswords.keys()) if (!activeFrequencies.has(key)) incidentPasswords.delete(key);
    context.shell.status('5秒ごとに更新 / 最終取得 ' + new Date().toLocaleTimeString('ja-JP'));
  }

  $('op-incident-settings-toggle').addEventListener('click', () => {
    if (editorOpen) closeEditor(); else openEditor();
  });
  $('op-incident-settings-cancel').addEventListener('click', closeEditor);
  document.addEventListener('mediora:page', (event) => {
    if (event.detail !== 'incidents') closeEditor();
  });
  for (const id of ['first', 'last']) {
    $('op-incident-' + id).addEventListener('change', renderNameInputs);
  }
  $('op-incident-settings-form').addEventListener('submit', (event) => {
    event.preventDefault();
    if (!settings?.canManage || saving || !$('op-incident-settings-form').reportValidity()) return;
    if (context.shell.busy) {
      $('op-incident-settings-status').textContent = '情報を更新中です。少し待ってから保存してください。';
      return;
    }
    collectNames();
    const version = context.shell.generation;
    const payload = {
      first: Number($('op-incident-first').value), last: Number($('op-incident-last').value),
      names: { ...draftNames }, revision: editorRevision,
    };
    context.shell.act(async () => {
      saving = true;
      $('op-incident-settings-save').disabled = true;
      try {
        const result = await context.shell.request('tabletIncidentSettingsSave', payload);
        if (version !== context.shell.generation || context.shell.page !== 'incidents') return;
        settings = result;
        openEditor(true);
        $('op-incident-settings-status').textContent = '保存しました。';
        try { await loadIncidents(version); } catch (error) {
          if (version === context.shell.generation) {
            $('op-incident-settings-status').textContent = '保存しました。一覧の更新はできませんでした。';
            context.shell.status(error.message);
          }
        }
      } catch (error) {
        if (version === context.shell.generation) $('op-incident-settings-status').textContent = error.message;
      } finally {
        saving = false;
        $('op-incident-settings-save').disabled = false;
      }
    });
  });
  $('op-incident-refresh').addEventListener('click', () => context.shell.act(loadIncidents));
  $('op-incident-return').addEventListener('click', () => context.shell.act(async (version) => {
    if (emsFrequency === undefined) await loadIncidents(version);
    if (version !== context.shell.generation) return;
    await context.shell.request('tabletIncidentJoin', { freq: Number(emsFrequency) });
    if (version === context.shell.generation) context.shell.status('EMS無線に戻りました。');
  }));
  return {
    get emsFrequency() { return emsFrequency; },
    set emsFrequency(value) { emsFrequency = value; },
    get expandedIncidents() { return expandedIncidents; },
    get incidentPasswords() { return incidentPasswords; },
    loadIncidents,
  };
}
