/**
 * views/inventory.js — 仓库视图、原料表单与仓库分类设置
 */

    let __stocktakeState = null;
    const STOCKTAKE_DRAFT_KEY_BASE = 'teaspace_stocktake_draft_v1';

    // 按门店隔离的盘点草稿键，防止 A 店草稿被带到 B 店提交改错库存
    function getStocktakeDraftKey() {
      const sid = (typeof sanitizeStoreIdForKey === 'function' && typeof getActiveStoreId === 'function')
        ? sanitizeStoreIdForKey(getActiveStoreId())
        : 'guest';
      return `${STOCKTAKE_DRAFT_KEY_BASE}_${sid}`;
    }

    function loadStocktakeDraft() {
      try {
        const raw = localStorage.getItem(getStocktakeDraftKey());
        if (!raw) return null;
        const parsed = JSON.parse(raw);
        if (!parsed || typeof parsed !== 'object' || !parsed.counts || typeof parsed.counts !== 'object') return null;
        const counted = countStocktakeDraftEntries(parsed);
        if (counted === 0) return null;
        return parsed;
      } catch (e) {
        return null;
      }
    }

    function countStocktakeDraftEntries(draft) {
      if (!draft || !draft.counts || typeof draft.counts !== 'object') return 0;
      const itemIds = new Set(state.inventory.map(i => i.id));
      let count = 0;
      Object.entries(draft.counts).forEach(([id, val]) => {
        if (!itemIds.has(id)) return;
        const s = val === undefined || val === null ? '' : String(val).trim();
        if (s === '') return;
        const num = Number(s);
        if (Number.isFinite(num) && num >= 0) count++;
      });
      return count;
    }

    function saveStocktakeDraft() {
      if (!__stocktakeState) return false;
      const savedAt = formatRevisionTime();
      const payload = {
        savedAt,
        selectedCategory: __stocktakeState.selectedCategory || '全部',
        bookMap: __stocktakeState.bookMap || {},
        counts: __stocktakeState.counts || {},
        filter: __stocktakeState.filter || 'all',
        query: __stocktakeState.query || ''
      };
      try {
        localStorage.setItem(getStocktakeDraftKey(), JSON.stringify(payload));
        return true;
      } catch (e) {
        showToast('暂存失败：本地存储空间不足');
        return false;
      }
    }

    function clearStocktakeDraft() {
      try {
        localStorage.removeItem(getStocktakeDraftKey());
      } catch (e) {}
    }

    function syncStocktakeChrome(active) {
      const isOn = Boolean(active);
      if (document.body) {
        document.body.classList.toggle('is-stocktake-mode', isOn);
      }
      const navWrap = document.getElementById('bottom-nav-wrap');
      if (navWrap) {
        navWrap.classList.toggle('is-stocktake-mode', isOn);
      }
    }

    function getStocktakeInputDiffClass(raw, book) {
      if (raw === undefined || raw === null || String(raw).trim() === '') return '';
      const num = Number(raw);
      if (!Number.isFinite(num) || num < 0) return 'is-diff-loss';
      const diff = roundStockQty(num - Number(book ?? 0));
      if (diff === 0) return 'is-diff-ok';
      return diff > 0 ? 'is-diff-gain' : 'is-diff-loss';
    }

    function resumeInventoryStocktake() {
      const draft = loadStocktakeDraft();
      if (!draft) {
        showToast('没有可继续的盘点暂存');
        return;
      }
      if (state.inventory.length === 0) {
        showToast('当前没有可盘点的原料');
        return;
      }
      const bookMap = {};
      state.inventory.forEach(item => {
        if (draft.bookMap && draft.bookMap[item.id] !== undefined && Number.isFinite(Number(draft.bookMap[item.id]))) {
          bookMap[item.id] = roundStockQty(Number(draft.bookMap[item.id]));
        } else {
          bookMap[item.id] = roundStockQty(Number(item.qty) || 0);
        }
      });
      const validIds = new Set(state.inventory.map(i => i.id));
      const counts = {};
      Object.entries(draft.counts || {}).forEach(([id, val]) => {
        if (validIds.has(id)) counts[id] = val;
      });
      const cats = ['全部', ...getInventoryCategories()];
      const selectedCategory = cats.includes(draft.selectedCategory) ? draft.selectedCategory : '全部';
      __stocktakeState = {
        allIds: state.inventory.map(i => i.id),
        ids: state.inventory.map(i => i.id),
        selectedCategory,
        bookMap,
        counts,
        filter: (draft.filter === 'pending' || draft.filter === 'diff') ? draft.filter : 'all',
        query: String(draft.query || '')
      };
      const topSearchArea = document.getElementById('search-filter-area');
      if (topSearchArea) topSearchArea.classList.add('hidden');
      syncStocktakeChrome(true);
      renderInventory();
      if (window.lucide && typeof window.lucide.createIcons === 'function') {
        window.lucide.createIcons();
      }
      window.scrollTo({ top: 0, behavior: 'smooth' });
      showToast(`已恢复暂存盘点（${draft.savedAt || ''}）`);
    }

    function roundStockQty(val) {
      return Math.round(Number(val) * 100) / 100;
    }

    function getStocktakeScopedIds() {
      if (!__stocktakeState) return [];
      const cat = __stocktakeState.selectedCategory || '全部';
      const allIds = Array.isArray(__stocktakeState.allIds) ? __stocktakeState.allIds : __stocktakeState.ids;
      if (cat === '全部') return allIds;
      const itemMap = new Map(state.inventory.map(i => [i.id, i]));
      return allIds.filter(id => {
        const item = itemMap.get(id);
        return item && item.category === cat;
      });
    }

    function getStocktakeScopeLabel() {
      if (!__stocktakeState) return '全部原料';
      const cat = __stocktakeState.selectedCategory || '全部';
      return cat === '全部' ? '全部原料' : cat;
    }

    function getStocktakeStats() {
      if (!__stocktakeState) return { total: 0, counted: 0, diffCount: 0, gainCount: 0, lossCount: 0 };
      const ids = getStocktakeScopedIds();
      let counted = 0;
      let diffCount = 0;
      let gainCount = 0;
      let lossCount = 0;
      ids.forEach(id => {
        const raw = __stocktakeState.counts[id];
        if (raw === undefined || raw === null || String(raw).trim() === '') return;
        const num = Number(raw);
        if (!Number.isFinite(num) || num < 0) return;
        counted++;
        const book = Number(__stocktakeState.bookMap[id] ?? 0);
        const diff = roundStockQty(num - book);
        if (diff !== 0) {
          diffCount++;
          if (diff > 0) gainCount++;
          else lossCount++;
        }
      });
      return { total: ids.length, counted, diffCount, gainCount, lossCount };
    }

    function formatStocktakeDiffBadge(raw, book) {
      if (raw === undefined || raw === null || String(raw).trim() === '') {
        return { text: '待盘', cls: 'status-muted' };
      }
      const num = Number(raw);
      if (!Number.isFinite(num) || num < 0) {
        return { text: '无效', cls: 'status-danger' };
      }
      const diff = roundStockQty(num - Number(book ?? 0));
      if (diff === 0) return { text: '无差异', cls: 'status-ok' };
      if (diff > 0) return { text: `盘盈 +${diff}`, cls: 'status-ok' };
      return { text: `盘亏 ${diff}`, cls: 'status-danger' };
    }

    function buildStocktakeReportText() {
      if (!__stocktakeState) return '';
      const stats = getStocktakeStats();
      const scopeLabel = getStocktakeScopeLabel();
      const lines = [`仓库盘点报告（${offsetDate(0)}）`];
      if (scopeLabel) lines.push(`范围：${scopeLabel}`);
      lines.push(`已核对：${stats.counted}/${stats.total} 项 · 有差异：${stats.diffCount} 项（盘盈 ${stats.gainCount} / 盘亏 ${stats.lossCount}）`);
      const diffs = [];
      getStocktakeScopedIds().forEach(id => {
        const raw = __stocktakeState.counts[id];
        if (raw === undefined || raw === null || String(raw).trim() === '') return;
        const num = Number(raw);
        if (!Number.isFinite(num) || num < 0) return;
        const book = Number(__stocktakeState.bookMap[id] ?? 0);
        const diff = roundStockQty(num - book);
        if (diff === 0) return;
        const item = state.inventory.find(i => i.id === id);
        if (!item) return;
        const sign = diff > 0 ? `+${diff}` : String(diff);
        diffs.push(`• ${item.name}：账面 ${book}${item.unit} → 实盘 ${roundStockQty(num)}${item.unit}（${sign}）`);
      });
      if (diffs.length > 0) {
        lines.push('', '差异明细：', ...diffs);
      } else if (stats.counted > 0) {
        lines.push('', '所有已核对原料均账实相符。');
      }
      return lines.join('\n');
    }

    function startInventoryStocktake() {
      if (state.inventory.length === 0) {
        showToast('当前没有可盘点的原料');
        return;
      }
      const bookMap = {};
      state.inventory.forEach(item => {
        bookMap[item.id] = roundStockQty(Number(item.qty) || 0);
      });
      const cat = filters.inventory;
      const initialCategory = (cat && cat !== '全部' && cat !== '仅看缺货') ? cat : '全部';
      __stocktakeState = {
        allIds: state.inventory.map(i => i.id),
        ids: state.inventory.map(i => i.id),
        selectedCategory: initialCategory,
        bookMap,
        counts: {},
        filter: 'all',
        query: ''
      };
      const topSearchArea = document.getElementById('search-filter-area');
      if (topSearchArea) topSearchArea.classList.add('hidden');
      syncStocktakeChrome(true);
      renderInventory();
      if (window.lucide && typeof window.lucide.createIcons === 'function') {
        window.lucide.createIcons();
      }
      window.scrollTo({ top: 0, behavior: 'smooth' });
    }

    function cancelInventoryStocktake() {
      __stocktakeState = null;
      syncStocktakeChrome(false);
      const topSearchArea = document.getElementById('search-filter-area');
      if (topSearchArea && activeTab !== 'profile' && activeTab !== 'ai') {
        topSearchArea.classList.remove('hidden');
      }
      renderInventory();
      if (window.lucide && typeof window.lucide.createIcons === 'function') {
        window.lucide.createIcons();
      }
    }

    function updateStocktakeSummaryDOM() {
      if (!__stocktakeState) return;
      const stats = getStocktakeStats();
      const countedEl = document.getElementById('stocktake-stat-counted');
      const diffEl = document.getElementById('stocktake-stat-diff');
      const subEl = document.getElementById('stocktake-stat-sub');
      const submitBtn = document.getElementById('stocktake-submit-btn');
      const draftBtn = document.getElementById('stocktake-save-draft-btn');
      if (countedEl) countedEl.textContent = `${stats.counted}/${stats.total}`;
      if (diffEl) {
        diffEl.textContent = String(stats.diffCount);
        diffEl.className = `text-[20px] font-bold ${stats.diffCount > 0 ? 'num-warning' : 'num-ok'}`;
      }
      if (subEl) subEl.textContent = `盘盈 ${stats.gainCount} · 盘亏 ${stats.lossCount}`;
      if (submitBtn) {
        submitBtn.disabled = stats.counted === 0;
        submitBtn.textContent = stats.diffCount > 0 ? `提交盘点（更新 ${stats.diffCount} 项）` : '完成盘点';
      }
      if (draftBtn) {
        draftBtn.disabled = stats.counted === 0;
      }
    }

    function renderInventoryStocktake(container) {
      const stats = getStocktakeStats();
      const viewFilter = __stocktakeState.filter || 'all';
      const selectedCat = __stocktakeState.selectedCategory || '全部';
      const scopeLabel = getStocktakeScopeLabel();
      const catOptions = ['全部', ...getInventoryCategories()];
      const catPillsHtml = renderPillSelector({
        options: catOptions,
        active: selectedCat,
        action: 'stocktake-category',
        dataAttr: 'data-cat',
        pillClass: 'cup-size-pill btn-tap shrink-0',
        extraClass: 'flex-nowrap'
      });

      const stQuery = String(__stocktakeState.query || '');
      const summaryCard = `
        <div class="card glass p-4 space-y-3 stocktake-summary-card">
          <div class="flex items-center justify-between gap-2 relative z-10">
            <div class="min-w-0">
              <div class="flex items-center gap-1.5">
                <i data-lucide="clipboard-check" class="w-4 h-4" style="color: var(--accent-deep);"></i>
                <h3 class="text-[15px] font-bold">盘点模式</h3>
                <span class="glass-chip text-[11px] px-2 py-0.5 rounded-full" style="color: var(--muted);">${escapeHtml(scopeLabel)}</span>
              </div>
              <p id="stocktake-stat-sub" class="text-[11.5px] mt-1" style="color: var(--muted);">盘盈 ${stats.gainCount} · 盘亏 ${stats.lossCount}</p>
            </div>
            <div class="flex items-center gap-2.5 shrink-0 text-center">
              <div>
                <p class="text-[10.5px]" style="color: var(--muted);">已核对</p>
                <p id="stocktake-stat-counted" class="text-[20px] font-bold">${stats.counted}/${stats.total}</p>
              </div>
              <div>
                <p class="text-[10.5px]" style="color: var(--muted);">有差异</p>
                <p id="stocktake-stat-diff" class="text-[20px] font-bold ${stats.diffCount > 0 ? 'num-warning' : 'num-ok'}">${stats.diffCount}</p>
              </div>
              <button type="button" data-action="stocktake-cancel" class="btn-tap glass-chip text-[12px] font-semibold px-3 py-1.5 rounded-full" style="color: var(--muted);">退出</button>
            </div>
          </div>
          <div class="relative z-10 flex items-center">
            <i data-lucide="search" class="w-4 h-4 absolute left-3 pointer-events-none" style="color: var(--muted);"></i>
            <input type="text" data-stocktake-search value="${escapeHtml(stQuery)}" placeholder="搜索盘点原料名、分类或单位..." class="glass-input w-full rounded-full pl-9 pr-8 py-2 text-[13px]" />
            <button id="stocktake-search-clear" type="button" data-action="stocktake-clear-search" aria-label="清除搜索" class="btn-tap absolute right-2 w-6 h-6 rounded-full flex items-center justify-center ${stQuery.trim() ? '' : 'hidden'}" style="color: var(--muted);">
              <i data-lucide="x" class="w-3.5 h-3.5"></i>
            </button>
          </div>
          <div class="flex items-center gap-1.5 overflow-x-auto pb-0.5 no-scrollbar relative z-10">
            ${catPillsHtml}
          </div>
          <div class="flex items-center justify-between gap-2 flex-wrap relative z-10">
            ${renderPillSelector({
              options: [
                { value: 'all', label: '全部' },
                { value: 'pending', label: '待盘' },
                { value: 'diff', label: '差异' }
              ],
              active: viewFilter,
              action: 'stocktake-filter',
              dataAttr: 'data-filter'
            })}
            <button type="button" data-action="stocktake-copy-report" class="btn-tap glass-chip inline-flex items-center gap-1 text-[12px] font-semibold px-2.5 py-1.5 rounded-full" style="color: var(--accent-deep);">
              <i data-lucide="copy" class="w-3.5 h-3.5"></i> 复制报告
            </button>
          </div>
          <div class="grid grid-cols-3 gap-2 relative z-10">
            <button id="stocktake-save-draft-btn" type="button" data-action="stocktake-save-draft" ${stats.counted === 0 ? 'disabled' : ''} class="btn-tap glass-chip py-2.5 rounded-full text-[13px] font-semibold inline-flex items-center justify-center gap-1" style="color: var(--accent-deep);">
              <i data-lucide="bookmark" class="w-3.5 h-3.5"></i> 暂存
            </button>
            <button id="stocktake-submit-btn" type="button" data-action="stocktake-submit" ${stats.counted === 0 ? 'disabled' : ''} class="btn-tap glass-pill-btn col-span-2 py-2.5 rounded-full text-[13.5px] font-bold text-white stocktake-submit-btn">${stats.diffCount > 0 ? `提交盘点（更新 ${stats.diffCount} 项）` : '完成盘点'}</button>
          </div>
        </div>
      `;

      const listHtml = buildStocktakeListHtml();
      container.innerHTML = summaryCard + `<div id="stocktake-list-container" class="space-y-3">${listHtml}</div>`;
    }

    function buildStocktakeListHtml() {
      if (!__stocktakeState) return '';
      const viewFilter = __stocktakeState.filter || 'all';
      const q = String(__stocktakeState.query || '').trim().toLowerCase();
      const itemMap = new Map(state.inventory.map(i => [i.id, i]));
      const allIds = Array.isArray(__stocktakeState.allIds) ? __stocktakeState.allIds : __stocktakeState.ids;
      const baseIds = q ? allIds : getStocktakeScopedIds();
      const visibleItems = baseIds
        .map(id => itemMap.get(id))
        .filter(Boolean)
        .filter(item => {
          if (q && ![item.name, item.category, item.unit].some(v => String(v || '').toLowerCase().includes(q))) {
            return false;
          }
          const raw = __stocktakeState.counts[item.id];
          const hasCount = raw !== undefined && raw !== null && String(raw).trim() !== '' && Number.isFinite(Number(raw));
          if (viewFilter === 'pending') return !hasCount;
          if (viewFilter === 'diff') {
            if (!hasCount) return false;
            return roundStockQty(Number(raw) - Number(__stocktakeState.bookMap[item.id] ?? 0)) !== 0;
          }
          return true;
        });

      if (visibleItems.length === 0) {
        const emptyMsg = q ? '没有找到匹配的盘点原料，换个关键词试试。' : '当前筛选下没有需要显示的盘点项。';
        return `<div class="card glass p-7 text-center text-sm" style="color: var(--muted);">${emptyMsg}</div>`;
      }
      return visibleItems.map(item => {
        const book = Number(__stocktakeState.bookMap[item.id] ?? 0);
        const raw = __stocktakeState.counts[item.id] ?? '';
        const badge = formatStocktakeDiffBadge(raw, book);
        return `
          <article class="card glass p-3.5 flex items-center justify-between gap-2.5 stocktake-row" data-stocktake-card="${escapeHtml(item.id)}">
            <div class="min-w-0 flex-1 relative z-10">
              <div class="flex items-center gap-1.5 flex-wrap">
                <h3 class="text-[14.5px] font-bold truncate">${escapeHtml(item.name)}</h3>
                <span class="glass-chip text-[10.5px] px-2 py-0.5 rounded-full" style="color: var(--muted);">${escapeHtml(item.category)}</span>
              </div>
              <div class="flex items-center gap-2 mt-1 flex-wrap">
                <span class="text-[12px]" style="color: var(--muted);">账面 ${escapeHtml(book)} ${escapeHtml(item.unit)}</span>
                <span data-stocktake-badge="${escapeHtml(item.id)}" class="status-badge ${badge.cls} text-[10.5px] px-2 py-0.5 font-semibold">${escapeHtml(badge.text)}</span>
              </div>
            </div>
            <div class="flex items-center gap-1.5 shrink-0 relative z-10">
              <button type="button" data-action="stocktake-match-book" data-id="${escapeHtml(item.id)}" title="按账面确认" class="btn-tap glass-chip h-9 px-2.5 rounded-xl text-[12px] font-semibold" style="color: var(--accent-deep);">= 账面</button>
              <input type="number" min="0" step="any" inputmode="decimal" data-stocktake-input="${escapeHtml(item.id)}" value="${escapeHtml(raw)}" placeholder="实盘" class="glass-input stocktake-input ${getStocktakeInputDiffClass(raw, book)} text-center font-bold rounded-xl" style="width: 72px; height: 36px; padding: 0 8px; font-size: 14px;" />
            </div>
          </article>
        `;
      }).join('');
    }

    function updateStocktakeListDOM() {
      const listEl = document.getElementById('stocktake-list-container');
      if (!listEl) return;
      listEl.innerHTML = buildStocktakeListHtml();
      const clearBtn = document.getElementById('stocktake-search-clear');
      if (clearBtn) {
        const hasQuery = Boolean(__stocktakeState && String(__stocktakeState.query || '').trim());
        clearBtn.classList.toggle('hidden', !hasQuery);
      }
    }

    function renderInventory() {
      const container = document.getElementById('view-inventory');
      if (state.inventory.length === 0) {
        if (typeof exitBatchMode === 'function') exitBatchMode(false);
        __stocktakeState = null;
        syncStocktakeChrome(false);
        container.innerHTML = `<div class="card glass p-7 text-center text-sm" style="color: var(--muted);">仓库是空的，点击右上角「新原料」入库第一项。</div>`;
        return;
      }

      if (__stocktakeState) {
        syncStocktakeChrome(true);
        renderInventoryStocktake(container);
        return;
      }

      syncStocktakeChrome(false);

      const lowCount = state.inventory.filter(i => Number(i.qty) <= Number(i.minQty)).length;
      const q = searchQuery.trim().toLowerCase();
      const cat = filters.inventory;
      const filteredInv = state.inventory.filter(item => {
        if (!q) {
          const isLow = Number(item.qty) <= Number(item.minQty);
          return cat === '全部' || (cat === '仅看缺货' ? isLow : item.category === cat);
        }
        return [item.name, item.category, item.unit].some(v => String(v || '').toLowerCase().includes(q));
      });

      const scopeText = cat === '全部' && !q
        ? `开始盘点（${filteredInv.length} 种）`
        : `盘点当前筛选（${filteredInv.length} 种）`;

      const summaryHtml = `
        <div class="grid grid-cols-2 gap-3 stocktake-span-full">
          <div class="card glass p-4 text-center">
            <p class="text-[12px] font-medium" style="color: var(--muted);">原料总种类</p>
            <p class="text-[24px] font-bold tracking-tight mt-0.5">${state.inventory.length} <span class="text-[12px] font-medium" style="color: var(--muted);">种</span></p>
          </div>
          <div class="card glass p-4 text-center">
            <p class="text-[12px] font-medium" style="color: var(--muted);">库存偏低</p>
            <p class="text-[24px] font-bold tracking-tight mt-0.5 ${lowCount > 0 ? 'num-danger' : 'num-ok'}">${lowCount} <span class="text-[12px] font-medium" style="color: var(--muted);">项</span></p>
          </div>
          <div class="col-span-2 grid grid-cols-2 gap-2.5">
            <button type="button" data-action="start-stocktake" class="btn-tap card glass px-3 py-2.5 flex items-center justify-center gap-1.5 text-[13px] font-semibold" style="color: var(--accent-deep);">
              <i data-lucide="clipboard-check" class="w-4 h-4"></i>
              <span>${escapeHtml(scopeText)}</span>
            </button>
            <button type="button" data-action="open-stocktake-history" class="btn-tap card glass px-3 py-2.5 flex items-center justify-center gap-1.5 text-[13px] font-semibold" style="color: var(--muted);">
              <i data-lucide="history" class="w-4 h-4"></i>
              <span>盘点记录${getStocktakeLogs().length > 0 ? `（${getStocktakeLogs().length}）` : ''}</span>
            </button>
          </div>
          ${(() => {
            const catList = typeof getMaterialCatalog === 'function' ? getMaterialCatalog() : [];
            const signed = typeof isCloudSignedIn === 'function' && isCloudSignedIn();
            if (catList.length === 0 && !signed) return '';
            const label = catList.length > 0
              ? `一键批量导入总部物料（${catList.length} 项）`
              : '同步并批量导入总部物料';
            return `
              <button type="button" data-action="batch-import-material-catalog" class="col-span-2 btn-tap card glass px-3 py-2.5 flex items-center justify-center gap-1.5 text-[13px] font-semibold" style="color: var(--accent-deep);">
                <i data-lucide="package-plus" class="w-4 h-4"></i>
                <span>${escapeHtml(label)}</span>
              </button>
            `;
          })()}
          ${(() => {
            const draft = loadStocktakeDraft();
            if (!draft) return '';
            const dc = countStocktakeDraftEntries(draft);
            const scope = draft.selectedCategory && draft.selectedCategory !== '全部' ? draft.selectedCategory : '全部原料';
            return `
              <div class="col-span-2 card glass px-3.5 py-2.5 flex items-center justify-between gap-2">
                <div class="min-w-0">
                  <p class="text-[12.5px] font-bold truncate" style="color: var(--accent-deep);">有未完成的盘点暂存</p>
                  <p class="text-[11px] truncate" style="color: var(--muted);">${escapeHtml(scope)} · 已核对 ${dc} 项 · ${escapeHtml(draft.savedAt || '')}（以暂存时账面为基准）</p>
                </div>
                <div class="flex items-center gap-1.5 shrink-0">
                  <button type="button" data-action="resume-stocktake-draft" class="btn-tap glass-pill-btn px-3 py-1.5 rounded-full text-[12px] font-bold text-white">继续</button>
                  <button type="button" data-action="discard-stocktake-draft" class="btn-tap glass-chip px-2.5 py-1.5 rounded-full text-[12px] font-semibold" style="color: var(--muted);">丢弃</button>
                </div>
              </div>
            `;
          })()}
        </div>
      `;

      const batchOn = typeof isBatchActiveFor === 'function' && isBatchActiveFor('inventory');
      const visibleIds = filteredInv.map(i => i.id);
      const batchHeaderHtml = typeof renderBatchHeaderHtml === 'function' ? renderBatchHeaderHtml('inventory', visibleIds) : '';

      const listHtml = filteredInv.length === 0
        ? `<div class="card glass p-7 text-center text-sm" style="color: var(--muted);">没有找到匹配的原料，换个关键词或筛选试试。</div>`
        : filteredInv.map(item => {
        const isLow = Number(item.qty) <= Number(item.minQty);
        if (batchOn) {
          const isSelected = typeof isBatchItemSelected === 'function' && isBatchItemSelected('inventory', item.id);
          return `
            <article class="card glass batch-card${isSelected ? ' is-selected' : ''} p-4 flex items-center gap-3" data-action="batch-toggle-item" data-id="${escapeHtml(item.id)}">
              ${renderBatchCheckHtml('inventory', item.id)}
              <div class="min-w-0 flex-1 relative z-10">
                <div class="flex items-center gap-1.5 flex-wrap">
                  <h3 class="text-[15px] font-bold truncate">${escapeHtml(item.name)}</h3>
                  <span class="glass-chip text-[11px] px-2 py-0.5 rounded-full font-medium" style="color: var(--muted);">${escapeHtml(item.category)}</span>
                  ${isLow ? `<span class="status-badge status-danger text-[11px] px-2 py-0.5 font-semibold">需补货</span>` : ''}
                </div>
                <p class="text-[12px] mt-1" style="color: var(--muted);">当前库存：${escapeHtml(item.qty)} ${escapeHtml(item.unit)} · 警戒值：≤ ${escapeHtml(item.minQty)} ${escapeHtml(item.unit)}</p>
              </div>
            </article>
          `;
        }
        return `
          <article class="card glass p-4 flex items-center justify-between gap-3" data-batch-tab="inventory" data-batch-item="${escapeHtml(item.id)}">
            <div class="min-w-0 flex-1 relative z-10">
              <div class="flex items-center gap-1.5 flex-wrap">
                <h3 class="text-[15px] font-bold truncate">${escapeHtml(item.name)}</h3>
                <span class="glass-chip text-[11px] px-2 py-0.5 rounded-full font-medium" style="color: var(--muted);">${escapeHtml(item.category)}</span>
                ${isLow ? `<span class="status-badge status-danger text-[11px] px-2 py-0.5 font-semibold">需补货</span>` : ''}
              </div>
              <div class="flex items-center gap-2 mt-1.5 flex-wrap">
                <p class="text-[12px]" style="color: var(--muted);">警戒值：≤ ${escapeHtml(item.minQty)} ${escapeHtml(item.unit)}</p>
                <button type="button" data-action="edit-inventory" data-id="${escapeHtml(item.id)}" class="btn-tap inline-flex items-center gap-1 text-[11px] font-semibold px-2 py-0.5 rounded-full glass-chip" style="color: var(--accent-deep);">
                  <i data-lucide="pencil" class="w-3 h-3"></i> 编辑
                </button>
              </div>
            </div>
            <div class="flex items-center gap-1.5 shrink-0 relative z-10">
              <button type="button" data-action="dec-stock" data-id="${escapeHtml(item.id)}" class="btn-tap glass-chip w-9 h-9 rounded-full flex items-center justify-center font-bold text-[16px]">−</button>
              <button type="button" data-action="edit-stock-qty" data-id="${escapeHtml(item.id)}" aria-label="点击自定义输入${escapeHtml(item.name)}库存数量" class="btn-tap min-w-[54px] px-1.5 py-1 rounded-xl text-center" style="background: transparent; border: none;">
                <span class="text-[16px] font-bold ${isLow ? 'num-danger' : ''}">${escapeHtml(item.qty)}</span>
                <span class="text-[11px]" style="color: var(--muted);">${escapeHtml(item.unit)}</span>
              </button>
              <button type="button" data-action="inc-stock" data-id="${escapeHtml(item.id)}" class="btn-tap glass-pill-btn w-9 h-9 rounded-full flex items-center justify-center text-white font-bold text-[16px]">+</button>
            </div>
          </article>
        `;
      }).join('');

      container.innerHTML = batchOn ? (batchHeaderHtml + listHtml) : (summaryHtml + batchHeaderHtml + listHtml);
    }


    function renderInventoryCategoriesList() {
      const listEl = document.getElementById('inv-cat-list');
      if (!listEl) return;
      const cats = getInventoryCategories();
      listEl.innerHTML = renderDraggableCategoryList({
        categories: cats,
        indexAttr: 'data-inv-cat-index',
        inputAttr: 'data-inv-cat-input',
        renameAction: 'rename-inv-cat',
        deleteAction: 'delete-inv-cat'
      });
      if (window.lucide && typeof window.lucide.createIcons === 'function') {
        window.lucide.createIcons();
      }
    }

    function openInventorySettingsModal() {
      const modal = document.getElementById('modal');
      const title = document.getElementById('modal-title');
      const form = document.getElementById('modal-form');

      form.dataset.mode = 'inventory-settings';
      delete form.dataset.editId;
      title.textContent = '仓库设置 · 原料分类';
      form.innerHTML = `
        <p class="text-[12.5px] leading-relaxed" style="color: var(--muted);">按住卡片或左侧手柄上下拖动可调整顺序；默认和自定义分类都可改名，改名后已有原料会自动同步。</p>
        <div class="flex gap-2">
          <input id="new-inv-cat-input" type="text" placeholder="输入新原料分类（如 鲜果类）" class="glass-input flex-1 min-w-0 px-3 py-2.5 rounded-xl text-[13.5px]" />
          <button type="button" data-action="add-inv-cat" class="btn-tap glass-pill-btn px-3.5 py-2.5 rounded-xl text-[13px] font-semibold text-white shrink-0">+ 添加</button>
        </div>
        <div id="inv-cat-list" class="space-y-2"></div>
        <button type="submit" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13.5px] font-semibold">完成</button>
      `;

      renderInventoryCategoriesList();
      showModal();
      if (window.lucide && typeof window.lucide.createIcons === 'function') {
        window.lucide.createIcons();
      }
    }

    let __confirmCloseTimer = null;
    let __confirmCallback = null;


    function openInventoryModal(item) {
      const isEdit = Boolean(item);
      const modal = document.getElementById('modal');
      const title = document.getElementById('modal-title');
      const form = document.getElementById('modal-form');
      const cats = [...getInventoryCategories()];
      if (isEdit && item.category && !cats.includes(item.category)) {
        cats.unshift(item.category);
      }

      form.dataset.mode = isEdit ? 'edit-inventory' : 'create';
      if (isEdit) {
        form.dataset.editId = item.id;
      } else {
        delete form.dataset.editId;
      }

      title.textContent = isEdit ? '编辑原料' : '原料入库';
      const catalogCount = typeof getMaterialCatalog === 'function' ? getMaterialCatalog().length : 0;
      const canPickCatalog = !isEdit && catalogCount > 0;
      const canSyncCatalog = !isEdit && catalogCount === 0 && typeof isCloudSignedIn === 'function' && isCloudSignedIn();
      form.innerHTML = `
        ${canPickCatalog ? `<button type="button" data-action="open-pick-material-catalog" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13px] font-semibold inline-flex items-center justify-center gap-1.5" style="color: var(--accent-deep);"><i data-lucide="package-search" class="w-4 h-4"></i> 从总部物料库获取参数</button>` : ''}
        ${canSyncCatalog ? `<button type="button" data-action="sync-material-catalog" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[12.5px] font-medium inline-flex items-center justify-center gap-1.5" style="color: var(--muted);"><i data-lucide="refresh-cw" class="w-3.5 h-3.5"></i> 暂无本地总部物料 · 点击同步</button>` : ''}
        <div>
          <label class="field-label">原料名称 *</label>
          <input name="name" required value="${isEdit ? escapeHtml(item.name) : ''}" placeholder="例如：茉莉花茶叶" class="glass-input w-full" />
        </div>
        <div class="grid grid-cols-2 gap-3">
          <div>
            <label class="field-label">分类</label>
            ${renderSelectShell({
              name: 'category',
              selected: isEdit ? item.category : (cats[0] || ''),
              options: cats
            })}
          </div>
          <div>
            <label class="field-label">单位</label>
            <input name="unit" required value="${isEdit ? escapeHtml(item.unit) : '袋'}" placeholder="盒/袋/瓶/个" class="glass-input w-full" />
          </div>
        </div>
        <div class="grid grid-cols-2 gap-3">
          <div>
            <label class="field-label">当前数量 *</label>
            <input name="qty" type="number" min="0" step="1" required value="${isEdit ? escapeHtml(item.qty) : '10'}" class="glass-input w-full" />
          </div>
          <div>
            <label class="field-label">缺货警戒值</label>
            <input name="minQty" type="number" min="0" step="1" required value="${isEdit ? escapeHtml(item.minQty) : '3'}" class="glass-input w-full" />
          </div>
        </div>
        <div class="${isEdit ? 'grid grid-cols-3 gap-2.5 pt-1' : ''}">
          ${isEdit ? `<button type="button" data-action="delete-inventory-modal" data-id="${escapeHtml(item.id)}" class="btn-tap btn-danger-soft py-3 rounded-full text-[13.5px] font-semibold">删除原料</button>` : ''}
          <button type="submit" class="btn-tap glass-pill-btn ${isEdit ? 'col-span-2' : 'w-full'} py-3 rounded-full text-[14px] font-bold text-white">${isEdit ? '保存修改' : '保存原料'}</button>
        </div>
      `;
      showModal();
      if (window.lucide && typeof window.lucide.createIcons === 'function') {
        window.lucide.createIcons();
      }
    }

    function openEditInventoryModal(id) {
      const item = state.inventory.find(i => i.id === id);
      if (item) openInventoryModal(item);
    }

    function openStocktakeHistoryModal() {
      const title = document.getElementById('modal-title');
      const form = document.getElementById('modal-form');
      if (!title || !form) return;

      const logs = getStocktakeLogs();
      form.dataset.mode = 'stocktake-history';
      delete form.dataset.editId;
      title.textContent = '盘点记录';

      const listHtml = logs.map(rec => {
            const diffs = Array.isArray(rec.diffs) ? rec.diffs : [];
            const detailHtml = diffs.length === 0
              ? `<div class="recipe-ingredients-box text-[12.5px] rounded-xl p-2.5" style="color: var(--muted);">所有已核对原料均账实相符。</div>`
              : `<div class="recipe-ingredients-box rounded-xl p-2.5 space-y-1.5">${diffs.map(d => {
                  const sign = d.diffQty > 0 ? `+${d.diffQty}` : String(d.diffQty);
                  const cls = d.diffQty > 0 ? 'num-ok' : 'num-danger';
                  return `<div class="flex items-center justify-between gap-2 text-[12.5px]">
                    <span class="font-semibold truncate">${escapeHtml(d.name)}</span>
                    <span class="shrink-0" style="color: var(--muted);">${escapeHtml(d.bookQty)} → ${escapeHtml(d.actualQty)}${escapeHtml(d.unit)} <strong class="${cls}">${escapeHtml(sign)}</strong></span>
                  </div>`;
                }).join('')}</div>`;
            const summaryText = rec.diffCount === 0
              ? `<span class="num-ok font-semibold">账实相符</span>`
              : `<span class="num-danger font-semibold">盘盈 ${rec.gainCount} · 盘亏 ${rec.lossCount}</span>`;
            return `
              <div class="variant-editor-card space-y-2">
                <div class="flex items-start justify-between gap-2">
                  <div class="min-w-0">
                    <div class="flex items-center gap-1.5 flex-wrap">
                      <span class="text-[13.5px] font-bold">${escapeHtml(rec.savedAt || '')}</span>
                      <span class="glass-chip text-[10.5px] px-2 py-0.5 rounded-full" style="color: var(--muted);">${escapeHtml(rec.scopeLabel || '全部原料')}</span>
                    </div>
                    <p class="text-[12px] mt-1" style="color: var(--muted);">已核对 ${rec.counted}/${rec.total} 项 · ${summaryText}</p>
                  </div>
                  <button type="button" data-action="toggle-st-preview" data-id="${escapeHtml(rec.id)}" class="btn-tap glass-chip px-2.5 py-1 rounded-full text-[11.5px] font-semibold shrink-0" style="color: var(--muted);">查看</button>
                </div>
                <div id="st-preview-${escapeHtml(rec.id)}" class="hidden pt-2 border-t space-y-2" style="border-color: var(--divider);">
                  ${detailHtml}
                  <div class="flex items-center justify-between gap-2 pt-1">
                    <button type="button" data-action="copy-st-report" data-id="${escapeHtml(rec.id)}" class="btn-tap glass-chip inline-flex items-center gap-1 px-3 py-1.5 rounded-full text-[12px] font-semibold" style="color: var(--accent-deep);">
                      <i data-lucide="copy" class="w-3.5 h-3.5"></i> 复制报告
                    </button>
                    <button type="button" data-action="delete-st-log" data-id="${escapeHtml(rec.id)}" class="btn-tap btn-danger-soft inline-flex items-center gap-1 px-3 py-1.5 rounded-full text-[12px] font-semibold">
                      <i data-lucide="trash-2" class="w-3.5 h-3.5"></i> 删除
                    </button>
                  </div>
                </div>
              </div>
            `;
          }).join('');

      form.innerHTML = renderHistoryModalBody({
        sectionMeta: logs.length > 0 ? `共 ${logs.length} 条记录（最多保留最近 30 条）` : '',
        emptyText: '暂无盘点记录，提交仓库盘点后会自动保存（最多保留最近 30 条）。',
        itemsHtml: listHtml
      });

      showModal();
      if (window.lucide && typeof window.lucide.createIcons === 'function') {
        window.lucide.createIcons();
      }
    }

