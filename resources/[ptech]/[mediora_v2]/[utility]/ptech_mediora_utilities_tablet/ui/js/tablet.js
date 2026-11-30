import { postNui } from './transport.js';
import {
  createSettings
} from './pages/settings.js';
import {
  createHome
} from './pages/home.js';
import {
  createCharts
} from './pages/charts.js';
import {
  createResources
} from './pages/resources.js';
import {
  createShop
} from './pages/shop.js';
import {
  createPersonnel
} from './pages/personnel.js';
import {
  createTown
} from './pages/town.js';

// タブレット共通の表示・権限・画面切替。
export function initializeTablet() {
  const element = (id) => document.getElementById(`tablet-${id}`);
  const tablet = document.getElementById('tablet');
  const preview = typeof GetParentResourceName !== 'function';
  let opened = false;
  let openGeneration;
  let request = 0;
  let busy = false;
  let transition;

  function animateTablet(visible) {
    transition?.cancel();
    tablet.hidden = false;
    tablet.inert = !visible;
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) {
      tablet.hidden = !visible;
      return;
    }
    const effect = element('shutter').animate([{
      clipPath: 'inset(0 0 0 0)',
      opacity: 1,
      offset: 0
    }, {
      clipPath: 'inset(0 0 0 0)',
      opacity: 1,
      offset: .17
    }, {
      clipPath: 'inset(0 0 100% 0)',
      opacity: 1,
      offset: 1
    }, ], {
      duration: visible ? 380 : 260,
      direction: visible ? 'normal' : 'reverse',
      easing: 'cubic-bezier(.25,.65,.25,1)',
      fill: 'both'
    });
    transition = effect;
    effect.onfinish = () => {
      if (transition !== effect) return;
      tablet.hidden = !visible;
      effect.cancel();
      transition = undefined;
    };
  }
  const post = (route, data = {}) => postNui(route, data);
  let page = 'home';
  const context = {
    shell: {
      get element() {
        return element;
      },
      get tablet() {
        return tablet;
      },
      get preview() {
        return preview;
      },
      get opened() {
        return opened;
      },
      set opened(value) {
        opened = value;
      },
      get request() {
        return request;
      },
      set request(value) {
        request = value;
      },
      get busy() {
        return busy;
      },
      set busy(value) {
        busy = value;
      },
      post,
      get page() {
        return page;
      },
      set page(value) {
        page = value;
      },
      get isAdmin() {
        return isAdmin;
      },
      set isAdmin(value) {
        isAdmin = value;
      },
      status,
      selectPage
    },
    pages: {}
  };
  context.pages.settings = createSettings(context);
  context.pages.home = createHome(context);
  context.pages.charts = createCharts(context);
  context.pages.resources = createResources(context);
  context.pages.shop = createShop(context);
  context.pages.personnel = createPersonnel(context);
  context.pages.town = createTown(context);
  let isAdmin = false;

  function status(text) {
    element('status').textContent = text;
    element('status').hidden = !text;
  }
  const menuSidebar = document.querySelector('.tablet-sidebar');
  const menuIndicator = element('selection-indicator');
  let menuAnimation;

  function moveMenuIndicator(animate = true) {
    const selected = menuSidebar.querySelector('button.selected');
    if (!opened || !selected || selected.hidden) {
      menuAnimation?.cancel();
      menuAnimation = undefined;
      menuIndicator.hidden = true;
      return;
    }
    const wasVisible = !menuIndicator.hidden;
    menuIndicator.hidden = false;
    menuIndicator.style.height = selected.getBoundingClientRect().height + 'px';
    const sidebarBounds = menuSidebar.getBoundingClientRect();
    const targetY = selected.getBoundingClientRect().top - sidebarBounds.top + menuSidebar.scrollTop;
    const currentY = wasVisible ?
      menuIndicator.getBoundingClientRect().top - sidebarBounds.top + menuSidebar.scrollTop : targetY;
    menuAnimation?.cancel();
    menuAnimation = undefined;
    const transform = y => 'translateX(-50%) translateY(' + y + 'px)';
    menuIndicator.style.transform = transform(targetY);
    if (!animate || !wasVisible || Math.abs(targetY - currentY) < .5 || matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    const direction = Math.sign(targetY - currentY) || 1;
    const effect = menuIndicator.animate([{
      transform: transform(currentY),
      filter: 'blur(0px)',
      offset: 0
    }, {
      transform: transform(currentY - direction * 4),
      filter: 'blur(.3px)',
      offset: .12,
      easing: 'cubic-bezier(.2,.7,.25,1)'
    }, {
      transform: transform(targetY + direction * 11),
      filter: 'blur(2.4px)',
      offset: .66,
      easing: 'cubic-bezier(.45,0,.85,.4)'
    }, {
      transform: transform(targetY - direction * 3),
      filter: 'blur(.5px)',
      offset: .86,
      easing: 'cubic-bezier(.2,.8,.25,1)'
    }, {
      transform: transform(targetY),
      filter: 'blur(0px)',
      offset: 1
    }, ], {
      duration: 390,
      fill: 'both',
      easing: 'cubic-bezier(.2,.8,.2,1)'
    });
    menuAnimation = effect;
    effect.onfinish = () => {
      if (menuAnimation !== effect) return;
      menuAnimation = undefined;
      effect.cancel();
      moveMenuIndicator(false);
    };
  }
  const menuObserver = new ResizeObserver(() => {
    if (!menuAnimation) moveMenuIndicator(false);
  });
  menuObserver.observe(menuSidebar);
  menuObserver.observe(document.querySelector('.tablet-navigation'));
  menuSidebar.addEventListener('scroll', () => {
    if (!menuAnimation) moveMenuIndicator(false);
  });
  window.addEventListener('resize', () => moveMenuIndicator(false));
  let noticeTransition;

  function animateNoticePage(entering = false) {
    noticeTransition?.cancel();
    noticeTransition = undefined;
    if (!entering || !opened || matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    const effect = element('notices').animate([{
      opacity: 0,
      transform: 'translateY(14px)'
    }, {
      opacity: 1,
      transform: 'translateY(0)'
    }, ], {
      duration: 300,
      easing: 'cubic-bezier(.2,.8,.2,1)'
    });
    noticeTransition = effect;
    effect.onfinish = () => {
      if (noticeTransition !== effect) return;
      noticeTransition = undefined;
      effect.cancel();
    };
  }

  function selectPage(next) {
    if (next !== 'shop' && context.pages.shop.shopDrag) context.pages.shop.clearShopDrag();
    if (!['home', 'notices', 'charts', 'incidents', 'expenses', 'work', 'bonus', 'shop', 'town', 'personnel', 'settings', 'resources'].includes(next)) return;
    if (next === 'resources' && !isAdmin) return;
    if (next === 'personnel' && !context.pages.personnel.canManagePersonnel) return;
    if (page === 'personnel' && next !== page) context.pages.personnel.resetPersonnel();
    if (page === 'town' && next !== page) context.pages.town.resetTown();
    if (next !== page && (page === 'charts' || next === 'charts')) context.pages.charts.resetCharts();
    if (['home', 'notices'].includes(page) || ['home', 'notices'].includes(next)) context.pages.home.resetHome();
    if (next === 'shop' && page !== 'shop') context.pages.shop.shopSearch.value = '';
    const openingNotices = next === 'notices' && page !== 'notices';
    page = next;
    document.dispatchEvent(new CustomEvent('mediora:page', {
      detail: next
    }));
    for (const id of ['home', 'notices', 'charts', 'incidents', 'expenses', 'work', 'bonus', 'shop', 'town', 'personnel', 'settings', 'resources']) element(id).hidden = id !== page;
    animateNoticePage(openingNotices);
    element('admin-link').hidden = !isAdmin;
    element('logistics-locker').hidden = !isAdmin;
    element('logistics-supply-menus').hidden = !isAdmin;
    document.querySelectorAll('.tablet-sidebar [data-page]').forEach((button) => {
      const selected = button.dataset.page === page;
      const parent = (page === 'resources' && button.dataset.page === 'settings') ||
        (['town', 'notices'].includes(page) && button.dataset.page === 'home');
      button.classList.toggle('selected', selected || parent);
      button.setAttribute('aria-current', selected ? 'page' : parent ? 'location' : 'false');
    });
    moveMenuIndicator();
    if (page === 'home' || page === 'notices') context.pages.home.loadHome();
    if (page === 'town') context.pages.town.loadTown();
    if (page === 'shop') context.pages.shop.loadShop();
    if (page === 'personnel') context.pages.personnel.loadPersonnel();
    if (page === 'resources') context.pages.resources.refreshResources();
    if (page === 'settings') context.pages.settings.loadAccess(request);
  }

  function setVisible(visible) {
    if (!visible) context.pages.shop.clearShopDrag();
    opened = visible;
    if (!visible) document.dispatchEvent(new CustomEvent('mediora:page', {
      detail: null
    }));
    if (!visible) moveMenuIndicator(false);
    element('profile-name').textContent = '—';
    element('profile-role').textContent = '—';
    animateTablet(visible);
    const version = ++request;
    context.pages.charts.resetCharts();
    if (!visible) {
      animateNoticePage();
      context.pages.home.resetHome();
      context.pages.town.resetTown();
    }
    busy = false;
    context.pages.resources.operating = false;
    element('resource-status').dataset.phase = '';
    isAdmin = false;
    context.pages.personnel.canManagePersonnel = false;
    element('personnel-link').hidden = true;
    context.pages.personnel.resetPersonnel();
    element('admin-link').hidden = true;
    element('logistics-locker').hidden = true;
    element('logistics-supply-menus').hidden = true;
    element('refresh').disabled = false;
    element('resource-list').replaceChildren();
    status('');
    if (visible) {
      selectPage('home');
      document.querySelector('[data-page="home"]').focus();
      context.pages.settings.loadAccess(version);
    }
  }
  async function refreshRecoveries() {
    const banner = element('recovery-status');
    try {
      const result = await post('tabletRecoveries');
      const rows = result.recoveries || [];
      banner.hidden = rows.length === 0;
      banner.textContent = rows.some(row => row.status !== 'complete')
        ? '確認待ちの操作があります。再送せず、一覧を確認してからタブレットを開き直してください。'
        : rows.length ? '前回の操作結果が届いています。各一覧を更新して確認してください。' : '';
      for (const row of rows) {
        if (row.status === 'complete') await post('tabletRequestAck', { id: row.id });
      }
    } catch { banner.hidden = true; }
  }

  async function close() {
    if (!opened) return;
    if (preview) {
      setVisible(false);
      return;
    }
    const generation = openGeneration;
    try {
      await post('tabletClose', {
        generation
      });
    } catch {
      if (opened && openGeneration === generation) {
        status('閉じられませんでした。Esc またはホームボタンでもう一度お試しください。');
      }
    }
  }
  window.addEventListener('message', ({
    data,
    source
  }) => {
    if (data?.action === 'shop:owned' && typeof data.id === 'string' && Number.isFinite(data.count) && data.count >= 0) {
      const item = context.pages.shop.shopItems.find(entry => entry.id === data.id);
      if (item) item.owned = data.count;
      for (const label of element('shop-items').querySelectorAll('.shop-owned')) {
        if (label.dataset.itemId === data.id) label.textContent = '所持 ' + data.count.toLocaleString('ja-JP') + '個';
      }
    }
    if (source && source !== window && source !== window.parent) return;
    if (data?.action === 'progress:theme') context.pages.settings.applyProgressTheme(data.theme);
    if (data?.action === 'tablet:capabilities') context.pages.settings.applyCapabilities(data.capabilities);
    if (data?.action === 'tablet:open') {
      openGeneration = data.generation;
      setVisible(true);
      refreshRecoveries();
      if (!preview) post('tabletOpened', {
        generation: openGeneration
      }).catch(console.error);
    }
    if (data?.action === 'tablet:close') setVisible(false);
  });
  window.addEventListener('keydown', (event) => {
    if (!opened) return;
    if (event.key === 'Escape' && !element('notice-delete-confirm').hidden) {
      event.preventDefault();
      if (!context.pages.home.announcementSaving) {
        context.pages.home.resetNoticeDeletion();
        element('notice-detail-delete').focus();
      }
      return;
    }
    if ((event.key === 'ArrowUp' || event.key === 'ArrowDown') &&
      !event.altKey && !event.ctrlKey && !event.metaKey && !event.shiftKey &&
      !event.isComposing &&
      !event.target?.closest?.('input, textarea, select, [contenteditable]:not([contenteditable="false"])')) {
      const menu = [...tablet.querySelectorAll('.tablet-sidebar button[data-page]:not(:disabled)')]
        .filter(button => !button.closest('[hidden]') && button.getClientRects().length > 0);
      if (menu.length) {
        event.preventDefault();
        if (event.repeat) return;
        const current = menu.findIndex(button => button.classList.contains('selected'));
        const direction = event.key === 'ArrowDown' ? 1 : -1;
        const index = current < 0 ? 0 : (current + direction + menu.length) % menu.length;
        const target = menu[index];
        target.focus({
          preventScroll: true
        });
        const bounds = menuSidebar.getBoundingClientRect();
        const targetBounds = target.getBoundingClientRect();
        if (targetBounds.top < bounds.top) {
          menuSidebar.scrollTop += targetBounds.top - bounds.top;
        } else if (targetBounds.bottom > bounds.bottom) {
          menuSidebar.scrollTop += targetBounds.bottom - bounds.bottom;
        }
        target.click();
        return;
      }
    }
    if (event.key === 'Escape') {
      event.preventDefault();
      close();
    }
    if (event.key === 'Tab') {
      const buttons = [...tablet.querySelectorAll('button:not(:disabled), input:not(:disabled), select:not(:disabled)')].filter((button) => !button.closest('[hidden]'));
      const first = buttons[0],
        last = buttons[buttons.length - 1];
      if (event.shiftKey && document.activeElement === first) {
        event.preventDefault();
        last.focus();
      } else if (!event.shiftKey && document.activeElement === last) {
        event.preventDefault();
        first.focus();
      }
    }
  });
  document.querySelectorAll('[data-page]').forEach((button) => button.addEventListener('click', () => {
    if (button.dataset.page === 'charts') context.pages.charts.openChartPage();
    else selectPage(button.dataset.page);
  }));
  element('refresh').addEventListener('click', () => {
    status('');
    context.pages.resources.refreshResources();
  });
  element('home-button').addEventListener('click', close);
  if (preview) setVisible(true);
  else {
    let attempts = 0;
    const initialize = () => post('tabletReady').catch(() => {
      if (++attempts < 5) setTimeout(initialize, 1000);
      else status('初期化に失敗しました。リソースの稼働状況を確認してください。');
    });
    initialize();
  }

}
