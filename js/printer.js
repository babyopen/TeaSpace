/**
 * printer.js — 飞鹅云标签打印机配置、签名、绑定与打印接口
 * --------------------------------------------------
 * 从 js/store.js 拆分出来，需在 js/store.js 之前加载（sanitizeState 依赖 sanitizePrinterSettings）。
 * 开发者 USER / UKEY / 节点地址已托管至云函数环境变量，客户端仅保留国内/国际节点切换与 SN / KEY。
 */

const FEIE_REGION_URLS = {
  cn: 'https://api.feieyun.cn/Api/Open/',
  intl: 'https://api.de.feieyun.com:443/Api/Open/'
};

const FEIE_REGION_LABELS = {
  cn: '国内节点',
  intl: '国际节点'
};

function sanitizePrinterRegion(rawRegion, fallbackUrl) {
  const val = String(rawRegion || '').trim().toLowerCase();
  if (val === 'cn' || val === 'intl') return val;
  const url = String(fallbackUrl || '').trim().toLowerCase();
  if (url && !url.includes('api.de.feieyun.com')) return 'cn';
  return 'intl';
}

function getPrinterRegionLabel(region) {
  return FEIE_REGION_LABELS[region === 'cn' ? 'cn' : 'intl'];
}

function sanitizePrinterApiUrl(rawUrl, fallback) {
  const candidate = String(rawUrl || '').trim();
  if (!candidate) return fallback;
  if (/^https:\/\//i.test(candidate)) return candidate;
  if (/^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?(\/|$)/i.test(candidate)) return candidate;
  return fallback;
}

function sanitizePrinterSettings(raw) {
  const base = DEFAULT_STATE.settings.printer || {
    enabled: false,
    region: 'intl',
    apiUrl: FEIE_REGION_URLS.intl,
    user: '',
    ukey: '',
    sn: '',
    paperWidth: 40,
    paperHeight: 30,
    direction: 1,
    copies: 1
  };
  const src = raw && typeof raw === 'object' ? raw : {};
  const rawApiUrl = String(src.apiUrl || '').trim();
  const safeApiUrl = sanitizePrinterApiUrl(rawApiUrl, base.apiUrl);
  const region = sanitizePrinterRegion(src.region, safeApiUrl);
  const hasCustomApiUrl = Boolean(rawApiUrl) && /^https:\/\//i.test(rawApiUrl)
    && rawApiUrl !== FEIE_REGION_URLS.cn
    && rawApiUrl !== FEIE_REGION_URLS.intl;
  const w = Number(src.paperWidth);
  const h = Number(src.paperHeight);
  const copies = Number(src.copies);
  return {
    enabled: Boolean(src.enabled),
    region,
    apiUrl: hasCustomApiUrl ? safeApiUrl : (src.region ? FEIE_REGION_URLS[region] : safeApiUrl),
    user: String(src.user || '').trim(),
    ukey: String(src.ukey || '').trim(),
    sn: String(src.sn || '').trim(),
    paperWidth: Number.isFinite(w) && w >= 20 && w <= 120 ? Math.round(w) : 40,
    paperHeight: Number.isFinite(h) && h >= 15 && h <= 120 ? Math.round(h) : 30,
    direction: Number(src.direction) === 0 ? 0 : 1,
    copies: Number.isFinite(copies) && copies >= 1 ? Math.min(20, Math.round(copies)) : 1
  };
}

function getPrinterSettings() {
  return sanitizePrinterSettings(state.settings && state.settings.printer);
}

function escapeFeieXml(text) {
  return String(text ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;');
}

// 纯 JS SHA-1（40 位小写十六进制），确保离线兼容旧版直连签名
function sha1Hex(input) {
  const utf8 = unescape(encodeURIComponent(String(input ?? '')));
  const words = [];
  for (let i = 0; i < utf8.length; i++) {
    words[i >> 2] |= (utf8.charCodeAt(i) & 0xff) << (24 - (i % 4) * 8);
  }
  words[utf8.length >> 2] |= 0x80 << (24 - (utf8.length % 4) * 8);
  words[(((utf8.length + 8) >> 6) << 4) + 15] = utf8.length * 8;

  let h0 = 0x67452301;
  let h1 = 0xefcdab89;
  let h2 = 0x98badcfe;
  let h3 = 0x10325476;
  let h4 = 0xc3d2e1f0;
  const w = new Array(80);
  const rotl = (n, s) => (n << s) | (n >>> (32 - s));

  for (let i = 0; i < words.length; i += 16) {
    for (let j = 0; j < 16; j++) w[j] = words[i + j] | 0;
    for (let j = 16; j < 80; j++) w[j] = rotl(w[j - 3] ^ w[j - 8] ^ w[j - 14] ^ w[j - 16], 1);

    let a = h0;
    let b = h1;
    let c = h2;
    let d = h3;
    let e = h4;
    for (let j = 0; j < 80; j++) {
      let f;
      let k;
      if (j < 20) {
        f = (b & c) | (~b & d);
        k = 0x5a827999;
      } else if (j < 40) {
        f = b ^ c ^ d;
        k = 0x6ed9eba1;
      } else if (j < 60) {
        f = (b & c) | (b & d) | (c & d);
        k = 0x8f1bbcdc;
      } else {
        f = b ^ c ^ d;
        k = 0xca62c1d6;
      }
      const temp = (rotl(a, 5) + f + e + k + w[j]) | 0;
      e = d;
      d = c;
      c = rotl(b, 30);
      b = a;
      a = temp;
    }
    h0 = (h0 + a) | 0;
    h1 = (h1 + b) | 0;
    h2 = (h2 + c) | 0;
    h3 = (h3 + d) | 0;
    h4 = (h4 + e) | 0;
  }

  return [h0, h1, h2, h3, h4]
    .map(v => (v >>> 0).toString(16).padStart(8, '0'))
    .join('');
}

function buildExpiryLabelContent(batch, printerInput) {
  const cfg = sanitizePrinterSettings(printerInput || getPrinterSettings());
  const name = escapeFeieXml((batch && batch.name) || '效期物品');
  const storage = escapeFeieXml((batch && batch.storage) || '冷藏');
  const expInfo = getExpiryInfo(batch, getWarnMinutes());
  const expiryDate = escapeFeieXml(expInfo.labelExpiry || (batch && batch.expiryDate) || offsetDate(2));
  const note = escapeFeieXml((batch && batch.note) || '');
  const storeName = escapeFeieXml((state.account && state.account.storeName) || 'Tea Space');
  const nowStr = escapeFeieXml(formatDateTime(new Date()));

  const lines = [
    `<DIRECTION>${cfg.direction}</DIRECTION>`,
    `<TEXT x="16" y="16" font="12" w="1" h="1" r="0">${name}</TEXT>`,
    `<TEXT x="16" y="56" font="12" w="1" h="1" r="0">保存：${storage}</TEXT>`,
    `<TEXT x="16" y="92" font="12" w="1" h="1" r="0">到期：${expiryDate}</TEXT>`,
    `<TEXT x="16" y="128" font="12" w="1" h="1" r="0">开封：${nowStr}</TEXT>`
  ];
  if (note) {
    lines.push(`<TEXT x="16" y="164" font="12" w="1" h="1" r="0">备注：${note.slice(0, 14)}</TEXT>`);
  } else {
    lines.push(`<TEXT x="16" y="164" font="12" w="1" h="1" r="0">${storeName.slice(0, 14)}</TEXT>`);
  }
  return lines.join('\n');
}

function bindFeiePrinter({ sn, key, region }) {
  const canUseCloudProxy = typeof isCloudSignedIn === 'function' && isCloudSignedIn() && typeof cloudCall === 'function';
  if (!canUseCloudProxy) {
    return Promise.resolve({
      ok: false,
      msg: '请先登录门店账号后再绑定云打印机'
    });
  }
  const cleanSn = String(sn || '').trim();
  const cleanKey = String(key || '').trim();
  const safeRegion = region === 'cn' ? 'cn' : 'intl';
  if (!cleanSn || !cleanKey) {
    return Promise.resolve({
      ok: false,
      msg: '请填写打印机编号（SN）和识别码（KEY）'
    });
  }
  return cloudCall('bindPrinter', {
    sn: cleanSn,
    key: cleanKey,
    region: safeRegion
  }).then((res) => {
    if (res && res.ok) {
      return {
        ok: true,
        alreadyBound: Boolean(res.alreadyBound),
        msg: res.msg || (res.alreadyBound ? '该打印机已绑定' : '绑定成功')
      };
    }
    return {
      ok: false,
      msg: (res && (res.msg || res.error)) || '绑定打印机失败',
      raw: res
    };
  });
}

function hasDirectPrinterCreds(cfg) {
  return Boolean(cfg && cfg.user && cfg.ukey && cfg.sn);
}

function feieDirectRequest(apiname, extraParams, cfg) {
  const targetUrl = sanitizePrinterApiUrl(cfg.apiUrl, FEIE_REGION_URLS[cfg.region] || FEIE_REGION_URLS.intl);
  if (!/^https:\/\//i.test(targetUrl) && !/^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?(\/|$)/i.test(targetUrl)) {
    return Promise.resolve({ ok: false, msg: '打印机 API 地址必须为有效的 https:// 地址' });
  }
  const stime = String(Math.floor(Date.now() / 1000));
  const sig = sha1Hex(String(cfg.user) + String(cfg.ukey) + stime);
  const params = new URLSearchParams();
  params.set('user', String(cfg.user));
  params.set('stime', stime);
  params.set('sig', sig);
  params.set('apiname', apiname);
  Object.entries(extraParams || {}).forEach(([k, v]) => {
    if (v !== undefined && v !== null) params.set(k, String(v));
  });
  return fetch(targetUrl, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded; charset=utf-8' },
    body: params.toString()
  })
    .then(async (resp) => {
      const text = await resp.text();
      let obj = null;
      try { obj = JSON.parse(text); } catch (err) {}
      if (obj && typeof obj.ret === 'number') {
        if (obj.ret === 0) {
          return { ok: true, data: obj.data, msg: obj.msg || 'ok' };
        }
        return { ok: false, msg: `飞鹅云返回错误（ret=${obj.ret}）：${obj.msg || '请检查 USER/UKEY/SN 与节点'}` };
      }
      return { ok: false, msg: `接口响应异常（HTTP ${resp.status}）` };
    })
    .catch((err) => ({
      ok: false,
      msg: `直连请求失败：${(err && err.message) || '网络异常'}`
    }));
}

function feieRequest(apiname, extraParams, printerInput) {
  const cfg = sanitizePrinterSettings(printerInput || getPrinterSettings());
  const canUseCloudProxy = typeof isCloudSignedIn === 'function' && isCloudSignedIn() && typeof cloudCall === 'function';
  const canDirect = hasDirectPrinterCreds(cfg);

  // 已登录门店云同步时，优先走云函数代理（不传开发者 USER/UKEY）；若云端不可用且配置了应急直连凭证则自动回退直连
  if (canUseCloudProxy) {
    const cleanSn = String((extraParams && extraParams.sn) || cfg.sn || '').trim();
    return cloudCall('feieProxy', {
      region: cfg.region,
      sn: cleanSn,
      apiname,
      ...(extraParams || {})
    }).then((res) => {
      if (res && res.ok) {
        return { ok: true, data: res.data, msg: res.msg || 'ok' };
      }
      if (canDirect) {
        return feieDirectRequest(apiname, extraParams, cfg);
      }
      return {
        ok: false,
        msg: (res && (res.msg || res.error)) || '云端打印代理请求失败',
        raw: res
      };
    }).catch((err) => {
      if (canDirect) {
        return feieDirectRequest(apiname, extraParams, cfg);
      }
      return { ok: false, msg: (err && err.message) || '云端打印代理请求失败' };
    });
  }

  if (canDirect) {
    return feieDirectRequest(apiname, extraParams, cfg);
  }

  return Promise.resolve({
    ok: false,
    msg: '请先登录门店账号后使用云端打印'
  });
}

function queryFeiePrinterStatus(printerInput) {
  const cfg = sanitizePrinterSettings(printerInput || getPrinterSettings());
  if (!cfg.sn) {
    return Promise.resolve({ ok: false, msg: '请先填写打印机编号（SN）' });
  }
  return feieRequest('Open_queryPrinterStatus', { sn: cfg.sn }, cfg);
}

function printExpiryLabel(batch, printerInput, copiesOverride) {
  const cfg = sanitizePrinterSettings(printerInput || getPrinterSettings());
  if (!cfg.sn) {
    return Promise.resolve({ ok: false, msg: '请先填写打印机编号（SN）' });
  }
  const content = buildExpiryLabelContent(batch, cfg);
  const times = Math.max(1, Math.min(20, Number(copiesOverride || cfg.copies) || 1));
  return feieRequest('Open_printLabelMsg', {
    sn: cfg.sn,
    content,
    times: String(times)
  }, cfg);
}
