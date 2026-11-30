import { initializeTablet } from './tablet.js';
import { initializeOperations } from './operations.js';

// 固定の画面HTMLを先に読み込み、DOMが揃ってからハンドラを登録する。
async function loadPages() {
  const placeholders = [...document.querySelectorAll('[data-page-source]')];
  const fragments = await Promise.all(placeholders.map(async (placeholder) => {
    const response = await fetch(placeholder.dataset.pageSource);
    if (!response.ok) throw new Error('画面を読み込めませんでした。');
    const template = document.createElement('template');
    template.innerHTML = await response.text();
    return template.content;
  }));
  placeholders.forEach((placeholder, index) => placeholder.replaceWith(fragments[index]));
}

async function start() {
  const status = document.getElementById('tablet-bootstrap-status');
  try {
    if (location.protocol === 'file:') {
      throw new Error('ローカルHTTPサーバー経由でindex.htmlを開いてください。');
    }
    const inGame = typeof GetParentResourceName === 'function';
    document.documentElement.classList.toggle('in-game', inGame);
    document.documentElement.classList.toggle('is-preview', !inGame);
    await loadPages();
    let openTablet;
    if (!inGame) {
      const { initializePreview } = await import('./preview.js');
      openTablet = initializePreview();
    }
    initializeOperations();
    initializeTablet();
    status.hidden = true;
    if (openTablet) openTablet();
  } catch (error) {
    status.textContent = error.message || 'タブレットの初期化に失敗しました。';
    status.hidden = false;
  }
}

start();
