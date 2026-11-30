(() => {
  const root = document.createElement('section');
  root.id = 'private-billing'; root.hidden = true;
  root.innerHTML = `<article class="pb-card" role="dialog" aria-modal="true" aria-labelledby="pb-title">
    <header class="pb-header"><h1 id="pb-title">個人医の請求</h1><button type="button" id="pb-close" aria-label="閉じる">×</button></header>
    <section id="pb-invoice">
      <div class="pb-patient"><span>請求先</span><strong id="pb-patient"></strong></div>
      <form id="pb-form"><label class="pb-amount-label" for="pb-preset">診療内容</label><select id="pb-preset"><option value="none">－ 0万</option><option value="heal">治療 40万</option><option value="revive">蘇生 120万</option></select>
      <label class="pb-check"><input id="pb-no-crutch" type="checkbox">松葉杖なし ＋280万</label>
      <label class="pb-amount-label" for="pb-amount">追加金額（円）</label><div class="pb-amount"><span>¥</span><input id="pb-amount" type="number" min="0" step="1" required inputmode="numeric"></div>
      <div class="pb-amount-foot"><span id="pb-formatted"></span><button type="button" id="pb-reset">追加金額をクリア</button></div>
      <label class="pb-note-label" for="pb-note">請求内容</label><input id="pb-note" type="text" maxlength="60" value="個人医療費" required>
      <div class="pb-destination"><span>入金先</span><strong id="pb-doctor"></strong></div>
      <button id="pb-send" type="submit">請求を送信</button></form></section>
    <p id="pb-result" role="status" aria-live="polite"></p></article>`;
  document.body.append(root);
  const $ = id => document.getElementById('pb-' + id);
  const yen = n => new Intl.NumberFormat('ja-JP').format(Number(n) || 0) + '円';
  let data, sending = false, sent = false, version = 0;
  const post = async (name, body = {}) => {
    const response = await fetch(`https://${GetParentResourceName()}/${name}`, {method:'POST', headers:{'Content-Type':'application/json'},body:JSON.stringify(body)});
    if (!response.ok) throw new Error('通信に失敗しました');
    const result = await response.json();
    if (!result || result.error) throw new Error(result?.error || '結果を確認できません');
    return result;
  };
  function status(text, success = false) { $('result').textContent = text; $('result').classList.toggle('pb-success', success); }
  $('form').addEventListener('submit', async event => {
    event.preventDefault(); if (sending || sent) return;
    const extra = Number($('amount').value), preset = $('preset').value, noCrutch = $('no-crutch').checked;
    const amount = total(), note = $('note').value.trim();
    if (!Number.isSafeInteger(extra) || extra < 0 || !Number.isSafeInteger(amount) || amount < 1 || amount > data.maxAmount || !note) { status('金額と請求内容を確認してください'); return; }
    sending = true; $('send').disabled = true; status('送信中…'); const request = version;
    try { await post('privateBillSend', {preset,extra,noCrutch,note}); if(request !== version || root.hidden)return; sent = true; status('請求を送信しました。', true); $('send').textContent = '送信済み'; }
    catch (error) { if(request === version && !root.hidden)status(error.message); }
    finally { if(request === version) { sending = false; $('send').disabled = sent; } }
  });
  function close() { if (sending) return; post('privateBillClose').catch(() => {}); root.hidden = true; ++version; }
  $('close').onclick = close;
  function total() { return (data?.presets?.[$('preset').value] || 0) + Number($('amount').value || 0) + ($('no-crutch').checked ? data.noCrutchFee : 0); }
  function update() { $('formatted').textContent = '合計 ' + yen(total()); }
  $('amount').oninput = update; $('preset').onchange = update; $('no-crutch').onchange = update;
  $('reset').onclick = () => { $('amount').value = 0; update(); };
  document.addEventListener('keydown', event => { if(!root.hidden && event.key === 'Escape') { event.preventDefault(); event.stopImmediatePropagation(); close(); } }, true);
  window.addEventListener('message', event => {
    if(event.data.action === 'private-billing:close') { root.hidden = true; ++version; sending = false; return; }
    if(event.data.action !== 'private-billing:open') return;
    ++version; data = event.data.data; sending = sent = false; root.hidden = false;
    $('send').disabled = false; $('send').textContent = '請求を送信';
    $('patient').textContent = data.patient; $('doctor').textContent = data.doctor + ' の個人口座';
    $('preset').value = 'none'; $('no-crutch').checked = false; $('amount').max = data.maxAmount; $('amount').value = 0;
    $('note').value = '個人医療費'; $('amount').oninput(); status('');
  });
})();
