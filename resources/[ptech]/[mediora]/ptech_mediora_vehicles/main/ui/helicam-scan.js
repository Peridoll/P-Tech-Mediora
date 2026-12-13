// ヘルメットは普段の視界へ人物マーカーを重ね、ヘリ第4モードは暗い背景を使う。
(() => {
  'use strict';
  const root = document.createElement('section');
  root.id = 'mediora-helicam-scan';
  root.hidden = true;
  root.setAttribute('aria-label', '人物透過スキャン');
  const field = document.createElement('div');
  field.className = 'hc-scan-field';
  const status = document.createElement('div');
  status.className = 'hc-scan-status';
  root.append(field, status);
  document.body.append(root);
  const orbs = [];
  window.addEventListener('message', event => {
    const message = event.data;
    if (!message) return;
    if (message.action === 'helicam:hide') {
      root.hidden = true; field.replaceChildren(); orbs.length = 0; return;
    }
    if (message.action !== 'helicam:scan') return;
    root.setAttribute('data-overlay', message.overlay === true ? 'true' : 'false');
    root.hidden = message.active !== true;
    if (message.active !== true) { field.replaceChildren(); orbs.length = 0; return; }
    let used = 0;
    status.textContent = typeof message.status === 'string' ? message.status : '';
    for (const point of (Array.isArray(message.points) ? message.points : []).slice(0, 128)) {
      if (![point?.x, point?.y, point?.size].every(Number.isFinite)
        || point.x < 0 || point.x > 1 || point.y < 0 || point.y > 1) continue;
      let orb = orbs[used];
      if (!orb) {
        orb = document.createElement('i');
        orb.className = 'hc-scan-orb';
        orbs.push(orb);
        field.append(orb);
      }
      used += 1;
      orb.style.left = `${point.x * 100}%`;
      orb.style.top = `${point.y * 100}%`;
      const size = Math.max(0.8, Math.min(4.5, point.size));
      orb.style.width = `${size}vh`;
      orb.style.height = `${size * 1.4}vh`;
    }
    while (orbs.length > used) orbs.pop().remove();
  });
})();
