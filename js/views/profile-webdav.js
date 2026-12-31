/*
 * views/profile-webdav.js — WebDAV 备份/恢复模块与总部物料库弹窗
 * 自 js/views/profile.js 拆分，必须在 views/profile.js 之后加载。
 */

    function getDefaultWebDavSelection(includeBg) {
      const sel = {};
      WEBDAV_BACKUP_MODULES.forEach((m) => {
        sel[m.key] = m.key === 'customBg' ? Boolean(includeBg) : Boolean(m.defaultOn);
      });
      return sel;
    }

    function normalizeWebDavSelection(raw, legacyIncludeBg) {
      const base = getDefaultWebDavSelection(legacyIncludeBg);
      if (!raw || typeof raw !== 'object') return base;
      WEBDAV_BACKUP_MODULES.forEach((m) => {
        if (typeof raw[m.key] === 'boolean') {
          base[m.key] = raw[m.key];
        }
      });
      return base;
    }

    function getWebDavSelectionKeys(sel) {
      const s = sel || {};
      return WEBDAV_BACKUP_MODULES.filter(m => Boolean(s[m.key])).map(m => m.key);
    }

    function hasSensitiveWebDavSelection(sel) {
      const s = sel || {};
      return WEBDAV_BACKUP_MODULES.some(m => m.sensitive && Boolean(s[m.key]));
    }

    function loadWebDavConfig() {
      try {
        const raw = localStorage.getItem(WEBDAV_CONFIG_KEY);
        const p = raw ? JSON.parse(raw) : {};
        const legacyBg = Boolean(p && p.includeBg);
        const backupSelection = normalizeWebDavSelection(p && p.backupSelection, legacyBg);
        return {
          serverUrl: String((p && p.serverUrl) || '').trim(),
          remoteDir: String((p && p.remoteDir) !== undefined ? p.remoteDir : 'TeaSpaceBackups').trim(),
          username: String((p && p.username) || '').trim(),
          password: String((p && p.password) || ''),
          includeBg: Boolean(backupSelection.customBg),
          backupSelection,
          lastBackupAt: String((p && p.lastBackupAt) || '')
        };
      } catch (err) {
        const backupSelection = getDefaultWebDavSelection(false);
        return { serverUrl: '', remoteDir: 'TeaSpaceBackups', username: '', password: '', includeBg: false, backupSelection, lastBackupAt: '' };
      }
    }

    function saveWebDavConfig(cfg) {
      const backupSelection = normalizeWebDavSelection(cfg.backupSelection, cfg.includeBg);
      const clean = {
        serverUrl: String(cfg.serverUrl || '').trim(),
        remoteDir: String(cfg.remoteDir || '').trim().replace(/^\/+|\/+$/g, ''),
        username: String(cfg.username || '').trim(),
        password: String(cfg.password || ''),
        includeBg: Boolean(backupSelection.customBg),
        backupSelection,
        lastBackupAt: String(cfg.lastBackupAt || '')
      };
      try {
        localStorage.setItem(WEBDAV_CONFIG_KEY, JSON.stringify(clean));
      } catch (err) {}
      return clean;
    }

    function readDraftWebDavFromForm() {
      const form = document.getElementById('modal-form');
      if (!form) return loadWebDavConfig();
      const fd = new FormData(form);
      const prev = loadWebDavConfig();
      const backupSelection = {};
      WEBDAV_BACKUP_MODULES.forEach((m) => {
        backupSelection[m.key] = fd.get(`mod_${m.key}`) === '1';
      });
      return {
        serverUrl: String(fd.get('serverUrl') || '').trim(),
        remoteDir: String(fd.get('remoteDir') || '').trim().replace(/^\/+|\/+$/g, ''),
        username: String(fd.get('username') || '').trim(),
        password: String(fd.get('password') || ''),
        includeBg: Boolean(backupSelection.customBg),
        backupSelection,
        lastBackupAt: prev.lastBackupAt || ''
      };
    }

    function syncWebDavSelectionUI(form) {
      const root = form || document.getElementById('modal-form');
      if (!root) return;
      const sel = {};
      WEBDAV_BACKUP_MODULES.forEach((m) => {
        const inp = document.getElementById(`webdav-mod-input-${m.key}`);
        const on = Boolean(inp && inp.value === '1');
        sel[m.key] = on;
        const btn = root.querySelector(`[data-action="webdav-toggle-mod"][data-mod="${m.key}"]`);
        if (btn) {
          btn.classList.toggle('is-on', on);
          btn.setAttribute('aria-checked', on ? 'true' : 'false');
        }
      });
      const count = getWebDavSelectionKeys(sel).length;
      const countEl = document.getElementById('webdav-selected-count');
      if (countEl) countEl.textContent = `已选 ${count}/${WEBDAV_BACKUP_MODULES.length}`;
      const hintEl = document.getElementById('webdav-sensitive-hint');
      if (hintEl) {
        if (hasSensitiveWebDavSelection(sel)) {
          hintEl.textContent = '已勾选包含密钥/密码的账号模块，仅建议上传到你本人控制的私人网盘或 NAS。';
          hintEl.style.color = 'var(--warning)';
        } else {
          hintEl.textContent = '默认不上传 AI Key、WebDAV 密码与打印机 UKEY；恢复时仅更新备份内包含的模块。';
          hintEl.style.color = 'var(--muted)';
        }
      }
      const uploadBtn = root.querySelector('[data-action="webdav-upload"]');
      if (uploadBtn) {
        uploadBtn.disabled = count === 0;
        uploadBtn.style.opacity = count === 0 ? '0.5' : '';
        uploadBtn.innerHTML = count > 0
          ? `<i data-lucide="cloud-upload" class="w-3.5 h-3.5"></i> 立即备份（${count}）`
          : '请先勾选模块';
        if (window.lucide && typeof window.lucide.createIcons === 'function') {
          window.lucide.createIcons();
        }
      }
    }

    function resolveWebDavFolderUrl(cfg) {
      const raw = String(cfg.serverUrl || '').trim();
      if (!raw) return { ok: false, msg: '请先填写 WebDAV 服务器地址' };
      let u;
      try {
        u = new URL(raw);
      } catch (err) {
        return { ok: false, msg: 'WebDAV 地址格式无效' };
      }
      if (u.protocol !== 'https:' && u.protocol !== 'http:') {
        return { ok: false, msg: '仅支持 https:// 或 http:// 地址' };
      }
      if (u.protocol === 'http:') {
        const h = (u.hostname || '').toLowerCase();
        const isLocal = h === 'localhost' || h === '127.0.0.1' || h === '[::1]' || h.endsWith('.local')
          || h.startsWith('192.168.') || h.startsWith('10.')
          || /^172\.(1[6-9]|2\d|3[01])\./.test(h);
        if (!isLocal) {
          return { ok: false, msg: '出于安全考虑，公网 WebDAV 仅支持 https://（仅局域网地址支持 http://）' };
        }
      }
      let base = raw.replace(/\/+$/, '');
      const dir = String(cfg.remoteDir || '').trim().replace(/^\/+|\/+$/g, '');
      if (dir) {
        const encDir = dir.split('/').filter(Boolean).map(seg => encodeURIComponent(seg)).join('/');
        base = `${base}/${encDir}`;
      }
      return { ok: true, serverBase: raw.replace(/\/+$/, '') + '/', folderUrl: base + '/', rawFolderPath: dir };
    }

    function buildWebDavAuthHeader(username, password) {
      const raw = `${username}:${password}`;
      const bytes = new TextEncoder().encode(raw);
      let bin = '';
      for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
      return `Basic ${btoa(bin)}`;
    }

    function formatWebDavError(err) {
      const msg = String((err && err.message) || err || '请求失败');
      if (err && err.name === 'TypeError') {
        return '网络或跨域（CORS）拦截：浏览器直连坚果云等 WebDAV 常被拒绝，建议在 App 内使用或配置支持 CORS 的反向代理';
      }
      return msg;
    }

    function buildSafeWebDavBackupJson(cfgOrIncludeBg) {
      const cfg = (cfgOrIncludeBg && typeof cfgOrIncludeBg === 'object')
        ? cfgOrIncludeBg
        : { includeBg: Boolean(cfgOrIncludeBg), backupSelection: getDefaultWebDavSelection(Boolean(cfgOrIncludeBg)) };
      const sel = normalizeWebDavSelection(cfg.backupSelection, cfg.includeBg);
      const keys = getWebDavSelectionKeys(sel);
      const isPartial = keys.length < WEBDAV_BACKUP_MODULES.length;
      const clone = JSON.parse(JSON.stringify(state));
      const payload = { _backupModules: keys };
      const srcSettings = (clone && clone.settings) || {};

      if (sel.recipes) {
        payload.recipes = Array.isArray(clone.recipes) ? clone.recipes : [];
      }
      if (sel.inventory) {
        payload.inventory = Array.isArray(clone.inventory) ? clone.inventory : [];
        if (Array.isArray(clone.stocktakeLogs)) payload.stocktakeLogs = clone.stocktakeLogs;
      }
      if (sel.batches) {
        payload.batches = Array.isArray(clone.batches) ? clone.batches : [];
      }
      if (sel.sopDocs) {
        payload.sopDocs = Array.isArray(clone.sopDocs) ? clone.sopDocs : [];
      }
      if (sel.account && clone.account) {
        payload.account = clone.account;
      }

      const outSettings = {};
      if (sel.recipes) {
        if (Array.isArray(srcSettings.recipeCategories)) outSettings.recipeCategories = srcSettings.recipeCategories;
        if (Array.isArray(srcSettings.ingredientSnippets)) outSettings.ingredientSnippets = srcSettings.ingredientSnippets;
        if (Array.isArray(srcSettings.stepSnippets)) outSettings.stepSnippets = srcSettings.stepSnippets;
      }
      if (sel.inventory) {
        if (Array.isArray(srcSettings.inventoryCategories)) outSettings.inventoryCategories = srcSettings.inventoryCategories;
      }
      if (sel.sopDocs) {
        if (Array.isArray(srcSettings.prepCategories)) outSettings.prepCategories = srcSettings.prepCategories;
      }
      if (sel.customBg) {
        outSettings.customBg = srcSettings.customBg || '';
        outSettings.customBgCleared = Boolean(srcSettings.customBgCleared);
      }
      if (sel.aiConfig && srcSettings.ai) {
        outSettings.ai = srcSettings.ai;
      }
      if (sel.printerConfig && srcSettings.printer) {
        outSettings.printer = srcSettings.printer;
      }
      if (Object.keys(outSettings).length > 0) {
        payload.settings = outSettings;
      }

      if (sel.webdavConfig) {
        payload.webdavAccount = {
          serverUrl: String(cfg.serverUrl || '').trim(),
          remoteDir: String(cfg.remoteDir || '').trim().replace(/^\/+|\/+$/g, ''),
          username: String(cfg.username || '').trim(),
          password: String(cfg.password || '')
        };
      }

      return { json: JSON.stringify(payload, null, 2), keys, isPartial };
    }

    function applyPartialWebDavRestore(baseState, incomingData, merge) {
      if (!incomingData || typeof incomingData !== 'object') return null;
      const modList = Array.isArray(incomingData._backupModules)
        ? incomingData._backupModules.map(k => String(k || '').trim()).filter(Boolean)
        : null;
      if (!modList || modList.length === 0) return null;

      const modSet = new Set(modList);
      const next = JSON.parse(JSON.stringify(baseState));
      if (!next.settings) next.settings = {};
      const inSettings = (incomingData.settings && typeof incomingData.settings === 'object') ? incomingData.settings : {};
      const added = { recipes: 0, inventory: 0, batches: 0, sopDocs: 0 };
      const updated = { recipes: 0, sopDocs: 0 };
      const skipped = { recipes: 0, sopDocs: 0 };
      const olderWarnings = { recipes: 0, sopDocs: 0 };
      const restoredLabels = [];
      const normKey = (raw) => typeof normalizeEntityName === 'function' ? normalizeEntityName(raw) : String(raw || '').trim().toLowerCase();

      const mergeByIdOrName = (localArr, inArr, keyFn) => {
        const res = Array.isArray(localArr) ? [...localArr] : [];
        const seenIds = new Set(res.map(x => x && x.id).filter(Boolean));
        const seenKeys = new Set(res.map(keyFn).filter(Boolean));
        let count = 0;
        (Array.isArray(inArr) ? inArr : []).forEach((item) => {
          if (!item || typeof item !== 'object') return;
          const k = keyFn(item);
          if ((item.id && seenIds.has(item.id)) || (k && seenKeys.has(k))) return;
          res.push(item);
          if (item.id) seenIds.add(item.id);
          if (k) seenKeys.add(k);
          count++;
        });
        return { list: res, count };
      };

      const mergeStrings = (localArr, inArr) => {
        const res = Array.isArray(localArr) ? [...localArr] : [];
        const seen = new Set(res);
        (Array.isArray(inArr) ? inArr : []).forEach((s) => {
          const val = String(s || '').trim();
          if (val && !seen.has(val)) {
            res.push(val);
            seen.add(val);
          }
        });
        return res;
      };

      if (modSet.has('recipes')) {
        if (Array.isArray(incomingData.recipes)) {
          if (merge) {
            const list = Array.isArray(next.recipes) ? [...next.recipes] : [];
            const recipeMap = new Map();
            list.forEach(x => {
              const k = normKey(x && x.name);
              if (k && !recipeMap.has(k)) recipeMap.set(k, x);
            });
            incomingData.recipes.forEach((item) => {
              if (!item || typeof item !== 'object') return;
              const k = normKey(item.name);
              if (!k) return;
              const existing = recipeMap.get(k);
              if (existing) {
                if (typeof isSameRecipeContent === 'function' && isSameRecipeContent(existing, item)) {
                  skipped.recipes += 1;
                  return;
                }
                if (typeof isIncomingLikelyOlder === 'function' && isIncomingLikelyOlder(existing, item)) {
                  olderWarnings.recipes += 1;
                }
                if (typeof applyRecipeNewVersionToObject === 'function') {
                  applyRecipeNewVersionToObject(existing, {
                    name: existing.name,
                    category: item.category || existing.category,
                    favorite: Boolean(existing.favorite || item.favorite),
                    variants: Array.isArray(item.variants) && item.variants.length > 0
                      ? item.variants.map(v => ({ size: v.size, ingredients: v.ingredients, steps: v.steps }))
                      : [{ size: item.size || '中杯', ingredients: item.ingredients || '', steps: item.steps || '' }]
                  }, '增量导入同名更新前自动备份', 'import');
                  updated.recipes += 1;
                }
              } else {
                list.push(item);
                recipeMap.set(k, item);
                added.recipes += 1;
              }
            });
            next.recipes = list;
          } else {
            next.recipes = incomingData.recipes;
            added.recipes = incomingData.recipes.length;
          }
        }
        if (Array.isArray(inSettings.recipeCategories)) {
          next.settings.recipeCategories = merge
            ? mergeStrings(next.settings.recipeCategories, inSettings.recipeCategories)
            : inSettings.recipeCategories;
        }
        const inIngSnips = Array.isArray(inSettings.ingredientSnippets)
          ? inSettings.ingredientSnippets
          : (Array.isArray(inSettings.recipeSnippets) ? inSettings.recipeSnippets : null);
        if (inIngSnips) {
          next.settings.ingredientSnippets = merge
            ? mergeStrings(next.settings.ingredientSnippets, inIngSnips)
            : inIngSnips;
        }
        const inStepSnips = Array.isArray(inSettings.stepSnippets)
          ? inSettings.stepSnippets
          : (Array.isArray(inSettings.recipeStepSnippets) ? inSettings.recipeStepSnippets : null);
        if (inStepSnips) {
          next.settings.stepSnippets = merge
            ? mergeStrings(next.settings.stepSnippets, inStepSnips)
            : inStepSnips;
        }
        restoredLabels.push('配方');
      }

      if (modSet.has('inventory')) {
        if (Array.isArray(incomingData.inventory)) {
          if (merge) {
            const m = mergeByIdOrName(next.inventory, incomingData.inventory, x => normKey(x && x.name));
            next.inventory = m.list;
            added.inventory = m.count;
          } else {
            next.inventory = incomingData.inventory;
            added.inventory = incomingData.inventory.length;
          }
        }
        if (Array.isArray(incomingData.stocktakeLogs)) {
          next.stocktakeLogs = merge
            ? mergeByIdOrName(next.stocktakeLogs, incomingData.stocktakeLogs, x => x.id).list
            : incomingData.stocktakeLogs;
        }
        if (Array.isArray(inSettings.inventoryCategories)) {
          next.settings.inventoryCategories = merge
            ? mergeStrings(next.settings.inventoryCategories, inSettings.inventoryCategories)
            : inSettings.inventoryCategories;
        }
        restoredLabels.push('仓库');
      }

      if (modSet.has('batches')) {
        if (Array.isArray(incomingData.batches)) {
          if (merge) {
            const m = mergeByIdOrName(next.batches, incomingData.batches, x => `${normKey(x && x.name)}|${String((x && x.expiryDate) || '').trim()}`);
            next.batches = m.list;
            added.batches = m.count;
          } else {
            next.batches = incomingData.batches;
            added.batches = incomingData.batches.length;
          }
        }
        restoredLabels.push('效期');
      }

      if (modSet.has('sopDocs')) {
        if (Array.isArray(incomingData.sopDocs)) {
          if (merge) {
            const list = Array.isArray(next.sopDocs) ? [...next.sopDocs] : [];
            const sopMap = new Map();
            list.forEach(x => {
              const k = normKey(x && x.title);
              if (k && !sopMap.has(k)) sopMap.set(k, x);
            });
            incomingData.sopDocs.forEach((item) => {
              if (!item || typeof item !== 'object') return;
              const k = normKey(item.title);
              if (!k) return;
              const existing = sopMap.get(k);
              if (existing) {
                if (typeof isSameSopContent === 'function' && isSameSopContent(existing, item)) {
                  skipped.sopDocs += 1;
                  return;
                }
                if (typeof isIncomingLikelyOlder === 'function' && isIncomingLikelyOlder(existing, item)) {
                  olderWarnings.sopDocs += 1;
                }
                if (typeof applySopNewVersionToObject === 'function') {
                  applySopNewVersionToObject(existing, {
                    title: existing.title,
                    category: item.category || existing.category,
                    storage: item.storage || '',
                    shelfLife: item.shelfLife || '',
                    vessel: item.vessel || '',
                    utensils: item.utensils || '',
                    summary: item.summary || '',
                    content: item.content || '',
                    yieldInfo: item.yieldInfo || '',
                    tips: item.tips || '',
                    variants: Array.isArray(item.variants)
                      ? item.variants.map(v => ({ size: v.size, ingredients: v.ingredients, yieldInfo: v.yieldInfo }))
                      : []
                  }, '增量导入同名更新前自动备份', 'import');
                  updated.sopDocs += 1;
                }
              } else {
                list.push(item);
                sopMap.set(k, item);
                added.sopDocs += 1;
              }
            });
            next.sopDocs = list;
          } else {
            next.sopDocs = incomingData.sopDocs;
            added.sopDocs = incomingData.sopDocs.length;
          }
        }
        if (Array.isArray(inSettings.prepCategories)) {
          next.settings.prepCategories = merge
            ? mergeStrings(next.settings.prepCategories, inSettings.prepCategories)
            : inSettings.prepCategories;
        }
        restoredLabels.push('备料');
      }

      if (modSet.has('account') && incomingData.account && typeof incomingData.account === 'object') {
        next.account = merge ? { ...(next.account || {}), ...incomingData.account } : incomingData.account;
        restoredLabels.push('账号');
      }

      let customBgChanged = false;
      if (modSet.has('customBg')) {
        next.settings.customBg = sanitizeAvatarUrl(inSettings.customBg || '');
        next.settings.customBgCleared = !next.settings.customBg;
        customBgChanged = true;
        restoredLabels.push('背景图');
      }

      if (modSet.has('aiConfig') && inSettings.ai && typeof inSettings.ai === 'object') {
        next.settings.ai = sanitizeAiSettings(inSettings.ai);
        restoredLabels.push('AI 模型账号');
      }

      if (modSet.has('printerConfig') && inSettings.printer && typeof inSettings.printer === 'object') {
        next.settings.printer = sanitizePrinterSettings(inSettings.printer);
        restoredLabels.push('打印机账号');
      }

      let webdavAccount = null;
      if (modSet.has('webdavConfig') && incomingData.webdavAccount && typeof incomingData.webdavAccount === 'object') {
        webdavAccount = incomingData.webdavAccount;
        restoredLabels.push('WebDAV 账号');
      }

      return { state: next, added, updated, skipped, olderWarnings, restoredLabels, customBgChanged, webdavAccount };
    }

    async function ensureWebDavFolder(cfg) {
      const resolved = resolveWebDavFolderUrl(cfg);
      if (!resolved.ok) return resolved;
      if (!resolved.rawFolderPath) return resolved;
      const auth = buildWebDavAuthHeader(cfg.username, cfg.password);
      const segments = resolved.rawFolderPath.split('/').filter(Boolean);
      let acc = resolved.serverBase;
      for (const seg of segments) {
        acc = `${acc}${encodeURIComponent(seg)}/`;
        try {
          const resp = await fetch(acc, {
            method: 'MKCOL',
            headers: { Authorization: auth }
          });
          if (!(resp.ok || resp.status === 405 || resp.status === 301 || resp.status === 302 || resp.status === 409)) {
            if (resp.status === 401 || resp.status === 403) {
              return { ok: false, msg: `认证失败（HTTP ${resp.status}），请检查账号或应用密码` };
            }
          }
        } catch (err) {
          return { ok: false, msg: formatWebDavError(err) };
        }
      }
      return resolved;
    }

    async function testWebDavConnection(cfg) {
      if (!cfg.username || !cfg.password) {
        return { ok: false, msg: '请填写账号和应用密码' };
      }
      const resolved = resolveWebDavFolderUrl(cfg);
      if (!resolved.ok) return resolved;
      try {
        const resp = await fetch(resolved.serverBase, {
          method: 'PROPFIND',
          headers: {
            Authorization: buildWebDavAuthHeader(cfg.username, cfg.password),
            Depth: '0'
          }
        });
        if (resp.ok || resp.status === 207) {
          return { ok: true, msg: `连接成功（HTTP ${resp.status}）` };
        }
        if (resp.status === 401 || resp.status === 403) {
          return { ok: false, msg: `认证失败（HTTP ${resp.status}），请检查账号或应用密码` };
        }
        return { ok: false, msg: `服务器返回 HTTP ${resp.status}` };
      } catch (err) {
        return { ok: false, msg: formatWebDavError(err) };
      }
    }

    function formatWebDavTimestamp() {
      const d = new Date();
      const pad = (n) => String(n).padStart(2, '0');
      return `${d.getFullYear()}${pad(d.getMonth() + 1)}${pad(d.getDate())}_${pad(d.getHours())}${pad(d.getMinutes())}${pad(d.getSeconds())}`;
    }

    function sanitizeWebDavFileNamePrefix(raw) {
      let name = String(raw || '').trim();
      if (/\.json$/i.test(name)) {
        name = name.slice(0, -5).trim();
      }
      if (!name) return '';
      name = name
        .replace(/[\\/:*?"<>|\x00-\x1f\s]+/g, '_')
        .replace(/_+/g, '_')
        .replace(/^[_ .]+|[_ .]+$/g, '');
      return name.slice(0, 40);
    }

    async function uploadWebDavBackup(cfg, customFileName) {
      if (!cfg.username || !cfg.password) {
        return { ok: false, msg: '请先填写账号和应用密码' };
      }
      const sel = normalizeWebDavSelection(cfg.backupSelection, cfg.includeBg);
      const keys = getWebDavSelectionKeys(sel);
      if (keys.length === 0) {
        return { ok: false, msg: '请先勾选至少 1 个需要上传的模块' };
      }
      const ensured = await ensureWebDavFolder(cfg);
      if (!ensured.ok) return ensured;
      const built = buildSafeWebDavBackupJson({ ...cfg, backupSelection: sel, includeBg: sel.customBg });
      const customPrefix = sanitizeWebDavFileNamePrefix(customFileName);
      const prefix = customPrefix || (built.isPartial ? 'teaspace_partial' : 'teaspace_backup');
      const fileName = `${prefix}_${formatWebDavTimestamp()}.json`;
      const targetUrl = `${ensured.folderUrl}${fileName}`;
      try {
        const resp = await fetch(targetUrl, {
          method: 'PUT',
          headers: {
            Authorization: buildWebDavAuthHeader(cfg.username, cfg.password),
            'Content-Type': 'application/json; charset=utf-8'
          },
          body: built.json
        });
        if (resp.ok || resp.status === 201 || resp.status === 204) {
          const nowStr = formatRevisionTime();
          saveWebDavConfig({ ...cfg, backupSelection: sel, includeBg: sel.customBg, lastBackupAt: nowStr });
          return { ok: true, msg: `已上传 ${fileName}（${built.keys.length} 个模块）`, fileName, lastBackupAt: nowStr };
        }
        if (resp.status === 401 || resp.status === 403) {
          return { ok: false, msg: `上传失败（HTTP ${resp.status}），请检查账号权限` };
        }
        return { ok: false, msg: `上传失败（HTTP ${resp.status}）` };
      } catch (err) {
        return { ok: false, msg: formatWebDavError(err) };
      }
    }

    function parseWebDavPropfindXml(xmlText, folderUrl) {
      const doc = new DOMParser().parseFromString(xmlText, 'application/xml');
      if (doc.getElementsByTagName('parsererror').length > 0) {
        return null;
      }
      const allNodes = Array.from(doc.getElementsByTagName('*'));
      const responses = allNodes.filter(el => el.localName === 'response');
      const files = [];
      let baseOrigin = '';
      try { baseOrigin = new URL(folderUrl).origin; } catch (e) {}

      for (const r of responses) {
        const children = Array.from(r.getElementsByTagName('*'));
        const isCollection = children.some(el => el.localName === 'collection');
        if (isCollection) continue;
        const hrefEl = children.find(el => el.localName === 'href');
        const href = hrefEl ? String(hrefEl.textContent || '').trim() : '';
        if (!href) continue;
        let fullUrl = href;
        try {
          fullUrl = href.startsWith('http') ? href : new URL(href, baseOrigin || folderUrl).href;
        } catch (e) {}
        const rawName = decodeURIComponent(href.split('/').filter(Boolean).pop() || '');
        if (!rawName.toLowerCase().endsWith('.json')) continue;
        const lenEl = children.find(el => el.localName === 'getcontentlength');
        const modEl = children.find(el => el.localName === 'getlastmodified');
        const sizeBytes = lenEl ? (Number(lenEl.textContent) || 0) : 0;
        const lastModified = modEl ? String(modEl.textContent || '').trim() : '';
        files.push({ name: rawName, url: fullUrl, sizeBytes, lastModified });
      }
      files.sort((a, b) => {
        const ta = a.lastModified ? Date.parse(a.lastModified) : 0;
        const tb = b.lastModified ? Date.parse(b.lastModified) : 0;
        if (ta && tb && ta !== tb) return tb - ta;
        return b.name.localeCompare(a.name);
      });
      return files;
    }

    async function listWebDavBackups(cfg) {
      if (!cfg.username || !cfg.password) {
        return { ok: false, msg: '请先填写账号和应用密码', files: [] };
      }
      const resolved = resolveWebDavFolderUrl(cfg);
      if (!resolved.ok) return { ...resolved, files: [] };
      try {
        const resp = await fetch(resolved.folderUrl, {
          method: 'PROPFIND',
          headers: {
            Authorization: buildWebDavAuthHeader(cfg.username, cfg.password),
            Depth: '1'
          }
        });
        if (resp.status === 404) {
          return { ok: true, msg: '云端备份目录尚未创建，上传一次备份后自动创建', files: [] };
        }
        if (resp.status === 401 || resp.status === 403) {
          return { ok: false, msg: `读取失败（HTTP ${resp.status}），请检查账号或应用密码`, files: [] };
        }
        if (!(resp.ok || resp.status === 207)) {
          return { ok: false, msg: `读取列表失败（HTTP ${resp.status}）`, files: [] };
        }
        const xml = await resp.text();
        const files = parseWebDavPropfindXml(xml, resolved.folderUrl);
        if (files === null) {
          return { ok: false, msg: '服务端返回的不是有效的 WebDAV XML 列表，请检查地址是否正确', files: [] };
        }
        return { ok: true, msg: `找到 ${files.length} 个云端备份`, files };
      } catch (err) {
        return { ok: false, msg: formatWebDavError(err), files: [] };
      }
    }

    async function downloadWebDavBackup(cfg, fileUrl) {
      try {
        const resp = await fetch(fileUrl, {
          method: 'GET',
          headers: { Authorization: buildWebDavAuthHeader(cfg.username, cfg.password) }
        });
        if (!resp.ok) {
          return { ok: false, msg: `下载失败（HTTP ${resp.status}）` };
        }
        const text = await resp.text();
        if (text.length > 15 * 1024 * 1024) {
          return { ok: false, msg: '备份文件过大（超过 15MB）' };
        }
        const parsed = JSON.parse(text);
        return { ok: true, data: parsed };
      } catch (err) {
        return { ok: false, msg: formatWebDavError(err) };
      }
    }

    function formatFileBytes(bytes) {
      if (!bytes || bytes <= 0) return '';
      if (bytes < 1024) return `${bytes} B`;
      if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
      return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
    }

    function renderWebDavRemoteList(files) {
      const box = document.getElementById('webdav-remote-list');
      if (!box) return;
      __webdavRemoteFiles = Array.isArray(files) ? files : [];
      if (__webdavRemoteFiles.length === 0) {
        box.innerHTML = `<p class="text-[12px] text-center py-2" style="color: var(--muted);">暂无云端 JSON 备份</p>`;
        return;
      }
      box.innerHTML = __webdavRemoteFiles.map((f, idx) => {
        const sizeLabel = formatFileBytes(f.sizeBytes);
        const modLabel = f.lastModified ? f.lastModified.replace(/GMT.*$/i, '').trim() : '';
        const meta = [sizeLabel, modLabel].filter(Boolean).join(' · ');
        return `
          <div class="flex items-center justify-between gap-2 py-2 border-t" style="border-color: rgba(120,120,128,0.14);">
            <div class="min-w-0 flex-1">
              <p class="text-[12.5px] font-semibold truncate">${escapeHtml(f.name)}</p>
              ${meta ? `<p class="text-[11px] truncate" style="color: var(--muted);">${escapeHtml(meta)}</p>` : ''}
            </div>
            <div class="flex items-center gap-1.5 shrink-0">
              <button type="button" data-action="webdav-restore-merge" data-index="${idx}" class="btn-tap glass-chip px-2.5 py-1 rounded-full text-[11.5px] font-semibold" style="color: var(--accent-deep);">合并</button>
              <button type="button" data-action="webdav-restore-replace" data-index="${idx}" class="btn-tap glass-chip px-2.5 py-1 rounded-full text-[11.5px] font-semibold num-danger">覆盖</button>
            </div>
          </div>
        `;
      }).join('');
    }

    function openWebDavSettingsModal() {
      const title = document.getElementById('modal-title');
      const form = document.getElementById('modal-form');
      if (!title || !form) return;
      const cfg = loadWebDavConfig();
      const sel = normalizeWebDavSelection(cfg.backupSelection, cfg.includeBg);
      const selectedCount = getWebDavSelectionKeys(sel).length;
      const hasSensitive = hasSensitiveWebDavSelection(sel);
      __webdavRemoteFiles = [];

      const moduleRowsHtml = WEBDAV_BACKUP_MODULES.map((m) => {
        const on = Boolean(sel[m.key]);
        return `
          <div class="flex items-center justify-between gap-2 py-2 border-t" style="border-color: rgba(120,120,128,0.12);">
            <div class="flex items-center gap-2 min-w-0">
              <i data-lucide="${m.icon}" class="w-4 h-4 shrink-0" style="color: ${m.sensitive ? 'var(--warning)' : 'var(--accent-deep)'};"></i>
              <span class="text-[12.5px] font-medium truncate">${escapeHtml(m.label)}</span>
            </div>
            <input id="webdav-mod-input-${m.key}" type="hidden" name="mod_${m.key}" value="${on ? '1' : '0'}" />
            <button type="button" role="switch" aria-checked="${on ? 'true' : 'false'}" data-action="webdav-toggle-mod" data-mod="${m.key}" class="ios-switch shrink-0 ${on ? 'is-on' : ''}">
              <span class="ios-switch-thumb"></span>
            </button>
          </div>
        `;
      }).join('');

      form.dataset.mode = 'webdav-settings';
      delete form.dataset.editId;
      title.textContent = 'WebDAV 云备份';
      form.innerHTML = `
        <div class="variant-editor-card space-y-1 text-[12px] leading-relaxed" style="color: var(--muted);">
          <p class="font-semibold" style="color: var(--ink);">坚果云 / NAS / Alist 云端备份</p>
          <p>凭证仅保存在本机。可按模块自由勾选上传；纯网页直连坚果云等服务可能受 CORS 跨域限制，在 App 内使用无此限制。</p>
          ${cfg.lastBackupAt ? `<p class="text-[11.5px]" style="color: var(--accent-deep);">上次备份：${escapeHtml(cfg.lastBackupAt)}</p>` : ''}
        </div>
        <div>
          <div class="flex items-center justify-between mb-1">
            <label class="field-label" style="margin-bottom:0;">WebDAV 服务器地址 *</label>
            <button type="button" data-action="webdav-fill-jianguoyun" class="btn-tap glass-chip px-2 py-0.5 rounded-full text-[11px] font-semibold" style="color: var(--accent-deep);">填入坚果云</button>
          </div>
          <input id="webdav-server-input" name="serverUrl" type="url" required value="${escapeHtml(cfg.serverUrl)}" placeholder="https://dav.jianguoyun.com/dav/" class="glass-input w-full text-[13px]" />
        </div>
        <div>
          <label class="field-label">备份目录名</label>
          <input name="remoteDir" value="${escapeHtml(cfg.remoteDir)}" placeholder="TeaSpaceBackups" class="glass-input w-full text-[13px]" />
        </div>
        <div>
          <label class="field-label">账号 / 用户名 *</label>
          <input name="username" required value="${escapeHtml(cfg.username)}" placeholder="坚果云邮箱或 NAS 用户名" autocomplete="off" autocapitalize="none" autocorrect="off" spellcheck="false" class="glass-input w-full text-[13px]" />
        </div>
        <div>
          <label class="field-label">密码 / 应用密码 *</label>
          <input name="password" type="password" required value="${escapeHtml(cfg.password)}" placeholder="坚果云请使用第三方应用密码" autocomplete="off" class="glass-input w-full text-[13px]" />
        </div>
        <div class="variant-editor-card space-y-1.5">
          <div class="flex items-center justify-between gap-2">
            <p class="text-[12.5px] font-semibold" style="color: var(--ink);">上传模块筛选</p>
            <span id="webdav-selected-count" class="text-[11px] font-semibold" style="color: var(--muted);">已选 ${selectedCount}/${WEBDAV_BACKUP_MODULES.length}</span>
          </div>
          <div class="flex items-center gap-1.5 flex-wrap pb-1">
            <button type="button" data-action="webdav-select-preset" data-preset="business" class="btn-tap glass-chip px-2.5 py-1 rounded-full text-[11.5px] font-semibold" style="color: var(--accent-deep);">仅业务数据</button>
            <button type="button" data-action="webdav-select-preset" data-preset="all" class="btn-tap glass-chip px-2.5 py-1 rounded-full text-[11.5px] font-semibold" style="color: var(--ink);">全选</button>
            <button type="button" data-action="webdav-select-preset" data-preset="none" class="btn-tap glass-chip px-2.5 py-1 rounded-full text-[11.5px] font-semibold" style="color: var(--muted);">清空</button>
          </div>
          <div>
            ${moduleRowsHtml}
          </div>
          <p id="webdav-sensitive-hint" class="text-[11px] leading-relaxed pt-1" style="color: ${hasSensitive ? 'var(--warning)' : 'var(--muted)'};">${hasSensitive ? '已勾选包含密钥/密码的账号模块，仅建议上传到你本人控制的私人网盘或 NAS。' : '默认不上传 AI Key、WebDAV 密码与打印机 UKEY；恢复时仅更新备份内包含的模块。'}</p>
        </div>
        <div id="webdav-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
        <div class="grid grid-cols-2 gap-2.5">
          <button type="button" data-action="webdav-test" class="btn-tap glass-chip py-2.5 rounded-full text-[13px] font-semibold inline-flex items-center justify-center gap-1" style="color: var(--accent-deep);">
            <i data-lucide="wifi" class="w-3.5 h-3.5"></i> 测试连接
          </button>
          <button type="button" data-action="webdav-upload" ${selectedCount === 0 ? 'disabled' : ''} class="btn-tap glass-chip py-2.5 rounded-full text-[13px] font-semibold inline-flex items-center justify-center gap-1" style="color: var(--ink);${selectedCount === 0 ? 'opacity:0.5;' : ''}">
            <i data-lucide="cloud-upload" class="w-3.5 h-3.5"></i> ${selectedCount > 0 ? `立即备份（${selectedCount}）` : '请先勾选模块'}
          </button>
        </div>
        <div class="variant-editor-card space-y-1.5">
          <div class="flex items-center justify-between">
            <p class="text-[12.5px] font-semibold" style="color: var(--ink);">云端备份列表</p>
            <button type="button" data-action="webdav-list" class="btn-tap glass-chip px-2.5 py-1 rounded-full text-[11.5px] font-semibold inline-flex items-center gap-1" style="color: var(--accent-deep);">
              <i data-lucide="refresh-cw" class="w-3 h-3"></i> 刷新列表
            </button>
          </div>
          <div id="webdav-remote-list">
            <p class="text-[12px] text-center py-2" style="color: var(--muted);">点击「刷新列表」读取云端备份</p>
          </div>
        </div>
        <button type="submit" class="btn-tap glass-pill-btn w-full py-3 rounded-full text-[14px] font-bold text-white">保存配置</button>
      `;
      showModal();
      if (window.lucide && typeof window.lucide.createIcons === 'function') {
        window.lucide.createIcons();
      }
    }

    function openMaterialCatalogModal() {
      const title = document.getElementById('modal-title');
      const form = document.getElementById('modal-form');
      if (!title || !form) return;
      const list = typeof getMaterialCatalog === 'function' ? getMaterialCatalog() : [];
      const cats = getInventoryCategories();
      const canEdit = typeof isCloudSignedIn === 'function' && isCloudSignedIn() && typeof hasCloudPermission === 'function' && hasCloudPermission('brandSettingsWrite');

      form.dataset.mode = 'material-catalog-add';
      delete form.dataset.editId;
      title.textContent = '总部物料库';

      const rowsHtml = list.length === 0
        ? `<p class="text-[12.5px] text-center py-4" style="color: var(--muted);">暂无标准物料。总部添加后，各门店在入库时可一键导入名称与参数。</p>`
        : list.map(m => `
            <div class="flex items-center justify-between gap-2 py-2.5 border-t" style="border-color: rgba(120,120,128,0.14);">
              <div class="min-w-0 flex-1">
                <div class="flex items-center gap-1.5 flex-wrap">
                  <p class="text-[13.5px] font-semibold truncate">${escapeHtml(m.name || '')}</p>
                  <span class="glass-chip px-1.5 py-0.5 rounded-full text-[10px] font-semibold" style="color: var(--muted);">${escapeHtml(m.category || '其他')}</span>
                </div>
                <p class="text-[11.5px] mt-0.5" style="color: var(--muted);">
                  单位：${escapeHtml(m.unit || '袋')}${m.spec ? ` · 规格：${escapeHtml(m.spec)}` : ''}${m.shelfLife ? ` · 保质期：${escapeHtml(m.shelfLife)}` : ''}${m.minQty ? ` · 预警≤${escapeHtml(m.minQty)}` : ''}
                </p>
                ${m.note ? `<p class="text-[11px] mt-0.5 truncate" style="color: var(--muted);">备注：${escapeHtml(m.note)}</p>` : ''}
              </div>
              ${canEdit ? `<button type="button" data-action="delete-material-catalog-item" data-id="${escapeHtml(m.id)}" class="btn-tap btn-danger-soft px-2.5 py-1 rounded-full text-[11px] font-semibold shrink-0">删除</button>` : ''}
            </div>
          `).join('');

      form.innerHTML = `
        <div class="variant-editor-card space-y-1 text-[12px] leading-relaxed" style="color: var(--muted);">
          <p class="font-semibold" style="color: var(--ink);">总部标准物料参数库</p>
          <p>由总部统一维护物料名称、分类、单位、规格、保质期与建议预警线。<strong>在此编辑保存后全品牌门店生效。</strong>各门店在「仓库 → 原料入库」中可一键获取，导入后与本店库存完全独立。</p>
        </div>
        ${canEdit ? `
        <div class="variant-editor-card space-y-2.5">
          <p class="text-[12.5px] font-bold">新增标准物料</p>
          <input name="name" required placeholder="物料名称（如：茉莉花茶叶）" class="glass-input w-full text-[13px]" />
          <div class="grid grid-cols-2 gap-2">
            ${renderSelectShell({ name: 'category', selected: cats[0] || '', options: cats })}
            <input name="unit" value="袋" placeholder="单位（如：袋/瓶/盒）" class="glass-input w-full text-[13px]" />
          </div>
          <div class="grid grid-cols-3 gap-2">
            <input name="spec" placeholder="规格（选填）" class="glass-input w-full text-[12.5px]" />
            <input name="shelfLife" placeholder="保质期（选填）" class="glass-input w-full text-[12.5px]" />
            <input name="minQty" type="number" min="0" step="1" value="3" placeholder="预警值" class="glass-input w-full text-[12.5px]" />
          </div>
          <input name="note" placeholder="备注（选填）" class="glass-input w-full text-[12.5px]" />
          <button type="submit" class="btn-tap glass-pill-btn w-full py-2.5 rounded-full text-[13.5px] font-bold text-white">添加到总部物料库</button>
        </div>
        ` : ''}
        <div class="variant-editor-card space-y-1">
          <p class="text-[12.5px] font-bold">已维护物料（${list.length}）</p>
          <div>${rowsHtml}</div>
        </div>
      `;
      showModal();
      if (window.lucide && typeof window.lucide.createIcons === 'function') {
        window.lucide.createIcons();
      }
    }

    function openPickMaterialCatalogModal() {
      const title = document.getElementById('modal-title');
      const form = document.getElementById('modal-form');
      if (!title || !form) return;
      const list = typeof getMaterialCatalog === 'function' ? getMaterialCatalog() : [];
      form.dataset.mode = 'pick-material-catalog';
      delete form.dataset.editId;
      title.textContent = '从总部物料库获取';
      const rowsHtml = list.length === 0
        ? `<p class="text-[12.5px] text-center py-4" style="color: var(--muted);">总部尚未维护标准物料。</p>`
        : list.map(m => `
            <div class="flex items-center justify-between gap-2 py-2.5 border-t" style="border-color: rgba(120,120,128,0.14);">
              <div class="min-w-0 flex-1">
                <p class="text-[13.5px] font-semibold truncate">${escapeHtml(m.name || '')}</p>
                <p class="text-[11.5px]" style="color: var(--muted);">${escapeHtml(m.category || '其他')} · ${escapeHtml(m.unit || '袋')}${m.spec ? ` · ${escapeHtml(m.spec)}` : ''}${m.shelfLife ? ` · 保质期${escapeHtml(m.shelfLife)}` : ''}</p>
              </div>
              <button type="button" data-action="pick-material-catalog-item" data-id="${escapeHtml(m.id)}" class="btn-tap glass-chip px-3 py-1.5 rounded-full text-[12px] font-semibold shrink-0" style="color: var(--accent-deep);">填入</button>
            </div>
          `).join('');
      form.innerHTML = `
        <p class="text-[12px]" style="color: var(--muted);">选择一项总部物料后，其名称、分类、单位与预警线将自动填入本店入库表单，保存后仅归属当前门店。</p>
        <div class="variant-editor-card space-y-1">${rowsHtml}</div>
        <button type="button" data-action="close-modal-btn" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13px] font-semibold">返回</button>
      `;
      showModal();
    }
