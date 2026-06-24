const storeEl = document.getElementById("store");
const baseUrlEl = document.getElementById("baseUrl");
const bindBtn = document.getElementById("bind");
const statusEl = document.getElementById("status");

function setStatus(text) {
  statusEl.textContent = text;
}

try {
  chrome.storage.local.get(["store", "baseUrl"], (data) => {
    if (chrome.runtime.lastError) {
      setStatus(`初始化失败：${chrome.runtime.lastError.message}`);
      return;
    }
    if (data.store) storeEl.value = data.store;
    if (data.baseUrl) baseUrlEl.value = data.baseUrl;
    setStatus("扩展已就绪。先确认当前浏览器已经登录 Mercado 后台。");
  });
} catch (error) {
  setStatus(`初始化失败：${error.message}`);
}

function cookieKey(cookie) {
  return `${cookie.domain || ""}|${cookie.path || ""}|${cookie.name || ""}|${cookie.storeId || ""}`;
}

function cookieHeader(cookies) {
  return cookies
    .filter((item) => item.name)
    .sort((a, b) => {
      const ad = String(a.domain || "");
      const bd = String(b.domain || "");
      const ag = ad.includes("global-selling.mercadolibre.com") ? 0 : 1;
      const bg = bd.includes("global-selling.mercadolibre.com") ? 0 : 1;
      if (ag !== bg) return ag - bg;
      return String(b.path || "").length - String(a.path || "").length;
    })
    .map((item) => `${item.name}=${item.value}`)
    .join("; ");
}

function cookiePayload(cookies) {
  return cookies.map((item) => ({
    name: item.name,
    value: item.value,
    domain: item.domain,
    path: item.path || "/",
    secure: !!item.secure,
    httpOnly: !!item.httpOnly,
    sameSite: item.sameSite || "",
    expirationDate: item.expirationDate || null,
  }));
}

async function collectMercadoCookies() {
  const seen = new Map();
  const queries = [
    { url: "https://global-selling.mercadolibre.com/" },
    { url: "https://www.mercadolibre.com/" },
    { url: "https://www.mercadolibre.com.mx/" },
    { domain: "mercadolibre.com" },
    { domain: "mercadolibre.com.mx" },
  ];
  for (const query of queries) {
    try {
      const cookies = await chrome.cookies.getAll(query);
      for (const cookie of cookies) {
        if (!/(^|\.)mercadolibre\.com(\.mx)?$/i.test(cookie.domain || "")) continue;
        seen.set(cookieKey(cookie), cookie);
      }
    } catch (error) {
      // Some country-domain queries may be unavailable in a given profile.
    }
  }
  return Array.from(seen.values());
}

bindBtn.addEventListener("click", async () => {
  const store = storeEl.value;
  const baseUrl = baseUrlEl.value.replace(/\/+$/, "");
  bindBtn.disabled = true;
  setStatus("正在读取当前浏览器的 Mercado Cookie...");
  try {
    chrome.storage.local.set({ store, baseUrl });
    const filtered = await collectMercadoCookies();
    const header = cookieHeader(filtered);
    if (!header) throw new Error("没有读取到 Mercado Cookie，请确认此浏览器已登录 Mercado。");

    const response = await fetch(`${baseUrl}/api/accounts/backend-cookie`, {
      method: "POST",
      headers: { "Content-Type": "text/plain" },
      body: JSON.stringify({ code: store, cookie: header, cookies: cookiePayload(filtered) }),
    });
    const data = await response.json().catch(() => ({}));
    if (!response.ok) throw new Error(data.error || `本地服务返回 ${response.status}`);
    const names = [...new Set(filtered.map((item) => item.name))].slice(0, 8).join(", ");
    setStatus(`绑定成功：读取 ${filtered.length} 个 Cookie（${names}）。回到网页刷新授权状态。`);
  } catch (error) {
    setStatus(`绑定失败：${error.message}`);
  } finally {
    bindBtn.disabled = false;
  }
});
