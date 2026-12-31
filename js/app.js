/**
 * app.js — 视图调度、全局事件委托与启动初始化
 */

    let __searchDebounceTimer = null;
    function cancelPendingSearchRender() {
      if (__searchDebounceTimer !== null) {
        clearTimeout(__searchDebounceTimer);
        __searchDebounceTimer = null;
      }
    }

    function refreshIcons(root) {
      if (!window.lucide || typeof window.lucide.createIcons !== 'function') return;
      const scope = root && typeof root.querySelector === 'function' ? root : document;
      if (scope.querySelector('i[data-lucide]')) {
        if (scope !== document && scope.nodeType === 1) {
          window.lucide.createIcons({ root: scope });
        } else {
          window.lucide.createIcons();
        }
      }
    }

    const __batchState = { active: false, tab: null, selected: new Set(), visibleIds: [] };
    const __BATCH_TABS = new Set(['recipes', 'inventory', 'kb', 'expiry']);
    let __batchPrinting = false;
    let __suppressNextMainClick = false;
    let __suppressClickResetTimer = null;

    function isBatchActiveFor(tab) {
      if (!__batchState.active || __batchState.tab !== tab) return false;
      if (tab === 'inventory' && typeof __stocktakeState !== 'undefined' && __stocktakeState) return false;
      return true;
    }

    function isBatchItemSelected(tab, id) {
      return isBatchActiveFor(tab) && __batchState.selected.has(String(id));
    }

    function renderBatchCheckHtml(tab, id) {
      const checked = isBatchItemSelected(tab, id);
      return `<span class="batch-check-circle${checked ? ' is-checked' : ''}" aria-hidden="true">${checked ? '<i data-lucide="check" class="w-3.5 h-3.5"></i>' : ''}</span>`;
    }

    function renderBatchHeaderHtml(tab, visibleIds) {
      if (!__BATCH_TABS.has(tab)) return '';
      const ids = Array.isArray(visibleIds) ? visibleIds.map(String) : [];
      if (!isBatchActiveFor(tab)) return '';
      __batchState.visibleIds = ids;
      const visibleSet = new Set(ids);
      const allSelected = ids.length > 0 && ids.every(id => __batchState.selected.has(id));
      const count = __batchState.selected.size;
      let hiddenCount = 0;
      __batchState.selected.forEach(id => { if (!visibleSet.has(id)) hiddenCount += 1; });
      // 对齐 iOS SearchableBatchToolbar：左「全选当前/取消全选」纯文本按钮、
      // 居中标题「已选 N 项」（筛选外计数作副标题）、右「取消」；无可见项时全选禁用
      const hiddenHint = hiddenCount > 0 ? `<span class="batch-toolbar-subtitle">含筛选外 ${hiddenCount} 项</span>` : '';
      return `
        <div class="batch-toolbar glass-strong">
          <button type="button" data-action="batch-select-all" class="btn-tap batch-toolbar-btn" ${ids.length === 0 ? 'disabled' : ''}>${allSelected ? '取消全选' : '全选当前'}</button>
          <div class="batch-toolbar-title"><span>已选 ${count} 项</span>${hiddenHint}</div>
          <button type="button" data-action="exit-batch-mode" class="btn-tap batch-toolbar-btn">取消</button>
        </div>
      `;
    }

    function enterBatchMode(tab, initialId) {
      if (!__BATCH_TABS.has(tab)) return;
      if (typeof guardCloudWritable === 'function' && !guardCloudWritable('批量管理门店数据')) return;
      if (tab === 'inventory' && typeof __stocktakeState !== 'undefined' && __stocktakeState) return;
      if (tab === 'recipes' && typeof expandedRecipeId !== 'undefined') expandedRecipeId = null;
      if (tab === 'kb' && typeof expandedKbId !== 'undefined') expandedKbId = null;
      __batchState.active = true;
      __batchState.tab = tab;
      __batchState.selected.clear();
      if (initialId) __batchState.selected.add(String(initialId));
      render();
    }

    function exitBatchMode(shouldRender = true) {
      if (__suppressClickResetTimer !== null) {
        clearTimeout(__suppressClickResetTimer);
        __suppressClickResetTimer = null;
      }
      __suppressNextMainClick = false;
      if (!__batchState.active && __batchState.selected.size === 0) return;
      __batchState.active = false;
      __batchState.tab = null;
      __batchState.selected.clear();
      __batchState.visibleIds = [];
      if (shouldRender) render();
      else syncBatchChrome();
    }

    function toggleBatchItem(id) {
      if (!__batchState.active) return;
      const key = String(id || '');
      if (!key) return;
      if (__batchState.selected.has(key)) __batchState.selected.delete(key);
      else __batchState.selected.add(key);
      render();
    }

    function selectAllBatchVisible() {
      if (!__batchState.active) return;
      const ids = __batchState.visibleIds || [];
      if (ids.length === 0) return;
      const allSelected = ids.every(id => __batchState.selected.has(id));
      if (allSelected) {
        ids.forEach(id => __batchState.selected.delete(id));
      } else {
        ids.forEach(id => __batchState.selected.add(id));
      }
      render();
    }

    function getBatchCategoriesForTab(tab) {
      if (tab === 'recipes') return getRecipeCategories();
      if (tab === 'inventory') return getInventoryCategories();
      if (tab === 'kb') return getPrepCategories();
      return [];
    }

    function syncBatchChrome() {
      if (__batchState.active && typeof isCloudReadOnly === 'function' && isCloudReadOnly()) {
        __batchState.active = false;
        __batchState.tab = null;
        __batchState.selected.clear();
        __batchState.visibleIds = [];
      }
      const navWrap = document.getElementById('bottom-nav-wrap');
      const bar = document.getElementById('batch-action-bar');
      const active = isBatchActiveFor(activeTab);
      if (document.body) document.body.classList.toggle('is-batch-mode', active);
      if (navWrap) navWrap.classList.toggle('is-batch-mode', active);
      if (!bar) return;
      if (!active) {
        bar.innerHTML = '';
        return;
      }
      const count = __batchState.selected.size;
      const disabledAttr = count === 0 ? 'disabled' : '';
      let buttons = [];
      if (activeTab === 'recipes') {
        const todayStr = offsetDate(0);
        const selectedRecipes = state.recipes.filter(r => __batchState.selected.has(r.id));
        const allNew = selectedRecipes.length > 0 && selectedRecipes.every(r => isRecipeNew(r, todayStr));
        const allFav = selectedRecipes.length > 0 && selectedRecipes.every(r => Boolean(r.favorite));
        buttons = [
          { action: 'batch-open-move', icon: 'folder-input', label: '移动', cls: 'is-accent' },
          { action: 'batch-recipe-new', icon: 'sparkles', label: allNew ? '取消上新' : '上新', cls: 'is-accent' },
          { action: 'batch-recipe-fav', icon: 'heart', label: allFav ? '取消收藏' : '收藏', cls: 'is-accent' },
          { action: 'batch-delete', icon: 'trash-2', label: '删除', cls: 'is-danger' }
        ];
      } else if (activeTab === 'inventory' || activeTab === 'kb') {
        buttons = [
          { action: 'batch-open-move', icon: 'folder-input', label: '移动', cls: 'is-accent' },
          { action: 'batch-delete', icon: 'trash-2', label: '删除', cls: 'is-danger' }
        ];
      } else if (activeTab === 'expiry') {
        buttons = [
          { action: 'batch-expiry-print', icon: 'printer', label: '批量打印', cls: 'is-accent' },
          { action: 'batch-delete', icon: 'trash-2', label: '已消耗', cls: 'is-danger' }
        ];
      }
      bar.innerHTML = buttons.map(b => `
        <button type="button" data-action="${b.action}" ${disabledAttr} class="batch-action-btn btn-tap ${b.cls}">
          <i data-lucide="${b.icon}" class="w-[18px] h-[18px]"></i>
          <span>${escapeHtml(b.label)}</span>
        </button>
      `).join('');
    }

    function openBatchMoveCategoryModal() {
      if (!__batchState.active || __batchState.selected.size === 0) return;
      const tab = __batchState.tab;
      const cats = getBatchCategoriesForTab(tab);
      const title = document.getElementById('modal-title');
      const form = document.getElementById('modal-form');
      if (!title || !form) return;
      const tabLabel = tab === 'recipes' ? '配方' : (tab === 'inventory' ? '原料' : '备料');
      form.dataset.mode = 'batch-move-category';
      delete form.dataset.editId;
      title.textContent = `移动${tabLabel}分类`;
      const chipsHtml = cats.map(c => `
        <button type="button" data-action="batch-pick-cat-chip" data-cat="${escapeHtml(c)}" class="cup-size-pill btn-tap">${escapeHtml(c)}</button>
      `).join('');
      form.innerHTML = `
        <p class="text-[13px] leading-relaxed" style="color: var(--muted);">将选中的 <strong style="color: var(--ink);">${__batchState.selected.size}</strong> 项${tabLabel}移动到以下分类：</p>
        <input id="batch-pick-cat-hidden" type="hidden" name="category" value="" />
        <div class="flex flex-wrap gap-2">${chipsHtml}</div>
        <div>
          <label class="field-label">或输入自定义新分类（选填）</label>
          <input id="batch-pick-cat-custom" name="customCategory" type="text" placeholder="例如：季节限定" class="glass-input w-full" />
        </div>
        <button id="batch-pick-cat-submit" type="submit" disabled style="opacity: 0.45;" class="btn-tap glass-pill-btn w-full py-3 rounded-full text-[14px] font-bold text-white">移动(${__batchState.selected.size})</button>
      `;
      showModal();
      refreshIcons();
    }

    function commitBatchMove(targetCategory) {
      const cleanCat = String(targetCategory || '').trim();
      if (!cleanCat || !__batchState.active || __batchState.selected.size === 0) return;
      const tab = __batchState.tab;
      const ids = __batchState.selected;
      let moved = 0;
      if (tab === 'recipes') {
        const cats = getRecipeCategories();
        if (!cats.includes(cleanCat)) state.settings.recipeCategories = [...cats, cleanCat];
        state.recipes.forEach(r => { if (ids.has(r.id) && r.category !== cleanCat) { r.category = cleanCat; moved++; } });
      } else if (tab === 'inventory') {
        const cats = getInventoryCategories();
        if (!cats.includes(cleanCat)) state.settings.inventoryCategories = [...cats, cleanCat];
        state.inventory.forEach(i => { if (ids.has(i.id) && i.category !== cleanCat) { i.category = cleanCat; moved++; } });
      } else if (tab === 'kb') {
        const cats = getPrepCategories();
        if (!cats.includes(cleanCat)) state.settings.prepCategories = [...cats, cleanCat];
        const todayStr = offsetDate(0);
        getSopDocs().forEach(d => { if (ids.has(d.id) && d.category !== cleanCat) { d.category = cleanCat; d.updatedAt = todayStr; moved++; } });
      }
      if (moved > 0) saveState();
      exitBatchMode(false);
      render();
      showToast(moved > 0 ? `已将 ${moved} 项移动到「${cleanCat}」` : `所选项已在「${cleanCat}」中`);
    }

    function commitBatchRecipeNew() {
      if (!isBatchActiveFor('recipes') || __batchState.selected.size === 0) return;
      const todayStr = offsetDate(0);
      const selectedRecipes = state.recipes.filter(r => __batchState.selected.has(r.id));
      const allNew = selectedRecipes.length > 0 && selectedRecipes.every(r => isRecipeNew(r, todayStr));
      const nextNew = !allNew;
      const until = nextNew ? offsetDate(30) : '';
      selectedRecipes.forEach(r => {
        r.isNew = nextNew;
        r.newUntil = until;
      });
      saveState();
      exitBatchMode(false);
      render();
      showToast(nextNew ? `已将 ${selectedRecipes.length} 款配方设为上新（30天）` : `已取消 ${selectedRecipes.length} 款配方的上新标记`);
    }

    function commitBatchRecipeFavorite() {
      if (!isBatchActiveFor('recipes') || __batchState.selected.size === 0) return;
      const selectedRecipes = state.recipes.filter(r => __batchState.selected.has(r.id));
      const allFav = selectedRecipes.length > 0 && selectedRecipes.every(r => Boolean(r.favorite));
      const nextFav = !allFav;
      selectedRecipes.forEach(r => { r.favorite = nextFav; });
      saveState();
      exitBatchMode(false);
      render();
      showToast(nextFav ? `已收藏 ${selectedRecipes.length} 款配方` : `已取消收藏 ${selectedRecipes.length} 款配方`);
    }

    function commitBatchDelete() {
      if (!__batchState.active || __batchState.selected.size === 0) return;
      const tab = __batchState.tab;
      const ids = new Set(__batchState.selected);
      const count = ids.size;
      const visibleSet = new Set(__batchState.visibleIds || []);
      let hiddenCount = 0;
      ids.forEach(id => { if (!visibleSet.has(id)) hiddenCount += 1; });
      const hiddenHint = hiddenCount > 0 ? `（其中 ${hiddenCount} 项不在当前筛选结果中）` : '';
      const tabLabel = tab === 'recipes' ? '个配方' : (tab === 'inventory' ? '项原料' : (tab === 'kb' ? '项备料' : '个效期批次'));
      const titleText = tab === 'expiry' ? '批量核销效期批次'
        : (tab === 'recipes' ? '批量删除配方' : (tab === 'inventory' ? '批量删除原料' : '批量删除备料'));
      const msgText = tab === 'expiry'
        ? `确定将选中的 ${count} 个效期批次标记为已消耗并移除吗？${hiddenHint}`
        : `确定删除选中的 ${count} ${tabLabel}吗？${hiddenHint}删除后将无法恢复。`;
      openConfirmDialog({
        title: titleText,
        message: msgText,
        confirmText: tab === 'expiry' ? `已消耗(${count})` : `删除(${count})`,
        icon: tab === 'expiry' ? 'check-circle-2' : 'trash-2',
        onConfirm: () => {
          if (tab === 'recipes') {
            state.recipes = state.recipes.filter(r => !ids.has(r.id));
            ids.forEach(id => { delete selectedSizes[id]; });
            if (ids.has(expandedRecipeId)) expandedRecipeId = null;
          } else if (tab === 'inventory') {
            state.inventory = state.inventory.filter(i => !ids.has(i.id));
          } else if (tab === 'kb') {
            state.sopDocs = getSopDocs().filter(d => !ids.has(d.id));
            ids.forEach(id => { delete selectedPrepSizes[id]; });
            if (ids.has(expandedKbId)) expandedKbId = null;
          } else if (tab === 'expiry') {
            state.batches = state.batches.filter(b => !ids.has(b.id));
          }
          saveState();
          exitBatchMode(false);
          render();
          showToast(tab === 'expiry' ? `已核销 ${count} 个效期批次` : `已删除 ${count} ${tabLabel}`);
        }
      });
    }

    async function runBatchExpiryPrint() {
      if (__batchPrinting || !isBatchActiveFor('expiry') || __batchState.selected.size === 0) return;
      const cfg = getPrinterSettings();
      const printerReady = typeof isPrinterPrintReady === 'function'
        ? isPrinterPrintReady(cfg, typeof isCloudSignedIn === 'function' && isCloudSignedIn())
        : Boolean(cfg && cfg.sn);
      if (!printerReady) {
        showToast(cfg && cfg.sn ? '请先登录门店账号通过云端使用打印机，或填写应急直连 USER / UKEY' : '尚未配置飞鹅云打印机，请先绑定打印机 SN', true);
        openPrinterSettingsModal();
        return;
      }
      const copies = Math.max(1, Math.min(20, Number(cfg.copies) || 1));
      const targets = state.batches.filter(b => __batchState.selected.has(b.id));
      if (targets.length === 0) return;
      __batchPrinting = true;
      let okCount = 0;
      let failCount = 0;
      try {
        showToast(`正在逐条打印 ${targets.length} 条标签…`);
        for (let i = 0; i < targets.length; i += 1) {
          try {
            const res = await printExpiryLabel(targets[i], cfg, copies);
            if (res && res.ok) okCount++;
            else failCount++;
          } catch (err) {
            failCount++;
          }
        }
      } finally {
        __batchPrinting = false;
      }
      exitBatchMode(false);
      render();
      if (failCount === 0) {
        showToast(`批量打印完成：成功 ${okCount} 条`);
      } else {
        showToast(`批量打印完成：成功 ${okCount} 条，失败 ${failCount} 条`, true);
      }
    }

    function commitAiRecipeDraft(card, chosenCategory) {
      if (!card || card.done) return;
      const variants = Array.isArray(card.variants) && card.variants.length > 0
        ? card.variants.map(v => ({
            size: String(v.size || '中杯').trim() || '中杯',
            ingredients: String(v.ingredients || '').trim(),
            steps: String(v.steps || '').trim()
          }))
        : [{ size: '中杯', ingredients: '', steps: '' }];
      const first = variants[0];
      const cats = getRecipeCategories();
      const finalCat = String(chosenCategory || card.category || '').trim();
      if (!finalCat) {
        showToast('请选择配方分类');
        return;
      }
      const draftName = String(card.name || '未命名配方').trim() || '未命名配方';
      const existing = typeof findRecipeByName === 'function' ? findRecipeByName(state.recipes, draftName) : null;

      if (existing) {
        const candidate = { category: finalCat, variants };
        if (typeof isSameRecipeContent === 'function' && isSameRecipeContent(existing, candidate)) {
          card.category = existing.category;
          card.categoryNeedsPick = false;
          card.done = true;
          saveAiMessages();
          render();
          showToast(`配方「${existing.name}」与现有内容完全一致，无需更新`);
          return;
        }
        const curVer = getItemVersion(existing);
        openConfirmDialog({
          title: '已存在同名配方',
          message: `配方库中已有「${existing.name}」（当前 v${curVer}），是否更新为新版本 v${curVer + 1}？旧版本将自动存入历史配方。`,
          confirmText: '更新为新版本',
          cancelText: '取消',
          icon: 'clock',
          danger: false,
          onConfirm: () => {
            if (!cats.includes(finalCat)) {
              state.settings.recipeCategories = [...cats, finalCat];
            }
            const nextVer = saveRecipeNewVersion(existing.id, {
              name: existing.name,
              category: finalCat,
              favorite: Boolean(existing.favorite),
              variants
            }, 'AI 录入同名更新前自动备份', 'ai');
            selectedSizes[existing.id] = first.size;
            expandedRecipeId = existing.id;
            card.category = finalCat;
            card.categoryNeedsPick = false;
            card.done = true;
            saveState();
            saveAiMessages();
            render();
            showToast(`已更新「${existing.name}」为 v${nextVer}（旧版已存入历史）`);
          }
        });
        return;
      }

      const id = createId('r');
      if (!cats.includes(finalCat)) {
        state.settings.recipeCategories = [...cats, finalCat];
      }
      card.category = finalCat;
      card.categoryNeedsPick = false;
      state.recipes.unshift({
        id,
        name: draftName,
        category: finalCat,
        favorite: false,
        isNew: true,
        newUntil: offsetDate(30),
        size: first.size,
        ingredients: first.ingredients,
        steps: first.steps,
        variants
      });
      selectedSizes[id] = first.size;
      expandedRecipeId = id;
      card.done = true;
      saveState();
      saveAiMessages();
      render();
      showToast(`已添加配方「${draftName}」到「${finalCat}」`);
    }

    function openAiRecipeCategoryPickerModal(mIdx, cIdx) {
      const card = aiMessages[mIdx] && aiMessages[mIdx].cards && aiMessages[mIdx].cards[cIdx];
      if (!card || card.done) return;
      const title = document.getElementById('modal-title');
      const form = document.getElementById('modal-form');
      if (!title || !form) return;
      const cats = getRecipeCategories();
      form.dataset.mode = 'ai-pick-recipe-category';
      form.dataset.msg = String(mIdx);
      form.dataset.card = String(cIdx);
      delete form.dataset.editId;
      title.textContent = '选择配方分类';
      const chipsHtml = cats.map(c => `
        <button type="button" data-action="ai-pick-cat-chip" data-cat="${escapeHtml(c)}" class="cup-size-pill btn-tap">${escapeHtml(c)}</button>
      `).join('');
      form.innerHTML = `
        <p class="text-[13px] leading-relaxed" style="color: var(--muted);">未能确认「<strong style="color: var(--ink);">${escapeHtml(card.name || '未命名配方')}</strong>」所属分类，请手动点选现有分类或输入新分类：</p>
        <input id="ai-pick-cat-hidden" type="hidden" name="category" value="" />
        <div class="flex flex-wrap gap-2">${chipsHtml}</div>
        <div>
          <label class="field-label">或输入自定义新分类（选填）</label>
          <input id="ai-pick-cat-custom" name="customCategory" type="text" placeholder="例如：黑芝麻系列 / 鲜作糖水" class="glass-input w-full" />
        </div>
        <button id="ai-pick-cat-submit" type="submit" disabled style="opacity: 0.45;" class="btn-tap glass-pill-btn w-full py-3 rounded-full text-[14px] font-bold text-white">确认并添加配方</button>
      `;
      showModal();
      refreshIcons();
    }

    function applySmartAccordionScroll(viewSelector, attrName, previousId, nextId) {
      if (!previousId || previousId === nextId) return;
      const cards = Array.from(document.querySelectorAll(`${viewSelector} [data-${attrName}]`));
      const key = attrName.replace(/-([a-z])/g, (_, ch) => ch.toUpperCase());
      const prevIdx = cards.findIndex(el => el.dataset[key] === previousId);
      const nextIdx = cards.findIndex(el => el.dataset[key] === nextId);
      if (prevIdx === -1 || nextIdx === -1 || prevIdx >= nextIdx) return;
      requestAnimationFrame(() => {
        const curExpanded = viewSelector === '#view-recipes' ? expandedRecipeId : expandedKbId;
        if (curExpanded !== nextId) return;
        const cardEl = document.querySelector(`${viewSelector} [data-${attrName}="${CSS.escape(nextId)}"]`);
        if (!cardEl) return;
        const headerEl = document.querySelector('.glass-header');
        const stickyBottom = headerEl ? Math.max(0, headerEl.getBoundingClientRect().bottom) + 10 : 12;
        const rect = cardEl.getBoundingClientRect();
        if (rect.top < stickyBottom || rect.top > window.innerHeight - 120) {
          const targetTop = Math.max(0, window.scrollY + rect.top - stickyBottom);
          window.scrollTo({ top: targetTop, behavior: 'smooth' });
        }
      });
    }


    // 已隐藏管理：列出本店隐藏的全部总部配方+备料，逐条/全部恢复。
    // 恢复按钮复用 toggle-hide-brand-* action，由 modal-form 分发器处理并刷新本弹窗。
    function getHiddenBrandItems() {
      const isHiddenFn = typeof isBrandItemHidden === 'function' ? isBrandItemHidden : () => false;
      const recipes = (Array.isArray(state.recipes) ? state.recipes : [])
        .filter(r => r && r.origin !== 'store' && isHiddenFn('recipe', r.id));
      const sops = (typeof getSopDocs === 'function' ? getSopDocs() : [])
        .filter(d => d && d.origin !== 'store' && isHiddenFn('sop', d.id));
      return { recipes, sops };
    }

    function openHiddenBrandItemsModal() {
      const title = document.getElementById('modal-title');
      const form = document.getElementById('modal-form');
      if (!title || !form) return;
      const { recipes, sops } = getHiddenBrandItems();
      const total = recipes.length + sops.length;
      form.dataset.mode = 'hidden-brand-items';
      delete form.dataset.editId;
      title.textContent = '已隐藏的总部条目';
      const rowHtml = (type, item, name, sub) => `
        <div class="variant-editor-card flex items-center justify-between gap-2">
          <div class="min-w-0">
            <div class="flex items-center gap-1.5 flex-wrap">
              <span class="text-[14px] font-bold truncate">${escapeHtml(name)}</span>
              <span class="status-badge status-danger text-[10.5px] px-2 py-0.5 font-semibold">已隐藏</span>
            </div>
            ${sub ? `<p class="text-[12px] mt-0.5" style="color: var(--muted);">${escapeHtml(sub)}</p>` : ''}
          </div>
          <button type="button" data-action="${type === 'sop' ? 'toggle-hide-brand-sop' : 'toggle-hide-brand-recipe'}" data-id="${escapeHtml(item.id)}" data-hidden="0" class="btn-tap glass-chip inline-flex items-center gap-1 px-3 py-1.5 rounded-full text-[12px] font-semibold shrink-0" style="color: var(--accent-deep);">
            <i data-lucide="eye" class="w-3.5 h-3.5"></i> 恢复显示
          </button>
        </div>`;
      const sectionHtml = (label, items, type, nameOf, subOf) => items.length === 0 ? '' : `
        <p class="text-[12px] font-bold pt-1" style="color: var(--muted);">${label}（${items.length}）</p>
        ${items.map(it => rowHtml(type, it, nameOf(it), subOf(it))).join('')}`;
      form.innerHTML = total === 0
        ? renderEmptyState('eye', '没有已隐藏的条目', '本店隐藏的总部配方和备料会显示在这里，可随时恢复。')
        : `
          <p class="text-[12.5px]" style="color: var(--muted);">共 ${total} 条在本店隐藏，不影响总部和其他门店。恢复后立即回到列表。</p>
          ${sectionHtml('总部配方', recipes, 'recipe', r => r.name || '未命名配方', r => r.category || '')}
          ${sectionHtml('总部备料', sops, 'sop', d => d.title || '未命名备料', d => d.category || '')}
          <div class="flex justify-end pt-1">
            <button type="button" data-action="restore-all-hidden-brand" class="btn-tap glass-chip inline-flex items-center gap-1 px-3.5 py-2 rounded-full text-[12.5px] font-semibold" style="color: var(--accent-deep);">
              <i data-lucide="eye" class="w-4 h-4"></i> 全部恢复
            </button>
          </div>`;
      showModal();
      refreshIcons();
    }

    function render() {
      applyTheme();
      const isStocktakeActive = activeTab === 'inventory' && Boolean(__stocktakeState);
      if (typeof syncStocktakeChrome === 'function') syncStocktakeChrome(isStocktakeActive);
      document.getElementById('search-filter-area').classList.toggle('hidden', activeTab === 'profile' || activeTab === 'ai' || isStocktakeActive || isBatchActiveFor(activeTab));
      document.getElementById('view-recipes').classList.toggle('hidden', activeTab !== 'recipes');
      document.getElementById('view-inventory').classList.toggle('hidden', activeTab !== 'inventory');
      document.getElementById('view-expiry').classList.toggle('hidden', activeTab !== 'expiry');
      document.getElementById('view-kb').classList.toggle('hidden', activeTab !== 'kb');
      document.getElementById('view-ai').classList.toggle('hidden', activeTab !== 'ai');
      document.getElementById('view-profile').classList.toggle('hidden', activeTab !== 'profile');

      if (activeTab !== 'profile' && activeTab !== 'ai') {
        renderFilterBar();
      }
      switch (activeTab) {
        case 'recipes':
          renderRecipes();
          break;
        case 'inventory':
          renderInventory();
          break;
        case 'expiry':
          renderExpiry();
          break;
        case 'kb':
          renderKb();
          break;
        case 'ai':
          renderAi();
          break;
        case 'profile':
          renderProfile();
          break;
        default:
          renderRecipes();
          break;
      }
      syncBatchChrome();
      updateBadgesAndHeader();
      if (typeof applyReadOnlyChrome === 'function') applyReadOnlyChrome();
      refreshIcons();
    }


    document.querySelectorAll('.tab-btn').forEach(btn => {
      btn.addEventListener('click', () => {
        cancelPendingSearchRender();
        exitBatchMode(false);
        if (typeof switchSearchTab === 'function') switchSearchTab(btn.dataset.tab);
        activeTab = btn.dataset.tab;
        lastMainTab = activeTab;
        render();
        window.scrollTo({ top: 0, behavior: 'smooth' });
      });
    });

    const __kbEntryBtn = document.getElementById('kb-entry-btn');
    if (__kbEntryBtn) {
      __kbEntryBtn.addEventListener('click', () => {
        cancelPendingSearchRender();
        exitBatchMode(false);
        lastMainTab = activeTab !== 'ai' && activeTab !== 'kb' ? activeTab : lastMainTab;
        if (typeof switchSearchTab === 'function') switchSearchTab('kb');
        activeTab = 'kb';
        render();
        window.scrollTo({ top: 0, behavior: 'smooth' });
      });
    }

    const __batchActionBar = document.getElementById('batch-action-bar');
    if (__batchActionBar) {
      __batchActionBar.addEventListener('click', (e) => {
        const btn = e.target.closest('[data-action]');
        if (!btn || btn.disabled) return;
        if (typeof guardCloudWritable === 'function' && !guardCloudWritable('批量修改门店数据')) return;
        const act = btn.dataset.action;
        if (act === 'batch-open-move') openBatchMoveCategoryModal();
        else if (act === 'batch-recipe-new') commitBatchRecipeNew();
        else if (act === 'batch-recipe-fav') commitBatchRecipeFavorite();
        else if (act === 'batch-expiry-print') runBatchExpiryPrint();
        else if (act === 'batch-delete') commitBatchDelete();
      });
    }

    const __aiFabBtn = document.getElementById('ai-fab-btn');
    if (__aiFabBtn) {
      __aiFabBtn.addEventListener('click', enterAiMode);
    }

    const __aiBackBtn = document.getElementById('ai-back-btn');
    if (__aiBackBtn) {
      __aiBackBtn.addEventListener('click', exitAiMode);
    }

    // AI 快捷词 dock 在 main 之外，单独委托（与 main 内 ai-quick 同逻辑）
    const __aiQuickDock = document.getElementById('ai-quick-dock');
    if (__aiQuickDock) {
      __aiQuickDock.addEventListener('click', (e) => {
        const btn = e.target.closest('[data-action]');
        if (!btn) return;
        if (btn.dataset.action === 'ai-quick') {
          const promptText = btn.dataset.q || '';
          if (promptText) sendAiMessage(promptText);
        } else if (btn.dataset.action === 'ai-insert-template') {
          const tpl = '品名：\n分类：\n规格：中杯\n原料配比：\n\n制作步骤：';
          const input = document.getElementById('ai-bottom-input');
          if (input) {
            input.value = tpl;
            resizeAiBottomInput(input);
            input.focus();
            try { input.setSelectionRange(3, 3); } catch (err) {}
            showToast('已填入导入模板，补全后发送即可');
          }
        }
      });
    }

    const __aiAttachBtn = document.getElementById('ai-attach-btn');
    const __aiFileInput = document.getElementById('ai-file-input');
    if (__aiAttachBtn && __aiFileInput) {
      __aiAttachBtn.addEventListener('click', () => __aiFileInput.click());
      __aiFileInput.addEventListener('change', (e) => {
        const file = e.target.files && e.target.files[0];
        if (!file) return;
        if (file.size > 8 * 1024 * 1024) {
          showToast('附件过大（请控制在 8MB 以内）');
          e.target.value = '';
          return;
        }
        const isImage = file.type.startsWith('image/');
        const isPdf = file.type === 'application/pdf' || /\.pdf$/i.test(file.name);
        const reader = new FileReader();
        if (isImage) {
          reader.onload = () => {
            const img = new Image();
            img.onload = () => {
              const maxEdge = 1280;
              let w = img.naturalWidth || img.width;
              let h = img.naturalHeight || img.height;
              if (Math.max(w, h) > maxEdge) {
                const s = maxEdge / Math.max(w, h);
                w = Math.round(w * s);
                h = Math.round(h * s);
              }
              const canvas = document.createElement('canvas');
              canvas.width = w;
              canvas.height = h;
              const ctx = canvas.getContext('2d');
              ctx.drawImage(img, 0, 0, w, h);
              const dataUrl = canvas.toDataURL('image/jpeg', 0.8);
              pendingAiAttachment = {
                name: file.name,
                mimeType: 'image/jpeg',
                isImage: true,
                dataUrl,
                base64: dataUrl.split(',')[1] || ''
              };
              renderAiAttachmentBar();
            };
            img.onerror = () => showToast('图片读取失败');
            img.src = String(reader.result || '');
          };
          reader.readAsDataURL(file);
        } else if (isPdf) {
          reader.onload = () => {
            const dataUrl = String(reader.result || '');
            pendingAiAttachment = {
              name: file.name,
              mimeType: 'application/pdf',
              isImage: false,
              dataUrl,
              base64: dataUrl.split(',')[1] || ''
            };
            renderAiAttachmentBar();
          };
          reader.readAsDataURL(file);
        } else {
          reader.onload = () => {
            pendingAiAttachment = {
              name: file.name,
              mimeType: file.type || 'text/plain',
              isImage: false,
              textContent: String(reader.result || '').slice(0, 12000)
            };
            renderAiAttachmentBar();
          };
          reader.readAsText(file);
        }
        e.target.value = '';
      });
    }

    function resizeAiBottomInput(el) {
      if (!el) return;
      el.style.height = 'auto';
      const next = Math.min(el.scrollHeight || 0, 120);
      el.style.height = next > 0 ? `${next}px` : '';
    }

    const __aiBottomInput = document.getElementById('ai-bottom-input');
    if (__aiBottomInput) {
      __aiBottomInput.addEventListener('input', () => resizeAiBottomInput(__aiBottomInput));
      __aiBottomInput.addEventListener('keydown', (e) => {
        if ((e.metaKey || e.ctrlKey) && e.key === 'Enter') {
          e.preventDefault();
          const text = String(__aiBottomInput.value || '').trim();
          if (!text && !pendingAiAttachment) return;
          __aiBottomInput.value = '';
          resizeAiBottomInput(__aiBottomInput);
          sendAiMessage(text);
        }
      });
    }

    const __aiBottomForm = document.getElementById('ai-bottom-form');
    if (__aiBottomForm) {
      __aiBottomForm.addEventListener('submit', (e) => {
        e.preventDefault();
        const input = document.getElementById('ai-bottom-input');
        const text = input ? String(input.value || '').trim() : '';
        if (!text && !pendingAiAttachment) return;
        if (input) {
          input.value = '';
          resizeAiBottomInput(input);
        }
        sendAiMessage(text);
      });
    }

