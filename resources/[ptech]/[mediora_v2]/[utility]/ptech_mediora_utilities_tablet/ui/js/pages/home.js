// home画面専用。共通状態・処理はcontextを介して参照する。
export function createHome(context) {
  context.shell.element('notice-list-toggle').addEventListener('click', () => openNotice());

  context.shell.element('home-notices-empty').addEventListener('click', () => openNotice());

  let announcementRevision = 0;

  let editorRevision = 0;

  let homeCanEdit = false;

  let announcementSaving = false;

  let editingAnnouncementId;

  let announcements = [];

  let activeAnnouncementId;

  let pendingNoticeNew = false;

  function announcementMeta(announcement) {
    return [announcement.author, announcement.updatedAt ? new Date(announcement.updatedAt * 1000).toLocaleString('ja-JP') : ''].filter(Boolean).join(' ／ ');
  }

  function openNotice(id, create = false) {
    context.shell.selectPage('notices');
    activeAnnouncementId = id;
    pendingNoticeNew = create;
    context.shell.element('notice-page-heading').focus({
      preventScroll: true
    });
  }

  function resetAnnouncementEditor() {
    resetNoticeDeletion();
    context.shell.element('notice-editor').hidden = true;
    context.shell.element('notice-layout').hidden = false;
    context.shell.element('notice-form').reset();
    context.shell.element('notice-editor-status').textContent = '';
    editingAnnouncementId = undefined;
  }

  function editAnnouncement(announcement) {
    if (context.shell.page !== 'notices' || !homeCanEdit || announcementSaving) return;
    editingAnnouncementId = announcement?.id;
    editorRevision = announcementRevision;
    context.shell.element('notice-editor-title').textContent = announcement ? 'お知らせを編集' : 'お知らせを投稿';
    context.shell.element('notice-title').value = announcement?.title || '';
    context.shell.element('notice-body').value = announcement?.body || '';
    context.shell.element('notice-editor-status').textContent = '';
    context.shell.element('notice-layout').hidden = true;
    context.shell.element('notice-editor').hidden = false;
    context.shell.element('notice-title').focus();
  }

  function renderNoticePage() {
    const list = context.shell.element('notice-page-list');
    list.replaceChildren();
    const current = announcements.find(item => item.id === activeAnnouncementId) || announcements[0];
    activeAnnouncementId = current?.id;
    for (const announcement of announcements) {
      const row = document.createElement('li');
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'tablet-notice-list-item';
      button.setAttribute('aria-current', announcement === current ? 'true' : 'false');
      const title = document.createElement('strong');
      title.textContent = announcement.title;
      const meta = document.createElement('small');
      meta.textContent = announcementMeta(announcement);
      button.append(title, meta);
      button.addEventListener('click', () => {
        if (announcementSaving) return;
        activeAnnouncementId = announcement.id;
        resetAnnouncementEditor();
        renderNoticePage();
        context.shell.element('notice-detail-title').focus({
          preventScroll: true
        });
      });
      row.append(button);
      list.append(row);
    }
    context.shell.element('notice-page-empty').hidden = !!current;
    context.shell.element('notice-detail').hidden = !current;
    context.shell.element('notice-detail-title').textContent = current?.title || '';
    context.shell.element('notice-detail-body').textContent = current?.body || '';
    context.shell.element('notice-detail-meta').textContent = current ? announcementMeta(current) : '';
    context.shell.element('notice-detail-edit').hidden = !homeCanEdit || !current;
    context.shell.element('notice-detail-delete').hidden = !homeCanEdit || !current;
    context.shell.element('notice-page-new').hidden = !homeCanEdit;
  }

  let pendingAnnouncementDelete;

  function resetNoticeDeletion() {
    pendingAnnouncementDelete = undefined;
    context.shell.element('notice-delete-confirm').hidden = true;
    context.shell.element('notice-delete-text').textContent = '';
  }

  context.shell.element('notice-detail-delete').addEventListener('click', () => {
    if (!context.shell.opened || context.shell.page !== 'notices' || !homeCanEdit || announcementSaving) return;
    const current = announcements.find(item => item.id === activeAnnouncementId);
    if (!current) return;
    pendingAnnouncementDelete = {
      id: current.id,
      revision: announcementRevision,
      version: homeRequest
    };
    context.shell.element('notice-delete-text').textContent = '「' + current.title + '」を削除しますか？ 削除したお知らせは元に戻せません。';
    context.shell.element('notice-delete-confirm').hidden = false;
    context.shell.element('notice-delete-cancel').focus();
  });

  context.shell.element('notice-delete-cancel').addEventListener('click', () => {
    if (announcementSaving) return;
    resetNoticeDeletion();
    context.shell.element('notice-detail-delete').focus();
  });

  context.shell.element('notice-delete-accept').addEventListener('click', async () => {
    const deletion = pendingAnnouncementDelete;
    if (!context.shell.opened || context.shell.page !== 'notices' || !homeCanEdit || announcementSaving || !deletion ||
      deletion.version !== homeRequest) return;
    const version = homeRequest;
    announcementSaving = true;
    for (const id of ['notice-delete-accept', 'notice-delete-cancel', 'notice-detail-delete']) context.shell.element(id).disabled = true;
    context.shell.element('notice-page-status').textContent = '削除しています…';
    try {
      const result = await context.shell.post('tabletAnnouncementDelete', {
        id: deletion.id,
        revision: deletion.revision
      });
      if (!context.shell.opened || context.shell.page !== 'notices' || version !== homeRequest) return;
      if (!result.ok) throw new Error(result.error || '削除できませんでした。');
      announcements = announcements.filter(item => item.id !== deletion.id);
      activeAnnouncementId = undefined;
      resetNoticeDeletion();
      renderNoticePage();
      await loadHome();
    } catch (error) {
      if (context.shell.opened && context.shell.page === 'notices' && version === homeRequest) {
        context.shell.element('notice-page-status').textContent = error.message || '削除結果を確認できませんでした。更新して確認してください。';
      }
    } finally {
      announcementSaving = false;
      for (const id of ['notice-delete-accept', 'notice-delete-cancel', 'notice-detail-delete']) context.shell.element(id).disabled = false;
    }
  });

  context.shell.element('notice-new').addEventListener('click', () => openNotice(undefined, true));

  context.shell.element('notice-page-new').addEventListener('click', () => editAnnouncement());

  context.shell.element('notice-detail-edit').addEventListener('click', () => editAnnouncement(announcements.find(item => item.id === activeAnnouncementId)));

  context.shell.element('notice-cancel').addEventListener('click', () => {
    resetAnnouncementEditor();
    context.shell.element(homeCanEdit && activeAnnouncementId !== undefined ? 'notice-detail-edit' : 'notice-page-heading').focus();
  });

  function refreshAnnouncements() {
    if (announcementSaving) return;
    pendingNoticeNew = false;
    resetAnnouncementEditor();
    loadHome();
  }

  context.shell.element('home-refresh').addEventListener('click', refreshAnnouncements);

  context.shell.element('notice-page-refresh').addEventListener('click', refreshAnnouncements);

  context.shell.element('notice-form').addEventListener('submit', async event => {
    event.preventDefault();
    if (!context.shell.opened || context.shell.page !== 'notices' || !homeCanEdit || announcementSaving) return;
    const version = homeRequest;
    const payload = {
      id: editingAnnouncementId,
      revision: editorRevision,
      title: context.shell.element('notice-title').value.trim(),
      body: context.shell.element('notice-body').value.trim(),
    };
    announcementSaving = true;
    context.shell.element('notice-save').disabled = true;
    context.shell.element('notice-cancel').disabled = true;
    context.shell.element('notice-editor-status').textContent = '保存しています…';
    try {
      const result = await context.shell.post('tabletAnnouncementSave', payload);
      if (!context.shell.opened || context.shell.page !== 'notices' || version !== homeRequest) return;
      if (!result.ok) throw new Error(result.error || '保存できませんでした。');
      activeAnnouncementId = payload.id;
      resetAnnouncementEditor();
      await loadHome();
    } catch (error) {
      if (context.shell.opened && context.shell.page === 'notices' && version === homeRequest) {
        context.shell.element('notice-editor-status').textContent = error.message || '保存結果を確認できませんでした。更新して確認してください。';
      }
    } finally {
      announcementSaving = false;
      context.shell.element('notice-save').disabled = false;
      context.shell.element('notice-cancel').disabled = false;
    }
  });

  let homeRequest = 0;

  function resetHome() {
    homeRequest++;
    homeCanEdit = false;
    announcements = [];
    activeAnnouncementId = undefined;
    pendingNoticeNew = false;
    context.shell.element('notice-new').hidden = true;
    context.shell.element('notice-page-new').hidden = true;
    resetAnnouncementEditor();
    context.shell.element('notice-list-toggle').hidden = true;
    context.shell.element('home-overview').hidden = true;
    context.shell.element('home-notices').replaceChildren();
    context.shell.element('notice-page-list').replaceChildren();
    context.shell.element('notice-detail').hidden = true;
    context.shell.element('notice-page-empty').hidden = true;
    context.shell.element('home-status').textContent = '';
    context.shell.element('notice-page-status').textContent = '';
  }

  async function loadHome() {
    const version = ++homeRequest;
    const isCurrent = () => context.shell.opened && ['home', 'notices'].includes(context.shell.page) && version === homeRequest;
    const notice = context.shell.element(context.shell.page === 'notices' ? 'notice-page-status' : 'home-status');
    notice.textContent = 'お知らせを確認しています…';
    try {
      const result = context.shell.preview ? {
        ok: true,
        announcements: []
      } : await context.shell.post('tabletHome');
      if (!isCurrent()) return;
      if (!result.ok) throw new Error(result.error || 'お知らせを取得できませんでした。');
      notice.textContent = '';
      announcementRevision = result.announcementRevision;
      homeCanEdit = result.canEditAnnouncements === true;
      announcements = Array.isArray(result.announcements) ? result.announcements : [];
      context.shell.element('notice-new').hidden = !homeCanEdit;
      const notices = context.shell.element('home-notices');
      notices.replaceChildren();
      for (const announcement of announcements.slice(0, 1)) {
        const entry = document.createElement('button');
        entry.type = 'button';
        entry.className = 'tablet-notice-card';
        const title = document.createElement('strong');
        title.className = 'tablet-notice-card-title';
        title.textContent = announcement.title;
        const excerpt = document.createElement('span');
        excerpt.className = 'tablet-notice-card-excerpt';
        const body = String(announcement.body || '');
        excerpt.textContent = body.length > 100 ? body.slice(0, 100) + '…' : body;
        const meta = document.createElement('small');
        meta.className = 'tablet-notice-meta';
        meta.textContent = announcementMeta(announcement);
        const link = document.createElement('span');
        link.className = 'tablet-notice-card-link';
        link.textContent = '詳しく見る →';
        entry.append(title, excerpt, meta, link);
        entry.addEventListener('click', () => openNotice(announcement.id));
        notices.append(entry);
      }
      context.shell.element('home-notices-empty').textContent = result.announcementError || '掲載中のお知らせはありません。';
      context.shell.element('home-notices-empty').hidden = notices.childElementCount > 0;
      context.shell.element('notice-list-toggle').hidden = false;
      context.shell.element('home-overview').hidden = false;
      context.shell.element('notice-page-empty').textContent = result.announcementError || '掲載中のお知らせはありません。';
      renderNoticePage();
      if (context.shell.page === 'notices' && pendingNoticeNew) {
        pendingNoticeNew = false;
        editAnnouncement();
      }
    } catch (error) {
      if (!isCurrent()) return;
      notice.textContent = error.message || 'お知らせを取得できませんでした。';
    }
  }
  return {
    get announcementSaving() {
      return announcementSaving;
    },
    set announcementSaving(value) {
      announcementSaving = value;
    },
    resetNoticeDeletion,
    resetHome,
    loadHome
  };
}
