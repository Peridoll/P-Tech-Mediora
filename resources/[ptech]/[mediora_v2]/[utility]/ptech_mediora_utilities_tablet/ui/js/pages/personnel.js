// personnel画面専用。共通状態・処理はcontextを介して参照する。
export function createPersonnel(context) {
  let canManagePersonnel = false;

  let personnelRequest = 0;

  let personnelAction;

  function resetPersonnel() {
    personnelRequest++;
    personnelAction = undefined;
    context.shell.element('personnel-confirm').hidden = true;
    context.shell.element('personnel-content').hidden = true;
    context.shell.element('personnel-list').replaceChildren();
    context.shell.element('personnel-candidate').replaceChildren();
    context.shell.element('personnel-hire-grade').replaceChildren();
    context.shell.element('personnel-status').textContent = '';
    context.shell.element('personnel-refresh').disabled = false;
  }

  const personnelActions = {
    hire: '採用',
    grade: '階級変更',
    dismiss: '解雇'
  };

  function confirmPersonnel(action, target, level, gradeName) {
    personnelAction = {
      action,
      id: target.id,
      source: target.source,
      currentLevel: target.level,
      level,
    };
    const description = gradeName ? target.name + ' ／ ' + gradeName : target.name;
    context.shell.element('personnel-confirm-text').textContent = description + ' の' + personnelActions[action] + 'を実行しますか？';
    context.shell.element('personnel-confirm').hidden = false;
    context.shell.element('personnel-cancel').focus();
    context.shell.element('personnel-confirm').scrollIntoView({
      block: 'nearest'
    });
  }

  function personnelOptions(select, grades, selected) {
    select.replaceChildren();
    for (const grade of grades) {
      const option = document.createElement('option');
      option.value = grade.level;
      option.textContent = grade.name;
      select.append(option);
    }
    if (selected !== undefined) select.value = String(selected);
  }

  function renderPersonnel(result) {
    const grades = Array.isArray(result.grades) ? result.grades : [];
    const members = Array.isArray(result.members) ? result.members : [];
    const candidates = Array.isArray(result.candidates) ? result.candidates : [];
    const list = context.shell.element('personnel-list');
    context.shell.element('personnel-empty').hidden = members.length > 0;
    for (const member of members) {
      const row = document.createElement('li');
      const name = document.createElement('strong');
      const summary = document.createElement('small');
      name.textContent = member.name;
      summary.textContent = member.grade + ' ／ ' + member.state;
      row.append(name, summary);
      if (member.editable && grades.length) {
        const actions = document.createElement('div');
        actions.className = 'personnel-actions';
        const select = document.createElement('select');
        select.setAttribute('aria-label', member.name + 'の階級');
        personnelOptions(select, grades, member.level);
        const save = document.createElement('button');
        save.type = 'button';
        save.textContent = '変更';
        save.disabled = true;
        select.addEventListener('change', () => {
          save.disabled = Number(select.value) === member.level;
        });
        save.addEventListener('click', () => confirmPersonnel('grade', member, Number(select.value), select.selectedOptions[0].textContent));
        const dismiss = document.createElement('button');
        dismiss.type = 'button';
        dismiss.textContent = '解雇';
        dismiss.className = 'personnel-danger';
        dismiss.addEventListener('click', () => confirmPersonnel('dismiss', member));
        actions.append(select, save, dismiss);
        row.append(actions);
      }
      list.append(row);
    }

    const candidate = context.shell.element('personnel-candidate');
    const hireGrade = context.shell.element('personnel-hire-grade');
    const placeholder = document.createElement('option');
    placeholder.value = '';
    placeholder.textContent = candidates.length ? 'オンラインのプレイヤーを選択' : '採用できるプレイヤーがいません';
    candidate.append(placeholder);
    for (const person of candidates) {
      const option = document.createElement('option');
      option.value = person.id;
      option.textContent = person.name + '（ID ' + person.source + '）';
      candidate.append(option);
    }
    personnelOptions(hireGrade, grades);
    const hire = context.shell.element('personnel-hire');
    hire.disabled = true;
    candidate.onchange = () => {
      hire.disabled = !candidate.value || !grades.length;
    };
    hire.onclick = () => {
      const target = candidates.find(person => person.id === candidate.value);
      if (target && hireGrade.selectedOptions.length) {
        confirmPersonnel('hire', target, Number(hireGrade.value), hireGrade.selectedOptions[0].textContent);
      }
    };
    context.shell.element('personnel-content').hidden = false;
  }

  async function loadPersonnel(message = '') {
    resetPersonnel();
    const version = personnelRequest;
    const notice = context.shell.element('personnel-status');
    context.shell.element('personnel-refresh').disabled = true;
    notice.textContent = message || '隊員名簿を読み込んでいます…';
    try {
      const result = await context.shell.post('tabletPersonnel');
      if (version !== personnelRequest) return;
      if (!result.ok) throw new Error(result.error);
      renderPersonnel(result);
      notice.textContent = message;
    } catch (error) {
      if (version === personnelRequest) notice.textContent = error.message || '隊員名簿を取得できませんでした。';
    } finally {
      if (version === personnelRequest) context.shell.element('personnel-refresh').disabled = false;
    }
  }

  context.shell.element('personnel-back').addEventListener('click', () => context.shell.selectPage('home'));

  context.shell.element('personnel-refresh').addEventListener('click', () => loadPersonnel());

  context.shell.element('personnel-cancel').addEventListener('click', () => {
    personnelAction = undefined;
    context.shell.element('personnel-confirm').hidden = true;
  });

  context.shell.element('personnel-submit').addEventListener('click', async () => {
    if (!context.shell.opened || context.shell.page !== 'personnel' || !personnelAction) return;
    const action = personnelAction;
    resetPersonnel();
    const version = personnelRequest;
    context.shell.element('personnel-refresh').disabled = true;
    context.shell.element('personnel-status').textContent = '変更を保存しています…';
    let message;
    try {
      const result = await context.shell.post('tabletPersonnelAction', action);
      message = result.ok ? personnelActions[action.action] + 'を反映しました。' : result.error;
    } catch {
      message = '変更結果を確認できませんでした。一覧で確認してください。';
    }
    if (version === personnelRequest) loadPersonnel(message);
  });
  return {
    get canManagePersonnel() {
      return canManagePersonnel;
    },
    set canManagePersonnel(value) {
      canManagePersonnel = value;
    },
    resetPersonnel,
    loadPersonnel
  };
}
