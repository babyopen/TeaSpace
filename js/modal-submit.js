/*
 * modal-submit.js — 弹窗表单 (#modal-form) submit 处理器与效期保存逻辑
 * 自 js/modal-events.js 拆分，必须在 modal-events.js 之后加载。
 */

// 数量表单校验：非有限数（NaN/Infinity）或负数归 0，上限 1e6，
// 避免裸 Math.max(0, Number(...) || 0) 把 Infinity 写进库存数据。
function sanitizeQtyInput(value) {
  const n = Number(value);
  if (!Number.isFinite(n) || n < 0) return 0;
  return Math.min(n, 1e6);
}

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
          minQty: sanitizeQtyInput(fd.get('minQty')),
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
          target.qty = sanitizeQtyInput(fd.get('qty'));
          target.minQty = sanitizeQtyInput(fd.get('minQty'));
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
          qty: sanitizeQtyInput(fd.get('qty')),
          minQty: sanitizeQtyInput(fd.get('minQty'))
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

