/**
 * ui.js — 通用 UI 工具、主题切换、Toast 与弹窗控制
 */

function escapeHtml(str) {
      return String(str ?? '')
        .replace(/&/g, '&amp;')
        .replace(/</g, '&lt;')
        .replace(/>/g, '&gt;')
        .replace(/"/g, '&quot;')
        .replace(/'/g, '&#39;');
    }

    function renderSelectShell({ id = '', name = '', options = [], selected = '', compact = false } = {}) {
      const safeSelected = String(selected ?? '');
      const match = options.find(opt => {
        const val = typeof opt === 'object' ? String(opt.value) : String(opt);
        return val === safeSelected;
      }) || options[0];
      const currentLabel = match
        ? (typeof match === 'object' ? match.label : match)
        : '';
      const optsHtml = options.map(opt => {
        const val = typeof opt === 'object' ? String(opt.value) : String(opt);
        const label = typeof opt === 'object' ? opt.label : opt;
        return `<option value="${escapeHtml(val)}"${val === safeSelected ? ' selected' : ''}>${escapeHtml(label)}</option>`;
      }).join('');
      const idAttr = id ? ` id="${escapeHtml(id)}"` : '';
      const nameAttr = name ? ` name="${escapeHtml(name)}"` : '';
      return `<div class="glass-input select-shell${compact ? ' is-compact' : ''}"><span class="select-shell-label">${escapeHtml(currentLabel)}</span><svg class="select-shell-chevron" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m6 9 6 6 6-6"/></svg><select${idAttr}${nameAttr}>${optsHtml}</select></div>`;
    }

    document.addEventListener('change', (e) => {
      const sel = e.target;
      if (sel && sel.tagName === 'SELECT' && sel.parentElement && sel.parentElement.classList.contains('select-shell')) {
        const labelEl = sel.parentElement.querySelector('.select-shell-label');
        const chosen = sel.options[sel.selectedIndex];
        if (labelEl && chosen) {
          labelEl.textContent = chosen.textContent;
        }
      }
    });

    let draftAvatar = '';

    function sanitizeAvatarUrl(src) {
      const val = String(src || '').trim();
      return /^data:image\/(?:png|jpe?g|webp|gif);base64,[A-Za-z0-9+/=]+$/.test(val) ? val : '';
    }

    function renderAvatarContent(acc) {
      const safeAvatar = sanitizeAvatarUrl(acc && acc.avatar);
      if (safeAvatar) {
        return `<img src="${safeAvatar}" alt="头像" class="w-full h-full object-cover" />`;
      }
      return escapeHtml(((acc && acc.userName) || '茶').slice(0, 1));
    }

    function showToast(msg, isPriority = false) {
      if (!isPriority && Date.now() < (window.__saveErrorLockUntil || 0)) {
        return;
      }
      const el = document.getElementById('toast');
      if (!el) return;
      el.textContent = msg;
      // isPriority 在现有调用中均为错误/冲突提示，与 iOS 红底错误 toast 对齐
      el.classList.toggle('is-error', Boolean(isPriority));
      el.classList.remove('hidden');
      // 重启动画
      el.classList.remove('toast-anim');
      void el.offsetWidth;
      el.classList.add('toast-anim');
      clearTimeout(window.__toastTimer);
      window.__toastTimer = setTimeout(() => {
        el.classList.add('hidden');
        el.classList.remove('is-error');
      }, 2600);
    }

    function renderEmptyState(icon, title, desc) {
      const text = String(desc || '').replace(/「(新配方|新原料|记效期|新备料)」/g, '「+」');
      return `<div class="empty-state"><div class="empty-state-icon"><i data-lucide="${escapeHtml(icon || 'inbox')}"></i></div><p class="empty-state-title">${escapeHtml(title || '')}</p>${text ? `<p class="empty-state-desc">${escapeHtml(text)}</p>` : ''}</div>`;
    }

    

    function renderFilterBar() {
      const bar = document.getElementById('filter-bar');
      const searchInput = document.getElementById('search-input');
      const clearBtn = document.getElementById('search-clear');

      if (activeTab === 'recipes') {
        searchInput.placeholder = '搜索饮品、原料或步骤...';
      } else if (activeTab === 'inventory') {
        searchInput.placeholder = '搜索原料名或分类...';
      } else if (activeTab === 'kb') {
        searchInput.placeholder = '搜索备料名称或步骤...';
      } else {
        searchInput.placeholder = '搜索批次名、保存方式或备注...';
      }
      if (searchInput.value !== searchQuery) searchInput.value = searchQuery;
      clearBtn.classList.toggle('hidden', !searchQuery);

      const hiddenRecipeCats = new Set(['全部', '收藏', '仅看收藏', '上新', '饮品上新']);
      const mergeUsedCategories = (prefix, configured, items, hiddenSet) => {
        const used = new Set(
          (Array.isArray(items) ? items : [])
            .map(it => String((it && it.category) || '').trim())
            .filter(Boolean)
        );
        const list = [...prefix];
        const seen = new Set(list);
        (Array.isArray(configured) ? configured : []).forEach(raw => {
          const cat = String(raw || '').trim();
          if (!cat || (hiddenSet && hiddenSet.has(cat)) || !used.has(cat) || seen.has(cat)) return;
          list.push(cat);
          seen.add(cat);
        });
        // 兜底：若条目实际带有未登记在分类设置中的分类，也显示在分类栏避免被隐藏
        (Array.isArray(items) ? items : []).forEach(it => {
          const cat = String((it && it.category) || '').trim();
          if (!cat || (hiddenSet && hiddenSet.has(cat)) || seen.has(cat)) return;
          list.push(cat);
          seen.add(cat);
        });
        return list;
      };
      let options;
      if (activeTab === 'recipes') {
        const todayStr = offsetDate(0);
        const hasFav = state.recipes.some(r => Boolean(r.favorite));
        const hasNew = state.recipes.some(r => isRecipeNew(r, todayStr));
        const prefix = [
          '全部',
          ...(hasFav ? ['收藏'] : []),
          ...(hasNew ? ['上新'] : [])
        ];
        options = mergeUsedCategories(prefix, getRecipeCategories(), state.recipes, hiddenRecipeCats);
      } else if (activeTab === 'inventory') {
        const hasLowStock = state.inventory.some(item => Number(item.qty) <= Number(item.minQty));
        const prefix = [
          '全部',
          ...(hasLowStock ? ['仅看缺货'] : [])
        ];
        options = mergeUsedCategories(prefix, getInventoryCategories(), state.inventory, null);
      } else if (activeTab === 'kb') {
        options = mergeUsedCategories(['全部'], getPrepCategories(), getSopDocs(), null);
      } else {
        options = FILTER_OPTIONS[activeTab] || ['全部'];
      }
      let current = filters[activeTab] || '全部';
      if (current !== '全部' && !options.includes(current)) {
        current = '全部';
        filters[activeTab] = '全部';
      }
      bar.innerHTML = renderFilterPills({ options, active: current });
    }

    

    function updateBadgesAndHeader() {
      const warnMins = getWarnMinutes();
      const lowStockCount = state.inventory.filter(item => Number(item.qty) <= Number(item.minQty)).length;
      const alertExpiryCount = state.batches.filter(b => {
        const info = getExpiryInfo(b, warnMins);
        return info.status === 'expired' || info.status === 'soon';
      }).length;

      const invBadge = document.getElementById('badge-inventory');
      if (lowStockCount > 0) {
        invBadge.textContent = lowStockCount > 99 ? '99+' : lowStockCount;
        invBadge.classList.remove('hidden');
      } else {
        invBadge.classList.add('hidden');
      }

      const expBadge = document.getElementById('badge-expiry');
      if (alertExpiryCount > 0) {
        expBadge.textContent = alertExpiryCount > 99 ? '99+' : alertExpiryCount;
        expBadge.classList.remove('hidden');
      } else {
        expBadge.classList.add('hidden');
      }

      const addBtn = document.getElementById('add-btn');
      const addBtnText = document.getElementById('add-btn-text');
      const addBtnIcon = addBtn ? addBtn.querySelector('i') : null;
      const kbEntryBtn = document.getElementById('kb-entry-btn');

      if (kbEntryBtn) kbEntryBtn.classList.toggle('hidden', activeTab !== 'recipes');

      // 获取总部物料：仓库页右上角 + 号（新原料）旁；只读不显示，无总部物料且未登录时隐藏
      const importCatalogBtn = document.getElementById('import-catalog-btn');
      if (importCatalogBtn) {
        const catalogCount = typeof getMaterialCatalog === 'function' ? getMaterialCatalog().length : 0;
        const signedIn = typeof isCloudSignedIn === 'function' && isCloudSignedIn();
        const readOnly = typeof isCloudReadOnly === 'function' && isCloudReadOnly();
        const showImport = activeTab === 'inventory' && !readOnly && (catalogCount > 0 || signedIn);
        importCatalogBtn.classList.toggle('hidden', !showImport);
        if (showImport) {
          const label = catalogCount > 0 ? `获取总部物料（本地已有 ${catalogCount} 项）` : '获取总部物料';
          importCatalogBtn.setAttribute('aria-label', label);
          importCatalogBtn.setAttribute('title', label);
        }
      }

      if (addBtn && addBtnText) {
        const syncAddBtnName = () => {
          addBtn.setAttribute('aria-label', addBtnText.textContent);
          addBtn.setAttribute('title', addBtnText.textContent);
        };
        if (activeTab === 'recipes') {
          addBtnText.textContent = '新配方';
          addBtn.classList.remove('hidden');
          if (addBtnIcon) addBtnIcon.setAttribute('data-lucide', 'plus');
        } else if (activeTab === 'inventory') {
          addBtnText.textContent = '新原料';
          addBtn.classList.remove('hidden');
          if (addBtnIcon) addBtnIcon.setAttribute('data-lucide', 'plus');
        } else if (activeTab === 'expiry') {
          addBtnText.textContent = '记效期';
          addBtn.classList.remove('hidden');
          if (addBtnIcon) addBtnIcon.setAttribute('data-lucide', 'plus');
        } else if (activeTab === 'kb') {
          addBtnText.textContent = '新备料';
          addBtn.classList.remove('hidden');
          if (addBtnIcon) addBtnIcon.setAttribute('data-lucide', 'plus');
        } else {
          addBtn.classList.add('hidden');
        }
        syncAddBtnName();
      }

      document.querySelectorAll('.tab-btn').forEach(btn => {
        btn.classList.toggle('is-active', btn.dataset.tab === activeTab);
      });

      const navWrap = document.getElementById('bottom-nav-wrap');
      if (navWrap) {
        navWrap.classList.toggle('is-ai-mode', activeTab === 'ai');
      }
      const backIcon = document.getElementById('ai-back-icon');
      if (backIcon) {
        const iconMap = {
          recipes: 'book-open',
          inventory: 'package',
          expiry: 'calendar-clock',
          profile: 'user-round',
          kb: 'chef-hat'
        };
        backIcon.setAttribute('data-lucide', iconMap[lastMainTab] || 'book-open');
      }
    }


    function openConfirmDialog({ title = '确认操作', message = '确定要继续吗？', confirmText = '确认', cancelText = '取消', extraText = '', icon = 'alert-triangle', danger = true, input = null, onConfirm = null, onExtra = null } = {}) {
      const modal = document.getElementById('confirm-modal');
      if (!modal) {
        if (typeof onConfirm === 'function') onConfirm(input ? String(input.value || '') : undefined);
        return;
      }
      const titleEl = document.getElementById('confirm-title');
      const msgEl = document.getElementById('confirm-message');
      const okBtn = document.getElementById('confirm-ok-btn');
      const cancelBtn = document.getElementById('confirm-cancel-btn');
      const iconEl = document.getElementById('confirm-icon');
      const inputWrap = document.getElementById('confirm-input-wrap');
      const inputEl = document.getElementById('confirm-input');
      const inputHint = document.getElementById('confirm-input-hint');
      if (titleEl) titleEl.textContent = title;
      if (msgEl) msgEl.textContent = message;
      if (okBtn) {
        okBtn.textContent = confirmText;
        okBtn.classList.toggle('confirm-danger-btn', Boolean(danger));
        okBtn.classList.toggle('glass-pill-btn', !danger);
      }
      if (cancelBtn) cancelBtn.textContent = cancelText;
      const extraBtn = document.getElementById('confirm-extra-btn');
      if (extraBtn) {
        extraBtn.textContent = extraText || '';
        extraBtn.classList.toggle('hidden', !extraText);
      }
      window.__confirmExtraCallback = extraText && typeof onExtra === 'function' ? onExtra : null;
      if (iconEl) iconEl.setAttribute('data-lucide', icon);

      if (inputWrap && inputEl) {
        if (input && typeof input === 'object') {
          inputWrap.classList.remove('hidden');
          inputEl.value = String(input.value || '');
          inputEl.placeholder = String(input.placeholder || '');
          if (input.maxLength) inputEl.maxLength = Number(input.maxLength) || 40;
          if (inputHint) {
            const h = String(input.hint || '').trim();
            inputHint.textContent = h;
            inputHint.classList.toggle('hidden', !h);
          }
        } else {
          inputWrap.classList.add('hidden');
          inputEl.value = '';
          inputEl.placeholder = '';
          if (inputHint) {
            inputHint.textContent = '';
            inputHint.classList.add('hidden');
          }
        }
      }

      __confirmCallback = typeof onConfirm === 'function' ? onConfirm : null;
      clearTimeout(__confirmCloseTimer);
      modal.classList.remove('hidden', 'is-closing');
      void modal.offsetWidth;
      modal.classList.add('is-open');
      if (input && inputEl) {
        setTimeout(() => {
          inputEl.focus();
          inputEl.select();
        }, 60);
      }
      if (window.lucide && typeof window.lucide.createIcons === 'function') {
        window.lucide.createIcons();
      }
    }

    function closeConfirmDialog() {
      const modal = document.getElementById('confirm-modal');
      if (!modal || modal.classList.contains('hidden')) return;
      __confirmCallback = null;
      const okBtn = document.getElementById('confirm-ok-btn');
      if (okBtn) {
        okBtn.classList.add('confirm-danger-btn');
        okBtn.classList.remove('glass-pill-btn');
      }
      const inputWrap = document.getElementById('confirm-input-wrap');
      const inputEl = document.getElementById('confirm-input');
      const inputHint = document.getElementById('confirm-input-hint');
      if (inputWrap) inputWrap.classList.add('hidden');
      if (inputEl) inputEl.value = '';
      if (inputHint) {
        inputHint.textContent = '';
        inputHint.classList.add('hidden');
      }
      clearTimeout(__confirmCloseTimer);
      modal.classList.remove('is-open');
      modal.classList.add('is-closing');
      const prefersReduced = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
      __confirmCloseTimer = setTimeout(() => {
        modal.classList.add('hidden');
        modal.classList.remove('is-closing');
      }, prefersReduced ? 0 : 170);
    }


    const __systemDarkQuery = window.matchMedia ? window.matchMedia('(prefers-color-scheme: dark)') : null;

    function hexToRgb(hex) {
      const m = /^#([0-9a-fA-F]{6})$/.exec(String(hex || '').trim());
      if (!m) return null;
      const num = parseInt(m[1], 16);
      return {
        r: (num >> 16) & 255,
        g: (num >> 8) & 255,
        b: num & 255
      };
    }

    function rgbToHex(r, g, b) {
      const clamp = (v) => Math.max(0, Math.min(255, Math.round(v)));
      return '#' + [r, g, b].map(v => clamp(v).toString(16).padStart(2, '0')).join('').toUpperCase();
    }

    function getHexLuminance(hex) {
      const rgb = hexToRgb(hex);
      if (!rgb) return 0;
      const toLinear = (c) => {
        const s = c / 255;
        return s <= 0.03928 ? s / 12.92 : Math.pow((s + 0.055) / 1.055, 2.4);
      };
      return 0.2126 * toLinear(rgb.r) + 0.7152 * toLinear(rgb.g) + 0.0722 * toLinear(rgb.b);
    }

    function getReadableAccentInk(hex) {
      return getHexLuminance(hex) > 0.48 ? '#1E1713' : '#FFFFFF';
    }

    function adjustHexBrightness(hex, factor) {
      const rgb = hexToRgb(hex);
      if (!rgb) return '';
      return rgbToHex(rgb.r * factor, rgb.g * factor, rgb.b * factor);
    }

    function mixHexWithWhite(hex, ratio) {
      const rgb = hexToRgb(hex);
      if (!rgb) return '';
      return rgbToHex(
        rgb.r + (255 - rgb.r) * ratio,
        rgb.g + (255 - rgb.g) * ratio,
        rgb.b + (255 - rgb.b) * ratio
      );
    }

    // 卡片背景不透明度（对齐 iOS AppStorage nc_custom_bg_card_opacity，本地偏好不入云同步模型）
    const CARD_OPACITY_KEY = 'nc_custom_bg_card_opacity';
    function getStoredCardOpacity() {
      try {
        const v = Number(localStorage.getItem(CARD_OPACITY_KEY));
        return Number.isFinite(v) ? v : 0;
      } catch (e) { return 0; }
    }
    function resolvedCardOpacity(useDark) {
      const stored = getStoredCardOpacity();
      if (stored >= 0.40 && stored <= 0.96) return stored;
      return useDark ? 0.76 : 0.80;
    }
    function setStoredCardOpacity(v) {
      try {
        if (!v) localStorage.removeItem(CARD_OPACITY_KEY);
        else localStorage.setItem(CARD_OPACITY_KEY, String(v));
      } catch (e) {}
      __lastAppliedThemeKey = '';
      applyTheme();
    }

    let __lastAppliedThemeKey = '';

    function applyTheme() {
      const mode = getThemeMode();
      const useDark = mode === 'dark' || (mode === 'auto' && Boolean(__systemDarkQuery && __systemDarkQuery.matches));
      const accent = typeof sanitizeAccentColor === 'function'
        ? sanitizeAccentColor(state.settings && state.settings.accentColor)
        : '';
      const safeBg = sanitizeAvatarUrl(state.settings && state.settings.customBg);
      const bgSig = safeBg ? `${safeBg.length}:${safeBg.slice(-24)}` : '';
      const themeKey = `${useDark ? 1 : 0}|${accent}|${bgSig}|${resolvedCardOpacity(useDark)}`;
      if (themeKey === __lastAppliedThemeKey) return;
      __lastAppliedThemeKey = themeKey;

      document.documentElement.setAttribute('data-theme', useDark ? 'dark' : 'light');
      document.documentElement.style.colorScheme = useDark ? 'dark' : 'light';
      const metaTheme = document.querySelector('meta[name="theme-color"]');
      if (metaTheme) {
        metaTheme.setAttribute('content', useDark ? '#000000' : '#F2F2F7');
      }
      if (accent) {
        const lum = getHexLuminance(accent);
        const displayAccent = useDark ? mixHexWithWhite(accent, lum < 0.08 ? 0.34 : 0.16) : accent;
        // 平色：accent-deep 与 accent 同值（对齐 iOS brand，无渐变深端）
        const deepAccent = displayAccent;
        const accentInk = getReadableAccentInk(displayAccent);
        document.documentElement.style.setProperty('--accent', displayAccent);
        document.documentElement.style.setProperty('--accent-deep', deepAccent);
        document.documentElement.style.setProperty('--accent-ink', accentInk);
      } else {
        document.documentElement.style.removeProperty('--accent');
        document.documentElement.style.removeProperty('--accent-deep');
        document.documentElement.style.removeProperty('--accent-ink');
      }
      const bgLayer = document.getElementById('custom-bg-layer');
      if (bgLayer) {
        bgLayer.style.backgroundImage = safeBg ? `url("${safeBg}")` : '';
      }
      document.documentElement.style.setProperty('--card-bg-opacity', String(resolvedCardOpacity(useDark)));
      document.body.classList.toggle('has-custom-bg', Boolean(safeBg));
      document.documentElement.classList.remove('boot-has-custom-bg');
      document.documentElement.style.removeProperty('--boot-custom-bg');
      updateCustomBgTone(safeBg);
    }

    let __bgToneCacheKey = '';
    let __bgToneCacheValue = '';

    function updateCustomBgTone(safeBg) {
      if (!safeBg) {
        __bgToneCacheKey = '';
        __bgToneCacheValue = '';
        delete document.body.dataset.bgTone;
        return;
      }
      const cacheKey = `${safeBg.length}:${safeBg.slice(-24)}`;
      if (cacheKey === __bgToneCacheKey && __bgToneCacheValue) {
        document.body.dataset.bgTone = __bgToneCacheValue;
        return;
      }
      __bgToneCacheKey = cacheKey;
      const img = new Image();
      img.onload = () => {
        if (__bgToneCacheKey !== cacheKey) return;
        try {
          const canvas = document.createElement('canvas');
          const size = 24;
          canvas.width = size;
          canvas.height = size;
          const ctx = canvas.getContext('2d');
          if (!ctx) return;
          ctx.drawImage(img, 0, 0, size, size);
          const data = ctx.getImageData(0, 0, size, size).data;
          let sum = 0;
          const pixels = size * size;
          for (let i = 0; i < data.length; i += 4) {
            sum += (0.2126 * data[i] + 0.7152 * data[i + 1] + 0.0722 * data[i + 2]) / 255;
          }
          const avgLum = sum / pixels;
          const tone = avgLum > 0.56 ? 'light' : 'dark';
          __bgToneCacheValue = tone;
          document.body.dataset.bgTone = tone;
        } catch (_) {
          // 忽略画布读取异常，保持默认遮罩
        }
      };
      img.src = safeBg;
    }

    if (__systemDarkQuery) {
      const onSystemThemeChange = () => {
        if (getThemeMode() === 'auto') {
          applyTheme();
        }
      };
      if (typeof __systemDarkQuery.addEventListener === 'function') {
        __systemDarkQuery.addEventListener('change', onSystemThemeChange);
      } else if (typeof __systemDarkQuery.addListener === 'function') {
        __systemDarkQuery.addListener(onSystemThemeChange);
      }
    }


    function openModal() {
      const form = document.getElementById('modal-form');
      form.dataset.mode = 'create';

      if (activeTab === 'recipes') {
        openRecipeModal(null);
        return;
      } else if (activeTab === 'inventory') {
        openInventoryModal(null);
        return;
      } else if (activeTab === 'kb') {
        openKbModal(null);
        return;
      } else {
        openExpiryModal(null);
        return;
      }
    }

    let __modalCloseTimer = null;
    let __modalSnapshot = null;
    let __modalSnapshotToken = 0;

    function snapshotModalForm() {
      const form = document.getElementById('modal-form');
      if (!form) return '';
      const parts = [form.dataset.mode || ''];
      form.querySelectorAll('input, textarea, select').forEach((el) => {
        if (el.type === 'file' || el.hasAttribute('data-no-dirty')) return;
        const key = el.name || el.id || '';
        if (el.type === 'checkbox' || el.type === 'radio') {
          parts.push(key + '=' + (el.checked ? '1' : '0'));
        } else {
          parts.push(key + '=' + String(el.value ?? ''));
        }
      });
      return parts.join('\u0001');
    }

    function isModalDirty() {
      if (__modalSnapshot === null) return false;
      return snapshotModalForm() !== __modalSnapshot;
    }

    // 用户主动关闭（关闭钮/遮罩/Esc/下拉）：有未保存改动先确认，与 iOS isDirty 保护对齐。
    // 程序化 closeModal()（保存成功等）不受影响。
    function requestCloseModal() {
      const modal = document.getElementById('modal');
      if (!modal || modal.classList.contains('hidden')) return;
      if (!isModalDirty()) {
        closeModal();
        return;
      }
      openConfirmDialog({
        title: '放弃未保存的修改？',
        message: '当前表单有未保存的改动，关闭后将丢失。',
        confirmText: '放弃修改',
        cancelText: '继续编辑',
        icon: 'alert-triangle',
        onConfirm: () => closeModal()
      });
    }

    function showModal() {
      const modal = document.getElementById('modal');
      if (!modal) return;
      clearTimeout(__modalCloseTimer);
      if (typeof __resetModalDrag === 'function') __resetModalDrag();
      modal.classList.remove('hidden', 'is-closing');
      void modal.offsetWidth;
      modal.classList.add('is-open');
      // 表单内容已在 showModal 前填好；下一帧拍快照，容忍打开后同步补填字段
      const token = ++__modalSnapshotToken;
      __modalSnapshot = null;
      requestAnimationFrame(() => {
        if (token === __modalSnapshotToken && !modal.classList.contains('hidden')) {
          __modalSnapshot = snapshotModalForm();
        }
      });
    }

    function closeModal(instant) {
      const modal = document.getElementById('modal');
      if (!modal || modal.classList.contains('hidden')) return;
      __modalSnapshot = null;
      __modalSnapshotToken += 1;
      clearTimeout(__modalCloseTimer);
      if (instant === true) {
        modal.classList.add('hidden');
        modal.classList.remove('is-open', 'is-closing');
        return;
      }
      modal.classList.remove('is-open');
      modal.classList.add('is-closing');
      const prefersReduced = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
      __modalCloseTimer = setTimeout(() => {
        modal.classList.add('hidden');
        modal.classList.remove('is-closing');
      }, prefersReduced ? 0 : 210);
    }

    // ===== 弹窗下拉关闭手势（gestures：跟手 1:1、松手按距离/速度判定、遮罩跟进度）=====
    let __resetModalDrag = null;
    (function initModalSheetDrag() {
      const modal = document.getElementById('modal');
      if (!modal) return;
      const sheet = modal.querySelector('.sheet-anim');
      const zones = modal.querySelectorAll('.modal-drag-zone');
      if (!sheet || !zones.length) return;
      const mobileQuery = window.matchMedia ? window.matchMedia('(max-width: 639px)') : null;
      const reducedQuery = window.matchMedia ? window.matchMedia('(prefers-reduced-motion: reduce)') : null;
      let drag = null;
      let settleTimer = null;

      function clearDragStyles() {
        sheet.classList.remove('is-dragging', 'is-settling');
        modal.classList.remove('is-dragging');
        sheet.style.removeProperty('transform');
        sheet.style.removeProperty('transition-duration');
        modal.style.removeProperty('opacity');
      }
      __resetModalDrag = function () {
        drag = null;
        clearTimeout(settleTimer);
        clearDragStyles();
      };

      function currentOffsetY() {
        const t = window.getComputedStyle(sheet).transform;
        if (!t || t === 'none') return 0;
        const m = /matrix\(([^)]+)\)/.exec(t);
        if (!m) return 0;
        const parts = m[1].split(',').map(Number);
        return parts.length === 6 ? parts[5] : 0;
      }

      function applyOffset(offsetY) {
        const displayY = offsetY >= 0 ? offsetY : offsetY * 0.2; // 向上拖橡皮筋阻尼
        sheet.style.setProperty('transform', 'translateY(' + displayY + 'px)', 'important');
        const progress = Math.min(1, Math.max(0, displayY / Math.max(1, sheet.offsetHeight)));
        modal.style.setProperty('opacity', String(1 - progress * 0.85), 'important');
        return displayY;
      }

      function settle(dismiss, velocityY, fromY) {
        const reduced = Boolean(reducedQuery && reducedQuery.matches);
        const targetY = dismiss ? sheet.offsetHeight + 48 : 0;
        const distance = Math.abs(targetY - fromY);
        let duration = reduced ? 0 : Math.round(Math.min(320, Math.max(160, distance / Math.max(0.9, Math.abs(velocityY) / 1000))));
        if (!dismiss && !reduced) duration = Math.min(duration, 260); // 回弹要快
        sheet.classList.remove('is-dragging');
        modal.classList.remove('is-dragging');
        sheet.classList.add('is-settling');
        sheet.style.setProperty('transition-duration', duration + 'ms');
        // 先让浏览器认下当前帧，再写目标值，transition 才成立
        void sheet.offsetWidth;
        sheet.style.setProperty('transform', 'translateY(' + targetY + 'px)', 'important');
        if (dismiss) {
          modal.style.setProperty('opacity', '0', 'important');
          const active = document.activeElement;
          if (active && modal.contains(active) && typeof active.blur === 'function') active.blur();
        } else {
          modal.style.removeProperty('opacity');
        }
        clearTimeout(settleTimer);
        settleTimer = setTimeout(() => {
          clearDragStyles();
          if (dismiss) closeModal(true);
        }, duration);
      }

      zones.forEach((zone) => {
        zone.addEventListener('pointerdown', (e) => {
          if (drag) return;
          if (e.isPrimary === false) return;
          if (e.pointerType === 'mouse' && e.button !== 0) return;
          if (mobileQuery && !mobileQuery.matches) return; // 桌面居中弹窗不启用
          if (modal.classList.contains('hidden') || modal.classList.contains('is-closing')) return;
          if (e.target.closest('button, a, input, select, textarea, [data-no-drag]')) return;
          clearTimeout(settleTimer);
          drag = {
            pointerId: e.pointerId,
            startY: e.clientY,
            startOffsetY: currentOffsetY(), // 入场/回弹中途也能抓住
            displayY: 0,
            active: false,
            samples: [{ y: e.clientY, t: performance.now() }],
          };
          drag.displayY = drag.startOffsetY;
        });

        zone.addEventListener('pointermove', (e) => {
          if (!drag || e.pointerId !== drag.pointerId) return;
          const dy = e.clientY - drag.startY;
          if (!drag.active) {
            if (Math.abs(dy) < 4) return; // 区分点击与拖拽
            drag.active = true;
            sheet.classList.remove('is-settling');
            sheet.classList.add('is-dragging');
            modal.classList.add('is-dragging');
            try { zone.setPointerCapture(e.pointerId); } catch (err) {}
          }
          e.preventDefault();
          const now = performance.now();
          drag.samples.push({ y: e.clientY, t: now });
          while (drag.samples.length > 2 && now - drag.samples[0].t > 100) drag.samples.shift();
          drag.displayY = applyOffset(drag.startOffsetY + dy);
        });

        const finish = (e, cancelled) => {
          if (!drag || e.pointerId !== drag.pointerId) return;
          const wasActive = drag.active;
          const displayY = drag.displayY;
          const samples = drag.samples;
          let velocityY = 0;
          if (samples.length >= 2) {
            const first = samples[0];
            const last = samples[samples.length - 1];
            const dt = Math.max(1, last.t - first.t);
            velocityY = ((last.y - first.y) / dt) * 1000; // px/s
          }
          drag = null;
          if (!wasActive) return;
          const threshold = Math.min(160, Math.max(90, sheet.offsetHeight * 0.35));
          const dismiss = !cancelled && (displayY > threshold || (velocityY > 500 && displayY > 24));
          if (dismiss && typeof isModalDirty === 'function' && isModalDirty()) {
            settle(false, velocityY, displayY);
            requestCloseModal();
            return;
          }
          settle(dismiss, velocityY, displayY);
        };
        zone.addEventListener('pointerup', (e) => finish(e, false));
        zone.addEventListener('pointercancel', (e) => finish(e, true));
      });
    })();
