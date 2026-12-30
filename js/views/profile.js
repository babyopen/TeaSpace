/**
 * views/profile.js — 「我的」设置页、账号弹窗、打印机与数据维护弹窗
 */

    function renderProfile() {
      const container = document.getElementById('view-profile');
      const acc = state.account || DEFAULT_STATE.account;
      const warnMins = getWarnMinutes();

      const offlineMsg = typeof getCloudOfflineMessage === 'function' ? getCloudOfflineMessage() : '';
      const cloudSignedTop = typeof isCloudSignedIn === 'function' && isCloudSignedIn();
      const cloudCfgTop = cloudSignedTop && typeof loadCloudConfig === 'function' ? loadCloudConfig() : null;
      const cloudUserTop = cloudCfgTop && cloudCfgTop.user ? cloudCfgTop.user : null;
      const cloudStoreTop = cloudCfgTop && cloudCfgTop.store ? cloudCfgTop.store : null;
      const displayUserName = (acc.userName || '').trim() || (cloudUserTop && cloudUserTop.displayName) || '店长';
      const displayRole = cloudUserTop && typeof getCloudRoleLabel === 'function'
        ? getCloudRoleLabel(cloudUserTop.role)
        : (acc.role || '店长');
      const displayStoreName = (cloudStoreTop && cloudStoreTop.name) || acc.storeName || '我的奶茶铺';
      const displayAccount = (cloudUserTop && cloudUserTop.username) || acc.phone || '未绑定';
      const usableStoreCount = cloudCfgTop && Array.isArray(cloudCfgTop.stores)
        ? cloudCfgTop.stores.filter((s) => s && !s.deletedAt && s.status !== 'archived' && s.status !== 'disabled').length
        : 0;
      const accountCard = cloudSignedTop
        ? `
          <div class="card glass-strong overflow-hidden">
            <button type="button" data-action="edit-account" class="p-4 w-full text-left btn-tap flex items-center gap-3.5 relative">
              <div class="glass-icon-badge w-14 h-14 rounded-full flex items-center justify-center text-white text-xl font-bold shrink-0 overflow-hidden relative z-10">${renderAvatarContent({ ...acc, userName: displayUserName })}</div>
              <div class="min-w-0 flex-1 relative z-10">
                <div class="flex items-center gap-2 flex-wrap">
                  <h2 class="text-[17px] font-bold truncate">${escapeHtml(displayUserName)}</h2>
                  <span class="glass-chip text-[11px] px-2 py-0.5 rounded-full font-semibold" style="color: var(--accent-deep);">${escapeHtml(displayRole)}</span>
                </div>
                <p class="text-[12.5px] truncate mt-0.5" style="color: var(--muted);">${escapeHtml(displayStoreName)}</p>
                <p class="text-[11.5px] truncate mt-0.5" style="color: var(--muted);">账号：${escapeHtml(displayAccount)}</p>
              </div>
              ${offlineMsg ? `<span role="button" tabindex="0" data-action="show-cloud-offline-info" title="${escapeHtml(offlineMsg)}" aria-label="${escapeHtml(offlineMsg)}" class="cloud-offline-icon-btn shrink-0 relative z-10"><i data-lucide="wifi-off" class="w-3.5 h-3.5"></i></span>` : ''}
              <i data-lucide="chevron-right" class="w-5 h-5 shrink-0 relative z-10" style="color: var(--muted);"></i>
            </button>
            ${usableStoreCount > 1 ? `
            <button type="button" data-action="open-store-switcher" class="w-full px-4 py-3 text-left btn-tap flex items-center gap-3 relative" style="border-top: 1px solid rgba(120,120,128,0.14);">
              <span class="w-7 h-7 rounded-lg flex items-center justify-center shrink-0" style="background: rgba(20,184,166,0.14); color: #0F766E;"><i data-lucide="arrow-left-arrow-right" class="w-4 h-4"></i></span>
              <span class="text-[14px] font-semibold flex-1">切换门店</span>
              <span class="text-[13px] truncate max-w-[45%]" style="color: var(--muted);">${escapeHtml(displayStoreName)}</span>
              <i data-lucide="chevrons-up-down" class="w-4 h-4 shrink-0" style="color: var(--muted);"></i>
            </button>` : ''}
          </div>
        `
        : `
          <div class="card glass-strong p-5 text-center space-y-3">
            <div class="w-14 h-14 mx-auto rounded-full flex items-center justify-center glass-chip relative z-10" style="color: var(--muted);">
              <i data-lucide="user-round" class="w-7 h-7"></i>
            </div>
            <div class="relative z-10">
              <h2 class="text-[16px] font-bold">当前未登录</h2>
              <p class="text-[12px] mt-1" style="color: var(--muted);">登录后可显示门店与员工身份，便于交接班管理。</p>
            </div>
            <button type="button" data-action="open-login" class="btn-tap glass-pill-btn relative z-10 w-full py-2.5 rounded-full text-[14px] font-bold text-white">立即登录 / 绑定门店</button>
          </div>
        `;

      const statsCard = `
        <div class="card glass profile-stats-card">
          <div class="profile-stat-col">
            <p class="text-[11px] font-medium" style="color: var(--muted);">配方数</p>
            <p class="text-[22px] font-bold mt-0.5">${state.recipes.length}</p>
          </div>
          <span class="profile-stat-divider" aria-hidden="true"></span>
          <div class="profile-stat-col">
            <p class="text-[11px] font-medium" style="color: var(--muted);">原料种数</p>
            <p class="text-[22px] font-bold mt-0.5">${state.inventory.length}</p>
          </div>
          <span class="profile-stat-divider" aria-hidden="true"></span>
          <div class="profile-stat-col">
            <p class="text-[11px] font-medium" style="color: var(--muted);">效期批次</p>
            <p class="text-[22px] font-bold mt-0.5">${state.batches.length}</p>
          </div>
        </div>
      `;

      const generalSettingsGroup = `
        <div class="profile-group-general space-y-1.5">
          <p class="profile-section-title">常规与外观</p>
          <div class="card glass overflow-hidden">
            <div class="settings-row relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="indigo">
                  <i data-lucide="contrast" class="w-4 h-4"></i>
                </div>
                <div class="min-w-0">
                  <p class="text-[14px] font-semibold">外观主题</p>
                </div>
              </div>
              <div class="theme-segmented" role="group" aria-label="外观主题">
                ${[
                  { value: 'auto', label: '自动' },
                  { value: 'light', label: '浅色' },
                  { value: 'dark', label: '深色' }
                ].map(opt => {
                  const active = getThemeMode() === opt.value;
                  return `<button type="button" data-theme-mode="${opt.value}" class="theme-seg-btn btn-tap ${active ? 'is-active' : ''}" aria-pressed="${active ? 'true' : 'false'}">${opt.label}</button>`;
                }).join('')}
              </div>
            </div>

            <div class="settings-row relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="amber">
                  <i data-lucide="bell-ring" class="w-4 h-4"></i>
                </div>
                <div class="min-w-0">
                  <p class="text-[14px] font-semibold">临期提醒阈值</p>
                </div>
              </div>
              ${renderSelectShell({
                id: 'setting-warn-minutes',
                compact: true,
                selected: String(warnMins),
                options: [
                  { value: '15', label: '提前 15 分钟' },
                  { value: '30', label: '提前 30 分钟' },
                  { value: '60', label: '提前 1 小时' },
                  { value: '120', label: '提前 2 小时' },
                  { value: '240', label: '提前 4 小时' },
                  { value: '480', label: '提前 8 小时' },
                  { value: '720', label: '提前 12 小时' },
                  { value: '1440', label: '提前 24 小时' }
                ]
              })}
            </div>

            <div class="settings-row relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="pink">
                  <i data-lucide="image" class="w-4 h-4"></i>
                </div>
                <div class="min-w-0">
                  <p class="text-[14px] font-semibold">更换背景照片</p>
                </div>
              </div>
              <div class="flex items-center gap-1.5 shrink-0">
                ${sanitizeAvatarUrl(state.settings && state.settings.customBg) ? `<button type="button" data-action="clear-bg-image" class="btn-tap glass-chip px-2.5 py-1.5 rounded-full text-[12px] font-semibold" style="color: var(--muted);">恢复默认</button>` : ''}
                <button type="button" data-action="pick-bg-image" class="btn-tap glass-chip px-2.5 py-1.5 rounded-full text-[12px] font-semibold" style="color: var(--accent-deep);">选择图片</button>
              </div>
            </div>

            <div class="settings-row relative z-10 flex-wrap">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="accent">
                  <i data-lucide="palette" class="w-4 h-4"></i>
                </div>
                <div class="min-w-0">
                  <p class="text-[14px] font-semibold">自定义主题色</p>
                </div>
              </div>
              <div class="flex items-center gap-1.5 flex-wrap justify-end shrink-0">
                ${[
                  { hex: '', color: '#007AFF', label: '默认蓝' },
                  { hex: '#C86D2D', color: '#C86D2D', label: '琥珀橙' },
                  { hex: '#2F7D5B', color: '#2F7D5B', label: '茶韵青' },
                  { hex: '#C2416C', color: '#C2416C', label: '洛神粉' },
                  { hex: '#6D4CC2', color: '#6D4CC2', label: '香芋紫' },
                  { hex: '#4A433D', color: '#4A433D', label: '焙茶灰' }
                ].map(p => {
                  const cur = sanitizeAccentColor(state.settings && state.settings.accentColor);
                  const active = cur === p.hex;
                  return `<button type="button" data-accent-preset="${p.hex}" title="${p.label}" aria-label="${p.label}" class="accent-swatch btn-tap ${active ? 'is-active' : ''}" style="background:${p.color};"></button>`;
                }).join('')}
                <div class="accent-picker-btn btn-tap glass-chip px-2 py-1 rounded-full text-[11.5px] font-semibold inline-flex items-center gap-1 cursor-pointer relative overflow-hidden" style="color: var(--accent-deep);" title="自选颜色">
                  <span class="pointer-events-none">自选</span>
                  <input id="setting-accent-color" type="color" aria-label="自选主题色" value="${sanitizeAccentColor(state.settings && state.settings.accentColor) || '#007AFF'}" style="position:absolute;inset:0;width:100%;height:100%;opacity:0;cursor:pointer;border:0;padding:0;margin:0;" />
                </div>
                <button type="button" id="reset-accent-btn" class="btn-tap glass-chip px-2 py-1 rounded-full text-[11.5px] font-semibold ${sanitizeAccentColor(state.settings && state.settings.accentColor) ? '' : 'hidden'}" style="color: var(--muted);">恢复默认</button>
              </div>
            </div>
          </div>
        </div>
      `;

      const categorySettingsGroup = `
        <div class="profile-group-category space-y-1.5">
          <p class="profile-section-title">分类设置</p>
          <div class="card glass overflow-hidden">
            <button type="button" data-action="open-recipe-settings" class="settings-row w-full text-left btn-tap relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="accent">
                  <i data-lucide="tags" class="w-4 h-4"></i>
                </div>
                <div class="min-w-0">
                  <p class="text-[14px] font-semibold">配方设置·分类管理</p>
                </div>
              </div>
              <i data-lucide="chevron-right" class="w-4 h-4 shrink-0" style="color: var(--muted);"></i>
            </button>

            <button type="button" data-action="open-inventory-settings" class="settings-row w-full text-left btn-tap relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="emerald">
                  <i data-lucide="boxes" class="w-4 h-4"></i>
                </div>
                <div class="min-w-0">
                  <p class="text-[14px] font-semibold">仓库设置·分类管理</p>
                </div>
              </div>
              <i data-lucide="chevron-right" class="w-4 h-4 shrink-0" style="color: var(--muted);"></i>
            </button>

            <button type="button" data-action="open-prep-settings" class="settings-row w-full text-left btn-tap relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="amber">
                  <i data-lucide="chef-hat" class="w-4 h-4"></i>
                </div>
                <div class="min-w-0">
                  <p class="text-[14px] font-semibold">备料设置·分类管理</p>
                </div>
              </div>
              <i data-lucide="chevron-right" class="w-4 h-4 shrink-0" style="color: var(--muted);"></i>
            </button>
            ${(typeof isCloudSignedIn === 'function' && isCloudSignedIn() && typeof hasCloudPermission === 'function' && hasCloudPermission('brandSettingsWrite')) ? `
            <button type="button" data-action="open-material-catalog" class="settings-row w-full text-left btn-tap relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="blue">
                  <i data-lucide="package-search" class="w-4 h-4"></i>
                </div>
                <div class="min-w-0">
                  <p class="text-[14px] font-semibold">总部物料库</p>
                </div>
              </div>
              <div class="flex items-center gap-1.5 shrink-0">
                <span class="glass-chip px-2 py-0.5 rounded-full text-[11px] font-semibold" style="color: var(--muted);">${(typeof getMaterialCatalog === 'function' ? getMaterialCatalog().length : 0)} 项</span>
                <i data-lucide="chevron-right" class="w-4 h-4" style="color: var(--muted);"></i>
              </div>
            </button>` : ''}
          </div>
        </div>
      `;

      const printerCfg = getPrinterSettings();
      const printerReady = Boolean(printerCfg.sn);
      const printerBadgeText = printerReady
        ? (typeof getPrinterRegionLabel === 'function' ? `${getPrinterRegionLabel(printerCfg.region)}` : '已配置')
        : '未配置';

      const aiCfg = getAiSettings();
      const aiReady = aiCfg.enabled && Boolean(aiCfg.apiKey);

      const printerGroup = `
        <div class="profile-group-printer space-y-1.5">
          <p class="profile-section-title">打印与 AI</p>
          <div class="card glass overflow-hidden">
            <button type="button" data-action="open-printer-settings" class="settings-row w-full text-left btn-tap relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="amber">
                  <i data-lucide="printer" class="w-4 h-4"></i>
                </div>
                <div class="min-w-0">
                  <p class="text-[14px] font-semibold">飞鹅云标签打印</p>
                </div>
              </div>
              <div class="flex items-center gap-1.5 shrink-0">
                <span class="glass-chip px-2 py-0.5 rounded-full text-[11px] font-semibold ${printerReady ? 'num-ok' : ''}" ${printerReady ? '' : 'style="color: var(--muted);"'}>${printerBadgeText}</span>
                <i data-lucide="chevron-right" class="w-4 h-4" style="color: var(--muted);"></i>
              </div>
            </button>

            <button type="button" data-action="open-ai-settings" class="settings-row w-full text-left btn-tap relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="purple">
                  <i data-lucide="sparkles" class="w-4 h-4"></i>
                </div>
                <div class="min-w-0">
                  <p class="text-[14px] font-semibold">AI 助手与模型</p>
                </div>
              </div>
              <div class="flex items-center gap-1.5 shrink-0">
                <span class="glass-chip px-2 py-0.5 rounded-full text-[11px] font-semibold ${aiReady ? 'num-ok' : ''}" ${aiReady ? '' : 'style="color: var(--muted);"'}>${aiReady ? '混合模式' : '离线模式'}</span>
                <i data-lucide="chevron-right" class="w-4 h-4" style="color: var(--muted);"></i>
              </div>
            </button>
          </div>
        </div>
      `;

      const webdavCfg = loadWebDavConfig();
      const webdavReady = Boolean(webdavCfg.serverUrl && webdavCfg.username && webdavCfg.password);
      const cloudCfg = typeof loadCloudConfig === 'function' ? loadCloudConfig() : { token: '', user: null, store: null, lastSyncAt: '' };
      const cloudSignedIn = typeof isCloudSignedIn === 'function' && isCloudSignedIn();
      const cloudCanPush = cloudSignedIn && !(typeof isCloudReadOnly === 'function' && isCloudReadOnly());
      const cloudReadOnly = cloudSignedIn && !cloudCanPush;
      const lockedCls = cloudReadOnly ? ' is-locked' : '';
      const lockedChevron = cloudReadOnly ? '<i data-lucide="lock" class="w-4 h-4 shrink-0" style="color: var(--muted);"></i>' : '<i data-lucide="chevron-right" class="w-4 h-4 shrink-0" style="color: var(--muted);"></i>';
      const cloudBrandRev = Number(cloudCfg.brandRev || 0);
      const cloudStoreRev = Number(cloudCfg.storeRev || cloudCfg.dataVersion || 0);
      const cloudHasConflict = cloudSignedIn && Number(cloudCfg.conflictVersion || 0) > 0;
      const cloudBusy = typeof isCloudSyncBusy === 'function' && isCloudSyncBusy();
      const cloudLastSyncShort = cloudCfg.lastSyncAt ? String(cloudCfg.lastSyncAt).slice(5) : '';
      const cloudSubText = !cloudSignedIn
        ? ''
        : cloudHasConflict
          ? '云端版本冲突 · 点击处理'
          : `品牌 v${cloudBrandRev} · 门店 v${cloudStoreRev} · ${cloudLastSyncShort || '尚未同步'}${cloudCfg.pendingPush ? ' · 待同步' : ''}`;

      const cloudSyncRow = cloudSignedIn
        ? `
            <div class="settings-row w-full flex items-center justify-between gap-2 relative z-10">
              <button type="button" data-action="open-cloud-settings" class="btn-tap flex items-center gap-2.5 min-w-0 flex-1 text-left">
                <span class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="blue">
                  <i data-lucide="refresh-cw" class="w-4 h-4"></i>
                </span>
                <span class="min-w-0">
                  <span class="block text-[14px] font-semibold">云同步</span>
                  <span class="block text-[11px] truncate" style="color: ${cloudHasConflict ? '#C81E1E' : (cloudCfg.pendingPush ? 'var(--warning-text, #B45309)' : 'var(--muted)')};">${escapeHtml(cloudSubText)}</span>
                </span>
              </button>
              <div class="flex items-center gap-1.5 shrink-0">
                <span data-cloud-sync-busy class="sync-spinner ${cloudBusy ? '' : 'hidden'}" aria-label="同步中"></span>
                <button type="button" data-action="cloud-manual-sync" data-cloud-sync-btn ${cloudBusy ? 'disabled' : ''} class="btn-tap glass-chip px-3 py-1 rounded-full text-[11.5px] font-semibold ${cloudBusy ? 'opacity-60' : ''}" style="color: var(--accent-deep);">同步</button>
                <button type="button" data-action="open-cloud-settings" aria-label="云同步选项" class="btn-tap glass-chip w-7 h-7 rounded-full inline-flex items-center justify-center" style="color: var(--muted);"><i data-lucide="more-horizontal" class="w-4 h-4"></i></button>
              </div>
            </div>
            ${cloudCanPush ? `
            <div class="settings-row w-full flex items-center justify-between gap-2 relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="blue">
                  <i data-lucide="cloud-upload" class="w-4 h-4"></i>
                </div>
                <div class="min-w-0">
                  <p class="text-[14px] font-semibold">自动同步</p>
                  <p class="text-[11px] truncate" style="color: var(--muted);">修改有权限的数据后自动推送</p>
                </div>
              </div>
              <button type="button" role="switch" aria-checked="${cloudCfg.autoSync !== false ? 'true' : 'false'}" data-action="cloud-toggle-auto-sync" class="ios-switch ${cloudCfg.autoSync !== false ? 'is-on' : ''} shrink-0">
                <span class="ios-switch-thumb"></span>
              </button>
            </div>` : ''}
          `
        : '';

      const dataSettingsGroup = `
        <div class="profile-group-data space-y-1.5">
          <p class="profile-section-title">数据管理</p>
          <div class="card glass overflow-hidden">
            ${cloudSyncRow}

            <button type="button" data-action="open-webdav-settings" class="settings-row w-full text-left btn-tap relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="indigo">
                  <i data-lucide="cloud" class="w-4 h-4"></i>
                </div>
                <div class="min-w-0">
                  <p class="text-[14px] font-semibold">WebDAV 云备份</p>
                  ${webdavCfg.lastBackupAt ? `<p class="text-[11px] truncate" style="color: var(--muted);">上次备份：${escapeHtml(webdavCfg.lastBackupAt)}</p>` : ''}
                </div>
              </div>
              <div class="flex items-center gap-1.5 shrink-0">
                <span class="glass-chip px-2 py-0.5 rounded-full text-[11px] font-semibold ${webdavReady ? 'num-ok' : ''}" ${webdavReady ? '' : 'style="color: var(--muted);"'}>${webdavReady ? '已配置' : '未配置'}</span>
                <i data-lucide="chevron-right" class="w-4 h-4" style="color: var(--muted);"></i>
              </div>
            </button>

            <button type="button" data-action="export-data" class="settings-row w-full text-left btn-tap relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="blue">
                  <i data-lucide="download" class="w-4 h-4"></i>
                </div>
                <div class="min-w-0">
                  <p class="text-[14px] font-semibold">导出数据备份</p>
                </div>
              </div>
              <i data-lucide="chevron-right" class="w-4 h-4 shrink-0" style="color: var(--muted);"></i>
            </button>

            <button type="button" data-action="import-merge-data" class="settings-row w-full text-left btn-tap relative z-10${lockedCls}">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="emerald">
                  <i data-lucide="file-plus-2" class="w-4 h-4"></i>
                </div>
                <div class="min-w-0">
                  <p class="text-[14px] font-semibold">增量导入数据</p>
                </div>
              </div>
              ${lockedChevron}
            </button>

            <button type="button" data-action="import-data" class="settings-row w-full text-left btn-tap relative z-10${lockedCls}">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="purple">
                  <i data-lucide="upload" class="w-4 h-4"></i>
                </div>
                <div class="min-w-0">
                  <p class="text-[14px] font-semibold">恢复数据备份（覆盖）</p>
                </div>
              </div>
              ${lockedChevron}
            </button>

            <button type="button" data-action="confirm-reset" class="settings-row w-full text-left btn-tap relative z-10${lockedCls}">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="red">
                  <i data-lucide="trash-2" class="w-4 h-4"></i>
                </div>
                <div class="min-w-0">
                  <p class="text-[14px] font-semibold num-danger">清空所有数据</p>
                </div>
              </div>
              ${lockedChevron}
            </button>
          </div>
        </div>
      `;

      const readOnlyNote = cloudReadOnly
        ? `<p class="text-[11.5px] leading-relaxed px-1 pt-1" style="color: var(--muted);">当前账号为只读权限：可查看与导出数据，导入、恢复与清空已被锁定。</p>`
        : '';

      const aboutGroup = `
        <div class="profile-group-about space-y-1.5">
          <p class="profile-section-title">关于</p>
          <div class="card glass overflow-hidden">
            <div class="settings-row relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="accent">
                  <i data-lucide="info" class="w-4 h-4"></i>
                </div>
                <div class="min-w-0">
                  <p class="text-[14px] font-semibold">Tea Space</p>
                </div>
              </div>
              <span class="glass-chip shrink-0 px-2.5 py-1 rounded-full text-[12px] font-semibold" style="color: var(--accent-deep);">v${escapeHtml(APP_VERSION)}</span>
            </div>

            <button type="button" data-action="check-update" class="settings-row w-full text-left btn-tap relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="green">
                  <i data-lucide="refresh-cw" class="w-4 h-4"></i>
                </div>
                <div class="min-w-0">
                  <p class="text-[14px] font-semibold">检查更新</p>
                </div>
              </div>
              <i data-lucide="chevron-right" class="w-4 h-4 shrink-0" style="color: var(--muted);"></i>
            </button>
          </div>
        </div>
      `;

      container.innerHTML = accountCard + statsCard + generalSettingsGroup + categorySettingsGroup + printerGroup + dataSettingsGroup + readOnlyNote + aboutGroup;

      const syncAccentUI = (hex) => {
        const clean = sanitizeAccentColor(hex);
        container.querySelectorAll('[data-accent-preset]').forEach(el => {
          el.classList.toggle('is-active', sanitizeAccentColor(el.getAttribute('data-accent-preset')) === clean);
        });
        const picker = document.getElementById('setting-accent-color');
        if (picker && picker.value.toUpperCase() !== (clean || '#007AFF')) {
          picker.value = clean || '#007AFF';
        }
        const resetBtn = document.getElementById('reset-accent-btn');
        if (resetBtn) resetBtn.classList.toggle('hidden', !clean);
      };

      container.querySelectorAll('[data-accent-preset]').forEach(btn => {
        btn.addEventListener('click', () => {
          const hex = sanitizeAccentColor(btn.getAttribute('data-accent-preset'));
          state.settings.accentColor = hex;
          saveState();
          applyTheme();
          syncAccentUI(hex);
          if (typeof markUserSyncPending === 'function') markUserSyncPending('accentColor');
          if (typeof cloudUpdateUserPrefs === 'function') {
            cloudUpdateUserPrefs({ accentColor: hex }).catch(() => {});
          }
          showToast(hex ? '已更换主题色' : '已恢复默认主题色');
        });
      });

      const accentInput = document.getElementById('setting-accent-color');
      if (accentInput) {
        accentInput.addEventListener('input', (e) => {
          const hex = sanitizeAccentColor(e.target.value);
          if (!hex) return;
          state.settings.accentColor = hex;
          applyTheme();
          syncAccentUI(hex);
        });
        accentInput.addEventListener('change', (e) => {
          const hex = sanitizeAccentColor(e.target.value);
          if (!hex) return;
          state.settings.accentColor = hex;
          saveState();
          applyTheme();
          syncAccentUI(hex);
          if (typeof markUserSyncPending === 'function') markUserSyncPending('accentColor');
          if (typeof cloudUpdateUserPrefs === 'function') {
            cloudUpdateUserPrefs({ accentColor: hex }).catch(() => {});
          }
          showToast('已更换主题色');
        });
      }

      const resetAccentBtn = document.getElementById('reset-accent-btn');
      if (resetAccentBtn) {
        resetAccentBtn.addEventListener('click', () => {
          state.settings.accentColor = '';
          saveState();
          applyTheme();
          syncAccentUI('');
          if (typeof markUserSyncPending === 'function') markUserSyncPending('accentColor');
          if (typeof cloudUpdateUserPrefs === 'function') {
            cloudUpdateUserPrefs({ accentColor: '' }).catch(() => {});
          }
          showToast('已恢复默认主题色');
        });
      }

      container.querySelectorAll('[data-theme-mode]').forEach(btn => {
        btn.addEventListener('click', () => {
          const mode = btn.getAttribute('data-theme-mode');
          const nextMode = (mode === 'light' || mode === 'dark') ? mode : 'auto';
          if (state.settings.themeMode === nextMode) return;
          state.settings.themeMode = nextMode;
          saveState();
          applyTheme();
          render();
          if (typeof markUserSyncPending === 'function') markUserSyncPending('themeMode');
          if (typeof cloudUpdateUserPrefs === 'function') {
            cloudUpdateUserPrefs({ themeMode: state.settings.themeMode }).catch(() => {});
          }
          const label = state.settings.themeMode === 'auto' ? '跟随系统' : (state.settings.themeMode === 'dark' ? '深色模式' : '浅色模式');
          showToast(`外观已切换为：${label}`);
        });
      });

      const warnSelect = document.getElementById('setting-warn-minutes');
      if (warnSelect) {
        warnSelect.addEventListener('change', (e) => {
          state.settings.expiryWarningMinutes = Number(e.target.value) || 60;
          saveState();
          render();
          showToast(`已设为到期前 ${formatWarnThreshold(state.settings.expiryWarningMinutes)} 提醒`);
        });
      }
    }

    function updateAvatarPreview(userNameFallback) {
      const box = document.getElementById('account-avatar-preview');
      const clearBtn = document.getElementById('clear-avatar-btn');
      const safeAvatar = sanitizeAvatarUrl(draftAvatar);
      if (box) {
        if (safeAvatar) {
          box.innerHTML = `<img src="${safeAvatar}" alt="头像预览" class="w-full h-full object-cover" />`;
        } else {
          box.textContent = String(userNameFallback || '茶').slice(0, 1);
        }
      }
      if (clearBtn) {
        clearBtn.classList.toggle('hidden', !safeAvatar);
      }
    }

    function openAccountModal(mode) {
      const isEdit = mode !== 'login';
      const title = document.getElementById('modal-title');
      const form = document.getElementById('modal-form');
      const acc = state.account || DEFAULT_STATE.account;

      draftAvatar = sanitizeAvatarUrl(acc.avatar);
      form.dataset.mode = 'account';
      title.textContent = isEdit ? '门店与账号' : '登录 / 绑定门店';
      const subtitleText = `${acc.storeName || '未绑定门店'} · ${acc.phone || '未绑定账号'}`;
      form.innerHTML = `
        <div class="account-hero">
          <button type="button" data-action="pick-avatar" class="account-avatar-btn btn-tap" aria-label="更换头像">
            <div id="account-avatar-preview" class="account-avatar-lg glass-icon-badge">${renderAvatarContent({ userName: acc.userName, avatar: draftAvatar })}</div>
            <span class="account-avatar-cam-badge">
              <i data-lucide="camera" class="w-3.5 h-3.5"></i>
            </span>
          </button>
          <input id="avatar-file-input" type="file" accept="image/*" class="hidden" />
          <h3 id="account-hero-name" class="text-[20px] font-bold tracking-tight mt-3">${escapeHtml(acc.userName || '未设置昵称')}</h3>
          <p id="account-hero-subtitle" class="text-[13px] mt-0.5 truncate max-w-full" style="color: var(--muted);">${escapeHtml(subtitleText)}</p>
          <button id="clear-avatar-btn" type="button" data-action="clear-avatar" class="btn-tap glass-chip px-3 py-1 rounded-full text-[11.5px] font-semibold mt-2 ${draftAvatar ? '' : 'hidden'}" style="color: var(--muted);">恢复默认头像</button>
        </div>

        <div class="account-group-card">
          <div class="account-group-row">
            <div class="account-row-label-wrap">
              <span class="account-row-icon" style="background: #3B82F6;">
                <i data-lucide="store" class="w-4 h-4"></i>
              </span>
              <span class="text-[14px] font-semibold">门店名称</span>
            </div>
            <input id="account-store-input" name="storeName" required value="${escapeHtml(acc.storeName || '')}" placeholder="例如：南岸奶茶铺" class="account-row-input" />
          </div>

          <div class="account-group-row">
            <div class="account-row-label-wrap">
              <span class="account-row-icon" style="background: #10B981;">
                <i data-lucide="user-round" class="w-4 h-4"></i>
              </span>
              <span class="text-[14px] font-semibold">店员昵称</span>
            </div>
            <input id="account-username-input" name="userName" required value="${escapeHtml(acc.userName || '')}" placeholder="例如：小茶" class="account-row-input" />
          </div>

          <div class="account-group-row">
            <div class="account-row-label-wrap">
              <span class="account-row-icon" style="background: #8B5CF6;">
                <i data-lucide="badge-check" class="w-4 h-4"></i>
              </span>
              <span class="text-[14px] font-semibold">职位角色</span>
            </div>
            ${(typeof isCloudSignedIn === 'function' && isCloudSignedIn() && typeof loadCloudConfig === 'function' && loadCloudConfig().user)
              ? `<span class="text-[14px]" style="color: var(--muted);">${escapeHtml(typeof getCloudRoleLabel === 'function' ? getCloudRoleLabel(loadCloudConfig().user.role) : (acc.role || '店长'))}</span><input type="hidden" name="role" value="${escapeHtml(acc.role || '店长')}" />`
              : `<div class="account-row-select-wrap">
              ${renderSelectShell({
                name: 'role',
                compact: true,
                selected: acc.role,
                options: ['店长', '调茶师', '仓管员', '兼职']
              })}
            </div>`}
          </div>

          <div class="account-group-row">
            <div class="account-row-label-wrap">
              <span class="account-row-icon" style="background: #F59E0B;">
                <i data-lucide="phone" class="w-4 h-4"></i>
              </span>
              <span class="text-[14px] font-semibold">联系电话</span>
            </div>
            <input id="account-phone-input" name="phone" type="tel" inputmode="tel" autocomplete="tel" value="${escapeHtml(acc.phone || '')}" placeholder="例如：138****6620" class="account-row-input" />
          </div>
        </div>

        <button type="submit" class="btn-tap glass-pill-btn w-full py-3 rounded-full text-[14px] font-bold text-white">${isEdit ? '保存资料' : '确认登录'}</button>
        ${(isEdit && typeof isCloudSignedIn === 'function' && isCloudSignedIn()) ? (() => {
          const cloudCfgAcc = loadCloudConfig();
          const accBrandOwner = typeof isCloudBrandOwner === 'function' && isCloudBrandOwner();
          const accCanManageMembers = typeof hasCloudPermission === 'function' && hasCloudPermission('memberManage');
          const accCanCreateStore = typeof hasCloudPermission === 'function' && hasCloudPermission('storeCreate');
          const accCanBrandManage = accBrandOwner; // 停用/恢复门店仅总账号 role，brandManage 覆盖不算
          const accStores = Array.isArray(cloudCfgAcc.stores) ? cloudCfgAcc.stores : [];
          const accCurStoreId = (cloudCfgAcc.store && cloudCfgAcc.store.storeId) || '';
          const accBrandName = (cloudCfgAcc.brand && cloudCfgAcc.brand.name) || '';
          const accUser = cloudCfgAcc.user || {};
          const accCurStore = accStores.find((st) => st.storeId === accCurStoreId) || cloudCfgAcc.store || {};
          const accCanRenameCurrentStore = typeof hasCloudPermission === 'function' && hasCloudPermission('storeManage');
          const storesHtml = `
            <div class="variant-editor-card space-y-2 mt-2.5">
              <div class="flex items-center justify-between gap-2">
                <p class="text-[13px] font-bold">门店管理</p>
                ${accBrandName ? `<span class="glass-chip px-2 py-0.5 rounded-full text-[10.5px] font-semibold truncate max-w-[140px]" style="color: var(--muted);">${escapeHtml(accBrandName)}</span>` : ''}
              </div>
              <p class="text-[12px]" style="color: var(--muted);">当前门店：<strong style="color: var(--ink);">${escapeHtml(accCurStore.name || '未命名门店')}</strong>${accBrandName ? ` · 品牌：${escapeHtml(accBrandName)}` : ''}</p>
              <div class="space-y-1.5">
                ${accStores.filter((st) => !st.deletedAt).map(st => {
                  const sid = st.storeId || '';
                  const isCurrent = sid === accCurStoreId;
                  const disabled = st.status === 'archived' || st.status === 'disabled';
                  const canRename = accBrandOwner || (isCurrent && accCanRenameCurrentStore);
                  return `
                    <div class="flex items-center justify-between gap-2 py-2 border-t" style="border-color: rgba(120,120,128,0.14);">
                      <div class="min-w-0 flex-1">
                        <div class="flex items-center gap-1.5 flex-wrap">
                          <p class="text-[13px] font-semibold truncate">${escapeHtml(st.name || '未命名门店')}</p>
                          ${isCurrent ? `<span class="glass-chip px-1.5 py-0.5 rounded-full text-[10px] font-semibold num-ok">当前</span>` : ''}
                          ${disabled ? `<span class="status-badge status-danger text-[10px] px-1.5 py-0.5 font-semibold">已停用</span>` : ''}
                        </div>
                      </div>
                      <div class="flex items-center gap-1.5 shrink-0 flex-wrap justify-end">
                        ${!isCurrent && !disabled ? `<button type="button" data-action="cloud-switch-store" data-store-id="${escapeHtml(sid)}" class="btn-tap glass-chip px-2.5 py-1 rounded-full text-[11px] font-semibold" style="color: var(--accent-deep);">切换</button>` : ''}
                        ${canRename ? `<button type="button" data-action="cloud-open-rename-store" data-store-id="${escapeHtml(sid)}" data-store-name="${escapeHtml(st.name || '')}" class="btn-tap glass-chip px-2 py-1 rounded-full text-[11px] font-semibold" style="color: var(--muted);">改名</button>` : ''}
                        ${accCanBrandManage ? `<button type="button" data-action="cloud-toggle-store-status" data-store-id="${escapeHtml(sid)}" data-next-status="${disabled ? 'active' : 'archived'}" class="btn-tap glass-chip px-2 py-1 rounded-full text-[11px] font-semibold ${disabled ? 'num-ok' : 'num-danger'}">${disabled ? '启用' : '停用'}</button>` : ''}
                        ${accBrandOwner ? `<button type="button" data-action="cloud-delete-store" data-store-id="${escapeHtml(sid)}" data-store-name="${escapeHtml(st.name || '')}" class="btn-tap glass-chip px-2 py-1 rounded-full text-[11px] font-semibold num-danger">删除</button>` : ''}
                      </div>
                    </div>
                  `;
                }).join('')}
              </div>
              ${accCanCreateStore ? `<button type="button" data-action="cloud-open-create-store" class="btn-tap glass-chip w-full py-2 rounded-full text-[12.5px] font-semibold inline-flex items-center justify-center gap-1" style="color: var(--accent-deep);"><i data-lucide="plus" class="w-3.5 h-3.5"></i> 新建门店</button>` : ''}
              ${accBrandOwner ? `
              <div class="grid grid-cols-3 gap-2">
                <button type="button" data-action="cloud-open-rename-brand" class="btn-tap glass-chip py-2 rounded-full text-[12px] font-semibold" style="color: var(--muted);">品牌改名</button>
                <button type="button" data-action="cloud-open-deleted-stores" class="btn-tap glass-chip py-2 rounded-full text-[12px] font-semibold" style="color: var(--muted);">已删除门店</button>
                <button type="button" data-action="cloud-open-audit-logs" class="btn-tap glass-chip py-2 rounded-full text-[12px] font-semibold" style="color: var(--muted);">审计日志</button>
              </div>` : ''}
            </div>
          `;
          return `
            <div class="variant-editor-card space-y-2 mt-3">
              <div class="flex items-center justify-between gap-2">
                <p class="text-[13px] font-bold">账号与安全</p>
                <span class="glass-chip px-2 py-0.5 rounded-full text-[11px] font-semibold" style="color: var(--muted);">${escapeHtml(accUser.username || '')}</span>
              </div>
              <div class="flex items-center justify-between gap-2 px-1 py-0.5">
                <span class="text-[12px]" style="color: var(--muted);">绑定邮箱</span>
                <span class="text-[12px] font-medium truncate" style="color: ${(accUser.emailVerified && accUser.email) ? 'var(--ink)' : 'var(--muted)'};">${escapeHtml((accUser.emailVerified && accUser.email) ? accUser.email : '未绑定邮箱')}</span>
              </div>
              <button type="button" data-action="cloud-open-bind-email" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13px] font-semibold" style="color: var(--accent-deep);">${(accUser.emailVerified && accUser.email) ? '更换绑定邮箱' : '绑定邮箱'}</button>
              <button type="button" data-action="cloud-open-change-pwd" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13px] font-semibold" style="color: var(--ink);">修改登录密码</button>
              <button type="button" data-action="cloud-open-delete-account" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13px] font-semibold num-danger">注销账号</button>
            </div>
            ${storesHtml}
            ${accCanManageMembers ? `
              <div class="variant-editor-card space-y-2 mt-2.5">
                <div class="flex items-center justify-between gap-2">
                  <p class="text-[13px] font-bold truncate">门店成员与角色 · ${escapeHtml(accCurStore.name || '当前门店')}</p>
                  <button type="button" data-action="cloud-refresh-members" class="btn-tap glass-chip px-2.5 py-1 rounded-full text-[11px] font-semibold inline-flex items-center gap-1" style="color: var(--accent-deep);">
                    <i data-lucide="refresh-cw" class="w-3 h-3"></i> 刷新
                  </button>
                </div>
                <div id="cloud-members-list">${typeof renderCloudMembersHtml === 'function' ? renderCloudMembersHtml(__cloudCachedMembers || [], accUser.userId) : ''}</div>
                <div class="grid grid-cols-2 gap-2">
                  <button type="button" data-action="cloud-open-create-member" class="btn-tap glass-chip py-2 rounded-full text-[12.5px] font-semibold inline-flex items-center justify-center gap-1" style="color: var(--accent-deep);">
                    <i data-lucide="user-plus" class="w-3.5 h-3.5"></i> 新增成员
                  </button>
                  <button type="button" data-action="cloud-open-add-membership" class="btn-tap glass-chip py-2 rounded-full text-[12.5px] font-semibold inline-flex items-center justify-center gap-1" style="color: var(--accent-deep);">
                    <i data-lucide="users" class="w-3.5 h-3.5"></i> 已有账号加店
                  </button>
                </div>
                ${accBrandOwner ? `<button type="button" data-action="cloud-open-transfer-owner" class="btn-tap glass-chip w-full py-2 rounded-full text-[12.5px] font-semibold" style="color: var(--muted);">转移品牌总账号</button>` : ''}
              </div>
            ` : ''}
          `;
        })() : ''}
        ${isEdit ? `<button type="button" data-action="logout-modal" class="btn-tap account-logout-link">退出登录 / 切换门店</button>` : ''}
      `;

      const fileInput = document.getElementById('avatar-file-input');
      if (fileInput) {
        fileInput.addEventListener('change', (ev) => {
          const file = ev.target.files && ev.target.files[0];
          if (!file || !file.type.startsWith('image/')) {
            showToast('请选择图片文件');
            return;
          }
          const reader = new FileReader();
          reader.onload = () => {
            const img = new Image();
            img.onload = () => {
              const size = 160;
              const canvas = document.createElement('canvas');
              canvas.width = size;
              canvas.height = size;
              const ctx = canvas.getContext('2d');
              const minSide = Math.min(img.width, img.height);
              const sx = (img.width - minSide) / 2;
              const sy = (img.height - minSide) / 2;
              ctx.drawImage(img, sx, sy, minSide, minSide, 0, 0, size, size);
              draftAvatar = sanitizeAvatarUrl(canvas.toDataURL('image/jpeg', 0.82));
              const nameInput = document.getElementById('account-username-input');
              updateAvatarPreview(nameInput ? nameInput.value : acc.userName);
              showToast('头像已选取，记得点击保存资料');
            };
            img.onerror = () => {
              showToast('图片读取失败，请换一张');
            };
            img.src = String(reader.result || '');
          };
          reader.readAsDataURL(file);
        });
      }

      const nameInput = document.getElementById('account-username-input');
      const storeInput = document.getElementById('account-store-input');
      const phoneInput = document.getElementById('account-phone-input');
      const heroName = document.getElementById('account-hero-name');
      const heroSub = document.getElementById('account-hero-subtitle');
      const syncHero = () => {
        if (heroName) heroName.textContent = (nameInput && nameInput.value.trim()) || '未设置昵称';
        if (heroSub) {
          const st = (storeInput && storeInput.value.trim()) || '未绑定门店';
          const ph = (phoneInput && phoneInput.value.trim()) || '未绑定账号';
          heroSub.textContent = `${st} · ${ph}`;
        }
      };
      if (nameInput) {
        nameInput.addEventListener('input', () => {
          syncHero();
          if (!sanitizeAvatarUrl(draftAvatar)) {
            updateAvatarPreview(nameInput.value);
          }
        });
      }
      if (storeInput) storeInput.addEventListener('input', syncHero);
      if (phoneInput) phoneInput.addEventListener('input', syncHero);

      showModal();
      if (window.lucide && typeof window.lucide.createIcons === 'function') {
        window.lucide.createIcons();
      }
      if (isEdit && typeof isCloudSignedIn === 'function' && isCloudSignedIn() && typeof hasCloudPermission === 'function' && hasCloudPermission('memberManage') && typeof cloudListMembers === 'function') {
        const curUser = loadCloudConfig().user || {};
        const req = cloudListMembers(typeof getCurrentCloudStoreId === 'function' ? getCurrentCloudStoreId() : undefined);
        req.then((res) => {
          const box = document.getElementById('cloud-members-list');
          if (box && res.ok && typeof renderCloudMembersHtml === 'function') {
            box.innerHTML = renderCloudMembersHtml(res.members, curUser.userId);
          }
        }).catch(() => {});
      }
    }

    let draftVariants = [];


    function openResetConfirmModal() {
      const isSigned = typeof isCloudSignedIn === 'function' && isCloudSignedIn();
      const cloudCfg = isSigned && typeof loadCloudConfig === 'function' ? loadCloudConfig() : null;
      const storeName = (cloudCfg && cloudCfg.store && cloudCfg.store.name) || '当前门店';
      const isOwner = isSigned && typeof isCloudOwner === 'function' && isCloudOwner();

      if (isOwner) {
        openConfirmDialog({
          title: '确认清空门店所有数据',
          message: `当前已登录云端门店「${storeName}」。此操作将清空所有配方、仓库、效期、备料、盘点草稿、背景图和 AI 对话记录，改动会自动同步覆盖云端所有设备。建议先导出备份。`,
          confirmText: '清空并同步',
          cancelText: '取消',
          icon: 'alert-triangle',
          input: {
            value: '',
            placeholder: '请输入「清空」确认',
            maxLength: 10,
            hint: '此操作会影响云端门店数据，输入 清空 后继续'
          },
          onConfirm: (rawInput) => {
            if (String(rawInput || '').trim() !== '清空') {
              showToast('未输入「清空」，已取消操作');
              return;
            }
            executeResetToSampleData();
            render();
            showToast('已清空所有数据（正在同步至云端）');
          }
        });
        return;
      }

      openConfirmDialog({
        title: '确认清空所有数据',
        message: '将清空本机离线模式的配方、仓库、效期、备料、盘点草稿、AI 对话与旧版遗留缓存。其他已登录门店与 WebDAV 备份配置不受影响。',
        confirmText: '清空',
        cancelText: '取消',
        icon: 'trash-2',
        onConfirm: () => {
          executeResetToSampleData();
          render();
          showToast('已清空所有数据并清理离线缓存');
        }
      });
    }

    function openCheckUpdateModal() {
      const title = document.getElementById('modal-title');
      const form = document.getElementById('modal-form');
      if (!title || !form) return;

      const isNative = typeof isOtaNativeSupported === 'function' && isOtaNativeSupported();
      const customUrl = typeof otaGetCustomManifestUrl === 'function' ? otaGetCustomManifestUrl() : '';
      const effectiveUrl = typeof otaGetManifestUrl === 'function' ? otaGetManifestUrl() : '';
      const applied = typeof otaGetAppliedMeta === 'function' ? otaGetAppliedMeta() : { sha256: '', version: '' };

      form.dataset.mode = 'check-update';
      delete form.dataset.editId;
      title.textContent = '关于与检查更新';
      form.innerHTML = `
        <div class="text-center space-y-2.5 pt-1">
          <div class="glass-icon-badge w-14 h-14 mx-auto rounded-[18px] flex items-center justify-center text-white">
            <i data-lucide="cup-soda" class="w-7 h-7"></i>
          </div>
          <div>
            <h3 class="text-[17px] font-bold tracking-tight">Tea Space</h3>
            <span class="glass-chip inline-block mt-1 px-2.5 py-0.5 rounded-full text-[12px] font-semibold" style="color: var(--accent-deep);">当前版本 v${escapeHtml(APP_VERSION)} · ${escapeHtml(APP_BUILD_DATE)}</span>
            <p id="ota-bundle-meta" class="text-[11.5px] mt-1" style="color: var(--muted);">${isNative ? '正在读取当前资源包信息…' : '当前为浏览器预览模式（热更新仅在 Capacitor App 内生效）'}</p>
            ${applied.version ? `<p class="text-[11px] mt-0.5" style="color: var(--muted);">已记录热更新：${escapeHtml(applied.version)}${applied.sha256 ? ` · ${escapeHtml(applied.sha256.slice(0, 8))}` : ''}</p>` : ''}
          </div>
        </div>
        <div id="ota-status-box" class="variant-editor-card space-y-2 text-[13px] leading-relaxed">
          <p style="color: var(--muted);">正在检查新版本…</p>
        </div>
        <button type="button" data-action="ota-download-apply" id="ota-apply-btn" class="hidden btn-tap glass-pill-btn w-full py-3 rounded-full text-[14px] font-bold text-white">立即更新</button>
        <div class="flex items-center gap-2">
          <button type="button" data-action="ota-save-and-check" class="btn-tap glass-chip flex-1 py-2.5 rounded-full text-[13px] font-semibold inline-flex items-center justify-center gap-1.5" style="color: var(--accent-deep);">
            <i data-lucide="refresh-cw" class="w-3.5 h-3.5"></i> 重新检查
          </button>
          ${isNative ? `<button type="button" data-action="ota-reset-builtin" id="ota-reset-btn" class="btn-tap glass-chip hidden px-3.5 py-2.5 rounded-full text-[12.5px] font-semibold" style="color: var(--muted);">恢复内置</button>` : ''}
        </div>
        <details class="variant-editor-card text-[12.5px]">
          <summary class="cursor-pointer font-semibold select-none" style="color: var(--muted);">高级：自定义更新源（可选）</summary>
          <div class="space-y-2 pt-2.5">
            <input id="ota-manifest-url-input" type="url" value="${escapeHtml(customUrl)}" placeholder="留空使用官方 GitHub Release 更新源" autocomplete="off" class="glass-input w-full text-[12px]" />
            <p class="text-[11px] leading-relaxed" style="color: var(--muted);">默认使用官方最新 Release 清单，留空点击「重新检查」即可恢复默认。</p>
          </div>
        </details>
        <button type="submit" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13.5px] font-semibold" style="color: var(--ink);">关闭</button>
      `;
      showModal();
      if (window.lucide && typeof window.lucide.createIcons === 'function') {
        window.lucide.createIcons();
      }
      if (isNative && typeof otaGetCurrentBundle === 'function') {
        otaGetCurrentBundle().then((info) => {
          const metaEl = document.getElementById('ota-bundle-meta');
          const resetBtn = document.getElementById('ota-reset-btn');
          if (metaEl) {
            metaEl.textContent = info.isBuiltin
              ? '当前运行：内置资源包（builtin）'
              : `当前运行：热更新包 ${info.version || info.id}`;
          }
          if (resetBtn) resetBtn.classList.toggle('hidden', info.isBuiltin);
        });
      }
      if (effectiveUrl && typeof runOtaCheckUI === 'function') {
        runOtaCheckUI(effectiveUrl);
      } else {
        const box = document.getElementById('ota-status-box');
        if (box) {
          box.innerHTML = `<p style="color: var(--muted);">尚未配置默认更新源地址，请在下方「高级：自定义更新源」中填入 <code>update-manifest.json</code> 的 HTTPS 链接。</p>`;
        }
      }
    }

    async function runOtaCheckUI(url) {
      const box = document.getElementById('ota-status-box');
      const applyBtn = document.getElementById('ota-apply-btn');
      if (applyBtn) applyBtn.classList.add('hidden');
      if (box) {
        box.innerHTML = `<p style="color: var(--muted);">正在检查新版本…</p>`;
      }
      const res = await otaCheckForUpdate(url);
      if (!box) return;
      if (!res.ok) {
        box.innerHTML = `<p class="font-semibold" style="color: var(--ink);">检查结果</p><p style="color: var(--muted);">${escapeHtml(res.reason || '检查失败')}</p>`;
        return;
      }
      const m = res.manifest;
      const verLabel = m.bundleVersion || m.appVersion;
      if (!res.hasUpdate) {
        box.innerHTML = `
          <p class="font-semibold num-ok">已是最新版本（${escapeHtml(verLabel)}）</p>
          ${m.publishedAt ? `<p class="text-[12px]" style="color: var(--muted);">发布时间：${escapeHtml(m.publishedAt)}</p>` : ''}
        `;
        return;
      }
      const isNative = typeof isOtaNativeSupported === 'function' && isOtaNativeSupported();
      box.innerHTML = `
        <p class="font-semibold" style="color: var(--accent-deep);">发现可用热更新：${escapeHtml(verLabel)}</p>
        ${m.publishedAt ? `<p class="text-[12px]" style="color: var(--muted);">发布时间：${escapeHtml(m.publishedAt)}</p>` : ''}
        ${m.sha256 ? `<p class="text-[11.5px] font-mono break-all" style="color: var(--muted);">SHA-256：${escapeHtml(m.sha256.slice(0, 16))}…</p>` : ''}
        ${!isNative ? `<p class="text-[12px]" style="color: var(--muted);">请在 Capacitor App 内点击下载并应用。</p>` : ''}
      `;
      if (applyBtn && isNative) {
        applyBtn.textContent = `下载并应用 ${verLabel}`;
        applyBtn.classList.remove('hidden');
      }
    }

    function readDraftPrinterFromForm() {
      const form = document.getElementById('modal-form');
      if (!form) return getPrinterSettings();
      const prev = getPrinterSettings();
      const fd = new FormData(form);
      const region = fd.get('region') === 'intl' ? 'intl' : 'cn';
      const user = fd.has('user') ? String(fd.get('user') || '').trim() : prev.user;
      const ukey = fd.has('ukey') ? String(fd.get('ukey') || '').trim() : prev.ukey;
      const rawApiUrl = fd.has('apiUrl') ? String(fd.get('apiUrl') || '').trim() : '';
      const defaultNodeUrl = typeof FEIE_REGION_URLS !== 'undefined' ? FEIE_REGION_URLS[region] : undefined;
      return sanitizePrinterSettings({
        enabled: true,
        region,
        apiUrl: rawApiUrl || defaultNodeUrl,
        user,
        ukey,
        sn: fd.get('sn'),
        paperWidth: fd.get('paperWidth'),
        paperHeight: fd.get('paperHeight'),
        direction: fd.get('direction'),
        copies: fd.get('copies')
      });
    }

    function openPrinterSettingsModal() {
      const title = document.getElementById('modal-title');
      const form = document.getElementById('modal-form');
      if (!title || !form) return;
      const cfg = getPrinterSettings();
      const cloudSigned = typeof isCloudSignedIn === 'function' && isCloudSignedIn();
      const canBindPrinter = !cloudSigned || (typeof hasCloudPermission === 'function' && hasCloudPermission('printerBind'));
      const canPrintLabel = !cloudSigned || (typeof hasCloudPermission === 'function' && hasCloudPermission('labelPrint'));
      const canEditBinding = canBindPrinter;
      const region = cfg.region === 'intl' ? 'intl' : 'cn';
      const hasDirectCreds = Boolean(cfg.user && cfg.ukey);
      const customApiUrl = (typeof FEIE_REGION_URLS !== 'undefined' && cfg.apiUrl !== FEIE_REGION_URLS.cn && cfg.apiUrl !== FEIE_REGION_URLS.intl) ? cfg.apiUrl : '';

      form.dataset.mode = 'printer-settings';
      delete form.dataset.editId;
      title.textContent = '飞鹅云打印机';
      form.innerHTML = `
        <div class="variant-editor-card space-y-1 text-[12px] leading-relaxed" style="color: var(--muted);">
          <p class="font-semibold" style="color: var(--ink);">云端托管打印</p>
          <p>${cloudSigned ? '开发者账号已托管在云端，只需选择节点并填写本门店打印机编号 SN（首次绑定填 KEY 识别码）即可使用。配置会随当前门店自动同步。' : '请先登录门店账号后绑定与使用飞鹅云打印机。'}</p>
        </div>
        <div>
          <div class="flex items-center justify-between mb-1">
            <label class="field-label" style="margin-bottom:0;">接口节点</label>
            ${canEditBinding ? `<button type="button" data-action="toggle-printer-direct" aria-label="应急直连" title="应急直连" class="btn-tap glass-chip w-7 h-7 rounded-full inline-flex items-center justify-center shrink-0" style="color: ${hasDirectCreds ? 'var(--accent-deep)' : 'var(--muted)'};">
              <i data-lucide="key-round" class="w-3.5 h-3.5"></i>
            </button>` : ''}
          </div>
          <input id="printer-region-input" type="hidden" name="region" value="${region}" />
          <div class="grid grid-cols-2 gap-1.5 p-1 rounded-full" style="background: rgba(120,120,128,0.14);">
            <button type="button" data-action="printer-region" data-region="cn" class="btn-tap py-1.5 rounded-full text-[13px] font-semibold ${region === 'cn' ? 'glass-pill-btn text-white' : ''}" ${region === 'cn' ? '' : 'style="color: var(--muted);"'}>国内节点</button>
            <button type="button" data-action="printer-region" data-region="intl" class="btn-tap py-1.5 rounded-full text-[13px] font-semibold ${region === 'intl' ? 'glass-pill-btn text-white' : ''}" ${region === 'intl' ? '' : 'style="color: var(--muted);"'}>国际节点</button>
          </div>
        </div>
        ${canEditBinding ? `<div id="printer-direct-panel" class="hidden variant-editor-card space-y-2.5">
          <div>
            <label class="field-label">USER</label>
            <input name="user" value="${escapeHtml(cfg.user)}" placeholder="飞鹅云账号" autocomplete="off" autocapitalize="none" autocorrect="off" spellcheck="false" class="glass-input w-full text-[13px]" />
          </div>
          <div>
            <label class="field-label">UKEY</label>
            <input name="ukey" type="password" value="${escapeHtml(cfg.ukey)}" placeholder="飞鹅云密钥（仅本机）" autocomplete="off" class="glass-input w-full text-[13px]" />
          </div>
          <div>
            <label class="field-label">API URL</label>
            <input id="printer-api-url-input" name="apiUrl" type="url" value="${escapeHtml(customApiUrl)}" placeholder="${escapeHtml(typeof FEIE_REGION_URLS !== 'undefined' ? FEIE_REGION_URLS[region] : '')}" autocomplete="off" class="glass-input w-full text-[12px]" />
          </div>
        </div>` : ''}
        <div>
          <label class="field-label">打印机编号 SN *</label>
          <input id="printer-sn-input" name="sn" required ${canEditBinding ? '' : 'readonly'} value="${escapeHtml(cfg.sn)}" placeholder="例如：921500001" autocomplete="off" class="glass-input w-full" />
        </div>
        ${canBindPrinter ? `
        <div>
          <label class="field-label">识别码 KEY（仅绑定用，不保存在本地）</label>
          <input id="printer-key-input" name="bindKey" type="password" value="" placeholder="机身底部标签上的 KEY 识别码" autocomplete="off" class="glass-input w-full" />
        </div>
        <button type="button" data-action="bind-feie-printer" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13px] font-semibold inline-flex items-center justify-center gap-1.5" style="color: var(--accent-deep);">
          <i data-lucide="link" class="w-3.5 h-3.5"></i> 绑定并测试连接
        </button>
        ` : ''}
        <div class="grid grid-cols-2 gap-3">
          <div>
            <label class="field-label">标签宽度 (mm)</label>
            <input name="paperWidth" type="number" min="20" max="120" step="1" required value="${escapeHtml(cfg.paperWidth)}" class="glass-input w-full" />
          </div>
          <div>
            <label class="field-label">标签高度 (mm)</label>
            <input name="paperHeight" type="number" min="15" max="120" step="1" required value="${escapeHtml(cfg.paperHeight)}" class="glass-input w-full" />
          </div>
        </div>
        <div class="grid grid-cols-2 gap-3">
          <div>
            <label class="field-label">出纸方向</label>
            ${renderSelectShell({
              name: 'direction',
              selected: String(cfg.direction),
              options: [
                { value: '1', label: '正向出纸' },
                { value: '0', label: '反向出纸' }
              ]
            })}
          </div>
          <div>
            <label class="field-label">默认打印份数</label>
            <input name="copies" type="number" min="1" max="20" step="1" required value="${escapeHtml(cfg.copies)}" class="glass-input w-full" />
          </div>
        </div>
        <div id="printer-test-result" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
        ${canPrintLabel ? `<div class="grid grid-cols-2 gap-2.5">
          <button type="button" data-action="test-printer-status" class="btn-tap glass-chip py-2.5 rounded-full text-[13px] font-semibold inline-flex items-center justify-center gap-1" style="color: var(--accent-deep);">
            <i data-lucide="wifi" class="w-3.5 h-3.5"></i> 查询状态
          </button>
          <button type="button" data-action="test-printer-label" class="btn-tap glass-chip py-2.5 rounded-full text-[13px] font-semibold inline-flex items-center justify-center gap-1" style="color: var(--ink);">
            <i data-lucide="printer" class="w-3.5 h-3.5"></i> 打印测试贴
          </button>
        </div>` : ''}
        <button type="submit" class="btn-tap glass-pill-btn w-full py-3 rounded-full text-[14px] font-bold text-white">保存配置</button>
      `;
      showModal();
      if (window.lucide && typeof window.lucide.createIcons === 'function') {
        window.lucide.createIcons();
      }
    }

    



    function openAiSettingsModal() {
      const title = document.getElementById('modal-title');
      const form = document.getElementById('modal-form');
      if (!title || !form) return;
      const cfg = getAiSettings();

      form.dataset.mode = 'ai-settings';
      delete form.dataset.editId;
      title.textContent = 'AI 助手与模型设置';
      form.innerHTML = `
        <div class="variant-editor-card space-y-1 text-[12px] leading-relaxed" style="color: var(--muted);">
          <p class="font-semibold" style="color: var(--ink);">离线 + 云端混合模式</p>
          <p>默认离线可用（本地秒回配方、库存、效期与快捷录入）。启用云端模型并填写 API Key 后，复杂问答会自动带上门店数据交给大模型回答。API Key 仅保存在本机。</p>
        </div>
        <div class="flex items-center justify-between px-3.5 py-2.5 rounded-2xl" style="background: rgba(120, 120, 128, 0.12);">
          <span class="text-[13.5px] font-semibold">启用云端大模型</span>
          <input id="ai-enabled-input" type="hidden" name="enabled" value="${cfg.enabled ? '1' : '0'}" />
          <button type="button" role="switch" aria-checked="${cfg.enabled ? 'true' : 'false'}" data-action="toggle-ai-enabled" class="ios-switch ${cfg.enabled ? 'is-on' : ''}">
            <span class="ios-switch-thumb"></span>
          </button>
        </div>
        <div>
          <label class="field-label">回复模式</label>
          ${renderSelectShell({
            name: 'replyMode',
            selected: cfg.replyMode,
            options: [
              { value: 'auto', label: '自动模式（默认）' },
              { value: 'local', label: '仅本地离线' },
              { value: 'cloud', label: '优先云端模型' }
            ]
          })}
        </div>
        <div>
          <label class="field-label">接口协议</label>
          ${renderSelectShell({
            name: 'provider',
            selected: cfg.provider,
            options: [
              { value: 'gemini', label: 'Google Gemini' },
              { value: 'openai', label: 'OpenAI 兼容接口' }
            ]
          })}
        </div>
        <div>
          <label class="field-label">API 地址（HTTPS）</label>
          <input name="apiUrl" type="url" value="${escapeHtml(cfg.apiUrl)}" placeholder="https://generativelanguage.googleapis.com/v1beta/models" class="glass-input w-full" />
        </div>
        <div>
          <label class="field-label">模型名称</label>
          <input name="model" value="${escapeHtml(cfg.model)}" placeholder="gemini-2.5-flash / gpt-4o-mini" autocapitalize="none" autocorrect="off" spellcheck="false" class="glass-input w-full" />
        </div>
        <div>
          <label class="field-label">API Key</label>
          <input name="apiKey" type="password" value="${escapeHtml(cfg.apiKey)}" placeholder="sk-... / AIza..." autocomplete="off" class="glass-input w-full" />
        </div>
        <button type="submit" class="btn-tap glass-pill-btn w-full py-3 rounded-full text-[14px] font-bold text-white">保存 AI 设置</button>
      `;
      showModal();
      if (window.lucide && typeof window.lucide.createIcons === 'function') {
        window.lucide.createIcons();
      }
    }


    // ==================== WebDAV 云备份 ====================
    const WEBDAV_CONFIG_KEY = 'teaspace_webdav_v1';
    const WEBDAV_BACKUP_MODULES = [
      { key: 'recipes', label: '配方（含分类与标签）', icon: 'book-open', defaultOn: true, sensitive: false },
      { key: 'inventory', label: '仓库（含分类与盘点）', icon: 'boxes', defaultOn: true, sensitive: false },
      { key: 'batches', label: '效期批次', icon: 'calendar-clock', defaultOn: true, sensitive: false },
      { key: 'sopDocs', label: '备料 / SOP（含分类）', icon: 'chef-hat', defaultOn: true, sensitive: false },
      { key: 'account', label: '门店账号（含头像）', icon: 'user-round', defaultOn: true, sensitive: false },
      { key: 'customBg', label: '更换背景照片', icon: 'image', defaultOn: false, sensitive: false },
      { key: 'aiConfig', label: 'AI 模型账号与 Key', icon: 'sparkles', defaultOn: false, sensitive: true },
      { key: 'webdavConfig', label: 'WebDAV 账号与密码', icon: 'cloud-cog', defaultOn: false, sensitive: true },
      { key: 'printerConfig', label: '飞鹅打印机账号与 UKEY', icon: 'printer', defaultOn: false, sensitive: true }
    ];
    let __webdavRemoteFiles = [];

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
          hintEl.style.color = '#B45309';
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
              <i data-lucide="${m.icon}" class="w-4 h-4 shrink-0" style="color: ${m.sensitive ? '#D97706' : 'var(--accent-deep)'};"></i>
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
          <p id="webdav-sensitive-hint" class="text-[11px] leading-relaxed pt-1" style="color: ${hasSensitive ? '#B45309' : 'var(--muted)'};">${hasSensitive ? '已勾选包含密钥/密码的账号模块，仅建议上传到你本人控制的私人网盘或 NAS。' : '默认不上传 AI Key、WebDAV 密码与打印机 UKEY；恢复时仅更新备份内包含的模块。'}</p>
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
