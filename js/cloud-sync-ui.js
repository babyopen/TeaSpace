/*
 * cloud-sync-ui.js — 云同步 UI：权限/成员/门店/审计弹窗、离线横幅与登录门禁
 * 自 js/cloud-sync.js 拆分，必须在 cloud-sync.js 与 cloud-sync-engine.js 之后加载。
 */

const CLOUD_BRAND_SCOPED_PERMS = new Set([
  'brandManage',
  'storeCreate',
  'recipeWrite',
  'sopWrite',
  'brandSettingsWrite'
]);

const CLOUD_ROLE_DEFAULT_PERMS = {
  brand_owner: [
    'brandManage', 'storeCreate', 'storeManage', 'memberManage',
    'recipeWrite', 'sopWrite', 'brandSettingsWrite',
    'storeRecipeWrite', 'storeSopWrite',
    'inventoryWrite', 'stocktakeSubmit', 'batchWrite',
    'storeSettingsManage', 'printerBind', 'labelPrint', 'dataRead'
  ],
  owner: [
    'storeManage', 'memberManage',
    'storeRecipeWrite', 'storeSopWrite',
    'inventoryWrite', 'stocktakeSubmit', 'batchWrite',
    'storeSettingsManage', 'printerBind', 'labelPrint', 'dataRead'
  ],
  manager: ['inventoryWrite', 'stocktakeSubmit', 'batchWrite', 'labelPrint', 'dataRead'],
  staff: ['stocktakeSubmit', 'batchWrite', 'labelPrint', 'dataRead'],
  viewer: ['dataRead']
};

const CLOUD_PERMISSION_META = [
  { key: 'storeRecipeWrite', label: '本店自建配方编辑', group: 'store' },
  { key: 'storeSopWrite', label: '本店自建备料/SOP编辑', group: 'store' },
  { key: 'inventoryWrite', label: '仓库库存修改', group: 'store' },
  { key: 'batchWrite', label: '效期批次修改', group: 'store' },
  { key: 'stocktakeSubmit', label: '提交盘点', group: 'store' },
  { key: 'printerBind', label: '绑定/管理打印机', group: 'store' },
  { key: 'labelPrint', label: '打印标签', group: 'store' },
  { key: 'storeSettingsManage', label: '门店设置（预警/隐藏总部条目）', group: 'store' },
  { key: 'storeManage', label: '修改门店名称', group: 'store' },
  { key: 'memberManage', label: '管理本店成员', group: 'store' },
  { key: 'recipeWrite', label: '总部配方编辑/推送', group: 'brand' },
  { key: 'sopWrite', label: '总部备料/SOP编辑/推送', group: 'brand' },
  { key: 'brandSettingsWrite', label: '品牌分类与总部物料库', group: 'brand' },
  { key: 'storeCreate', label: '新建门店', group: 'brand' },
  { key: 'brandManage', label: '品牌级管理（停用门店等）', group: 'brand' }
];

function computeRoleEffectivePermSet(role, overrides) {
  const set = new Set(CLOUD_ROLE_DEFAULT_PERMS[role] || ['dataRead']);
  const ov = overrides && typeof overrides === 'object' ? overrides : {};
  Object.entries(ov).forEach(([k, v]) => {
    // 存量品牌级覆盖对非总账号不生效（与服务端一致）
    if (v === true && role !== 'brand_owner' && CLOUD_BRAND_SCOPED_PERMS.has(k)) return;
    if (v === true) set.add(k);
    else if (v === false) set.delete(k);
  });
  return set;
}

