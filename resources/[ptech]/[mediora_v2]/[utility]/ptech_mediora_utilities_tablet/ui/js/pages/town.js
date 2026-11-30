// town画面専用。共通状態・処理はcontextを介して参照する。
export function createTown(context) {
  let townUrl = '';

  function setGuideUrl(value) {
    townUrl = typeof value === 'string' && /^https:\/\//.test(value) ? value : '';
  }

  const townFrame = context.shell.element('town-frame');

  const townStatus = context.shell.element('town-status');

  function resetTown() {
    townFrame.removeAttribute('src');
    townStatus.textContent = '';
  }

  function loadTown() {
    if (!townUrl) { townStatus.textContent = 'ガイドの接続先が設定されていません。'; return; }
    townStatus.textContent = '読み込み中…';
    townFrame.src = townUrl;
  }

  townFrame.addEventListener('load', () => {
    if (context.shell.opened && context.shell.page === 'town' && townFrame.getAttribute('src') === townUrl) townStatus.textContent = '';
  });

  context.shell.element('town-reload').addEventListener('click', loadTown);
  return {
    setGuideUrl,
    resetTown,
    loadTown
  };
}
