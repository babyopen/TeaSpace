/*
 * app-events.js — 全局 DOM 事件监听与 data-action 委托分发
 * 自 js/app.js 拆分，必须在 js/app.js 之后加载。
 */

    document.getElementById('add-btn').addEventListener('click', () => {
      const addPermByTab = {
        recipes: ['recipeWrite', 'storeRecipeWrite'],
        kb: ['sopWrite', 'storeSopWrite'],
        inventory: 'inventoryWrite',
        expiry: 'batchWrite'
      };
      const addPerm = addPermByTab[activeTab] || 'batchWrite';
      if (typeof guardCloudWritable === 'function' && !guardCloudWritable('新增内容', addPerm)) return;
      openModal();
    });
    document.getElementById('modal-close').addEventListener('click', requestCloseModal);
    document.getElementById('modal').addEventListener('click', (e) => {
      if (e.target.id === 'modal') requestCloseModal();
    });
    const __confirmModalEl = document.getElementById('confirm-modal');
    const __confirmCancelBtn = document.getElementById('confirm-cancel-btn');
    const __confirmOkBtn = document.getElementById('confirm-ok-btn');
    const __confirmExtraBtn = document.getElementById('confirm-extra-btn');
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
    if (__confirmExtraBtn) {
      __confirmExtraBtn.addEventListener('click', () => {
        const fn = window.__confirmExtraCallback;
        window.__confirmExtraCallback = null;
        closeConfirmDialog();
        if (typeof fn === 'function') fn();
      });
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
    const __LONG_PRESS_IGNORE_SELECTOR = 'input, textarea, select, a, [data-action="toggle-favorite"], [data-action="switch-cup-size"], [data-action="switch-prep-size"], [data-action="dec-stock"], [data-action="inc-stock"], [data-action="edit-stock-qty"], [data-action="edit-recipe"], [data-action="delete-recipe"], [data-action="recipe-history"], [data-action="edit-kb"], [data-action="delete-kb"], [data-action="kb-history"], [data-action="print-expiry"], [data-action="edit-expiry"], [data-action="remove-batch"], [data-action="toggle-hide-brand-recipe"], [data-action="toggle-hide-brand-sop"], [data-action="open-hidden-brand-items"]';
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
        const batchPermByTab = {
          recipes: ['recipeWrite', 'storeRecipeWrite'],
          kb: ['sopWrite', 'storeSopWrite'],
          inventory: 'inventoryWrite',
          expiry: 'batchWrite'
        };
        if (typeof guardCloudWritable === 'function' && !guardCloudWritable('批量管理门店数据', batchPermByTab[tab])) return;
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
      // 按实体细化权限守卫：配方 / SOP 按总部 vs 本店来源，其余按实体权限；未登录本地全权。
      const __permForAction = (() => {
        const recipeOrigin = () => {
          const t = state.recipes.find(r => r.id === id);
          return t && t.origin === 'store' ? 'store' : 'brand';
        };
        const sopOrigin = () => {
          const t = getSopDocs().find(d => d.id === id);
          return t && t.origin === 'store' ? 'store' : 'brand';
        };
        const resolve = typeof resolveWritePermForEntity === 'function'
          ? resolveWritePermForEntity
          : () => '';
        switch (action) {
          case 'edit-recipe':
          case 'delete-recipe':
            return resolve('recipe', recipeOrigin());
          case 'edit-kb':
          case 'delete-kb':
            return resolve('sop', sopOrigin());
          case 'edit-inventory':
          case 'edit-stock-qty':
          case 'dec-stock':
          case 'inc-stock':
          case 'ai-confirm-stock-draft':
            return resolve('inventory');
          case 'edit-expiry':
          case 'remove-batch':
          case 'ai-confirm-expiry-draft':
            return resolve('batch');
          case 'start-stocktake':
          case 'resume-stocktake-draft':
          case 'discard-stocktake-draft':
          case 'stocktake-submit':
            return resolve('stocktake');
          case 'toggle-hide-brand-recipe':
          case 'toggle-hide-brand-sop':
            return resolve('hiddenBrand');
          case 'fetch-material-catalog':
            return resolve('fetchMaterial');
          case 'ai-confirm-recipe-draft':
            return ['recipeWrite', 'storeRecipeWrite'];
          case 'toggle-favorite':
          case 'import-merge-data':
          case 'import-data':
          case 'confirm-reset':
          case 'batch-open-move':
          case 'batch-recipe-new':
          case 'batch-recipe-fav':
          case 'batch-delete':
            return '__readonly__';
          default:
            return '';
        }
      })();
      if (__permForAction && typeof guardCloudWritable === 'function'
        && !guardCloudWritable('修改门店数据', __permForAction === '__readonly__' ? '' : __permForAction)) {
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
          message: target ? `确定删除「${target.title}」吗？删除后将无法恢复。` : '确定删除这条备料吗？删除后将无法恢复。',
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
            ? `确定删除「${target.name}」吗？删除后将无法恢复。`
            : '确定删除这款配方吗？删除后将无法恢复。',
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
          title: '确认丢弃盘点暂存？',
          message: '丢弃后已暂存的实盘进度无法恢复。',
          confirmText: '丢弃暂存',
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
          const counted = getStocktakeStats().counted;
          openConfirmDialog({
            title: `已录入 ${counted} 项实盘，确定退出盘点？`,
            message: '直接退出将丢弃本次已录入的实盘数量（已保存的暂存不受影响）。',
            confirmText: '直接退出，丢弃已录入',
            extraText: '暂存进度，稍后继续',
            icon: 'alert-triangle',
            onConfirm: cancelInventoryStocktake,
            onExtra: () => {
              if (saveStocktakeDraft()) {
                __stocktakeState = null;
                syncStocktakeChrome(false);
                render();
                showToast(`已暂存盘点进度（已核对 ${counted} 项），可随时继续`);
              }
            }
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
          title: '确认提交盘点结果？',
          message: msg,
          confirmText: '确认提交',
          extraText: '暂存进度，稍后继续',
          icon: 'clipboard-check',
          onExtra: () => {
            if (saveStocktakeDraft()) {
              __stocktakeState = null;
              syncStocktakeChrome(false);
              render();
              showToast(`已暂存盘点进度（已核对 ${stats.counted} 项），可随时继续`);
            }
          },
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
        openExportBackupModal();
      } else if (action === 'import-merge-data' || action === 'import-data' || action === 'confirm-reset') {
        // 导入/覆盖/清空仅店长（isCloudOwner）可用；未登录本地模式全权
        if (typeof isCloudSignedIn === 'function' && isCloudSignedIn()
          && !(typeof isCloudOwner === 'function' && isCloudOwner())) {
          showToast('当前为只读成员，无权修改门店数据', true);
          return;
        }
        if (action === 'confirm-reset') {
          openResetConfirmModal();
        } else {
          const input = document.getElementById('import-file-input');
          input.dataset.mode = action === 'import-merge-data' ? 'merge' : 'replace';
          input.click();
        }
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
        // 未就绪也进预览弹窗，弹窗内显示警告与「去配置打印机」（对齐 iOS）
        openLabelPrintModal(target);
      } else if (action === 'remove-batch') {
        const target = state.batches.find(b => b.id === id);
        openConfirmDialog({
          title: '已消耗',
          message: target
            ? `确定将「${target.name}」标记为已消耗并移除吗？`
            : '确定将该批次标记为已消耗并移除吗？',
          confirmText: '已消耗',
          icon: 'check-circle-2',
          onConfirm: () => {
            state.batches = state.batches.filter(b => b.id !== id);
            saveState();
            render();
            showToast('已核销该批次');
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
                  // 背景口径对齐 iOS：明确空/null/空白才清，缺失/非法保留，合法才设置。
                  const bgRestore = partial.customBgChanged && typeof applyCustomBgRestoreToSettings === 'function'
                    ? applyCustomBgRestoreToSettings(prevState.settings, sanitizedPartial.settings, parsed && parsed.settings)
                    : { action: 'keep', value: '' };
                  state = sanitizedPartial;
                  if (!saveState()) {
                    state = prevState;
                    return;
                  }
                  if (partial.customBgChanged && bgRestore.action !== 'keep') {
                    window.__customBgMutationSeq = (window.__customBgMutationSeq || 0) + 1;
                    const nextBg = state.settings.customBg || '';
                    saveCustomBg(nextBg);
                    if (typeof isCloudSignedIn === 'function' && isCloudSignedIn()) {
                      if (typeof markUserSyncPending === 'function') markUserSyncPending('customBg');
                      if (typeof cloudUploadUserBg === 'function') {
                        cloudUploadUserBg(nextBg, bgRestore.action === 'clear').catch(() => {});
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
                // 背景口径对齐 iOS：明确空/null/空白才清，缺失/非法保留，合法才设置。
                const bgRestore = typeof applyCustomBgRestoreToSettings === 'function'
                  ? applyCustomBgRestoreToSettings(prevState.settings, state.settings, parsed && parsed.settings)
                  : { action: clean.settings.customBg ? 'set' : 'keep', value: clean.settings.customBg || '' };
                if (!saveState()) {
                  state = prevState;
                  selectedSizes = prevSizes;
                  return;
                }
                if (bgRestore.action !== 'keep') {
                  window.__customBgMutationSeq = (window.__customBgMutationSeq || 0) + 1;
                  const nextBg = state.settings.customBg || '';
                  saveCustomBg(nextBg);
                  if (typeof isCloudSignedIn === 'function' && isCloudSignedIn()) {
                    if (typeof markUserSyncPending === 'function') markUserSyncPending('customBg');
                    if (typeof cloudUploadUserBg === 'function') {
                      cloudUploadUserBg(nextBg, bgRestore.action === 'clear').catch(() => {});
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