function openCloudMemberPermissionsModal(userId) {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  const member = (__cloudCachedMembers || []).find((m) => m && m.userId === userId && !m.isBrandOwner);
  if (!member) {
    if (typeof showToast === 'function') showToast('未找到该成员信息，请先刷新列表');
    return;
  }
  const canBrandAdmin = isCloudBrandOwner();
  const baseDefaults = new Set(CLOUD_ROLE_DEFAULT_PERMS[member.role] || ['dataRead']);
  const effective = computeRoleEffectivePermSet(member.role, member.permissions);
  // 品牌级权限只随总账号角色存在，不可覆盖授予单店成员，弹窗不再展示可勾选项
  const visiblePerms = CLOUD_PERMISSION_META.filter((p) => p.group === 'store');

  form.dataset.mode = 'cloud-member-perms';
  form.dataset.editId = member.userId;
  form.dataset.memberRole = member.role || 'viewer';
  form.dataset.storeId = member.storeId || member.scopeId || getCurrentCloudStoreId();
  title.textContent = `权限设置 · ${member.displayName || member.username}`;

  const renderGroup = (groupKey, groupTitle) => {
    const items = visiblePerms.filter((p) => p.group === groupKey);
    if (items.length === 0) return '';
    return `
      <div class="variant-editor-card space-y-2">
        <p class="text-[12px] font-semibold" style="color: var(--muted);">${groupTitle}</p>
        ${items.map((p) => {
          const checked = effective.has(p.key);
          const isDefault = baseDefaults.has(p.key);
          const disabledBrand = !canBrandAdmin && CLOUD_BRAND_SCOPED_PERMS.has(p.key);
          return `
            <label class="flex items-center justify-between gap-2 py-1.5 border-t cursor-pointer" style="border-color: rgba(120,120,128,0.12);">
              <span class="text-[13px] font-medium">${escapeHtml(p.label)} ${isDefault ? '<span class="text-[10.5px]" style="color: var(--muted);">（角色默认）</span>' : ''}</span>
              <input type="checkbox" name="perm_${p.key}" data-perm-key="${p.key}" ${checked ? 'checked' : ''} ${disabledBrand ? 'disabled' : ''} class="w-4 h-4 accent-blue-600" />
            </label>
          `;
        }).join('')}
      </div>
    `;
  };

  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    <p class="text-[12px] leading-relaxed" style="color: var(--muted);">当前角色：<strong>${getCloudRoleLabel(member.role)}</strong>。勾选或取消勾选会以「个人覆盖」方式保存，未改动的项仍跟随角色默认权限。</p>
    ${renderGroup('store', '门店级权限（仅作用于该门店）')}
    ${canBrandAdmin ? '<div class="variant-editor-card"><p class="text-[12px] leading-relaxed" style="color: var(--muted);">品牌级权限（总部配方/SOP、物料库、新建/停用门店、品牌管理）仅品牌总账号角色拥有，不可通过个人覆盖授予单店成员。如需移交品牌管理，请使用「转移品牌总账号」。</p></div>' : ''}
    <div class="grid grid-cols-2 gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13.5px] font-bold text-white">保存权限</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

function renderCloudMembersHtml(members, currentUserId) {
  if (!Array.isArray(members) || members.length === 0) {
    return `<p class="text-[12px] text-center py-2" style="color: var(--muted);">暂无成员数据，点击上方「刷新」读取</p>`;
  }
  const cfg = loadCloudConfig();
  const actorIsBrandOwner = isCloudBrandOwner();
  const currentStoreId = getCurrentCloudStoreId();
  const usableStores = (cfg.stores || []).filter((st) => st && !st.deletedAt && st.status !== 'archived');
  const roleOptions = [
    { value: 'owner', label: '店长' },
    { value: 'manager', label: '主管' },
    { value: 'staff', label: '店员' },
    { value: 'viewer', label: '只读' }
  ];
  return members.map((m) => {
    const isSelf = m.userId === currentUserId;
    const isBrandOwner = m.role === 'brand_owner' || m.isBrandOwner;
    const accountActive = m.accountActive !== undefined ? m.accountActive !== false : m.active !== false;
    const membershipActive = m.membershipActive !== false;
    const memberStoreId = m.storeId || m.scopeId || currentStoreId;
    const roleLabel = getCloudRoleLabel(m.role);
    const badgeCls = (isBrandOwner || m.role === 'owner') ? 'num-ok' : '';
    const overrideCount = m.permissions && typeof m.permissions === 'object' ? Object.keys(m.permissions).length : 0;
    // 单店店长不能动同级店长（服务端同样拦截）
    const peerOwnerBlocked = !actorIsBrandOwner && m.role === 'owner' && !isSelf;
    const canManage = !isSelf && !isBrandOwner && !peerOwnerBlocked;
    const selectHtml = canManage
      ? `<select data-action="cloud-change-member-role" data-user-id="${escapeHtml(m.userId)}" data-store-id="${escapeHtml(memberStoreId)}" class="glass-chip px-2 py-1 rounded-full text-[11px] font-semibold" style="color: var(--accent-deep); border: 0; outline: none; background: rgba(120,120,128,0.12);">${roleOptions.map(opt => `<option value="${opt.value}" ${m.role === opt.value ? 'selected' : ''}>${opt.label}</option>`).join('')}</select>`
      : '';
    return `
      <div class="flex items-center justify-between gap-2 py-2.5 border-t" style="border-color: rgba(120,120,128,0.14);">
        <div class="min-w-0 flex-1">
          <div class="flex items-center gap-1.5 flex-wrap">
            <p class="text-[13px] font-semibold truncate">${escapeHtml(m.displayName || m.username)}${isSelf ? '（我）' : ''}</p>
            <span class="glass-chip px-2 py-0.5 rounded-full text-[10.5px] font-semibold ${badgeCls}" ${badgeCls ? '' : 'style="color: var(--muted);"'}>${roleLabel}${isBrandOwner ? ' · 全品牌' : ''}</span>
            ${overrideCount > 0 ? `<span class="glass-chip px-1.5 py-0.5 rounded-full text-[10px] font-semibold" style="color: var(--accent-deep);">已自定义 ${overrideCount} 项</span>` : ''}
            ${!accountActive ? `<span class="status-badge status-danger text-[10px] px-1.5 py-0.5 font-semibold">账号已停用</span>` : ''}
            ${accountActive && !membershipActive && !isBrandOwner ? `<span class="status-badge status-danger text-[10px] px-1.5 py-0.5 font-semibold">本店已停用</span>` : ''}
          </div>
          <p class="text-[11px] truncate mt-0.5" style="color: var(--muted);">账号：${escapeHtml(m.username)}${m.storeName ? ` · ${escapeHtml(m.storeName)}` : ''}${isBrandOwner ? '（总账号常驻，全部门店可见）' : ''}</p>
        </div>
        <div class="flex items-center gap-1.5 shrink-0 flex-wrap justify-end">
          ${selectHtml}
          ${canManage ? `
            <button type="button" data-action="cloud-open-member-perms" data-user-id="${escapeHtml(m.userId)}" data-store-id="${escapeHtml(memberStoreId)}" class="btn-tap glass-chip px-2 py-1 rounded-full text-[11px] font-semibold" style="color: var(--accent-deep);">权限</button>
            <button type="button" data-action="cloud-toggle-member-active" data-user-id="${escapeHtml(m.userId)}" data-store-id="${escapeHtml(memberStoreId)}" data-next-active="${membershipActive ? '0' : '1'}" class="btn-tap glass-chip px-2 py-1 rounded-full text-[11px] font-semibold ${membershipActive ? 'num-danger' : 'num-ok'}">${membershipActive ? '本店停用' : '本店启用'}</button>
            ${actorIsBrandOwner && usableStores.length > 1 ? `<button type="button" data-action="cloud-open-transfer-member" data-user-id="${escapeHtml(m.userId)}" data-store-id="${escapeHtml(memberStoreId)}" class="btn-tap glass-chip px-2 py-1 rounded-full text-[11px] font-semibold" style="color: var(--muted);">调店</button>` : ''}
            <button type="button" data-action="cloud-remove-member-from-store" data-user-id="${escapeHtml(m.userId)}" data-store-id="${escapeHtml(memberStoreId)}" data-username="${escapeHtml(m.username)}" class="btn-tap glass-chip px-2 py-1 rounded-full text-[11px] font-semibold num-danger">移出本店</button>
            ${actorIsBrandOwner ? `<button type="button" data-action="cloud-toggle-account-active" data-user-id="${escapeHtml(m.userId)}" data-username="${escapeHtml(m.username)}" data-next-active="${accountActive ? '0' : '1'}" class="btn-tap glass-chip px-2 py-1 rounded-full text-[11px] font-semibold ${accountActive ? 'num-danger' : 'num-ok'}">${accountActive ? '停用账号' : '启用账号'}</button>` : ''}
          ` : ''}
          ${(!isBrandOwner && !peerOwnerBlocked) || isSelf ? `<button type="button" data-action="cloud-reset-member-pwd" data-user-id="${escapeHtml(m.userId)}" data-store-id="${escapeHtml(memberStoreId)}" data-username="${escapeHtml(m.username)}" class="btn-tap glass-chip px-2 py-1 rounded-full text-[11px] font-semibold" style="color: var(--muted);">改密</button>` : ''}
        </div>
      </div>
    `;
  }).join('');
}

function openCloudSyncModal(initialTab) {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;

  const cfg = loadCloudConfig();
  const signedIn = isCloudSignedIn();
  if (initialTab === 'login' || initialTab === 'register') {
    __cloudAuthTab = initialTab;
  }

  if (!signedIn) {
    if (typeof closeModal === 'function') closeModal();
    showAuthGate(__cloudAuthTab);
    return;
  }

  const canPush = !(typeof isCloudReadOnly === 'function' && isCloudReadOnly());
  const owner = isCloudOwner();
  const user = cfg.user || {};
  const store = cfg.store || {};
  const brandRev = Number(cfg.brandRev || 0);
  const storeRev = Number(cfg.storeRev || cfg.dataVersion || 0);
  form.dataset.mode = 'cloud-settings';
  delete form.dataset.editId;
  title.textContent = '门店云同步';

  form.innerHTML = `
    <div class="variant-editor-card space-y-2">
      <div class="flex items-start justify-between gap-2">
        <div class="min-w-0">
          <div class="flex items-center gap-2 flex-wrap">
            <h3 class="text-[16px] font-bold truncate">${escapeHtml(store.name || '未命名门店')}</h3>
            <span class="glass-chip px-2 py-0.5 rounded-full text-[11px] font-semibold ${canPush ? 'num-ok' : ''}" ${canPush ? '' : 'style="color: var(--muted);"'}>${getCloudRoleLabel(cfg.role || user.role)}</span>
          </div>
          <p class="text-[12px] mt-0.5" style="color: var(--muted);">账号：${escapeHtml(user.displayName || user.username)}（${escapeHtml(user.username || '')}）</p>
        </div>
        <span class="glass-chip px-2 py-0.5 rounded-full text-[11px] font-semibold shrink-0" style="color: var(--accent-deep);">品牌 v${brandRev} · 门店 v${storeRev}</span>
      </div>
      ${cfg.lastSyncAt ? `<p class="text-[11.5px]" style="color: var(--muted);">最近同步：${escapeHtml(cfg.lastSyncAt)}</p>` : ''}
      ${canPush && cfg.pendingPush && cfg.conflictVersion > 0 ? (() => { const details = loadCloudConflictDetails(); const lines = cloudConflictSummaryLines(details); return `<div class="space-y-2 pt-1"><p class="text-[11.5px] font-semibold" style="color: #C81E1E;">检测到 ${details.length > 0 ? details.length : ''} 条记录并发冲突：请选择保留哪一端的数据（建议先导出 JSON 备份）。</p>${lines.length > 0 ? `<div class="text-[11.5px] leading-relaxed" style="color: var(--muted);">${lines.map((l) => escapeHtml(l)).join('<br>')}${details.length > lines.length ? `<br>· 其余 ${details.length - lines.length} 条略` : ''}</div>` : ''}<div class="grid grid-cols-3 gap-2"><button type="button" data-action="cloud-conflict-cancel" class="btn-tap glass-chip py-1.5 rounded-full text-[12px] font-semibold" style="color: var(--muted);">取消</button><button type="button" data-action="cloud-resolve-remote" class="btn-tap glass-chip py-1.5 rounded-full text-[12px] font-semibold" style="color: var(--accent-deep);">采用云端数据</button><button type="button" data-action="cloud-resolve-local" class="btn-tap py-1.5 rounded-full text-[12px] font-semibold text-white" style="background: #DC2626;">强制覆盖云端</button></div></div>`; })() : ''}
      ${canPush && cfg.pendingPush && !(cfg.conflictVersion > 0) ? `<p class="text-[11.5px] font-semibold" style="color: #B45309;">有本地改动尚未同步到云端${cfg.lastPushError ? `（${escapeHtml(cfg.lastPushError)}）` : ''}。</p>` : ''}
      ${!canPush ? `<p class="text-[11.5px] font-semibold" style="color: #B45309;">当前账号为只读权限：可查看与拉取最新门店数据，无法修改或推送。</p>` : ''}
    </div>

    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>

    <div class="grid ${canPush ? 'grid-cols-2' : 'grid-cols-1'} gap-2.5">
      <button type="button" data-action="cloud-pull" class="btn-tap glass-chip py-2.5 rounded-full text-[13px] font-semibold inline-flex items-center justify-center gap-1.5" style="color: var(--accent-deep);">
        <i data-lucide="cloud-download" class="w-4 h-4"></i> 拉取最新数据
      </button>
      ${canPush ? `
        <button type="button" data-action="cloud-push" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13px] font-semibold text-white inline-flex items-center justify-center gap-1.5">
          <i data-lucide="cloud-upload" class="w-4 h-4"></i> ${cfg.pendingPush ? '立即补传' : '推送当前数据'}
        </button>
      ` : ''}
    </div>

    ${canPush ? `
      <div class="flex items-center justify-between px-3.5 py-2.5 rounded-2xl" style="background: rgba(120, 120, 128, 0.12);">
        <div>
          <p class="text-[13.5px] font-semibold">自动同步到云端</p>
          <p class="text-[11px]" style="color: var(--muted);">修改有权限的数据后自动推送</p>
        </div>
        <button type="button" role="switch" aria-checked="${cfg.autoSync ? 'true' : 'false'}" data-action="cloud-toggle-auto-sync" class="ios-switch ${cfg.autoSync ? 'is-on' : ''}">
          <span class="ios-switch-thumb"></span>
        </button>
      </div>

    ` : ''}
    <p class="text-[11.5px] text-center leading-relaxed" style="color: var(--muted);">账号、密码与成员角色管理已统一收口到「我的」页面顶部账号卡片。</p>
  `;

  showModal();
  refreshIcons();
}

