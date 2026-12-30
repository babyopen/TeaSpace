/**
 * modal-events.js — 弹窗表单 (#modal-form) 事件委托与效期保存逻辑
 * --------------------------------------------------
 * 从 js/app.js 拆分出来，需在 js/app.js 之后加载。
 */

    document.getElementById('modal-form').addEventListener('keydown', (e) => {
      if (e.key === 'Enter' && e.target && e.target.id === 'new-prep-portion-input') {
        e.preventDefault();
        addDraftPrepVariant(e.target.value);
        e.target.value = '';
      }
    });

    document.getElementById('modal-form').addEventListener('change', (e) => {
      const sel = e.target && e.target.closest ? e.target.closest('select[data-action="cloud-change-member-role"]') : null;
      if (!sel) return;
      const userId = sel.dataset.userId;
      const storeId = sel.dataset.storeId || (typeof getCurrentCloudStoreId === 'function' ? getCurrentCloudStoreId() : '');
      const nextRole = sel.value || 'viewer';
      if (!userId) return;
      cloudUpdateMember({ userId, storeId, role: nextRole }).then((res) => {
        if (res.ok) {
          showToast(`已设为${typeof getCloudRoleLabel === 'function' ? getCloudRoleLabel(nextRole) : nextRole}`);
          openAccountModal('edit');
        } else {
          showToast(res.error || '修改权限失败', true);
          openAccountModal('edit');
        }
      });
    });

    let __dupHintTimer = null;
    function updateModalDuplicateHint(inputEl) {
      if (!inputEl) return;
      const form = document.getElementById('modal-form');
      if (!form) return;
      const mode = form.dataset.mode || '';
      const isRecipe = inputEl.name === 'name' && (mode === 'create-recipe' || mode === 'edit-recipe' || (mode === 'create' && activeTab === 'recipes'));
      const isKb = inputEl.name === 'title' && (mode === 'create-kb' || mode === 'edit-kb');
      const existingHint = form.querySelector('#modal-dup-hint');
      if (!isRecipe && !isKb) {
        if (existingHint) existingHint.remove();
        return;
      }
      const val = String(inputEl.value || '').trim();
      const editId = form.dataset.editId || undefined;
      if (!val) {
        if (existingHint) existingHint.remove();
        return;
      }
      const dupList = isRecipe ? state.recipes : getSopDocs();
      const targetItem = editId ? dupList.find(it => it && it.id === editId) : null;
      const targetOrigin = editId
        ? ((targetItem && targetItem.origin === 'store') ? 'store' : 'brand')
        : ((typeof isCloudSignedIn === 'function' && isCloudSignedIn() && !(typeof hasCloudPermission === 'function' && hasCloudPermission(isRecipe ? 'recipeWrite' : 'sopWrite'))) ? 'store' : 'brand');
      const scopedList = dupList.filter(it => ((it && it.origin === 'store') ? 'store' : 'brand') === targetOrigin);
      const dup = isRecipe
        ? (typeof findRecipeByName === 'function' ? findRecipeByName(scopedList, val, editId) : null)
        : (typeof findSopByTitle === 'function' ? findSopByTitle(scopedList, val, editId) : null);
      if (!dup) {
        if (existingHint) existingHint.remove();
        return;
      }
      const ver = typeof getItemVersion === 'function' ? getItemVersion(dup) : 1;
      const isEditMode = mode === 'edit-recipe' || mode === 'edit-kb';
      const hintText = isEditMode
        ? `已存在同名${isRecipe ? '配方' : '备料'}「${dup.name || dup.title}」（v${ver}），请更换名称`
        : `检测到同名${isRecipe ? '配方' : '备料'}「${dup.name || dup.title}」（当前 v${ver}），保存时将提示更新为新版本`;
      let hintEl = existingHint;
      if (!hintEl) {
        hintEl = document.createElement('p');
        hintEl.id = 'modal-dup-hint';
        hintEl.className = 'text-[11.5px] mt-1.5 font-medium';
        hintEl.style.color = '#D97706';
        inputEl.insertAdjacentElement('afterend', hintEl);
      }
      hintEl.textContent = hintText;
    }

    document.getElementById('modal-form').addEventListener('input', (e) => {
      if (e.target && (e.target.name === 'name' || e.target.name === 'title')) {
        if (__dupHintTimer) clearTimeout(__dupHintTimer);
        const targetEl = e.target;
        __dupHintTimer = setTimeout(() => {
          __dupHintTimer = null;
          updateModalDuplicateHint(targetEl);
        }, 120);
      }
      if (e.target && e.target.id === 'ai-pick-cat-custom') {
        const val = String(e.target.value || '').trim();
        const sel = document.getElementById('ai-pick-cat-hidden');
        const submitBtn = document.getElementById('ai-pick-cat-submit');
        if (val) {
          if (sel) sel.value = '';
          document.querySelectorAll('[data-action="ai-pick-cat-chip"]').forEach(el => el.classList.remove('is-active'));
        }
        const ready = Boolean(val || (sel && String(sel.value || '').trim()));
        if (submitBtn) {
          submitBtn.disabled = !ready;
          submitBtn.style.opacity = ready ? '' : '0.45';
        }
        return;
      }
      if (e.target && e.target.id === 'batch-pick-cat-custom') {
        const val = String(e.target.value || '').trim();
        const sel = document.getElementById('batch-pick-cat-hidden');
        const submitBtn = document.getElementById('batch-pick-cat-submit');
        if (val) {
          if (sel) sel.value = '';
          document.querySelectorAll('[data-action="batch-pick-cat-chip"]').forEach(el => el.classList.remove('is-active'));
        }
        const ready = Boolean(val || (sel && String(sel.value || '').trim()));
        if (submitBtn) {
          submitBtn.disabled = !ready;
          submitBtn.style.opacity = ready ? '' : '0.45';
        }
        return;
      }
      if (e.target && e.target.name === 'shelfLifeValue') {
        const keepInput = document.querySelector('#modal-form input[name="keepOriginalExpiry"]');
        if (keepInput) keepInput.checked = false;
        updateExpiryPreview();
        return;
      }
      if (e.target && e.target.name === 'keepOriginalExpiry') {
        updateExpiryPreview();
        return;
      }
      if (e.target && e.target.id === 'print-copies-input') {
        syncPrintCopiesUI(e.target.value);
        return;
      }
      const pfield = e.target.dataset && e.target.dataset.pfield;
      const pidx = Number(e.target.dataset && e.target.dataset.index);
      if (pfield && Number.isInteger(pidx) && typeof draftPrepVariants !== 'undefined' && draftPrepVariants[pidx]) {
        draftPrepVariants[pidx][pfield] = e.target.value;
        if (pfield === 'size') {
          const tabBtn = document.querySelector(`#prep-variant-tabs-row [data-index="${pidx}"]`);
          const sizeHeading = String(e.target.value || '').trim() || '未命名';
          if (tabBtn) tabBtn.textContent = sizeHeading;
          const ingLabel = document.querySelector('#prep-variant-editor-list [data-prep-label="ingredients"]');
          const yieldLabel = document.querySelector('#prep-variant-editor-list [data-prep-label="yieldInfo"]');
          if (ingLabel) ingLabel.textContent = `【${sizeHeading}】配比明细`;
          if (yieldLabel) yieldLabel.textContent = `【${sizeHeading}】参考出杯`;
        }
        return;
      }
      const field = e.target.dataset && e.target.dataset.vfield;
      const idx = Number(e.target.dataset && e.target.dataset.index);
      if (field && Number.isInteger(idx) && draftVariants[idx]) {
        draftVariants[idx][field] = e.target.value;
        if (field === 'size') {
          const tabBtn = document.querySelector(`#variant-tabs-row [data-index="${idx}"]`);
          if (tabBtn) tabBtn.textContent = String(e.target.value || '').trim() || '未命名';
          const sizeHeading = String(e.target.value || '').trim() || '未命名';
          const card = document.querySelector('#variant-editor-list .variant-editor-card');
          if (card) {
            const labels = card.querySelectorAll('p.text-\[11\.5px\].font-bold');
            if (labels[0]) labels[0].textContent = `【${sizeHeading}】原料配比 *`;
            if (labels[1]) labels[1].textContent = `【${sizeHeading}】制作步骤（留空沿用首杯型）`;
          }
        }
      }
    });

    document.getElementById('modal-form').addEventListener('click', (e) => {
      const btn = e.target.closest('[data-action]');
      if (!btn) return;
      const action = btn.dataset.action;
      if (action === 'expiry-mode') {
        const modeInput = document.querySelector('#modal-form input[name="expiryMode"]');
        if (modeInput && (btn.dataset.mode === 'duration' || btn.dataset.mode === 'closing')) {
          modeInput.value = btn.dataset.mode;
          const keepInput = document.querySelector('#modal-form input[name="keepOriginalExpiry"]');
          if (keepInput) keepInput.checked = false;
          syncExpiryModeUI();
        }
      } else if (action === 'expiry-unit') {
        const modeInput = document.querySelector('#modal-form input[name="expiryMode"]');
        const unitInput = document.querySelector('#modal-form input[name="shelfLifeUnit"]');
        if (unitInput && (btn.dataset.unit === 'minute' || btn.dataset.unit === 'hour' || btn.dataset.unit === 'day')) {
          unitInput.value = btn.dataset.unit;
          if (modeInput) modeInput.value = 'duration';
          const keepInput = document.querySelector('#modal-form input[name="keepOriginalExpiry"]');
          if (keepInput) keepInput.checked = false;
          syncExpiryModeUI();
        }
      } else if (action === 'save-and-print-expiry') {
        const form = document.getElementById('modal-form');
        if (form) saveExpiryFromForm(form, true);
      } else if (action === 'print-copies-step') {
        const input = document.getElementById('print-copies-input');
        const delta = Number(btn.dataset.delta) || 0;
        syncPrintCopiesUI((Number(input && input.value) || 1) + delta);
      } else if (action === 'toggle-ai-enabled') {
        const inp = document.getElementById('ai-enabled-input');
        const next = !(inp && inp.value === '1');
        if (inp) inp.value = next ? '1' : '0';
        btn.classList.toggle('is-on', next);
        btn.setAttribute('aria-checked', next ? 'true' : 'false');
      } else if (action === 'ai-pick-cat-chip') {
        const val = btn.dataset.cat || '';
        const sel = document.getElementById('ai-pick-cat-hidden');
        if (sel) sel.value = val;
        document.querySelectorAll('[data-action="ai-pick-cat-chip"]').forEach(el => {
          el.classList.toggle('is-active', el.dataset.cat === val);
        });
        const customInp = document.getElementById('ai-pick-cat-custom');
        if (customInp) customInp.value = '';
        const submitBtn = document.getElementById('ai-pick-cat-submit');
        if (submitBtn) {
          submitBtn.disabled = !val;
          submitBtn.style.opacity = val ? '' : '0.45';
        }
      } else if (action === 'batch-pick-cat-chip') {
        const val = btn.dataset.cat || '';
        const sel = document.getElementById('batch-pick-cat-hidden');
        if (sel) sel.value = val;
        document.querySelectorAll('[data-action="batch-pick-cat-chip"]').forEach(el => {
          el.classList.toggle('is-active', el.dataset.cat === val);
        });
        const customInp = document.getElementById('batch-pick-cat-custom');
        if (customInp) customInp.value = '';
        const submitBtn = document.getElementById('batch-pick-cat-submit');
        if (submitBtn) {
          submitBtn.disabled = !val;
          submitBtn.style.opacity = val ? '' : '0.45';
        }
      } else if (action === 'close-modal-btn') {
        closeModal();
      } else if (action === 'ota-save-and-check') {
        const urlInput = document.getElementById('ota-manifest-url-input');
        const raw = urlInput ? String(urlInput.value || '').trim() : '';
        if (raw && !otaSanitizeHttpsUrl(raw)) {
          const box = document.getElementById('ota-status-box');
          if (box) box.innerHTML = `<p style="color: #C81E1E;">清单地址必须为有效的 https:// 链接</p>`;
          showToast('清单地址必须为 https://');
          return;
        }
        otaSetManifestUrl(raw);
        const effectiveUrl = otaGetManifestUrl();
        if (effectiveUrl && typeof runOtaCheckUI === 'function') {
          runOtaCheckUI(effectiveUrl);
        } else {
          const box = document.getElementById('ota-status-box');
          if (box) box.innerHTML = `<p style="color: var(--muted);">尚未设置默认更新源地址，请在下方「高级：自定义更新源」中填入 update-manifest.json 的 HTTPS 链接。</p>`;
        }
      } else if (action === 'ota-download-apply') {
        const applyBtn = document.getElementById('ota-apply-btn');
        const box = document.getElementById('ota-status-box');
        if (applyBtn) {
          applyBtn.disabled = true;
          applyBtn.textContent = '正在下载并校验…';
        }
        otaDownloadAndApply().then((res) => {
          if (res.ok) {
            showToast('热更新已下载，正在切换生效…');
          } else {
            if (applyBtn) {
              applyBtn.disabled = false;
              applyBtn.textContent = '重试下载并应用';
            }
            if (box) box.innerHTML = `<p style="color: #C81E1E;">${escapeHtml(res.reason || '热更新失败')}</p>`;
            showToast(res.reason || '热更新失败');
          }
        });
      } else if (action === 'ota-reset-builtin') {
        openConfirmDialog({
          title: '恢复内置资源包',
          message: '确定卸载当前热更新包并切回安装包自带的 Web 资源吗？',
          confirmText: '恢复',
          icon: 'rotate-ccw',
          onConfirm: () => {
            otaResetToBuiltin().then((res) => {
              if (!res.ok) showToast(res.reason || '恢复失败');
            });
          }
        });
      } else if (action === 'edit-account') {
        if (typeof openAccountModal === 'function') openAccountModal('edit');
      } else if (action === 'open-cloud-settings') {
        if (typeof openCloudSyncModal === 'function') openCloudSyncModal();
      } else if (action === 'cloud-switch-auth-tab') {
        if (typeof openCloudSyncModal === 'function') openCloudSyncModal(btn.dataset.tab);
      } else if (action === 'cloud-pull') {
        const box = document.getElementById('cloud-status-box');
        if (box) {
          box.classList.remove('hidden');
          box.style.color = 'var(--muted)';
          box.textContent = '正在从云端拉取最新数据…';
        }
        cloudIncrementalPull().then((res) => {
          if (res.ok) {
            render();
            const modeLabel = res.mode === 'incremental' ? '增量同步' : '云端同步';
            const msg = res.hasPayload ? `已${modeLabel}最新数据（v${res.dataVersion || 0}）` : '云端暂无数据，当前保留本机数据';
            showToast(msg);
            openCloudSyncModal();
          } else {
            if (box) {
              box.classList.remove('hidden');
              box.style.color = '#C81E1E';
              box.textContent = res.error || '拉取失败';
            }
            showToast(res.error || '拉取失败', true);
          }
        });
      } else if (action === 'cloud-push') {
        const box = document.getElementById('cloud-status-box');
        if (box) {
          box.classList.remove('hidden');
          box.style.color = 'var(--muted)';
          box.textContent = '正在推送当前数据到云端…';
        }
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
            openCloudSyncModal();
          } else if (res.code === 'VERSION_CONFLICT') {
            openConfirmDialog({
              title: '云端版本冲突',
              message: `云端已有更新版本（v${res.currentVersion ?? '?'}）。覆盖推送将用本机数据替换云端，建议先取消并点「拉取最新数据」。`,
              confirmText: '强制覆盖推送',
              icon: 'alert-triangle',
              onConfirm: () => {
                cloudPushData({ force: true }).then((fRes) => {
                  if (fRes.ok) {
                    render();
                    showToast(`已覆盖推送（v${fRes.dataVersion || 0}）`);
                    openCloudSyncModal();
                  } else {
                    showToast(fRes.error || '推送失败', true);
                  }
                });
              }
            });
          } else {
            if (box) {
              box.classList.remove('hidden');
              box.style.color = '#C81E1E';
              box.textContent = res.error || '推送失败';
            }
            showToast(res.error || '推送失败', true);
          }
        });
      } else if (action === 'cloud-conflict-cancel') {
        closeModal();
      } else if (action === 'cloud-resolve-remote') {
        const box = document.getElementById('cloud-status-box');
        if (box) {
          box.classList.remove('hidden');
          box.style.color = 'var(--muted)';
          box.textContent = '正在采用云端数据并覆盖本地冲突项…';
        }
        cloudIncrementalPull({ preferRemote: true }).then((res) => {
          if (res.ok) {
            render();
            showToast(`已采用云端数据（v${res.dataVersion || 0}）`);
            openCloudSyncModal();
          } else {
            if (box) {
              box.classList.remove('hidden');
              box.style.color = '#C81E1E';
              box.textContent = res.error || '拉取失败';
            }
            showToast(res.error || '拉取失败', true);
          }
        });
      } else if (action === 'cloud-resolve-local') {
        openConfirmDialog({
          title: '强制覆盖云端',
          message: '确定强制用本地冲突项覆盖云端吗？此操作将替换云端对应记录。',
          confirmText: '覆盖',
          icon: 'alert-triangle',
          onConfirm: () => {
            cloudIncrementalPush({ force: true }).then((res) => {
              if (res.ok) {
                render();
                showToast(`已强制覆盖云端（v${res.dataVersion || 0}）`);
                openCloudSyncModal();
              } else {
                showToast(res.error || '覆盖失败', true);
              }
            });
          }
        });
      } else if (action === 'cloud-toggle-auto-sync') {
        const cfg = loadCloudConfig();
        const next = !cfg.autoSync;
        saveCloudConfig({ autoSync: next });
        btn.classList.toggle('is-on', next);
        btn.setAttribute('aria-checked', next ? 'true' : 'false');
        showToast(next ? '已开启自动同步' : '已关闭自动同步');
      } else if (action === 'cloud-refresh-members') {
        const box = document.getElementById('cloud-members-list');
        if (box) box.innerHTML = `<p class="text-[12px] text-center py-2" style="color: var(--muted);">正在刷新成员…</p>`;
        const listReq = cloudListMembers(typeof getCurrentCloudStoreId === 'function' ? getCurrentCloudStoreId() : undefined);
        listReq.then((res) => {
          const cfg = loadCloudConfig();
          if (box && res.ok) {
            box.innerHTML = renderCloudMembersHtml(res.members, cfg.user && cfg.user.userId);
          } else if (box) {
            box.innerHTML = `<p class="text-[12px] text-center py-2" style="color: #C81E1E;">${escapeHtml(res.error || '刷新失败')}</p>`;
          }
        });
      } else if (action === 'cloud-open-create-member') {
        if (typeof openCloudCreateMemberModal === 'function') openCloudCreateMemberModal();
      } else if (action === 'cloud-open-add-membership') {
        if (typeof openCloudAddMembershipModal === 'function') openCloudAddMembershipModal();
      } else if (action === 'cloud-open-transfer-member') {
        if (typeof openCloudTransferMemberModal === 'function') openCloudTransferMemberModal(btn.dataset.userId || '', btn.dataset.storeId || '');
      } else if (action === 'cloud-open-rename-brand') {
        if (typeof openCloudRenameBrandModal === 'function') openCloudRenameBrandModal();
      } else if (action === 'cloud-open-rename-store') {
        if (typeof openCloudRenameStoreModal === 'function') openCloudRenameStoreModal(btn.dataset.storeId || '', btn.dataset.storeName || '');
      } else if (action === 'cloud-open-deleted-stores') {
        if (typeof openCloudDeletedStoresModal === 'function') openCloudDeletedStoresModal();
      } else if (action === 'cloud-open-audit-logs') {
        if (typeof openCloudAuditLogsModal === 'function') openCloudAuditLogsModal(0);
      } else if (action === 'cloud-audit-more') {
        if (typeof openCloudAuditLogsModal === 'function') openCloudAuditLogsModal(Number(btn.dataset.offset) || 0);
      } else if (action === 'cloud-restore-store') {
        const targetStoreId = btn.dataset.storeId || '';
        if (!targetStoreId) return;
        cloudRestoreStore(targetStoreId).then((res) => {
          if (res.ok) {
            showToast('门店已恢复');
            cloudListMyStores().then(() => openAccountModal('edit'));
          } else {
            showToast(res.error || '恢复失败', true);
          }
        });
      } else if (action === 'cloud-delete-store') {
        const targetStoreId = btn.dataset.storeId || '';
        const targetStoreName = btn.dataset.storeName || '';
        if (!targetStoreId) return;
        openConfirmDialog({
          title: '删除门店',
          message: `软删除「${targetStoreName}」：成员将不能进入该店，数据归档保留，30 天内可在「已删除门店」恢复。请输入门店名称确认。`,
          confirmText: '删除门店',
          icon: 'trash-2',
          danger: true,
          input: { value: '', placeholder: `请输入「${targetStoreName}」`, maxLength: 60 },
          onConfirm: (rawInput) => {
            const confirmName = String(rawInput || '').trim();
            if (confirmName !== targetStoreName) {
              showToast('门店名称不一致，已取消删除', true);
              return;
            }
            const wasCurrent = typeof getCurrentCloudStoreId === 'function' && getCurrentCloudStoreId() === targetStoreId;
            cloudDeleteStore(targetStoreId, confirmName).then((res) => {
              if (!res.ok) {
                showToast(res.error || '删除失败', true);
                return;
              }
              showToast('门店已删除（30 天内可恢复）');
              if (wasCurrent && typeof cloudRefreshSession === 'function') {
                cloudRefreshSession().then(() => { closeModal(); render(); });
              } else {
                cloudListMyStores().then(() => openAccountModal('edit'));
              }
            });
          }
        });
      } else if (action === 'cloud-remove-member-from-store') {
        const userId = btn.dataset.userId || '';
        const storeId = btn.dataset.storeId || '';
        const uname = btn.dataset.username || '';
        openConfirmDialog({
          title: '移出本店',
          message: `把账号「${uname}」移出本店？只断开本店关系，账号本身和其他门店资格不受影响。`,
          confirmText: '移出',
          icon: 'user-minus',
          danger: true,
          onConfirm: () => {
            cloudRemoveMemberFromStore(userId, storeId).then((res) => {
              if (res.ok) {
                showToast('已移出本店');
                openAccountModal('edit');
              } else {
                showToast(res.error || '移出失败', true);
              }
            });
          }
        });
      } else if (action === 'cloud-toggle-account-active') {
        const userId = btn.dataset.userId || '';
        const uname = btn.dataset.username || '';
        const nextActive = btn.dataset.nextActive === '1';
        openConfirmDialog({
          title: nextActive ? '启用账号' : '停用账号',
          message: nextActive
            ? `启用账号「${uname}」？启用后可按各门店角色登录。`
            : `全局停用账号「${uname}」？该账号将不能登录任何门店（与「本店停用」不同）。`,
          confirmText: nextActive ? '启用' : '停用账号',
          icon: nextActive ? 'play-circle' : 'pause-circle',
          danger: !nextActive,
          onConfirm: () => {
            cloudDisableAccount(userId, nextActive).then((res) => {
              if (res.ok) {
                showToast(nextActive ? '账号已启用' : '账号已停用');
                openAccountModal('edit');
              } else {
                showToast(res.error || '操作失败', true);
              }
            });
          }
        });
      } else if (action === 'cloud-open-create-store') {
        if (typeof openCloudCreateStoreModal === 'function') openCloudCreateStoreModal();
      } else if (action === 'cloud-open-transfer-owner') {
        if (typeof openCloudTransferBrandOwnerModal === 'function') openCloudTransferBrandOwnerModal();
      } else if (action === 'cloud-open-delete-account') {
        if (typeof openCloudDeleteAccountModal === 'function') openCloudDeleteAccountModal();
      } else if (action === 'cloud-switch-store') {
        const targetStoreId = btn.dataset.storeId || '';
        if (!targetStoreId) return;
        showToast('正在切换门店…');
        cloudSwitchStore(targetStoreId).then((res) => {
          if (res.ok) {
            closeModal();
            render();
            showToast(`已切换至「${(res.store && res.store.name) || '新门店'}」`);
          } else {
            showToast(res.error || '切换门店失败', true);
          }
        });
      } else if (action === 'cloud-toggle-store-status') {
        const targetStoreId = btn.dataset.storeId || '';
        const nextStatus = btn.dataset.nextStatus === 'archived' ? 'archived' : 'active';
        if (!targetStoreId) return;
        openConfirmDialog({
          title: nextStatus === 'archived' ? '停用门店' : '启用门店',
          message: nextStatus === 'archived' ? '停用后成员将无法进入该门店（多店成员自动落其他可用店），数据完整保留。与删除不同，可随时启用。确定继续吗？' : '确定启用该门店的正常使用吗？',
          confirmText: nextStatus === 'archived' ? '停用' : '启用',
          icon: nextStatus === 'archived' ? 'pause-circle' : 'play-circle',
          danger: nextStatus === 'archived',
          onConfirm: () => {
            const wasCurrent = typeof getCurrentCloudStoreId === 'function' && getCurrentCloudStoreId() === targetStoreId;
            cloudUpdateStoreStatus(targetStoreId, nextStatus).then((res) => {
              if (res.ok) {
                showToast(nextStatus === 'archived' ? '门店已停用' : '门店已启用');
                if (wasCurrent && nextStatus === 'archived' && typeof cloudRefreshSession === 'function') {
                  cloudRefreshSession().then(() => { closeModal(); render(); });
                } else {
                  cloudListMyStores().then(() => openAccountModal('edit'));
                }
              } else {
                showToast(res.error || '操作失败', true);
              }
            });
          }
        });
      } else if (action === 'cloud-open-member-perms') {
        const userId = btn.dataset.userId || '';
        if (userId && typeof openCloudMemberPermissionsModal === 'function') {
          openCloudMemberPermissionsModal(userId);
        }
      } else if (action === 'open-material-catalog') {
        if (typeof openMaterialCatalogModal === 'function') openMaterialCatalogModal();
      } else if (action === 'delete-material-catalog-item') {
        const matId = btn.dataset.id || '';
        if (!matId || !Array.isArray(state.materialCatalog)) return;
        openConfirmDialog({
          title: '删除总部标准物料',
          message: '确定从总部物料库删除此项吗？门店已导入的库存不受影响。',
          confirmText: '删除',
          icon: 'trash-2',
          onConfirm: () => {
            state.materialCatalog = state.materialCatalog.filter(m => m && m.id !== matId);
            saveState();
            if (typeof openMaterialCatalogModal === 'function') openMaterialCatalogModal();
            renderProfile();
            showToast('已删除总部物料');
          }
        });
      } else if (action === 'toggle-hide-brand-recipe' || action === 'toggle-hide-brand-sop') {
        // 主列表按钮由 app.js main 分发器处理；这里保留给「已隐藏」管理弹窗内的恢复按钮
        const type = action === 'toggle-hide-brand-sop' ? 'sop' : 'recipe';
        const itemId = btn.dataset.id || '';
        const nextHidden = btn.dataset.hidden === '1';
        if (itemId && typeof setBrandItemHidden === 'function') {
          if (typeof guardCloudWritable === 'function' && !guardCloudWritable('修改门店数据')) return;
          setBrandItemHidden(type, itemId, nextHidden);
          saveState();
          render();
          const form = document.getElementById('modal-form');
          if (form && form.dataset.mode === 'hidden-brand-items' && typeof openHiddenBrandItemsModal === 'function') {
            openHiddenBrandItemsModal();
          }
          showToast(nextHidden
            ? (type === 'sop' ? '已在本店隐藏该总部备料' : '已在本店隐藏该总部配方')
            : (type === 'sop' ? '已恢复显示该总部备料' : '已恢复显示该总部配方'));
        }
      } else if (action === 'restore-all-hidden-brand') {
        if (typeof guardCloudWritable === 'function' && !guardCloudWritable('修改门店数据')) return;
        const hidden = typeof getHiddenBrandItems === 'function' ? getHiddenBrandItems() : { recipes: [], sops: [] };
        hidden.recipes.forEach(r => setBrandItemHidden('recipe', r.id, false));
        hidden.sops.forEach(d => setBrandItemHidden('sop', d.id, false));
        saveState();
        render();
        if (typeof openHiddenBrandItemsModal === 'function') openHiddenBrandItemsModal();
        showToast('已恢复全部已隐藏条目');
      } else if (action === 'cloud-toggle-member-role') {
        const userId = btn.dataset.userId;
        const storeId = btn.dataset.storeId || (typeof getCurrentCloudStoreId === 'function' ? getCurrentCloudStoreId() : '');
        const nextRole = btn.dataset.nextRole || 'viewer';
        cloudUpdateMember({ userId, storeId, role: nextRole }).then((res) => {
          if (res.ok) {
            showToast(`已设为${typeof getCloudRoleLabel === 'function' ? getCloudRoleLabel(nextRole) : nextRole}`);
            openAccountModal('edit');
          } else {
            showToast(res.error || '修改权限失败', true);
          }
        });
      } else if (action === 'cloud-toggle-member-active') {
        const userId = btn.dataset.userId;
        const storeId = btn.dataset.storeId || (typeof getCurrentCloudStoreId === 'function' ? getCurrentCloudStoreId() : '');
        const nextActive = btn.dataset.nextActive === '1';
        cloudUpdateMember({ userId, storeId, active: nextActive }).then((res) => {
          if (res.ok) {
            showToast(nextActive ? '已在本店启用' : '已在本店停用');
            openAccountModal('edit');
          } else {
            showToast(res.error || '更新状态失败', true);
          }
        });
      } else if (action === 'cloud-reset-member-pwd') {
        const userId = btn.dataset.userId;
        const uname = btn.dataset.username || '';
        openConfirmDialog({
          title: '重置成员密码',
          message: `为账号「${uname}」设置新密码（至少 8 位）。`,
          confirmText: '保存密码',
          cancelText: '取消',
          icon: 'key-round',
          danger: false,
          input: { value: '', placeholder: '请输入至少 8 位新密码', maxLength: 60 },
          onConfirm: (newPwd) => {
            const clean = String(newPwd || '').trim();
            if (clean.length < 8) {
              showToast('密码长度至少 8 位', true);
              return;
            }
            cloudUpdateMember({ userId, storeId: btn.dataset.storeId || (typeof getCurrentCloudStoreId === 'function' ? getCurrentCloudStoreId() : ''), password: clean }).then((res) => {
              if (res.ok) showToast(`已重置「${uname}」密码`);
              else showToast(res.error || '重置失败', true);
            });
          }
        });
      } else if (action === 'cloud-open-change-pwd') {
        if (typeof openCloudChangePasswordModal === 'function') openCloudChangePasswordModal();
      } else if (action === 'cloud-open-bind-email') {
        if (typeof openCloudBindEmailModal === 'function') openCloudBindEmailModal();
      } else if (action === 'cloud-send-bind-email-code') {
        const emailInp = document.getElementById('bind-email-input');
        const box = document.getElementById('cloud-status-box');
        const email = emailInp ? String(emailInp.value || '').trim() : '';
        const emailValid = typeof isValidEmailAddress === 'function'
          ? isValidEmailAddress(email)
          : (/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email) && email.length <= 120);
        if (!emailValid) {
          if (box) {
            box.classList.remove('hidden');
            box.style.color = '#C81E1E';
            box.textContent = '请输入有效的邮箱地址';
          }
          showToast('请输入有效的邮箱地址', true);
          return;
        }
        if (btn.dataset.cooling === '1') return;
        btn.disabled = true;
        btn.dataset.cooling = '1';
        btn.textContent = '发送中…';
        cloudSendEmailCode(email, 'bind').then((res) => {
          if (!res.ok) {
            btn.disabled = false;
            delete btn.dataset.cooling;
            btn.textContent = '发送验证码';
            if (box) {
              box.classList.remove('hidden');
              box.style.color = '#C81E1E';
              box.textContent = res.error || '发送失败';
            }
            showToast(res.error || '发送失败', true);
            return;
          }
          if (box) {
            box.classList.remove('hidden');
            box.style.color = '#1E7A50';
            box.textContent = res.message || '验证码已发送至邮箱，10 分钟内有效';
          }
          showToast('验证码已发送');
          if (typeof startEmailSendCountdown === 'function') {
            startEmailSendCountdown(btn, 60, {
              doneText: '重新发送',
              onTick: () => {},
              onDone: () => { delete btn.dataset.cooling; }
            });
          } else {
            btn.disabled = false;
            delete btn.dataset.cooling;
            btn.textContent = '重新发送';
          }
        }).catch(() => {
          btn.disabled = false;
          delete btn.dataset.cooling;
          btn.textContent = '发送验证码';
          showToast('网络请求失败，请稍后重试', true);
        });
      } else if (action === 'cloud-logout') {
        openConfirmDialog({
          title: '退出云端账号',
          message: '确定退出当前云端账号吗？退出后将返回登录界面。',
          confirmText: '退出',
          icon: 'log-out',
          onConfirm: () => {
            cloudLogout().then(() => {
              closeModal();
              render();
              showToast('已退出云端账号');
            });
          }
        });
      } else if (action === 'webdav-fill-jianguoyun') {
        const inp = document.getElementById('webdav-server-input');
        if (inp) {
          inp.value = 'https://dav.jianguoyun.com/dav/';
          showToast('已填入坚果云 WebDAV 地址');
        }
      } else if (action === 'webdav-toggle-mod') {
        const mod = btn.dataset.mod;
        const inp = mod ? document.getElementById(`webdav-mod-input-${mod}`) : null;
        if (inp) {
          const next = inp.value !== '1';
          inp.value = next ? '1' : '0';
          syncWebDavSelectionUI();
        }
      } else if (action === 'webdav-select-preset') {
        const preset = btn.dataset.preset;
        WEBDAV_BACKUP_MODULES.forEach((m) => {
          const inp = document.getElementById(`webdav-mod-input-${m.key}`);
          if (!inp) return;
          if (preset === 'all') inp.value = '1';
          else if (preset === 'none') inp.value = '0';
          else inp.value = m.defaultOn ? '1' : '0';
        });
        syncWebDavSelectionUI();
      } else if (action === 'webdav-test') {
        const draft = readDraftWebDavFromForm();
        const box = document.getElementById('webdav-status-box');
        if (box) {
          box.classList.remove('hidden');
          box.style.color = 'var(--muted)';
          box.textContent = '正在测试 WebDAV 连接…';
        }
        testWebDavConnection(draft).then((res) => {
          if (box) {
            box.classList.remove('hidden');
            box.style.color = res.ok ? '#1E7A50' : '#C81E1E';
            box.textContent = res.msg;
          }
          showToast(res.ok ? 'WebDAV 连接成功' : res.msg);
        });
      } else if (action === 'webdav-upload') {
        const draft = readDraftWebDavFromForm();
        const box = document.getElementById('webdav-status-box');
        const showErr = (msg) => {
          if (box) {
            box.classList.remove('hidden');
            box.style.color = '#C81E1E';
            box.textContent = msg;
          }
          showToast(msg);
        };
        if (getWebDavSelectionKeys(draft.backupSelection).length === 0) {
          showErr('请先勾选至少 1 个需要上传的模块');
          return;
        }
        const resolved = resolveWebDavFolderUrl(draft);
        if (!resolved.ok) {
          showErr(resolved.msg);
          return;
        }
        if (!draft.username || !draft.password) {
          showErr('请先填写账号和应用密码');
          return;
        }
        saveWebDavConfig(draft);
        openConfirmDialog({
          title: '上传云端备份',
          message: '可为本次备份自定义名称（选填，留空自动命名）。',
          confirmText: '开始上传',
          cancelText: '取消',
          icon: 'cloud-upload',
          danger: false,
          input: {
            value: '',
            placeholder: '例如：配方备份',
            maxLength: 40,
            hint: '填写后自动附加时间戳，如：配方备份_YYYYMMDD_HHMMSS.json'
          },
          onConfirm: (rawName) => {
            const customFileName = String(rawName || '').trim();
            if (box) {
              box.classList.remove('hidden');
              box.style.color = 'var(--muted)';
              box.textContent = '正在上传备份到云端…';
            }
            uploadWebDavBackup(draft, customFileName).then((res) => {
              if (box) {
                box.classList.remove('hidden');
                box.style.color = res.ok ? '#1E7A50' : '#C81E1E';
                box.textContent = res.msg;
              }
              showToast(res.msg);
              if (res.ok) {
                renderProfile();
                listWebDavBackups(draft).then((lr) => {
                  if (lr.ok) renderWebDavRemoteList(lr.files);
                });
              }
            });
          }
        });
      } else if (action === 'webdav-list') {
        const draft = readDraftWebDavFromForm();
        const box = document.getElementById('webdav-status-box');
        const listBox = document.getElementById('webdav-remote-list');
        if (listBox) listBox.innerHTML = `<p class="text-[12px] text-center py-2" style="color: var(--muted);">正在读取云端备份…</p>`;
        listWebDavBackups(draft).then((res) => {
          if (box) {
            box.classList.remove('hidden');
            box.style.color = res.ok ? '#1E7A50' : '#C81E1E';
            box.textContent = res.msg;
          }
          if (res.ok) {
            renderWebDavRemoteList(res.files);
          } else if (listBox) {
            listBox.innerHTML = `<p class="text-[12px] text-center py-2" style="color: #C81E1E;">读取失败</p>`;
          }
        });
      } else if (action === 'webdav-restore-merge' || action === 'webdav-restore-replace') {
        const idx = Number(btn.dataset.index);
        const file = __webdavRemoteFiles && __webdavRemoteFiles[idx];
        if (!file) return;
        const isMerge = action === 'webdav-restore-merge';
        const draft = readDraftWebDavFromForm();
        const box = document.getElementById('webdav-status-box');
        if (box) {
          box.classList.remove('hidden');
          box.style.color = 'var(--muted)';
          box.textContent = `正在下载 ${file.name}…`;
        }
        downloadWebDavBackup(draft, file.url).then((res) => {
          if (!res.ok) {
            if (box) {
              box.classList.remove('hidden');
              box.style.color = '#C81E1E';
              box.textContent = res.msg;
            }
            showToast(res.msg);
            return;
          }
          const partial = applyPartialWebDavRestore(state, res.data, isMerge);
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
              title: isMerge ? '按模块合并云端备份' : '按模块覆盖云端备份',
              message: `检测到分模块备份「${file.name}」，仅${isMerge ? '合并' : '覆盖'}：${labelText}${updHint}${skpHint}${olderHint}。未包含的本地模块保持不变。`,
              confirmText: isMerge ? '确认合并' : '确认覆盖',
              icon: 'cloud-download',
              onConfirm: () => {
                const prev = state;
                const sanitizedPartial = sanitizeState(partial.state);
                if (!sanitizedPartial) {
                  showToast('分模块备份内容格式异常，已取消恢复');
                  return;
                }
                if (prev.settings && prev.settings.printer && prev.settings.printer.ukey && sanitizedPartial.settings && sanitizedPartial.settings.printer && !sanitizedPartial.settings.printer.ukey) {
                  sanitizedPartial.settings.printer.ukey = prev.settings.printer.ukey;
                }
                if (prev.settings && prev.settings.ai && prev.settings.ai.apiKey && sanitizedPartial.settings && sanitizedPartial.settings.ai && !sanitizedPartial.settings.ai.apiKey) {
                  sanitizedPartial.settings.ai.apiKey = prev.settings.ai.apiKey;
                }
                state = sanitizedPartial;
                if (!saveState()) {
                  state = prev;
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
                if (partial.webdavAccount) {
                  const curCfg = loadWebDavConfig();
                  saveWebDavConfig({
                    ...curCfg,
                    serverUrl: partial.webdavAccount.serverUrl || curCfg.serverUrl,
                    remoteDir: partial.webdavAccount.remoteDir !== undefined ? partial.webdavAccount.remoteDir : curCfg.remoteDir,
                    username: partial.webdavAccount.username || curCfg.username,
                    password: partial.webdavAccount.password || curCfg.password
                  });
                }
                closeModal();
                render();
                const pExtra = [
                  (upd.recipes + upd.sopDocs) > 0 ? `更新 ${upd.recipes + upd.sopDocs} 项` : '',
                  (skp.recipes + skp.sopDocs) > 0 ? `跳过相同 ${skp.recipes + skp.sopDocs} 项` : ''
                ].filter(Boolean).join('，');
                showToast(`已从云端${isMerge ? '合并' : '覆盖'}：${labelText}${isMerge && pExtra ? `（${pExtra}）` : ''}`);
              }
            });
            return;
          }
          if (isMerge) {
            const merged = mergeImportState(state, res.data);
            if (!merged) {
              showToast('云端备份格式无效');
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
              title: '增量合并云端备份',
              message: `从「${file.name}」合并新增：配方 ${added.recipes} 款、原料 ${added.inventory} 项、效期 ${added.batches} 条、备料 ${added.sopDocs} 项${updText}${skpText}${olderText}。`,
              confirmText: '合并',
              icon: 'cloud-download',
              onConfirm: () => {
                const prev = state;
                state = nextState;
                if (!saveState()) {
                  state = prev;
                  return;
                }
                closeModal();
                render();
                const extraToast = [
                  (updated.recipes + updated.sopDocs) > 0 ? `更新版本 ${updated.recipes + updated.sopDocs} 项` : '',
                  (skipped.recipes + skipped.sopDocs) > 0 ? `跳过相同 ${skipped.recipes + skipped.sopDocs} 项` : ''
                ].filter(Boolean).join('，');
                showToast(`已从云端合并新增 ${added.recipes} 配方 / ${added.inventory} 原料${extraToast ? `，${extraToast}` : ''}`);
              }
            });
          } else {
            const clean = sanitizeState(res.data);
            if (!clean) {
              showToast('云端备份格式无效');
              return;
            }
            openConfirmDialog({
              title: '覆盖恢复云端备份',
              message: `将用「${file.name}」覆盖当前数据（配方 ${clean.recipes.length} 款、原料 ${clean.inventory.length} 项、效期 ${clean.batches.length} 条）。`,
              confirmText: '覆盖',
              icon: 'cloud-download',
              onConfirm: () => {
                const prev = state;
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
                  state = prev;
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
                closeModal();
                render();
                showToast('已从云端覆盖恢复数据');
              }
            });
          }
        });
      } else if (action === 'goto-printer-settings') {
        openPrinterSettingsModal();
      } else if (action === 'toggle-recipe-favorite') {
        draftFavorite = !draftFavorite;
        const hiddenInput = document.getElementById('recipe-favorite-input');
        if (hiddenInput) hiddenInput.value = draftFavorite ? '1' : '0';
        btn.classList.toggle('is-on', draftFavorite);
        btn.setAttribute('aria-checked', draftFavorite ? 'true' : 'false');
      } else if (action === 'toggle-recipe-isnew') {
        draftIsNew = !draftIsNew;
        if (draftIsNew) {
          draftNewUntil = offsetDate(30);
        } else {
          draftNewUntil = '';
        }
        const hiddenNew = document.getElementById('recipe-isnew-input');
        const hiddenUntil = document.getElementById('recipe-newuntil-input');
        const hintEl = document.getElementById('recipe-new-until-hint');
        if (hiddenNew) hiddenNew.value = draftIsNew ? '1' : '0';
        if (hiddenUntil) hiddenUntil.value = draftNewUntil;
        if (hintEl) hintEl.textContent = draftIsNew && draftNewUntil ? `展示至 ${draftNewUntil}` : '默认展示 30 天';
        btn.classList.toggle('is-on', draftIsNew);
        btn.setAttribute('aria-checked', draftIsNew ? 'true' : 'false');
      } else if (action === 'switch-create-formula') {
        const nextKind = btn.dataset.kind;
        const form = document.getElementById('modal-form');
        const curNameEl = form ? (form.querySelector('input[name="name"]') || form.querySelector('input[name="title"]')) : null;
        const typedName = curNameEl ? String(curNameEl.value || '') : '';
        if (nextKind === 'kb' && typeof openKbModal === 'function') {
          openKbModal(null);
          const nextTitleEl = form ? form.querySelector('input[name="title"]') : null;
          if (nextTitleEl && typedName) nextTitleEl.value = typedName;
        } else if (nextKind === 'recipe' && typeof openRecipeModal === 'function') {
          openRecipeModal(null);
          const nextNameEl = form ? form.querySelector('input[name="name"]') : null;
          if (nextNameEl && typedName) nextNameEl.value = typedName;
        }
      } else if (action === 'switch-draft-prep-variant') {
        const idx = Number(btn.dataset.index);
        if (Number.isInteger(idx) && idx >= 0 && idx < draftPrepVariants.length) {
          activeDraftPrepVariantIndex = idx;
          renderPrepVariantEditorList();
        }
      } else if (action === 'toggle-prep-portion-row') {
        showAddPrepPortionRow = !showAddPrepPortionRow;
        const rowEl = document.getElementById('prep-add-portion-row');
        if (rowEl) {
          rowEl.classList.toggle('hidden', !showAddPrepPortionRow);
          if (showAddPrepPortionRow) {
            const inp = document.getElementById('new-prep-portion-input');
            if (inp) inp.focus();
          }
        }
      } else if (action === 'cancel-prep-portion-row') {
        showAddPrepPortionRow = false;
        const rowEl = document.getElementById('prep-add-portion-row');
        if (rowEl) rowEl.classList.add('hidden');
        const inp = document.getElementById('new-prep-portion-input');
        if (inp) inp.value = '';
      } else if (action === 'add-prep-portion') {
        const inp = document.getElementById('new-prep-portion-input');
        if (inp) {
          addDraftPrepVariant(inp.value);
          inp.value = '';
        }
      } else if (action === 'remove-prep-portion') {
        const idx = Number(btn.dataset.index);
        if (Number.isInteger(idx) && idx >= 0 && idx < draftPrepVariants.length) {
          const targetVar = draftPrepVariants[idx];
          const hasContent = Boolean(String(targetVar.ingredients || '').trim() || String(targetVar.yieldInfo || '').trim());
          const doRemove = () => {
            if (idx >= 0 && idx < draftPrepVariants.length) {
              draftPrepVariants.splice(idx, 1);
              activeDraftPrepVariantIndex = Math.max(0, Math.min(activeDraftPrepVariantIndex, draftPrepVariants.length - 1));
              renderPrepVariantEditorList();
            }
          };
          if (hasContent) {
            openConfirmDialog({
              title: '移除份量配比',
              message: `确定移除「${targetVar.size || '该份量'}」及其已填写的配比与参考出杯吗？`,
              confirmText: '移除',
              icon: 'trash-2',
              onConfirm: doRemove
            });
          } else {
            doRemove();
          }
        }
      } else if (action === 'delete-kb-modal') {
        const delId = btn.dataset.id;
        const target = getSopDocs().find(d => d.id === delId);
        openConfirmDialog({
          title: '删除备料',
          message: target ? `确定删除「${target.title}」吗？删除后无法恢复。` : '确定删除这条备料吗？',
          confirmText: '删除',
          icon: 'trash-2',
          onConfirm: () => {
            state.sopDocs = getSopDocs().filter(d => d.id !== delId);
            delete selectedPrepSizes[delId];
            if (expandedKbId === delId) expandedKbId = null;
            saveState();
            closeModal();
            render();
            showToast('已删除备料');
          }
        });
      } else if (action === 'switch-draft-variant') {
        const idx = Number(btn.dataset.index);
        if (Number.isInteger(idx) && idx >= 0 && idx < draftVariants.length) {
          activeDraftVariantIndex = idx;
          renderVariantEditorList();
        }
      } else if (action === 'toggle-custom-variant-row') {
        showCustomSizeRow = !showCustomSizeRow;
        const customRowEl = document.getElementById('custom-size-row');
        if (customRowEl) {
          customRowEl.classList.toggle('hidden', !showCustomSizeRow);
          if (showCustomSizeRow) {
            const input = document.getElementById('custom-size-input');
            if (input) input.focus();
          }
        }
      } else if (action === 'cancel-custom-variant-row') {
        showCustomSizeRow = false;
        const customRowEl = document.getElementById('custom-size-row');
        if (customRowEl) customRowEl.classList.add('hidden');
        const input = document.getElementById('custom-size-input');
        if (input) input.value = '';
      } else if (action === 'add-preset-variant') {
        addDraftVariant(btn.dataset.size);
      } else if (action === 'add-custom-variant') {
        const input = document.getElementById('custom-size-input');
        if (input) {
          addDraftVariant(input.value);
          input.value = '';
        }
      } else if (action === 'toggle-snippet-input') {
        const target = btn.dataset.target;
        snippetInputTarget = snippetInputTarget === target ? null : target;
        renderVariantEditorList();
        if (snippetInputTarget) {
          const inp = document.getElementById(`new-snippet-input-${snippetInputTarget}`);
          if (inp) inp.focus();
        }
      } else if (action === 'cancel-snippet-input') {
        snippetInputTarget = null;
        renderVariantEditorList();
      } else if (action === 'confirm-add-snippet') {
        const target = btn.dataset.target;
        const inp = document.getElementById(`new-snippet-input-${target}`);
        const res = addRecipeSnippet(inp ? inp.value : '', target === 'ingredient');
        if (res.ok) {
          snippetInputTarget = null;
          renderVariantEditorList();
          showToast(`已添加标签「${res.tag}」`);
        } else {
          showToast(res.msg);
        }
      } else if (action === 'insert-recipe-snippet') {
        insertRecipeSnippet(btn.dataset.tag, btn.dataset.target === 'ingredient');
      } else if (action === 'remove-recipe-snippet') {
        const tag = btn.dataset.tag;
        const isIng = btn.dataset.target === 'ingredient';
        openConfirmDialog({
          title: '删除快捷标签',
          message: `确定删除标签「${tag}」吗？`,
          confirmText: '删除',
          icon: 'trash-2',
          onConfirm: () => {
            removeRecipeSnippet(tag, isIng);
            renderVariantEditorList();
            showToast(`已删除标签「${tag}」`);
          }
        });
      } else if (action === 'toggle-st-preview') {
        const logId = btn.dataset.id;
        const box = logId ? document.getElementById(`st-preview-${logId}`) : null;
        if (box) {
          const isHidden = box.classList.toggle('hidden');
          btn.textContent = isHidden ? '查看' : '收起';
        }
      } else if (action === 'copy-st-report') {
        const logId = btn.dataset.id;
        const rec = getStocktakeLogs().find(r => r.id === logId);
        if (rec) {
          copyTextToClipboard(buildStocktakeLogReportText(rec)).then(() => showToast('已复制盘点报告'));
        }
      } else if (action === 'delete-st-log') {
        const logId = btn.dataset.id;
        const rec = getStocktakeLogs().find(r => r.id === logId);
        if (!rec) return;
        openConfirmDialog({
          title: '删除盘点记录',
          message: `确定删除 ${rec.savedAt}（${rec.scopeLabel}）的盘点记录吗？`,
          confirmText: '删除',
          icon: 'trash-2',
          onConfirm: () => {
            deleteStocktakeLog(logId);
            saveState();
            render();
            openStocktakeHistoryModal();
            showToast('已删除盘点记录');
          }
        });
      } else if (action === 'toggle-rev-preview') {
        const revId = btn.dataset.rev;
        const box = revId ? document.getElementById(`rev-preview-${revId}`) : null;
        if (box) {
          const isHidden = box.classList.toggle('hidden');
          btn.textContent = isHidden ? '查看' : '收起';
        }
      } else if (action === 'save-recipe-new-version') {
        const form = document.getElementById('modal-form');
        const editId = btn.dataset.id || (form && form.dataset.editId);
        if (!form || !editId) return;
        const fd = new FormData(form);
        const name = String(fd.get('name') || '').trim();
        const variants = collectDraftVariants();
        if (!name) {
          showToast('饮品名称不能为空');
          return;
        }
        const editRecipeTarget = state.recipes.find(r => r.id === editId);
        const editRecipeOrigin = (editRecipeTarget && editRecipeTarget.origin === 'store') ? 'store' : 'brand';
        const sameOriginRecipes = state.recipes.filter(r => ((r && r.origin === 'store') ? 'store' : 'brand') === editRecipeOrigin);
        if (typeof findRecipeByName === 'function' && findRecipeByName(sameOriginRecipes, name, editId)) {
          showToast(`已存在同名配方「${name}」，请换个名称`);
          return;
        }
        if (variants.length === 0) {
          showToast('请至少填写一个杯型规格');
          return;
        }
        const noteInput = document.getElementById('recipe-version-note-input');
        const note = noteInput ? noteInput.value : '';
        const nextVer = saveRecipeNewVersion(editId, {
          name,
          category: String(fd.get('category') || ''),
          favorite: fd.get('favorite') === '1',
          isNew: fd.get('isNew') === '1',
          newUntil: fd.get('isNew') === '1' ? (String(fd.get('newUntil') || '').trim().slice(0, 10) || offsetDate(30)) : '',
          variants
        }, note, 'manual');
        if (nextVer !== null) {
          selectedSizes[editId] = variants[0].size;
          expandedRecipeId = editId;
          saveState();
          closeModal();
          render();
          showToast(`已保存为 v${nextVer}（旧版已留档）`);
        }
      } else if (action === 'save-kb-new-version') {
        const form = document.getElementById('modal-form');
        const editId = btn.dataset.id || (form && form.dataset.editId);
        if (!form || !editId) return;
        const fd = new FormData(form);
        const docTitle = String(fd.get('title') || '').trim();
        if (!docTitle) {
          showToast('备料名称不能为空');
          return;
        }
        const editDocTarget = getSopDocs().find(d => d.id === editId);
        const editDocOrigin = (editDocTarget && editDocTarget.origin === 'store') ? 'store' : 'brand';
        const sameOriginDocs = getSopDocs().filter(d => ((d && d.origin === 'store') ? 'store' : 'brand') === editDocOrigin);
        if (typeof findSopByTitle === 'function' && findSopByTitle(sameOriginDocs, docTitle, editId)) {
          showToast(`已存在同名备料「${docTitle}」，请换个名称`);
          return;
        }
        if (draftPrepVariants.some(v => !String(v.size || '').trim() && (String(v.ingredients || '').trim() || String(v.yieldInfo || '').trim()))) {
          showToast('存在未填写名称的份量，请补全或移除');
          return;
        }
        const nextVars = collectDraftPrepVariants();
        const noteInput = document.getElementById('kb-version-note-input');
        const note = noteInput ? noteInput.value : '';
        const nextVer = saveSopNewVersion(editId, {
          title: docTitle,
          category: String(fd.get('category') || ''),
          storage: String(fd.get('storage') || '').trim(),
          shelfLife: String(fd.get('shelfLife') || '').trim(),
          vessel: String(fd.get('vessel') || '').trim(),
          utensils: String(fd.get('utensils') || '').trim(),
          summary: String(fd.get('summary') || '').trim(),
          content: String(fd.get('content') || '').trim(),
          yieldInfo: String(fd.get('yieldInfo') || '').trim(),
          tips: String(fd.get('tips') || '').trim(),
          variants: nextVars
        }, note, 'manual');
        if (nextVer !== null) {
          if (nextVars.length > 0 && !nextVars.some(v => v.size === selectedPrepSizes[editId])) {
            selectedPrepSizes[editId] = nextVars[0].size;
          } else if (nextVars.length === 0) {
            delete selectedPrepSizes[editId];
          }
          expandedKbId = editId;
          saveState();
          closeModal();
          render();
          showToast(`已保存为 v${nextVer}（旧版已留档）`);
        }
      } else if (action === 'restore-recipe-rev') {
        const recipeId = btn.dataset.id;
        const revId = btn.dataset.rev;
        const recipe = state.recipes.find(r => r.id === recipeId);
        const rev = recipe && Array.isArray(recipe.revisions) ? recipe.revisions.find(x => x.id === revId) : null;
        if (!recipe || !rev) return;
        openConfirmDialog({
          title: '恢复历史版本',
          message: `确定将「${recipe.name}」恢复至 v${rev.version} 吗？当前版本会自动备份到历史记录。`,
          confirmText: '恢复',
          icon: 'undo-2',
          onConfirm: () => {
            const res = restoreRecipeRevision(recipeId, revId);
            if (res) {
              const updated = state.recipes.find(r => r.id === recipeId);
              if (updated) selectedSizes[recipeId] = updated.size;
              expandedRecipeId = recipeId;
              saveState();
              render();
              openRecipeHistoryModal(recipeId);
              showToast(`已恢复 v${res.restoredFrom}，当前为 v${res.nextVersion}`);
            }
          }
        });
      } else if (action === 'restore-kb-rev') {
        const docId = btn.dataset.id;
        const revId = btn.dataset.rev;
        const doc = getSopDocs().find(d => d.id === docId);
        const rev = doc && Array.isArray(doc.revisions) ? doc.revisions.find(x => x.id === revId) : null;
        if (!doc || !rev) return;
        openConfirmDialog({
          title: '恢复历史版本',
          message: `确定将「${doc.title}」恢复至 v${rev.version} 吗？当前版本会自动备份到历史记录。`,
          confirmText: '恢复',
          icon: 'undo-2',
          onConfirm: () => {
            const res = restoreSopRevision(docId, revId);
            if (res) {
              expandedKbId = docId;
              saveState();
              render();
              openKbHistoryModal(docId);
              showToast(`已恢复 v${res.restoredFrom}，当前为 v${res.nextVersion}`);
            }
          }
        });
      } else if (action === 'delete-recipe-modal') {
        const delId = btn.dataset.id;
        const target = state.recipes.find(r => r.id === delId);
        openConfirmDialog({
          title: '删除配方',
          message: target
            ? `确定删除配方「${target.name}」吗？删除后无法恢复。`
            : '确定删除这款配方吗？删除后无法恢复。',
          confirmText: '删除',
          icon: 'trash-2',
          onConfirm: () => {
            state.recipes = state.recipes.filter(r => r.id !== delId);
            delete selectedSizes[delId];
            if (expandedRecipeId === delId) expandedRecipeId = null;
            saveState();
            closeModal();
            render();
            showToast('已删除配方');
          }
        });
      } else if (action === 'move-recipe-cat') {
        const idx = Number(btn.dataset.index);
        const dir = Number(btn.dataset.dir);
        const cats = [...getRecipeCategories()];
        const nextIdx = idx + dir;
        if (Number.isInteger(idx) && (dir === -1 || dir === 1) && nextIdx >= 0 && nextIdx < cats.length) {
          const tmp = cats[idx];
          cats[idx] = cats[nextIdx];
          cats[nextIdx] = tmp;
          state.settings.recipeCategories = cats;
          saveState();
          renderRecipeCategoriesList();
          if (activeTab === 'recipes') renderFilterBar();
        }
      } else if (action === 'move-inv-cat') {
        const idx = Number(btn.dataset.index);
        const dir = Number(btn.dataset.dir);
        const cats = [...getInventoryCategories()];
        const nextIdx = idx + dir;
        if (Number.isInteger(idx) && (dir === -1 || dir === 1) && nextIdx >= 0 && nextIdx < cats.length) {
          const tmp = cats[idx];
          cats[idx] = cats[nextIdx];
          cats[nextIdx] = tmp;
          state.settings.inventoryCategories = cats;
          saveState();
          renderInventoryCategoriesList();
          if (activeTab === 'inventory') renderFilterBar();
        }
      } else if (action === 'move-prep-cat') {
        const idx = Number(btn.dataset.index);
        const dir = Number(btn.dataset.dir);
        const cats = [...getPrepCategories()];
        const nextIdx = idx + dir;
        if (Number.isInteger(idx) && (dir === -1 || dir === 1) && nextIdx >= 0 && nextIdx < cats.length) {
          const tmp = cats[idx];
          cats[idx] = cats[nextIdx];
          cats[nextIdx] = tmp;
          state.settings.prepCategories = cats;
          saveState();
          renderPrepCategoriesList();
          if (activeTab === 'kb') renderFilterBar();
        }
      } else if (action === 'add-recipe-cat') {
        const input = document.getElementById('new-recipe-cat-input');
        const nextName = input ? String(input.value || '').trim() : '';
        if (!nextName) {
          showToast('请输入分类名称');
          return;
        }
        const cats = getRecipeCategories();
        if (cats.includes(nextName)) {
          showToast(`分类「${nextName}」已存在`);
          return;
        }
        state.settings.recipeCategories = [...cats, nextName];
        saveState();
        input.value = '';
        renderRecipeCategoriesList();
        renderProfile();
        showToast(`已添加分类「${nextName}」`);
      } else if (action === 'rename-recipe-cat') {
        const idx = Number(btn.dataset.index);
        const cats = getRecipeCategories();
        const oldName = cats[idx];
        const rowInput = document.querySelector(`[data-cat-input="${idx}"]`);
        const newName = rowInput ? String(rowInput.value || '').trim() : '';
        if (!oldName || !newName) {
          showToast('分类名称不能为空');
          return;
        }
        if (newName === oldName) {
          showToast('名称未发生变化');
          return;
        }
        if (cats.some((c, i) => i !== idx && c === newName)) {
          showToast(`分类「${newName}」已存在`);
          return;
        }
        cats[idx] = newName;
        state.settings.recipeCategories = cats;
        let updatedCount = 0;
        state.recipes.forEach(r => {
          if (String(r.category || '').trim() === oldName) {
            r.category = newName;
            updatedCount++;
          }
        });
        if (filters.recipes === oldName) {
          filters.recipes = newName;
        }
        saveState();
        renderRecipeCategoriesList();
        renderRecipes();
        renderProfile();
        showToast(updatedCount > 0 ? `已改名为「${newName}」，同步更新 ${updatedCount} 款配方` : `已改名为「${newName}」`);
      } else if (action === 'delete-recipe-cat') {
        const idx = Number(btn.dataset.index);
        const cats = getRecipeCategories();
        if (cats.length <= 1) {
          showToast('至少保留一个分类');
          return;
        }
        const targetName = cats[idx];
        if (!targetName) return;
        const remaining = cats.filter((_, i) => i !== idx);
        const fallbackCat = remaining[0];
        const affectedCount = state.recipes.filter(r => String(r.category || '').trim() === targetName).length;
        openConfirmDialog({
          title: '删除配方分类',
          message: affectedCount > 0
            ? `确定删除分类「${targetName}」吗？其中的 ${affectedCount} 款配方将自动移至「${fallbackCat}」。`
            : `确定删除分类「${targetName}」吗？`,
          confirmText: '删除',
          icon: 'trash-2',
          onConfirm: () => {
            const curCats = getRecipeCategories();
            const curIdx = curCats.indexOf(targetName);
            if (curIdx === -1 || curCats.length <= 1) return;
            const nextCats = curCats.filter((_, i) => i !== curIdx);
            const nextFallback = nextCats[0];
            let movedCount = 0;
            state.recipes.forEach(r => {
              if (String(r.category || '').trim() === targetName) {
                r.category = nextFallback;
                movedCount++;
              }
            });
            if (filters.recipes === targetName) {
              filters.recipes = '全部';
            }
            state.settings.recipeCategories = nextCats;
            saveState();
            renderRecipeCategoriesList();
            renderRecipes();
            renderProfile();
            showToast(movedCount > 0 ? `已删除，${movedCount} 款配方已移至「${nextFallback}」` : `已删除分类「${targetName}」`);
          }
        });
      } else if (action === 'add-inv-cat') {
        const input = document.getElementById('new-inv-cat-input');
        const nextName = input ? String(input.value || '').trim() : '';
        if (!nextName) {
          showToast('请输入原料分类名称');
          return;
        }
        const cats = getInventoryCategories();
        if (cats.includes(nextName)) {
          showToast(`分类「${nextName}」已存在`);
          return;
        }
        state.settings.inventoryCategories = [...cats, nextName];
        saveState();
        input.value = '';
        renderInventoryCategoriesList();
        renderProfile();
        showToast(`已添加分类「${nextName}」`);
      } else if (action === 'rename-inv-cat') {
        const idx = Number(btn.dataset.index);
        const cats = getInventoryCategories();
        const oldName = cats[idx];
        const rowInput = document.querySelector(`[data-inv-cat-input="${idx}"]`);
        const newName = rowInput ? String(rowInput.value || '').trim() : '';
        if (!oldName || !newName) {
          showToast('分类名称不能为空');
          return;
        }
        if (newName === oldName) {
          showToast('名称未发生变化');
          return;
        }
        if (cats.some((c, i) => i !== idx && c === newName)) {
          showToast(`分类「${newName}」已存在`);
          return;
        }
        cats[idx] = newName;
        state.settings.inventoryCategories = cats;
        let updatedCount = 0;
        state.inventory.forEach(item => {
          if (String(item.category || '').trim() === oldName) {
            item.category = newName;
            updatedCount++;
          }
        });
        if (filters.inventory === oldName) {
          filters.inventory = newName;
        }
        saveState();
        renderInventoryCategoriesList();
        renderInventory();
        renderProfile();
        showToast(updatedCount > 0 ? `已改名为「${newName}」，同步更新 ${updatedCount} 项原料` : `已改名为「${newName}」`);
      } else if (action === 'delete-inv-cat') {
        const idx = Number(btn.dataset.index);
        const cats = getInventoryCategories();
        if (cats.length <= 1) {
          showToast('至少保留一个分类');
          return;
        }
        const targetName = cats[idx];
        if (!targetName) return;
        const remaining = cats.filter((_, i) => i !== idx);
        const fallbackCat = remaining[0];
        const affectedCount = state.inventory.filter(item => String(item.category || '').trim() === targetName).length;
        openConfirmDialog({
          title: '删除原料分类',
          message: affectedCount > 0
            ? `确定删除分类「${targetName}」吗？其中的 ${affectedCount} 项原料将自动移至「${fallbackCat}」。`
            : `确定删除分类「${targetName}」吗？`,
          confirmText: '删除',
          icon: 'trash-2',
          onConfirm: () => {
            const curCats = getInventoryCategories();
            const curIdx = curCats.indexOf(targetName);
            if (curIdx === -1 || curCats.length <= 1) return;
            const nextCats = curCats.filter((_, i) => i !== curIdx);
            const nextFallback = nextCats[0];
            let movedCount = 0;
            state.inventory.forEach(item => {
              if (String(item.category || '').trim() === targetName) {
                item.category = nextFallback;
                movedCount++;
              }
            });
            if (filters.inventory === targetName) {
              filters.inventory = '全部';
            }
            state.settings.inventoryCategories = nextCats;
            saveState();
            renderInventoryCategoriesList();
            renderInventory();
            renderProfile();
            showToast(movedCount > 0 ? `已删除，${movedCount} 项原料已移至「${nextFallback}」` : `已删除分类「${targetName}」`);
          }
        });
      } else if (action === 'add-prep-cat') {
        const input = document.getElementById('new-prep-cat-input');
        const nextName = input ? String(input.value || '').trim() : '';
        if (!nextName) {
          showToast('请输入备料分类名称');
          return;
        }
        const cats = getPrepCategories();
        if (cats.includes(nextName)) {
          showToast(`分类「${nextName}」已存在`);
          return;
        }
        state.settings.prepCategories = [...cats, nextName];
        saveState();
        input.value = '';
        renderPrepCategoriesList();
        renderProfile();
        showToast(`已添加分类「${nextName}」`);
      } else if (action === 'rename-prep-cat') {
        const idx = Number(btn.dataset.index);
        const cats = getPrepCategories();
        const oldName = cats[idx];
        const rowInput = document.querySelector(`[data-prep-cat-input="${idx}"]`);
        const newName = rowInput ? String(rowInput.value || '').trim() : '';
        if (!oldName || !newName) {
          showToast('分类名称不能为空');
          return;
        }
        if (newName === oldName) {
          showToast('名称未发生变化');
          return;
        }
        if (cats.some((c, i) => i !== idx && c === newName)) {
          showToast(`分类「${newName}」已存在`);
          return;
        }
        cats[idx] = newName;
        state.settings.prepCategories = cats;
        let updatedCount = 0;
        getSopDocs().forEach(doc => {
          if (String(doc.category || '').trim() === oldName) {
            doc.category = newName;
            updatedCount++;
          }
        });
        if (filters.kb === oldName) {
          filters.kb = newName;
        }
        saveState();
        renderPrepCategoriesList();
        renderKb();
        renderProfile();
        showToast(updatedCount > 0 ? `已改名为「${newName}」，同步更新 ${updatedCount} 项备料` : `已改名为「${newName}」`);
      } else if (action === 'delete-prep-cat') {
        const idx = Number(btn.dataset.index);
        const cats = getPrepCategories();
        if (cats.length <= 1) {
          showToast('至少保留一个分类');
          return;
        }
        const targetName = cats[idx];
        if (!targetName) return;
        const remaining = cats.filter((_, i) => i !== idx);
        const fallbackCat = remaining[0];
        const affectedCount = getSopDocs().filter(doc => String(doc.category || '').trim() === targetName).length;
        openConfirmDialog({
          title: '删除备料分类',
          message: affectedCount > 0
            ? `确定删除分类「${targetName}」吗？其中的 ${affectedCount} 项备料将自动移至「${fallbackCat}」。`
            : `确定删除分类「${targetName}」吗？`,
          confirmText: '删除',
          icon: 'trash-2',
          onConfirm: () => {
            const curCats = getPrepCategories();
            const curIdx = curCats.indexOf(targetName);
            if (curIdx === -1 || curCats.length <= 1) return;
            const nextCats = curCats.filter((_, i) => i !== curIdx);
            const nextFallback = nextCats[0];
            let movedCount = 0;
            getSopDocs().forEach(doc => {
              if (String(doc.category || '').trim() === targetName) {
                doc.category = nextFallback;
                movedCount++;
              }
            });
            if (filters.kb === targetName) {
              filters.kb = '全部';
            }
            state.settings.prepCategories = nextCats;
            saveState();
            renderPrepCategoriesList();
            renderKb();
            renderProfile();
            showToast(movedCount > 0 ? `已删除，${movedCount} 项备料已移至「${nextFallback}」` : `已删除分类「${targetName}」`);
          }
        });
      } else if (action === 'pick-avatar') {
        const input = document.getElementById('avatar-file-input');
        if (input) input.click();
      } else if (action === 'clear-avatar') {
        draftAvatar = '';
        const nameInput = document.getElementById('account-username-input');
        updateAvatarPreview(nameInput ? nameInput.value : (state.account && state.account.userName));
        showToast('已恢复默认文字头像');
      } else if (action === 'logout-modal') {
        openConfirmDialog({
          title: '退出登录',
          message: '确定退出当前门店账号吗？本机保存的配方、仓库与效期数据不会被删除。',
          confirmText: '退出',
          icon: 'log-out',
          onConfirm: () => {
            closeModal();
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
      } else if (action === 'delete-inventory-modal') {
        const delId = btn.dataset.id;
        const target = state.inventory.find(i => i.id === delId);
        openConfirmDialog({
          title: '删除原料',
          message: target
            ? `确定删除原料「${target.name}」吗？删除后无法恢复。`
            : '确定删除这项原料吗？删除后无法恢复。',
          confirmText: '删除',
          icon: 'trash-2',
          onConfirm: () => {
            state.inventory = state.inventory.filter(i => i.id !== delId);
            saveState();
            closeModal();
            render();
            showToast('已删除原料');
          }
        });
      } else if (action === 'delete-expiry-modal') {
        const delId = btn.dataset.id;
        const target = state.batches.find(b => b.id === delId);
        openConfirmDialog({
          title: '删除效期记录',
          message: target
            ? `确定删除效期批次「${target.name}」吗？删除后无法恢复。`
            : '确定删除这条效期记录吗？删除后无法恢复。',
          confirmText: '删除',
          icon: 'trash-2',
          onConfirm: () => {
            state.batches = state.batches.filter(b => b.id !== delId);
            saveState();
            closeModal();
            render();
            showToast('已删除效期批次');
          }
        });
      } else if (action === 'remove-variant') {
        const idx = Number(btn.dataset.index);
        if (draftVariants.length > 1 && Number.isInteger(idx) && idx >= 0 && idx < draftVariants.length) {
          const targetVar = draftVariants[idx];
          const hasContent = Boolean(
            String(targetVar.ingredients || '').trim() ||
            String(targetVar.steps || '').trim()
          );
          const doRemove = () => {
            if (draftVariants.length > 1 && idx >= 0 && idx < draftVariants.length) {
              draftVariants.splice(idx, 1);
              activeDraftVariantIndex = Math.max(0, Math.min(activeDraftVariantIndex, draftVariants.length - 1));
              renderVariantEditorList();
            }
          };
          if (hasContent) {
            openConfirmDialog({
              title: '移除杯型规格',
              message: `确定移除「${targetVar.size || '该杯型'}」及其已填写的配比与步骤吗？`,
              confirmText: '移除',
              icon: 'trash-2',
              onConfirm: doRemove
            });
          } else {
            doRemove();
          }
        }
      } else if (action === 'toggle-printer-direct') {
        const panel = document.getElementById('printer-direct-panel');
        if (panel) panel.classList.toggle('hidden');
      } else if (action === 'printer-region') {
        const nextRegion = btn.dataset.region === 'intl' ? 'intl' : 'cn';
        const inp = document.getElementById('printer-region-input');
        if (inp) inp.value = nextRegion;
        const apiInp = document.getElementById('printer-api-url-input');
        if (apiInp && typeof FEIE_REGION_URLS !== 'undefined') {
          apiInp.placeholder = FEIE_REGION_URLS[nextRegion];
        }
        document.querySelectorAll('[data-action="printer-region"]').forEach(el => {
          const active = el.dataset.region === nextRegion;
          el.classList.toggle('glass-pill-btn', active);
          el.classList.toggle('text-white', active);
          el.style.color = active ? '' : 'var(--muted)';
        });
      } else if (action === 'bind-feie-printer') {
        const draft = readDraftPrinterFromForm();
        const keyInput = document.getElementById('printer-key-input');
        const bindKey = keyInput ? String(keyInput.value || '').trim() : '';
        const box = document.getElementById('printer-test-result');
        if (box) {
          box.classList.remove('hidden');
          box.style.color = 'var(--muted)';
          box.textContent = '正在绑定并测试打印机连接…';
        }
        bindFeiePrinter({ sn: draft.sn, key: bindKey, region: draft.region }).then((res) => {
          if (!res.ok) {
            if (box) {
              box.classList.remove('hidden');
              box.style.color = '#C81E1E';
              box.textContent = `绑定失败：${res.msg}`;
            }
            showToast(res.msg, true);
            return;
          }
          // 绑定成功后立即保存不含 KEY 的配置，并查一次状态
          state.settings.printer = draft;
          saveState();
          if (keyInput) keyInput.value = '';
          queryFeiePrinterStatus(draft).then((st) => {
            if (box) {
              box.classList.remove('hidden');
              box.style.color = st.ok ? '#1E7A50' : '#B45309';
              box.textContent = st.ok
                ? `${res.msg} · 当前状态：${String(st.data || '在线')}`
                : `${res.msg}（状态查询：${st.msg}）`;
            }
            showToast(st.ok ? '绑定成功且打印机在线' : res.msg);
            renderProfile();
          });
        });
      } else if (action === 'test-printer-status') {
        const draft = readDraftPrinterFromForm();
        const box = document.getElementById('printer-test-result');
        if (box) {
          box.classList.remove('hidden');
          box.style.color = 'var(--muted)';
          box.textContent = '正在查询打印机状态...';
        }
        queryFeiePrinterStatus(draft).then((res) => {
          if (box) {
            box.classList.remove('hidden');
            box.style.color = res.ok ? '#1E7A50' : '#C81E1E';
            box.textContent = res.ok ? `连接成功：${String(res.data || '在线')}` : `查询失败：${res.msg}`;
          }
          showToast(res.ok ? '打印机状态查询成功' : res.msg);
        });
      } else if (action === 'test-printer-label') {
        const draft = readDraftPrinterFromForm();
        const box = document.getElementById('printer-test-result');
        if (box) {
          box.classList.remove('hidden');
          box.style.color = 'var(--muted)';
          box.textContent = '正在发送测试效期贴...';
        }
        const sampleBatch = {
          name: '测试效期贴 · 椰乳',
          storage: '冷藏',
          expiryDate: offsetDate(2),
          note: 'Tea Space 测试'
        };
        printExpiryLabel(sampleBatch, draft, 1).then((res) => {
          if (box) {
            box.classList.remove('hidden');
            box.style.color = res.ok ? '#1E7A50' : '#C81E1E';
            box.textContent = res.ok ? `已下发测试打印（单号：${String(res.data || 'ok')}）` : `打印失败：${res.msg}`;
          }
          showToast(res.ok ? '已发送测试效期贴' : res.msg);
        });
      }
    });

    document.getElementById('modal-form').addEventListener('submit', (e) => {
      e.preventDefault();
      const mode = e.target.dataset.mode || 'create';
      const fd = new FormData(e.target);

      if (mode === 'batch-move-category') {
        const customCat = String(fd.get('customCategory') || '').trim();
        const pickedCat = String(fd.get('category') || '').trim();
        const finalCat = customCat || pickedCat;
        if (!finalCat) {
          showToast('请选择或输入一个分类');
          return;
        }
        closeModal();
        if (typeof commitBatchMove === 'function') commitBatchMove(finalCat);
        return;
      }

      if (mode === 'ai-pick-recipe-category') {
        const mIdx = Number(e.target.dataset.msg);
        const cIdx = Number(e.target.dataset.card);
        const card = aiMessages[mIdx] && aiMessages[mIdx].cards && aiMessages[mIdx].cards[cIdx];
        const customCat = String(fd.get('customCategory') || '').trim();
        const pickedCat = String(fd.get('category') || '').trim();
        const finalCat = customCat || pickedCat;
        if (!finalCat) {
          showToast('请选择或输入一个分类');
          return;
        }
        closeModal();
        if (card && !card.done) {
          commitAiRecipeDraft(card, finalCat);
        }
        delete e.target.dataset.msg;
        delete e.target.dataset.card;
        return;
      }

      if (mode === 'account') {
        const nextStoreName = String(fd.get('storeName') || '').trim() || '我的奶茶铺';
        const nextUserName = String(fd.get('userName') || '').trim() || '店长';
        const nextPhone = String(fd.get('phone') || '').trim();
        const nextAvatar = sanitizeAvatarUrl(draftAvatar);
        const cloudSigned = typeof isCloudSignedIn === 'function' && isCloudSignedIn();
        const cloudCfgNow = cloudSigned && typeof loadCloudConfig === 'function' ? loadCloudConfig() : null;
        const prevCloudStoreName = cloudCfgNow && cloudCfgNow.store ? String(cloudCfgNow.store.name || '').trim() : '';
        state.account = {
          loggedIn: cloudSigned,
          storeName: nextStoreName,
          userName: nextUserName,
          role: String(fd.get('role') || state.account.role || '店长'),
          phone: nextPhone,
          avatar: nextAvatar
        };
        saveState();
        closeModal();
        render();
        showToast('登录信息已更新');
        if (cloudSigned && typeof cloudUpdateProfile === 'function') {
          if (typeof markUserSyncPending === 'function') markUserSyncPending('profile');
          cloudUpdateProfile({ displayName: nextUserName, phone: nextPhone, avatar: nextAvatar }).catch(() => {});
        }
        if (cloudSigned && typeof hasCloudPermission === 'function' && hasCloudPermission('storeManage') && nextStoreName !== prevCloudStoreName && typeof cloudUpdateStoreName === 'function') {
          cloudUpdateStoreName(nextStoreName, typeof getCurrentCloudStoreId === 'function' ? getCurrentCloudStoreId() : undefined).then(() => render()).catch(() => {});
        }
        return;
      }

      if (mode === 'inventory-settings') {
        closeModal();
        render();
        return;
      }

      if (mode === 'recipe-settings') {
        closeModal();
        render();
        return;
      }

      if (mode === 'prep-settings') {
        closeModal();
        render();
        return;
      }

      if (mode === 'check-update') {
        closeModal();
        return;
      }

      if (mode === 'print-label') {
        const target = __activePrintBatch;
        if (!target) {
          closeModal();
          return;
        }
        const cfg = getPrinterSettings();
        if (!cfg.sn) {
          openPrinterSettingsModal();
          return;
        }
        const copies = syncPrintCopiesUI(fd.get('copies'));
        const submitBtn = document.getElementById('print-modal-submit');
        const resultBox = document.getElementById('print-modal-result');
        if (submitBtn) {
          submitBtn.disabled = true;
          submitBtn.textContent = '正在发送打印…';
        }
        if (resultBox) resultBox.classList.add('hidden');
        printExpiryLabel(target, cfg, copies).then((res) => {
          if (res.ok) {
            closeModal();
            showToast(`已发送打印（${copies} 份）`);
          } else {
            if (submitBtn) {
              submitBtn.disabled = false;
              submitBtn.textContent = `确认打印（${copies} 份）`;
            }
            if (resultBox) {
              resultBox.classList.remove('hidden');
              resultBox.style.color = '#C81E1E';
              resultBox.textContent = `打印失败：${res.msg}`;
            }
            showToast(`打印失败：${res.msg}`);
          }
        });
        return;
      }

      if (mode === 'cloud-login' || mode === 'cloud-register') {
        const box = document.getElementById('cloud-status-box');
        const submitBtn = document.getElementById('cloud-auth-submit');
        const apiUrl = String(fd.get('apiUrl') || loadCloudConfig().apiUrl || CLOUD_DEFAULT_API_URL).trim();
        const username = String(fd.get('username') || '').trim();
        const password = String(fd.get('password') || '');
        const showErr = (msg) => {
          if (box) {
            box.classList.remove('hidden');
            box.style.color = '#C81E1E';
            box.textContent = msg;
          }
          showToast(msg, true);
        };
        if (!/^https:\/\//i.test(apiUrl)) {
          showErr('请填写有效的 https:// 云端 API 地址');
          return;
        }
        if (submitBtn) submitBtn.disabled = true;
        const req = mode === 'cloud-register'
          ? cloudRegisterOwner({
              apiUrl,
              storeName: String(fd.get('storeName') || '').trim(),
              displayName: String(fd.get('displayName') || '').trim(),
              username,
              password
            })
          : cloudLogin({ apiUrl, username, password });
        req.then((res) => {
          if (submitBtn) submitBtn.disabled = false;
          if (!res.ok) {
            showErr(res.error || '操作失败');
            return;
          }
          if (mode === 'cloud-login') {
            cloudIncrementalPull().then((pullRes) => {
              applyReadOnlyChrome();
              render();
              if (pullRes.ok && pullRes.hasPayload) {
                showToast(`已登录并同步门店数据（v${pullRes.dataVersion || 0}）`);
              } else {
                showToast('登录成功（云端暂无历史数据）');
              }
              openCloudSyncModal();
            });
          } else {
            applyReadOnlyChrome();
            render();
            showToast('门店已创建并登录');
            openCloudSyncModal();
          }
        });
        return;
      }

      if (mode === 'cloud-create-member') {
        const box = document.getElementById('cloud-status-box');
        const payload = {
          displayName: String(fd.get('displayName') || '').trim(),
          username: String(fd.get('username') || '').trim(),
          password: String(fd.get('password') || ''),
          role: String(fd.get('role') || 'viewer'),
          storeId: String(fd.get('storeId') || '').trim() || (typeof getCurrentCloudStoreId === 'function' ? getCurrentCloudStoreId() : '')
        };
        cloudCreateMember(payload).then((res) => {
          if (!res.ok) {
            if (box) {
              box.classList.remove('hidden');
              box.style.color = '#C81E1E';
              box.textContent = res.error || '创建失败';
            }
            showToast(res.error || '创建失败', true);
            return;
          }
          showToast(`已创建账号「${payload.displayName || payload.username}」`);
          openAccountModal('edit');
        });
        return;
      }

      if (mode === 'cloud-add-membership' || mode === 'cloud-transfer-member'
        || mode === 'cloud-rename-brand' || mode === 'cloud-rename-store') {
        const box = document.getElementById('cloud-status-box');
        const showBoxErr = (msg) => {
          if (box) {
            box.classList.remove('hidden');
            box.style.color = '#C81E1E';
            box.textContent = msg;
          }
          showToast(msg, true);
        };
        let req;
        let successMsg;
        if (mode === 'cloud-add-membership') {
          req = cloudAddMembership({
            username: String(fd.get('username') || '').trim(),
            storeId: String(fd.get('storeId') || '').trim(),
            role: String(fd.get('role') || 'staff')
          });
          successMsg = '已加入门店';
        } else if (mode === 'cloud-transfer-member') {
          req = cloudTransferMemberStore({
            userId: e.target.dataset.editId || '',
            fromStoreId: e.target.dataset.storeId || '',
            toStoreId: String(fd.get('toStoreId') || '').trim(),
            role: String(fd.get('role') || 'staff')
          });
          successMsg = '已调店';
        } else if (mode === 'cloud-rename-brand') {
          req = cloudRenameBrand(String(fd.get('name') || '').trim());
          successMsg = '品牌名称已更新';
        } else {
          req = cloudUpdateStoreName(
            String(fd.get('name') || '').trim(),
            e.target.dataset.storeId || (typeof getCurrentCloudStoreId === 'function' ? getCurrentCloudStoreId() : undefined)
          );
          successMsg = '门店名称已更新';
        }
        req.then((res) => {
          if (!res.ok) {
            showBoxErr(res.error || '操作失败');
            return;
          }
          showToast(successMsg);
          if (mode === 'cloud-rename-brand' || mode === 'cloud-rename-store') render();
          openAccountModal('edit');
        }).catch(() => showBoxErr('网络请求失败，请稍后重试'));
        return;
      }

      if (mode === 'cloud-change-password') {
        const box = document.getElementById('cloud-status-box');
        const oldPassword = String(fd.get('oldPassword') || '');
        const newPassword = String(fd.get('newPassword') || '');
        cloudChangePassword(oldPassword, newPassword).then((res) => {
          if (!res.ok) {
            if (box) {
              box.classList.remove('hidden');
              box.style.color = '#C81E1E';
              box.textContent = res.error || '修改失败';
            }
            showToast(res.error || '修改失败', true);
            return;
          }
          showToast('密码已修改');
          openAccountModal('edit');
        });
        return;
      }

      if (mode === 'cloud-bind-email') {
        const box = document.getElementById('cloud-status-box');
        const submitBtn = form.querySelector('button[type="submit"]');
        const email = String(fd.get('email') || '').trim();
        const code = String(fd.get('code') || '').trim();
        if (submitBtn) submitBtn.disabled = true;
        cloudBindEmail(email, code).then((res) => {
          if (submitBtn) submitBtn.disabled = false;
          if (!res.ok) {
            if (box) {
              box.classList.remove('hidden');
              box.style.color = '#C81E1E';
              box.textContent = res.error || '绑定失败';
            }
            showToast(res.error || '绑定失败', true);
            return;
          }
          if (res.user) {
            saveCloudConfig({ user: res.user });
          }
          showToast('邮箱绑定成功');
          openAccountModal('edit');
        }).catch(() => {
          if (submitBtn) submitBtn.disabled = false;
          showToast('网络请求失败，请稍后重试', true);
        });
        return;
      }

      if (mode === 'cloud-create-store') {
        const box = document.getElementById('cloud-status-box');
        const submitBtn = form.querySelector('button[type="submit"]');
        const storeName = String(fd.get('storeName') || '').trim();
        if (!storeName) return;
        if (submitBtn) submitBtn.disabled = true;
        cloudCreateStore(storeName).then((res) => {
          if (!res.ok) {
            if (submitBtn) submitBtn.disabled = false;
            if (box) {
              box.classList.remove('hidden');
              box.style.color = '#C81E1E';
              box.textContent = res.error || '创建门店失败';
            }
            showToast(res.error || '创建门店失败', true);
            return;
          }
          const newId = res.store && res.store.storeId;
          if (newId) {
            cloudSwitchStore(newId).then(() => {
              closeModal();
              render();
              showToast(`已创建并切换至「${storeName}」`);
            });
          } else {
            showToast(`已创建门店「${storeName}」`);
            openAccountModal('edit');
          }
        }).catch(() => {
          if (submitBtn) submitBtn.disabled = false;
          showToast('网络请求失败，请稍后重试', true);
        });
        return;
      }

      if (mode === 'cloud-transfer-owner') {
        const box = document.getElementById('cloud-status-box');
        const submitBtn = form.querySelector('button[type="submit"]');
        const toUserId = String(fd.get('toUserId') || '').trim();
        const password = String(fd.get('password') || '');
        if (!toUserId || !password) return;
        if (submitBtn) submitBtn.disabled = true;
        cloudTransferBrandOwner(toUserId, password).then((res) => {
          if (submitBtn) submitBtn.disabled = false;
          if (!res.ok) {
            if (box) {
              box.classList.remove('hidden');
              box.style.color = '#C81E1E';
              box.textContent = res.error || '转移失败';
            }
            showToast(res.error || '转移失败', true);
            return;
          }
          cloudRefreshSession().then(() => {
            showToast('品牌总账号已转移');
            openAccountModal('edit');
          });
        }).catch(() => {
          if (submitBtn) submitBtn.disabled = false;
          showToast('网络请求失败，请稍后重试', true);
        });
        return;
      }

      if (mode === 'cloud-member-perms') {
        const box = document.getElementById('cloud-status-box');
        const submitBtn = form.querySelector('button[type="submit"]');
        const userId = String(fd.get('userId') || e.target.dataset.editId || e.target.dataset.userId || '').trim();
        const storeId = String(fd.get('storeId') || e.target.dataset.storeId || '').trim();
        const memberRole = String(fd.get('role') || e.target.dataset.memberRole || 'viewer').trim();
        if (!userId) return;
        const baseArr = (typeof CLOUD_ROLE_DEFAULT_PERMS !== 'undefined' && CLOUD_ROLE_DEFAULT_PERMS[memberRole])
          ? CLOUD_ROLE_DEFAULT_PERMS[memberRole]
          : [];
        const baseSet = new Set(baseArr);
        const overrides = {};
        e.target.querySelectorAll('input[type="checkbox"][data-perm-key]').forEach((cb) => {
          const pk = cb.dataset.permKey;
          if (!pk) return;
          const checked = Boolean(cb.checked);
          const defaultOn = baseSet.has(pk);
          // 品牌级权限不可覆盖授予，保存时一律剔除（防旧弹窗/缓存残留）
          if (typeof CLOUD_BRAND_SCOPED_PERMS !== 'undefined' && CLOUD_BRAND_SCOPED_PERMS.has(pk)) return;
          if (checked !== defaultOn) {
            overrides[pk] = checked;
          }
        });
        if (submitBtn) submitBtn.disabled = true;
        cloudUpdateMember({ userId, storeId: storeId || undefined, permissions: overrides }).then((res) => {
          if (submitBtn) submitBtn.disabled = false;
          if (!res.ok) {
            if (box) {
              box.classList.remove('hidden');
              box.style.color = '#C81E1E';
              box.textContent = res.error || '保存权限失败';
            }
            showToast(res.error || '保存权限失败', true);
            return;
          }
          showToast('成员权限已更新');
          openAccountModal('edit');
        }).catch(() => {
          if (submitBtn) submitBtn.disabled = false;
          showToast('网络请求失败，请稍后重试', true);
        });
        return;
      }

      if (mode === 'material-catalog-add') {
        const name = String(fd.get('name') || '').trim();
        if (!name) {
          showToast('物料名称不能为空');
          return;
        }
        if (!Array.isArray(state.materialCatalog)) state.materialCatalog = [];
        const item = {
          id: createId('mc'),
          name,
          category: String(fd.get('category') || '').trim() || (getInventoryCategories()[0] || '其他'),
          unit: String(fd.get('unit') || '').trim() || '袋',
          spec: String(fd.get('spec') || '').trim(),
          shelfLife: String(fd.get('shelfLife') || '').trim(),
          minQty: Math.max(0, Number(fd.get('minQty')) || 0),
          note: String(fd.get('note') || '').trim(),
          updatedAt: offsetDate(0)
        };
        state.materialCatalog.unshift(item);
        saveState();
        renderProfile();
        if (typeof openMaterialCatalogModal === 'function') openMaterialCatalogModal();
        showToast(`已添加到总部物料库：${name}`);
        return;
      }

      if (mode === 'cloud-delete-account') {
        const box = document.getElementById('cloud-status-box');
        const submitBtn = form.querySelector('button[type="submit"]');
        const deleteMode = fd.get('deleteMode') === 'dissolveBrand' ? 'dissolveBrand' : 'self';
        const password = String(fd.get('password') || '');
        const confirmBrandName = String(fd.get('confirmBrandName') || '').trim();
        if (submitBtn) submitBtn.disabled = true;
        cloudDeleteAccount({ mode: deleteMode, password, confirmBrandName }).then((res) => {
          if (submitBtn) submitBtn.disabled = false;
          if (!res.ok) {
            if (box) {
              box.classList.remove('hidden');
              box.style.color = '#C81E1E';
              box.textContent = res.error || '注销失败';
            }
            showToast(res.error || '注销失败', true);
            return;
          }
          closeModal();
          render();
          showToast(deleteMode === 'dissolveBrand' ? '品牌已解散，账号已注销' : '账号已注销');
        }).catch(() => {
          if (submitBtn) submitBtn.disabled = false;
          showToast('网络请求失败，请稍后重试', true);
        });
        return;
      }

      if (mode === 'webdav-settings') {
        saveWebDavConfig(readDraftWebDavFromForm());
        closeModal();
        render();
        showToast('WebDAV 配置已保存');
        return;
      }

      if (mode === 'printer-settings') {
        state.settings.printer = readDraftPrinterFromForm();
        saveState();
        closeModal();
        render();
        showToast('飞鹅打印机配置已保存');
        return;
      }

      if (mode === 'ai-settings') {
        state.settings.ai = sanitizeAiSettings({
          enabled: fd.get('enabled') === '1',
          replyMode: fd.get('replyMode'),
          provider: fd.get('provider'),
          apiUrl: fd.get('apiUrl'),
          model: fd.get('model'),
          apiKey: fd.get('apiKey')
        });
        saveState();
        closeModal();
        render();
        if (typeof cloudUpdateUserPrefs === 'function') {
          if (typeof markUserSyncPending === 'function') markUserSyncPending('aiConfig');
          cloudUpdateUserPrefs({ aiConfig: state.settings.ai }).catch(() => {});
        }
        showToast(state.settings.ai.enabled && state.settings.ai.apiKey ? '已启用混合 AI 模式' : '已保存 AI 设置');
        return;
      }

      if (mode === 'edit-kb') {
        const editId = e.target.dataset.editId;
        const target = getSopDocs().find(d => d.id === editId);
        const docTitle = String(fd.get('title') || '').trim();
        if (!docTitle) {
          showToast('备料名称不能为空');
          return;
        }
        const targetOrigin = (target && target.origin === 'store') ? 'store' : 'brand';
        const sameOriginDocs = getSopDocs().filter(d => ((d && d.origin === 'store') ? 'store' : 'brand') === targetOrigin);
        if (typeof findSopByTitle === 'function' && findSopByTitle(sameOriginDocs, docTitle, editId)) {
          showToast(`已存在同名备料「${docTitle}」，请换个名称`);
          return;
        }
        if (draftPrepVariants.some(v => !String(v.size || '').trim() && (String(v.ingredients || '').trim() || String(v.yieldInfo || '').trim()))) {
          showToast('存在未填写名称的份量，请补全或移除');
          return;
        }
        if (target) {
          target.title = docTitle;
          target.category = String(fd.get('category') || target.category);
          target.storage = String(fd.get('storage') || '').trim();
          target.shelfLife = String(fd.get('shelfLife') || '').trim();
          target.vessel = String(fd.get('vessel') || '').trim();
          target.utensils = String(fd.get('utensils') || '').trim();
          target.summary = String(fd.get('summary') || '').trim();
          target.content = String(fd.get('content') || '').trim();
          target.yieldInfo = String(fd.get('yieldInfo') || '').trim();
          target.tips = String(fd.get('tips') || '').trim();
          target.variants = collectDraftPrepVariants();
          if (target.variants.length > 0 && !target.variants.some(v => v.size === selectedPrepSizes[target.id])) {
            selectedPrepSizes[target.id] = target.variants[0].size;
          } else if (target.variants.length === 0) {
            delete selectedPrepSizes[target.id];
          }
          target.updatedAt = offsetDate(0);
          expandedKbId = target.id;
          saveState();
          closeModal();
          render();
          showToast('备料已更新');
        }
        delete e.target.dataset.editId;
        return;
      }

      if (mode === 'create-kb') {
        const docTitle = String(fd.get('title') || '').trim();
        if (!docTitle) {
          showToast('备料名称不能为空');
          return;
        }
        if (draftPrepVariants.some(v => !String(v.size || '').trim() && (String(v.ingredients || '').trim() || String(v.yieldInfo || '').trim()))) {
          showToast('存在未填写名称的份量，请补全或移除');
          return;
        }
        const createdVars = collectDraftPrepVariants();
        const kbPayload = {
          title: docTitle,
          category: String(fd.get('category') || getPrepCategories()[0] || DEFAULT_SOP_CATEGORIES[0]),
          storage: String(fd.get('storage') || '').trim(),
          shelfLife: String(fd.get('shelfLife') || '').trim(),
          vessel: String(fd.get('vessel') || '').trim(),
          utensils: String(fd.get('utensils') || '').trim(),
          summary: String(fd.get('summary') || '').trim(),
          content: String(fd.get('content') || '').trim(),
          yieldInfo: String(fd.get('yieldInfo') || '').trim(),
          tips: String(fd.get('tips') || '').trim(),
          variants: createdVars
        };
        const sopOrigin = (typeof isCloudSignedIn === 'function' && isCloudSignedIn() && !(typeof hasCloudPermission === 'function' && hasCloudPermission('sopWrite')))
          ? 'store'
          : 'brand';
        const sameOriginDocs = getSopDocs().filter(d => ((d && d.origin === 'store') ? 'store' : 'brand') === sopOrigin);
        const existingDoc = typeof findSopByTitle === 'function' ? findSopByTitle(sameOriginDocs, docTitle) : null;
        if (existingDoc) {
          if (typeof isSameSopContent === 'function' && isSameSopContent(existingDoc, kbPayload)) {
            showToast(`备料库中已存在完全相同的「${existingDoc.title}」，无需重复添加`);
            return;
          }
          const curVer = getItemVersion(existingDoc);
          openConfirmDialog({
            title: '已存在同名备料',
            message: `备料库中已有「${existingDoc.title}」（当前 v${curVer}），是否更新为新版本 v${curVer + 1}？旧版本将自动存入历史记录。`,
            confirmText: '更新为新版本',
            cancelText: '取消',
            icon: 'clock',
            danger: false,
            onConfirm: () => {
              const nextVer = saveSopNewVersion(existingDoc.id, { ...kbPayload, title: existingDoc.title }, '同名新增覆盖前自动备份');
              if (createdVars.length > 0) {
                selectedPrepSizes[existingDoc.id] = createdVars[0].size;
              } else {
                delete selectedPrepSizes[existingDoc.id];
              }
              expandedKbId = existingDoc.id;
              saveState();
              closeModal();
              render();
              showToast(`已更新备料「${existingDoc.title}」为 v${nextVer}（旧版已存入历史）`);
            }
          });
          return;
        }
        const docId = createId('bl');
        getSopDocs().unshift({
          id: docId,
          origin: sopOrigin,
          ...kbPayload,
          updatedAt: offsetDate(0)
        });
        if (createdVars.length > 0) {
          selectedPrepSizes[docId] = createdVars[0].size;
        }
        expandedKbId = docId;
        saveState();
        closeModal();
        render();
        showToast('已添加备料');
        return;
      }

      if (mode === 'edit-recipe') {
        const editId = e.target.dataset.editId;
        const target = state.recipes.find(r => r.id === editId);
        const variants = collectDraftVariants();
        const name = String(fd.get('name') || '').trim();
        if (!name) {
          showToast('饮品名称不能为空');
          return;
        }
        const targetOrigin = (target && target.origin === 'store') ? 'store' : 'brand';
        const sameOriginRecipes = state.recipes.filter(r => ((r && r.origin === 'store') ? 'store' : 'brand') === targetOrigin);
        if (typeof findRecipeByName === 'function' && findRecipeByName(sameOriginRecipes, name, editId)) {
          showToast(`已存在同名配方「${name}」，请换个名称`);
          return;
        }
        if (target && variants.length > 0) {
          target.name = name;
          target.category = String(fd.get('category') || target.category);
          target.favorite = fd.get('favorite') === '1';
          const isNewFlag = fd.get('isNew') === '1';
          if (isNewFlag) {
            const rawUntil = String(fd.get('newUntil') || '').trim().slice(0, 10);
            const todayNow = offsetDate(0);
            target.isNew = true;
            target.newUntil = (rawUntil && rawUntil >= todayNow) ? rawUntil : offsetDate(30);
          } else {
            target.isNew = false;
            target.newUntil = '';
          }
          target.size = variants[0].size;
          target.ingredients = variants[0].ingredients;
          target.steps = variants[0].steps;
          target.variants = variants;
          selectedSizes[target.id] = variants[0].size;
          expandedRecipeId = target.id;
          saveState();
          closeModal();
          render();
          showToast('配方已更新');
        }
        delete e.target.dataset.editId;
        return;
      }

      if (mode === 'edit-inventory') {
        const editId = e.target.dataset.editId;
        const target = state.inventory.find(i => i.id === editId);
        const name = String(fd.get('name') || '').trim();
        if (!name) {
          showToast('原料名称不能为空');
          return;
        }
        if (target) {
          target.name = name;
          target.category = String(fd.get('category') || target.category);
          target.unit = String(fd.get('unit') || '').trim() || '个';
          target.qty = Math.max(0, Number(fd.get('qty')) || 0);
          target.minQty = Math.max(0, Number(fd.get('minQty')) || 0);
          saveState();
          closeModal();
          render();
          showToast('原料信息已更新');
        }
        delete e.target.dataset.editId;
        return;
      }

      if (mode === 'edit-expiry') {
        saveExpiryFromForm(e.target, false);
        return;
      }

      if (mode === 'reset') {
        executeResetToSampleData();
        closeModal();
        render();
        showToast('已清空所有数据');
        return;
      }

      const isCreateRecipe = mode === 'create-recipe' || (mode === 'create' && activeTab === 'recipes');
      const id = createId(isCreateRecipe ? 'r' : (activeTab === 'inventory' ? 'i' : 'b'));
      const name = String(fd.get('name') || '').trim();
      if (!name) {
        showToast(isCreateRecipe ? '饮品名称不能为空' : (activeTab === 'inventory' ? '原料名称不能为空' : '物品/批次名称不能为空'));
        return;
      }

      if (isCreateRecipe) {
        const variants = collectDraftVariants();
        const first = variants[0] || { size: '中杯', ingredients: '', steps: '' };
        const finalVars = variants.length > 0 ? variants : [first];
        const finalCat = String(fd.get('category') || '奶茶系列');
        const favFlag = fd.get('favorite') === '1';
        const isNewFlag = fd.get('isNew') === '1';
        const newUntilVal = isNewFlag
          ? (String(fd.get('newUntil') || '').trim().slice(0, 10) || offsetDate(30))
          : '';
        const recipeOrigin = (typeof isCloudSignedIn === 'function' && isCloudSignedIn() && !(typeof hasCloudPermission === 'function' && hasCloudPermission('recipeWrite')))
          ? 'store'
          : 'brand';
        const sameOriginRecipes = state.recipes.filter(r => ((r && r.origin === 'store') ? 'store' : 'brand') === recipeOrigin);
        const existingRecipe = typeof findRecipeByName === 'function' ? findRecipeByName(sameOriginRecipes, name) : null;
        if (existingRecipe) {
          if (typeof isSameRecipeContent === 'function' && isSameRecipeContent(existingRecipe, { category: finalCat, variants: finalVars })) {
            showToast(`配方库中已存在完全相同的「${existingRecipe.name}」，无需重复添加`);
            return;
          }
          const curVer = getItemVersion(existingRecipe);
          openConfirmDialog({
            title: '已存在同名配方',
            message: `配方库中已有「${existingRecipe.name}」（当前 v${curVer}），是否更新为新版本 v${curVer + 1}？旧版本将自动存入历史配方。`,
            confirmText: '更新为新版本',
            cancelText: '取消',
            icon: 'clock',
            danger: false,
            onConfirm: () => {
              const nextVer = saveRecipeNewVersion(existingRecipe.id, {
                name: existingRecipe.name,
                category: finalCat,
                favorite: Boolean(existingRecipe.favorite || favFlag),
                isNew: isNewFlag,
                newUntil: newUntilVal,
                variants: finalVars
              }, '同名新增覆盖前自动备份');
              selectedSizes[existingRecipe.id] = first.size;
              expandedRecipeId = existingRecipe.id;
              saveState();
              closeModal();
              render();
              showToast(`已更新配方「${existingRecipe.name}」为 v${nextVer}（旧版已存入历史）`);
            }
          });
          return;
        }
        state.recipes.unshift({
          id,
          origin: recipeOrigin,
          name,
          category: finalCat,
          favorite: favFlag,
          isNew: isNewFlag,
          newUntil: newUntilVal,
          size: first.size,
          ingredients: first.ingredients,
          steps: first.steps,
          variants: finalVars
        });
        selectedSizes[id] = first.size;
        expandedRecipeId = id;
        showToast('已添加新配方');
      } else if (activeTab === 'inventory') {
        state.inventory.unshift({
          id,
          name,
          category: String(fd.get('category') || ''),
          unit: String(fd.get('unit') || '').trim() || '个',
          qty: Math.max(0, Number(fd.get('qty')) || 0),
          minQty: Math.max(0, Number(fd.get('minQty')) || 0)
        });
        showToast('已添加新原料');
      } else {
        saveExpiryFromForm(e.target, false);
        return;
      }

      saveState();
      closeModal();
      render();
    });

    function saveExpiryFromForm(form, shouldPrint) {
      const mode = form.dataset.mode || 'create';
      const fd = new FormData(form);
      const name = String(fd.get('name') || '').trim();
      if (!name) {
        showToast('物品/批次名称不能为空');
        const nameInput = form.querySelector('input[name="name"]');
        if (nameInput) nameInput.focus();
        return;
      }

      const expMode = String(fd.get('expiryMode') || 'duration');
      const expUnit = String(fd.get('shelfLifeUnit') || 'hour');
      const expVal = Number(fd.get('shelfLifeValue')) || 1;
      const computed = computeExpiryFromShelfLife(expMode, expVal, expUnit);
      const storage = String(fd.get('storage') || '冷藏');
      const note = String(fd.get('note') || '').trim();

      let savedBatch = null;
      const isEdit = mode === 'edit-expiry';
      if (isEdit) {
        const editId = form.dataset.editId;
        const target = state.batches.find(b => b.id === editId);
        if (target) {
          target.name = name;
          // 保留原到期时间：只改名称/保存方式/备注，不顺延到期
          const keepOriginal = fd.get('keepOriginalExpiry') === '1'
            && String(fd.get('originalExpiryDate') || '') === String(target.expiryDate || '');
          if (!keepOriginal) {
            target.expiryDate = computed.expiryDate;
            target.expiryMode = computed.expiryMode;
            target.shelfLifeValue = computed.shelfLifeValue;
            target.shelfLifeUnit = computed.shelfLifeUnit;
          }
          target.storage = storage || target.storage;
          target.note = note;
          savedBatch = target;
        }
        delete form.dataset.editId;
      } else {
        savedBatch = {
          id: createId('b'),
          name,
          expiryDate: computed.expiryDate,
          expiryMode: computed.expiryMode,
          shelfLifeValue: computed.shelfLifeValue,
          shelfLifeUnit: computed.shelfLifeUnit,
          storage,
          note
        };
        state.batches.push(savedBatch);
      }

      saveState();
      closeModal();
      render();

      if (!shouldPrint || !savedBatch) {
        showToast(isEdit ? '效期批次已更新' : '已记录效期批次');
        return;
      }

      showToast(isEdit ? '效期批次已更新' : '已记录效期批次');
      openLabelPrintModal(savedBatch);
    }

