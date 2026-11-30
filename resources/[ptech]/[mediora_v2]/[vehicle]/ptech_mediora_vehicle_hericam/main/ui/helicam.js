// カメラ映像はFiveMが描画する。このUIはフォーカスを取得しない表示専用HUD。
(() => {
  'use strict';
  const root = document.createElement('aside');
  root.id = 'mediora-helicam';
  root.hidden = true;
  root.setAttribute('aria-label', 'ヘリカメラ');
  const header = document.createElement('div');
  header.className = 'hc-header';
  const brand = document.createElement('strong');
  brand.textContent = 'MEDIORA / HELICAM';
  const mode = document.createElement('span');
  header.append(brand, mode);
  const reticle = document.createElement('div');
  reticle.className = 'hc-reticle';
  reticle.setAttribute('aria-hidden', 'true');
  const metrics = document.createElement('div');
  metrics.className = 'hc-metrics';
  const help = document.createElement('div');
  help.className = 'hc-help';
  root.append(header, reticle, metrics, help);
  document.body.append(root);

  const names = ['通常映像', '暗視', 'サーマル', '人物透過スキャン'];
  const displayKeys = { MOUSE_LEFT: '左クリック', MOUSE_RIGHT: '右クリック',
    IOM_WHEEL_UP: 'ホイール上', IOM_WHEEL_DOWN: 'ホイール下' };
  const label = value => displayKeys[value] || (typeof value === 'string' ? value : '');
  const number = value => Number.isFinite(value) ? value : 0;
  window.addEventListener('message', event => {
    const message = event.data;
    if (!message || typeof message !== 'object') return;
    if (message.action === 'helicam:hide') { root.hidden = true; return; }
    if (message.action !== 'helicam:show' || !message.data) return;
    const data = message.data;
    const helmet = data.device === 'helmet';
    brand.textContent = helmet ? 'MEDIORA / SCAN HELMET' : 'MEDIORA / HELICAM';
    mode.textContent = names[data.vision] || names[0];
    metrics.textContent = helmet ? `方位 ${Math.round(number(data.heading))}°` : `倍率 ${number(data.zoom).toFixed(1)}×　 方位 ${Math.round(number(data.heading))}°　 対地高度 ${Math.round(number(data.altitude))} m`;
    if (data.mode === 'standard') help.textContent = 'マウス：視点移動　 操作キー：FiveMのキー設定を参照';
    else {
      const keys = data.keys || {};
      help.textContent = `${label(keys.toggle)}：終了　 ${label(keys.vision)}：映像切替`
        + (helmet ? '' : `　 ${label(keys.zoomIn)} / ${label(keys.zoomOut)}：ズーム　 マウス：視点移動`);
    }
    root.hidden = false;
  });
})();