function cloudUsableStores() {
  const cfg = loadCloudConfig();
  return (cfg.stores || []).filter((st) => st && st.storeId && !st.deletedAt && st.status !== 'archived');
}

function openCloudCreateMemberModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  const cfg = loadCloudConfig();
  const currentStoreId = getCurrentCloudStoreId();
  const stores = cloudUsableStores();
  form.dataset.mode = 'cloud-create-member';
  delete form.dataset.editId;
  title.textContent = '新增门店账号';
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    <div>
      <label class="field-label">所属门店 *</label>
      ${isCloudBrandOwner() && stores.length > 1
        ? renderSelectShell({
            name: 'storeId',
            selected: currentStoreId,
            options: stores.map((st) => ({ value: st.storeId, label: st.name || '未命名门店' }))
          })
        : `<p class="text-[13px] font-semibold px-1 py-1">${escapeHtml((cfg.store && cfg.store.name) || '当前门店')}</p>
           <input type="hidden" name="storeId" value="${escapeHtml(currentStoreId)}" />`}
    </div>
    <div>
      <label class="field-label">显示昵称 *</label>
      <input name="displayName" required placeholder="例如：小茶（早班）" class="glass-input w-full text-[13.5px]" />
    </div>
    <div>
      <label class="field-label">登录账号 *</label>
      <input name="username" required autocapitalize="none" placeholder="3-40 位字母、数字或 . _ @ -" class="glass-input w-full text-[13.5px]" />
    </div>
    <div>
      <label class="field-label">初始密码（至少 8 位）*</label>
      <input name="password" type="password" required minlength="8" placeholder="请输入初始密码" class="glass-input w-full text-[13.5px]" />
    </div>
    <div>
      <label class="field-label">账号权限</label>
      ${renderSelectShell({
        name: 'role',
        selected: 'staff',
        options: [
          { value: 'staff', label: '店员（效期批次、盘点提交、打印标签）' },
          { value: 'manager', label: '主管（库存/效期/盘点读写、打印标签）' },
          { value: 'viewer', label: '只读（仅查看配方 / 仓库 / 效期 / 备料）' },
          { value: 'owner', label: '店长（本店全部管理 + 绑定打印 + 成员管理）' }
        ]
      })}
    </div>
    <div class="grid grid-cols-2 gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13.5px] font-bold text-white">创建账号</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

function openCloudAddMembershipModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  const cfg = loadCloudConfig();
  const currentStoreId = getCurrentCloudStoreId();
  const stores = cloudUsableStores();
  form.dataset.mode = 'cloud-add-membership';
  delete form.dataset.editId;
  title.textContent = '已有账号加店';
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    <p class="text-[12px] leading-relaxed" style="color: var(--muted);">把品牌内已有账号加入门店，账号密码不变；该成员在其他门店的角色不受影响。</p>
    <div>
      <label class="field-label">登录账号 *</label>
      <input name="username" required autocapitalize="none" placeholder="输入已有账号名" class="glass-input w-full text-[13.5px]" />
    </div>
    <div>
      <label class="field-label">加入门店 *</label>
      ${isCloudBrandOwner() && stores.length > 1
        ? renderSelectShell({
            name: 'storeId',
            selected: currentStoreId,
            options: stores.map((st) => ({ value: st.storeId, label: st.name || '未命名门店' }))
          })
        : `<p class="text-[13px] font-semibold px-1 py-1">${escapeHtml((cfg.store && cfg.store.name) || '当前门店')}</p>
           <input type="hidden" name="storeId" value="${escapeHtml(currentStoreId)}" />`}
    </div>
    <div>
      <label class="field-label">在该店的角色</label>
      ${renderSelectShell({
        name: 'role',
        selected: 'staff',
        options: [
          { value: 'staff', label: '店员' },
          { value: 'manager', label: '主管' },
          { value: 'viewer', label: '只读' },
          { value: 'owner', label: '店长' }
        ]
      })}
    </div>
    <div class="grid grid-cols-2 gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13.5px] font-bold text-white">加入门店</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

function openCloudTransferMemberModal(userId, fromStoreId) {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  const member = (__cloudCachedMembers || []).find((m) => m && m.userId === userId && !m.isBrandOwner);
  const stores = cloudUsableStores().filter((st) => st.storeId !== fromStoreId);
  if (!member || stores.length === 0) {
    if (typeof showToast === 'function') showToast('暂无可调入的门店', true);
    return;
  }
  form.dataset.mode = 'cloud-transfer-member';
  form.dataset.editId = userId;
  form.dataset.storeId = fromStoreId;
  title.textContent = `调店 · ${member.displayName || member.username}`;
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    <p class="text-[12px] leading-relaxed" style="color: var(--muted);">调店后该成员将离开「${escapeHtml(member.storeName || '原门店')}」，只保留调入门店的成员资格；账号密码不变。</p>
    <div>
      <label class="field-label">调入门店 *</label>
      ${renderSelectShell({
        name: 'toStoreId',
        selected: stores[0].storeId,
        options: stores.map((st) => ({ value: st.storeId, label: st.name || '未命名门店' }))
      })}
    </div>
    <div>
      <label class="field-label">调入后角色</label>
      ${renderSelectShell({
        name: 'role',
        selected: member.role || 'staff',
        options: [
          { value: 'staff', label: '店员' },
          { value: 'manager', label: '主管' },
          { value: 'viewer', label: '只读' },
          { value: 'owner', label: '店长' }
        ]
      })}
    </div>
    <div class="grid grid-cols-2 gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13.5px] font-bold text-white">确认调店</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

function openCloudRenameBrandModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  const cfg = loadCloudConfig();
  form.dataset.mode = 'cloud-rename-brand';
  delete form.dataset.editId;
  title.textContent = '修改品牌名称';
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    <div>
      <label class="field-label">品牌名称 *</label>
      <input name="name" required maxlength="60" value="${escapeHtml((cfg.brand && cfg.brand.name) || '')}" class="glass-input w-full text-[13.5px]" />
    </div>
    <div class="grid grid-cols-2 gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13.5px] font-bold text-white">保存</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

function openCloudRenameStoreModal(storeId, storeName) {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  form.dataset.mode = 'cloud-rename-store';
  form.dataset.storeId = storeId || getCurrentCloudStoreId();
  title.textContent = '修改门店名称';
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    <div>
      <label class="field-label">门店名称 *</label>
      <input name="name" required maxlength="60" value="${escapeHtml(storeName || '')}" class="glass-input w-full text-[13.5px]" />
    </div>
    <div class="grid grid-cols-2 gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13.5px] font-bold text-white">保存</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

function openCloudStoreSwitcherModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  const cfg = loadCloudConfig();
  const currentStoreId = getCurrentCloudStoreId();
  const stores = (cfg.stores || []).filter((st) => st && !st.deletedAt);
  form.dataset.mode = 'cloud-store-switcher';
  delete form.dataset.editId;
  title.textContent = '切换门店';
  form.innerHTML = `
    <p class="text-[12px]" style="color: var(--muted);">${escapeHtml((cfg.brand && cfg.brand.name) || '当前品牌')} · 当前在「${escapeHtml((cfg.store && cfg.store.name) || '')}」</p>
    <div class="variant-editor-card space-y-1">
      ${stores.map((st) => {
        const isCurrent = st.storeId === currentStoreId;
        const disabled = st.status === 'archived';
        return `<div class="flex items-center justify-between gap-2 py-2.5 border-t" style="border-color: rgba(120,120,128,0.14);">
          <div class="min-w-0 flex-1">
            <p class="text-[13.5px] font-semibold truncate">${escapeHtml(st.name || '未命名门店')}</p>
            ${disabled ? '<p class="text-[11px] num-danger">已停用，不能进入</p>' : ''}
          </div>
          ${isCurrent
            ? '<span class="glass-chip px-2 py-1 rounded-full text-[11px] font-semibold num-ok">当前</span>'
            : (disabled ? '' : `<button type="button" data-action="cloud-switch-store" data-store-id="${escapeHtml(st.storeId)}" class="btn-tap glass-chip px-3 py-1.5 rounded-full text-[12px] font-semibold" style="color: var(--accent-deep);">切换</button>`)}
        </div>`;
      }).join('')}
    </div>
    <button type="button" data-action="edit-account" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13px] font-semibold">门店与成员管理</button>
  `;
  showModal();
  refreshIcons();
}

function openCloudDeletedStoresModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  form.dataset.mode = 'cloud-deleted-stores';
  delete form.dataset.editId;
  title.textContent = '已删除门店';
  form.innerHTML = `<p class="text-[12px] text-center py-3" style="color: var(--muted);">正在读取…</p>`;
  showModal();
  cloudListDeletedStores().then((res) => {
    if (!res.ok) {
      form.innerHTML = `<p class="text-[12.5px] text-center py-3" style="color: #C81E1E;">${escapeHtml(res.error || '读取失败')}</p>
        <button type="button" data-action="edit-account" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13px] font-semibold">返回</button>`;
      return;
    }
    const stores = Array.isArray(res.stores) ? res.stores : [];
    form.innerHTML = `
      <p class="text-[12px] leading-relaxed" style="color: var(--muted);">软删除的门店数据归档保留，删除后 30 天内可恢复，恢复后成员关系一并重新启用。</p>
      ${stores.length === 0
        ? '<p class="text-[12.5px] text-center py-3" style="color: var(--muted);">暂无已删除门店</p>'
        : `<div class="variant-editor-card space-y-1">${stores.map((st) => `
            <div class="flex items-center justify-between gap-2 py-2.5 border-t" style="border-color: rgba(120,120,128,0.14);">
              <div class="min-w-0 flex-1">
                <p class="text-[13.5px] font-semibold truncate">${escapeHtml(st.name || '未命名门店')}</p>
                <p class="text-[11px]" style="color: var(--muted);">删除于 ${escapeHtml(formatCloudTime(st.deletedAt) || st.deletedAt || '')} · 可恢复至 ${escapeHtml(formatCloudTime(st.restoreDeadline) || '')}</p>
              </div>
              <button type="button" data-action="cloud-restore-store" data-store-id="${escapeHtml(st.storeId)}" class="btn-tap glass-chip px-3 py-1.5 rounded-full text-[12px] font-semibold num-ok">恢复</button>
            </div>`).join('')}</div>`}
      <button type="button" data-action="edit-account" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13px] font-semibold">返回</button>
    `;
    refreshIcons();
  }).catch(() => {});
}

