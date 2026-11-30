// shop画面専用。共通状態・処理はcontextを介して参照する。
export function createShop(context) {
  const shopCart = new Map();

  let shopItems = [];

  let shopInstantMultiplier = 1.2;

  let shopHospitals = [];

  let shopKey;

  let shopBusy = false;

  const shopStatus = (message) => {
    context.shell.element('shop-status').textContent = message;
  };

  const shopMoney = (amount) => '$' + Number(amount).toLocaleString('ja-JP');

  const shopTotal = () => shopItems.reduce((sum, item) => sum + item.price * (shopCart.get(item.id) || 0), 0);

  const shopPayable = () => context.shell.element('shop-method').value === 'instant' ? Math.round(shopTotal() * shopInstantMultiplier) : shopTotal();

  const shopQuantity = () => [...shopCart.values()].reduce((sum, count) => sum + count, 0);

  const shopList = value => value && typeof value === 'object' ? Object.values(value).filter(entry => entry && typeof entry === 'object') : [];

  let shopDrag;

  const shopDropzone = context.shell.element('shop-dropzone');

  function updateShopQuantity(id, count) {
    if (shopBusy || !shopItems.some(item => item.id === id && item.available !== false)) return;
    const previous = shopCart.get(id) || 0;
    const quantity = Math.max(0, Math.trunc(count));
    if (!Number.isSafeInteger(quantity)) return;
    if (quantity !== previous) {
      if (quantity) shopCart.set(id, quantity);
      else shopCart.delete(id);
      shopKey = undefined;
    }
    renderShop();
  }

  function shopItemImage(item) {
    const image = document.createElement('img');
    image.alt = '';
    image.draggable = false;
    const filename = item.image || item.id + '.png';
    image.src = /^(https:|data:)/.test(filename) ? filename : '';
    image.addEventListener('error', () => {
      image.style.visibility = 'hidden';
    });
    return image;
  }

  const shopSearch = context.shell.element('shop-search');

  function filterShopCatalog() {
    const query = shopSearch.value.normalize('NFKC').trim().toLowerCase();
    let count = 0;
    for (const card of context.shell.element('shop-items').children) {
      card.hidden = !card.dataset.search.includes(query);
      if (!card.hidden) count++;
    }
    context.shell.element('shop-results').textContent = count + '件';
    context.shell.element('shop-no-results').hidden = !query || count > 0;
  }

  shopSearch.addEventListener('input', filterShopCatalog);

  function renderShop() {
    if (shopDrag) clearShopDrag();
    const catalog = context.shell.element('shop-items');
    const cart = context.shell.element('shop-cart');
    catalog.replaceChildren();
    cart.replaceChildren();
    const quantity = shopQuantity();
    for (const item of shopItems) {
      const card = document.createElement('article');
      card.dataset.search = [item.label, item.description, item.treatment].join(' ').normalize('NFKC').toLowerCase();
      const canAdd = item.available !== false && !shopBusy;
      card.classList.toggle('shop-draggable', canAdd);
      card.addEventListener('mousedown', event => {
        if (!canAdd || shopBusy || event.button !== 0 || event.target.closest('button')) return;
        event.preventDefault();
        clearShopDrag();
        shopDrag = {
          x: event.clientX,
          y: event.clientY,
          item
        };
      });

      const image = shopItemImage(item);
      const detail = document.createElement('div');
      const name = document.createElement('strong');
      name.textContent = item.label;
      const description = document.createElement('p');
      description.textContent = item.description || '';
      detail.className = 'shop-item-detail';
      detail.append(name, description);
      if (item.treatment) {
        const treatment = document.createElement('span');
        treatment.className = 'shop-treatment';
        treatment.textContent = '対応 · ' + item.treatment;
        detail.append(treatment);
      }
      const purchase = document.createElement('div');
      purchase.className = 'shop-item-purchase';
      const price = document.createElement('strong');
      price.textContent = shopMoney(item.price);
      const owned = document.createElement('span');
      owned.className = 'shop-owned';
      owned.dataset.itemId = item.id;
      owned.textContent = '所持 ' + Number(item.owned ?? 0).toLocaleString('ja-JP') + '個';
      const add = document.createElement('button');
      add.type = 'button';
      add.textContent = item.available === false ? '取扱準備中' : '＋ カートに入れる';
      add.setAttribute('aria-label', item.label + 'をカートに追加');
      add.disabled = !canAdd;
      add.addEventListener('click', () => updateShopQuantity(item.id, (shopCart.get(item.id) || 0) + 1));
      purchase.append(price, owned, add);
      card.append(image, detail, purchase);
      catalog.append(card);

      const count = shopCart.get(item.id);
      if (!count) continue;
      const row = document.createElement('li');
      const cartDetail = document.createElement('div');
      cartDetail.className = 'shop-cart-detail';
      const cartName = document.createElement('strong');
      cartName.textContent = item.label;
      const unitPrice = document.createElement('span');
      unitPrice.textContent = shopMoney(item.price) + ' / 個';
      const label = document.createElement('label');
      label.textContent = '数量';
      const input = document.createElement('input');
      input.type = 'number';
      input.min = '1';
      input.step = '1';
      input.value = String(count);
      input.disabled = shopBusy;
      input.setAttribute('aria-label', item.label + 'の数量');
      input.addEventListener('change', () => {
        const number = input.valueAsNumber;
        if (Number.isFinite(number)) updateShopQuantity(item.id, Math.max(1, number));
        else input.value = String(count);
      });
      input.addEventListener('keydown', event => {
        if (event.key === 'Enter') input.blur();
      });
      label.append(input);
      cartDetail.append(cartName, unitPrice, label);
      const actions = document.createElement('div');
      actions.className = 'shop-cart-actions';
      const subtotal = document.createElement('strong');
      subtotal.textContent = shopMoney(item.price * count);
      const remove = document.createElement('button');
      remove.type = 'button';
      remove.textContent = '×';
      remove.disabled = shopBusy;
      remove.setAttribute('aria-label', item.label + 'をカートから削除');
      remove.addEventListener('click', () => updateShopQuantity(item.id, 0));
      actions.append(subtotal, remove);
      row.append(shopItemImage(item), cartDetail, actions);
      cart.append(row);
    }
    context.shell.element('shop-empty').hidden = cart.childElementCount > 0;
    filterShopCatalog();
    context.shell.element('shop-count').textContent = quantity + '点';
    context.shell.element('shop-subtotal').textContent = shopMoney(shopTotal());
    context.shell.element('shop-fee').textContent = shopMoney(shopPayable() - shopTotal());
    context.shell.element('shop-total').textContent = shopMoney(shopPayable());
    context.shell.element('shop-hospital-label').hidden = context.shell.element('shop-method').value !== 'hospital';
    context.shell.element('shop-method').disabled = shopBusy;
    context.shell.element('shop-hospital').disabled = shopBusy;
    context.shell.element('shop-place').disabled = shopBusy || quantity === 0 || shopTotal() <= 0 || !Number.isSafeInteger(shopTotal());
  }

  function clearShopDrag() {
    shopDrag?.ghost?.remove();
    shopDrag = undefined;
    shopDropzone.classList.remove('shop-drag-over');
  }

  function overShopCart(event) {
    const target = document.elementFromPoint(event.clientX, event.clientY);
    return target !== null && shopDropzone.contains(target);
  }

  document.addEventListener('mousemove', event => {
    if (!shopDrag) return;
    if (!shopDrag.ghost) {
      if (Math.hypot(event.clientX - shopDrag.x, event.clientY - shopDrag.y) < 5) return;
      const ghost = document.createElement('div');
      ghost.className = 'shop-drag-ghost';
      ghost.setAttribute('aria-hidden', 'true');
      ghost.append(shopItemImage(shopDrag.item), document.createTextNode(shopDrag.item.label));
      context.shell.tablet.append(ghost);
      shopDrag.ghost = ghost;
    }
    shopDrag.ghost.style.left = (event.clientX + 12) + 'px';
    shopDrag.ghost.style.top = (event.clientY + 12) + 'px';
    shopDropzone.classList.toggle('shop-drag-over', overShopCart(event));
  });

  document.addEventListener('mouseup', event => {
    if (!shopDrag) return;
    const id = shopDrag.item.id;
    const moved = Math.hypot(event.clientX - shopDrag.x, event.clientY - shopDrag.y) >= 5;
    const dropped = event.button === 0 && moved && overShopCart(event);
    clearShopDrag();
    if (dropped) updateShopQuantity(id, (shopCart.get(id) || 0) + 1);
  });

  document.addEventListener('mouseleave', clearShopDrag);

  window.addEventListener('blur', clearShopDrag);

  async function loadShop(message = '') {
    const version = context.shell.request;
    shopStatus(message || '商品を読み込んでいます…');
    try {
      const result = await context.shell.post('tabletShopCatalog');
      if (!context.shell.opened || version !== context.shell.request || context.shell.page !== 'shop') return;
      if (!result.ok) throw new Error(result.error || 'ストアを開けませんでした。');
      shopItems = shopList(result.items);
      shopInstantMultiplier = Number(result.instantMultiplier) || 1.2;
      shopHospitals = shopList(result.hospitals);
      const previousHospital = context.shell.element('shop-hospital').value;
      context.shell.element('shop-hospital').replaceChildren(...shopHospitals.map(hospital => new Option(hospital.label, hospital.id)));
      if (shopHospitals.some(hospital => hospital.id === previousHospital)) context.shell.element('shop-hospital').value = previousHospital;
      for (const id of shopCart.keys()) {
        if (!shopItems.some(item => item.id === id && item.available !== false)) shopCart.delete(id);
      }
      const labels = {
        waiting: '物資の格納待ち',
        handed_over: '個人ロッカーから受取待ち',
        direct_done: '物資受取済み',
        delivering: '受取確認中',
        delivery_review: '受取状況の確認が必要',
        refund_due: '返金待ち',
        refunded: '返金済み',
        declined: '決済不成立',
        paying: '決済確認中',
        refunding: '返金確認中',
        handing_over: '受取準備中',
      };
      const history = context.shell.element('shop-orders');
      history.replaceChildren();
      const orders = shopList(result.orders);
      if (!orders.length) history.textContent = result.historyUnavailable ? '注文履歴を取得できませんでした。' : '注文はまだありません。';
      for (const order of orders) {
        const entry = document.createElement('li');
        const title = document.createElement('strong');
        title.textContent = '#' + order.id + ' · ' + labels[order.status] + ' · ' + shopMoney(order.total);
        const detail = document.createElement('p');
        detail.textContent = shopList(order.items).map(item => item.label + ' × ' + item.count).join('、');
        const hospital = shopHospitals.find(hospital => hospital.id === order.hospitalId);
        if (order.deliveryMethod === 'hospital') detail.textContent += ' / 個人ロッカー受取';
        entry.append(title, detail);
        history.append(entry);
      }
      shopStatus(message || (!shopItems.length ? '販売商品が設定されていません。' : ''));
    } catch (error) {
      if (!context.shell.opened || version !== context.shell.request || context.shell.page !== 'shop') return;
      shopItems = [];
      context.shell.element('shop-orders').replaceChildren();
      shopStatus(error.message || 'ストアを開けませんでした。');
    }
    renderShop();
  }

  for (const id of ['shop-method', 'shop-hospital']) context.shell.element(id).addEventListener('change', () => {
    if (shopBusy) return;
    shopKey = undefined;
    renderShop();
  });

  context.shell.element('shop-place').addEventListener('click', async () => {
    if (shopBusy || shopQuantity() === 0 || shopTotal() <= 0 || !Number.isSafeInteger(shopTotal())) return;
    const version = context.shell.request;
    shopBusy = true;
    try {
      if (!shopKey) {
        const words = new Uint32Array(4);
        if (globalThis.crypto?.getRandomValues) globalThis.crypto.getRandomValues(words);
        else
          for (let i = 0; i < words.length; i++) words[i] = Math.floor(Math.random() * 0x100000000);
        shopKey = Array.from(words, number => number.toString(16).padStart(8, '0')).join('');
      }
      renderShop();
      shopStatus('決済を処理しています…');
      const result = await context.shell.post('tabletShopPlace', {
        key: shopKey,
        cart: Object.fromEntries(shopCart),
        total: shopPayable(),
        method: context.shell.element('shop-method').value,
        hospitalId: context.shell.element('shop-hospital').value
      });
      if (!context.shell.opened || version !== context.shell.request) return;
      if (!result.ok) {
        if (result.retryWithNewKey === true) shopKey = undefined;
        throw new Error(result.error || '注文できませんでした。');
      }
      shopCart.clear();
      shopKey = undefined;
      if (context.shell.page === 'shop') await loadShop('注文 #' + result.id + ' を受け付けました。');
    } catch (error) {
      if (context.shell.opened && version === context.shell.request && context.shell.page === 'shop') await loadShop(error.message || '注文結果を確認できませんでした。');
    } finally {
      shopBusy = false;
      if (context.shell.opened && context.shell.page === 'shop') renderShop();
    }
  });
  return {
    get shopItems() {
      return shopItems;
    },
    set shopItems(value) {
      shopItems = value;
    },
    get shopDrag() {
      return shopDrag;
    },
    set shopDrag(value) {
      shopDrag = value;
    },
    get shopSearch() {
      return shopSearch;
    },
    clearShopDrag,
    loadShop
  };
}
