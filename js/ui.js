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
      el.textContent = msg;
      el.classList.remove('hidden');
      clearTimeout(window.__toastTimer);
      window.__toastTimer = setTimeout(() => {
        el.classList.add('hidden');
      }, 2200);
    }

    

    function renderFilterBar() {
      const bar = document.getElementById('filter-bar');
      const searchInput = document.getElementById('search-input');
      const clearBtn = document.getElementById('search-clear');

      if (activeTab === 'recipes') {
        searchInput.placeholder = '搜索饮品名、原料或制作步骤...';
      } else if (activeTab === 'inventory') {
        searchInput.placeholder = '搜索原料名或分类...';
      } else if (activeTab === 'kb') {
        searchInput.placeholder = '搜索备料名称、原料、器皿或步骤...';
      } else {
        searchInput.placeholder = '搜索批次名、保存方式或备注...';
      }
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
        invBadge.textContent = lowStockCount;
        invBadge.classList.remove('hidden');
      } else {
        invBadge.classList.add('hidden');
      }

      const expBadge = document.getElementById('badge-expiry');
      if (alertExpiryCount > 0) {
        expBadge.textContent = alertExpiryCount;
        expBadge.classList.remove('hidden');
      } else {
        expBadge.classList.add('hidden');
      }

      const addBtn = document.getElementById('add-btn');
      const addBtnText = document.getElementById('add-btn-text');
      const addBtnIcon = addBtn ? addBtn.querySelector('i') : null;
      const kbEntryBtn = document.getElementById('kb-entry-btn');

      if (kbEntryBtn) kbEntryBtn.classList.toggle('hidden', activeTab !== 'recipes');

      if (addBtn && addBtnText) {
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


    function openConfirmDialog({ title = '确认操作', message = '确定要继续吗？', confirmText = '确认', cancelText = '取消', icon = 'alert-triangle', danger = true, input = null, onConfirm = null } = {}) {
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
      return getHexLuminance(hex) > 0.42 ? '#1E1713' : '#FFFFFF';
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

    function applyTheme() {
      const mode = getThemeMode();
      const useDark = mode === 'dark' || (mode === 'auto' && Boolean(__systemDarkQuery && __systemDarkQuery.matches));
      document.documentElement.setAttribute('data-theme', useDark ? 'dark' : 'light');
      document.documentElement.style.colorScheme = useDark ? 'dark' : 'light';
      const metaTheme = document.querySelector('meta[name="theme-color"]');
      if (metaTheme) {
        metaTheme.setAttribute('content', useDark ? '#000000' : '#F2F2F7');
      }
      const accent = typeof sanitizeAccentColor === 'function'
        ? sanitizeAccentColor(state.settings && state.settings.accentColor)
        : '';
      if (accent) {
        const lum = getHexLuminance(accent);
        const displayAccent = useDark ? mixHexWithWhite(accent, lum < 0.08 ? 0.34 : 0.16) : accent;
        let deepAccent = useDark ? mixHexWithWhite(displayAccent, 0.22) : adjustHexBrightness(accent, 0.78);
        if (!useDark && lum > 0.78) {
          deepAccent = adjustHexBrightness(accent, 0.72);
        }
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
      const safeBg = sanitizeAvatarUrl(state.settings && state.settings.customBg);
      if (bgLayer) {
        bgLayer.style.backgroundImage = safeBg ? `url("${safeBg}")` : '';
      }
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

    function showModal() {
      const modal = document.getElementById('modal');
      if (!modal) return;
      clearTimeout(__modalCloseTimer);
      modal.classList.remove('hidden', 'is-closing');
      void modal.offsetWidth;
      modal.classList.add('is-open');
    }

    function closeModal() {
      const modal = document.getElementById('modal');
      if (!modal || modal.classList.contains('hidden')) return;
      clearTimeout(__modalCloseTimer);
      modal.classList.remove('is-open');
      modal.classList.add('is-closing');
      const prefersReduced = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
      __modalCloseTimer = setTimeout(() => {
        modal.classList.add('hidden');
        modal.classList.remove('is-closing');
      }, prefersReduced ? 0 : 210);
    }