const CLOUD_AUDIT_ACTION_LABELS = {
  'member.create': '新增成员',
  'member.addToStore': '已有账号加店',
  'member.removeFromStore': '移出门店',
  'member.transferStore': '成员调店',
  'member.roleChange': '修改角色',
  'member.permissionsChange': '修改权限',
  'member.disableInStore': '本店停用成员',
  'member.enableInStore': '本店启用成员',
  'member.disableAccount': '停用账号',
  'member.enableAccount': '启用账号',
  'member.passwordReset': '重置成员密码',
  'store.create': '新建门店',
  'store.rename': '门店改名',
  'store.disable': '停用门店',
  'store.enable': '启用门店',
  'store.delete': '删除门店',
  'store.restore': '恢复门店',
  'brand.rename': '品牌改名',
  'brand.transferOwner': '转让总账号'
};

function renderCloudAuditLogsHtml(logs) {
  if (!Array.isArray(logs) || logs.length === 0) {
    return '<p class="text-[12.5px] text-center py-3" style="color: var(--muted);">暂无审计记录</p>';
  }
  const cfg = loadCloudConfig();
  const storeNameOf = (sid) => {
    const st = (cfg.stores || []).find((x) => x && x.storeId === sid);
    return st ? st.name : '';
  };
  return logs.map((log) => {
    const label = CLOUD_AUDIT_ACTION_LABELS[log.action] || log.action;
    const detail = log.detail || {};
    const bits = [];
    if (detail.username) bits.push(`账号 ${detail.username}`);
    if (detail.from && detail.to) bits.push(`${detail.from} → ${detail.to}`);
    else if (detail.name) bits.push(detail.name);
    if (detail.role) bits.push(`角色 ${getCloudRoleLabel(detail.role)}`);
    if (detail.fromStoreName && detail.toStoreName) bits.push(`${detail.fromStoreName} → ${detail.toStoreName}`);
    const storeName = storeNameOf(log.storeId);
    return `<div class="py-2.5 border-t" style="border-color: rgba(120,120,128,0.14);">
      <div class="flex items-center justify-between gap-2">
        <p class="text-[13px] font-semibold">${escapeHtml(label)}</p>
        <span class="text-[11px] shrink-0" style="color: var(--muted);">${escapeHtml(formatCloudTime(log.createdAt) || log.createdAt || '')}</span>
      </div>
      <p class="text-[11.5px] mt-0.5" style="color: var(--muted);">操作人：${escapeHtml(log.actorName || log.actorId || '-')}${storeName ? ` · 门店：${escapeHtml(storeName)}` : ''}${bits.length ? ` · ${escapeHtml(bits.join(' · '))}` : ''}</p>
    </div>`;
  }).join('');
}

