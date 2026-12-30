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
          { action: 'batch-open-move', icon: 'folder-input', label: '移动分类', cls: 'is-accent' },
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
      title.textContent = `移动分类（${__batchState.selected.size} 项${tabLabel}）`;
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
        <button id="batch-pick-cat-submit" type="submit" disabled style="opacity: 0.45;" class="btn-tap glass-pill-btn w-full py-3 rounded-full text-[14px] font-bold text-white">确认移动</button>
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
      const tabLabel = tab === 'recipes' ? '款配方' : (tab === 'inventory' ? '项原料' : (tab === 'kb' ? '项备料' : '条效期记录'));
      const titleText = tab === 'expiry' ? '批量移除效期批次' : '批量删除';
      const msgText = tab === 'expiry'
        ? `确认选中的 ${count} 条效期批次已消耗或废弃并移除吗？${hiddenHint}`
        : `确定删除选中的 ${count} ${tabLabel}吗？${hiddenHint}删除后无法恢复。`;
      openConfirmDialog({
        title: titleText,
        message: msgText,
        confirmText: tab === 'expiry' ? '移除' : '删除',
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
          showToast(tab === 'expiry' ? `已移除 ${count} 条效期记录` : `已删除 ${count} ${tabLabel}`);
        }
      });
    }

    async function runBatchExpiryPrint() {
      if (__batchPrinting || !isBatchActiveFor('expiry') || __batchState.selected.size === 0) return;
      const cfg = getPrinterSettings();
      if (!cfg || !cfg.sn) {
        showToast('请先绑定飞鹅打印机');
        openPrinterSettingsModal();
        return;
      }
      const targets = state.batches.filter(b => __batchState.selected.has(b.id));
      if (targets.length === 0) return;
      __batchPrinting = true;
      let okCount = 0;
      let failCount = 0;
      try {
        showToast(`正在逐条打印 ${targets.length} 条标签…`);
        for (let i = 0; i < targets.length; i += 1) {
          try {
            const res = await printExpiryLabel(targets[i], cfg, 1);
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
      document.getElementById('search-filter-area').classList.toggle('hidden', activeTab === 'profile' || activeTab === 'ai' || isStocktakeActive);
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

    document.getElementById('add-btn').addEventListener('click', () => {
      if (typeof guardCloudWritable === 'function' && !guardCloudWritable('新增内容')) return;
      openModal();
    });
    document.getElementById('modal-close').addEventListener('click', requestCloseModal);
    document.getElementById('modal').addEventListener('click', (e) => {
      if (e.target.id === 'modal') requestCloseModal();
    });
    const __confirmModalEl = document.getElementById('confirm-modal');
    const __confirmCancelBtn = document.getElementById('confirm-cancel-btn');
    const __confirmOkBtn = document.getElementById('confirm-ok-btn');
    const __confirmInputEl = document.getElementById('confirm-input');
    const __submitConfirmDialog = () => {
      const inputWrap = document.getElementById('confirm-input-wrap');
      const inputVal = (inputWrap && !inputWrap.classList.contains('hidden') && __confirmInputEl)
        ? String(__confirmInputEl.value || '')
        : undefined;
      const fn = __confirmCallback;
      closeConfirmDialog();
      if (typeof fn === 'function') fn(inputVal);
    };
    if (__confirmCancelBtn) {
      __confirmCancelBtn.addEventListener('click', closeConfirmDialog);
    }
    if (__confirmOkBtn) {
      __confirmOkBtn.addEventListener('click', __submitConfirmDialog);
    }
    if (__confirmInputEl) {
      __confirmInputEl.addEventListener('keydown', (e) => {
        if (e.key === 'Enter' && !e.isComposing && e.keyCode !== 229) {
          e.preventDefault();
          __submitConfirmDialog();
        }
      });
    }
    if (__confirmModalEl) {
      __confirmModalEl.addEventListener('click', (e) => {
        if (e.target.id === 'confirm-modal') closeConfirmDialog();
      });
    }
    document.addEventListener('keydown', (e) => {
      if (e.key === 'Escape') {
        const modalEl = document.getElementById('modal');
        if (__confirmModalEl && !__confirmModalEl.classList.contains('hidden')) {
          closeConfirmDialog();
        } else if (modalEl && !modalEl.classList.contains('hidden')) {
          requestCloseModal();
        } else if (__batchState.active) {
          exitBatchMode(true);
        }
      }
    });


    // 长按卡片进入批量选择模式（桌面鼠标 & 移动触屏通用）
    let __longPressTimer = null;
    let __longPressFeedbackTimer = null;
    let __longPressCardEl = null;
    let __longPressPointerId = null;
    let __longPressStartX = 0;
    let __longPressStartY = 0;
    const __mainEl = document.querySelector('main');
    const __LONG_PRESS_IGNORE_SELECTOR = 'input, textarea, select, a, [data-action="toggle-favorite"], [data-action="switch-cup-size"], [data-action="switch-prep-size"], [data-action="dec-stock"], [data-action="inc-stock"], [data-action="edit-stock-qty"], [data-action="edit-inventory"], [data-action="edit-recipe"], [data-action="delete-recipe"], [data-action="recipe-history"], [data-action="edit-kb"], [data-action="delete-kb"], [data-action="kb-history"], [data-action="print-expiry"], [data-action="edit-expiry"], [data-action="remove-batch"], [data-action="toggle-hide-brand-recipe"], [data-action="toggle-hide-brand-sop"], [data-action="open-hidden-brand-items"]';
    const clearLongPressTimer = () => {
      if (__longPressTimer !== null) {
        clearTimeout(__longPressTimer);
        __longPressTimer = null;
      }
      if (__longPressFeedbackTimer !== null) {
        clearTimeout(__longPressFeedbackTimer);
        __longPressFeedbackTimer = null;
      }
      if (__longPressCardEl) {
        __longPressCardEl.classList.remove('is-long-pressing');
        __longPressCardEl = null;
      }
      __longPressPointerId = null;
    };
    const scheduleSuppressReset = () => {
      if (!__suppressNextMainClick) return;
      if (__suppressClickResetTimer !== null) clearTimeout(__suppressClickResetTimer);
      __suppressClickResetTimer = setTimeout(() => {
        __suppressClickResetTimer = null;
        __suppressNextMainClick = false;
      }, 600);
    };
    __mainEl.addEventListener('pointerdown', (e) => {
      if (e.isPrimary === false) return;
      if (e.button !== undefined && e.button !== 0) return;
      if (__batchState.active) return;
      if (typeof isCloudReadOnly === 'function' && isCloudReadOnly()) return;
      if (e.target.closest(__LONG_PRESS_IGNORE_SELECTOR)) return;
      if (e.target.closest('.is-expanded')) return;
      const card = e.target.closest('[data-batch-item][data-batch-tab]');
      if (!card) return;
      const tab = card.dataset.batchTab;
      const itemId = card.dataset.batchItem;
      if (!__BATCH_TABS.has(tab) || !itemId) return;
      if (tab === 'inventory' && typeof __stocktakeState !== 'undefined' && __stocktakeState) return;
      __longPressStartX = e.clientX;
      __longPressStartY = e.clientY;
      clearLongPressTimer();
      __longPressPointerId = e.pointerId !== undefined ? e.pointerId : null;
      __longPressCardEl = card;
      __longPressFeedbackTimer = setTimeout(() => {
        __longPressFeedbackTimer = null;
        if (__longPressCardEl) __longPressCardEl.classList.add('is-long-pressing');
      }, 120);
      __longPressTimer = setTimeout(() => {
        clearLongPressTimer();
        if (typeof guardCloudWritable === 'function' && !guardCloudWritable('批量管理门店数据')) return;
        __suppressNextMainClick = true;
        if (navigator && typeof navigator.vibrate === 'function') {
          try { navigator.vibrate(10); } catch (err) {}
        }
        enterBatchMode(tab, itemId);
      }, 450);
    });
    __mainEl.addEventListener('pointermove', (e) => {
      if (__longPressTimer === null) return;
      if (__longPressPointerId !== null && e.pointerId !== undefined && e.pointerId !== __longPressPointerId) return;
      if (Math.hypot(e.clientX - __longPressStartX, e.clientY - __longPressStartY) > 8) {
        clearLongPressTimer();
      }
    });
    ['pointerup', 'pointercancel'].forEach(evtName => {
      __mainEl.addEventListener(evtName, (e) => {
        if (__longPressPointerId !== null && e.pointerId !== undefined && e.pointerId !== __longPressPointerId) return;
        clearLongPressTimer();
        scheduleSuppressReset();
      });
    });
    __mainEl.addEventListener('pointerleave', (e) => {
      if (__longPressPointerId !== null && e.pointerId !== undefined && e.pointerId !== __longPressPointerId) return;
      clearLongPressTimer();
    });
    __mainEl.addEventListener('contextmenu', (e) => {
      if (typeof isCloudReadOnly === 'function' && isCloudReadOnly()) return;
      if (e.target.closest('.is-expanded')) return;
      if (__suppressNextMainClick || (__longPressTimer !== null && e.target.closest('[data-batch-item]'))) {
        e.preventDefault();
      }
    });

    __mainEl.addEventListener('click', (e) => {
      if (__suppressNextMainClick) {
        if (__suppressClickResetTimer !== null) {
          clearTimeout(__suppressClickResetTimer);
          __suppressClickResetTimer = null;
        }
        __suppressNextMainClick = false;
        e.preventDefault();
        e.stopPropagation();
        return;
      }
      const btn = e.target.closest('[data-action]');
      if (!btn) return;
      const action = btn.dataset.action;
      const id = btn.dataset.id;
      const __writeActions = new Set([
        'edit-recipe', 'delete-recipe', 'edit-kb', 'delete-kb',
        'edit-inventory', 'edit-expiry', 'edit-stock-qty',
        'dec-stock', 'inc-stock', 'start-stocktake', 'resume-stocktake-draft',
        'discard-stocktake-draft', 'stocktake-submit', 'remove-batch',
        'ai-confirm-expiry-draft', 'ai-confirm-stock-draft', 'ai-confirm-recipe-draft',
        'import-merge-data', 'import-data', 'confirm-reset',
        'batch-open-move', 'batch-recipe-new', 'batch-recipe-fav', 'batch-delete',
        'toggle-hide-brand-recipe', 'toggle-hide-brand-sop', 'fetch-material-catalog'
      ]);
      if (__writeActions.has(action) && typeof guardCloudWritable === 'function' && !guardCloudWritable('修改门店数据')) {
        return;
      }

      if (action === 'open-store-switcher') {
        if (typeof isCloudSignedIn === 'function' && isCloudSignedIn()
          && typeof openCloudStoreSwitcherModal === 'function') {
          openCloudStoreSwitcherModal();
        } else if (typeof showAuthGate === 'function') {
          showAuthGate('login');
        }
      } else if (action === 'exit-batch-mode') {
        exitBatchMode(true);
      } else if (action === 'batch-select-all') {
        selectAllBatchVisible();
      } else if (action === 'batch-toggle-item') {
        toggleBatchItem(id);
      } else if (action === 'switch-cup-size') {
        const size = btn.dataset.size;
        if (id && size) {
          selectedSizes[id] = size;
          expandedRecipeId = id;
          render();
        }
      } else if (action === 'toggle-favorite') {
        const target = state.recipes.find(r => r.id === id);
        if (target) {
          const hadFav = state.recipes.some(r => Boolean(r.favorite));
          target.favorite = !Boolean(target.favorite);
          const hasFavNow = state.recipes.some(r => Boolean(r.favorite));
          saveState();
          if (filters.recipes === '收藏' && !searchQuery.trim()) {
            render();
          } else {
            btn.classList.toggle('is-fav', target.favorite);
            btn.setAttribute('aria-label', target.favorite ? '取消收藏' : '收藏配方');
            if (hadFav !== hasFavNow) {
              renderFilterBar();
            }
          }
          showToast(target.favorite ? `已收藏「${target.name}」` : `已取消收藏「${target.name}」`);
        }
      } else if (action === 'toggle-hide-brand-recipe' || action === 'toggle-hide-brand-sop') {
        const type = action === 'toggle-hide-brand-sop' ? 'sop' : 'recipe';
        const nextHidden = btn.dataset.hidden === '1';
        if (id && typeof setBrandItemHidden === 'function') {
          setBrandItemHidden(type, id, nextHidden);
          saveState();
          render();
          showToast(nextHidden
            ? (type === 'sop' ? '已在本店隐藏该总部备料' : '已在本店隐藏该总部配方')
            : (type === 'sop' ? '已恢复显示该总部备料' : '已恢复显示该总部配方'));
        }
      } else if (action === 'open-hidden-brand-items') {
        openHiddenBrandItemsModal();
      } else if (action === 'switch-prep-size') {
        const size = btn.dataset.size;
        if (id && size) {
          selectedPrepSizes[id] = size;
          expandedKbId = id;
          render();
        }
      } else if (action === 'toggle-kb') {
        const previousId = expandedKbId;
        const isOpening = previousId !== id;
        expandedKbId = isOpening ? id : null;
        render();
        if (isOpening) {
          applySmartAccordionScroll('#view-kb', 'kb-id', previousId, id);
        }
      } else if (action === 'kb-history') {
        openKbHistoryModal(id);
      } else if (action === 'edit-kb') {
        openEditKbModal(id);
      } else if (action === 'delete-kb') {
        const target = getSopDocs().find(d => d.id === id);
        openConfirmDialog({
          title: '删除备料',
          message: target ? `确定删除「${target.title}」吗？删除后无法恢复。` : '确定删除这条备料吗？',
          confirmText: '删除',
          icon: 'trash-2',
          onConfirm: () => {
            state.sopDocs = getSopDocs().filter(d => d.id !== id);
            delete selectedPrepSizes[id];
            if (expandedKbId === id) expandedKbId = null;
            saveState();
            render();
            showToast('已删除备料');
          }
        });
      } else if (action === 'open-kb') {
        cancelPendingSearchRender();
        lastMainTab = activeTab !== 'ai' && activeTab !== 'kb' ? activeTab : lastMainTab;
        if (typeof switchSearchTab === 'function') switchSearchTab('kb');
        activeTab = 'kb';
        render();
        window.scrollTo({ top: 0, behavior: 'smooth' });
      } else if (action === 'clear-ai') {
        aiMessages = [];
        aiLastRecipeId = null;
        if (typeof getActiveStoreId === 'function' && getActiveStoreId() === 'guest') {
          try {
            localStorage.removeItem(typeof AI_CHAT_STORAGE_KEY !== 'undefined' ? AI_CHAT_STORAGE_KEY : 'teaspace_ai_chat_v1');
          } catch (err) {}
        }
        if (typeof __userAiPushTimer !== 'undefined' && __userAiPushTimer !== null) {
          clearTimeout(__userAiPushTimer);
          __userAiPushTimer = null;
        }
        const prevSkipPush = typeof __skipAiMessagesCloudPush !== 'undefined' ? __skipAiMessagesCloudPush : false;
        if (typeof __skipAiMessagesCloudPush !== 'undefined') __skipAiMessagesCloudPush = true;
        saveAiMessages();
        if (typeof __skipAiMessagesCloudPush !== 'undefined') __skipAiMessagesCloudPush = prevSkipPush;
        if (typeof isCloudSignedIn === 'function' && isCloudSignedIn()) {
          if (typeof markUserSyncPending === 'function') markUserSyncPending('aiMessages');
          if (typeof cloudPushUserAiMessages === 'function') {
            cloudPushUserAiMessages([]).catch(() => {});
          }
        }
        render();
        showToast('已清空对话记录');
      } else if (action === 'open-ai-settings') {
        openAiSettingsModal();
      } else if (action === 'ai-set-reply-mode') {
        const nextMode = btn.dataset.mode === 'local' || btn.dataset.mode === 'cloud' ? btn.dataset.mode : 'auto';
        const curCfg = getAiSettings();
        const cloudReady = curCfg.enabled && Boolean(curCfg.apiKey);
        if (nextMode === 'cloud' && !cloudReady) {
          showToast('请先开启云端大模型并填写 API Key');
          openAiSettingsModal();
          return;
        }
        state.settings.ai = sanitizeAiSettings({ ...curCfg, replyMode: nextMode });
        saveState();
        render();
        const label = nextMode === 'local' ? '仅本地离线' : (nextMode === 'cloud' ? '云端模型' : '自动模式');
        showToast(`AI 回复模式：${label}`);
      } else if (action === 'ai-copy-msg') {
        const idx = Number(btn.dataset.msg);
        const msg = aiMessages[idx];
        if (!msg) return;
        const recipeTexts = [];
        const recipeNames = [];
        const recipeSizes = [];
        if (Array.isArray(msg.cards)) {
          msg.cards.forEach(card => {
            if (!card) return;
            if (card.type === 'recipe') {
              const recipe = state.recipes.find(r => r.id === card.recipeId);
              if (!recipe) return;
              const variants = getRecipeVariants(recipe);
              const activeSize = card.size || getActiveVariant(recipe).size;
              const activeVar = variants.find(v => v.size === activeSize) || variants[0];
              const name = String(recipe.name || '未命名配方').trim();
              const cat = String(recipe.category || '').trim();
              const lines = [
                `【${name}】${cat ? ' · ' + cat : ''}（${activeVar.size}）`,
                activeVar.ingredients || '暂未填写原料'
              ];
              if (activeVar.steps) lines.push('', '制作步骤：', activeVar.steps);
              recipeTexts.push(lines.join('\n'));
              recipeNames.push(name);
              recipeSizes.push(activeVar.size);
            } else if (card.type === 'recipeDraft') {
              const variants = Array.isArray(card.variants) && card.variants.length > 0
                ? card.variants
                : [{ size: '中杯', ingredients: '', steps: '' }];
              const activeSize = card.activeSize || variants[0].size;
              const activeVar = variants.find(v => v.size === activeSize) || variants[0];
              const name = String(card.name || '未命名配方').trim();
              const cat = String(card.category || '').trim();
              const lines = [
                `【${name}】${cat ? ' · ' + cat : ''}（${activeVar.size}）`,
                activeVar.ingredients || '暂未填写原料'
              ];
              if (activeVar.steps) lines.push('', '制作步骤：', activeVar.steps);
              recipeTexts.push(lines.join('\n'));
              recipeNames.push(name);
              recipeSizes.push(activeVar.size);
            }
          });
        }
        if (recipeTexts.length > 0) {
          const toastMsg = recipeTexts.length === 1
            ? `已复制配方「${recipeNames[0]}」（${recipeSizes[0]}）`
            : `已复制 ${recipeTexts.length} 款配方`;
          copyTextToClipboard(recipeTexts.join('\n\n')).then(() => showToast(toastMsg));
        } else if (msg.text) {
          copyTextToClipboard(msg.text).then(() => showToast('已复制回答'));
        }
      } else if (action === 'ai-copy-restock') {
        const ids = String(btn.dataset.ids || '').split(',').filter(Boolean);
        const items = ids.map(i => state.inventory.find(x => x.id === i)).filter(Boolean);
        if (items.length > 0) {
          const text = '补货清单：\n' + items.map(i => {
            const suggest = Math.max(1, Number(i.minQty) * 2 - Number(i.qty));
            return `• ${i.name}：剩 ${i.qty}${i.unit}，建议补 ${suggest}${i.unit}`;
          }).join('\n');
          copyTextToClipboard(text).then(() => showToast('已复制补货清单'));
        }
      } else if (action === 'ai-card-switch-size') {
        const mIdx = Number(btn.dataset.msg);
        const cIdx = Number(btn.dataset.card);
        const size = btn.dataset.size;
        const rId = btn.dataset.id;
        if (rId && size) selectedSizes[rId] = size;
        if (aiMessages[mIdx] && aiMessages[mIdx].cards && aiMessages[mIdx].cards[cIdx]) {
          aiMessages[mIdx].cards[cIdx].size = size;
          saveAiMessages();
          render();
        }
      } else if (action === 'ai-confirm-expiry-draft') {
        const mIdx = Number(btn.dataset.msg);
        const cIdx = Number(btn.dataset.card);
        const card = aiMessages[mIdx] && aiMessages[mIdx].cards && aiMessages[mIdx].cards[cIdx];
        if (card && !card.done) {
          state.batches.unshift({
            id: createId('b'),
            name: card.name,
            storage: card.storage || '冷藏',
            expiryDate: card.expiryDate,
            expiryMode: card.expiryMode,
            shelfLifeValue: card.shelfLifeValue,
            shelfLifeUnit: card.shelfLifeUnit,
            note: card.note || 'AI 快捷录入'
          });
          card.done = true;
          saveState();
          saveAiMessages();
          render();
          showToast(`已记录效期「${card.name}」`);
        }
      } else if (action === 'ai-confirm-stock-draft') {
        const mIdx = Number(btn.dataset.msg);
        const cIdx = Number(btn.dataset.card);
        const card = aiMessages[mIdx] && aiMessages[mIdx].cards && aiMessages[mIdx].cards[cIdx];
        if (card && !card.done) {
          const item = state.inventory.find(i => i.id === card.itemId);
          if (item) {
            item.qty = card.nextQty;
            card.done = true;
            saveState();
            saveAiMessages();
            render();
            showToast(`已更新「${item.name}」为 ${item.qty}${item.unit}`);
          } else {
            showToast('未找到该原料，可能已被删除');
          }
        }
      } else if (action === 'ai-draft-switch-size') {
        const mIdx = Number(btn.dataset.msg);
        const cIdx = Number(btn.dataset.card);
        const size = btn.dataset.size;
        if (aiMessages[mIdx] && aiMessages[mIdx].cards && aiMessages[mIdx].cards[cIdx]) {
          aiMessages[mIdx].cards[cIdx].activeSize = size;
          saveAiMessages();
          render();
        }
      } else if (action === 'ai-confirm-recipe-draft') {
        const mIdx = Number(btn.dataset.msg);
        const cIdx = Number(btn.dataset.card);
        const card = aiMessages[mIdx] && aiMessages[mIdx].cards && aiMessages[mIdx].cards[cIdx];
        if (card && !card.done) {
          if (card.categoryNeedsPick || !String(card.category || '').trim()) {
            openAiRecipeCategoryPickerModal(mIdx, cIdx);
            return;
          }
          commitAiRecipeDraft(card, card.category);
        }
      } else if (action === 'ai-dismiss-card') {
        const mIdx = Number(btn.dataset.msg);
        const cIdx = Number(btn.dataset.card);
        if (aiMessages[mIdx] && aiMessages[mIdx].cards) {
          aiMessages[mIdx].cards.splice(cIdx, 1);
          saveAiMessages();
          render();
        }
      } else if (action === 'open-ai') {
        enterAiMode();
      } else if (action === 'ai-open-recipe') {
        const recipe = state.recipes.find(r => r.id === id);
        if (recipe) {
          const chosenSize = getActiveVariant(recipe).size;
          aiLastRecipeId = recipe.id;
          aiMessages.push({ role: 'user', text: `${recipe.name}怎么做？` });
          aiMessages.push({
            role: 'ai',
            text: `找到配方【${recipe.name}】· ${recipe.category}（你可以继续问“大杯呢？”切换规格）：`,
            cards: [{ type: 'recipe', recipeId: recipe.id, size: chosenSize }],
            source: 'local'
          });
          saveAiMessages();
          render();
          setTimeout(() => window.scrollTo({ top: document.body.scrollHeight, behavior: 'smooth' }), 40);
        }
      } else if (action === 'ai-quick') {
        const promptText = btn.dataset.q || '';
        if (promptText) {
          sendAiMessage(promptText);
        }
      } else if (action === 'ai-insert-template') {
        const tpl = '品名：\n分类：\n规格：中杯\n原料配比：\n\n制作步骤：';
        const input = document.getElementById('ai-bottom-input');
        if (input) {
          input.value = tpl;
          resizeAiBottomInput(input);
          input.focus();
          try {
            input.setSelectionRange(3, 3);
          } catch (err) {}
          showToast('已填入导入模板，补全后发送即可');
        }
      } else if (action === 'toggle-recipe') {
        const previousId = expandedRecipeId;
        const isOpening = previousId !== id;
        expandedRecipeId = isOpening ? id : null;
        render();
        if (isOpening) {
          applySmartAccordionScroll('#view-recipes', 'recipe-id', previousId, id);
        }
      } else if (action === 'recipe-history') {
        openRecipeHistoryModal(id);
      } else if (action === 'edit-recipe') {
        openEditRecipeModal(id);
      } else if (action === 'delete-recipe') {
        const target = state.recipes.find(r => r.id === id);
        openConfirmDialog({
          title: '删除配方',
          message: target
            ? `确定删除配方「${target.name}」吗？删除后无法恢复。`
            : '确定删除这款配方吗？删除后无法恢复。',
          confirmText: '删除',
          icon: 'trash-2',
          onConfirm: () => {
            state.recipes = state.recipes.filter(r => r.id !== id);
            delete selectedSizes[id];
            if (expandedRecipeId === id) expandedRecipeId = null;
            saveState();
            render();
            showToast('已删除配方');
          }
        });
      } else if (action === 'edit-inventory') {
        openEditInventoryModal(id);
      } else if (action === 'edit-expiry') {
        openEditExpiryModal(id);
      } else if (action === 'edit-stock-qty') {
        const item = state.inventory.find(i => i.id === id);
        if (!item) return;
        const input = document.createElement('input');
        input.type = 'number';
        input.min = '0';
        input.step = 'any';
        input.inputMode = 'decimal';
        input.value = String(item.qty);
        input.className = 'glass-input text-center font-bold rounded-xl';
        input.style.cssText = 'width: 64px; height: 34px; padding: 0 6px; font-size: 15px;';
        btn.replaceWith(input);
        input.focus();
        input.select();

        let done = false;
        const commit = (save) => {
          if (done) return;
          done = true;
          if (save) {
            const raw = String(input.value || '').trim();
            const parsed = Number(raw);
            if (raw !== '' && Number.isFinite(parsed) && parsed >= 0) {
              const nextQty = Math.round(parsed * 100) / 100;
              if (nextQty !== Number(item.qty)) {
                item.qty = nextQty;
                saveState();
                showToast(`已更新「${item.name}」为 ${nextQty} ${item.unit}`);
              }
            }
          }
          render();
        };
        input.addEventListener('blur', () => commit(true));
        input.addEventListener('keydown', (ev) => {
          if (ev.key === 'Enter') {
            ev.preventDefault();
            commit(true);
          } else if (ev.key === 'Escape') {
            ev.preventDefault();
            commit(false);
          }
        });
      } else if (action === 'start-stocktake') {
        startInventoryStocktake();
      } else if (action === 'resume-stocktake-draft') {
        resumeInventoryStocktake();
      } else if (action === 'discard-stocktake-draft') {
        openConfirmDialog({
          title: '丢弃盘点暂存',
          message: '确定丢弃已暂存的盘点进度吗？丢弃后无法恢复。',
          confirmText: '丢弃',
          icon: 'trash-2',
          onConfirm: () => {
            clearStocktakeDraft();
            render();
            showToast('已丢弃盘点暂存');
          }
        });
      } else if (action === 'stocktake-save-draft') {
        if (!__stocktakeState) return;
        const stats = getStocktakeStats();
        if (stats.counted === 0) {
          showToast('请至少核对 1 项原料后再暂存');
          return;
        }
        if (saveStocktakeDraft()) {
          __stocktakeState = null;
          render();
          showToast(`已暂存盘点进度（已核对 ${stats.counted} 项），可随时继续`);
        }
      } else if (action === 'open-stocktake-history') {
        openStocktakeHistoryModal();
      } else if (action === 'open-material-catalog') {
        if (typeof openMaterialCatalogModal === 'function') openMaterialCatalogModal();
      } else if (action === 'fetch-material-catalog') {
        // 获取总部物料：先拉取云端最新物料库，弹窗确认后才批量导入；取消不导入（已拉取数据保留同步）
        if (typeof isCloudSignedIn !== 'function' || !isCloudSignedIn()) {
          showToast('未登录云端，无法获取总部物料，请先登录', true);
          return;
        }
        if (typeof cloudIncrementalPull !== 'function') {
          showToast('当前版本不支持云端同步', true);
          return;
        }
        if (btn.disabled) return;
        const computePlan = () => {
          const catalog = typeof getMaterialCatalog === 'function' ? getMaterialCatalog() : [];
          const existingNames = new Set(
            (Array.isArray(state.inventory) ? state.inventory : [])
              .map(i => (typeof normalizeEntityName === 'function' ? normalizeEntityName(i && i.name) : String((i && i.name) || '').trim().toLowerCase()))
              .filter(Boolean)
          );
          const toAdd = [];
          let skipped = 0;
          (Array.isArray(catalog) ? catalog : []).forEach(mat => {
            const name = String((mat && mat.name) || '').trim();
            if (!name) { skipped += 1; return; }
            const key = typeof normalizeEntityName === 'function' ? normalizeEntityName(name) : name.toLowerCase();
            if (existingNames.has(key)) { skipped += 1; return; }
            existingNames.add(key);
            toAdd.push({
              id: createId('i'),
              name,
              category: String((mat && mat.category) || '').trim() || (getInventoryCategories()[0] || '小料'),
              qty: 0,
              unit: String((mat && mat.unit) || '').trim() || '个',
              minQty: Math.max(0, Number(mat && mat.minQty) || 0)
            });
          });
          return { total: Array.isArray(catalog) ? catalog.length : 0, toAdd, skipped };
        };
        btn.disabled = true;
        btn.classList.add('opacity-60');
        btn.setAttribute('aria-busy', 'true');
        const __fetchBtnHtml = btn.innerHTML;
        btn.innerHTML = '<span class="sync-spinner"></span><span>获取中</span>';
        cloudIncrementalPull({ preferRemote: true })
          .then((res) => {
            if (!res || !res.ok) {
              showToast((res && res.error) || '获取总部物料失败，请重试', true);
              return;
            }
            const plan = computePlan();
            if (plan.total === 0) {
              showToast('获取完成，云端总部物料库暂无数据');
              return;
            }
            openConfirmDialog({
              title: '已获取总部物料',
              message: `总部物料共 ${plan.total} 项，可新增 ${plan.toAdd.length} 项，已存在跳过 ${plan.skipped} 项。是否导入到本店仓库？（新增初始库存 0）`,
              confirmText: '导入',
              cancelText: '取消',
              icon: 'package-plus',
              danger: false,
              onConfirm: () => {
                if (plan.toAdd.length === 0) {
                  showToast(`总部物料均已在本店仓库中（跳过 ${plan.skipped} 项）`);
                  return;
                }
                state.inventory = [...plan.toAdd, ...(Array.isArray(state.inventory) ? state.inventory : [])];
                saveState();
                render();
                showToast(`已导入 ${plan.toAdd.length} 项总部物料（初始库存 0${plan.skipped > 0 ? `，跳过重复 ${plan.skipped} 项` : ''}）`);
              }
            });
          })
          .catch(() => showToast('获取总部物料异常，请检查网络', true))
          .finally(() => {
            btn.disabled = false;
            btn.classList.remove('opacity-60');
            btn.removeAttribute('aria-busy');
            btn.innerHTML = __fetchBtnHtml;
            refreshIcons(btn);
          });
      } else if (action === 'stocktake-cancel') {
        if (__stocktakeState && getStocktakeStats().counted > 0) {
          openConfirmDialog({
            title: '退出盘点',
            message: '当前已录入的实盘数据尚未提交，确定直接退出吗？',
            confirmText: '退出',
            icon: 'alert-triangle',
            onConfirm: cancelInventoryStocktake
          });
        } else {
          cancelInventoryStocktake();
        }
      } else if (action === 'stocktake-category') {
        if (__stocktakeState && btn.dataset.cat) {
          __stocktakeState.selectedCategory = btn.dataset.cat;
          render();
        }
      } else if (action === 'stocktake-filter') {
        if (__stocktakeState && (btn.dataset.filter === 'all' || btn.dataset.filter === 'pending' || btn.dataset.filter === 'diff')) {
          __stocktakeState.filter = btn.dataset.filter;
          render();
        }
      } else if (action === 'stocktake-clear-search') {
        if (__stocktakeState) {
          __stocktakeState.query = '';
          const searchEl = document.querySelector('[data-stocktake-search]');
          if (searchEl) {
            searchEl.value = '';
            searchEl.focus();
          }
          updateStocktakeListDOM();
        }
      } else if (action === 'stocktake-match-book') {
        if (__stocktakeState && id) {
          const bookVal = __stocktakeState.bookMap[id];
          if (bookVal !== undefined) {
            __stocktakeState.counts[id] = String(bookVal);
            const input = document.querySelector(`[data-stocktake-input="${CSS.escape(id)}"]`);
            if (input) {
              input.value = String(bookVal);
              input.classList.remove('is-diff-gain', 'is-diff-loss', 'is-diff-ok');
              input.classList.add('is-diff-ok');
            }
            const badgeEl = document.querySelector(`[data-stocktake-badge="${CSS.escape(id)}"]`);
            if (badgeEl) {
              const info = formatStocktakeDiffBadge(String(bookVal), bookVal);
              badgeEl.className = `status-badge ${info.cls} text-[10.5px] px-2 py-0.5 font-semibold`;
              badgeEl.textContent = info.text;
            }
            updateStocktakeSummaryDOM();
          }
        }
      } else if (action === 'stocktake-copy-report') {
        const text = buildStocktakeReportText();
        if (text) {
          copyTextToClipboard(text).then(() => showToast('已复制盘点报告'));
        }
      } else if (action === 'stocktake-submit') {
        if (!__stocktakeState) return;
        const stats = getStocktakeStats();
        if (stats.counted === 0) {
          showToast('请至少核对 1 项原料后再提交');
          return;
        }
        const scopeLabel = getStocktakeScopeLabel();
        const msg = stats.diffCount > 0
          ? `范围「${scopeLabel}」已核对 ${stats.counted}/${stats.total} 项，将更新 ${stats.diffCount} 项有差异原料（盘盈 ${stats.gainCount} / 盘亏 ${stats.lossCount}）。`
          : `范围「${scopeLabel}」已核对 ${stats.counted}/${stats.total} 项，全部账实相符，无需调整库存。`;
        openConfirmDialog({
          title: '提交盘点结果',
          message: msg,
          confirmText: '提交',
          icon: 'clipboard-check',
          onConfirm: () => {
            if (!__stocktakeState) return;
            const finalStats = getStocktakeStats();
            const scopeLabel = getStocktakeScopeLabel();
            const diffs = [];
            getStocktakeScopedIds().forEach(itemId => {
              const raw = __stocktakeState.counts[itemId];
              if (raw === undefined || raw === null || String(raw).trim() === '') return;
              const num = Number(raw);
              if (!Number.isFinite(num) || num < 0) return;
              const item = state.inventory.find(i => i.id === itemId);
              if (item) {
                const book = roundStockQty(__stocktakeState.bookMap[itemId] ?? item.qty);
                const actual = roundStockQty(num);
                const diff = roundStockQty(actual - book);
                if (diff !== 0) {
                  diffs.push({
                    name: item.name,
                    category: item.category,
                    unit: item.unit,
                    bookQty: book,
                    actualQty: actual,
                    diffQty: diff
                  });
                }
                item.qty = actual;
              }
            });
            addStocktakeLog({
              id: createId('st'),
              savedAt: formatRevisionTime(),
              scopeLabel,
              total: finalStats.total,
              counted: finalStats.counted,
              diffCount: finalStats.diffCount,
              gainCount: finalStats.gainCount,
              lossCount: finalStats.lossCount,
              diffs
            });
            clearStocktakeDraft();
            __stocktakeState = null;
            saveState();
            render();
            showToast(finalStats.diffCount > 0
              ? `盘点完成：核对 ${finalStats.counted} 项，更新 ${finalStats.diffCount} 项（已留档）`
              : `盘点完成：核对 ${finalStats.counted} 项，账实相符（已留档）`);
          }
        });
      } else if (action === 'dec-stock') {
        const item = state.inventory.find(i => i.id === id);
        if (item) {
          item.qty = Math.max(0, Number(item.qty) - 1);
          saveState();
          render();
        }
      } else if (action === 'inc-stock') {
        const item = state.inventory.find(i => i.id === id);
        if (item) {
          item.qty = Number(item.qty) + 1;
          saveState();
          render();
        }
      } else if (action === 'show-cloud-offline-info') {
        e.stopPropagation();
        const msg = typeof getCloudOfflineMessage === 'function' ? getCloudOfflineMessage() : '';
        if (msg) showToast(msg);
      } else if (action === 'edit-account') {
        openAccountModal('edit');
      } else if (action === 'open-login') {
        if (typeof setOfflineGuestMode === 'function') setOfflineGuestMode(false);
        if (typeof showAuthGate === 'function') {
          showAuthGate('login');
        } else {
          openAccountModal('login');
        }
      } else if (action === 'logout') {
        openConfirmDialog({
          title: '退出登录',
          message: '确定退出当前门店账号吗？本机保存的配方、仓库与效期数据不会被删除。',
          confirmText: '退出',
          icon: 'log-out',
          onConfirm: () => {
            if (typeof cloudLogout === 'function') {
              cloudLogout().then(() => {
                render();
                showToast('已退出登录');
              });
            } else {
              state.account.loggedIn = false;
              saveState();
              render();
              showToast('已退出登录');
            }
          }
        });
      } else if (action === 'pick-bg-image') {
        const input = document.getElementById('bg-image-file-input');
        if (input) input.click();
      } else if (action === 'clear-bg-image') {
        openConfirmDialog({
          title: '恢复默认背景',
          message: '确定移除当前自定义背景图并恢复默认柔光背景吗？',
          confirmText: '恢复',
          icon: 'image-off',
          onConfirm: () => {
            window.__customBgMutationSeq = (window.__customBgMutationSeq || 0) + 1;
            state.settings.customBg = '';
            state.settings.customBgCleared = true;
            saveState();
            saveCustomBg('');
            const isOfflineSigned = typeof isCloudSignedIn === 'function' && isCloudSignedIn() && navigator.onLine === false;
            if (typeof markUserSyncPending === 'function') markUserSyncPending('customBg');
            if (typeof cloudUploadUserBg === 'function' && !isOfflineSigned) {
              cloudUploadUserBg('', true).then((res) => {
                if (!res || (!res.ok && !res.skipped)) {
                  showToast('背景已本地恢复，云端同步失败将在恢复网络后重试', true);
                }
              }).catch(() => {
                showToast('背景已本地恢复，云端同步失败将在恢复网络后重试', true);
              });
            }
            render();
            showToast(isOfflineSigned ? '背景已本地恢复，离线改动将在联网后同步' : '已恢复默认柔光背景');
          }
        });
      } else if (action === 'open-inventory-settings') {
        openInventorySettingsModal();
      } else if (action === 'open-recipe-settings') {
        openRecipeSettingsModal();
      } else if (action === 'open-prep-settings') {
        openPrepSettingsModal();
      } else if (action === 'export-data') {
        exportBackupJson();
      } else if (action === 'import-merge-data') {
        if (typeof guardCloudWritable === 'function' && !guardCloudWritable('导入数据')) return;
        const input = document.getElementById('import-file-input');
        input.dataset.mode = 'merge';
        input.click();
      } else if (action === 'import-data') {
        if (typeof guardCloudWritable === 'function' && !guardCloudWritable('恢复数据备份')) return;
        const input = document.getElementById('import-file-input');
        input.dataset.mode = 'replace';
        input.click();
      } else if (action === 'confirm-reset') {
        if (typeof guardCloudWritable === 'function' && !guardCloudWritable('清空所有数据')) return;
        openResetConfirmModal();
      } else if (action === 'check-update') {
        openCheckUpdateModal();
      } else if (action === 'open-cloud-settings') {
        if (typeof openCloudSyncModal === 'function') openCloudSyncModal();
      } else if (action === 'cloud-pull-inline') {
        showToast('正在从云端拉取最新数据…');
        cloudIncrementalPull().then((res) => {
          if (res.ok) {
            render();
            const modeLabel = res.mode === 'incremental' ? '增量同步' : '云端同步';
            showToast(res.hasPayload ? `已${modeLabel}最新数据（v${res.dataVersion || 0}）` : '云端暂无数据，当前保留本机数据');
          } else {
            showToast(res.error || '拉取失败', true);
          }
        }).catch(() => showToast('网络请求失败，请稍后重试', true));
      } else if (action === 'cloud-push-inline') {
        showToast('正在推送当前数据到云端…');
        cloudIncrementalPush().then((res) => {
          if (res.ok) {
            render();
            if (Array.isArray(res.conflicts) && res.conflicts.length > 0) {
              showToast(`已推送 ${res.appliedCount || 0} 条，${res.conflicts.length} 条存在并发冲突，请先拉取最新数据`, true);
            } else if (res.mode === 'incremental') {
              showToast(res.appliedCount > 0 ? `已增量推送 ${res.appliedCount} 条变更（v${res.dataVersion || 0}）` : `已是最新状态（v${res.dataVersion || 0}）`);
            } else {
              showToast(`已推送到云端（v${res.dataVersion || 0}）`);
            }
          } else if (res.code === 'VERSION_CONFLICT') {
            openConfirmDialog({
              title: '云端版本冲突',
              message: `云端已有更新版本（v${res.currentVersion ?? '?'}）。覆盖推送将用本机数据替换云端，建议先取消并点「拉取」。`,
              confirmText: '强制覆盖推送',
              icon: 'alert-triangle',
              onConfirm: () => {
                cloudPushData(true).then((r2) => {
                  if (r2.ok) { render(); showToast(`已覆盖推送（v${r2.dataVersion || 0}）`); }
                  else showToast(r2.error || '覆盖推送失败', true);
                });
              }
            });
          } else {
            showToast(res.error || '推送失败', true);
          }
        }).catch(() => showToast('网络请求失败，请稍后重试', true));
      } else if (action === 'cloud-manual-sync') {
        if (typeof isCloudSyncBusy === 'function' && isCloudSyncBusy()) return;
        showToast('正在同步…');
        const syncBtn = e.target.closest('[data-cloud-sync-btn]');
        if (syncBtn) { syncBtn.disabled = true; syncBtn.classList.add('opacity-60'); }
        cloudManualSync().then((res) => {
          render();
          if (res.ok && Array.isArray(res.conflicts) && res.conflicts.length > 0) {
            showToast(`${res.conflicts.length} 条记录存在云端并发冲突，点击云同步行处理`, true);
          } else if (res.ok) {
            showToast(res.appliedCount > 0 ? `同步完成，已推送 ${res.appliedCount} 条（v${res.dataVersion || 0}）` : '同步完成，已是最新状态');
          } else {
            showToast(res.error || '同步失败', true);
          }
        }).catch(() => { render(); showToast('网络请求失败，请稍后重试', true); });
      } else if (action === 'cloud-toggle-auto-sync') {
        const cfg = loadCloudConfig();
        const next = cfg.autoSync === false;
        saveCloudConfig({ autoSync: next });
        const btn = e.target.closest('[data-action="cloud-toggle-auto-sync"]');
        if (btn) {
          btn.classList.toggle('is-on', next);
          btn.setAttribute('aria-checked', next ? 'true' : 'false');
        }
        showToast(next ? '已开启自动同步' : '已关闭自动同步');
      } else if (action === 'open-webdav-settings') {
        openWebDavSettingsModal();
      } else if (action === 'open-printer-settings') {
        openPrinterSettingsModal();
      } else if (action === 'print-expiry') {
        const target = state.batches.find(b => b.id === id);
        if (!target) return;
        openLabelPrintModal(target);
      } else if (action === 'remove-batch') {
        const target = state.batches.find(b => b.id === id);
        openConfirmDialog({
          title: '移除效期批次',
          message: target
            ? `确认「${target.name}」已消耗或废弃并移除记录吗？`
            : '确认该批次已消耗或废弃并移除记录吗？',
          confirmText: '移除',
          icon: 'check-circle-2',
          onConfirm: () => {
            state.batches = state.batches.filter(b => b.id !== id);
            saveState();
            render();
            showToast('已移除该批次');
          }
        });
      }
    });

    document.querySelector('main').addEventListener('input', (e) => {
      const searchInp = e.target && e.target.closest ? e.target.closest('[data-stocktake-search]') : null;
      if (searchInp && __stocktakeState) {
        __stocktakeState.query = searchInp.value;
        updateStocktakeListDOM();
        return;
      }
      const inp = e.target && e.target.closest ? e.target.closest('[data-stocktake-input]') : null;
      if (!inp || !__stocktakeState) return;
      const itemId = inp.dataset.stocktakeInput;
      if (!itemId) return;
      __stocktakeState.counts[itemId] = inp.value;
      inp.classList.remove('is-diff-gain', 'is-diff-loss', 'is-diff-ok');
      if (typeof getStocktakeInputDiffClass === 'function') {
        const diffCls = getStocktakeInputDiffClass(inp.value, __stocktakeState.bookMap[itemId]);
        if (diffCls) inp.classList.add(diffCls);
      }
      const badgeEl = document.querySelector(`[data-stocktake-badge="${CSS.escape(itemId)}"]`);
      if (badgeEl) {
        const info = formatStocktakeDiffBadge(inp.value, __stocktakeState.bookMap[itemId]);
        badgeEl.className = `status-badge ${info.cls} text-[10.5px] px-2 py-0.5 font-semibold`;
        badgeEl.textContent = info.text;
      }
      updateStocktakeSummaryDOM();
    });

    document.getElementById('search-input').addEventListener('input', (e) => {
      searchQuery = e.target.value;
      if (typeof searchQueries !== 'undefined' && Object.prototype.hasOwnProperty.call(searchQueries, activeTab)) {
        searchQueries[activeTab] = searchQuery;
      }
      cancelPendingSearchRender();
      __searchDebounceTimer = setTimeout(() => {
        __searchDebounceTimer = null;
        render();
      }, 150);
    });

    document.getElementById('search-clear').addEventListener('click', () => {
      cancelPendingSearchRender();
      searchQuery = '';
      if (typeof searchQueries !== 'undefined' && Object.prototype.hasOwnProperty.call(searchQueries, activeTab)) {
        searchQueries[activeTab] = '';
      }
      const input = document.getElementById('search-input');
      input.value = '';
      input.focus();
      render();
    });

    document.getElementById('filter-bar').addEventListener('click', (e) => {
      const btn = e.target.closest('[data-filter]');
      if (!btn) return;
      filters[activeTab] = btn.dataset.filter;
      render();
    });

    document.getElementById('import-file-input').addEventListener('change', (e) => {
      const file = e.target.files && e.target.files[0];
      if (!file) return;
      const mode = e.target.dataset.mode === 'merge' ? 'merge' : 'replace';
      if (file.size > 15 * 1024 * 1024) {
        showToast('备份文件过大（超过 15MB）');
        e.target.value = '';
        return;
      }
      const reader = new FileReader();
      reader.onload = () => {
        try {
          const parsed = JSON.parse(String(reader.result || ''));
          if (typeof applyPartialWebDavRestore === 'function') {
            const isMerge = mode === 'merge';
            const partial = applyPartialWebDavRestore(state, parsed, isMerge);
            if (partial) {
              const labelText = partial.restoredLabels.length > 0 ? partial.restoredLabels.join('、') : '指定模块';
              const upd = partial.updated || { recipes: 0, sopDocs: 0 };
              const skp = partial.skipped || { recipes: 0, sopDocs: 0 };
              const older = partial.olderWarnings || { recipes: 0, sopDocs: 0 };
              const updHint = isMerge && (upd.recipes > 0 || upd.sopDocs > 0)
                ? `；同名更新版本（旧版入历史）：配方 ${upd.recipes} 款、备料 ${upd.sopDocs} 项`
                : '';
              const skpHint = isMerge && (skp.recipes > 0 || skp.sopDocs > 0)
                ? `；跳过相同：配方 ${skp.recipes} 款、备料 ${skp.sopDocs} 项`
                : '';
              const olderHint = isMerge && (older.recipes > 0 || older.sopDocs > 0)
                ? `；注意：含疑似较旧版本 ${older.recipes + older.sopDocs} 项（覆盖前旧版会存入历史）`
                : '';
              openConfirmDialog({
                title: isMerge ? '按模块合并备份' : '按模块覆盖备份',
                message: `检测到分模块备份「${file.name}」，仅${isMerge ? '合并' : '覆盖'}：${labelText}${updHint}${skpHint}${olderHint}。未包含的本地模块保持不变。`,
                confirmText: isMerge ? '确认合并' : '确认覆盖',
                icon: isMerge ? 'file-plus-2' : 'upload',
                onConfirm: () => {
                  const prevState = state;
                  const sanitizedPartial = sanitizeState(partial.state);
                  if (!sanitizedPartial) {
                    showToast('分模块备份内容格式异常，已取消恢复');
                    return;
                  }
                  if (prevState.settings && prevState.settings.printer && prevState.settings.printer.ukey && sanitizedPartial.settings && sanitizedPartial.settings.printer && !sanitizedPartial.settings.printer.ukey) {
                    sanitizedPartial.settings.printer.ukey = prevState.settings.printer.ukey;
                  }
                  if (prevState.settings && prevState.settings.ai && prevState.settings.ai.apiKey && sanitizedPartial.settings && sanitizedPartial.settings.ai && !sanitizedPartial.settings.ai.apiKey) {
                    sanitizedPartial.settings.ai.apiKey = prevState.settings.ai.apiKey;
                  }
                  state = sanitizedPartial;
                  if (!saveState()) {
                    state = prevState;
                    return;
                  }
                  if (partial.customBgChanged) {
                    window.__customBgMutationSeq = (window.__customBgMutationSeq || 0) + 1;
                    const nextBg = state.settings.customBg || '';
                    saveCustomBg(nextBg);
                    if (typeof isCloudSignedIn === 'function' && isCloudSignedIn()) {
                      if (typeof markUserSyncPending === 'function') markUserSyncPending('customBg');
                      if (typeof cloudUploadUserBg === 'function') {
                        cloudUploadUserBg(nextBg, !nextBg).catch(() => {});
                      }
                    }
                  }
                  if (partial.webdavAccount && typeof loadWebDavConfig === 'function' && typeof saveWebDavConfig === 'function') {
                    const curCfg = loadWebDavConfig();
                    saveWebDavConfig({
                      ...curCfg,
                      serverUrl: partial.webdavAccount.serverUrl || curCfg.serverUrl,
                      remoteDir: partial.webdavAccount.remoteDir !== undefined ? partial.webdavAccount.remoteDir : curCfg.remoteDir,
                      username: partial.webdavAccount.username || curCfg.username,
                      password: partial.webdavAccount.password || curCfg.password
                    });
                  }
                  render();
                  const pExtra = [
                    (upd.recipes + upd.sopDocs) > 0 ? `更新 ${upd.recipes + upd.sopDocs} 项` : '',
                    (skp.recipes + skp.sopDocs) > 0 ? `跳过相同 ${skp.recipes + skp.sopDocs} 项` : ''
                  ].filter(Boolean).join('，');
                  showToast(`已按模块${isMerge ? '合并' : '覆盖'}：${labelText}${isMerge && pExtra ? `（${pExtra}）` : ''}`);
                }
              });
              return;
            }
          }
          if (mode === 'merge') {
            const merged = mergeImportState(state, parsed);
            if (!merged) {
              showToast('文件格式不对，请选择有效的备份文件');
              return;
            }
            const { state: nextState, added, updated = { recipes: 0, sopDocs: 0 }, skipped = { recipes: 0, sopDocs: 0 }, olderWarnings = { recipes: 0, sopDocs: 0 } } = merged;
            const updText = (updated.recipes > 0 || updated.sopDocs > 0)
              ? `；更新版本（旧版入历史）：配方 ${updated.recipes} 款、备料 ${updated.sopDocs} 项`
              : '';
            const skpText = (skipped.recipes > 0 || skipped.sopDocs > 0)
              ? `；跳过相同：配方 ${skipped.recipes} 款、备料 ${skipped.sopDocs} 项`
              : '';
            const olderText = (olderWarnings.recipes > 0 || olderWarnings.sopDocs > 0)
              ? `；注意：含疑似较旧版本 ${olderWarnings.recipes + olderWarnings.sopDocs} 项（覆盖前旧版会存入历史）`
              : '';
            openConfirmDialog({
              title: '增量合并数据',
              message: `将保留现有数据并新增：配方 ${added.recipes} 款、原料 ${added.inventory} 项、效期 ${added.batches} 条、备料 ${added.sopDocs} 项${updText}${skpText}${olderText}。`,
              confirmText: '合并',
              icon: 'file-plus-2',
              onConfirm: () => {
                const prevState = state;
                state = nextState;
                if (!saveState()) {
                  state = prevState;
                  return;
                }
                render();
                const extraToast = [
                  (updated.recipes + updated.sopDocs) > 0 ? `更新版本 ${updated.recipes + updated.sopDocs} 项` : '',
                  (skipped.recipes + skipped.sopDocs) > 0 ? `跳过相同 ${skipped.recipes + skipped.sopDocs} 项` : ''
                ].filter(Boolean).join('，');
                showToast(`已合并新增 ${added.recipes} 配方 / ${added.inventory} 原料${extraToast ? `，${extraToast}` : ''}`);
              }
            });
          } else {
            const clean = sanitizeState(parsed);
            if (!clean) {
              showToast('文件格式不对，请选择有效的备份文件');
              return;
            }
            openConfirmDialog({
              title: '覆盖当前数据',
              message: `将用备份文件恢复 ${clean.recipes.length} 款配方、${clean.inventory.length} 项原料和 ${clean.batches.length} 条效期记录，当前未导出的改动会被覆盖。`,
              confirmText: '恢复',
              icon: 'upload',
              onConfirm: () => {
                const prevState = state;
                const prevSizes = selectedSizes;
                const prevBg = sanitizeAvatarUrl(state.settings && state.settings.customBg);
                const prevBgCleared = Boolean(state.settings && state.settings.customBgCleared);
                const prevUkey = (state.settings && state.settings.printer && state.settings.printer.ukey) || '';
                const prevAiKey = (state.settings && state.settings.ai && state.settings.ai.apiKey) || '';
                state = clean;
                selectedSizes = {};
                if (prevUkey && state.settings && state.settings.printer && !state.settings.printer.ukey) {
                  state.settings.printer.ukey = prevUkey;
                }
                if (prevAiKey && state.settings && state.settings.ai && !state.settings.ai.apiKey) {
                  state.settings.ai.apiKey = prevAiKey;
                }
                if (clean.settings.customBg) {
                  state.settings.customBgCleared = false;
                } else {
                  state.settings.customBg = prevBg;
                  state.settings.customBgCleared = prevBgCleared;
                }
                if (!saveState()) {
                  state = prevState;
                  selectedSizes = prevSizes;
                  return;
                }
                if (clean.settings.customBg) {
                  window.__customBgMutationSeq = (window.__customBgMutationSeq || 0) + 1;
                  saveCustomBg(clean.settings.customBg);
                  if (typeof isCloudSignedIn === 'function' && isCloudSignedIn()) {
                    if (typeof markUserSyncPending === 'function') markUserSyncPending('customBg');
                    if (typeof cloudUploadUserBg === 'function') {
                      cloudUploadUserBg(clean.settings.customBg, false).catch(() => {});
                    }
                  }
                }
                render();
                showToast('备份数据已恢复');
              }
            });
          }
        } catch (err) {
          showToast('读取失败，请检查 JSON 文件');
        } finally {
          e.target.value = '';
        }
      };
      reader.readAsText(file);
    });

    const __bgFileInput = document.getElementById('bg-image-file-input');
    if (__bgFileInput) {
      __bgFileInput.addEventListener('change', (e) => {
        const file = e.target.files && e.target.files[0];
        if (!file) return;
        if (!file.type.startsWith('image/')) {
          showToast('请选择图片文件');
          e.target.value = '';
          return;
        }
        const reader = new FileReader();
        reader.onload = () => {
          const img = new Image();
          img.onload = () => {
            const maxEdge = 960;
            let width = img.naturalWidth || img.width;
            let height = img.naturalHeight || img.height;
            if (!width || !height) {
              showToast('图片尺寸异常，请换一张');
              return;
            }
            if (Math.max(width, height) > maxEdge) {
              const scale = maxEdge / Math.max(width, height);
              width = Math.round(width * scale);
              height = Math.round(height * scale);
            }
            const canvas = document.createElement('canvas');
            canvas.width = width;
            canvas.height = height;
            const ctx = canvas.getContext('2d');
            if (!ctx) {
              showToast('浏览器不支持图片处理');
              return;
            }
            ctx.drawImage(img, 0, 0, width, height);
            const dataUrl = sanitizeAvatarUrl(canvas.toDataURL('image/jpeg', 0.72));
            if (!dataUrl) {
              showToast('图片处理失败，请换一张');
              return;
            }
            window.__customBgMutationSeq = (window.__customBgMutationSeq || 0) + 1;
            state.settings.customBg = dataUrl;
            state.settings.customBgCleared = false;
            saveState();
            render();
            saveCustomBg(dataUrl).then((res) => {
              if (res && res.ok) {
                showToast('自定义背景图已保存并应用');
              } else {
                showToast('背景图仅当前页生效，浏览器存储受限刷新后可能丢失');
              }
            });
            if (typeof markUserSyncPending === 'function') markUserSyncPending('customBg');
            if (typeof cloudUploadUserBg === 'function') {
              cloudUploadUserBg(dataUrl, false).then((res) => {
                if (!res || (!res.ok && !res.skipped)) {
                  showToast('背景已本地应用，云端同步失败将在恢复网络后重试', true);
                }
              }).catch(() => {
                showToast('背景已本地应用，云端同步失败将在恢复网络后重试', true);
              });
            }
          };
          img.onerror = () => {
            showToast('图片读取失败，请换一张');
          };
          img.src = String(reader.result || '');
        };
        reader.readAsDataURL(file);
        e.target.value = '';
      });
    }

    render();
    if (typeof initOtaUpdater === 'function') {
      initOtaUpdater();
    }
    if (typeof initCloudSyncListeners === 'function') {
      initCloudSyncListeners();
    }
    if (typeof isCloudSignedIn === 'function' && isCloudSignedIn()) {
      if (typeof hideAuthGate === 'function') hideAuthGate();
      const __bootFlush = (typeof flushPendingUserSyncFields === 'function')
        ? flushPendingUserSyncFields({ silent: true }).catch(() => {})
        : Promise.resolve();
      __bootFlush.then(() => cloudRefreshSession()).then((res) => {
        if (res && res.ok) {
          if (typeof hideCloudOfflineBanner === 'function') hideCloudOfflineBanner();
          if (typeof hasPendingCloudPush === 'function' && typeof isCloudReadOnly === 'function' && !isCloudReadOnly() && hasPendingCloudPush()) {
            flushPendingCloudPush({ silent: false }).then(() => render());
          } else if (typeof cloudIncrementalPull === 'function') {
            cloudIncrementalPull().then((pullRes) => {
              if (pullRes && pullRes.ok) render();
            });
          } else if (typeof cloudPullData === 'function') {
            cloudPullData().then((pullRes) => {
              if (pullRes && pullRes.ok) render();
            });
          }
        } else if (res && (res.status === 401 || res.status === 403)) {
          if (typeof showAuthGate === 'function') showAuthGate('login');
          render();
        } else {
          if (typeof showCloudOfflineBanner === 'function') {
            showCloudOfflineBanner('云端暂不可用，当前为离线缓存模式');
          }
          render();
        }
      }).catch(() => {
        if (typeof showCloudOfflineBanner === 'function') {
          showCloudOfflineBanner('云端暂不可用，当前为离线缓存模式');
        }
      });
    } else if (typeof isOfflineGuestMode === 'function' && isOfflineGuestMode()) {
      if (typeof hideAuthGate === 'function') hideAuthGate();
      if (typeof showCloudOfflineBanner === 'function') {
        showCloudOfflineBanner('当前为离线查看模式（未登录云端）');
      }
    } else if (typeof showAuthGate === 'function') {
      showAuthGate('login');
    }
    const __bgInitSeq = window.__customBgMutationSeq || 0;
    if (!state.settings || !state.settings.customBgCleared) {
      const bgPromise = (typeof __earlyBgPromise !== 'undefined' && __earlyBgPromise)
        ? __earlyBgPromise
        : readCustomBgFromIDB();
      bgPromise.then((idbBg) => {
        if ((window.__customBgMutationSeq || 0) !== __bgInitSeq) return;
        if (state.settings && state.settings.customBgCleared) return;
        if (idbBg && idbBg !== sanitizeAvatarUrl(state.settings && state.settings.customBg)) {
          state.settings.customBg = idbBg;
          applyTheme();
          if (activeTab === 'profile') {
            renderProfile();
            refreshIcons();
          }
        }
      }).catch((err) => {
        console.warn('[teaspace] 从 IndexedDB 恢复背景图失败:', err);
      });
    }

    // 禁用双指捏合缩放（覆盖 iOS Safari / Android 触屏 / Mac 触控板 pinch 缩放）
    ['gesturestart', 'gesturechange', 'gestureend'].forEach(evtName => {
      document.addEventListener(evtName, (e) => {
        e.preventDefault();
      }, { passive: false });
    });
    // 双指捏合缩放已由 CSS touch-action: pan-x pan-y 在合成层禁用，不再挂载全局非 passive touchmove 监听以免阻塞滚动
    document.addEventListener('wheel', (e) => {
      if (e.ctrlKey) {
        e.preventDefault();
      }
    }, { passive: false });

