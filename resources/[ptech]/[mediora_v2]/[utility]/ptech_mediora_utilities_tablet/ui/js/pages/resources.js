// resources画面専用。共通状態・処理はcontextを介して参照する。
export function createResources(context) {
  let operating = false;

  const actionText = {
    start: ['起動中', '起動完了'],
    stop: ['停止中', '停止完了'],
    restart: ['再起動中', '再起動完了']
  };

  const states = {
    started: '稼働中',
    stopped: '停止中',
    starting: '起動中',
    stopping: '停止処理中',
    missing: '未導入',
    uninitialized: '未初期化',
    unknown: '不明'
  };

  async function refreshResources() {
    if (!context.shell.opened || !context.shell.isAdmin || context.shell.busy) return;
    const version = context.shell.request;
    context.shell.busy = true;
    context.shell.element('refresh').disabled = true;
    if (!operating) context.shell.element('resource-status').textContent = 'リソース情報を取得しています…';
    context.shell.element('resource-list').replaceChildren();
    try {
      const result = await context.shell.post('tabletResources');
      if (!context.shell.opened || context.shell.request !== version) return;
      if (!result.ok) {
        if (result.error === 'forbidden') {
          context.shell.isAdmin = false;
          context.shell.selectPage('settings');
        }
        throw new Error(result.error);
      }
      for (const resource of result.resources) {
        const row = document.createElement('li');
        const name = document.createElement('strong');
        const state = document.createElement('span');
        name.textContent = resource.name;
        state.textContent = states[resource.state] || states.unknown;
        row.dataset.state = resource.state;
        row.dataset.operation = resource.operation?.phase || '';
        const details = document.createElement('div');
        details.className = 'tablet-resource-details';
        details.append(name, state);
        if (resource.operation) {
          const operation = resource.operation;
          const progress = document.createElement('small');
          progress.className = `tablet-operation ${operation.phase}`;
          const labels = actionText[operation.action] || ['処理中', '処理完了'];
          const time = Number.isFinite(operation.time) ? new Date(operation.time * 1000).toLocaleTimeString('ja-JP') : '';
          progress.textContent = `${operation.phase === 'pending' ? labels[0] : operation.phase === 'complete' ? labels[1] : '操作失敗'} ${time}`;
          details.append(progress);
        }
        const controls = document.createElement('div');
        controls.className = 'tablet-resource-controls';
        const consoleOnly = resource.consoleOnly === true;
        if (consoleOnly) {
          const hint = document.createElement('span');
          hint.textContent = 'サーバーコンソールで管理';
          controls.append(hint);
        }
        const actions = consoleOnly ? [] : ['start', 'stop', 'restart'];
        for (const action of actions) {
          const button = document.createElement('button');
          const icon = document.createElement('b');
          icon.textContent = {
            start: '▶',
            stop: '■',
            restart: '↻'
          } [action];
          const label = document.createElement('span');
          label.textContent = {
            start: '起動',
            stop: '停止',
            restart: '再起動'
          } [action];
          button.append(icon, label);
          button.setAttribute('aria-label', `${resource.name} を${label.textContent}`);
          button.dataset.action = action;
          button.disabled = operating || resource.operation?.phase === 'pending' || (action === 'start' ? resource.state !== 'stopped' : resource.state !== 'started');
          button.addEventListener('click', () => operate(resource.name, action));
          controls.append(button);
        }
        row.append(details, controls);
        context.shell.element('resource-list').append(row);
      }
      if (!operating) context.shell.element('resource-status').textContent = result.resources.length ? '稼働状況の一覧' : '対象のリソースがありません。';
    } catch {
      if (context.shell.opened && version === context.shell.request) context.shell.status('リソース情報を取得できませんでした。権限・アイテムの所持を確認してください。');
    } finally {
      if (version === context.shell.request) {
        context.shell.busy = false;
        context.shell.element('refresh').disabled = false;
      }
    }
  }

  async function operate(name, action) {
    if (operating || !context.shell.opened || !context.shell.isAdmin) return;
    const version = context.shell.request;
    operating = true;
    context.shell.status('');
    for (const button of context.shell.element('resource-list').querySelectorAll('button')) button.disabled = true;
    context.shell.element('refresh').disabled = true;
    context.shell.element('resource-status').dataset.phase = 'pending';
    context.shell.element('resource-status').textContent = `${name}：${actionText[action][0]}…`;
    for (const row of context.shell.element('resource-list').children) {
      if (row.querySelector('strong')?.textContent === name) row.dataset.operation = 'pending';
    }
    try {
      const result = await context.shell.post('tabletResourceAction', {
        name,
        action
      });
      if (!context.shell.opened || context.shell.request !== version) return;
      if (!result.ok) {
        const errors = {
          command_permission: 'リソース操作の実行権限が未設定です。サーバー管理者に設定を確認してください。',
          core_protected: 'Coreはサーバーコンソールで管理してください。',
          forbidden: '管理者権限がありません。',
          busy: '別の操作が処理中です。少し待ってから更新してください。',
          operation_failed: '操作に失敗しました。サーバーログを確認してください。',
          invalid_state: '状態が変わりました。更新して再度操作してください。'
        };
        throw new Error(errors[result.error] || '操作できませんでした。権限とアイテムの所持を確認してください。');
      }
      operating = false;
      await refreshResources();
      if (context.shell.opened && context.shell.request === version) {
        context.shell.element('resource-status').dataset.phase = 'complete';
        context.shell.element('resource-status').textContent = `${name}：${actionText[action][1]}`;
      }
    } catch (error) {
      if (context.shell.opened && context.shell.request === version) {
        operating = false;
        await refreshResources();
        context.shell.element('resource-status').dataset.phase = 'failed';
        context.shell.element('resource-status').textContent = `${name}：操作失敗・結果未確認`;
        context.shell.status(error.message);
      }
    } finally {
      if (context.shell.request === version) {
        operating = false;
        context.shell.element('refresh').disabled = false;
      }
    }
  }
  return {
    get operating() {
      return operating;
    },
    set operating(value) {
      operating = value;
    },
    refreshResources
  };
}
