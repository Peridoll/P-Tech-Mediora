import { postNui } from './transport.js';
import {
  createExpenses
} from './pages/expenses.js';
import {
  createIncidents
} from './pages/incidents.js';
import {
  createWork
} from './pages/work.js';
import {
  createBonus
} from './pages/bonus.js';

// 業務画面共通の通信・状態管理・ページ切替。
export function initializeOperations() {
  const $ = id => document.getElementById(id);
  const money = value => '¥' + Number(value || 0).toLocaleString('ja-JP');
  const date = value => new Date(Number(value) * 1000).toLocaleString('ja-JP');
  const labels = {
    incident: '事件対応',
    vehicle: '車両整備',
    other: 'その他',
    bonus: 'ボーナス'
  };
  const states = {
    pending: '審査待ち',
    returned: '差戻し',
    approved: '受取待ち',
    paid: '受取済み',
    withdrawn: '取下げ',
    paying: '支払結果の確認が必要',
    carried: '次回へ繰越済み'
  };
  const node = (tag, text, cls) => {
    const value = document.createElement(tag);
    if (text !== undefined) value.textContent = text;
    if (cls) value.className = cls;
    return value;
  };
  const button = (text, handler, cls) => {
    const value = node('button', text, cls || 'op-button');
    value.type = 'button';
    value.addEventListener('click', handler);
    return value;
  };
  const workLabels = {
    treatment: '治療',
    revive: '蘇生',
    maintenance: '整備',
    refuel: '給油',
    hospital: '院内作業',
    incident_small: '小型対応',
    incident_semi_medium: '準中型対応',
    incident_medium: '中型対応',
    incident_semi_large: '準大型対応',
    incident_large: '大型対応',
    incident_extra_large: '超大型対応',
    incident_special_large: '特殊大型対応'
  };
  let page, generation = 0,
    busy = false,
    timer;
  const status = message => {
    const el = $('op-' + page + '-status');
    if (el) el.textContent = message;
  };
  const responseError = result => new Error(result?.error || '処理結果を確認できませんでした。更新して確認してください。');
  const context = {
    shell: {
      get $() {
        return $;
      },
      get money() {
        return money;
      },
      get date() {
        return date;
      },
      get labels() {
        return labels;
      },
      get states() {
        return states;
      },
      get node() {
        return node;
      },
      get button() {
        return button;
      },
      get workLabels() {
        return workLabels;
      },
      get page() {
        return page;
      },
      set page(value) {
        page = value;
      },
      get generation() {
        return generation;
      },
      set generation(value) {
        generation = value;
      },
      get busy() {
        return busy;
      },
      set busy(value) {
        busy = value;
      },
      get status() {
        return status;
      },
      request,
      act,
      confirmIn,
      datetime,
      periodValues,
      table
    },
    pages: {}
  };
  context.pages.expenses = createExpenses(context);
  context.pages.incidents = createIncidents(context);
  context.pages.work = createWork(context);
  context.pages.bonus = createBonus(context);
  async function request(route, data = {}) {
    const result = await postNui(route, data);
    if (!result?.ok) throw responseError(result);
    return result;
  }
  async function act(fn) {
    if (busy) return;
    busy = true;
    const version = generation;
    status('処理中…');
    try {
      await fn(version);
    } catch (error) {
      if (version === generation) status(error.message);
    } finally {
      if (version === generation) busy = false;
    }
  }

  function confirmIn(container, text, label, fn) {
    container.querySelector('.op-confirm')?.remove();
    const box = node('section', undefined, 'op-confirm');
    box.append(node('p', text), button('キャンセル', () => box.remove()), button(label, () => act(fn), 'op-button op-primary'));
    container.append(box);
    box.scrollIntoView({
      block: 'nearest'
    });
  }

  function datetime(value) {
    const d = new Date(value * 1000);
    return new Date(d - d.getTimezoneOffset() * 60000).toISOString().slice(0, 16);
  }

  function periodValues(prefix) {
    return {
      startAt: Math.floor(new Date($(prefix + '-start').value).getTime() / 1000),
      endAt: Math.floor(new Date($(prefix + '-end').value).getTime() / 1000)
    };
  }

  function setPeriod(prefix) {
    const now = new Date(),
      today = new Date(now);
    today.setHours(0, 0, 0, 0);
    $(prefix + '-start').value = datetime(today / 1000);
    $(prefix + '-end').value = datetime(now / 1000);
  }

  function table(headers, rows) {
    const el = node('table', undefined, 'op-table'),
      head = node('tr');
    headers.forEach(h => head.append(node('th', h)));
    el.append(head);
    for (const cells of rows) {
      const tr = node('tr');
      cells.forEach(c => tr.append(node('td', c)));
      el.append(tr);
    }
    return el;
  }
  document.addEventListener('mediora:page', event => {
    page = event.detail;
    generation++;
    busy = false;
    clearInterval(timer);
    context.pages.bonus.bonusSnapshot = undefined;
    context.pages.incidents.expandedIncidents.clear();
    context.pages.incidents.incidentPasswords.clear();
    const version = generation;
    if (page === 'expenses') {
      context.pages.expenses.expenses = undefined;
      context.pages.expenses.awards = [];
      context.pages.expenses.composing = false;
      context.pages.expenses.editing = undefined;
      $('op-expense-list').replaceChildren();
      $('op-expense-detail').replaceChildren();
      act(context.pages.expenses.loadExpenses);
    }
    if (page === 'incidents') {
      context.pages.incidents.emsFrequency = undefined;
      $('op-incident-list').replaceChildren();
      act(context.pages.incidents.loadIncidents);
      timer = setInterval(() => {
        if (!busy) act(context.pages.incidents.loadIncidents);
      }, 5000);
    }
    if (page === 'work') {
      setPeriod('op-work');
      $('op-work-all').checked = false;
      act(context.pages.work.loadWork);
    }
    if (page === 'bonus') {
      setPeriod('op-bonus');
      $('op-bonus-preview').replaceChildren();
      act(context.pages.bonus.loadBonus);
    }
    if (!['expenses', 'incidents', 'work', 'bonus'].includes(page)) return;
    status('読み込み中…');
  });

}
