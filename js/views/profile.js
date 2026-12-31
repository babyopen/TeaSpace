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
      const showStoreInAccountSub = usableStoreCount <= 1 && displayStoreName;
      const accountCard = cloudSignedTop
        ? `
          <div class="card glass overflow-hidden">
            <button type="button" data-action="edit-account" class="p-4 w-full text-left btn-tap flex items-center gap-3 relative">
              <div class="glass-icon-badge w-13 h-13 rounded-full flex items-center justify-center text-white text-lg font-bold shrink-0 overflow-hidden relative z-10" style="width:52px;height:52px;">${renderAvatarContent({ ...acc, userName: displayUserName })}</div>
              <div class="min-w-0 flex-1 relative z-10">
                <div class="flex items-center gap-1.5 flex-wrap">
                  <h2 class="text-[17px] font-bold truncate">${escapeHtml(displayUserName)}</h2>
                  <span class="glass-chip text-[11px] px-2 py-0.5 rounded-full font-semibold" style="color: var(--accent-deep);">${escapeHtml(displayRole)}</span>
                </div>
                <p class="text-[12.5px] truncate mt-0.5" style="color: var(--muted);">${escapeHtml(showStoreInAccountSub ? `${displayStoreName} · ${displayAccount}` : displayAccount)}</p>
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
          <div class="card glass p-5 text-center space-y-3">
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
            <p class="text-[21px] font-bold leading-tight num-tabular">${state.recipes.length}</p>
            <p class="text-[11px] font-medium mt-0.5" style="color: var(--muted);">配方</p>
          </div>
          <span class="profile-stat-divider" aria-hidden="true"></span>
          <div class="profile-stat-col">
            <p class="text-[21px] font-bold leading-tight num-tabular">${state.inventory.length}</p>
            <p class="text-[11px] font-medium mt-0.5" style="color: var(--muted);">原料</p>
          </div>
          <span class="profile-stat-divider" aria-hidden="true"></span>
          <div class="profile-stat-col">
            <p class="text-[21px] font-bold leading-tight num-tabular">${state.batches.length}</p>
            <p class="text-[11px] font-medium mt-0.5" style="color: var(--muted);">效期</p>
          </div>
        </div>
      `;

      const warnOptions = [
        { value: '60', label: '1 小时' },
        { value: '120', label: '2 小时' },
        { value: '240', label: '4 小时' },
        { value: '480', label: '8 小时' },
        { value: '720', label: '12 小时' },
        { value: '1440', label: '24 小时' }
      ];
      if (!warnOptions.some(opt => opt.value === String(warnMins))) {
        const legacyLabel = warnMins < 60
          ? `提前 ${warnMins} 分钟（旧档位）`
          : `提前 ${Math.round(warnMins / 60 * 10) / 10} 小时（旧档位）`;
        warnOptions.unshift({ value: String(warnMins), label: legacyLabel });
      }

      const themeModeLabels = { auto: '自动', light: '浅色', dark: '深色' };
      const curThemeLabel = themeModeLabels[getThemeMode()] || '自动';

      const generalSettingsGroup = `
        <div class="profile-group-general">
          <div class="card glass overflow-hidden">
            <details class="relative z-10">
              <summary class="settings-row w-full cursor-pointer list-none select-none flex items-center justify-between">
                <div class="flex items-center gap-2.5 min-w-0">
                  <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="blue">
                    <i data-lucide="paintbrush" class="w-4 h-4"></i>
                  </div>
                  <p class="text-[14px] font-semibold">外观与主题</p>
                </div>
                <div class="flex items-center gap-1.5 shrink-0">
                  <span class="text-[13px]" style="color: var(--muted);">${curThemeLabel}</span>
                  <i data-lucide="chevron-down" class="w-4 h-4" style="color: var(--muted);"></i>
                </div>
              </summary>
              <div style="border-top: 1px solid rgba(120,120,128,0.12);">
                <div class="settings-row relative z-10">
                  <div class="flex items-center gap-2.5 min-w-0">
                    <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="indigo">
                      <i data-lucide="contrast" class="w-4 h-4"></i>
                    </div>
                    <p class="text-[14px] font-semibold">外观模式</p>
                  </div>
                  <div class="theme-segmented" role="group" aria-label="外观模式">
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
                    <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="pink">
                      <i data-lucide="image" class="w-4 h-4"></i>
                    </div>
                    <p class="text-[14px] font-semibold">更换背景照片</p>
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
                    <p class="text-[14px] font-semibold">自定义主题色</p>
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
                ${sanitizeAvatarUrl(state.settings && state.settings.customBg) ? `
                <div class="settings-row relative z-10 flex-wrap">
                  <div class="flex items-center gap-2.5 min-w-0">
                    <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="gray">
                      <i data-lucide="sliders-horizontal" class="w-4 h-4"></i>
                    </div>
                    <p class="text-[14px] font-semibold">卡片背景不透明度</p>
                  </div>
                  <div class="flex items-center gap-2 shrink-0">
                    <span id="card-opacity-value" class="text-[12px] font-semibold num-tabular" style="color: var(--muted);">${Math.round((typeof resolvedCardOpacity === 'function' ? resolvedCardOpacity(document.documentElement.getAttribute('data-theme') === 'dark') : 0.8) * 100)}%</span>
                    ${(typeof getStoredCardOpacity === 'function' && getStoredCardOpacity() >= 0.40) ? '<button type="button" id="card-opacity-reset" class="btn-tap glass-chip px-2 py-1 rounded-full text-[11.5px] font-semibold" style="color: var(--accent-deep);">默认</button>' : ''}
                    <input id="card-opacity-slider" type="range" min="45" max="95" step="5" aria-label="卡片背景不透明度" value="${Math.round((typeof resolvedCardOpacity === 'function' ? resolvedCardOpacity(document.documentElement.getAttribute('data-theme') === 'dark') : 0.8) * 100)}" style="width: 120px; accent-color: var(--accent);" />
                  </div>
                  <p class="text-[11px] w-full" style="color: var(--muted);">仅在使用自定义背景照片时可调节卡片背景不透明度。</p>
                </div>` : ''}
              </div>
            </details>

            <div class="settings-row relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="orange">
                  <i data-lucide="bell-ring" class="w-4 h-4"></i>
                </div>
                <p class="text-[14px] font-semibold">临期提醒阈值</p>
              </div>
              ${renderSelectShell({
                id: 'setting-warn-minutes',
                compact: true,
                selected: String(warnMins),
                options: warnOptions
              })}
            </div>
          </div>
        </div>
      `;

      const categorySettingsGroup = `
        <div class="profile-group-category">
          <div class="card glass overflow-hidden">
            ${(typeof isCloudSignedIn === 'function' && isCloudSignedIn()) ? `
            <button type="button" data-action="edit-account" class="settings-row w-full text-left btn-tap relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="blue">
                  <i data-lucide="building-2" class="w-4 h-4"></i>
                </div>
                <p class="text-[14px] font-semibold">品牌与门店</p>
              </div>
              <div class="flex items-center gap-1.5 shrink-0">
                <span class="text-[13px]" style="color: var(--muted);">${(cloudCfgTop && Array.isArray(cloudCfgTop.stores) ? cloudCfgTop.stores.length : 0)} 家门店</span>
                <i data-lucide="chevron-right" class="w-4 h-4" style="color: var(--muted);"></i>
              </div>
            </button>` : ''}

            <button type="button" data-action="open-recipe-settings" class="settings-row w-full text-left btn-tap relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="brown">
                  <i data-lucide="tags" class="w-4 h-4"></i>
                </div>
                <p class="text-[14px] font-semibold">配方分类</p>
              </div>
              <i data-lucide="chevron-right" class="w-4 h-4 shrink-0" style="color: var(--muted);"></i>
            </button>

            <button type="button" data-action="open-inventory-settings" class="settings-row w-full text-left btn-tap relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="teal">
                  <i data-lucide="boxes" class="w-4 h-4"></i>
                </div>
                <p class="text-[14px] font-semibold">仓库分类</p>
              </div>
              <i data-lucide="chevron-right" class="w-4 h-4 shrink-0" style="color: var(--muted);"></i>
            </button>

            <button type="button" data-action="open-prep-settings" class="settings-row w-full text-left btn-tap relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="indigo">
                  <i data-lucide="chef-hat" class="w-4 h-4"></i>
                </div>
                <p class="text-[14px] font-semibold">备料分类</p>
              </div>
              <i data-lucide="chevron-right" class="w-4 h-4 shrink-0" style="color: var(--muted);"></i>
            </button>
            ${(typeof isCloudSignedIn === 'function' && isCloudSignedIn() && typeof hasCloudPermission === 'function' && hasCloudPermission('brandSettingsWrite')) ? `
            <button type="button" data-action="open-material-catalog" class="settings-row w-full text-left btn-tap relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="cyan">
                  <i data-lucide="package-search" class="w-4 h-4"></i>
                </div>
                <p class="text-[14px] font-semibold">总部物料库</p>
              </div>
              <div class="flex items-center gap-1.5 shrink-0">
                <span class="text-[13px]" style="color: var(--muted);">${(typeof getMaterialCatalog === 'function' ? getMaterialCatalog().length : 0)} 项</span>
                <i data-lucide="chevron-right" class="w-4 h-4" style="color: var(--muted);"></i>
              </div>
            </button>` : ''}
          </div>
        </div>
      `;

      const printerCfg = getPrinterSettings();
      const printerReady = Boolean(printerCfg.sn);
      const printerBadgeText = printerReady ? '已配置' : '未配置';

      const aiCfg = getAiSettings();
      const aiReady = aiCfg.enabled && Boolean(aiCfg.apiKey);
      const aiBadgeText = aiReady ? '已开启' : '未配置';

      const printerGroup = `
        <div class="profile-group-printer">
          <div class="card glass overflow-hidden">
            <button type="button" data-action="open-printer-settings" class="settings-row w-full text-left btn-tap relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="blue">
                  <i data-lucide="printer" class="w-4 h-4"></i>
                </div>
                <p class="text-[14px] font-semibold">飞鹅云标签打印</p>
              </div>
              <div class="flex items-center gap-1.5 shrink-0">
                <span class="text-[13px]" style="color: var(--muted);">${printerBadgeText}</span>
                <i data-lucide="chevron-right" class="w-4 h-4" style="color: var(--muted);"></i>
              </div>
            </button>

            <button type="button" data-action="open-ai-settings" class="settings-row w-full text-left btn-tap relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="purple">
                  <i data-lucide="sparkles" class="w-4 h-4"></i>
                </div>
                <p class="text-[14px] font-semibold">AI 助手与模型</p>
              </div>
              <div class="flex items-center gap-1.5 shrink-0">
                <span class="text-[13px]" style="color: var(--muted);">${aiBadgeText}</span>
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
      // 导入/覆盖/清空仅店长可用（对齐 iOS isReadOnlyLocked = 已登录 && !isCloudOwner）
      const ownerLocked = cloudSignedIn && !(typeof isCloudOwner === 'function' && isCloudOwner());
      const lockedCls = ownerLocked ? ' is-locked' : '';
      const lockedChevron = ownerLocked ? '<i data-lucide="lock" class="w-4 h-4 shrink-0" style="color: var(--muted);"></i>' : '<i data-lucide="chevron-right" class="w-4 h-4 shrink-0" style="color: var(--muted);"></i>';
      const cloudHasConflict = cloudSignedIn && Number(cloudCfg.conflictVersion || 0) > 0;
      const cloudBusy = typeof isCloudSyncBusy === 'function' && isCloudSyncBusy();
      const cloudLastSyncShort = cloudCfg.lastSyncAt ? String(cloudCfg.lastSyncAt).slice(5) : '';
      const cloudSubText = !cloudSignedIn
        ? ''
        : cloudHasConflict
          ? '云端版本冲突 · 点击处理'
          : `${cloudLastSyncShort ? `上次 ${cloudLastSyncShort}` : '尚未同步'}${cloudCfg.pendingPush ? ' · 待同步' : ''}`;

      const cloudSyncRow = cloudSignedIn
        ? `
            <div class="settings-row w-full flex items-center justify-between gap-2 relative z-10">
              <button type="button" data-action="open-cloud-settings" class="btn-tap flex items-center gap-2.5 min-w-0 flex-1 text-left">
                <span class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="orange">
                  <i data-lucide="refresh-cw" class="w-4 h-4"></i>
                </span>
                <span class="min-w-0">
                  <span class="block text-[14px] font-semibold">云同步</span>
                  <span class="block text-[11px] truncate" style="color: ${cloudHasConflict ? 'var(--danger)' : (cloudCfg.pendingPush ? 'var(--warning)' : 'var(--muted)')};">${escapeHtml(cloudSubText)}</span>
                </span>
              </button>
              <div class="flex items-center gap-1.5 shrink-0">
                <span data-cloud-sync-busy class="sync-spinner ${cloudBusy ? '' : 'hidden'}" aria-label="同步中"></span>
                <button type="button" data-action="cloud-manual-sync" data-cloud-sync-btn ${cloudBusy ? 'disabled' : ''} class="btn-tap glass-chip px-3 py-1 rounded-full text-[11.5px] font-semibold ${cloudBusy ? 'opacity-60' : ''}" style="color: var(--accent-deep);">同步</button>
                <details class="cloud-sync-menu relative">
                  <summary aria-label="更多同步选项" class="btn-tap glass-chip w-7 h-7 rounded-full inline-flex items-center justify-center list-none cursor-pointer" style="color: var(--muted);"><i data-lucide="more-horizontal" class="w-4 h-4"></i></summary>
                  <div class="cloud-sync-menu-pop glass-strong">
                    <button type="button" data-action="cloud-pull-inline" class="btn-tap cloud-sync-menu-item"><i data-lucide="cloud-download" class="w-4 h-4"></i> 拉取云端增量</button>
                    ${cloudCanPush ? `<button type="button" data-action="cloud-push-inline" class="btn-tap cloud-sync-menu-item"><i data-lucide="cloud-upload" class="w-4 h-4"></i> 推送本地变更</button>
                    <div class="cloud-sync-menu-item" style="cursor: default;">
                      <span class="flex-1">自动推送（2 秒防抖）</span>
                      <button type="button" role="switch" aria-checked="${cloudCfg.autoSync !== false ? 'true' : 'false'}" data-action="cloud-toggle-auto-sync" class="ios-switch ${cloudCfg.autoSync !== false ? 'is-on' : ''} shrink-0"><span class="ios-switch-thumb"></span></button>
                    </div>` : ''}
                  </div>
                </details>
              </div>
            </div>
          `
        : '';

      const dataSettingsGroup = `
        <div class="profile-group-data">
          <div class="card glass overflow-hidden">
            ${cloudSyncRow}

            <button type="button" data-action="open-webdav-settings" class="settings-row w-full text-left btn-tap relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="indigo">
                  <i data-lucide="cloud" class="w-4 h-4"></i>
                </div>
                <div class="min-w-0">
                  <p class="text-[14px] font-semibold">WebDAV 云备份</p>
                  ${webdavCfg.lastBackupAt ? `<p class="text-[11px] truncate" style="color: var(--muted);">上次备份 ${escapeHtml(webdavCfg.lastBackupAt)}</p>` : ''}
                </div>
              </div>
              <div class="flex items-center gap-1.5 shrink-0">
                <span class="text-[13px]" style="color: var(--muted);">${webdavReady ? '已配置' : '未配置'}</span>
                <i data-lucide="chevron-right" class="w-4 h-4" style="color: var(--muted);"></i>
              </div>
            </button>

            <button type="button" data-action="export-data" class="settings-row w-full text-left btn-tap relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="blue">
                  <i data-lucide="share" class="w-4 h-4"></i>
                </div>
                <p class="text-[14px] font-semibold">导出 JSON 备份</p>
              </div>
              <i data-lucide="chevron-right" class="w-4 h-4 shrink-0" style="color: var(--muted);"></i>
            </button>

            <button type="button" data-action="import-merge-data" class="settings-row w-full text-left btn-tap relative z-10${lockedCls}">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="teal">
                  <i data-lucide="file-plus-2" class="w-4 h-4"></i>
                </div>
                <p class="text-[14px] font-semibold">增量导入</p>
              </div>
              ${lockedChevron}
            </button>

            <button type="button" data-action="import-data" class="settings-row w-full text-left btn-tap relative z-10${lockedCls}">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="indigo">
                  <i data-lucide="download-cloud" class="w-4 h-4"></i>
                </div>
                <p class="text-[14px] font-semibold">覆盖恢复备份</p>
              </div>
              ${lockedChevron}
            </button>
          </div>
        </div>
      `;

      const aboutGroup = `
        <div class="profile-group-about">
          <div class="card glass overflow-hidden">
            <button type="button" data-action="check-update" class="settings-row w-full text-left btn-tap relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="mint">
                  <i data-lucide="refresh-cw" class="w-4 h-4"></i>
                </div>
                <p class="text-[14px] font-semibold">检查新版本</p>
              </div>
              <i data-lucide="chevron-right" class="w-4 h-4 shrink-0" style="color: var(--muted);"></i>
            </button>
            <button type="button" data-action="check-update" class="settings-row w-full text-left btn-tap relative z-10">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="gray">
                  <i data-lucide="info" class="w-4 h-4"></i>
                </div>
                <p class="text-[14px] font-semibold">关于 Tea Space</p>
              </div>
              <div class="flex items-center gap-1.5 shrink-0">
                <span class="text-[13px]" style="color: var(--muted);">v${escapeHtml(APP_VERSION)}</span>
                <i data-lucide="chevron-right" class="w-4 h-4" style="color: var(--muted);"></i>
              </div>
            </button>
          </div>
        </div>
      `;

      const dangerGroup = `
        <div class="profile-group-danger">
          <div class="card glass overflow-hidden">
            <button type="button" data-action="confirm-reset" class="settings-row w-full text-left btn-tap relative z-10${lockedCls}">
              <div class="flex items-center gap-2.5 min-w-0">
                <div class="profile-icon-badge w-7 h-7 rounded-lg flex items-center justify-center shrink-0" data-tone="red">
                  <i data-lucide="trash-2" class="w-4 h-4"></i>
                </div>
                <p class="text-[14px] font-semibold num-danger">清空所有数据</p>
              </div>
              ${lockedChevron}
            </button>
          </div>
          <p class="text-[11.5px] leading-relaxed px-1 mt-1.5" style="color: var(--muted);">${ownerLocked ? '当前为只读成员，无权导入、覆盖或清空门店数据。' : '清空操作不可撤销，建议提前导出 JSON 备份或确认云同步已完成。'}</p>
        </div>
      `;

      container.innerHTML = accountCard + statsCard + generalSettingsGroup + categorySettingsGroup + printerGroup + dataSettingsGroup + aboutGroup + dangerGroup;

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

      const opacitySlider = document.getElementById('card-opacity-slider');
      if (opacitySlider) {
        opacitySlider.addEventListener('input', (e) => {
          const pct = Math.max(45, Math.min(95, Number(e.target.value) || 80));
          const valEl = document.getElementById('card-opacity-value');
          if (valEl) valEl.textContent = `${pct}%`;
          if (typeof setStoredCardOpacity === 'function') setStoredCardOpacity(pct / 100);
        });
      }
      const opacityReset = document.getElementById('card-opacity-reset');
      if (opacityReset) {
        opacityReset.addEventListener('click', () => {
          if (typeof setStoredCardOpacity === 'function') setStoredCardOpacity(0);
          render();
        });
      }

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
              <button type="button" data-action="cloud-open-bind-email" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13px] font-semibold" style="color: var(--accent-deep);">${(accUser.emailVerified && accUser.email) ? '更换邮箱' : '绑定邮箱'}</button>
              <button type="button" data-action="cloud-open-change-pwd" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13px] font-semibold" style="color: var(--ink);">修改密码</button>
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
                ${accBrandOwner ? `<button type="button" data-action="cloud-open-transfer-owner" class="btn-tap glass-chip w-full py-2 rounded-full text-[12.5px] font-semibold" style="color: var(--muted);">转移总账号</button>` : ''}
              </div>
            ` : ''}
          `;
        })() : ''}
        ${isEdit ? `<button type="button" data-action="logout-modal" class="btn-tap account-logout-link">退出登录</button>` : ''}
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

    function openExportBackupModal() {
      const title = document.getElementById('modal-title');
      const form = document.getElementById('modal-form');
      if (!title || !form) return;
      form.dataset.mode = 'export-backup';
      delete form.dataset.editId;
      title.textContent = '导出 JSON 备份';
      form.innerHTML = `
        <div class="variant-editor-card space-y-3">
          <p class="text-[12.5px] font-semibold" style="color: var(--muted);">导出选项</p>
          <label class="flex items-center justify-between gap-3 cursor-pointer">
            <span class="text-[13.5px] font-semibold">包含自定义背景图（Base64）</span>
            <input id="export-include-bg" type="checkbox" class="w-5 h-5 shrink-0" style="accent-color: var(--accent);" />
          </label>
          <label class="flex items-center justify-between gap-3 cursor-pointer">
            <span class="text-[13.5px] font-semibold">包含飞鹅云打印机密钥（UKEY）</span>
            <input id="export-include-ukey" type="checkbox" class="w-5 h-5 shrink-0" style="accent-color: var(--accent);" />
          </label>
          <p class="text-[11.5px] leading-relaxed" style="color: var(--muted);">默认不包含背景图、AI Key 与飞鹅云 UKEY，避免导出文件过大或泄露密钥。</p>
        </div>
        <div class="grid grid-cols-2 gap-2.5 pt-1">
          <button type="button" data-action="close-modal-btn" class="btn-tap glass-chip py-3 rounded-full text-[14px] font-semibold">取消</button>
          <button type="button" data-action="export-backup-confirm" class="btn-tap glass-pill-btn py-3 rounded-full text-[14px] font-bold text-white">导出</button>
        </div>
      `;
      showModal();
      if (window.lucide && typeof window.lucide.createIcons === 'function') window.lucide.createIcons();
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
      title.textContent = '飞鹅云标签打印';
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
            <label class="field-label">方向</label>
            ${renderSelectShell({
              name: 'direction',
              selected: String(cfg.direction),
              options: [
                { value: '1', label: '正向（1）' },
                { value: '0', label: '反向（0）' }
              ]
            })}
          </div>
          <div>
            <label class="field-label">打印份数</label>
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
      title.textContent = 'AI 助手与模型';
      form.innerHTML = `
        <div class="variant-editor-card space-y-1 text-[12px] leading-relaxed" style="color: var(--muted);">
          <p class="font-semibold" style="color: var(--ink);">离线 + 云端混合模式</p>
          <p>默认离线可用（本地秒回配方、库存、效期与快捷录入）。启用云端模型并填写 API Key 后，复杂问答会自动带上门店数据交给大模型回答。API Key 仅保存在本机。</p>
        </div>
        <div>
          <label class="field-label">回复模式</label>
          <input id="ai-reply-mode-input" type="hidden" name="replyMode" value="${cfg.replyMode}" />
          <div class="grid grid-cols-3 gap-1.5 p-1 rounded-full" style="background: rgba(120,120,128,0.14);" role="group" aria-label="回复模式">
            ${[
              { value: 'auto', label: '自动' },
              { value: 'local', label: '离线' },
              { value: 'cloud', label: '云端' }
            ].map(opt => `<button type="button" data-action="ai-reply-mode-seg" data-mode="${opt.value}" aria-pressed="${cfg.replyMode === opt.value ? 'true' : 'false'}" class="btn-tap py-1.5 rounded-full text-[13px] font-semibold ${cfg.replyMode === opt.value ? 'glass-pill-btn text-white' : ''}" ${cfg.replyMode === opt.value ? '' : 'style="color: var(--muted);"'}>${opt.label}</button>`).join('')}
          </div>
          <p class="text-[11.5px] mt-1.5 leading-relaxed" style="color: var(--muted);">自动：本地秒回，复杂问题交云端；离线：只用本地，不调用云端；云端：每次交大模型回复。</p>
        </div>
        <div class="flex items-center justify-between px-3.5 py-2.5 rounded-2xl" style="background: rgba(120, 120, 128, 0.12);">
          <span class="text-[13.5px] font-semibold">启用云端大模型</span>
          <input id="ai-enabled-input" type="hidden" name="enabled" value="${cfg.enabled ? '1' : '0'}" />
          <button type="button" role="switch" aria-checked="${cfg.enabled ? 'true' : 'false'}" data-action="toggle-ai-enabled" class="ios-switch ${cfg.enabled ? 'is-on' : ''}">
            <span class="ios-switch-thumb"></span>
          </button>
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