function openCloudAuditLogsModal(offset = 0) {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  form.dataset.mode = 'cloud-audit-logs';
  delete form.dataset.editId;
  title.textContent = '审计日志';
  if (offset === 0) {
    form.innerHTML = `<p class="text-[12px] text-center py-3" style="color: var(--muted);">正在读取…</p>`;
    showModal();
  }
  cloudListAuditLogs(offset, 50).then((res) => {
    const prevHtml = offset > 0 ? (document.getElementById('cloud-audit-list') || {}).innerHTML || '' : '';
    if (!res.ok) {
      form.innerHTML = `<p class="text-[12.5px] text-center py-3" style="color: #C81E1E;">${escapeHtml(res.error || '读取失败')}</p>
        <button type="button" data-action="edit-account" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13px] font-semibold">返回</button>`;
      return;
    }
    form.innerHTML = `
      ${res.auditUnavailable ? '<p class="text-[12px]" style="color: #B45309;">审计集合尚未创建（部署需建 audit_logs 集合+索引），暂无记录。</p>' : ''}
      <div id="cloud-audit-list" class="variant-editor-card space-y-0">${prevHtml}${renderCloudAuditLogsHtml(res.logs)}</div>
      ${res.hasMore ? `<button type="button" data-action="cloud-audit-more" data-offset="${offset + 50}" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13px] font-semibold" style="color: var(--accent-deep);">加载更多</button>` : ''}
      <button type="button" data-action="edit-account" class="btn-tap glass-chip w-full py-2.5 rounded-full text-[13px] font-semibold">返回</button>
    `;
    refreshIcons();
  }).catch(() => {});
}

function openCloudChangePasswordModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  form.dataset.mode = 'cloud-change-password';
  delete form.dataset.editId;
  title.textContent = '修改登录密码';
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    <div>
      <label class="field-label">原密码 *</label>
      <input name="oldPassword" type="password" required autocomplete="current-password" class="glass-input w-full text-[13.5px]" />
    </div>
    <div>
      <label class="field-label">新密码（至少 8 位）*</label>
      <input name="newPassword" type="password" required minlength="8" autocomplete="new-password" class="glass-input w-full text-[13.5px]" />
    </div>
    <div class="grid grid-cols-2 gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13.5px] font-bold text-white">保存新密码</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

function openCloudBindEmailModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  const cfg = loadCloudConfig();
  const user = cfg.user || {};
  const currentEmail = (user.emailVerified && user.email) ? user.email : '';
  form.dataset.mode = 'cloud-bind-email';
  delete form.dataset.editId;
  title.textContent = currentEmail ? '更换绑定邮箱' : '绑定邮箱';
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    ${currentEmail ? `<p class="text-[12px]" style="color: var(--muted);">当前已绑定：${escapeHtml(currentEmail)}</p>` : `<p class="text-[12px]" style="color: var(--muted);">绑定后可用于邮箱验证码登录及找回密码。</p>`}
    <div>
      <label class="field-label">邮箱地址 *</label>
      <input id="bind-email-input" name="email" type="email" required autocomplete="email" autocapitalize="none" placeholder="例如：name@163.com 或 name@qq.com" class="glass-input w-full text-[13.5px]" />
    </div>
    <div>
      <label class="field-label">邮箱验证码（6 位）*</label>
      <div class="flex items-center gap-2">
        <input name="code" type="text" inputmode="numeric" pattern="[0-9]{6}" maxlength="6" required autocomplete="one-time-code" placeholder="输入 6 位验证码" class="glass-input flex-1 text-[13.5px]" />
        <button type="button" data-action="cloud-send-bind-email-code" class="btn-tap glass-chip px-3.5 py-2.5 rounded-full text-[12.5px] font-semibold shrink-0" style="color: var(--accent-deep);">发送验证码</button>
      </div>
    </div>
    <div class="grid grid-cols-2 gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13.5px] font-bold text-white">确认绑定</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

function openCloudCreateStoreModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  form.dataset.mode = 'cloud-create-store';
  delete form.dataset.editId;
  title.textContent = '新建门店';
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    <p class="text-[12px]" style="color: var(--muted);">新门店将自动共享当前品牌的配方、SOP 与分类设置，库存与效期记录按门店独立管理。</p>
    <div>
      <label class="field-label">门店名称 *</label>
      <input name="storeName" required maxlength="60" placeholder="例如：浦东世纪大道店" class="glass-input w-full text-[13.5px]" />
    </div>
    <div class="grid grid-cols-2 gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap glass-pill-btn py-2.5 rounded-full text-[13.5px] font-bold text-white">创建并切换</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

function openCloudTransferBrandOwnerModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  const cfg = loadCloudConfig();
  const selfId = (cfg.user && cfg.user.userId) || '';
  const candidates = (__cloudCachedMembers || []).filter(m => m && m.userId !== selfId && !m.isBrandOwner && m.active !== false && m.accountActive !== false && m.membershipActive !== false);
  form.dataset.mode = 'cloud-transfer-owner';
  delete form.dataset.editId;
  title.textContent = '转移品牌总账号';
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    <p class="text-[12px] leading-relaxed" style="color: #B45309;">转移后对方将成为品牌总账号（拥有全部门店与配方管理权限），你的账号将降级为当前门店店长。请谨慎操作。</p>
    ${candidates.length === 0
      ? `<p class="text-[12.5px] text-center py-3" style="color: var(--muted);">暂无可转移的启用成员，请先在成员列表新增账号或点击刷新。</p>`
      : `<div>
          <label class="field-label">接收成员 *</label>
          ${renderSelectShell({
            name: 'toUserId',
            selected: candidates[0].userId,
            options: candidates.map(m => ({
              value: m.userId,
              label: `${m.displayName || m.username}（${m.username} · ${getCloudRoleLabel(m.role)}）`
            }))
          })}
        </div>
        <div>
          <label class="field-label">输入当前登录密码确认 *</label>
          <input name="password" type="password" required autocomplete="current-password" placeholder="请输入当前密码" class="glass-input w-full text-[13.5px]" />
        </div>`}
    <div class="grid ${candidates.length > 0 ? 'grid-cols-2' : 'grid-cols-1'} gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      ${candidates.length > 0 ? `<button type="submit" class="btn-tap py-2.5 rounded-full text-[13.5px] font-bold text-white" style="background: #DC2626;">确认转移</button>` : ''}
    </div>
  `;
  showModal();
  refreshIcons();
}

function openCloudDeleteAccountModal() {
  const title = document.getElementById('modal-title');
  const form = document.getElementById('modal-form');
  if (!title || !form) return;
  const isBrandOwner = isCloudBrandOwner();
  const brandName = (loadCloudConfig().brand && loadCloudConfig().brand.name) || '';
  form.dataset.mode = 'cloud-delete-account';
  delete form.dataset.editId;
  title.textContent = '注销账号';
  form.innerHTML = `
    <div id="cloud-status-box" class="hidden variant-editor-card text-[12.5px] leading-relaxed"></div>
    ${isBrandOwner ? `
      <div class="variant-editor-card space-y-1.5 text-[12px] leading-relaxed" style="color: #C81E1E;">
        <p class="font-semibold">当前账号为品牌总账号</p>
        <p>如仅想退出品牌管理，请先「转移品牌总账号」。若继续注销并解散品牌，将永久删除品牌、全部门店、业务数据及关联成员账号，且无法恢复。</p>
      </div>
      <input type="hidden" name="deleteMode" value="dissolveBrand" />
      <div>
        <label class="field-label">请输入品牌名称「${escapeHtml(brandName || '当前品牌')}」确认 *</label>
        <input name="confirmBrandName" required placeholder="${escapeHtml(brandName)}" autocomplete="off" class="glass-input w-full text-[13.5px]" />
      </div>
    ` : `
      <div class="variant-editor-card space-y-1 text-[12px] leading-relaxed" style="color: var(--muted);">
        <p class="font-semibold" style="color: var(--ink);">仅注销个人账号</p>
        <p>注销后将删除你的登录凭证与个人偏好/AI 对话记录，门店的配方、库存与效期数据会完整保留。</p>
      </div>
      <input type="hidden" name="deleteMode" value="self" />
    `}
    <div>
      <label class="field-label">输入登录密码确认 *</label>
      <input name="password" type="password" required autocomplete="current-password" placeholder="请输入当前密码" class="glass-input w-full text-[13.5px]" />
    </div>
    <div class="grid grid-cols-2 gap-2.5">
      <button type="button" data-action="edit-account" class="btn-tap glass-chip py-2.5 rounded-full text-[13.5px] font-semibold">返回</button>
      <button type="submit" class="btn-tap py-2.5 rounded-full text-[13.5px] font-bold text-white" style="background: #DC2626;">${isBrandOwner ? '确认解散并注销' : '确认注销'}</button>
    </div>
  `;
  showModal();
  refreshIcons();
}

/* ========== 离线提示轻量条 & 启动全屏登录墙（Launch Login Gate） ========== */

let __cloudOfflineMessage = '';
let __authGateLoginMode = 'password'; // 'password' | 'email' | 'reset'

function getCloudOfflineMessage() {
  return __cloudOfflineMessage;
}

function showCloudOfflineBanner(message) {
  __cloudOfflineMessage = String(message || '云端暂不可用，当前为离线缓存模式');
  if (typeof activeTab !== 'undefined' && activeTab === 'profile' && typeof renderProfile === 'function') {
    renderProfile();
    if (typeof refreshIcons === 'function') refreshIcons();
  }
}

function hideCloudOfflineBanner() {
  __cloudOfflineMessage = '';
  if (typeof activeTab !== 'undefined' && activeTab === 'profile' && typeof renderProfile === 'function') {
    renderProfile();
    if (typeof refreshIcons === 'function') refreshIcons();
  }
}

function ensureAuthGateEl() {
  let el = document.getElementById('auth-gate');
  if (!el) {
    el = document.createElement('div');
    el.id = 'auth-gate';
    el.className = 'auth-gate-backdrop hidden';
    document.body.appendChild(el);
  }
  return el;
}

let __authGateCountdownTimer = null;

function clearAuthGateCountdown() {
  if (__authGateCountdownTimer) {
    clearInterval(__authGateCountdownTimer);
    __authGateCountdownTimer = null;
  }
}

function startEmailSendCountdown(btn, seconds = 60, options = {}) {
  if (!btn) return null;
  const doneText = options.doneText || '发送验证码';
  let remain = seconds;
  btn.disabled = true;
  btn.textContent = `${remain}s 后重发`;
  const timer = setInterval(() => {
    remain -= 1;
    if (!btn.isConnected || remain <= 0) {
      clearInterval(timer);
      if (btn.isConnected) {
        btn.disabled = false;
        btn.textContent = doneText;
      }
      if (typeof options.onDone === 'function') options.onDone();
      return;
    }
    btn.textContent = `${remain}s 后重发`;
    if (typeof options.onTick === 'function') options.onTick(remain);
  }, 1000);
  return timer;
}

function startAuthGateSendCountdown(btn, seconds = 60) {
  clearAuthGateCountdown();
  __authGateCountdownTimer = startEmailSendCountdown(btn, seconds, {
    doneText: '发送验证码',
    onDone: () => { __authGateCountdownTimer = null; }
  });
}

function renderAuthGate() {
  clearAuthGateCountdown();
  const el = ensureAuthGateEl();
  const gateCfg = loadCloudConfig();
  const rememberedUsername = String(gateCfg.lastUsername || '').trim();
  const rememberedEmail = String(gateCfg.lastEmail || '').trim();
  const isReg = __authGateTab === 'register';
  const loginMode = isReg ? 'password' : (__authGateLoginMode || 'password');
  const submitLabel = isReg
    ? '创建门店并登录'
    : (loginMode === 'reset' ? '重置密码' : '登录');

  el.innerHTML = `
    <div class="auth-gate-card">
      <div class="text-center mb-5">
        <div class="auth-gate-brand-icon">
          <i data-lucide="coffee" class="w-7 h-7"></i>
        </div>
        <h1 class="text-[20px] font-bold tracking-tight">Tea Space</h1>
        <p class="text-[12.5px] mt-1" style="color: var(--muted);">门店云同步 · 请登录以管理门店数据</p>
      </div>

      <div class="grid grid-cols-2 gap-1.5 p-1 rounded-full mb-4" style="background: rgba(120,120,128,0.14);">
        <button type="button" data-gate-action="tab" data-tab="login" class="btn-tap py-1.5 rounded-full text-[13px] font-semibold ${!isReg ? 'glass-pill-btn text-white' : ''}" ${isReg ? 'style="color: var(--muted);"' : ''}>登录</button>
        <button type="button" data-gate-action="tab" data-tab="register" class="btn-tap py-1.5 rounded-full text-[13px] font-semibold ${isReg ? 'glass-pill-btn text-white' : ''}" ${!isReg ? 'style="color: var(--muted);"' : ''}>创建门店</button>
      </div>

      <div id="auth-gate-error" class="hidden mb-3 px-3 py-2 rounded-2xl text-[12.5px] font-medium" style="color: #C81E1E; background: rgba(239, 68, 68, 0.12);"></div>

      <form id="auth-gate-form" class="space-y-3">
        ${isReg ? `
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">门店名称 *</label>
            <input name="storeName" required placeholder="例如：南岸奶茶铺" class="glass-input" />
          </div>
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">店长昵称 *</label>
            <input name="displayName" required placeholder="例如：店长" class="glass-input" />
          </div>
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">账号（3-40 位字母、数字或 . _ @ -）*</label>
            <input name="username" required autocomplete="username" autocapitalize="none" placeholder="例如：owner01" class="glass-input" />
          </div>
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">密码（至少 8 位）*</label>
            <input name="password" type="password" required minlength="8" autocomplete="new-password" placeholder="请输入密码" class="glass-input" />
          </div>
        ` : loginMode === 'password' ? `
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">账号（3-40 位字母、数字或 . _ @ -）*</label>
            <input name="username" required value="${escapeHtml(rememberedUsername)}" autocomplete="username" autocapitalize="none" placeholder="例如：owner01" class="glass-input" />
          </div>
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">密码 *</label>
            <input name="password" type="password" required minlength="6" autocomplete="current-password" placeholder="请输入密码" class="glass-input" />
          </div>
          <div class="flex items-center justify-between text-[12px] px-0.5" style="color: var(--muted);">
            <button type="button" data-gate-action="mode" data-mode="email" class="btn-tap underline">邮箱验证码登录</button>
            <button type="button" data-gate-action="mode" data-mode="reset" class="btn-tap underline">忘记密码？</button>
          </div>
        ` : loginMode === 'email' ? `
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">已绑定邮箱 *</label>
            <input name="email" type="email" required value="${escapeHtml(rememberedEmail)}" autocomplete="email" autocapitalize="none" placeholder="例如：name@163.com 或 name@qq.com" class="glass-input" />
          </div>
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">6 位验证码 *</label>
            <div class="flex gap-2">
              <input name="code" required inputmode="numeric" maxlength="6" placeholder="请输入验证码" class="glass-input flex-1" />
              <button type="button" id="auth-gate-send-code" data-gate-action="send-code" data-purpose="login" class="btn-tap shrink-0 px-3.5 rounded-full text-[12px] font-semibold" style="background: rgba(120,120,128,0.16); color: var(--text);">发送验证码</button>
            </div>
          </div>
          <div class="flex items-center justify-between text-[12px] px-0.5" style="color: var(--muted);">
            <button type="button" data-gate-action="mode" data-mode="password" class="btn-tap underline">返回密码登录</button>
            <button type="button" data-gate-action="mode" data-mode="reset" class="btn-tap underline">忘记密码？</button>
          </div>
        ` : `
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">已绑定邮箱 *</label>
            <input name="email" type="email" required value="${escapeHtml(rememberedEmail)}" autocomplete="email" autocapitalize="none" placeholder="例如：name@163.com 或 name@qq.com" class="glass-input" />
          </div>
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">6 位验证码 *</label>
            <div class="flex gap-2">
              <input name="code" required inputmode="numeric" maxlength="6" placeholder="请输入验证码" class="glass-input flex-1" />
              <button type="button" id="auth-gate-send-code" data-gate-action="send-code" data-purpose="reset" class="btn-tap shrink-0 px-3.5 rounded-full text-[12px] font-semibold" style="background: rgba(120,120,128,0.16); color: var(--text);">发送验证码</button>
            </div>
          </div>
          <div>
            <label class="block text-[12px] font-semibold mb-1.5" style="color: var(--muted);">新密码（至少 8 位）*</label>
            <input name="newPassword" type="password" required minlength="8" autocomplete="new-password" placeholder="请输入新密码" class="glass-input" />
          </div>
          <div class="flex items-center justify-between text-[12px] px-0.5" style="color: var(--muted);">
            <button type="button" data-gate-action="mode" data-mode="password" class="btn-tap underline">返回密码登录</button>
            <button type="button" data-gate-action="mode" data-mode="email" class="btn-tap underline">邮箱验证码登录</button>
          </div>
        `}
        <button type="submit" id="auth-gate-submit" class="btn-tap glass-pill-btn w-full py-3 rounded-full text-[14px] font-bold text-white mt-1">${submitLabel}</button>
      </form>

      <p class="text-[11.5px] text-center leading-relaxed mt-3" style="color: var(--muted);">${loginMode === 'email' ? '需先在「个人 → 账号安全」绑定邮箱后方可使用验证码登录。' : loginMode === 'reset' ? '重置成功后将失效旧会话，请使用新密码重新登录。' : '登录后任意设备使用账号密码即可拉取同一门店数据；店长可创建只读员工账号。'}</p>
    </div>
    <button type="button" data-gate-action="skip" class="auth-gate-skip-btn">先离线查看本地数据</button>
  `;

  el.querySelectorAll('[data-gate-action="tab"]').forEach((btn) => {
    btn.addEventListener('click', () => {
      __authGateRequestSeq += 1;
      __authGateTab = btn.dataset.tab === 'register' ? 'register' : 'login';
      if (__authGateTab === 'login' && !__authGateLoginMode) __authGateLoginMode = 'password';
      renderAuthGate();
    });
  });

  el.querySelectorAll('[data-gate-action="mode"]').forEach((btn) => {
    btn.addEventListener('click', () => {
      __authGateRequestSeq += 1;
      const m = btn.dataset.mode;
      __authGateLoginMode = (m === 'email' || m === 'reset') ? m : 'password';
      renderAuthGate();
    });
  });

  const sendCodeBtn = el.querySelector('[data-gate-action="send-code"]');
  if (sendCodeBtn) {
    sendCodeBtn.addEventListener('click', () => {
      const errBox = el.querySelector('#auth-gate-error');
      const emailInput = el.querySelector('input[name="email"]');
      const email = String(emailInput ? emailInput.value : '').trim();
      const purpose = sendCodeBtn.dataset.purpose || 'login';
      const showErr = (msg) => {
        if (errBox) {
          errBox.textContent = msg;
          errBox.classList.remove('hidden');
        }
      };
      if (!isValidEmailAddress(email)) {
        showErr('请先输入有效的邮箱地址');
        return;
      }
      if (errBox) errBox.classList.add('hidden');
      sendCodeBtn.disabled = true;
      sendCodeBtn.textContent = '发送中…';
      cloudSendEmailCode(email, purpose, CLOUD_DEFAULT_API_URL).then((res) => {
        if (!res.ok) {
          sendCodeBtn.disabled = false;
          sendCodeBtn.textContent = '发送验证码';
          showErr(res.error || '验证码发送失败');
          return;
        }
        startAuthGateSendCountdown(sendCodeBtn, 60);
        if (typeof showToast === 'function') showToast(res.message || '验证码已发送，请查收邮件');
      }).catch(() => {
        sendCodeBtn.disabled = false;
        sendCodeBtn.textContent = '发送验证码';
        showErr('网络请求失败，请稍后重试');
      });
    });
  }

  const skipBtn = el.querySelector('[data-gate-action="skip"]');
  if (skipBtn) {
    skipBtn.addEventListener('click', () => {
      __authGateRequestSeq += 1;
      clearAuthGateCountdown();
      setOfflineGuestMode(true);
      hideAuthGate();
      showCloudOfflineBanner('当前为离线查看模式（未登录云端）');
      if (typeof render === 'function') render();
    });
  }

  const form = el.querySelector('#auth-gate-form');
  if (form) {
    form.addEventListener('submit', (e) => {
      e.preventDefault();
      const seq = ++__authGateRequestSeq;
      const errBox = el.querySelector('#auth-gate-error');
      const submitBtn = el.querySelector('#auth-gate-submit');
      const defaultSubmitLabel = submitBtn ? submitBtn.textContent : '';
      const fd = new FormData(form);
      const showErr = (msg) => {
        if (errBox) {
          errBox.textContent = msg;
          errBox.classList.remove('hidden');
        }
      };
      if (errBox) errBox.classList.add('hidden');
      if (submitBtn) submitBtn.disabled = true;

      if (!isReg && loginMode === 'reset') {
        const email = String(fd.get('email') || '').trim();
        const code = String(fd.get('code') || '').trim();
        const newPassword = String(fd.get('newPassword') || '');
        cloudResetPasswordByEmail({
          apiUrl: CLOUD_DEFAULT_API_URL,
          email,
          code,
          newPassword
        }).then((res) => {
          if (seq !== __authGateRequestSeq) return;
          if (!res.ok) {
            if (submitBtn) {
              submitBtn.disabled = false;
              submitBtn.textContent = defaultSubmitLabel;
            }
            showErr(res.error || '密码重置失败');
            return;
          }
          clearAuthGateCountdown();
          __authGateLoginMode = 'password';
          renderAuthGate();
          if (typeof showToast === 'function') showToast(res.message || '密码已重置，请使用新密码登录');
        }).catch(() => {
          if (seq !== __authGateRequestSeq) return;
          if (submitBtn) {
            submitBtn.disabled = false;
            submitBtn.textContent = defaultSubmitLabel;
          }
          showErr('网络请求失败，请稍后重试');
        });
        return;
      }

      const req = isReg
        ? cloudRegisterOwner({
            apiUrl: CLOUD_DEFAULT_API_URL,
            storeName: String(fd.get('storeName') || '').trim(),
            displayName: String(fd.get('displayName') || '').trim(),
            username: String(fd.get('username') || '').trim(),
            password: String(fd.get('password') || ''),
            deferHideAuthGate: true
          })
        : (loginMode === 'email'
            ? cloudLoginByEmailCode({
                apiUrl: CLOUD_DEFAULT_API_URL,
                email: String(fd.get('email') || '').trim(),
                code: String(fd.get('code') || '').trim(),
                deferHideAuthGate: true
              })
            : cloudLogin({
                apiUrl: CLOUD_DEFAULT_API_URL,
                username: String(fd.get('username') || '').trim(),
                password: String(fd.get('password') || ''),
                deferHideAuthGate: true
              }));

      req.then((res) => {
        if (seq !== __authGateRequestSeq) return;
        if (!res.ok) {
          if (submitBtn) {
            submitBtn.disabled = false;
            submitBtn.textContent = defaultSubmitLabel;
          }
          showErr(res.error || '登录失败，请检查输入或网络');
          return;
        }
        clearAuthGateCountdown();
        if (!isReg) {
          if (submitBtn) submitBtn.textContent = '正在同步门店数据…';
          cloudIncrementalPull().then((pullRes) => {
            if (seq !== __authGateRequestSeq) return;
            if (submitBtn) {
              submitBtn.disabled = false;
              submitBtn.textContent = defaultSubmitLabel;
            }
            applyReadOnlyChrome();
            hideAuthGate();
            if (typeof render === 'function') render();
            if (typeof showToast === 'function') {
              showToast(pullRes.ok && pullRes.hasPayload ? `已登录并同步门店数据（v${pullRes.dataVersion || 0}）` : '登录成功（云端暂无历史数据）');
            }
          }).catch(() => {
            if (seq !== __authGateRequestSeq) return;
            if (submitBtn) {
              submitBtn.disabled = false;
              submitBtn.textContent = defaultSubmitLabel;
            }
            applyReadOnlyChrome();
            hideAuthGate();
            if (typeof render === 'function') render();
            if (typeof showToast === 'function') showToast('登录成功（云端数据拉取稍后可重试）');
          });
        } else {
          if (submitBtn) {
            submitBtn.disabled = false;
            submitBtn.textContent = defaultSubmitLabel;
          }
          applyReadOnlyChrome();
          hideAuthGate();
          if (typeof render === 'function') render();
          if (typeof showToast === 'function') showToast('门店已创建并登录');
        }
      }).catch(() => {
        if (seq !== __authGateRequestSeq) return;
        if (submitBtn) {
          submitBtn.disabled = false;
          submitBtn.textContent = defaultSubmitLabel;
        }
        showErr('网络请求失败，请稍后重试');
      });
    });
  }

  if (typeof refreshIcons === 'function') refreshIcons();
}

function showAuthGate(tab) {
  if (tab === 'login' || tab === 'register') {
    __authGateTab = tab;
  }
  const el = ensureAuthGateEl();
  renderAuthGate();
  el.classList.remove('hidden');
  if (document.body) document.body.classList.add('is-auth-gate-open');
}

function hideAuthGate() {
  const el = document.getElementById('auth-gate');
  if (el) el.classList.add('hidden');
  if (document.body) document.body.classList.remove('is-auth-gate-open');
}
