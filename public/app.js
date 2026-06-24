const REQUIRED_COLUMNS = ["客户", "站点", "SKU", "产品名称", "数量", "箱规", "箱数", "代码", "特殊产品备注"];

const WALMART_DETAIL_COLUMN_COUNT = 16;
const WALMART_DETAIL_FALLBACK_HEADERS = Array.from({ length: WALMART_DETAIL_COLUMN_COUNT }, (_, index) => String.fromCharCode(65 + index));
const MERCADO_DETAIL_COLUMN_COUNT = 14;
const MERCADO_DETAIL_FALLBACK_HEADERS = Array.from({ length: MERCADO_DETAIL_COLUMN_COUNT }, (_, index) => String.fromCharCode(65 + index));
const LISTING_TEMPLATE_HEADERS = [
  "SKU",
  "标题",
  "类目ID",
  "价格",
  "币种",
  "数量",
  "成色",
  "上架类型",
  "品牌",
  "型号",
  "图片URL",
  "描述",
  "长cm",
  "宽cm",
  "高cm",
  "重量kg",
  "属性:COLOR",
  "属性:MATERIAL",
];

const LISTING_FIELD_ALIASES = {
  sku: ["sku", "seller_sku", "seller sku", "平台sku", "领星sku"],
  title: ["标题", "title", "产品名称", "品名", "英文标题"],
  categoryId: ["类目id", "category_id", "category id", "美客多类目", "类目"],
  price: ["价格", "售价", "price", "美金单价", "销售单价"],
  currencyId: ["币种", "currency_id", "currency", "货币"],
  quantity: ["数量", "库存", "available_quantity", "qty"],
  condition: ["成色", "condition", "新旧"],
  listingTypeId: ["上架类型", "listing_type_id", "listing type"],
  brand: ["品牌", "brand", "marca"],
  model: ["型号", "model", "modelo"],
  images: ["图片url", "图片", "image", "images", "pictures", "picture_url"],
  description: ["描述", "description", "详情"],
  length: ["长cm", "长", "length", "package_length"],
  width: ["宽cm", "宽", "width", "package_width"],
  height: ["高cm", "高", "height", "package_height"],
  weight: ["重量kg", "重量", "weight", "package_weight"],
};

const LEGACY_COLUMN_ALIASES = {
  "客户": ["瀹㈡埛"],
  "站点": ["绔欑偣"],
  "产品名称": ["浜у搧鍚嶇О", "娴溠冩惂閸氬秶袨"],
  "数量": ["鏁伴噺"],
  "箱规": ["绠辫"],
  "箱数": ["绠辨暟"],
  "代码": ["浠ｇ爜"],
  "特殊产品备注": ["鐗规畩浜у搧澶囨敞"],
};

const state = {
  rows: [],
  lookups: new Map(),
  accounts: [],
  authPlatform: "mercado",
  selectedAuthAccount: "",
  walmartAuth: null,
  fileName: "",
  inboundProcesses: {},
  createdShipments: [],
  managedShipments: [],
  listingRows: [],
  mercadoListings: [],
  mercadoProductDetails: {
    fileName: "",
    headers: MERCADO_DETAIL_FALLBACK_HEADERS,
    rows: [],
  },
  mercadoProductFilters: Array.from({ length: MERCADO_DETAIL_COLUMN_COUNT }, () => ""),
  walmartProductDetails: {
    fileName: "",
    headers: WALMART_DETAIL_FALLBACK_HEADERS,
    rows: [],
  },
  walmartProductFilters: Array.from({ length: WALMART_DETAIL_COLUMN_COUNT }, () => ""),
  walmartShipmentRows: [],
  walmartShipmentConfig: {
    returnName: "",
    returnPhone: "",
    returnAddress1: "",
    returnCity: "",
    returnState: "",
    returnPostalCode: "",
    expectedDeliveryDate: "",
  },
  walmartWfsFilters: {
    store: "",
    match: "",
    localStatus: "",
    shipStatus: "",
    diff: "",
    createdFrom: "",
    createdTo: "",
    searchType: "msku",
    search: "",
  },
  walmartWfsExpanded: {},
};

const sharedProductSaveTimers = { mercado: null, walmart: null };

const el = {
  fileInput: document.getElementById("fileInput"),
  importBtn: document.getElementById("importBtn"),
  fileName: document.getElementById("fileName"),
  tbody: document.getElementById("tbody"),
  platformSyncBtn: document.getElementById("platformSyncBtn"),
  downloadLabelsBtn: document.getElementById("downloadLabelsBtn"),
  addRowBtn: document.getElementById("addRowBtn"),
  deleteSelectedRowsBtn: document.getElementById("deleteSelectedRowsBtn"),
  exportBtn: document.getElementById("exportBtn"),
  clearProgressBtn: document.getElementById("clearProgressBtn"),
  createBtn: document.getElementById("createBtn"),
  selectAllRows: document.getElementById("selectAllRows"),
  healthText: document.getElementById("healthText"),
  rowCount: document.getElementById("rowCount"),
  skuCount: document.getElementById("skuCount"),
  shipmentCount: document.getElementById("shipmentCount"),
  shipmentBrief: document.getElementById("shipmentBrief"),
  matchedCount: document.getElementById("matchedCount"),
  platformCacheStatus: document.getElementById("platformCacheStatus"),
  shipmentList: document.getElementById("shipmentList"),
  log: document.getElementById("log"),
  authGrid: document.getElementById("authGrid"),
  authPlatformTabs: document.getElementById("authPlatformTabs"),
  shipmentPage: document.getElementById("shipmentPage"),
  generatedPage: document.getElementById("generatedPage"),
  generatedShipments: document.getElementById("generatedShipments"),
  batchCompleteGeneratedBtn: document.getElementById("batchCompleteGeneratedBtn"),
  batchExportMaterialsBtn: document.getElementById("batchExportMaterialsBtn"),
  clearGeneratedBtn: document.getElementById("clearGeneratedBtn"),
  managePage: document.getElementById("managePage"),
  manageStore: document.getElementById("manageStore"),
  manageQuery: document.getElementById("manageQuery"),
  manageStatus: document.getElementById("manageStatus"),
  manageSummary: document.getElementById("manageSummary"),
  manageRefreshBtn: document.getElementById("manageRefreshBtn"),
  managedTbody: document.getElementById("managedTbody"),
  authPage: document.getElementById("authPage"),
  topbar: document.querySelector(".topbar"),
  listingPage: document.getElementById("listingPage"),
  listingStore: document.getElementById("listingStore"),
  listingSite: document.getElementById("listingSite"),
  listingDefaultQty: document.getElementById("listingDefaultQty"),
  listingDefaultPrice: document.getElementById("listingDefaultPrice"),
  listingSkuText: document.getElementById("listingSkuText"),
  listingImportBtn: document.getElementById("listingImportBtn"),
  listingFileInput: document.getElementById("listingFileInput"),
  listingTemplateBtn: document.getElementById("listingTemplateBtn"),
  listingCategorySyncBtn: document.getElementById("listingCategorySyncBtn"),
  listingAddBtn: document.getElementById("listingAddBtn"),
  listingSyncBtn: document.getElementById("listingSyncBtn"),
  listingPublishBtn: document.getElementById("listingPublishBtn"),
  listingClearBtn: document.getElementById("listingClearBtn"),
  listingTbody: document.getElementById("listingTbody"),
  listingLog: document.getElementById("listingLog"),
  listingStatus: document.getElementById("listingStatus"),
  mercadoListingStore: document.getElementById("mercadoListingStore"),
  mercadoListingQuery: document.getElementById("mercadoListingQuery"),
  mercadoListingRefreshBtn: document.getElementById("mercadoListingRefreshBtn"),
  mercadoListingTbody: document.getElementById("mercadoListingTbody"),
  mercadoProductDetailsPage: document.getElementById("mercadoProductDetailsPage"),
  mercadoProductSearch: document.getElementById("mercadoProductSearch"),
  mercadoProductImportBtn: document.getElementById("mercadoProductImportBtn"),
  mercadoProductFileInput: document.getElementById("mercadoProductFileInput"),
  mercadoProductAddBtn: document.getElementById("mercadoProductAddBtn"),
  mercadoProductDeleteSelectedBtn: document.getElementById("mercadoProductDeleteSelectedBtn"),
  mercadoProductClearBtn: document.getElementById("mercadoProductClearBtn"),
  mercadoProductThead: document.getElementById("mercadoProductThead"),
  mercadoProductTbody: document.getElementById("mercadoProductTbody"),
  walmartShipmentCreatePage: document.getElementById("walmartShipmentCreatePage"),
  walmartShipmentImportBtn: document.getElementById("walmartShipmentImportBtn"),
  walmartShipmentFileInput: document.getElementById("walmartShipmentFileInput"),
  walmartShipmentAddBtn: document.getElementById("walmartShipmentAddBtn"),
  walmartShipmentMatchBtn: document.getElementById("walmartShipmentMatchBtn"),
  walmartShipmentCreateBtn: document.getElementById("walmartShipmentCreateBtn"),
  walmartShipmentClearBtn: document.getElementById("walmartShipmentClearBtn"),
  walmartShipmentSelectAll: document.getElementById("walmartShipmentSelectAll"),
  walmartShipmentTbody: document.getElementById("walmartShipmentTbody"),
  walmartShipmentLog: document.getElementById("walmartShipmentLog"),
  walmartWfsStoreFilter: document.getElementById("walmartWfsStoreFilter"),
  walmartWfsMatchFilter: document.getElementById("walmartWfsMatchFilter"),
  walmartWfsLocalStatus: document.getElementById("walmartWfsLocalStatus"),
  walmartWfsShipStatus: document.getElementById("walmartWfsShipStatus"),
  walmartWfsDiffFilter: document.getElementById("walmartWfsDiffFilter"),
  walmartWfsCreatedFrom: document.getElementById("walmartWfsCreatedFrom"),
  walmartWfsCreatedTo: document.getElementById("walmartWfsCreatedTo"),
  walmartWfsSearchType: document.getElementById("walmartWfsSearchType"),
  walmartWfsSearch: document.getElementById("walmartWfsSearch"),
  walmartWfsResetBtn: document.getElementById("walmartWfsResetBtn"),
  walmartWfsManualSyncBtn: document.getElementById("walmartWfsManualSyncBtn"),
  walmartWfsPrintBtn: document.getElementById("walmartWfsPrintBtn"),
  walmartWfsGenerateOrderBtn: document.getElementById("walmartWfsGenerateOrderBtn"),
  walmartWfsImportGenerateBtn: document.getElementById("walmartWfsImportGenerateBtn"),
  walmartWfsSummary: document.getElementById("walmartWfsSummary"),
  walmartWfsPreviewTbody: document.getElementById("walmartWfsPreviewTbody"),
  walmartReturnName: document.getElementById("walmartReturnName"),
  walmartReturnPhone: document.getElementById("walmartReturnPhone"),
  walmartReturnAddress1: document.getElementById("walmartReturnAddress1"),
  walmartReturnCity: document.getElementById("walmartReturnCity"),
  walmartReturnState: document.getElementById("walmartReturnState"),
  walmartReturnPostalCode: document.getElementById("walmartReturnPostalCode"),
  walmartExpectedDeliveryDate: document.getElementById("walmartExpectedDeliveryDate"),
  walmartProductDetailsPage: document.getElementById("walmartProductDetailsPage"),
  walmartProductSearch: document.getElementById("walmartProductSearch"),
  walmartProductImportBtn: document.getElementById("walmartProductImportBtn"),
  walmartProductFileInput: document.getElementById("walmartProductFileInput"),
  walmartProductAddBtn: document.getElementById("walmartProductAddBtn"),
  walmartProductDeleteSelectedBtn: document.getElementById("walmartProductDeleteSelectedBtn"),
  walmartProductClearBtn: document.getElementById("walmartProductClearBtn"),
  walmartProductThead: document.getElementById("walmartProductThead"),
  walmartProductTbody: document.getElementById("walmartProductTbody"),
  walmartLabelSplitPage: document.getElementById("walmartLabelSplitPage"),
  walmartSplitForm: document.getElementById("walmartSplitForm"),
  walmartSplitExcel: document.getElementById("walmartSplitExcel"),
  walmartSplitPdf: document.getElementById("walmartSplitPdf"),
  walmartSplitBtn: document.getElementById("walmartSplitBtn"),
  walmartSplitResult: document.getElementById("walmartSplitResult"),
  journeySlides: document.getElementById("journeySlides"),
  journeyPrevBtn: document.getElementById("journeyPrevBtn"),
  journeyNextBtn: document.getElementById("journeyNextBtn"),
  journeyCounter: document.getElementById("journeyCounter"),
  journeyDots: document.getElementById("journeyDots"),
  busyOverlay: document.getElementById("busyOverlay"),
  busyText: document.getElementById("busyText"),
};

const COPY_ICON = "⧉";
let journeySlideIndex = 0;
let busyDepth = 0;
let platformMatchTimer = null;
let platformMatchRequestId = 0;
let xlsxLoadPromise = null;

function log(message) {
  const time = new Date().toLocaleTimeString();
  el.log.textContent = `[${time}] ${message}\n${el.log.textContent}`;
}

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function nextPaint() {
  return new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve)));
}

function saveProgressSoon() {
  const run = () => {
    try { saveProgress(); }
    catch (error) { log(`保存进度失败：${error.message}`); }
  };
  if (window.requestIdleCallback) {
    window.requestIdleCallback(run, { timeout: 2000 });
  } else {
    setTimeout(run, 0);
  }
}

function ensureXlsxLoaded() {
  if (window.XLSX) return Promise.resolve();
  if (xlsxLoadPromise) return xlsxLoadPromise;
  xlsxLoadPromise = new Promise((resolve, reject) => {
    const existing = document.querySelector('script[data-lazy-xlsx="1"]');
    if (existing) {
      existing.addEventListener("load", () => resolve(), { once: true });
      existing.addEventListener("error", () => reject(new Error("Excel 解析库加载失败")), { once: true });
      return;
    }
    const script = document.createElement("script");
    script.src = "/xlsx.full.min.js";
    script.async = true;
    script.dataset.lazyXlsx = "1";
    script.onload = () => resolve();
    script.onerror = () => reject(new Error("Excel 解析库加载失败，请刷新页面后重试"));
    document.head.appendChild(script);
  }).then(() => {
    if (!window.XLSX) throw new Error("Excel 解析库加载失败，请刷新页面后重试");
  });
  return xlsxLoadPromise;
}

function formatCacheTime(value) {
  if (!value) return "无缓存";
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return "无缓存";
  return date.toLocaleString("zh-CN", {
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
  });
}

function renderPlatformCacheStatus(status) {
  if (!el.platformCacheStatus) return;
  const stores = Array.isArray(status?.stores) ? status.stores : [];
  if (!stores.length) {
    el.platformCacheStatus.textContent = "缓存：无";
    el.platformCacheStatus.classList.add("cache-missing");
    return;
  }
  const parts = stores.map((item) => {
    const name = (item.label || item.store || "").replace(/^美客多-/, "");
    const time = formatCacheTime(item.updatedAt);
    const count = Number(item.count) || 0;
    const freshness = item.fresh ? "" : " · 已过期";
    return `${name} ${time}${count ? ` · ${count}` : ""}${freshness}`;
  });
  const fresh = stores.some((item) => item.fresh);
  el.platformCacheStatus.textContent = `缓存：${parts.join(" / ")}`;
  el.platformCacheStatus.classList.toggle("cache-missing", !fresh);
}

async function refreshPlatformCacheStatus() {
  try {
    const response = await fetch("/api/platform-cache/status", { cache: "no-store" });
    const data = await response.json();
    if (!response.ok || data.error) throw new Error(data.error || "缓存状态读取失败");
    renderPlatformCacheStatus(data);
  } catch {
    if (el.platformCacheStatus) {
      el.platformCacheStatus.textContent = "缓存：读取失败";
      el.platformCacheStatus.classList.add("cache-missing");
    }
  }
}

function showBusy(message = "请稍等，正在执行操作") {
  busyDepth += 1;
  updateBusy(message);
  if (el.busyOverlay) {
    el.busyOverlay.classList.remove("hidden");
    el.busyOverlay.setAttribute("aria-hidden", "false");
  }
}

function updateBusy(message) {
  if (el.busyText && message) el.busyText.textContent = message;
}

function hideBusy() {
  busyDepth = Math.max(0, busyDepth - 1);
  if (busyDepth > 0) return;
  if (el.busyOverlay) {
    el.busyOverlay.classList.add("hidden");
    el.busyOverlay.setAttribute("aria-hidden", "true");
  }
}

function storeFromSite(site) {
  const text = normalizeMatchText(site);
  const account = state.accounts.find((item) => {
    const store = normalizeMatchText(item.store);
    const code = normalizeMatchText(item.code);
    return (store && text.includes(store)) || (code && text.includes(code));
  });
  if (account) return account.code;
  if (text.includes("ms")) return "ms";
  return "dgyz";
}

function normalizeMatchText(value) {
  return String(value || "").toLowerCase().replace(/\s+/g, "");
}

function storeLabelFromCode(code) {
  const account = state.accounts.find((item) => item.code === code);
  return account?.store || (code === "ms" ? "美客多-MS" : "美客多-DGYZ");
}

function clean(value) {
  return value == null ? "" : String(value).trim();
}

function number(value) {
  const n = Number(String(value ?? "").replace(/,/g, ""));
  return Number.isFinite(n) ? n : 0;
}

function rowValue(row, key) {
  if (row && row[key] != null && row[key] !== "") return row[key];
  for (const alias of LEGACY_COLUMN_ALIASES[key] || []) {
    if (row && row[alias] != null && row[alias] !== "") return row[alias];
  }
  return "";
}

function optionalRowValue(row, keys) {
  if (!row) return "";
  for (const key of keys) {
    if (row[key] != null && clean(row[key])) return row[key];
  }
  const normalizedKeys = new Set(keys.map((key) => normalizeMatchText(key)));
  const matchedKey = Object.keys(row).find((key) => normalizedKeys.has(normalizeMatchText(key)));
  return matchedKey ? row[matchedKey] : "";
}

function normalizeRow(row, index) {
  const out = { id: index };
  for (const key of REQUIRED_COLUMNS) out[key] = clean(rowValue(row, key));
  out["数量"] = number(out["数量"]);
  out["箱规"] = number(out["箱规"]);
  out["箱数"] = number(out["箱数"]);
  out.store = storeFromSite(out["站点"]);
  out.shipmentName = clean(optionalRowValue(row, ["shipmentName", "货件名称"]));
  out.selectedIndex = Number(row?.selectedIndex) || 0;
  out.selected = Boolean(row?.selected);
  out.manual = Boolean(row?.manual);
  return out;
}

function reconcileRowStores() {
  state.rows.forEach((row) => {
    row.store = storeFromSite(row["站点"]);
  });
}

function nextRowId() {
  return state.rows.reduce((max, row) => Math.max(max, Number(row.id) || 0), -1) + 1;
}

function createManualRow() {
  const row = normalizeRow({}, nextRowId());
  row["客户"] = "美客多";
  row["站点"] = storeLabelFromCode("dgyz");
  row.store = storeFromSite(row["站点"]);
  row.manual = true;
  return row;
}

function renderEditableCell(row, field) {
  const numeric = ["数量", "箱规", "箱数"].includes(field);
  return `<input class="edit-input" type="${numeric ? "number" : "text"}" data-action="editField" data-row="${row.id}" data-field="${escapeAttr(field)}" value="${escapeAttr(row[field])}" />`;
}

function renderSkuCell(row) {
  return `
    <div class="sku-product">
      <div class="inline-copy sku-line">
        ${renderEditableCell(row, "SKU")}
        <button type="button" class="icon-btn" data-action="copy" data-copy="${escapeAttr(row["SKU"])}" title="复制 SKU">${COPY_ICON}</button>
      </div>
      ${renderEditableCell(row, "产品名称")}
    </div>
  `;
}

function lookupKey(row) {
  return `${row.store}:${row["SKU"]}`;
}

function candidateCount(result) {
  return Array.isArray(result?.candidates) ? result.candidates.filter((item) => item?.mlcode).length : 0;
}


function selectedCandidate(row) {
  const lookup = state.lookups.get(lookupKey(row));
  if (!lookup || !lookup.candidates || !lookup.candidates.length) return null;
  if (row.selectedIndex < 0 || row.selectedIndex >= lookup.candidates.length) row.selectedIndex = 0;
  return lookup.candidates[row.selectedIndex] || lookup.candidates[0];
}

function updateSummary() {
  const skuSet = new Set(state.rows.filter((row) => clean(row["SKU"])).map((row) => `${row.store}:${row["SKU"]}`));
  const shipments = new Set(state.rows.map((row) => row.shipmentName).filter(Boolean));
  const groups = buildGroups(false);
  const shipmentQty = groups.reduce((sum, group) => sum + group.totalQty, 0);
  const matched = state.rows.filter((row) => selectedCandidate(row)?.mlcode).length;
  const selected = selectedRows().length;
  const selectedAny = selectedAnyRows().length;
  el.rowCount.textContent = state.rows.length;
  el.skuCount.textContent = skuSet.size;
  el.shipmentCount.textContent = shipments.size;
  if (el.shipmentBrief) el.shipmentBrief.textContent = `${groups.length} 个货件 / ${shipmentQty} 件货`;
  el.matchedCount.textContent = matched;
  el.downloadLabelsBtn.disabled = selected === 0;
  if (el.deleteSelectedRowsBtn) el.deleteSelectedRowsBtn.disabled = selectedAny === 0;
  el.exportBtn.disabled = state.rows.length === 0;
  el.createBtn.disabled = matched === 0 || shipments.size === 0;
  el.selectAllRows.checked = state.rows.length > 0 && state.rows.every((row) => row.selected);
  el.selectAllRows.indeterminate = state.rows.some((row) => row.selected) && !el.selectAllRows.checked;
  renderShipmentList();
}

function selectedRows() {
  return state.rows.filter((row) => row.selected && selectedCandidate(row)?.mlcode);
}

function selectedAnyRows() {
  return state.rows.filter((row) => row.selected);
}

function applyLookupResults(results) {
  for (const result of results || []) {
    state.lookups.set(`${result.store}:${result.sku}`, result);
    if (Array.isArray(result.candidates) && result.candidates.length === 1) {
      state.rows
        .filter((row) => lookupKey(row) === `${result.store}:${result.sku}`)
        .forEach((row) => { row.selectedIndex = 0; });
    }
  }
}

function saveProgress() {
  const payload = {
    version: 1,
    fileName: state.fileName,
    rows: state.rows,
    lookups: [],
    inboundProcesses: state.inboundProcesses,
    createdShipments: state.createdShipments,
    listingRows: state.listingRows,
    mercadoProductFilters: state.mercadoProductFilters,
    walmartProductFilters: state.walmartProductFilters,
    walmartShipmentRows: state.walmartShipmentRows,
    walmartShipmentConfig: state.walmartShipmentConfig,
    walmartWfsFilters: state.walmartWfsFilters,
  };
  localStorage.setItem("mlShipmentProgress", JSON.stringify(payload));
}

function sharedProductDetails(platform) {
  return platform === "walmart" ? state.walmartProductDetails : state.mercadoProductDetails;
}

async function persistSharedProductDetails(platform) {
  const details = sharedProductDetails(platform) || {};
  const response = await fetch("/api/shared-product-details", {
    method: "PUT",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      platform,
      fileName: details.fileName || "",
      headers: Array.isArray(details.headers) ? details.headers : [],
      rows: Array.isArray(details.rows) ? details.rows : [],
    }),
  });
  const data = await response.json();
  if (!response.ok || data.error) throw new Error(data.error || `${platform} 商品明细保存失败`);
  return data;
}

function scheduleSharedProductDetailsSave(platform, delay = 500) {
  clearTimeout(sharedProductSaveTimers[platform]);
  sharedProductSaveTimers[platform] = setTimeout(async () => {
    try { await persistSharedProductDetails(platform); }
    catch (error) { log(`${platform === "walmart" ? "沃尔玛" : "美客多"}商品明细保存失败：${error.message}`); }
  }, delay);
}

async function loadSharedProductDetails(platform) {
  const response = await fetch(`/api/shared-product-details?platform=${encodeURIComponent(platform)}`, { cache: "no-store" });
  const data = await response.json();
  if (!response.ok || data.error) throw new Error(data.error || `${platform} 商品明细读取失败`);
  const serverRows = Array.isArray(data.rows) ? data.rows : [];
  const local = sharedProductDetails(platform) || {};
  if (!serverRows.length && Array.isArray(local.rows) && local.rows.length) {
    await persistSharedProductDetails(platform);
    return;
  }
  if (!serverRows.length) return;
  if (platform === "walmart") {
    const headers = normalizeWalmartDetailHeaders(data.headers || []);
    state.walmartProductDetails = {
      fileName: data.fileName || "",
      headers,
      rows: serverRows.map((row, index) => ({ id: Number(row.id) || Date.now() + index, values: normalizeWalmartDetailRow(row.values || [], headers.length) })),
    };
  } else {
    const headers = normalizeMercadoDetailHeaders(data.headers || []);
    state.mercadoProductDetails = {
      fileName: data.fileName || "",
      headers,
      rows: serverRows.map((row, index) => ({ id: Number(row.id) || Date.now() + index, values: normalizeMercadoDetailRow(row.values || [], headers.length) })),
    };
  }
}

function restoreProgress() {
  try {
    const raw = localStorage.getItem("mlShipmentProgress");
    if (!raw) return;
    const payload = JSON.parse(raw);
    if (!payload || payload.version !== 1) return;
    state.fileName = payload.fileName || "";
    state.rows = Array.isArray(payload.rows) ? payload.rows.map((row, index) => normalizeRow(row, Number(row.id ?? index))) : [];
    state.lookups = new Map();
    state.inboundProcesses = payload.inboundProcesses || {};
    state.createdShipments = Array.isArray(payload.createdShipments) ? payload.createdShipments : [];
    state.listingRows = Array.isArray(payload.listingRows) ? payload.listingRows : [];
    if (payload.mercadoProductDetails) {
      state.mercadoProductDetails = {
        fileName: payload.mercadoProductDetails.fileName || "",
        headers: Array.isArray(payload.mercadoProductDetails.headers) ? payload.mercadoProductDetails.headers.map(clean) : MERCADO_DETAIL_FALLBACK_HEADERS,
        rows: Array.isArray(payload.mercadoProductDetails.rows) ? payload.mercadoProductDetails.rows : [],
      };
    }
    if (Array.isArray(payload.mercadoProductFilters)) {
      state.mercadoProductFilters = payload.mercadoProductFilters.map((value) => clean(value));
    }
    state.walmartShipmentRows = Array.isArray(payload.walmartShipmentRows) ? payload.walmartShipmentRows : [];
    state.walmartShipmentConfig = {
      ...state.walmartShipmentConfig,
      ...(payload.walmartShipmentConfig || {}),
    };
    state.walmartWfsFilters = {
      ...state.walmartWfsFilters,
      ...(payload.walmartWfsFilters || {}),
    };
    if (payload.walmartProductDetails) {
      state.walmartProductDetails = {
        fileName: payload.walmartProductDetails.fileName || "",
        headers: Array.isArray(payload.walmartProductDetails.headers) ? normalizeWalmartDetailHeaders(payload.walmartProductDetails.headers) : WALMART_DETAIL_FALLBACK_HEADERS,
        rows: Array.isArray(payload.walmartProductDetails.rows) ? payload.walmartProductDetails.rows : [],
      };
    }
    if (Array.isArray(payload.walmartProductFilters)) {
      state.walmartProductFilters = payload.walmartProductFilters.map((value) => clean(value));
    }
    if (state.fileName) el.fileName.textContent = `${state.fileName}（已恢复）`;
    if (state.rows.length) log(`已恢复 ${state.rows.length} 行进度`);
    saveProgressSoon();
  } catch {
    localStorage.removeItem("mlShipmentProgress");
  }
}

function renderCandidateSelect(row) {
  const lookup = state.lookups.get(lookupKey(row));
  if (!lookup) return `<span class="pill">未同步</span>`;
  if (lookup.error) return `<span class="pill err">${escapeHtml(lookup.error)}</span>`;
  if (!lookup.candidates.length) return `<span class="pill warn">无匹配</span>`;
  if (row.selectedIndex < 0 || row.selectedIndex >= lookup.candidates.length) row.selectedIndex = 0;
  const selected = selectedCandidate(row);
  const candidateName = `mlcode-${row.id}`;
  const choices = lookup.candidates.map((item, index) => {
    const label = item.mlcode || "未返回 ML code";
    return `
      <label class="candidate-option ${index === row.selectedIndex ? "active" : ""}">
        <input type="radio" name="${escapeAttr(candidateName)}" data-action="selectCandidate" data-row="${row.id}" value="${index}" ${index === row.selectedIndex ? "checked" : ""} />
        <span>
          <strong>${escapeHtml(label)}</strong>
        </span>
      </label>
    `;
  }).join("");
  return `
    <div class="candidate-list">
      ${choices}
      <button type="button" class="icon-btn candidate-copy" data-action="copy" data-copy="${escapeAttr(selected?.mlcode || "")}" title="复制已选 ML code">${COPY_ICON}</button>
    </div>
  `;
}

function renderStockCell(row) {
  const candidate = selectedCandidate(row);
  if (!candidate || candidate.error) return "";
  return `
    <div class="stock-cell">
      <strong>${escapeHtml(candidate.available ?? "-")}</strong>
      <span>总：${escapeHtml(candidate.total ?? "-")}　不可售：${escapeHtml(candidate.notAvailable ?? "-")}</span>
    </div>
  `;
}

function renderListingCell(row) {
  const candidate = selectedCandidate(row);
  if (!candidate) return "";
  if (candidate.error) return `<span class="pill err">${escapeHtml(candidate.error)}</span>`;
  const listings = candidate.listings || [];
  if (!listings.length) return `<span class="pill warn">无 Listing</span>`;
  return `
    <div class="listing-cell">
      ${listings.map((item) => `
        <div class="listing-line">
          <div class="listing-head">
            <strong>${escapeHtml(item.listingNumber || "-")}</strong>
            <button type="button" class="icon-btn" data-action="copy" data-copy="${escapeAttr(item.listingNumber || "")}" title="复制 Listing ID">${COPY_ICON}</button>
          </div>
          <span>30天销量：${escapeHtml(item.sales30 ?? "-")}　${escapeHtml(item.status || "")}</span>
        </div>
      `).join("")}
    </div>
  `;
}

function sizeClass(size) {
  const text = clean(size);
  const normalized = text.toUpperCase();
  if (text === "小件" || text === "灏忎欢") return "size-small";
  if (text === "中件" || text === "涓欢") return "size-medium";
  if (text === "大件" || text === "澶т欢") return "size-large";
  if (text === "超大件" || text.includes("瓒呭ぇ") || normalized.includes("EXTRA LARGE") || normalized.includes("HEAVY")) return "size-xl";
  return "size-unknown";
}

function displaySizeLabel(size) {
  const text = clean(size);
  const normalized = text.toUpperCase();
  if (text === "超大件" || text.includes("瓒呭ぇ") || normalized.includes("EXTRA LARGE") || normalized.includes("HEAVY")) return "超大件";
  return text || "未知";
}

function renderAttributes(row) {
  const candidate = selectedCandidate(row);
  if (!candidate) return "";
  if (candidate.error) return `<span class="pill err">${escapeHtml(candidate.error)}</span>`;
  const pkg = candidate.package || {};
  const size = displaySizeLabel(pkg.size);
  const cls = sizeClass(size);
  return `
    <div class="attrs ${cls}">
      <span class="size-label">${escapeHtml(size)}</span>
      <div>尺寸：${escapeHtml(pkg.dimensions || "-")}</div>
      <div>重量：${escapeHtml(pkg.weight || "-")}</div>
      <div>状态：${escapeHtml(candidate.status || "-")}</div>
    </div>
  `;
}

function renderRows() {
  if (!state.rows.length) {
    el.tbody.innerHTML = `<tr><td colspan="14" class="empty">批量导入商品后开始处理</td></tr>`;
    updateSummary();
    return;
  }

  el.tbody.innerHTML = state.rows.map((row) => `
    <tr>
      <td><input type="checkbox" data-action="selectRow" data-row="${row.id}" ${row.selected ? "checked" : ""} /></td>
      <td>${renderEditableCell(row, "客户")}</td>
      <td>${renderEditableCell(row, "站点")}</td>
      <td class="sku">${renderSkuCell(row)}</td>
      <td class="number">${renderEditableCell(row, "数量")}</td>
      <td class="number">${renderEditableCell(row, "箱规")}</td>
      <td class="number">${renderEditableCell(row, "箱数")}</td>
      <td>${renderEditableCell(row, "代码")}</td>
      <td>${renderEditableCell(row, "特殊产品备注")}</td>
      <td class="select-cell">${renderCandidateSelect(row)}</td>
      <td>${renderStockCell(row)}</td>
      <td>${renderListingCell(row)}</td>
      <td>${renderAttributes(row)}</td>
      <td><input class="shipment-input" data-action="shipmentName" data-row="${row.id}" value="${escapeAttr(row.shipmentName)}" /></td>
    </tr>
  `).join("");
  updateSummary();
}

function renderShipmentList() {
  const groups = buildGroups(false);
  if (!groups.length) {
    el.shipmentList.innerHTML = `<div class="shipment-item"><strong>暂无货件</strong><span>填写每行货件名称后自动分组</span></div>`;
    return;
  }
  el.shipmentList.innerHTML = groups.map((group) => `
    <div class="shipment-item">
      <strong>${escapeHtml(group.shipmentName)}</strong>
      <span>${group.store.toUpperCase()} · ${group.items.length} 个 ML code · ${group.totalQty} 件</span>
      <span>${escapeHtml(renderInboundStatusText(group))}</span>
    </div>
  `).join("");
}

function renderInboundStatusText(group) {
  const record = state.inboundProcesses[shipmentKey(group)];
  if (!record) return "创建状态：未提交";
  const processId = record.processId ? ` 路 ${record.processId}` : "";
  if (record.status === "success") return `创建状态：成功${processId}`;
  if (record.status === "failed") return `创建状态：失败${processId}`;
  if (record.status === "submitted") return `创建状态：已提交${processId}`;
  return `创建状态：处理中${processId}`;
}

function escapeHtml(value) {
  return String(value ?? "").replace(/[&<>"']/g, (char) => ({
    "&": "&amp;",
    "<": "&lt;",
    ">": "&gt;",
    '"': "&quot;",
    "'": "&#39;",
  }[char]));
}

function escapeAttr(value) {
  return escapeHtml(value).replace(/`/g, "&#96;");
}

function parseWorkbook(buffer) {
  const workbook = XLSX.read(buffer, { type: "array", cellDates: false });
  const sheet = workbook.Sheets[workbook.SheetNames[0]];
  const records = XLSX.utils.sheet_to_json(sheet, { defval: "" });
  const first = records[0] || {};
  const hasColumn = (col) => (
    Object.prototype.hasOwnProperty.call(first, col) ||
    (LEGACY_COLUMN_ALIASES[col] || []).some((alias) => Object.prototype.hasOwnProperty.call(first, alias))
  );
  const missing = REQUIRED_COLUMNS.filter((col) => !hasColumn(col));
  if (missing.length) throw new Error(`缺少列：${missing.join("、")}`);
  return records
    .map((row, index) => normalizeRow(row, index))
    .filter((row) => row["SKU"] && row["数量"] > 0);
}

async function handleFile(file) {
  const startedAt = performance.now();
  el.fileName.textContent = file.name;
  await ensureXlsxLoaded();
  const buffer = await file.arrayBuffer();
  const readMs = Math.round(performance.now() - startedAt);
  state.rows = parseWorkbook(buffer);
  const parseMs = Math.round(performance.now() - startedAt - readMs);
  state.fileName = file.name;
  state.lookups.clear();
  reconcileRowStores();
  renderRows();
  log(`已读取 ${state.rows.length} 行有效数据，表格已显示（读取 ${readMs}ms，解析 ${parseMs}ms）`);
  await nextPaint();
  saveProgressSoon();
  setTimeout(() => matchFromPlatformCache({ silent: true }), 0);
}

function addManualRow() {
  state.rows.push(createManualRow());
  renderRows();
  saveProgress();
  log("已添加 1 行手动商品");
}

function deleteSelectedShipmentRows() {
  const ids = new Set(selectedAnyRows().map((row) => row.id));
  if (!ids.size) return;
  if (!confirm(`确认删除已勾选的 ${ids.size} 行商品？`)) return;
  state.rows = state.rows.filter((row) => !ids.has(row.id));
  renderRows();
  saveProgress();
  log(`已删除 ${ids.size} 行商品`);
}

function updateEditableField(target, row) {
  const field = target.dataset.field;
  if (!REQUIRED_COLUMNS.includes(field)) return;
  const previousKey = lookupKey(row);
  row[field] = ["数量", "箱规", "箱数"].includes(field) ? number(target.value) : target.value;
  if (field === "站点") row.store = storeFromSite(row["站点"]);
  if (field === "SKU" || field === "站点") {
    state.lookups.delete(previousKey);
    row.selectedIndex = 0;
    const copyButton = target.closest(".inline-copy")?.querySelector('[data-action="copy"]');
    if (copyButton && field === "SKU") copyButton.dataset.copy = row["SKU"];
    schedulePlatformCacheMatch();
  }
  saveProgress();
  updateSummary();
}

function collectUniqueSkuPairs() {
  const pairs = [];
  const seen = new Set();
  for (const row of state.rows) {
    if (!clean(row["SKU"])) continue;
    row.store = storeFromSite(row["站点"]);
    const key = lookupKey(row);
    if (!seen.has(key)) {
      seen.add(key);
      pairs.push({ store: row.store, sku: row["SKU"] });
    }
  }
  return pairs;
}

async function matchFromPlatformCache({ silent = false } = {}) {
  const pairs = collectUniqueSkuPairs();
  if (!pairs.length) return;
  const requestId = ++platformMatchRequestId;
  if (!silent) log(`开始从平台缓存匹配 ${pairs.length} 个 SKU`);
  try {
    const response = await fetch("/api/lookup-cache-match", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ rows: pairs }),
    });
    const data = await response.json();
    if (!response.ok || data.error) throw new Error(data.error || "缓存匹配失败");
    if (requestId !== platformMatchRequestId) return;
    const results = data.results || [];
    applyLookupResults(results);
    const matched = results.filter((result) => Array.isArray(result.candidates) && result.candidates.length).length;
    const missed = results.length - matched;
    log(`平台缓存匹配完成：命中 ${matched} 个，未命中 ${missed} 个`);
    if (missed > 0) log("有 SKU 未命中缓存，请先点击右侧“同步平台数据”刷新缓存");
    saveProgress();
  } catch (error) {
    log(`平台缓存匹配失败：${error.message}`);
  } finally {
    renderRows();
  }
}

function schedulePlatformCacheMatch(delay = 300) {
  clearTimeout(platformMatchTimer);
  platformMatchTimer = setTimeout(() => {
    matchFromPlatformCache({ silent: true });
  }, delay);
}

async function syncPlatformData() {
  const stores = [...new Set(state.rows.map((row) => {
    row.store = storeFromSite(row["站点"]);
    return row.store;
  }).filter(Boolean))];
  el.platformSyncBtn.disabled = true;
  showBusy("正在同步平台数据缓存...");
  try {
    const response = await fetch("/api/platform-cache/sync", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ stores }),
    });
    const startData = await response.json();
    if (!response.ok || startData.error) throw new Error(startData.error || "平台数据同步任务启动失败");
    const jobId = startData.jobId;
    let lastLogCount = 0;
    let data = null;
    log(`平台数据缓存刷新任务已启动：${jobId}`);
    while (true) {
      await sleep(1000);
      const statusResponse = await fetch(`/api/jobs/status?id=${encodeURIComponent(jobId)}`, { cache: "no-store" });
      data = await statusResponse.json();
      if (!statusResponse.ok || data.error) throw new Error(data.error || "平台数据同步状态读取失败");
      const progress = data.progress || {};
      const total = Number(progress.total) || 1;
      const completed = Number(progress.completed) || 0;
      const running = Number(progress.running) || 0;
      const queued = Number(progress.queued) || 0;
      updateBusy(`正在同步平台数据缓存：${completed}/${total}，运行 ${running}，排队 ${queued}`);
      const progressLogs = Array.isArray(progress.logs) ? progress.logs : [];
      progressLogs.slice(lastLogCount).forEach((item) => log(item.text || item));
      lastLogCount = progressLogs.length;
      if (data.status === "completed") break;
      if (data.status === "failed") throw new Error(data.error || "平台数据同步失败");
    }
    log(`平台数据缓存刷新完成：${data?.result?.skuCount || 0} 个 SKU，有效期 6 小时`);
    await refreshPlatformCacheStatus();
    await matchFromPlatformCache({ silent: true });
  } catch (error) {
    log(`平台数据缓存刷新失败：${error.message}`);
  } finally {
    hideBusy();
    el.platformSyncBtn.disabled = false;
  }
}

function buildGroups(onlyCreatable = true) {
  const map = new Map();
  for (const row of state.rows) {
    const shipmentName = clean(row.shipmentName);
    if (!shipmentName) continue;
    const candidate = selectedCandidate(row);
    if (onlyCreatable && !candidate?.mlcode) continue;
    const key = `${row.store}:${shipmentName}`;
    if (!map.has(key)) map.set(key, { store: row.store, shipmentName, itemsMap: new Map(), rows: [], totalQty: 0 });
    const group = map.get(key);
    group.rows.push(row);
    group.totalQty += row["数量"];
    if (candidate?.mlcode) {
      const current = group.itemsMap.get(candidate.mlcode) || 0;
      group.itemsMap.set(candidate.mlcode, current + row["数量"]);
    }
  }
  return [...map.values()].map((group) => ({
    store: group.store,
    shipmentName: group.shipmentName,
    totalQty: group.totalQty,
    items: [...group.itemsMap.entries()].map(([mlcode, quantity]) => ({ user_product_id: mlcode, quantity })),
    rows: group.rows,
  })).filter((group) => !onlyCreatable || group.items.length);
}

function inboundPayloadGroups(groups) {
  return groups.map((group) => ({
    store: group.store,
    shipmentName: group.shipmentName,
    items: group.items.map((item) => ({
      user_product_id: item.user_product_id,
      quantity: item.quantity,
    })),
  }));
}

function browserPayloadGroups(groups) {
  return groups.map((group) => ({
    store: group.store,
    shipmentName: group.shipmentName,
    totalQty: group.totalQty,
    boxes: group.rows.reduce((sum, row) => sum + number(row["箱数"]), 0),
    items: group.items.map((item) => ({
      user_product_id: item.user_product_id,
      quantity: item.quantity,
    })),
    rows: group.rows.map((row) => ({
      SKU: row["SKU"],
      "产品名称": row["产品名称"],
      "数量": row["数量"],
      "箱数": row["箱数"],
    })),
  }));
}

function shipmentKey(group) {
  return `${group.store}:${group.shipmentName}`;
}

function createdShipmentKey(item) {
  return `${item.store}:${item.inboundId || item.planId || item.shipmentName}`;
}

function formatDateOnly(value) {
  const text = String(value || "");
  return text ? text.slice(0, 10) : "-";
}

function addCreatedShipment(group, result) {
  const labelMap = new Map();
  for (const row of group.rows || []) {
    const candidate = selectedCandidate(row);
    if (!candidate?.mlcode) continue;
    const sku = row["SKU"];
    const key = `${candidate.mlcode}:${sku}`;
    const existing = labelMap.get(key) || {
      mlcode: candidate.mlcode,
      sku,
      title: candidate.listings?.[0]?.title || row["产品名称"],
      titleCn: row["产品名称"],
      storeLabel: storeLabelFromCode(group.store),
      listingId: candidate.listings?.[0]?.listingNumber || "",
      quantity: 0,
      boxes: 0,
      size: candidate.package?.size || "",
      dimensions: candidate.package?.dimensions || "",
      weight: candidate.package?.weight || "",
    };
    existing.quantity += number(row["数量"]);
    existing.boxes += number(row["箱数"]);
    labelMap.set(key, existing);
  }
  const createdAt = new Date().toISOString();
  const record = {
    key: createdShipmentKey({ ...result, store: group.store, shipmentName: group.shipmentName }),
    store: group.store,
    storeLabel: storeLabelFromCode(group.store),
    shipmentName: group.shipmentName,
    totalQty: result.totalQty || group.totalQty,
    boxes: result.boxes || group.rows.reduce((sum, row) => sum + number(row["箱数"]), 0),
    planId: result.planId || "",
    inboundId: result.inboundId || "",
    traceability: result.traceability || {},
    files: result.files || [],
    items: group.items || [],
    labelItems: [...labelMap.values()],
    status: result.status || "pre_generated",
    splitIndex: result.splitIndex || 1,
    splitTotal: result.splitTotal || 1,
    createdAt,
    listingDate: defaultListingDate(createdAt),
  };
  state.createdShipments = state.createdShipments.filter((item) => item.key !== record.key);
  state.createdShipments.unshift(record);
  renderGeneratedShipments();
  saveProgress();
}

function expandInboundResults(result) {
  const records = Array.isArray(result?.inbounds) && result.inbounds.length
    ? result.inbounds
    : (Array.isArray(result?.inboundIds) ? result.inboundIds.map((id) => ({ inboundId: id })) : []);
  if (!records.length) return [result || {}];
  return records
    .map((record, index) => {
      const inboundId = clean(record.inboundId || record.id || record.inbound_id || record);
      if (!inboundId) return null;
      const traceability = { ...(result.traceability || {}), inbound_id: number(inboundId) || inboundId, tracking_id: inboundId };
      return {
        ...result,
        inboundId,
        boxes: number(record.boxes) || result.boxes,
        totalQty: number(record.quantity) || result.totalQty,
        traceability,
        splitIndex: index + 1,
        splitTotal: records.length,
      };
    })
    .filter(Boolean);
}

function materialExportShipments(shipments) {
  return shipments.map((shipment) => {
    const labelItems = (shipment.labelItems || []).map((item) => {
      const detailName = mercadoProductChineseName(item.sku);
      const row = state.rows.find((candidateRow) => {
        const candidate = selectedCandidate(candidateRow);
        return candidateRow.store === shipment.store
          && clean(candidateRow.shipmentName) === clean(shipment.shipmentName)
          && clean(candidateRow["SKU"]) === clean(item.sku)
          && (!item.mlcode || clean(candidate?.mlcode) === clean(item.mlcode));
      });
      return {
        ...item,
        titleCn: detailName || item.titleCn || row?.["产品名称"] || "",
        title: item.title || selectedCandidate(row || {})?.listings?.[0]?.title || row?.["产品名称"] || "",
        packQty: number(item.packQty) || mercadoProductPackQty(item.sku),
        salesPrice: clean(item.salesPrice) || mercadoProductSalesPrice(item.sku),
      };
    });
    return { ...shipment, listingDate: shipmentListingDate(shipment), labelItems };
  });
}

async function waitAsyncJob(data, label = "任务") {
  if (!data?.async || !data.jobId) return data;
  const started = Date.now();
  while (Date.now() - started < 15 * 60 * 1000) {
    await new Promise((resolve) => setTimeout(resolve, 2000));
    const response = await fetch(`/api/jobs/status?id=${encodeURIComponent(data.jobId)}`);
    const status = await response.json();
    if (!response.ok) throw new Error(status.error || `${label}状态读取失败`);
    if (status.status === "completed") return status.result || {};
    if (status.status === "failed") throw new Error(status.error || `${label}失败`);
    const elapsed = Math.max(1, Math.round((Date.now() - started) / 1000));
    const message = `${label}处理中：${status.status || "running"}，已等待 ${elapsed} 秒`;
    updateBusy(message);
    log(message);
  }
  throw new Error(`${label}超时，请稍后在操作记录中重试或检查后台任务`);
}

function renderDateOptions(current, kind) {
  const options = new Set();
  if (current) options.add(formatDateOnly(current));
  const now = new Date();
  const start = new Date(now.getFullYear(), now.getMonth() + 4, now.getDate());
  for (let i = 0; i < 8; i++) {
    const d = new Date(start);
    d.setDate(start.getDate() + i * 7 + (kind === "warehouse" ? 6 : 0));
    options.add(d.toISOString().slice(0, 10));
  }
  return [...options].map((date) => `<option value="${date}" ${date === formatDateOnly(current) ? "selected" : ""}>${date}</option>`).join("");
}

function addMonthsDate(date, months) {
  const source = date instanceof Date ? date : new Date(date || Date.now());
  const d = Number.isNaN(source.getTime()) ? new Date() : new Date(source.getTime());
  const day = d.getDate();
  d.setMonth(d.getMonth() + months);
  if (d.getDate() !== day) d.setDate(0);
  return d;
}

function defaultListingDate(baseDate = new Date()) {
  return addMonthsDate(baseDate, 3).toISOString().slice(0, 10);
}

function shipmentListingDate(item) {
  return formatDateOnly(item?.listingDate) || defaultListingDate(item?.createdAt || new Date());
}

function outputUrl(file) {
  return `/api/output-file?path=${encodeURIComponent(file)}`;
}

function generatedLabelItems(item) {
  const labels = [];
  const seen = new Set();
  const pushLabel = (entry) => {
    const mlcode = clean(entry.mlcode || entry.user_product_id);
    const sku = clean(entry.sku || entry.SKU);
    if (!mlcode || !sku) return;
    const key = `${mlcode}:${sku}`;
    if (seen.has(key)) return;
    seen.add(key);
    labels.push({
      mlcode,
      sku,
      title: clean(entry.title || entry.productName || entry["产品名称"] || entry["娴溠冩惂閸氬秶袨"]) || sku,
      titleCn: clean(entry.titleCn || entry.chineseTitle || entry["产品名称中文"] || entry["产品名称"] || entry["娴溠冩惂閸氬秶袨"]),
      storeLabel: item.storeLabel || storeLabelFromCode(item.store),
    });
  };
  (item.labelItems || []).forEach(pushLabel);
  (item.rows || []).forEach((row) => pushLabel({
    mlcode: row.mlcode,
    sku: row.SKU,
    title: row["产品名称"] || row["娴溠冩惂閸氬秶袨"],
    titleCn: row["产品名称"] || row["娴溠冩惂閸氬秶袨"],
  }));
  if (!labels.length) {
    for (const row of state.rows) {
      if (item.shipmentName && clean(row.shipmentName) !== clean(item.shipmentName)) continue;
      if (item.store && row.store !== item.store) continue;
      const candidate = selectedCandidate(row);
      if (!candidate?.mlcode) continue;
      pushLabel({
        mlcode: candidate.mlcode,
        sku: row["SKU"],
        title: candidate.listings?.[0]?.title || row["产品名称"] || row["娴溠冩惂閸氬秶袨"],
        titleCn: row["产品名称"] || row["娴溠冩惂閸氬秶袨"],
      });
    }
  }
  if (!labels.length) {
    (item.items || []).forEach((entry) => pushLabel({
      mlcode: entry.user_product_id,
      sku: entry.sku || entry.SKU || entry.user_product_id,
      title: entry.title || entry.user_product_id,
      titleCn: entry.titleCn || entry.chineseTitle || "",
    }));
  }
  return labels;
}

function localShipmentDetailItems(item) {
  if (!item) return [];
  const map = new Map();
  for (const row of item.rows || []) {
    const sku = clean(row.SKU || row["SKU"]);
    const candidate = selectedCandidate(row);
    const mlcode = clean(row.mlcode || candidate?.mlcode);
    if (!sku && !mlcode) continue;
    const key = `${mlcode}|${sku}`;
    const existing = map.get(key) || {
      mlcode,
      sku,
      quantity: 0,
      title: clean(candidate?.listings?.[0]?.title || row["产品名称"]) || sku,
      size: candidate?.package?.size || "",
      dimensions: candidate?.package?.dimensions || "",
      weight: candidate?.package?.weight || "",
    };
    existing.quantity += number(row["数量"]);
    map.set(key, existing);
  }
  if (map.size) return [...map.values()];
  return generatedLabelItems(item).map((entry) => ({
    mlcode: entry.mlcode,
    sku: entry.sku,
    quantity: "",
    title: entry.title || "",
    size: "",
    dimensions: "",
    weight: "",
  }));
}

function createdShipmentByInbound(inboundId, store = "") {
  const id = clean(inboundId);
  if (!id) return null;
  return state.createdShipments.find((item) => (
    clean(item.inboundId) === id && (!store || item.store === store)
  )) || null;
}

async function downloadGeneratedSkuLabels(item) {
  const labels = generatedLabelItems(item);
  if (!labels.length) {
    log("当前货件暂无可生成的自制 SKU 标签");
    return;
  }
  for (const label of labels) {
    const blob = buildLabelPdf({ mlcode: label.mlcode, sku: label.sku, title: label.title, storeLabel: label.storeLabel, titleCn: label.titleCn });
    const fileName = `${safeFileName(label.storeLabel)}-${safeFileName(label.mlcode)}-${safeFileName(label.sku)}.PDF`;
    downloadBlob(blob, fileName);
    await new Promise((resolve) => setTimeout(resolve, 250));
  }
  log(`已生成 ${labels.length} 个自制 SKU 标签 PDF`);
}

async function downloadOutputFiles(files, type) {
  const targets = files.filter((file) => file.type === type && file.file);
  if (!targets.length) {
    const emptyText = type === "shipment_materials_zip" ? "当前暂无发货材料 ZIP 文件" : (type === "product_label" ? "当前货件暂无 SKU 标签文件" : "当前货件暂无箱标 PDF 文件");
    log(emptyText);
    return;
  }
  for (const file of targets) {
    const url = outputUrl(file.file);
    const name = file.file.split(/[\\/]/).pop();
    try {
      const response = await fetch(url);
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      const blob = await response.blob();
      if (!blob.size) throw new Error("文件为空");
      downloadBlob(blob, name);
    } catch (error) {
      log(`文件流下载失败，改用浏览器打开下载链接：${name}，${error.message}`);
      window.open(url, "_blank", "noopener");
    }
    await new Promise((resolve) => setTimeout(resolve, 250));
  }
  log(`已触发下载 ${targets.length} 个文件`);
}

async function completeGeneratedShipment(index, options = {}) {
  const item = state.createdShipments[index];
  if (!item) return;
  if (!item.inboundId) {
    log("缺少 inboundId，无法完成货件");
    return;
  }
  if (!options.skipConfirm && !confirm(`将使用当前约仓日期完成货件 ${item.shipmentName}，并下载后台 SKU 标签与箱标 PDF。确认继续？`)) return;
  log(`开始完成货件 ${item.shipmentName}，inbound=${item.inboundId}`);
  showBusy(`正在完成货件 ${item.shipmentName || item.inboundId}，请勿关闭页面...`);
  try {
  const response = await fetch("/api/web-session/complete-inbound", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({
      store: item.store,
      shipmentName: item.shipmentName,
      inboundId: item.inboundId,
      boxes: item.boxes,
      items: item.items || [],
      traceability: item.traceability || {},
    }),
  });
  const data = await response.json();
  if (!response.ok) throw new Error(data.error || "完成货件失败");
  item.status = data.status || "completed";
  item.files = data.files || [];
  item.traceability = data.traceability || item.traceability || {};
  item.boxes = data.boxes || item.boxes;
  renderGeneratedShipments();
  saveProgress();
  log(`货件 ${item.shipmentName} 已完成：后台流程标签 ${(item.files || []).filter((file) => file.type === "backend_product_label").length} 个，箱标 PDF ${(item.files || []).filter((file) => file.type === "volume_label_pdf").length} 个；SKU 标签请使用本页自制标签下载`);
  } finally {
    hideBusy();
  }
}

async function batchCompleteGeneratedShipments() {
  const pending = state.createdShipments
    .map((item, index) => ({ item, index }))
    .filter(({ item }) => item?.inboundId && item.status !== "completed");
  if (!pending.length) {
    alert("没有待完成的已生成货件");
    return;
  }
  const summary = pending.map(({ item }) => `- ${item.shipmentName || item.inboundId}`).join("\n");
  if (!confirm(`将批量完成以下 ${pending.length} 个货件，并下载后台产品标签与箱标：\n${summary}\n\n确认继续？`)) return;
  el.batchCompleteGeneratedBtn.disabled = true;
  const oldText = el.batchCompleteGeneratedBtn.textContent;
  el.batchCompleteGeneratedBtn.textContent = "批量处理中";
  const failures = [];
  showBusy(`正在批量完成 ${pending.length} 个货件...`);
  try {
    for (const { item, index } of pending) {
      try {
        await completeGeneratedShipment(index, { skipConfirm: true });
      } catch (error) {
        failures.push(`${item.shipmentName || item.inboundId}：${error.message}`);
        log(`批量完成失败：${item.shipmentName || item.inboundId}，${error.message}`);
      }
    }
    if (failures.length) {
      alert(`部分货件未完成：\n${failures.join("\n")}`);
    } else {
      alert("批量完成创建已全部完成");
    }
  } finally {
    hideBusy();
    el.batchCompleteGeneratedBtn.disabled = false;
    el.batchCompleteGeneratedBtn.textContent = oldText;
  }
}

async function exportShipmentMaterials(index) {
  const item = state.createdShipments[index];
  if (!item) return;
  if (!item.inboundId) {
    alert("这个货件缺少 inboundId，无法导出发货材料");
    return;
  }
  showBusy(`正在导出 ${item.shipmentName || item.inboundId} 的发货材料...`);
  try {
  const response = await fetch("/api/materials/export", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ shipments: materialExportShipments([item]) }),
  });
  const initial = await response.json();
  if (!response.ok) throw new Error(initial.error || "导出发货材料失败");
  if (initial.async) log(`货件 ${item.shipmentName || item.inboundId} 发货材料已进入后台导出队列`);
  const data = await waitAsyncJob(initial, "导出发货材料");
  const result = data.folders?.[0] || {};
  const folder = result.folder || "";
  const zipFile = result.zipFile || "";
  if (folder) {
    item.materialFolder = folder;
    item.materialZip = zipFile;
    saveProgress();
    renderGeneratedShipments();
  }
  if (zipFile) {
    await downloadOutputFiles([{ type: "shipment_materials_zip", file: zipFile }], "shipment_materials_zip");
  }
  log(`货件 ${item.shipmentName || item.inboundId} 发货材料已导出：${folder}`);
  alert(`发货材料已生成，并已下载 ZIP：\n${folder}`);
  } finally {
    hideBusy();
  }
}

async function openMaterialsFolder(index) {
  const item = state.createdShipments[index];
  if (!item?.materialFolder) {
    alert("请先导出发货材料，再打开目录");
    return;
  }
  const response = await fetch("/api/materials/open-folder", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ path: item.materialFolder }),
  });
  const data = await response.json();
  if (!response.ok) throw new Error(data.error || "打开目录失败");
  log(`已打开目录：${data.folder || item.materialFolder}`);
}

async function batchExportShipmentMaterials() {
  const shipments = state.createdShipments.filter((item) => item?.inboundId);
  if (!shipments.length) {
    alert("没有可导出的已生成货件");
    return;
  }
  if (!confirm(`将批量导出 ${shipments.length} 个货件的发货材料，确认继续？`)) return;
  el.batchExportMaterialsBtn.disabled = true;
  const oldText = el.batchExportMaterialsBtn.textContent;
  el.batchExportMaterialsBtn.textContent = "导出中";
  showBusy(`正在批量导出 ${shipments.length} 个货件的发货材料...`);
  try {
    const response = await fetch("/api/materials/export", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ shipments: materialExportShipments(shipments) }),
    });
    const initial = await response.json();
    if (!response.ok) throw new Error(initial.error || "批量导出失败");
    if (initial.async) log(`批量发货材料已进入后台导出队列`);
    const data = await waitAsyncJob(initial, "批量导出发货材料");
    const folders = (data.folders || []).map((item) => item.folder).filter(Boolean);
    for (const folderResult of data.folders || []) {
      const target = state.createdShipments.find((item) => (
        String(item.inboundId || "") === String(folderResult.inboundId || "")
        && String(item.store || "").toLowerCase() === String(folderResult.store || "").toLowerCase()
      ));
      if (target && folderResult.folder) {
        target.materialFolder = folderResult.folder;
        target.materialZip = folderResult.zipFile || "";
      }
    }
    saveProgress();
    renderGeneratedShipments();
    const zipFiles = (data.folders || [])
      .map((item) => item.zipFile)
      .filter(Boolean)
      .map((file) => ({ type: "shipment_materials_zip", file }));
    if (zipFiles.length) await downloadOutputFiles(zipFiles, "shipment_materials_zip");
    log(`批量发货材料已导出：\n${folders.join("\n")}`);
    alert(`批量发货材料已生成，并已下载 ZIP：\n${folders.join("\n")}`);
  } finally {
    hideBusy();
    el.batchExportMaterialsBtn.disabled = false;
    el.batchExportMaterialsBtn.textContent = oldText;
  }
}

function renderGeneratedShipments() {
  if (!el.generatedShipments) return;
  if (!state.createdShipments.length) {
    el.generatedShipments.innerHTML = `<div class="empty generated-empty">暂无已生成货件</div>`;
    return;
  }
  el.generatedShipments.innerHTML = state.createdShipments.map((item, index) => {
    const trace = item.traceability || {};
    const skuFiles = generatedLabelItems(item).length;
    const boxFiles = (item.files || []).filter((file) => file.type === "volume_label_pdf").length;
    const completed = item.status === "completed";
    const splitText = item.splitTotal > 1 ? ` · 第 ${item.splitIndex || index + 1}/${item.splitTotal} 票` : "";
    const backendLink = `https://global-selling.mercadolibre.com/shipping/inbounds/${encodeURIComponent(item.inboundId || "")}/hub-v2`;
    return `
      <article class="generated-card" data-index="${index}">
        <header>
          <div>
            <strong>${escapeHtml(item.shipmentName || "-")}</strong>
            <span>Inbound ${escapeHtml(item.inboundId || "-")} · Plan ${escapeHtml(item.planId || "-")}${splitText} · ${completed ? "已完成" : "预生成"}</span>
          </div>
          <button type="button" class="link-copy-btn" data-action="copyBackendLink" data-copy="${escapeAttr(backendLink)}" ${item.inboundId ? "" : "disabled"}>复制后台链接</button>
        </header>
        <div class="generated-line">
          <label class="account-field">账号<input value="${escapeAttr(item.storeLabel || item.store)}" disabled /></label>
          <label class="short-field">数量<input value="${escapeAttr(item.totalQty)}" disabled /></label>
          <label class="short-field">箱数<input value="${escapeAttr(item.boxes)}" disabled /></label>
          <label class="date-field">到港日期<select data-action="generatedDate" data-kind="arrival" data-index="${index}">${renderDateOptions(trace.arrival_date_from, "arrival")}</select></label>
          <label class="date-field">送仓日期<select data-action="generatedDate" data-kind="warehouse" data-index="${index}">${renderDateOptions(trace.arrival_date_to, "warehouse")}</select></label>
          <label class="date-field">预计上架时间<input type="date" data-action="generatedDate" data-kind="listing" data-index="${index}" value="${escapeAttr(shipmentListingDate(item))}" /></label>
          <div class="generated-actions">
            <button type="button" data-action="downloadGenerated" data-file-type="product_label" data-index="${index}" ${skuFiles ? "" : "disabled"}>下载SKU标签（${skuFiles}）</button>
            <button type="button" data-action="downloadGenerated" data-file-type="volume_label_pdf" data-index="${index}" ${boxFiles ? "" : "disabled"}>下载箱标PDF（${boxFiles}）</button>
            <button type="button" class="finish-action" data-action="completeGenerated" data-index="${index}" ${completed ? "disabled" : ""}>完成全部货件创建</button>
            <button type="button" data-action="exportMaterials" data-index="${index}" ${item.inboundId ? "" : "disabled"}>导出发货材料</button>
            <button type="button" data-action="openMaterialsFolder" data-index="${index}" ${item.materialFolder ? "" : "disabled"}>打开目录</button>
          </div>
        </div>
      </article>
    `;
  }).join("");
}
function statusText(status) {
  const map = {
    working: "准备中",
    confirmed: "待接收",
    cancelled: "已取消",
    closed_ok: "已完成",
    processed_with_problems: "有差异",
    received: "已接收",
    close_in_progress: "完成中",
    deleted: "已删除",
    expired: "已过期",
    refused: "已拒收",
  };
  const key = String(status?.id || status || "").toLowerCase();
  return map[key] || status?.name || status?.description || key || "-";
}
function isClosedManagedStatus(status) {
  const key = clean(status?.id || status?.code || status).toLowerCase();
  return key === "closed_ok" || key.startsWith("closed_") || /completed|finished|done|cancelled|canceled|expired|已完成|完结|已过期|已取消|closed/.test(key);
}

function pickInboundValue(item, names) {
  for (const name of names) {
    const value = name.split(".").reduce((obj, key) => (obj && obj[key] != null ? obj[key] : undefined), item);
    if (value != null && value !== "") return value;
  }
  return "";
}

function renderManageStoreOptions() {
  if (!el.manageStore) return;
  const current = el.manageStore.value;
  el.manageStore.innerHTML = state.accounts.map((account) => (
    `<option value="${escapeAttr(account.code)}">${escapeHtml(account.store || account.code)}</option>`
  )).join("");
  if (current && state.accounts.some((account) => account.code === current)) el.manageStore.value = current;
}

function firstValue(obj, names) {
  if (!obj) return "";
  for (const name of names) {
    const value = name.split(".").reduce((current, key) => (
      current && current[key] != null ? current[key] : undefined
    ), obj);
    if (value != null && value !== "") return value;
  }
  return "";
}

function collectDetailArrays(value, arrays = []) {
  if (!value || typeof value !== "object") return arrays;
  if (Array.isArray(value)) {
    if (value.some((item) => item && typeof item === "object")) arrays.push(value);
    value.forEach((item) => collectDetailArrays(item, arrays));
    return arrays;
  }
  Object.values(value).forEach((item) => collectDetailArrays(item, arrays));
  return arrays;
}

function detailItemScore(item) {
  if (!item || typeof item !== "object") return 0;
  const stepId = clean(item.id).toLowerCase();
  if (["units", "traceability", "identifiers", "volumes", "appointment", "shipping_documents"].includes(stepId)) return 0;
  let score = 0;
  if (firstValue(item, ["user_product_id", "inventory_id", "mlcode", "ml_code", "mlCode", "product_id", "product.id", "inventory.id"])) score += 3;
  if (firstValue(item, ["seller_sku", "sku", "msku", "sellerSku"])) score += 2;
  if (firstValue(item, ["quantity", "units", "declared_quantity", "declared_units", "selected_quantity"])) score += 2;
  if (firstValue(item, ["title", "name", "product_name", "item.title"])) score += 1;
  return score;
}

function normalizePackageSize(rawSize) {
  const text = clean(rawSize).toLowerCase();
  if (!text) return "";
  if (/extra|xl|xlarge|large_to_extra|heavy|超大/.test(text) || text.includes("瓒呭ぇ")) return "超大件";
  if (/large|big|大件/.test(text) || text.includes("澶")) return "大件";
  if (/medium|med|中件/.test(text) || text.includes("涓")) return "中件";
  if (/small|sm|小件/.test(text) || text.includes("灏")) return "小件";
  return rawSize;
}

function normalizeManagedDetailItem(item) {
  const mlcode = firstValue(item, [
    "user_product_id", "inventory_id", "mlcode", "ml_code", "mlCode", "product_id",
    "product.id", "inventory.id",
  ]);
  const listingId = firstValue(item, [
    "listing_id", "listingId", "item_id", "itemId", "identifiers.itemId",
    "item.id", "product.item_id", "inventory.item_id",
  ]);
  const sku = firstValue(item, [
    "seller_sku", "sku", "msku", "sellerSku", "seller_custom_field", "product.sku",
    "inventory.sku", "item.seller_sku",
  ]);
  const quantity = firstValue(item, [
    "quantity", "units", "declared_quantity", "declared_units", "selected_quantity",
    "amount", "qty", "inventory.quantity",
  ]);
  const title = firstValue(item, [
    "title", "name", "product_name", "item.title", "product.title", "inventory.title",
  ]);
  const dimensions = firstValue(item, [
    "dimensions", "package.dimensions", "dimensions_label", "volume.dimensions",
  ]);
  const weight = firstValue(item, ["weight", "package.weight", "gross_weight"]);
  const size = normalizePackageSize(firstValue(item, [
    "size", "package.size", "logistic_size", "logistic_type", "category", "tag",
  ]));
  return {
    mlcode: clean(mlcode),
    listingId: clean(listingId),
    sku: clean(sku),
    quantity: quantity || "",
    title: clean(title),
    size,
    dimensions: clean(dimensions),
    weight: clean(weight),
  };
}

function normalizeManagedDetails(detail) {
  const arrays = collectDetailArrays(detail);
  let best = [];
  let bestScore = 0;
  for (const array of arrays) {
    const normalized = array
      .filter((item) => item && typeof item === "object")
      .map((item) => ({ item, score: detailItemScore(item) }))
      .filter((entry) => entry.score >= 3);
    const score = normalized.reduce((sum, entry) => sum + entry.score, 0);
    if (normalized.length && score > bestScore) {
      bestScore = score;
      best = normalized.map((entry) => normalizeManagedDetailItem(entry.item));
    }
  }
  const seen = new Set();
  return best.filter((item) => {
    const key = `${item.mlcode}|${item.sku}|${item.quantity}`;
    if ((!item.mlcode && !item.sku) || seen.has(key)) return false;
    seen.add(key);
    return true;
  });
}

function managedDetailBoxCount(detail) {
  if (number(detail?.boxes)) return number(detail.boxes);
  const steps = Array.isArray(detail?.steps) ? detail.steps : [];
  const volumesStep = steps.find((step) => clean(step?.id).toLowerCase() === "volumes");
  const quantities = volumesStep?.volumes_quantities || {};
  return ["package", "multi_sku", "mono_sku"].reduce((sum, key) => sum + number(quantities[key]), 0);
}

function updateManagedRowBoxes(row, boxes) {
  const value = number(boxes);
  if (!row || !value) return;
  row.boxes = value;
  if (!row.raw || typeof row.raw !== "object") row.raw = {};
  row.raw.boxes = value;
  row.raw.volumes = value;
  row.raw.declared_volumes_quantity = value;
}

function localRowByStoreSku(store, sku) {
  const targetSku = clean(sku);
  if (!targetSku) return null;
  return state.rows.find((row) => row.store === store && clean(row["SKU"]) === targetSku) || null;
}

function managedShipmentForMaterials(row) {
  const raw = row?.raw || {};
  const inboundId = pickInboundValue(raw, ["id", "inbound_id", "inboundId", "shipment_id"]);
  const shipmentName = pickInboundValue(raw, ["name", "title", "inbound_name", "shipment_name"]) || `#${inboundId || ""}`;
  const planId = pickInboundValue(raw, ["plan_id", "planId", "inbound_plan_id", "shipment_plan_id"]);
  const totalQty = pickInboundValue(raw, ["units_count", "declared_units", "declared", "units.declared", "quantity", "total_units"]);
  const boxes = row.boxes || pickInboundValue(raw, ["declared_volumes_quantity", "volumes", "boxes", "volume_quantity"]);
  const labelItems = (row.detailsItems || []).map((item) => {
    const localRow = localRowByStoreSku(row.store, item.sku);
    const detailName = mercadoProductChineseName(item.sku);
    const candidate = localRow ? selectedCandidate(localRow) : null;
    const listing = (candidate?.listings || []).find((entry) => clean(entry.listingNumber) === clean(item.listingId)) || candidate?.listings?.[0];
    return {
      mlcode: item.mlcode,
      sku: item.sku,
      listingId: item.listingId || listing?.listingNumber || "",
      title: item.title || listing?.title || localRow?.["产品名称"] || item.sku,
      titleCn: detailName || localRow?.["产品名称"] || "",
      quantity: number(item.quantity),
      boxes: number(item.boxes),
      packQty: mercadoProductPackQty(item.sku),
      salesPrice: mercadoProductSalesPrice(item.sku),
      size: item.size || candidate?.package?.size || "",
      dimensions: item.dimensions || candidate?.package?.dimensions || "",
      weight: item.weight || candidate?.package?.weight || "",
    };
  }).filter((item) => item.mlcode && item.sku);
  return {
    store: row.store,
    storeLabel: row.storeLabel || storeLabelFromCode(row.store),
    shipmentName,
    inboundId,
    planId,
    totalQty: number(totalQty) || labelItems.reduce((sum, item) => sum + number(item.quantity), 0),
    boxes: number(boxes),
    traceability: row.detailRaw || {},
    files: row.files || [],
    items: labelItems.map((item) => ({ user_product_id: item.mlcode, quantity: item.quantity, sku: item.sku })),
    labelItems,
  };
}

function renderManagedDetail(row, index) {
  if (row.detailsLoading) {
    return `<div class="managed-detail-state">正在抓取货件明细...</div>`;
  }
  if (row.detailsError) {
    return `<div class="managed-detail-state error">明细获取失败：${escapeHtml(row.detailsError)}</div>`;
  }
  const items = row.detailsItems || [];
  if (!items.length) {
    return `<div class="managed-detail-state">暂无可展示的 SKU 明细</div>`;
  }
  return `
    <div class="managed-detail-head">
      <strong>货件明细</strong>
      <button type="button" data-action="downloadManagedDetailSku" data-index="${index}">下载SKU标签（${items.length}）</button>
    </div>
    <table class="managed-detail-table">
      <thead>
        <tr>
          <th>SKU</th>
          <th>ML code</th>
          <th>发货数量</th>
          <th>大小件</th>
          <th>产品名称</th>
        </tr>
      </thead>
      <tbody>
        ${items.map((item) => `
          <tr>
            <td>${escapeHtml(item.sku || "-")}</td>
            <td>${escapeHtml(item.mlcode || "-")}</td>
            <td>${escapeHtml(item.quantity || "-")}</td>
            <td><span class="pill ${sizeClass(item.size)}">${escapeHtml(item.size || "-")}</span></td>
            <td>
              ${escapeHtml(item.title || "-")}
              ${(item.dimensions || item.weight) ? `<span class="muted-line">${escapeHtml([item.dimensions, item.weight].filter(Boolean).join(" / "))}</span>` : ""}
            </td>
          </tr>
        `).join("")}
      </tbody>
    </table>
  `;
}

function renderManagedShipments() {
  if (!el.managedTbody) return;
  if (!state.managedShipments.length) {
    el.managedTbody.innerHTML = `<tr><td colspan="7" class="empty-cell">暂无货件，点击“同步货件”获取后台列表</td></tr>`;
    return;
  }
  el.managedTbody.innerHTML = state.managedShipments.map((row, index) => {
    const item = row.raw || {};
    const id = pickInboundValue(item, ["id", "inbound_id", "inboundId", "shipment_id"]);
    const name = pickInboundValue(item, ["name", "title", "inbound_name", "shipment_name"]) || `#${id || "-"}`;
    const status = item.status || item.inbound_status || "";
    const closed = isClosedManagedStatus(status);
    const declared = pickInboundValue(item, ["units_count", "declared_units", "declared", "units.declared", "quantity", "total_units"]);
    const suitable = pickInboundValue(item, ["products_count", "suitable_units", "units.suitable", "received_units"]);
    const boxes = row.boxes || pickInboundValue(item, ["declared_volumes_quantity", "volumes", "boxes", "volume_quantity"]);
    const appointment = pickInboundValue(item, ["appointment.date", "appointment_date", "appointment.date_from", "due_date", "expiration_date"]);
    const link = row.link || (id ? `https://global-selling.mercadolibre.com/shipping/inbounds/${encodeURIComponent(id)}/hub-v2` : "");
    const localShipment = createdShipmentByInbound(id, row.store);
    const skuCount = localShipment ? generatedLabelItems(localShipment).length : 0;
    const boxCount = localShipment ? (localShipment.files || []).filter((file) => file.type === "volume_label_pdf").length : 0;
    const detailCount = row.detailsItems?.length || 0;
    const detailButtonText = row.expanded ? "折叠" : (detailCount ? "查看明细" : "同步货件明细");
    const rows = `
      <tr>
        <td>${escapeHtml(row.storeLabel || row.store)}</td>
        <td>
          <strong>${escapeHtml(name)}</strong>
          <span class="muted-line">Inbound ${escapeHtml(id || "-")}</span>
        </td>
        <td><span class="pill">${escapeHtml(statusText(status))}</span></td>
        <td>${escapeHtml(declared || "-")}${suitable ? `<span class="muted-line">SKU ${escapeHtml(suitable)}</span>` : ""}</td>
        <td>${escapeHtml(boxes || "-")}</td>
        <td>${escapeHtml(formatDateOnly(appointment))}</td>
        <td class="manage-actions-cell">
          <div class="manage-row-actions">
            ${closed ? "" : `<button type="button" data-action="toggleManagedDetails" data-index="${index}">${detailButtonText}${detailCount ? `(${detailCount})` : ""}</button>`}
            <button type="button" data-action="downloadManagedSku" data-index="${index}">SKU标签${skuCount ? `(${skuCount})` : ""}</button>
            <button type="button" data-action="downloadManagedBoxes" data-index="${index}">外箱标${boxCount ? `(${boxCount})` : ""}</button>
            <button type="button" data-action="exportManagedMaterials" data-index="${index}">发货材料</button>
            <button type="button" data-action="copyManagedLink" data-copy="${escapeAttr(link)}" ${link ? "" : "disabled"}>后台链接</button>
            <button type="button" data-action="copyManaged" data-copy="${escapeAttr(id || "")}">${COPY_ICON}</button>
            ${closed ? "" : `<button type="button" class="danger-light" data-action="cancelManagedInbound" data-index="${index}">取消</button>`}
          </div>
        </td>
      </tr>
    `;
    if (!row.expanded) return rows;
    return `${rows}
      <tr class="managed-detail-row">
        <td colspan="7">${renderManagedDetail(row, index)}</td>
      </tr>`;
  }).join("");
}

async function loadManagedDetails(row, index) {
  const raw = row?.raw || {};
  const inboundId = pickInboundValue(raw, ["id", "inbound_id", "inboundId", "shipment_id"]);
  if (!inboundId) throw new Error("缺少 inboundId");
  row.detailsLoading = true;
  row.detailsError = "";
  renderManagedShipments();
  try {
    const params = new URLSearchParams({ store: row.store, id: inboundId });
    const response = await fetch(`/api/manage/inbound-details?${params.toString()}`);
    const data = await response.json();
    if (!response.ok) throw new Error(data.error || "明细获取失败");
    row.detailRaw = data.detail;
    row.detailsItems = normalizeManagedDetails(data.detail);
    updateManagedRowBoxes(row, data.boxes || data.detail?.boxes || managedDetailBoxCount(data.detail));
    if (!row.detailsItems.length) {
      const raw = row.raw || {};
      const inboundId = pickInboundValue(raw, ["id", "inbound_id", "inboundId", "shipment_id"]);
      const localShipment = createdShipmentByInbound(inboundId, row.store);
      if (localShipment) {
        row.detailsItems = localShipmentDetailItems(localShipment);
      }
    }
    if (!row.detailsItems.length) row.detailsError = "后台返回了明细，但未识别到 SKU 商品行";
  } catch (error) {
    row.detailsError = error.message;
  } finally {
    row.detailsLoading = false;
    renderManagedShipments();
  }
}

async function downloadManagedDetailSku(row) {
  const items = row.detailsItems || [];
  if (!items.length) {
    alert("请先展开并成功获取该货件明细");
    return;
  }
  for (const item of items) {
    if (!item.mlcode || !item.sku) continue;
    const blob = buildLabelPdf({ mlcode: item.mlcode, sku: item.sku, title: item.title || item.sku, storeLabel: row.storeLabel || storeLabelFromCode(row.store), titleCn: item.titleCn || mercadoProductChineseName(item.sku) });
    const fileName = `${safeFileName(row.storeLabel || row.store)}-${safeFileName(item.mlcode)}-${safeFileName(item.sku)}.PDF`;
    downloadBlob(blob, fileName);
    await new Promise((resolve) => setTimeout(resolve, 250));
  }
  log(`已生成 ${items.length} 个货件明细 SKU 标签 PDF`);
}

async function exportManagedMaterials(row, index, button) {
  if (!row) return;
  const raw = row.raw || {};
  const inboundId = pickInboundValue(raw, ["id", "inbound_id", "inboundId", "shipment_id"]);
  if (!inboundId) {
    alert("这个货件缺少 inboundId，无法导出发货材料");
    return;
  }
  const previous = button?.textContent || "";
  if (button) {
    button.disabled = true;
    button.textContent = "导出中";
  }
  showBusy(`正在导出 ${row.storeLabel || row.store} inbound ${inboundId} 的发货材料...`);
  try {
    if (!row.detailsItems?.length) {
      await loadManagedDetails(row, index);
    }
    if (!row.detailsItems?.length) {
      throw new Error(row.detailsError || "未能读取货件内 SKU 明细，请先点击“同步货件明细”确认能看到明细");
    }
    const shipment = managedShipmentForMaterials(row);
    if (!shipment.labelItems.length) throw new Error("货件明细里没有可用于生成 SKU 标签的 MLCODE/SKU");
    const response = await fetch("/api/materials/export", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ shipments: [shipment] }),
    });
    const initial = await response.json();
    if (!response.ok || initial.ok === false) throw new Error(initial.error || initial.message || "导出发货材料失败");
    if (initial.async) log(`${row.storeLabel || row.store} inbound ${inboundId} 发货材料已进入后台导出队列`);
    const data = await waitAsyncJob(initial, "导出发货材料");
    const result = data.folders?.[0] || {};
    row.materialFolder = result.folder || "";
    row.materialZip = result.zipFile || "";
    updateManagedRowBoxes(row, result.boxes || shipment.boxes);
    renderManagedShipments();
    if (row.materialZip) {
      await downloadOutputFiles([{ type: "shipment_materials_zip", file: row.materialZip }], "shipment_materials_zip");
    }
    log(`${row.storeLabel || row.store} inbound ${inboundId} 发货材料已导出：${row.materialFolder || "-"}`);
    alert(`发货材料已生成，并已下载 ZIP：\n${row.materialFolder || ""}`);
  } catch (error) {
    alert(`导出发货材料失败：${error.message}`);
    log(`导出发货材料失败：${error.message}`);
  } finally {
    hideBusy();
    if (button) {
      button.disabled = false;
      button.textContent = previous;
    }
  }
}

async function loadManagedShipments() {
  if (!el.manageStore) return;
  const store = el.manageStore.value || state.accounts[0]?.code || "ms";
  if (!store) {
    log("请先在授权页配置店铺");
    return;
  }
  el.manageRefreshBtn.disabled = true;
  showBusy(`正在同步 ${storeLabelFromCode(store)} 货件列表...`);
  try {
    const params = new URLSearchParams({
      store,
      query: el.manageQuery?.value || "",
      status: el.manageStatus?.value || "",
      limit: "100",
    });
    const response = await fetch(`/api/manage/inbounds?${params.toString()}`);
    const data = await response.json();
    if (!response.ok) throw new Error(data.error || "同步货件失败");
    state.managedShipments = (data.results || [])
      .filter((item) => !isClosedManagedStatus(item.status || item.inbound_status || ""))
      .map((item) => ({
        store: data.store,
        storeLabel: data.storeLabel,
        raw: item,
        boxes: number(pickInboundValue(item, ["declared_volumes_quantity", "volumes", "boxes", "volume_quantity"])),
        link: item.id || item.inbound_id ? `https://global-selling.mercadolibre.com/shipping/inbounds/${encodeURIComponent(item.id || item.inbound_id)}/hub-v2` : "",
      }));
    if (el.manageSummary) {
      const total = data.paging?.total || state.managedShipments.length;
      el.manageSummary.textContent = `已同步 ${state.managedShipments.length} / ${total} 个货件；可按货件 ID 或名称搜索。`;
    }
    renderManagedShipments();
    log(`${data.storeLabel || store} 已同步 ${state.managedShipments.length} 个货件`);
  } catch (error) {
    log(`同步货件失败：${error.message}`);
  } finally {
    hideBusy();
    el.manageRefreshBtn.disabled = false;
  }
}

function getProcessStatus(process) {
  const data = process?.process || process || {};
  const status = String(data.status || data.state || data.process_status || data.result || "").toLowerCase();
  if (["done", "success", "finished", "completed"].some((word) => status.includes(word))) return "success";
  if (["fail", "error", "rejected", "cancel"].some((word) => status.includes(word))) return "failed";
  return "pending";
}

function getInboundLink(process) {
  const data = process?.process || process || {};
  return data.links?.self || data.link || data.url || data.self || "";
}

function getInboundId(process) {
  const data = process?.process || process || {};
  return data.inbound_id || data.inboundId || data.id || data.data?.inbound_id || "";
}

function formatInboundError(errorText) {
  const text = String(errorText || "");
  if (!text) return "创建失败，后台没有返回具体原因";
  try {
    const jsonStart = text.indexOf("{");
    const parsed = JSON.parse(jsonStart >= 0 ? text.slice(jsonStart) : text);
    const title = parsed.title || parsed.message || parsed.validationTypeAlert || parsed.error || "";
    const subTitle = parsed.subTitle || parsed.description || "";
    if (parsed.validationTypeAlert === "STAR_PRODUCTS") {
      return `后台要求确认旗舰商品建议：${title || "需要确认是否加入旗舰商品"}${subTitle ? `。${subTitle}` : ""}`;
    }
    if (title || subTitle) return [title, subTitle].filter(Boolean).join("。");
  } catch {}
  if (text.includes("STAR_PRODUCTS") || text.includes("flagship products")) {
    return "后台要求确认旗舰商品建议，请检查该货件是否触发了 Mercado 的旗舰商品补货提示。";
  }
  if (text.includes("后台要求人工确认")) return text;
  return text.length > 500 ? `${text.slice(0, 500)}...` : text;
}
async function pollInboundProcess(group, processId, maxAttempts = 36) {
  const key = shipmentKey(group);
  for (let attempt = 1; attempt <= maxAttempts; attempt++) {
    await new Promise((resolve) => setTimeout(resolve, 5000));
    const response = await fetch(`/api/inbound-process?store=${encodeURIComponent(group.store)}&process_id=${encodeURIComponent(processId)}`);
    const data = await response.json();
    if (!response.ok) throw new Error(data.error || "查询创建进度失败");
    const status = getProcessStatus(data.process);
    state.inboundProcesses[key] = { status, processId, data };
    saveProgress();
    if (status === "success") {
      const inboundId = getInboundId(data.process);
      const link = getInboundLink(data.process);
      log(`货件 ${group.shipmentName} 创建成功：inbound_id=${inboundId || "-"}${link ? `，后台链接：${link}` : ""}`);
      return data;
    }
    if (status === "failed") {
      log(`货件 ${group.shipmentName} 创建失败：${JSON.stringify(data.process, null, 2)}`);
      return data;
    }
    log(`货件 ${group.shipmentName} 创建中：process_id=${processId}，第 ${attempt} 次查询`);
  }
  log(`货件 ${group.shipmentName} 仍在处理中：process_id=${processId}，请稍后再查`);
  return null;
}

function exportTable() {
  const headers = [...REQUIRED_COLUMNS, "店铺", "货件名称", "ML code", "库存数", "Listing IDs", "商品形态", "尺寸", "重量", "状态"];
  const rows = state.rows.map((row) => {
    const candidate = selectedCandidate(row) || {};
    const pkg = candidate.package || {};
    return [
      ...REQUIRED_COLUMNS.map((key) => row[key]),
      row.store,
      row.shipmentName,
      candidate.mlcode || "",
      candidate.available ?? "",
      (candidate.listings || []).map((item) => `${item.listingNumber}:${item.sales30 ?? ""}:${item.status || ""}`).join("; "),
      pkg.size || "",
      pkg.dimensions || "",
      pkg.weight || "",
      candidate.status || "",
    ];
  });
  const csv = [headers, ...rows].map((line) => line.map(csvCell).join(",")).join("\r\n");
  const blob = new Blob(["\ufeff", csv], { type: "text/csv;charset=utf-8" });
  const a = document.createElement("a");
  a.href = URL.createObjectURL(blob);
  a.download = `ML货件创建表-${new Date().toISOString().slice(0, 10)}.csv`;
  a.click();
  URL.revokeObjectURL(a.href);
  log("已导出新表格");
}

function csvCell(value) {
  const text = String(value ?? "");
  return `"${text.replace(/"/g, '""')}"`;
}

function safeFileName(value) {
  return String(value || "")
    .replace(/[\\/:*?"<>|]/g, "-")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, 160);
}

function downloadBlob(blob, fileName) {
  const a = document.createElement("a");
  a.href = URL.createObjectURL(blob);
  a.download = fileName;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 1000);
}

function code128BPatterns(text) {
  const patterns = [
    "212222","222122","222221","121223","121322","131222","122213","122312","132212","221213",
    "221312","231212","112232","122132","122231","113222","123122","123221","223211","221132",
    "221231","213212","223112","312131","311222","321122","321221","312212","322112","322211",
    "212123","212321","232121","111323","131123","131321","112313","132113","132311","211313",
    "231113","231311","112133","112331","132131","113123","113321","133121","313121","211331",
    "231131","213113","213311","213131","311123","311321","331121","312113","312311","332111",
    "314111","221411","431111","111224","111422","121124","121421","141122","141221","112214",
    "112412","122114","122411","142112","142211","241211","221114","413111","241112","134111",
    "111242","121142","121241","114212","124112","124211","411212","421112","421211","212141",
    "214121","412121","111143","111341","131141","114113","114311","411113","411311","113141",
    "114131","311141","411131","211412","211214","211232","2331112"
  ];
  const codes = [104];
  for (const char of text) {
    const code = char.charCodeAt(0);
    if (code < 32 || code > 126) throw new Error(`条码只支持 ASCII：${char}`);
    codes.push(code - 32);
  }
  let checksum = codes[0];
  for (let i = 1; i < codes.length; i++) checksum += codes[i] * i;
  codes.push(checksum % 103, 106);
  return codes.map((code) => patterns[code]);
}

function pdfEscape(value) {
  return String(value ?? "")
    .replace(/[^\x20-\x7E]/g, "")
    .replace(/\\/g, "\\\\")
    .replace(/\(/g, "\\(")
    .replace(/\)/g, "\\)");
}

function wrapAsciiText(text, maxChars, maxLines) {
  const words = String(text || "").replace(/[^\x20-\x7E]/g, "").split(/\s+/).filter(Boolean);
  const lines = [];
  let line = "";
  for (const word of words) {
    if ((line ? `${line} ${word}` : word).length <= maxChars) {
      line = line ? `${line} ${word}` : word;
    } else {
      if (line) lines.push(line);
      line = word.slice(0, maxChars);
    }
    if (lines.length >= maxLines) break;
  }
  if (line && lines.length < maxLines) lines.push(line);
  return lines;
}

function pdfText(text, x, y, size = 9, font = "F1") {
  return `BT /${font} ${size} Tf ${x.toFixed(2)} ${y.toFixed(2)} Td (${pdfEscape(text)}) Tj ET\n`;
}

function textWidthEstimate(text, size) {
  return String(text || "").replace(/[^\x20-\x7E]/g, "").length * size * 0.55;
}

function fitPdfTextSize(text, maxWidth, preferred, minimum) {
  const width = textWidthEstimate(text, preferred);
  if (width <= maxWidth) return preferred;
  return Math.max(minimum, preferred * maxWidth / Math.max(width, 1));
}

function centeredPdfText(text, y, size, font = "F1", pageWidth = 60 / 25.4 * 72) {
  return pdfText(text, (pageWidth - textWidthEstimate(text, size)) / 2, y, size, font);
}

function skuLabelFooter(storeLabel, titleCn) {
  const store = clean(storeLabel);
  const name = clean(titleCn);
  return [store, name].filter(Boolean).join("-");
}

function fitCanvasFont(ctx, text, maxWidth, preferred, minimum) {
  let size = preferred;
  while (size > minimum) {
    ctx.font = `${size}px Arial, "Microsoft YaHei", sans-serif`;
    if (ctx.measureText(text).width <= maxWidth) return size;
    size -= 1;
  }
  return minimum;
}

function drawCanvasTextFit(ctx, text, x, y, maxWidth, preferred, minimum, weight = "400") {
  const size = fitCanvasFont(ctx, text, maxWidth, preferred, minimum);
  ctx.font = `${weight} ${size}px Arial, "Microsoft YaHei", sans-serif`;
  ctx.fillText(text, x, y);
}

function drawCanvasWrapped(ctx, text, x, y, maxWidth, lineHeight, maxLines, size) {
  const words = String(text || "").replace(/[^\x20-\x7E]/g, "").split(/\s+/).filter(Boolean);
  const lines = [];
  let line = "";
  ctx.font = `${size}px Arial, sans-serif`;
  for (const word of words) {
    const candidate = line ? `${line} ${word}` : word;
    if (ctx.measureText(candidate).width <= maxWidth) {
      line = candidate;
    } else {
      if (line) lines.push(line);
      line = word;
    }
    if (lines.length >= maxLines) break;
  }
  if (line && lines.length < maxLines) lines.push(line);
  lines.forEach((entry, index) => {
    drawCanvasTextFit(ctx, entry, x, y + index * lineHeight, maxWidth, size, 13);
  });
}

function wrapCanvasTextByWidth(ctx, text, maxWidth, maxLines, size) {
  const chars = Array.from(clean(text));
  if (!chars.length) return [];
  const lines = [];
  let line = "";
  ctx.font = `${size}px Arial, "Microsoft YaHei", sans-serif`;
  for (const char of chars) {
    const candidate = line + char;
    if (ctx.measureText(candidate).width <= maxWidth || !line) {
      line = candidate;
    } else {
      lines.push(line);
      line = char;
    }
  }
  if (line) lines.push(line);
  if (lines.length <= maxLines) return lines;
  while (lines.length > maxLines) {
    const tail = lines.pop();
    lines[lines.length - 1] += tail;
  }
  return lines;
}

function drawCanvasFooter(ctx, text, x, y, maxWidth) {
  if (!clean(text)) return;
  for (let size = 28; size >= 14; size -= 1) {
    const lines = wrapCanvasTextByWidth(ctx, text, maxWidth, 2, size);
    ctx.font = `400 ${size}px Arial, "Microsoft YaHei", sans-serif`;
    if (lines.every((line) => ctx.measureText(line).width <= maxWidth)) {
      lines.forEach((line, index) => ctx.fillText(line, x, y + index * (size + 3)));
      return;
    }
  }
  ctx.font = `400 14px Arial, "Microsoft YaHei", sans-serif`;
  wrapCanvasTextByWidth(ctx, text, maxWidth, 2, 14).forEach((line, index) => ctx.fillText(line, x, y + index * 17));
}

function jpegDataUrlBytes(dataUrl) {
  const base64 = dataUrl.split(",")[1] || "";
  const binary = atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

function buildPdfFromJpegBytes(jpgBytes, pixelWidth, pixelHeight) {
  const width = 60 / 25.4 * 72;
  const height = 40 / 25.4 * 72;
  const content = `q ${width.toFixed(2)} 0 0 ${height.toFixed(2)} 0 0 cm /Im0 Do Q`;
  const parts = [];
  const offsets = [];
  let position = 0;
  const addString = (value) => {
    parts.push(value);
    position += value.length;
  };
  const addBytes = (value) => {
    parts.push(value);
    position += value.byteLength;
  };
  const object = (body) => {
    offsets.push(position);
    addString(`${offsets.length} 0 obj\n${body}\nendobj\n`);
  };
  addString("%PDF-1.4\n");
  object("<< /Type /Catalog /Pages 2 0 R >>");
  object("<< /Type /Pages /Kids [3 0 R] /Count 1 >>");
  object(`<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${width.toFixed(2)} ${height.toFixed(2)}] /Resources << /XObject << /Im0 4 0 R >> >> /Contents 5 0 R >>`);
  offsets.push(position);
  addString(`4 0 obj\n<< /Type /XObject /Subtype /Image /Width ${pixelWidth} /Height ${pixelHeight} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${jpgBytes.byteLength} >>\nstream\n`);
  addBytes(jpgBytes);
  addString("\nendstream\nendobj\n");
  object(`<< /Length ${content.length} >>\nstream\n${content}\nendstream`);
  const xref = position;
  addString(`xref\n0 ${offsets.length + 1}\n0000000000 65535 f \n`);
  offsets.forEach((offset) => addString(`${String(offset).padStart(10, "0")} 00000 n \n`));
  addString(`trailer\n<< /Size ${offsets.length + 1} /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF`);
  return new Blob(parts, { type: "application/pdf" });
}

function buildLabelPdf({ mlcode, sku, title, storeLabel = "", titleCn = "" }) {
  const canvas = document.createElement("canvas");
  canvas.width = 720;
  canvas.height = 480;
  const ctx = canvas.getContext("2d");
  ctx.fillStyle = "#fff";
  ctx.fillRect(0, 0, canvas.width, canvas.height);
  ctx.strokeStyle = "#222";
  ctx.lineWidth = 3;
  ctx.strokeRect(4, 4, canvas.width - 8, canvas.height - 8);
  ctx.fillStyle = "#000";

  const pattern = code128BPatterns(mlcode);
  const moduleCount = pattern.reduce((sum, p) => sum + [...p].reduce((a, n) => a + Number(n), 0), 0);
  const barcodeWidth = canvas.width * 0.82;
  const moduleWidth = barcodeWidth / moduleCount;
  const barcodeHeight = 126;
  let x = (canvas.width - barcodeWidth) / 2;
  const y = 24;
  let black = true;
  for (const p of pattern) {
    for (const digit of p) {
      const w = Number(digit) * moduleWidth;
      if (black) ctx.fillRect(x, y, Math.max(1, w), barcodeHeight);
      x += w;
      black = !black;
    }
  }

  ctx.textBaseline = "alphabetic";
  ctx.textAlign = "center";
  const mlSize = fitCanvasFont(ctx, mlcode, canvas.width - 120, 50, 34);
  ctx.font = `700 ${mlSize}px Arial, sans-serif`;
  ctx.fillText(mlcode, canvas.width / 2, 210);
  ctx.textAlign = "left";
  drawCanvasWrapped(ctx, title, 52, 242, canvas.width - 104, 34, 2, 35);
  drawCanvasTextFit(ctx, `SKU: ${sku}`, 52, 334, canvas.width - 104, 36, 21);
  const footer = skuLabelFooter(storeLabel, titleCn);
  drawCanvasFooter(ctx, footer, 52, 382, canvas.width - 104);

  return buildPdfFromJpegBytes(jpegDataUrlBytes(canvas.toDataURL("image/jpeg", 0.92)), canvas.width, canvas.height);
}

function buildLabelPdfLegacy({ mlcode, sku, title }) {
  const width = 60 / 25.4 * 72;
  const height = 40 / 25.4 * 72;
  const commands = [];
  commands.push("0.75 w 0 0 0 RG 0 0 0 rg\n");
  commands.push(`0.75 0.75 ${(width - 1.5).toFixed(2)} ${(height - 1.5).toFixed(2)} re S\n`);

  const pattern = code128BPatterns(mlcode);
  const moduleCount = pattern.reduce((sum, p) => sum + [...p].reduce((a, n) => a + Number(n), 0), 0);
  const barcodeWidth = width * 0.82;
  const moduleWidth = barcodeWidth / moduleCount;
  const barcodeHeight = 34;
  let x = (width - barcodeWidth) / 2;
  const y = height - 38;
  let black = true;
  for (const p of pattern) {
    for (const digit of p) {
      const w = Number(digit) * moduleWidth;
      if (black) commands.push(`${x.toFixed(2)} ${y.toFixed(2)} ${w.toFixed(2)} ${barcodeHeight.toFixed(2)} re f\n`);
      x += w;
      black = !black;
    }
  }

  const mlSize = fitPdfTextSize(mlcode, width - 24, 20, 15);
  commands.push(centeredPdfText(mlcode, 54, mlSize, "F2", width));
  const titleLines = wrapAsciiText(title, 27, 2);
  const titleSize = titleLines.length > 1 ? 11 : 12.5;
  let textY = 35;
  for (const line of titleLines) {
    const fitted = fitPdfTextSize(line, width - 22, titleSize, 8.5);
    commands.push(pdfText(line, 11, textY, fitted, "F1"));
    textY -= 12;
  }
  const skuText = `SKU: ${sku}`;
  const skuSize = fitPdfTextSize(skuText, width - 22, 12.5, 9.5);
  commands.push(pdfText(skuText, 11, 9, skuSize, "F1"));

  const stream = commands.join("");
  const objects = [
    "<< /Type /Catalog /Pages 2 0 R >>",
    "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
    `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${width.toFixed(2)} ${height.toFixed(2)}] /Resources << /Font << /F1 5 0 R /F2 6 0 R >> >> /Contents 4 0 R >>`,
    `<< /Length ${stream.length} >>\nstream\n${stream}endstream`,
    "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
    "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>",
  ];
  let pdf = "%PDF-1.4\n";
  const offsets = [0];
  objects.forEach((obj, index) => {
    offsets.push(pdf.length);
    pdf += `${index + 1} 0 obj\n${obj}\nendobj\n`;
  });
  const xref = pdf.length;
  pdf += `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n`;
  for (let i = 1; i < offsets.length; i++) pdf += `${String(offsets[i]).padStart(10, "0")} 00000 n \n`;
  pdf += `trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF`;
  return new Blob([pdf], { type: "application/pdf" });
}

async function downloadSelectedLabels() {
  const rows = selectedRows();
  if (!rows.length) {
    log("请先勾选已匹配 ML code 的行");
    return;
  }
  for (const row of rows) {
    const candidate = selectedCandidate(row);
    const title = candidate.listings?.[0]?.title || row["产品名称"];
    const blob = buildLabelPdf({ mlcode: candidate.mlcode, sku: row["SKU"], title, storeLabel: row["站点"] || storeLabelFromCode(row.store), titleCn: row["产品名称"] || mercadoProductChineseName(row["SKU"]) });
    const fileName = `${safeFileName(row["站点"])}-${safeFileName(candidate.mlcode)}-${safeFileName(row["SKU"])}.PDF`;
    downloadBlob(blob, fileName);
    await new Promise((resolve) => setTimeout(resolve, 250));
  }
  log(`已生成 ${rows.length} 个 SKU 标签 PDF`);
}
async function createInbounds() {
  const groups = buildGroups(true);
  if (!groups.length) {
    log("没有可预生成的货件：请填写货件名称并同步到 ML code");
    return;
  }
  const summary = groups.map((group) => `${group.shipmentName}：${group.items.length} 个 ML code，${group.totalQty} 件`).join("\n");
  if (!confirm(`将通过已保存的 Mercado 后台 Cookie 预生成以下货件，并填写货代信息：\n${summary}\n\n确认提交？`)) return;
  el.createBtn.disabled = true;
  showBusy(`正在预生成 ${groups.length} 个货件，请稍等...`);
  try {
    const response = await fetch("/api/web-session/create-inbounds", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ groups: browserPayloadGroups(groups) }),
    });
    const data = await response.json();
    if (!response.ok) throw new Error(data.error || "创建失败");
    log(`预生成请求完成：${JSON.stringify(data.results, null, 2)}`);
    const failures = [];
    for (const item of data.results || []) {
      if (item.error) {
        const message = formatInboundError(item.error);
        failures.push(`货件 ${item.shipmentName || "-"}：${message}`);
        log(`货件 ${item.shipmentName} 预生成失败：${message}`);
        continue;
      }
      const result = item.result || {};
      if (result.warning) log(`货件 ${item.shipmentName} 提示：${result.warning}`);
      const group = groups.find((candidate) => candidate.shipmentName === item.shipmentName && candidate.store === result.store);
      const inboundResults = expandInboundResults(result);
      log(`货件 ${item.shipmentName} 预生成成功：plan=${result.planId || "-"}，后台生成 ${inboundResults.length} 个 inbound：${inboundResults.map((entry) => entry.inboundId || "-").join(", ")}。请到“创建货件”页完成后续步骤`);
      if (group) {
        inboundResults.forEach((entry) => addCreatedShipment(group, entry));
      }
    }
    if (failures.length) alert(`预生成货件未完成：\n\n${failures.join("\n\n")}`);
    if ((data.results || []).some((item) => !item.error)) switchTab("generated");
  } catch (error) {
    const message = formatInboundError(error.message);
    alert(`创建失败：${message}`);
    log(`创建失败：${message}`);
  } finally {
    hideBusy();
    updateSummary();
    el.createBtn.disabled = false;
  }
}
async function checkHealth() {
  try {
    const response = await fetch("/api/health");
    const data = await response.json();
    const dgyz = data.stores?.dgyz?.ok ? "DGYZ 已授权" : "DGYZ 未授权";
    const ms = data.stores?.ms?.ok ? "MS 已授权" : "MS 未授权";
    el.healthText.textContent = `${dgyz} · ${ms}`;
  } catch (error) {
    el.healthText.textContent = `授权检查失败：${error.message}`;
  }
}
async function loadAccounts() {
  const response = await fetch("/api/accounts");
  const accounts = await response.json();
  state.accounts = accounts;
  try { await loadWalmartAuth(); } catch (error) { state.walmartAuth = { configured: false, error: error.message }; }
  reconcileRowStores();
  renderManageStoreOptions();
  renderListingStoreOptions();
  renderAccounts();
}

async function loadWalmartAuth() {
  const response = await fetch("/api/walmart/auth");
  const data = await response.json();
  if (!response.ok) throw new Error(data.error || "读取沃尔玛授权失败");
  state.walmartAuth = data;
  return data;
}

function renderListingStoreOptions() {
  if (!el.listingStore && !el.mercadoListingStore) return;
  const current = el.listingStore?.value || "dgyz";
  const mercadoCurrent = el.mercadoListingStore?.value || current;
  const accounts = state.accounts.length ? state.accounts : [
    { code: "dgyz", store: "美客多-DGYZ" },
    { code: "ms", store: "美客多-MS" },
  ];
  const options = accounts.map((account) => (
    `<option value="${escapeAttr(account.code)}">${escapeHtml(account.store || account.code)}</option>`
  )).join("");
  if (el.listingStore) {
    el.listingStore.innerHTML = options;
    if (accounts.some((item) => item.code === current)) el.listingStore.value = current;
  }
  if (el.mercadoListingStore) {
    el.mercadoListingStore.innerHTML = options;
    if (accounts.some((item) => item.code === mercadoCurrent)) el.mercadoListingStore.value = mercadoCurrent;
  }
}

function renderAccounts() {
  if (!el.authGrid) return;
  el.authPlatformTabs?.querySelectorAll("[data-auth-platform]").forEach((button) => {
    button.classList.toggle("active", button.dataset.authPlatform === state.authPlatform);
  });
  el.authGrid.innerHTML = state.authPlatform === "walmart" ? renderWalmartAuthPanel() : renderMercadoAuthPanel();
}

function renderMercadoAuthPanel() {
  const selectedAccount = state.accounts.find((account) => account.code === state.selectedAuthAccount) || null;
  const rows = state.accounts.map((account) => {
    const authorized = account.status === "已授权" || account.status === "宸叉巿鏉";
    const selected = account.code === selectedAccount?.code;
    return `
      <tr class="${selected ? "selected-auth-row" : ""}" data-auth-account="${escapeAttr(account.code)}">
        <td>
          <strong>${escapeHtml(account.store || account.code)}</strong>
          <span class="muted-line">${escapeHtml(account.code || "-")}</span>
        </td>
        <td><span class="pill ${authorized ? "ok" : "warn"}">${escapeHtml(account.status || "未授权")}</span></td>
        <td>${escapeHtml(account.user_id || "-")}</td>
        <td>${escapeHtml(account.authorized_at || "-")}</td>
        <td>
          <strong>${escapeHtml(account.browser_status || "未绑定")}</strong>
          <span class="muted-line">${account.cookie_saved_at ? `Cookie ${escapeHtml(account.cookie_saved_at)}` : "未保存 Cookie"}</span>
        </td>
        <td class="auth-table-actions">
          <button type="button" data-action="selectAuthAccount" data-code="${escapeAttr(account.code)}">${selected ? "已展开" : "详情"}</button>
          <button type="button" data-action="authorize" data-code="${escapeAttr(account.code)}">授权链接</button>
          <button type="button" data-action="testCookie" data-code="${escapeAttr(account.code)}">检测</button>
          <button type="button" data-action="openCookieBrowser" data-code="${escapeAttr(account.code)}">浏览器</button>
          <button type="button" data-action="captureBrowserCookie" data-code="${escapeAttr(account.code)}">抓 Cookie</button>
        </td>
      </tr>`;
  }).join("");
  const detailPanel = selectedAccount ? `
    <article class="auth-card auth-inline-card selected-auth-card" data-code="${escapeAttr(selectedAccount.code)}">
      <header>
        <div>
          <h2>${escapeHtml(selectedAccount.store || selectedAccount.code)} 授权详情</h2>
          <span class="pill">仅显示当前选中店铺</span>
        </div>
      </header>
      <div class="auth-inline-grid">
        <label>店铺名<input data-field="store" value="${escapeAttr(selectedAccount.store)}" /></label>
        <label>Client ID<input data-field="client_id" value="${escapeAttr(selectedAccount.client_id)}" /></label>
        <label>Client Secret<input data-field="client_secret" type="password" placeholder="留空不更新" /></label>
        <label>Redirect URI<input data-field="redirect_uri" value="${escapeAttr(selectedAccount.redirect_uri)}" /></label>
      </div>
      <div class="browser-bind">
        <strong>后台登录态：${escapeHtml(selectedAccount.browser_status || "未绑定")}</strong>
        <span>账号：${escapeHtml(selectedAccount.browser_user_id || "-")} · 时间：${escapeHtml(selectedAccount.browser_bound_at || "-")}</span>
        ${selectedAccount.cookie_saved_at ? `<span>Cookie：${escapeHtml(selectedAccount.cookie_saved_at)} · ${escapeHtml(selectedAccount.cookie_summary || "")}</span>` : ""}
        ${selectedAccount.browser_url ? `<span class="browser-url">${escapeHtml(selectedAccount.browser_url)}</span>` : ""}
      </div>
      <label>后台 Cookie / Copy as cURL<textarea data-field="backend_cookie" rows="2" placeholder="粘贴 Mercado 后台 Cookie Header，或 Copy as cURL 内容"></textarea></label>
      <div class="auth-actions">
        <button type="button" data-action="saveConfig" data-code="${escapeAttr(selectedAccount.code)}">保存配置</button>
        <button type="button" data-action="saveCookie" data-code="${escapeAttr(selectedAccount.code)}">保存后台 Cookie</button>
        <button type="button" data-action="clearCookie" data-code="${escapeAttr(selectedAccount.code)}">清除 Cookie</button>
        <button type="button" data-action="browserBind" data-code="${escapeAttr(selectedAccount.code)}">复制绑定脚本</button>
        <a class="auth-link" data-link="${escapeAttr(selectedAccount.code)}" target="_blank" rel="noreferrer"></a>
      </div>
    </article>` : `
    <section class="auth-empty-detail">
      <strong>选择一个店铺查看授权详情</strong>
      <span>列表中只保留常用状态和快捷操作，Client Secret、Redirect URI、后台 Cookie 粘贴框会在这里显示。</span>
    </section>`;
  return `
    <section class="store-auth-layout">
      <aside class="store-auth-side">
        <div class="store-auth-side-title">已开启平台</div>
        <button class="active" type="button">MercadoLibre</button>
        <button type="button" data-auth-platform="walmart">Walmart</button>
      </aside>
      <section class="store-auth-main">
        <div class="store-auth-toolbar">
          <button class="primary-action" type="button" data-action="focusAddStore">授权店铺</button>
          <div class="store-auth-filters">
            <select disabled><option>全部状态</option></select>
            <input type="search" placeholder="搜索店铺名称" disabled />
          </div>
        </div>
        <table class="auth-table">
          <thead>
            <tr>
              <th>店铺名称</th>
              <th>授权状态</th>
              <th>User ID</th>
              <th>授权时间</th>
              <th>后台 Cookie</th>
              <th>操作</th>
            </tr>
          </thead>
          <tbody>${rows || `<tr><td colspan="6" class="empty-table">暂无美客多店铺，请先新增店铺。</td></tr>`}</tbody>
        </table>
        ${detailPanel}
        <article class="auth-card add-store-card" data-add-store-card>
          <header>
            <div>
              <h2>新增美客多店铺</h2>
              <span class="pill">店铺名需要匹配商品列表站点列</span>
            </div>
          </header>
          <div class="auth-inline-grid add-store-grid">
            <label>店铺代码<input data-field="new_code" placeholder="例如：mx02" /></label>
            <label>店铺名<input data-field="new_store" placeholder="例如：美客多-MX02" /></label>
          </div>
          <div class="auth-actions">
            <button class="primary-action" type="button" data-action="addStore">新增店铺</button>
          </div>
        </article>
      </section>
    </section>`;
}

function renderWalmartAuthPanel() {
  const auth = state.walmartAuth || {};
  const configured = !!auth.configured;
  return `
    <section class="store-auth-layout">
      <aside class="store-auth-side">
        <div class="store-auth-side-title">已开启平台</div>
        <button type="button" data-auth-platform="mercado">MercadoLibre</button>
        <button class="active" type="button">Walmart</button>
      </aside>
      <section class="store-auth-main">
        <div class="store-auth-toolbar">
          <button class="primary-action" type="button" data-action="testWalmartAuth">检测授权</button>
          <span class="muted-line">当前沃尔玛通过 Client Credentials 接入，用于发货 API。</span>
        </div>
        <table class="auth-table">
          <thead>
            <tr>
              <th>店铺名称</th>
              <th>授权状态</th>
              <th>Client ID</th>
              <th>环境</th>
              <th>更新时间</th>
              <th>操作</th>
            </tr>
          </thead>
          <tbody>
            <tr>
              <td><strong>Walmart Marketplace</strong><span class="muted-line">当前 API 凭证</span></td>
              <td><span class="pill ${configured ? "ok" : "warn"}">${configured ? "已配置" : "未配置"}</span></td>
              <td>${escapeHtml(auth.client_id_masked || "-")}</td>
              <td>${escapeHtml(auth.environment || "-")}</td>
              <td>${escapeHtml(auth.updated_at || "-")}</td>
              <td class="auth-table-actions"><button type="button" data-action="testWalmartAuth">检测连接</button></td>
            </tr>
          </tbody>
        </table>
        <article class="auth-card auth-inline-card">
          <header>
            <div>
              <h2>沃尔玛 API 配置</h2>
              <span class="pill ${configured ? "ok" : "warn"}">${configured ? "Client Credentials 已就绪" : "需要配置凭证"}</span>
            </div>
          </header>
          <p class="auth-help-text">当前凭证读取自 <code>walmart_app_config.json</code> 或环境变量 <code>WALMART_CLIENT_ID</code> / <code>WALMART_CLIENT_SECRET</code>。页面暂不显示密钥明文，避免局域网误泄露。</p>
          ${auth.error ? `<p class="auth-error-text">${escapeHtml(auth.error)}</p>` : ""}
        </article>
      </section>
    </section>`;
}
async function saveConfig(card, code) {
  const payload = {
    code,
    store: card.querySelector('[data-field="store"]').value.trim(),
    client_id: card.querySelector('[data-field="client_id"]').value.trim(),
    client_secret: card.querySelector('[data-field="client_secret"]').value.trim(),
    redirect_uri: card.querySelector('[data-field="redirect_uri"]').value.trim(),
  };
  const response = await fetch("/api/accounts/config", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(payload),
  });
  const data = await response.json();
  if (!response.ok) throw new Error(data.error || "保存失败");
  await loadAccounts();
  renderRows();
}

async function addStore(card) {
  const payload = {
    code: card.querySelector('[data-field="new_code"]').value.trim(),
    store: card.querySelector('[data-field="new_store"]').value.trim(),
  };
  const response = await fetch("/api/accounts/add", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(payload),
  });
  const data = await response.json();
  if (!response.ok) throw new Error(data.error || "新增店铺失败");
  await loadAccounts();
  renderRows();
}

async function authorize(code) {
  const response = await fetch("/api/accounts/authorize", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ code }),
  });
  const data = await response.json();
  if (!response.ok) throw new Error(data.error || "生成授权链接失败");
  const link = document.querySelector(`[data-link="${CSS.escape(code)}"]`);
  if (link) {
    link.href = data.url;
    link.textContent = "打开授权页面";
  }
  window.open(data.url, "_blank", "noopener,noreferrer");
}

async function browserBind(code, button) {
  const response = await fetch("/api/accounts/browser-bind-link", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ code }),
  });
  const data = await response.json();
  if (!response.ok) throw new Error(data.error || "生成绑定脚本失败");
  await navigator.clipboard.writeText(data.bookmarklet);
  const original = button.textContent;
  button.textContent = "已复制";
  log(`${data.store} 后台绑定脚本已复制：到已登录 Mercado 后台页面地址栏粘贴并回车`);
  const started = Date.now();
  const timer = setInterval(async () => {
    try {
      await loadAccounts();
      const account = state.accounts.find((item) => item.code === code);
      if (account?.browser_status === "已绑定" || Date.now() - started > 12000) {
        clearInterval(timer);
        if (account?.browser_status === "已绑定") log(`${account.store} 后台登录态已绑定`);
      }
    } catch {}
  }, 1500);
  setTimeout(() => { button.textContent = original; }, 1200);
}

async function saveBackendCookie(card, code) {
  const payload = {
    code,
    cookie: card.querySelector('[data-field="backend_cookie"]').value.trim(),
  };
  const response = await fetch("/api/accounts/backend-cookie", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(payload),
  });
  const data = await response.json();
  if (!response.ok) throw new Error(data.error || "保存后台 Cookie 失败");
  log(`${storeLabelFromCode(code)} 后台 Cookie 已保存：${data.cookie_summary || ""}`);
  await loadAccounts();
}

async function clearBackendCookie(code) {
  const response = await fetch("/api/accounts/backend-cookie/clear", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ code }),
  });
  const data = await response.json();
  if (!response.ok) throw new Error(data.error || "清除后台 Cookie 失败");
  log(`${data.storeLabel || storeLabelFromCode(code)} 后台 Cookie / 登录态已清除`);
  await loadAccounts();
}

async function testBackendCookie(code) {
  const response = await fetch("/api/accounts/backend-cookie/test", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ code }),
  });
  const data = await response.json();
  if (!response.ok) throw new Error(data.error || "检测后台 Cookie 失败");
  log(`${data.storeLabel || storeLabelFromCode(code)} 后台 Cookie 检测通过：${data.csrf}`);
  await loadAccounts();
}

async function openCookieBrowser(code) {
  const response = await fetch("/api/accounts/open-cookie-browser", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ code }),
  });
  const data = await response.json();
  if (!response.ok) throw new Error(data.error || "打开 Cookie 浏览器失败");
  log(`${data.storeLabel || storeLabelFromCode(code)} Cookie 浏览器已打开；请在新窗口登录/确认 Mercado 后台已进入。`);
}

async function captureBrowserCookie(code) {
  const response = await fetch("/api/accounts/capture-browser-cookie", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ code }),
  });
  const data = await response.json();
  if (!response.ok) throw new Error(data.error || "从浏览器获取 Cookie 失败");
  log(`${storeLabelFromCode(code)} 已从专用浏览器获取 Cookie：${data.cookie_summary || ""}`);
  await loadAccounts();
}

async function testWalmartAuth() {
  const response = await fetch("/api/walmart/auth/test", { method: "POST" });
  const data = await response.json();
  if (!response.ok) throw new Error(data.error || "沃尔玛授权检测失败");
  state.walmartAuth = data;
  renderAccounts();
  alert(`沃尔玛授权检测通过：${data.environment || "API"} · ${data.client_id_masked || ""}`);
}

function renderJourneyDeck() {
  if (!el.journeySlides) return;
  const slides = [...el.journeySlides.querySelectorAll(".story-slide")];
  if (!slides.length) return;
  journeySlideIndex = Math.max(0, Math.min(journeySlideIndex, slides.length - 1));
  slides.forEach((slide, index) => slide.classList.toggle("active", index === journeySlideIndex));
  if (el.journeyCounter) el.journeyCounter.textContent = `${journeySlideIndex + 1} / ${slides.length}`;
  if (el.journeyPrevBtn) el.journeyPrevBtn.disabled = journeySlideIndex === 0;
  if (el.journeyNextBtn) el.journeyNextBtn.disabled = journeySlideIndex === slides.length - 1;
  if (el.journeyDots && !el.journeyDots.childElementCount) {
    el.journeyDots.innerHTML = slides.map((_, index) => (
      `<button type="button" data-journey-dot="${index}" title="第 ${index + 1} 页"></button>`
    )).join("");
  }
  if (el.journeyDots) {
    [...el.journeyDots.querySelectorAll("button")].forEach((button, index) => {
      button.classList.toggle("active", index === journeySlideIndex);
    });
  }
}

function moveJourneySlide(step) {
  if (!el.journeySlides) return;
  const count = el.journeySlides.querySelectorAll(".story-slide").length;
  journeySlideIndex = Math.max(0, Math.min(journeySlideIndex + step, count - 1));
  renderJourneyDeck();
}

function setShipmentToolVisible(visible) {
  if (el.topbar) el.topbar.style.display = visible ? "block" : "none";
  if (visible) {
    document.querySelectorAll(".module-page").forEach((page) => page.classList.remove("active"));
  }
}

function switchModule(module) {
  document.querySelectorAll(".platform-subtab").forEach((button) => {
    button.classList.toggle("active", button.dataset.module === module);
  });
  document.querySelectorAll(".platform-tab[data-platform-toggle]").forEach((button) => {
    const menu = document.querySelector(`[data-platform-menu="${button.dataset.platformToggle}"]`);
    const active = !!menu?.querySelector(`.platform-subtab[data-module="${module}"]`);
    button.classList.toggle("active", active);
  });
  if (module === "settingsTool") {
    setShipmentToolVisible(true);
    document.querySelectorAll(".module-page").forEach((page) => page.classList.remove("active"));
    document.querySelectorAll(".tab").forEach((button) => button.classList.remove("active"));
    document.querySelectorAll(".tab-page").forEach((page) => page.classList.toggle("active", page === el.authPage));
    document.querySelector(".shipment-actions").style.display = "none";
    loadAccounts().catch((error) => alert(error.message));
    return;
  }
  const modulePages = {
    listingTool: el.listingPage,
    mercadoProductDetails: el.mercadoProductDetailsPage,
    walmartShipmentCreate: el.walmartShipmentCreatePage,
    walmartProductDetails: el.walmartProductDetailsPage,
    walmartLabelSplit: el.walmartLabelSplitPage,
  };
  if (modulePages[module]) {
    setShipmentToolVisible(false);
    document.querySelectorAll(".tab-page").forEach((page) => page.classList.remove("active"));
    document.querySelector(".shipment-actions").style.display = "none";
    document.querySelectorAll(".module-page").forEach((page) => page.classList.remove("active"));
    modulePages[module].classList.add("active");
    if (module === "mercadoProductDetails") renderMercadoProductDetails();
    if (module === "walmartProductDetails") renderWalmartProductDetails();
    return;
  }
  setShipmentToolVisible(true);
  switchTab("shipment");
}

function switchTab(tab) {
  setShipmentToolVisible(true);
  document.querySelectorAll(".platform-subtab").forEach((button) => {
    button.classList.toggle("active", button.dataset.module === "shipmentTool");
  });
  document.querySelectorAll(".platform-tab[data-platform-toggle]").forEach((button) => {
    button.classList.toggle("active", button.dataset.platformToggle === "mercado");
  });
  document.querySelectorAll(".tab").forEach((button) => button.classList.toggle("active", button.dataset.tab === tab));
  document.querySelectorAll(".tab-page").forEach((page) => page.classList.toggle("active", page.id === `${tab}Page`));
  document.querySelector(".shipment-actions").style.display = tab === "shipment" ? "flex" : "none";
  if (tab === "generated") renderGeneratedShipments();
  if (tab === "manage") {
    renderManageStoreOptions();
    renderManagedShipments();
  }
  if (tab === "auth") loadAccounts().catch((error) => alert(error.message));
  if (tab === "journey") renderJourneyDeck();
}

function fileToBase64(file) {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => {
      const value = String(reader.result || "");
      resolve(value.includes(",") ? value.split(",").pop() : value);
    };
    reader.onerror = () => reject(reader.error || new Error("读取文件失败"));
    reader.readAsDataURL(file);
  });
}

async function splitWalmartLabels(event) {
  event.preventDefault();
  const excel = el.walmartSplitExcel?.files?.[0];
  const pdf = el.walmartSplitPdf?.files?.[0];
  if (!excel || !pdf) {
    el.walmartSplitResult.textContent = "请同时选择贴标明细 Excel 和外箱标 PDF。";
    return;
  }
  el.walmartSplitBtn.disabled = true;
  el.walmartSplitResult.classList.remove("empty");
  el.walmartSplitResult.textContent = "正在上传并拆分，请稍等...";
  try {
    const payload = {
      excelName: excel.name,
      excelBase64: await fileToBase64(excel),
      pdfName: pdf.name,
      pdfBase64: await fileToBase64(pdf),
    };
    const response = await fetch("/api/walmart/label-split", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
    const result = await response.json();
    if (!response.ok || !result.ok) throw new Error(result.error || "拆分失败");
    const downloadUrl = outputUrl(result.zipFile);
    const pageSummary = result.totalPages
      ? `，使用 ${result.totalPages} 页${result.unusedPages !== "" ? `，剩余 ${result.unusedPages} 页` : ""}`
      : "";
    el.walmartSplitResult.innerHTML = `
      <div class="split-result-title">拆分完成：${result.fileCount} 个 PDF${pageSummary}</div>
      <div class="split-result-actions">
        <a class="button-link primary" href="${downloadUrl}">下载 ZIP</a>
        <button type="button" class="button-link" data-copy="${downloadUrl}">复制下载链接</button>
      </div>
    `;
    el.walmartSplitResult.querySelector("[data-copy]")?.addEventListener("click", async (buttonEvent) => {
      const value = buttonEvent.currentTarget.dataset.copy;
      await navigator.clipboard.writeText(new URL(value, location.href).href);
      buttonEvent.currentTarget.textContent = "已复制";
    });
  } catch (error) {
    el.walmartSplitResult.textContent = `拆分失败：${error.message}`;
  } finally {
    el.walmartSplitBtn.disabled = false;
  }
}

function listingLog(message) {
  if (!el.listingLog) return;
  const time = new Date().toLocaleTimeString();
  el.listingLog.textContent = `[${time}] ${message}\n${el.listingLog.textContent}`;
}

function formatListingSyncError(message) {
  const text = String(message || "");
  if (text.includes("没有暴露产品详情") || text.includes("产品详情/SKU资料读取") || text.includes("没有暴露产品管理") || text.includes("产品管理/SKU资料读取")) {
    return "领星未开放产品详情读取工具";
  }
  if (text.includes("暂无") && text.includes("权限")) {
    return "领星权限不足，请检查产品详情读取权限";
  }
  return text.length > 80 ? `${text.slice(0, 80)}...` : text;
}

function parseSkuText(text) {
  return String(text || "")
    .split(/[\s,，;；]+/)
    .map((sku) => sku.trim())
    .filter(Boolean);
}

function listingHeaderKey(value) {
  return normalizeMatchText(String(value || "")).replace(/\s+/g, "");
}

function findListingColumn(headers, names) {
  const normalized = headers.map(listingHeaderKey);
  const targets = names.map(listingHeaderKey);
  return normalized.findIndex((header) => targets.includes(header));
}

function getListingCell(row, headers, field) {
  const index = findListingColumn(headers, LISTING_FIELD_ALIASES[field] || [field]);
  return index >= 0 ? clean(row[index]) : "";
}

function collectListingAttributes(row, headers) {
  const attrs = [];
  headers.forEach((header, index) => {
    const text = clean(header);
    const match = text.match(/^属性[:：]\s*([A-Za-z0-9_ -]+)$/i) || text.match(/^attr[:：]\s*([A-Za-z0-9_ -]+)$/i);
    if (!match) return;
    const id = match[1].trim().replace(/\s+/g, "_").toUpperCase();
    const value = clean(row[index]);
    if (id && value) attrs.push({ id, value });
  });
  return attrs;
}

function extractMercadoCategoryId(value) {
  const text = clean(value);
  const match = text.match(/\bML[A-Z]\d+\b/i);
  return match ? match[0].toUpperCase() : text;
}

function createListingRow(sku = "") {
  const defaultQty = clean(el.listingDefaultQty?.value);
  return {
    id: Date.now() + Math.floor(Math.random() * 100000),
    sku,
    title: "",
    categoryId: "",
    currencyId: "USD",
    condition: "new",
    listingTypeId: "gold_special",
    brand: "",
    model: "",
    images: "",
    description: "",
    attributes: [],
    categoryCandidates: [],
    categoryRequired: [],
    price: "",
    quantity: defaultQty ? number(defaultQty) : "",
    imageCount: 0,
    dimensions: "",
    length: "",
    width: "",
    height: "",
    weight: "",
    status: sku ? "待同步" : "待填写",
    result: "",
    draft: null,
  };
}

function createListingRowFromImport(data = {}) {
  const row = createListingRow(data.sku || "");
  const importedQty = clean(data.quantity);
  const defaultQty = clean(el.listingDefaultQty?.value);
  Object.assign(row, {
    title: data.title || "",
    categoryId: extractMercadoCategoryId(data.categoryId || ""),
    currencyId: data.currencyId || "USD",
    condition: data.condition || "new",
    listingTypeId: data.listingTypeId || "gold_special",
    brand: data.brand || "",
    model: data.model || "",
    images: data.images || "",
    description: data.description || "",
    price: data.price || "",
    quantity: importedQty ? number(importedQty) : (defaultQty ? number(defaultQty) : ""),
    length: data.length || "",
    width: data.width || "",
    height: data.height || "",
    weight: data.weight || "",
    attributes: data.attributes || [],
    imageCount: data.images ? String(data.images).split(/[\r\n,;；]+/).filter(Boolean).length : 0,
    status: data.sku ? "待生成草稿" : "待填写",
  });
  return row;
}

function upsertListingRows(rows) {
  const seen = new Map(state.listingRows.map((row) => [String(row.sku || "").toUpperCase(), row]));
  let added = 0;
  let updated = 0;
  for (const next of rows) {
    const key = String(next.sku || "").toUpperCase();
    if (!key) continue;
    if (seen.has(key)) {
      Object.assign(seen.get(key), next, { id: seen.get(key).id });
      updated += 1;
    } else {
      state.listingRows.push(next);
      seen.set(key, next);
      added += 1;
    }
  }
  renderListingRows();
  saveProgress();
  listingLog(`上架表导入完成：新增 ${added} 行，更新 ${updated} 行`);
}

function splitListingDimensions(value) {
  const text = clean(value);
  const parts = text.match(/[\d.]+/g) || [];
  return {
    length: parts[0] || "",
    width: parts[1] || "",
    height: parts[2] || "",
  };
}

function formatDimensionInputValue(row, key) {
  if (row[key]) return row[key];
  const parsed = splitListingDimensions(row.dimensions);
  return parsed[key] || "";
}

function addEmptyListingRow() {
  state.listingRows.push(createListingRow(""));
  renderListingRows();
  saveProgress();
  listingLog("已添加 1 行 SKU，可手动填写后同步领星产品详情");
}

function addListingSkus(skus) {
  const seen = new Set(state.listingRows.map((row) => String(row.sku || "").toUpperCase()).filter(Boolean));
  let added = 0;
  for (const sku of skus) {
    const key = sku.toUpperCase();
    if (seen.has(key)) continue;
    seen.add(key);
    state.listingRows.push(createListingRow(sku));
    added += 1;
  }
  if (el.listingSkuText) el.listingSkuText.value = "";
  renderListingRows();
  saveProgress();
  listingLog(`已导入 ${added} 个 SKU`);
}

async function importListingFile(file) {
  if (!file) return;
  const ext = file.name.split(".").pop().toLowerCase();
  if (["xlsx", "xls"].includes(ext)) {
    await ensureXlsxLoaded();
    const buffer = await file.arrayBuffer();
    const workbook = XLSX.read(buffer, { type: "array", cellDates: false });
    const sheet = workbook.Sheets[workbook.SheetNames[0]];
    const rows = XLSX.utils.sheet_to_json(sheet, { header: 1, defval: "" });
    const headerIndex = rows.findIndex((row) => Array.isArray(row) && row.some((cell) => clean(cell)));
    if (headerIndex < 0) throw new Error("表格里没有可导入的数据");
    const headers = rows[headerIndex].map(clean);
    const skuIndex = findListingColumn(headers, LISTING_FIELD_ALIASES.sku);
    if (skuIndex < 0) {
      const skus = rows.flat().map((value) => String(value).trim()).filter(Boolean);
      addListingSkus(skus);
      return;
    }
    const imported = rows.slice(headerIndex + 1)
      .filter((row) => clean(row[skuIndex]))
      .map((row) => createListingRowFromImport({
        sku: getListingCell(row, headers, "sku"),
        title: getListingCell(row, headers, "title"),
        categoryId: getListingCell(row, headers, "categoryId"),
        price: getListingCell(row, headers, "price"),
        currencyId: getListingCell(row, headers, "currencyId"),
        quantity: getListingCell(row, headers, "quantity"),
        condition: getListingCell(row, headers, "condition"),
        listingTypeId: getListingCell(row, headers, "listingTypeId"),
        brand: getListingCell(row, headers, "brand"),
        model: getListingCell(row, headers, "model"),
        images: getListingCell(row, headers, "images"),
        description: getListingCell(row, headers, "description"),
        length: getListingCell(row, headers, "length"),
        width: getListingCell(row, headers, "width"),
        height: getListingCell(row, headers, "height"),
        weight: getListingCell(row, headers, "weight"),
        attributes: collectListingAttributes(row, headers),
      }));
    upsertListingRows(imported);
    return;
  }
  addListingSkus(parseSkuText(await file.text()));
}

async function downloadListingTemplate() {
  const qs = new URLSearchParams({
    store: el.listingStore?.value || "dgyz",
    siteId: el.listingSite?.value || "MLM",
  });
  const response = await fetch(`/api/listing/template?${qs.toString()}`);
  if (!response.ok) {
    const text = await response.text().catch(() => "");
    throw new Error(text || "模板下载失败");
  }
  const blob = await response.blob();
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = "美客多上架模板.xlsx";
  document.body.appendChild(link);
  link.click();
  link.remove();
  URL.revokeObjectURL(url);
  listingLog("已生成美客多上架模板");
}

async function refreshListingCategoryCacheStatus() {
  if (!el.listingCategorySyncBtn) return;
  try {
    const qs = new URLSearchParams({ siteId: el.listingSite?.value || "MLM" });
    const response = await fetch(`/api/listing/category-cache?${qs.toString()}`);
    const data = await response.json();
    if (!response.ok || !data.ok) throw new Error(data.error || "读取类目缓存失败");
    const count = number(data.count);
    const running = data.sync?.status === "running";
    el.listingCategorySyncBtn.textContent = running ? `同步中 ${data.sync.count || count || 0}` : `同步类目基准${count ? `(${count})` : ""}`;
    el.listingCategorySyncBtn.disabled = running;
    return data;
  } catch (error) {
    listingLog(`读取类目缓存状态失败：${error.message}`);
    return null;
  }
}

async function syncListingCategoryCache() {
  if (!el.listingCategorySyncBtn) return;
  const oldText = el.listingCategorySyncBtn.textContent;
  el.listingCategorySyncBtn.disabled = true;
  el.listingCategorySyncBtn.textContent = "启动同步...";
  try {
    const response = await fetch("/api/listing/category-sync", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({
        store: el.listingStore?.value || "dgyz",
        siteId: el.listingSite?.value || "MLM",
      }),
    });
    const data = await response.json();
    if (!response.ok || !data.ok) throw new Error(data.error || "启动类目同步失败");
    listingLog("已启动美客多类目基准后台同步，完成后模板会自动使用服务器基准数据");
    let checks = 0;
    const timer = setInterval(async () => {
      checks += 1;
      const status = await refreshListingCategoryCacheStatus();
      if (!status?.sync || status.sync.status !== "running" || checks > 240) {
        clearInterval(timer);
        await refreshListingCategoryCacheStatus();
      }
    }, 3000);
  } catch (error) {
    alert(`类目同步失败：${error.message}`);
    listingLog(`类目同步失败：${error.message}`);
    el.listingCategorySyncBtn.textContent = oldText;
    el.listingCategorySyncBtn.disabled = false;
  }
}

function normalizeWalmartDetailHeaders(values) {
  const raw = Array.isArray(values) ? values.map(clean) : [];
  let last = raw.length - 1;
  while (last >= 0 && !raw[last]) last -= 1;
  const headers = last >= 0 ? raw.slice(0, last + 1) : WALMART_DETAIL_FALLBACK_HEADERS.slice();
  return headers.map((text, index) => text || WALMART_DETAIL_FALLBACK_HEADERS[index] || String.fromCharCode(65 + (index % 26)));
}

function walmartDetailColumnCount(headers = state.walmartProductDetails?.headers) {
  return Math.max(WALMART_DETAIL_COLUMN_COUNT, Array.isArray(headers) ? headers.length : 0);
}

function normalizeWalmartDetailRow(values, count = walmartDetailColumnCount()) {
  return Array.from({ length: count }, (_, index) => clean(values?.[index]));
}

function normalizeMercadoDetailHeaders(values) {
  const raw = Array.isArray(values) ? values.map(clean) : [];
  let last = raw.length - 1;
  while (last >= 0 && !raw[last]) last -= 1;
  const headers = last >= 0 ? raw.slice(0, last + 1) : MERCADO_DETAIL_FALLBACK_HEADERS.slice();
  return headers.map((text, index) => text || MERCADO_DETAIL_FALLBACK_HEADERS[index] || String.fromCharCode(65 + (index % 26)));
}

function mercadoDetailColumnCount(headers = state.mercadoProductDetails?.headers) {
  return Math.max(MERCADO_DETAIL_COLUMN_COUNT, Array.isArray(headers) ? headers.length : 0);
}

function normalizeMercadoDetailRow(values, count = mercadoDetailColumnCount()) {
  return Array.from({ length: count }, (_, index) => clean(values?.[index]));
}

function walmartProductColumnClass(header, index) {
  const normalized = normalizeMatchText(header || "");
  if (normalized.includes("产品名称")) return "walmart-product-name-col";
  if (normalized.includes("spu三级") || normalized.includes("spu一级")) return "walmart-wide-name-col";
  if (normalized.includes("销售单价") || normalized.includes("单价") || normalized.includes("价格") || normalized.includes("price")) return "product-price-col";
  if (normalized.includes("箱规") || normalized.includes("单箱数量") || normalized.includes("pack")) return "product-pack-col";
  if (normalized.includes("新老品")) return "product-status-col";
  if (normalized === "sku") return "walmart-platform-sku-col";
  if (normalized.includes("领星sku") || normalized.includes("老sku")) return "walmart-wide-sku-col";
  if (["upc", "gtin", "itemid", "item id"].some((key) => normalized.includes(key))) return "walmart-code-col";
  if (index >= 10 && index <= 13) return "walmart-compact-col";
  return "";
}

function renderWalmartProductHeaderCell(header, index) {
  const className = walmartProductColumnClass(header, index);
  const filter = state.walmartProductFilters?.[index] || "";
  return `
    <th class="${className}" data-walmart-product-col="${index}">
      <div class="walmart-filter-head">
        <span>${escapeHtml(header)}</span>
        <input
          class="walmart-column-filter"
          type="search"
          data-action="filterWalmartProductColumn"
          data-col="${index}"
          value="${escapeAttr(filter)}"
          placeholder="筛选"
        />
      </div>
    </th>
  `;
}

function isMeaningfulWalmartRow(values) {
  return (Array.isArray(values) ? values : []).some((value) => clean(value) !== "");
}

function hasMeaningfulWalmartDetails() {
  return (state.walmartProductDetails?.rows || []).some((row) => isMeaningfulWalmartRow(row.values || []));
}

async function importWalmartProductRows(rawRows, fileName = "") {
  const rows = (rawRows || []).map((row) => Array.isArray(row) ? row : []);
  const headerIndex = rows.findIndex(isMeaningfulWalmartRow);
  if (headerIndex < 0) throw new Error("表格里没有可导入的数据");
  const headers = normalizeWalmartDetailHeaders(rows[headerIndex]);
  const detailRows = rows
    .slice(headerIndex + 1)
    .filter(isMeaningfulWalmartRow)
    .map((row, index) => ({ id: Date.now() + index + Math.floor(Math.random() * 1000), values: normalizeWalmartDetailRow(row, headers.length) }));
  state.walmartProductDetails = { fileName, headers, rows: detailRows };
  renderWalmartProductDetails();
  saveProgress();
  scheduleSharedProductDetailsSave("walmart", 0);
  await enrichWalmartProductDetails("导入");
}

async function importWalmartProductFile(file) {
  if (!file) return;
  const ext = file.name.split(".").pop().toLowerCase();
  if (["xlsx", "xls"].includes(ext)) {
    await ensureXlsxLoaded();
    const buffer = await file.arrayBuffer();
    const workbook = XLSX.read(buffer, { type: "array", cellDates: false });
    const sheet = workbook.Sheets[workbook.SheetNames[0]];
    const rows = XLSX.utils.sheet_to_json(sheet, { header: 1, defval: "" });
    await importWalmartProductRows(rows, file.name);
    return;
  }
  const text = await file.text();
  const rows = text.split(/\r?\n/).map((line) => line.split(","));
  await importWalmartProductRows(rows, file.name);
}

function mercadoProductColumnClass(header, index) {
  const normalized = normalizeMatchText(header || "");
  if (normalized.includes("运营负责人")) return "mercado-operator-col";
  if (normalized.includes("产品名称") || normalized.includes("产品品名") || normalized.includes("标题") || normalized.includes("title")) return "mercado-product-name-col";
  if (normalized.includes("销售单价") || normalized.includes("单价") || normalized.includes("价格") || normalized.includes("price")) return "product-price-col";
  if (normalized.includes("箱规") || normalized.includes("单箱数量") || normalized.includes("pack")) return "product-pack-col";
  if (normalized.includes("新老品")) return "product-status-col";
  if (normalized.includes("平台sku") || normalized === "sku" || normalized.includes("seller_sku")) return "mercado-platform-sku-col";
  if (normalized.includes("领星sku") || normalized.includes("旧sku")) return "mercado-wide-sku-col";
  if (normalized.includes("mlcode") || normalized.includes("ml code") || normalized.includes("listing") || normalized.includes("upc") || normalized.includes("gtin")) return "walmart-code-col";
  if (normalized.includes("尺寸") || normalized.includes("重量") || normalized.includes("箱规") || normalized.includes("数量") || normalized.includes("库存") || normalized.includes("价格")) return "walmart-compact-col";
  if (index >= 10 && index <= 13) return "walmart-compact-col";
  return "";
}

function renderMercadoProductHeaderCell(header, index) {
  const className = mercadoProductColumnClass(header, index);
  const filter = state.mercadoProductFilters?.[index] || "";
  return `
    <th class="${className}" data-mercado-product-col="${index}">
      <div class="walmart-filter-head">
        <span>${escapeHtml(header)}</span>
        <input
          class="walmart-column-filter"
          type="search"
          data-action="filterMercadoProductColumn"
          data-col="${index}"
          value="${escapeAttr(filter)}"
          placeholder="筛选"
        />
      </div>
    </th>
  `;
}

function findMercadoHeaderIndex(headers, names) {
  const targets = names.map((name) => normalizeMatchText(name));
  return (headers || []).findIndex((header) => targets.includes(normalizeMatchText(header)));
}

function ensureMercadoProductColumn(headers, rows, columnName, beforeNames = []) {
  let index = findMercadoHeaderIndex(headers, [columnName]);
  if (index >= 0) return index;
  index = findMercadoHeaderIndex(headers, beforeNames);
  if (index < 0) index = headers.length;
  headers.splice(index, 0, columnName);
  rows.forEach((row) => {
    row.values = normalizeMercadoDetailRow(row.values, headers.length - 1);
    row.values.splice(index, 0, "");
  });
  return index;
}

function removeUnusedMercadoColumns(headers, rows) {
  for (let index = headers.length - 1; index >= 0; index--) {
    const header = normalizeMatchText(headers[index]);
    const allBlank = rows.every((row) => !clean(row.values?.[index]));
    if ((header === "o" || header === "p") && allBlank) {
      headers.splice(index, 1);
      rows.forEach((row) => row.values.splice(index, 1));
    }
  }
}

function mercadoSkuCandidates(row, headers = state.mercadoProductDetails?.headers || []) {
  const values = normalizeMercadoDetailRow(row?.values || [], headers.length);
  const fields = ["平台SKU", "领星SKU", "旧SKU", "SKU", "seller_sku", "MSKU", "老SKU"];
  const result = [];
  fields.forEach((field) => {
    const index = findMercadoHeaderIndex(headers, [field]);
    const value = index >= 0 ? clean(values[index]) : "";
    if (value && !result.includes(value)) result.push(value);
  });
  return result;
}

function normalizeMapKey(value) {
  return clean(value).toUpperCase();
}

function storeKeyForMercadoProduct(row, headers) {
  const values = normalizeMercadoDetailRow(row?.values || [], headers.length);
  let value = "";
  for (const name of ["店铺（手动）", "店铺", "店铺名"]) {
    const index = findMercadoHeaderIndex(headers, [name]);
    value = index >= 0 ? clean(values[index]) : "";
    if (value) break;
  }
  return normalizeMapKey(value);
}

async function enrichMercadoProductDetails(reason = "") {
  const details = state.mercadoProductDetails || {};
  const rows = Array.isArray(details.rows) ? details.rows : [];
  if (!rows.length) return;
  const headers = normalizeMercadoDetailHeaders(details.headers || []);
  rows.forEach((row) => { row.values = normalizeMercadoDetailRow(row.values, headers.length); });
  removeUnusedMercadoColumns(headers, rows);
  const priceIndex = ensureMercadoProductColumn(headers, rows, "销售单价", ["新老品"]);
  const packIndex = ensureMercadoProductColumn(headers, rows, "箱规", ["新老品"]);
  const response = await fetch("/api/mercado/product-details/enrich", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ headers, rows: rows.map((row) => row.values) }),
  });
  const data = await response.json();
  if (!response.ok || data.error) throw new Error(data.error || "商品明细补充数据失败");
  const bySku = data.sales?.bySku || {};
  const byStoreSku = data.sales?.byStoreSku || {};
  const packMap = data.packQty || {};
  let priceMatched = 0;
  let packMatched = 0;
  rows.forEach((row) => {
    const candidates = mercadoSkuCandidates(row, headers).map(normalizeMapKey).filter(Boolean);
    const storeKey = storeKeyForMercadoProduct(row, headers);
    let price = "";
    for (const sku of candidates) {
      const compound = storeKey ? `${storeKey}|${sku}` : "";
      price = (compound && byStoreSku[compound]) || bySku[sku] || "";
      if (price) break;
    }
    let packQty = "";
    for (const sku of candidates) {
      packQty = packMap[sku] || "";
      if (packQty) break;
    }
    row.values = normalizeMercadoDetailRow(row.values, headers.length);
    if (price) { row.values[priceIndex] = String(price); priceMatched += 1; }
    if (packQty) { row.values[packIndex] = String(packQty); packMatched += 1; }
  });
  state.mercadoProductDetails = { ...details, headers, rows };
  if (!Array.isArray(state.mercadoProductFilters) || state.mercadoProductFilters.length !== headers.length) {
    state.mercadoProductFilters = Array.from({ length: headers.length }, (_, index) => state.mercadoProductFilters?.[index] || "");
  }
  renderMercadoProductDetails();
  saveProgress();
  scheduleSharedProductDetailsSave("mercado", 0);
  const suffix = reason ? `（${reason}）` : "";
  log(`美客多商品明细已补充${suffix}：销售单价 ${priceMatched} 行，箱规 ${packMatched} 行`);
}

async function importMercadoProductRows(rawRows, fileName = "") {
  const rows = (rawRows || []).map((row) => Array.isArray(row) ? row : []);
  const headerIndex = rows.findIndex(isMeaningfulWalmartRow);
  if (headerIndex < 0) throw new Error("表格里没有可导入的数据");
  const headers = normalizeMercadoDetailHeaders(rows[headerIndex]);
  const detailRows = rows
    .slice(headerIndex + 1)
    .filter(isMeaningfulWalmartRow)
    .map((row, index) => ({ id: Date.now() + index + Math.floor(Math.random() * 1000), values: normalizeMercadoDetailRow(row, headers.length) }));
  state.mercadoProductDetails = { fileName, headers, rows: detailRows };
  renderMercadoProductDetails();
  saveProgress();
  scheduleSharedProductDetailsSave("mercado");
  await enrichMercadoProductDetails("导入");
}

async function importMercadoProductFile(file) {
  if (!file) return;
  const ext = file.name.split(".").pop().toLowerCase();
  if (["xlsx", "xls"].includes(ext)) {
    await ensureXlsxLoaded();
    const buffer = await file.arrayBuffer();
    const workbook = XLSX.read(buffer, { type: "array", cellDates: false });
    const sheet = workbook.Sheets[workbook.SheetNames[0]];
    const rows = XLSX.utils.sheet_to_json(sheet, { header: 1, defval: "" });
    await importMercadoProductRows(rows, file.name);
    return;
  }
  const text = await file.text();
  const rows = text.split(/\r?\n/).map((line) => line.split(","));
  await importMercadoProductRows(rows, file.name);
}

function renderMercadoProductDetails() {
  if (!el.mercadoProductThead || !el.mercadoProductTbody) return;
  const details = state.mercadoProductDetails || {};
  const headers = normalizeMercadoDetailHeaders(Array.isArray(details.headers) && details.headers.length ? details.headers : MERCADO_DETAIL_FALLBACK_HEADERS);
  if (!Array.isArray(state.mercadoProductFilters) || state.mercadoProductFilters.length !== headers.length) {
    state.mercadoProductFilters = Array.from({ length: headers.length }, (_, index) => state.mercadoProductFilters?.[index] || "");
  }
  const query = normalizeMatchText(el.mercadoProductSearch?.value || "");
  const filters = state.mercadoProductFilters.map((value) => normalizeMatchText(value));
  const rows = (details.rows || []).filter((row) => {
    const values = normalizeMercadoDetailRow(row.values, headers.length);
    const matchesGlobal = !query || normalizeMatchText(values.join(" ")).includes(query);
    if (!matchesGlobal) return false;
    return filters.every((filter, index) => !filter || normalizeMatchText(values[index]).includes(filter));
  });
  const visibleSelected = rows.length > 0 && rows.every((row) => row.selected);
  const visibleSomeSelected = rows.some((row) => row.selected);
  el.mercadoProductThead.innerHTML = `<tr><th class="select-col"><input type="checkbox" data-action="selectAllMercadoProductRows" ${visibleSelected ? "checked" : ""} /></th>${headers.map(renderMercadoProductHeaderCell).join("")}<th class="walmart-action-col">操作</th></tr>`;
  const mercadoSelectAll = el.mercadoProductThead.querySelector("[data-action='selectAllMercadoProductRows']");
  if (mercadoSelectAll) mercadoSelectAll.indeterminate = visibleSomeSelected && !visibleSelected;
  if (el.mercadoProductDeleteSelectedBtn) el.mercadoProductDeleteSelectedBtn.disabled = !(details.rows || []).some((row) => row.selected);
  if (!rows.length) {
    const message = (details.rows || []).length ? "没有匹配的商品明细" : "导入 Excel 后展示商品明细，可直接编辑。";
    el.mercadoProductTbody.innerHTML = `<tr><td colspan="${headers.length + 2}" class="empty-table">${message}</td></tr>`;
    return;
  }
  el.mercadoProductTbody.innerHTML = rows.map((row) => {
    const values = normalizeMercadoDetailRow(row.values, headers.length);
    return `
      <tr data-mercado-product-row="${row.id}">
        <td class="select-col"><input type="checkbox" data-action="selectMercadoProductRow" ${row.selected ? "checked" : ""} /></td>
        ${values.map((value, index) => `<td class="${mercadoProductColumnClass(headers[index], index)}"><input class="walmart-cell-input" data-action="editMercadoProductCell" data-col="${index}" value="${escapeAttr(value)}" /></td>`).join("")}
        <td class="walmart-action-col"><button type="button" data-action="deleteMercadoProductRow">删除</button></td>
      </tr>
    `;
  }).join("");
}

function addMercadoProductRow() {
  const rows = state.mercadoProductDetails.rows || [];
  const headers = normalizeMercadoDetailHeaders(state.mercadoProductDetails.headers || []);
  rows.push({ id: Date.now() + Math.floor(Math.random() * 100000), selected: false, values: normalizeMercadoDetailRow([], headers.length) });
  state.mercadoProductDetails.rows = rows;
  if (!state.mercadoProductDetails.headers?.length) state.mercadoProductDetails.headers = headers;
  renderMercadoProductDetails();
  saveProgress();
  scheduleSharedProductDetailsSave("mercado");
}

function deleteSelectedMercadoProductRows() {
  const selectedCount = (state.mercadoProductDetails.rows || []).filter((row) => row.selected).length;
  if (!selectedCount) return;
  if (!confirm(`确认删除已勾选的 ${selectedCount} 行美客多商品明细？`)) return;
  state.mercadoProductDetails.rows = (state.mercadoProductDetails.rows || []).filter((row) => !row.selected);
  renderMercadoProductDetails();
  saveProgress();
  scheduleSharedProductDetailsSave("mercado", 0);
}

function mercadoProductValue(row, name) {
  const headers = state.mercadoProductDetails?.headers || [];
  const values = normalizeMercadoDetailRow(row?.values || [], headers.length);
  const normalizeHeader = (value) => normalizeMatchText(value).replace(/[()（）\[\]【】_:：-]/g, "");
  const target = normalizeHeader(name);
  const index = headers.findIndex((header) => normalizeHeader(header) === target);
  return index >= 0 ? clean(values[index]) : "";
}

function mercadoProductValueByAny(row, names) {
  for (const name of names) {
    const value = mercadoProductValue(row, name);
    if (value) return value;
  }
  return "";
}

function findMercadoProductBySku(sku) {
  const target = normalizeMatchText(sku);
  if (!target) return null;
  const skuFields = ["平台SKU", "领星SKU", "旧SKU", "SKU", "seller_sku", "MSKU"];
  return (state.mercadoProductDetails?.rows || []).find((row) => {
    return skuFields.some((field) => normalizeMatchText(mercadoProductValue(row, field)) === target);
  }) || null;
}

function mercadoProductChineseName(sku) {
  const row = findMercadoProductBySku(sku);
  if (!row) return "";
  return mercadoProductValueByAny(row, ["产品品名(SKU)", "产品名称(SKU)", "产品品名", "产品名称", "领星产品名称", "标题"]);
}

function mercadoProductPackQty(sku) {
  const row = findMercadoProductBySku(sku);
  if (!row) return 0;
  return number(mercadoProductValueByAny(row, ["箱规", "单箱数量(pcs)", "单箱数量"]));
}

function mercadoProductSalesPrice(sku) {
  const row = findMercadoProductBySku(sku);
  if (!row) return "";
  return mercadoProductValueByAny(row, ["销售单价", "销售单价USD", "美金单价", "USD单价"]);
}

function findWalmartHeaderIndex(headers, names) {
  const normalizeHeader = (value) => normalizeMatchText(value).replace(/[()（）\[\]【】_:：-]/g, "");
  const targets = names.map(normalizeHeader);
  return (headers || []).findIndex((header) => targets.includes(normalizeHeader(header)));
}

function ensureWalmartProductColumn(headers, rows, columnName, beforeNames = []) {
  let index = findWalmartHeaderIndex(headers, [columnName]);
  if (index >= 0) return index;
  index = findWalmartHeaderIndex(headers, beforeNames);
  if (index < 0) index = headers.length;
  headers.splice(index, 0, columnName);
  rows.forEach((row) => {
    row.values = normalizeWalmartDetailRow(row.values, headers.length - 1);
    row.values.splice(index, 0, "");
  });
  return index;
}

function walmartProductSkuCandidates(row, headers) {
  const values = normalizeWalmartDetailRow(row?.values || [], headers.length);
  const result = [];
  ["领星SKU", "老SKU", "平台SKU", "SKU", "seller_sku", "MSKU"].forEach((field) => {
    const index = findWalmartHeaderIndex(headers, [field]);
    const value = index >= 0 ? clean(values[index]) : "";
    if (value && !result.includes(value)) result.push(value);
  });
  return result;
}

function storeKeyForWalmartProduct(row, headers) {
  const values = normalizeWalmartDetailRow(row?.values || [], headers.length);
  const index = findWalmartHeaderIndex(headers, ["店铺（手动）", "店铺", "店铺名", "店铺名称"]);
  return normalizeMapKey(index >= 0 ? values[index] : "");
}

async function enrichWalmartProductDetails(reason = "") {
  const details = state.walmartProductDetails || {};
  const rows = Array.isArray(details.rows) ? details.rows : [];
  if (!rows.length) return;
  const headers = normalizeWalmartDetailHeaders(details.headers || []);
  rows.forEach((row) => { row.values = normalizeWalmartDetailRow(row.values, headers.length); });
  removeUnusedMercadoColumns(headers, rows);
  const priceIndex = ensureWalmartProductColumn(headers, rows, "销售单价", ["新老品"]);
  const packIndex = ensureWalmartProductColumn(headers, rows, "箱规", ["新老品"]);
  const response = await fetch("/api/mercado/product-details/enrich", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ headers, rows: rows.map((row) => row.values) }),
  });
  const data = await response.json();
  if (!response.ok || data.error) throw new Error(data.error || "沃尔玛商品明细补充数据失败");
  const bySku = data.sales?.bySku || {};
  const byStoreSku = data.sales?.byStoreSku || {};
  const packMap = data.packQty || {};
  let priceMatched = 0;
  let packMatched = 0;
  rows.forEach((row) => {
    const candidates = walmartProductSkuCandidates(row, headers).map(normalizeMapKey).filter(Boolean);
    const storeKey = storeKeyForWalmartProduct(row, headers);
    let price = "";
    let packQty = "";
    for (const sku of candidates) {
      const compound = storeKey ? `${storeKey}|${sku}` : "";
      price = (compound && byStoreSku[compound]) || bySku[sku] || "";
      if (price) break;
    }
    for (const sku of candidates) {
      packQty = packMap[sku] || "";
      if (packQty) break;
    }
    row.values = normalizeWalmartDetailRow(row.values, headers.length);
    if (price) { row.values[priceIndex] = String(price); priceMatched += 1; }
    if (packQty) { row.values[packIndex] = String(packQty); packMatched += 1; }
  });
  state.walmartProductDetails = { ...details, headers, rows };
  state.walmartProductFilters = Array.from({ length: headers.length }, (_, index) => state.walmartProductFilters?.[index] || "");
  renderWalmartProductDetails();
  saveProgress();
  scheduleSharedProductDetailsSave("walmart", 0);
  const suffix = reason ? `（${reason}）` : "";
  log(`沃尔玛商品明细已补充${suffix}：销售单价 ${priceMatched} 行，箱规 ${packMatched} 行`);
}

function renderWalmartProductDetails() {
  if (!el.walmartProductThead || !el.walmartProductTbody) return;
  const details = state.walmartProductDetails || {};
  const headers = normalizeWalmartDetailHeaders(Array.isArray(details.headers) && details.headers.length ? details.headers : WALMART_DETAIL_FALLBACK_HEADERS);
  if (!Array.isArray(state.walmartProductFilters) || state.walmartProductFilters.length !== headers.length) {
    state.walmartProductFilters = Array.from({ length: headers.length }, (_, index) => state.walmartProductFilters?.[index] || "");
  }
  const query = normalizeMatchText(el.walmartProductSearch?.value || "");
  const filters = state.walmartProductFilters.map((value) => normalizeMatchText(value));
  const rows = (details.rows || []).filter((row) => {
    const values = normalizeWalmartDetailRow(row.values, headers.length);
    const matchesGlobal = !query || normalizeMatchText(values.join(" ")).includes(query);
    if (!matchesGlobal) return false;
    return filters.every((filter, index) => !filter || normalizeMatchText(values[index]).includes(filter));
  });
  const visibleSelected = rows.length > 0 && rows.every((row) => row.selected);
  const visibleSomeSelected = rows.some((row) => row.selected);
  el.walmartProductThead.innerHTML = `<tr><th class="select-col"><input type="checkbox" data-action="selectAllWalmartProductRows" ${visibleSelected ? "checked" : ""} /></th>${headers.map(renderWalmartProductHeaderCell).join("")}<th class="walmart-action-col">操作</th></tr>`;
  const walmartSelectAll = el.walmartProductThead.querySelector("[data-action='selectAllWalmartProductRows']");
  if (walmartSelectAll) walmartSelectAll.indeterminate = visibleSomeSelected && !visibleSelected;
  if (el.walmartProductDeleteSelectedBtn) el.walmartProductDeleteSelectedBtn.disabled = !(details.rows || []).some((row) => row.selected);
  if (!rows.length) {
    const message = (details.rows || []).length ? "没有匹配的商品明细" : "导入 Excel 后展示商品明细，可直接编辑。";
    el.walmartProductTbody.innerHTML = `<tr><td colspan="${headers.length + 2}" class="empty-table">${message}</td></tr>`;
    return;
  }
  el.walmartProductTbody.innerHTML = rows.map((row) => {
    const values = normalizeWalmartDetailRow(row.values, headers.length);
    return `
      <tr data-walmart-product-row="${row.id}">
        <td class="select-col"><input type="checkbox" data-action="selectWalmartProductRow" ${row.selected ? "checked" : ""} /></td>
        ${values.map((value, index) => `<td class="${walmartProductColumnClass(headers[index], index)}"><input class="walmart-cell-input" data-action="editWalmartProductCell" data-col="${index}" value="${escapeAttr(value)}" /></td>`).join("")}
        <td class="walmart-action-col"><button type="button" data-action="deleteWalmartProductRow">删除</button></td>
      </tr>
    `;
  }).join("");
}

function addWalmartProductRow() {
  const rows = state.walmartProductDetails.rows || [];
  const headers = normalizeWalmartDetailHeaders(state.walmartProductDetails.headers || []);
  rows.push({ id: Date.now() + Math.floor(Math.random() * 100000), selected: false, values: normalizeWalmartDetailRow([], headers.length) });
  state.walmartProductDetails.rows = rows;
  if (!state.walmartProductDetails.headers?.length) state.walmartProductDetails.headers = WALMART_DETAIL_FALLBACK_HEADERS;
  renderWalmartProductDetails();
  saveProgress();
  scheduleSharedProductDetailsSave("walmart");
}

function deleteSelectedWalmartProductRows() {
  const selectedCount = (state.walmartProductDetails.rows || []).filter((row) => row.selected).length;
  if (!selectedCount) return;
  if (!confirm(`确认删除已勾选的 ${selectedCount} 行沃尔玛商品明细？`)) return;
  state.walmartProductDetails.rows = (state.walmartProductDetails.rows || []).filter((row) => !row.selected);
  renderWalmartProductDetails();
  saveProgress();
  scheduleSharedProductDetailsSave("walmart", 0);
}

async function loadWalmartProductSeed() {
  if (hasMeaningfulWalmartDetails()) return;
  try {
    const response = await fetch("/walmart-product-details.seed.json", { cache: "no-store" });
    if (!response.ok) return;
    const payload = await response.json();
    const rows = Array.isArray(payload.rows) ? payload.rows : [];
    if (!rows.length) return;
    state.walmartProductDetails = {
      fileName: payload.fileName || "",
      headers: normalizeWalmartDetailHeaders(payload.headers || []),
      rows: rows.map((row, index) => ({
        id: Number(row.id) || Date.now() + index,
        values: normalizeWalmartDetailRow(row.values || [], normalizeWalmartDetailHeaders(payload.headers || []).length),
      })),
    };
    renderWalmartProductDetails();
    saveProgress();
    scheduleSharedProductDetailsSave("walmart", 0);
  } catch (error) {
    console.warn("load walmart product seed failed", error);
  }
}

function walmartShipmentLog(message) {
  if (!el.walmartShipmentLog) return;
  const time = new Date().toLocaleTimeString();
  el.walmartShipmentLog.textContent = `[${time}] ${message}\n${el.walmartShipmentLog.textContent}`;
}

function walmartHeaderIndex(name) {
  const headers = state.walmartProductDetails?.headers || [];
  return findWalmartHeaderIndex(headers, [name]);
}

function walmartProductValue(row, name) {
  const index = walmartHeaderIndex(name);
  return index >= 0 ? clean(row.values?.[index]) : "";
}

function findWalmartProductByLingxingSku(sku) {
  const target = normalizeMatchText(sku);
  if (!target) return null;
  return (state.walmartProductDetails?.rows || []).find((row) => normalizeMatchText(walmartProductValue(row, "领星SKU")) === target) || null;
}

function nextWalmartShipmentId() {
  return state.walmartShipmentRows.reduce((max, row) => Math.max(max, Number(row.id) || 0), -1) + 1;
}

function createWalmartShipmentRow(source = {}) {
  return {
    id: nextWalmartShipmentId(),
    selected: source.selected !== false,
    store: clean(source["客户"] || source.store || "沃尔玛"),
    site: clean(source["站点"] || source.site || ""),
    lingxingSku: clean(source["SKU"] || source.sku || source.lingxingSku),
    platformSku: clean(source.platformSku),
    productName: clean(source["产品名称"] || source.productName),
    quantity: number(source["数量"] ?? source.quantity),
    packQty: number(source["箱规"] ?? source.packQty),
    boxes: number(source["箱数"] ?? source.boxes),
    shipmentName: clean(source.shipmentName || source["货件名称"] || ""),
    status: "",
    productRowId: source.productRowId || null,
    productId: source.productId || "",
    productIdType: source.productIdType || "",
  };
}

function matchWalmartShipmentRows() {
  let matched = 0;
  state.walmartShipmentRows.forEach((row) => {
    const product = findWalmartProductByLingxingSku(row.lingxingSku);
    if (!product) {
      row.platformSku = "";
      row.productRowId = null;
      row.status = row.lingxingSku ? "未匹配商品明细" : "缺少领星 SKU";
      return;
    }
    row.productRowId = product.id;
    row.platformSku = walmartProductValue(product, "SKU");
    row.productId = walmartProductValue(product, "GTIN") || walmartProductValue(product, "UPC");
    row.productIdType = row.productId ? "GTIN" : "";
    row.productName = row.productName || walmartProductValue(product, "产品名称(SKU)") || walmartProductValue(product, "SPU三级名称");
    row.status = row.platformSku ? "已匹配" : "商品明细缺少平台 SKU";
    if (row.platformSku) matched += 1;
  });
  renderWalmartShipmentRows();
  saveProgress();
  walmartShipmentLog(`商品明细同步完成：${matched}/${state.walmartShipmentRows.length} 行已匹配平台 SKU`);
}

function importWalmartShipmentRows(rawRows, fileName = "") {
  state.walmartShipmentRows = (rawRows || []).map((row) => createWalmartShipmentRow(row));
  matchWalmartShipmentRows();
  walmartShipmentLog(`已导入 ${state.walmartShipmentRows.length} 行沃尔玛发货商品：${fileName || "手动数据"}`);
}

async function importWalmartShipmentFile(file) {
  if (!file) return;
  const ext = file.name.split(".").pop().toLowerCase();
  if (["xlsx", "xls"].includes(ext)) {
    await ensureXlsxLoaded();
    const buffer = await file.arrayBuffer();
    const workbook = XLSX.read(buffer, { type: "array", cellDates: false });
    const sheet = workbook.Sheets[workbook.SheetNames[0]];
    const rows = XLSX.utils.sheet_to_json(sheet, { defval: "" });
    importWalmartShipmentRows(rows, file.name);
    return;
  }
  const text = await file.text();
  const lines = text.split(/\r?\n/).filter(Boolean).map((line) => line.split(","));
  const headers = lines.shift() || [];
  const rows = lines.map((line) => Object.fromEntries(headers.map((header, index) => [header, line[index] || ""])));
  importWalmartShipmentRows(rows, file.name);
}

function renderWalmartShipmentConfig() {
  if (el.walmartReturnName) el.walmartReturnName.value = state.walmartShipmentConfig.returnName || "";
  if (el.walmartReturnPhone) el.walmartReturnPhone.value = state.walmartShipmentConfig.returnPhone || "";
  if (el.walmartReturnAddress1) el.walmartReturnAddress1.value = state.walmartShipmentConfig.returnAddress1 || "";
  if (el.walmartReturnCity) el.walmartReturnCity.value = state.walmartShipmentConfig.returnCity || "";
  if (el.walmartReturnState) el.walmartReturnState.value = state.walmartShipmentConfig.returnState || "";
  if (el.walmartReturnPostalCode) el.walmartReturnPostalCode.value = state.walmartShipmentConfig.returnPostalCode || "";
  if (el.walmartExpectedDeliveryDate) el.walmartExpectedDeliveryDate.value = state.walmartShipmentConfig.expectedDeliveryDate || "";
}

function renderWalmartWfsFilters() {
  const filters = state.walmartWfsFilters || {};
  const stores = Array.from(new Set((state.walmartShipmentRows || []).map((row) => clean(row.store)).filter(Boolean))).sort();
  if (el.walmartWfsStoreFilter) {
    const current = filters.store || "";
    el.walmartWfsStoreFilter.innerHTML = `<option value="">全部店铺</option>${stores.map((store) => `<option value="${escapeAttr(store)}">${escapeHtml(store)}</option>`).join("")}`;
    el.walmartWfsStoreFilter.value = current;
  }
  [
    ["walmartWfsMatchFilter", "match"],
    ["walmartWfsLocalStatus", "localStatus"],
    ["walmartWfsShipStatus", "shipStatus"],
    ["walmartWfsDiffFilter", "diff"],
    ["walmartWfsCreatedFrom", "createdFrom"],
    ["walmartWfsCreatedTo", "createdTo"],
    ["walmartWfsSearchType", "searchType"],
    ["walmartWfsSearch", "search"],
  ].forEach(([elementKey, stateKey]) => {
    if (el[elementKey]) el[elementKey].value = filters[stateKey] || (stateKey === "searchType" ? "msku" : "");
  });
}

function walmartWfsGroupKey(row) {
  return clean(row.shipmentName) || "未命名货件";
}

function buildWalmartWfsPreviewGroups() {
  const groups = new Map();
  (state.walmartShipmentRows || []).forEach((row) => {
    const key = walmartWfsGroupKey(row);
    if (!groups.has(key)) {
      groups.set(key, {
        id: key,
        shipmentName: key,
        store: clean(row.store) || "沃尔玛",
        country: clean(row.site).toLowerCase().includes("ca") ? "加拿大" : "美国",
        fcCode: "-",
        platformStatus: "待生成",
        localStatus: "草稿",
        shipStatus: "待生成",
        totalQty: 0,
        totalBoxes: 0,
        matched: 0,
        rows: [],
      });
    }
    const group = groups.get(key);
    group.rows.push(row);
    group.totalQty += number(row.quantity);
    group.totalBoxes += number(row.boxes);
    if (row.platformSku) group.matched += 1;
    if (clean(row.site)) group.country = clean(row.site).toLowerCase().includes("ca") ? "加拿大" : "美国";
  });
  return Array.from(groups.values()).map((group) => {
    const allMatched = group.rows.length > 0 && group.matched === group.rows.length;
    group.platformStatus = allMatched ? "已配对" : "未配对";
    group.localStatus = allMatched && group.totalQty > 0 ? "可创建" : "草稿";
    group.shipStatus = group.totalQty > 0 ? "已申报" : "待生成";
    return group;
  });
}

function filterWalmartWfsGroups(groups) {
  const filters = state.walmartWfsFilters || {};
  const search = normalizeMatchText(filters.search || "");
  return groups.filter((group) => {
    if (filters.store && group.store !== filters.store) return false;
    if (filters.match === "matched" && group.matched !== group.rows.length) return false;
    if (filters.match === "unmatched" && group.matched === group.rows.length) return false;
    if (filters.localStatus === "ready" && group.localStatus !== "可创建") return false;
    if (filters.localStatus === "draft" && group.localStatus !== "草稿") return false;
    if (filters.shipStatus === "declared" && group.shipStatus !== "已申报") return false;
    if (filters.shipStatus === "pending" && group.shipStatus !== "待生成") return false;
    if (filters.diff === "boxless" && group.totalBoxes > 0) return false;
    if (filters.diff === "qtyless" && group.totalQty > 0) return false;
    if (!search) return true;
    if (filters.searchType === "shipment") return normalizeMatchText(group.shipmentName).includes(search);
    if (filters.searchType === "gtin") {
      return group.rows.some((row) => normalizeMatchText(row.productId).includes(search));
    }
    return group.rows.some((row) => normalizeMatchText(`${row.platformSku} ${row.lingxingSku}`).includes(search));
  });
}

function renderWalmartWfsPreview() {
  if (!el.walmartWfsPreviewTbody) return;
  const allGroups = buildWalmartWfsPreviewGroups();
  const groups = filterWalmartWfsGroups(allGroups);
  if (el.walmartWfsSummary) {
    const qty = groups.reduce((sum, group) => sum + group.totalQty, 0);
    const boxes = groups.reduce((sum, group) => sum + group.totalBoxes, 0);
    el.walmartWfsSummary.textContent = `共 ${groups.length}/${allGroups.length} 个货件，申报 ${qty} 件，${boxes || 0} 箱。`;
  }
  if (!groups.length) {
    el.walmartWfsPreviewTbody.innerHTML = `<tr><td colspan="9" class="empty-table">${allGroups.length ? "没有符合筛选条件的货件。" : "导入商品后展示货件预览。"}</td></tr>`;
    return;
  }
  el.walmartWfsPreviewTbody.innerHTML = groups.map((group) => {
    const expanded = Boolean(state.walmartWfsExpanded[group.id]);
    const detailRows = expanded ? `
      <tr class="walmart-wfs-detail-row">
        <td colspan="9">
          <table class="walmart-wfs-inner-table">
            <thead><tr><th>MSKU</th><th>GTIN码</th><th>品名/SKU</th><th>申报量</th><th>箱数</th><th>配对状态</th></tr></thead>
            <tbody>
              ${group.rows.map((row) => `
                <tr>
                  <td>${escapeHtml(row.platformSku || "-")}</td>
                  <td>${escapeHtml(row.productId || "-")}</td>
                  <td>${escapeHtml(row.productName || row.lingxingSku || "-")}<span>${escapeHtml(row.lingxingSku || "")}</span></td>
                  <td>${escapeHtml(row.quantity || 0)}</td>
                  <td>${escapeHtml(row.boxes || "-")}</td>
                  <td><span class="pill ${row.platformSku ? "ok" : "warn"}">${row.platformSku ? "配对" : "未配对"}</span></td>
                </tr>
              `).join("")}
            </tbody>
          </table>
        </td>
      </tr>
    ` : "";
    return `
      <tr class="walmart-wfs-group-row">
        <td><strong>${escapeHtml(group.shipmentName)}</strong><span>本地预览</span></td>
        <td>${escapeHtml(group.store)}</td>
        <td>${escapeHtml(group.country)}</td>
        <td>${escapeHtml(group.fcCode)}</td>
        <td><span class="pill ${group.platformStatus === "已配对" ? "ok" : "warn"}">${escapeHtml(group.platformStatus)}</span></td>
        <td>${escapeHtml(group.totalQty)}</td>
        <td>${escapeHtml(group.rows.length)}</td>
        <td>${escapeHtml(group.totalBoxes || "-")}</td>
        <td>
          <button type="button" data-action="toggleWalmartWfsGroup" data-group="${escapeAttr(group.id)}">${expanded ? "收起" : `展开(${group.rows.length})`}</button>
          <button type="button" data-action="focusWalmartWfsGroup" data-group="${escapeAttr(group.id)}">定位</button>
        </td>
      </tr>
      ${detailRows}
    `;
  }).join("");
}

function renderWalmartShipmentRows() {
  if (!el.walmartShipmentTbody) return;
  const rows = state.walmartShipmentRows || [];
  if (!rows.length) {
    el.walmartShipmentTbody.innerHTML = `<tr><td colspan="9" class="empty-table">导入发货测试表后，系统会用表格 SKU 匹配商品明细里的领星 SKU，并提交平台 SKU 创建沃尔玛货件。</td></tr>`;
    if (el.walmartShipmentSelectAll) el.walmartShipmentSelectAll.checked = false;
    if (el.walmartShipmentCreateBtn) el.walmartShipmentCreateBtn.disabled = true;
    renderWalmartWfsFilters();
    renderWalmartWfsPreview();
    return;
  }
  if (el.walmartShipmentSelectAll) {
    el.walmartShipmentSelectAll.checked = rows.every((row) => row.selected);
    el.walmartShipmentSelectAll.indeterminate = rows.some((row) => row.selected) && !el.walmartShipmentSelectAll.checked;
  }
  if (el.walmartShipmentCreateBtn) {
    el.walmartShipmentCreateBtn.disabled = !rows.some((row) => row.selected && row.platformSku && row.quantity > 0);
  }
  el.walmartShipmentTbody.innerHTML = rows.map((row) => `
    <tr data-walmart-shipment-row="${row.id}">
      <td><input type="checkbox" data-action="toggleWalmartShipmentRow" ${row.selected ? "checked" : ""} /></td>
      <td><input class="walmart-cell-input" data-action="editWalmartShipment" data-field="store" value="${escapeAttr(row.store)}" /></td>
      <td>
        <input class="walmart-cell-input" data-action="editWalmartShipment" data-field="lingxingSku" value="${escapeAttr(row.lingxingSku)}" />
        <input class="walmart-cell-input muted-input" data-action="editWalmartShipment" data-field="productName" value="${escapeAttr(row.productName)}" />
      </td>
      <td><input class="walmart-cell-input" data-action="editWalmartShipment" data-field="platformSku" value="${escapeAttr(row.platformSku)}" /></td>
      <td><input class="walmart-cell-input" type="number" data-action="editWalmartShipment" data-field="quantity" value="${escapeAttr(row.quantity)}" /></td>
      <td><input class="walmart-cell-input" type="number" data-action="editWalmartShipment" data-field="packQty" value="${escapeAttr(row.packQty)}" /></td>
      <td><input class="walmart-cell-input" type="number" data-action="editWalmartShipment" data-field="boxes" value="${escapeAttr(row.boxes)}" /></td>
      <td><input class="walmart-cell-input" data-action="editWalmartShipment" data-field="shipmentName" value="${escapeAttr(row.shipmentName)}" placeholder="同名合并为一个货件" /></td>
      <td><span class="pill ${row.status === "已匹配" ? "ok" : "warn"}">${escapeHtml(row.status || "待同步")}</span></td>
      <td><button type="button" data-action="deleteWalmartShipmentRow">删除</button></td>
    </tr>
  `).join("");
  renderWalmartWfsFilters();
  renderWalmartWfsPreview();
}

function buildWalmartShipmentGroups() {
  const groups = new Map();
  state.walmartShipmentRows
    .filter((row) => row.selected && row.platformSku && row.quantity > 0)
    .forEach((row) => {
      const name = row.shipmentName || "未命名货件";
      if (!groups.has(name)) groups.set(name, { shipmentName: name, rows: [], items: [], totalQty: 0, boxes: 0 });
      const group = groups.get(name);
      group.rows.push(row);
      group.items.push({
        sku: row.platformSku,
        lingxingSku: row.lingxingSku,
        quantity: row.quantity,
        productName: row.productName,
        packQty: row.packQty,
        boxes: row.boxes,
        productId: row.productId || "",
        productIdType: row.productIdType || "",
      });
      group.totalQty += number(row.quantity);
      group.boxes += number(row.boxes);
    });
  return [...groups.values()];
}

async function createWalmartShipments() {
  matchWalmartShipmentRows();
  const groups = buildWalmartShipmentGroups();
  if (!groups.length) {
    alert("没有可创建的沃尔玛货件：请先勾选已匹配平台 SKU 且数量大于 0 的行。");
    return;
  }
  const payload = {
    shipments: groups,
    returnAddress: {
      name: clean(state.walmartShipmentConfig.returnName),
      phone: clean(state.walmartShipmentConfig.returnPhone),
      address1: clean(state.walmartShipmentConfig.returnAddress1),
      city: clean(state.walmartShipmentConfig.returnCity),
      state: clean(state.walmartShipmentConfig.returnState),
      postalCode: clean(state.walmartShipmentConfig.returnPostalCode),
      country: "USA",
    },
    expectedDeliveryDate: clean(state.walmartShipmentConfig.expectedDeliveryDate),
  };
  try {
    walmartShipmentLog(`开始提交 ${groups.length} 个沃尔玛货件`);
    const response = await fetch("/api/walmart/shipments/create", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
    const data = await response.json();
    if (!response.ok || data.error) throw new Error(data.error || response.statusText);
    walmartShipmentLog(`创建请求完成：${JSON.stringify(data.results || data, null, 2)}`);
    alert("沃尔玛货件创建请求已完成，详情见日志。");
  } catch (error) {
    walmartShipmentLog(`创建失败：${error.message}`);
    alert(`沃尔玛货件创建失败：${error.message}`);
  }
}

function renderListingRows() {
  if (!el.listingTbody) return;
  if (el.listingStatus) {
    const ready = state.listingRows.filter((row) => row.draft && !row.error).length;
    const done = state.listingRows.filter((row) => row.status === "已上架").length;
    el.listingStatus.textContent = `${state.listingRows.length} 个 SKU · ${ready} 个草稿 · ${done} 个已上架`;
  }
  if (el.listingSyncBtn) el.listingSyncBtn.disabled = state.listingRows.length === 0;
  if (el.listingPublishBtn) el.listingPublishBtn.disabled = !state.listingRows.some((row) => row.draft && row.status !== "已上架");
  if (!state.listingRows.length) {
    el.listingTbody.innerHTML = `<tr><td colspan="12" class="empty-table">添加 SKU 后开始同步领星产品详情</td></tr>`;
    return;
  }
  el.listingTbody.innerHTML = state.listingRows.map((row) => {
    const result = row.permalink
      ? `<a href="${escapeAttr(row.permalink)}" target="_blank" rel="noreferrer">${escapeHtml(row.itemId || "查看 Listing")}</a>`
      : escapeHtml(formatListingSyncError(row.result || row.error || "-"));
    const categoryCandidates = Array.isArray(row.categoryCandidates) && row.categoryCandidates.length
      ? `<select data-action="selectListingCategory">
          <option value="">选择候选类目</option>
          ${row.categoryCandidates.map((item) => `<option value="${escapeAttr(item.categoryId)}" ${item.categoryId === row.categoryId ? "selected" : ""}>${escapeHtml(item.categoryId)} · ${escapeHtml(item.categoryName || item.domainName || "")}</option>`).join("")}
        </select>`
      : "";
    const requiredAttrs = Array.isArray(row.categoryRequired) && row.categoryRequired.length
      ? `<small>必填属性：${escapeHtml(row.categoryRequired.map((item) => `${item.id}/${item.name}`).join("、"))}</small>`
      : "";
    return `
      <tr data-listing-row="${row.id}">
        <td>
          <input data-action="editListingSku" value="${escapeAttr(row.sku)}" />
          <textarea data-action="editListingTitle" rows="2" placeholder="同步后自动填充">${escapeHtml(row.title || "")}</textarea>
        </td>
        <td>${row.imageCount ? `${row.imageCount} 张` : "-"}</td>
        <td>
          <input data-action="editListingCategory" value="${escapeAttr(row.categoryId || "")}" placeholder="自动预测" />
          <button type="button" data-action="searchListingCategory">查类目</button>
          ${categoryCandidates}
          ${requiredAttrs}
        </td>
        <td><input data-action="editListingPrice" type="number" step="0.01" min="0" value="${escapeAttr(row.price || "")}" /></td>
        <td><input data-action="editListingQty" type="number" min="0" value="${escapeAttr(row.quantity || "")}" placeholder="可空" /></td>
        <td><input data-action="editListingLength" inputmode="decimal" value="${escapeAttr(formatDimensionInputValue(row, "length"))}" placeholder="cm" /></td>
        <td><input data-action="editListingWidth" inputmode="decimal" value="${escapeAttr(formatDimensionInputValue(row, "width"))}" placeholder="cm" /></td>
        <td><input data-action="editListingHeight" inputmode="decimal" value="${escapeAttr(formatDimensionInputValue(row, "height"))}" placeholder="cm" /></td>
        <td><input data-action="editListingWeight" inputmode="decimal" value="${escapeAttr(row.weight || "")}" placeholder="kg" /></td>
        <td><span class="pill ${row.status === "已上架" ? "ok" : row.error ? "err" : ""}">${escapeHtml(row.status || "待同步")}</span></td>
        <td>${result}</td>
        <td><button type="button" data-action="deleteListingRow">删除</button></td>
      </tr>
    `;
  }).join("");
}

function renderMercadoListings() {
  if (!el.mercadoListingTbody) return;
  if (!state.mercadoListings.length) {
    el.mercadoListingTbody.innerHTML = `<tr><td colspan="7" class="empty-table">点击“刷新 Listing”读取美客多真实列表</td></tr>`;
    return;
  }
  el.mercadoListingTbody.innerHTML = state.mercadoListings.map((item) => {
    if (item.error) {
      return `<tr><td>${escapeHtml(item.id || "-")}</td><td colspan="6">${escapeHtml(item.error)}</td></tr>`;
    }
    const link = item.permalink
      ? `<a href="${escapeAttr(item.permalink)}" target="_blank" rel="noreferrer">${escapeHtml(item.id || "-")}</a>`
      : escapeHtml(item.id || "-");
    return `
      <tr>
        <td><strong>${link}</strong><small>${escapeHtml(item.sku || "-")}${item.parentId ? ` · 父 ${escapeHtml(item.parentId)}` : ""}</small></td>
        <td>${escapeHtml(item.title || "-")}</td>
        <td>${escapeHtml(item.currencyId || "")} ${escapeHtml(item.price || "-")}</td>
        <td>${escapeHtml(item.quantity ?? "-")}<small>已售 ${escapeHtml(item.soldQuantity ?? 0)}</small></td>
        <td><span class="pill">${escapeHtml(item.status || "-")}</span></td>
        <td>${escapeHtml(item.mlcode || "-")}</td>
        <td><span>${escapeHtml(item.package?.dimensions || "-")}</span><small>${escapeHtml(item.package?.weight || "")}</small></td>
      </tr>
    `;
  }).join("");
}

async function loadMercadoListings() {
  if (!el.mercadoListingTbody) return;
  const store = el.mercadoListingStore?.value || el.listingStore?.value || "dgyz";
  const query = el.mercadoListingQuery?.value?.trim() || "";
  el.mercadoListingRefreshBtn.disabled = true;
  el.mercadoListingTbody.innerHTML = `<tr><td colspan="7" class="empty-table">正在读取美客多真实 Listing...</td></tr>`;
  try {
    const qs = new URLSearchParams({ store, query, limit: "30" });
    const response = await fetch(`/api/listing/mercado-listings?${qs.toString()}`);
    const data = await response.json();
    if (!response.ok || !data.ok) throw new Error(data.error || "读取 Listing 失败");
    state.mercadoListings = data.items || [];
    renderMercadoListings();
    listingLog(`已读取 ${state.mercadoListings.length} 个美客多真实 Listing`);
  } catch (error) {
    state.mercadoListings = [];
    el.mercadoListingTbody.innerHTML = `<tr><td colspan="7" class="empty-table">读取失败：${escapeHtml(error.message)}</td></tr>`;
    listingLog(`美客多 Listing 读取失败：${error.message}`);
  } finally {
    el.mercadoListingRefreshBtn.disabled = false;
  }
}

async function loadListingCategoryAttributes(row) {
  if (!row?.categoryId) return;
  const response = await fetch(`/api/listing/category-attributes?categoryId=${encodeURIComponent(row.categoryId)}`);
  const data = await response.json();
  if (!response.ok || !data.ok) throw new Error(data.error || "读取类目属性失败");
  row.categoryRequired = data.required || [];
}

async function searchListingCategory(row) {
  if (!row) return;
  const query = clean(row.title) || clean(row.sku);
  if (!query) {
    alert("请先填写标题或 SKU，再查类目。");
    return;
  }
  row.status = "查询类目中";
  renderListingRows();
  try {
    const qs = new URLSearchParams({ siteId: el.listingSite?.value || "MLM", q: query, limit: "8" });
    const response = await fetch(`/api/listing/categories?${qs.toString()}`);
    const data = await response.json();
    if (!response.ok || !data.ok) throw new Error(data.error || "类目查询失败");
    row.categoryCandidates = data.categories || [];
    if (!row.categoryId && row.categoryCandidates.length === 1) row.categoryId = row.categoryCandidates[0].categoryId;
    if (!row.categoryId && row.categoryCandidates.length) row.categoryId = row.categoryCandidates[0].categoryId;
    if (row.categoryId) await loadListingCategoryAttributes(row);
    row.status = row.draft ? "草稿已生成" : "待生成草稿";
    listingLog(`${row.sku || row.title} 类目候选 ${row.categoryCandidates.length} 个`);
  } catch (error) {
    row.status = "类目查询失败";
    row.error = error.message;
    listingLog(`类目查询失败：${error.message}`);
  } finally {
    renderListingRows();
    saveProgress();
  }
}

async function syncListingDrafts() {
  const skus = state.listingRows.map((row) => row.sku).filter(Boolean);
  if (!skus.length) return;
  const store = el.listingStore?.value || "dgyz";
  listingLog(`开始从领星同步 ${skus.length} 个 SKU 的产品详情`);
  el.listingSyncBtn.disabled = true;
  try {
    const response = await fetch("/api/listing/drafts", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({
        store,
        siteId: el.listingSite?.value || "MLM",
        defaultQuantity: clean(el.listingDefaultQty?.value),
        defaultPrice: number(el.listingDefaultPrice?.value) || 0,
        rows: state.listingRows.map((row) => ({
          sku: row.sku,
          title: row.title,
          categoryId: extractMercadoCategoryId(row.categoryId),
          price: row.price,
          currencyId: row.currencyId,
          quantity: clean(row.quantity),
          condition: row.condition,
          listingTypeId: row.listingTypeId,
          brand: row.brand,
          model: row.model,
          images: row.images,
          description: row.description,
          length: row.length || formatDimensionInputValue(row, "length"),
          width: row.width || formatDimensionInputValue(row, "width"),
          height: row.height || formatDimensionInputValue(row, "height"),
          weight: row.weight,
          attributes: row.attributes || [],
        })),
      }),
    });
    const data = await response.json();
    if (!response.ok || !data.ok) throw new Error(data.error || "同步失败");
    for (const item of data.results || []) {
      const row = state.listingRows.find((entry) => String(entry.sku || "").toUpperCase() === String(item.sku).toUpperCase());
      if (!row) continue;
      if (item.error) {
        Object.assign(row, { status: "同步失败", error: item.error, result: formatListingSyncError(item.error), draft: null });
        listingLog(`SKU ${item.sku} 同步失败：${item.error}`);
      } else {
        Object.assign(row, {
          title: item.title || row.title,
          categoryId: item.categoryId || row.categoryId,
          price: item.price || row.price,
          quantity: item.quantity || row.quantity || "",
          imageCount: item.imageCount || 0,
          dimensions: item.dimensions || "",
          ...splitListingDimensions(item.dimensions || ""),
          weight: item.weight || "",
          currencyId: row.currencyId || "USD",
          status: "草稿已生成",
          result: "等待发布",
          error: "",
          draft: item.draft,
        });
      }
    }
    listingLog("领星产品详情同步完成");
    saveProgress();
  } catch (error) {
    listingLog(`同步失败：${error.message}`);
    alert(`同步失败：${error.message}`);
  } finally {
    renderListingRows();
  }
}

async function publishListings() {
  const rows = state.listingRows.filter((row) => row.draft && row.status !== "已上架");
  if (!rows.length) return;
  if (!confirm(`将自动上架 ${rows.length} 个 SKU。确认调用 Mercado 官方 API 发布？`)) return;
  const store = el.listingStore?.value || "dgyz";
  for (const row of rows) {
    row.draft.title = row.title || row.draft.title;
    row.draft.category_id = extractMercadoCategoryId(row.categoryId) || row.draft.category_id;
    row.draft.price = number(row.price) || row.draft.price;
    if (clean(row.quantity)) row.draft.available_quantity = number(row.quantity);
    else if (row.draft.available_quantity !== undefined) delete row.draft.available_quantity;
    row.status = "发布中";
  }
  renderListingRows();
  listingLog(`开始发布 ${rows.length} 个 Listing`);
  el.listingPublishBtn.disabled = true;
  try {
    const response = await fetch("/api/listing/publish", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ store, rows: rows.map((row) => ({ sku: row.sku, draft: row.draft })) }),
    });
    const data = await response.json();
    if (!response.ok || !data.ok) throw new Error(data.error || "发布失败");
    for (const item of data.results || []) {
      const row = state.listingRows.find((entry) => String(entry.sku || "").toUpperCase() === String(item.sku).toUpperCase());
      if (!row) continue;
      if (item.error) {
        Object.assign(row, { status: "发布失败", error: item.error, result: item.error });
      } else {
        Object.assign(row, { status: "已上架", itemId: item.itemId, permalink: item.permalink, result: item.itemId || "已上架", error: "" });
      }
    }
    listingLog("自动上架请求完成");
    saveProgress();
  } catch (error) {
    listingLog(`发布失败：${error.message}`);
    alert(`发布失败：${error.message}`);
  } finally {
    renderListingRows();
  }
}

el.importBtn.addEventListener("click", () => el.fileInput.click());

el.fileInput.addEventListener("change", async (event) => {
  const file = event.target.files?.[0];
  if (!file) return;
  try {
    await handleFile(file);
  } catch (error) {
    log(`读取失败：${error.message}`);
  }
});

el.platformSyncBtn.addEventListener("click", syncPlatformData);
el.downloadLabelsBtn.addEventListener("click", downloadSelectedLabels);
el.addRowBtn.addEventListener("click", addManualRow);
if (el.deleteSelectedRowsBtn) el.deleteSelectedRowsBtn.addEventListener("click", deleteSelectedShipmentRows);
el.exportBtn.addEventListener("click", exportTable);
el.clearProgressBtn.addEventListener("click", () => {
  if (!confirm("确认清空当前上传、同步和勾选进度？")) return;
  localStorage.removeItem("mlShipmentProgress");
  state.rows = [];
  state.lookups.clear();
  state.fileName = "";
  el.fileName.textContent = "未导入";
  el.fileInput.value = "";
  renderRows();
  log("已清空当前进度");
});
el.createBtn.addEventListener("click", createInbounds);
if (el.walmartSplitForm) {
  el.walmartSplitForm.addEventListener("submit", splitWalmartLabels);
}
if (el.clearGeneratedBtn) {
  el.clearGeneratedBtn.addEventListener("click", () => {
    if (!confirm("确认清空已生成货件记录？不会删除本地已下载文件。")) return;
    state.createdShipments = [];
    renderGeneratedShipments();
    saveProgress();
    log("已清空生成记录");
  });
}
if (el.batchCompleteGeneratedBtn) {
  el.batchCompleteGeneratedBtn.addEventListener("click", batchCompleteGeneratedShipments);
}
if (el.batchExportMaterialsBtn) {
  el.batchExportMaterialsBtn.addEventListener("click", batchExportShipmentMaterials);
}

if (el.generatedShipments) {
  el.generatedShipments.addEventListener("click", async (event) => {
    const button = event.target.closest("button");
    if (!button) return;
    if (button.dataset.action === "copyBackendLink") {
      const text = button.dataset.copy || "";
      if (!text) return;
      await navigator.clipboard.writeText(text);
      const oldText = button.textContent;
      button.textContent = "已复制";
      setTimeout(() => { button.textContent = oldText; }, 900);
      return;
    }
    const item = state.createdShipments[Number(button.dataset.index)];
    if (!item) return;
    try {
      if (button.dataset.action === "downloadGenerated") {
        if (button.dataset.fileType === "product_label") {
          await downloadGeneratedSkuLabels(item);
        } else {
          await downloadOutputFiles(item.files || [], button.dataset.fileType);
        }
      }
      if (button.dataset.action === "completeGenerated") {
        button.disabled = true;
        await completeGeneratedShipment(Number(button.dataset.index));
      }
      if (button.dataset.action === "exportMaterials") {
        button.disabled = true;
        await exportShipmentMaterials(Number(button.dataset.index));
      }
      if (button.dataset.action === "openMaterialsFolder") {
        button.disabled = true;
        await openMaterialsFolder(Number(button.dataset.index));
        button.disabled = false;
      }
    } catch (error) {
      log(`货件操作失败：${error.message}`);
      renderGeneratedShipments();
    }
  });
  el.generatedShipments.addEventListener("change", (event) => {
    const target = event.target;
    if (target.dataset.action !== "generatedDate") return;
    const item = state.createdShipments[Number(target.dataset.index)];
    if (!item) return;
    if (target.dataset.kind === "listing") {
      item.listingDate = target.value;
      saveProgress();
      log(`已更新 ${item.shipmentName} 的预计上架时间：${target.value}`);
      return;
    }
    item.traceability = item.traceability || {};
    const value = `${target.value}T00:00:00.000Z`;
    if (target.dataset.kind === "arrival") item.traceability.arrival_date_from = value;
    if (target.dataset.kind === "warehouse") item.traceability.arrival_date_to = value;
    saveProgress();
    log(`已更新 ${item.shipmentName} 的${target.dataset.kind === "arrival" ? "到港" : "送仓"}日期选择`);
  });
}

if (el.manageRefreshBtn) {
  el.manageRefreshBtn.addEventListener("click", loadManagedShipments);
}

if (el.manageQuery) {
  el.manageQuery.addEventListener("keydown", (event) => {
    if (event.key === "Enter") loadManagedShipments();
  });
}

if (el.manageStatus) {
  el.manageStatus.addEventListener("change", loadManagedShipments);
}

if (el.managedTbody) {
  el.managedTbody.addEventListener("click", async (event) => {
    const button = event.target.closest("button");
    if (!button) return;
    const action = button.dataset.action;
    const row = state.managedShipments[Number(button.dataset.index)];
    const raw = row?.raw || {};
    const inboundId = pickInboundValue(raw, ["id", "inbound_id", "inboundId", "shipment_id"]);
    const localShipment = row ? createdShipmentByInbound(inboundId, row.store) : null;
    if (action === "toggleManagedDetails") {
      if (!row) return;
      row.expanded = !row.expanded;
      if (row.expanded && !row.detailsItems && !row.detailsLoading) {
        loadManagedDetails(row, Number(button.dataset.index));
      } else {
        renderManagedShipments();
      }
      return;
    }
    if (action === "downloadManagedDetailSku") {
      if (!row) return;
      await downloadManagedDetailSku(row);
      return;
    }
    if (action === "downloadManagedSku") {
      if (!localShipment) {
        if (row?.detailsItems?.length) {
          await downloadManagedDetailSku(row);
          return;
        }
        alert("该货件没有本地 SKU 标签数据。请先点“同步货件明细”抓取明细，或通过本工具预生成/完成该货件后再下载。");
        return;
      }
      await downloadGeneratedSkuLabels(localShipment);
      return;
    }
    if (action === "downloadManagedBoxes") {
      if (!row || !inboundId) return;
      const previous = button.textContent;
      button.disabled = true;
      button.textContent = "生成中";
      showBusy(`正在生成 ${row.storeLabel || row.store} inbound ${inboundId} 外箱标...`);
      try {
        try {
          const params = new URLSearchParams({ store: row.store, id: inboundId });
          const detailResponse = await fetch(`/api/manage/inbound-details?${params.toString()}`);
          const detailData = await detailResponse.json();
          if (!detailResponse.ok) throw new Error(detailData.error || "箱数读取失败");
          row.detailRaw = detailData.detail;
          row.detailsItems = normalizeManagedDetails(detailData.detail);
          if (!row.detailsItems.length && localShipment) row.detailsItems = localShipmentDetailItems(localShipment);
          updateManagedRowBoxes(row, detailData.boxes || detailData.detail?.boxes || managedDetailBoxCount(row.detailRaw));
        } catch (error) {
          log(`外箱标下载前读取明细失败，改用现有箱数继续：${error.message}`);
        }
        let boxCount = number(row.boxes) || managedDetailBoxCount(row.detailRaw) || number(localShipment?.boxes) || 0;
        if (!boxCount) throw new Error("未能从后台读取到箱数，请先检查该货件是否已准备箱/袋信息");
        renderManagedShipments();
        const response = await fetch("/api/manage/box-labels", {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: JSON.stringify({ store: row.store, inboundId, boxes: boxCount }),
        });
        const data = await response.json();
        if (!response.ok) throw new Error(data.error || "外箱标下载失败");
        updateManagedRowBoxes(row, data.boxes || boxCount);
        if (localShipment) {
          const existing = (localShipment.files || []).filter((file) => file.type !== "volume_label" && file.type !== "volume_label_pdf");
          localShipment.files = existing.concat(data.files || []);
          localShipment.boxes = data.boxes || boxCount;
          saveProgress();
        }
        await downloadOutputFiles(data.files || [], "volume_label_pdf");
        log(`${row.storeLabel || row.store} inbound ${inboundId} 外箱标已生成：${data.boxes || boxCount} 箱`);
      } catch (error) {
        alert(error.message);
        log(`外箱标下载失败：${error.message}`);
      } finally {
        hideBusy();
        button.disabled = false;
        button.textContent = previous;
      }
      return;
    }
    if (action === "exportManagedMaterials") {
      await exportManagedMaterials(row, Number(button.dataset.index), button);
      return;
    }
    if (action === "cancelManagedInbound") {
      if (!row || !inboundId) return;
      if (!confirm(`确认取消货件 ${inboundId}？此操作会提交到 Mercado 后台。`)) return;
      const previous = button.textContent;
      button.disabled = true;
      button.textContent = "取消中";
      try {
        const response = await fetch("/api/manage/cancel-inbound", {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: JSON.stringify({ store: row.store, inboundId }),
        });
        const data = await response.json();
        if (!response.ok || data.ok === false) throw new Error(data.error || data.message || "取消货件失败");
        state.managedShipments = state.managedShipments.filter((item) => item !== row);
        renderManagedShipments();
        log(`${row.storeLabel || row.store} inbound ${inboundId} 已取消`);
      } catch (error) {
        alert(`取消货件失败：${error.message}`);
        log(`取消货件失败：${error.message}`);
        button.disabled = false;
        button.textContent = previous;
      }
      return;
    }
    if (action === "copyManaged" || action === "copyManagedLink") {
      const text = button.dataset.copy || "";
      if (!text) return;
      await navigator.clipboard.writeText(text);
      const oldText = button.textContent;
      button.textContent = "已复制";
      setTimeout(() => { button.textContent = action === "copyManaged" ? COPY_ICON : oldText; }, 900);
    }
  });
}

document.querySelectorAll(".tab").forEach((button) => {
  button.addEventListener("click", () => switchTab(button.dataset.tab));
});

document.querySelectorAll("[data-platform-toggle]").forEach((button) => {
  button.addEventListener("click", () => {
    const menu = document.querySelector(`[data-platform-menu="${button.dataset.platformToggle}"]`);
    if (!menu) return;
    const collapsed = menu.classList.toggle("collapsed");
    button.classList.toggle("expanded", !collapsed);
    button.setAttribute("aria-expanded", String(!collapsed));
  });
});

document.querySelectorAll(".platform-subtab").forEach((button) => {
  button.addEventListener("click", () => switchModule(button.dataset.module));
});

if (el.listingImportBtn) {
  el.listingImportBtn.addEventListener("click", () => {
    el.listingFileInput?.click();
  });
}
if (el.listingFileInput) {
  el.listingFileInput.addEventListener("change", async (event) => {
    try { await importListingFile(event.target.files?.[0]); }
    catch (error) { alert(error.message); listingLog(`导入失败：${error.message}`); }
    finally { event.target.value = ""; }
  });
}
if (el.listingTemplateBtn) {
  el.listingTemplateBtn.addEventListener("click", async () => {
    const oldText = el.listingTemplateBtn.textContent;
    el.listingTemplateBtn.disabled = true;
    el.listingTemplateBtn.textContent = "正在生成模板...";
    listingLog("正在生成美客多上架模板，请稍等");
    try {
      await downloadListingTemplate();
    } catch (error) {
      alert(`模板生成失败：${error.message}`);
      listingLog(`模板生成失败：${error.message}`);
    } finally {
      el.listingTemplateBtn.disabled = false;
      el.listingTemplateBtn.textContent = oldText;
    }
  });
}
if (el.listingCategorySyncBtn) {
  el.listingCategorySyncBtn.addEventListener("click", syncListingCategoryCache);
  refreshListingCategoryCacheStatus();
}
if (el.listingAddBtn) {
  el.listingAddBtn.addEventListener("click", () => {
    addEmptyListingRow();
  });
}
if (el.listingSyncBtn) el.listingSyncBtn.addEventListener("click", syncListingDrafts);
if (el.listingPublishBtn) el.listingPublishBtn.addEventListener("click", publishListings);
if (el.mercadoListingRefreshBtn) el.mercadoListingRefreshBtn.addEventListener("click", loadMercadoListings);
if (el.mercadoListingQuery) {
  el.mercadoListingQuery.addEventListener("keydown", (event) => {
    if (event.key === "Enter") loadMercadoListings();
  });
}
if (el.listingClearBtn) {
  el.listingClearBtn.addEventListener("click", () => {
    if (!state.listingRows.length || confirm("确认清空上架表？")) {
      state.listingRows = [];
      renderListingRows();
      saveProgress();
      listingLog("已清空上架表");
    }
  });
}
if (el.listingTbody) {
  el.listingTbody.addEventListener("click", async (event) => {
    const button = event.target.closest("button[data-action]");
    if (!button) return;
    const rowEl = button.closest("tr[data-listing-row]");
    const id = Number(rowEl?.dataset.listingRow);
    const row = state.listingRows.find((item) => item.id === id);
    if (button.dataset.action === "deleteListingRow") {
      state.listingRows = state.listingRows.filter((item) => item.id !== id);
      renderListingRows();
      saveProgress();
      listingLog("已删除 1 行上架 SKU");
      return;
    }
    if (button.dataset.action === "searchListingCategory") {
      await searchListingCategory(row);
    }
  });
  el.listingTbody.addEventListener("input", (event) => {
    const rowEl = event.target.closest("tr[data-listing-row]");
    const row = state.listingRows.find((item) => item.id === Number(rowEl?.dataset.listingRow));
    if (!row) return;
    const action = event.target.dataset.action;
    if (action === "editListingSku") row.sku = event.target.value.trim();
    if (action === "editListingTitle") row.title = event.target.value;
    if (action === "editListingCategory") row.categoryId = extractMercadoCategoryId(event.target.value);
    if (action === "editListingPrice") row.price = event.target.value;
    if (action === "editListingQty") row.quantity = clean(event.target.value) ? number(event.target.value) : "";
    if (action === "editListingLength") row.length = event.target.value.trim();
    if (action === "editListingWidth") row.width = event.target.value.trim();
    if (action === "editListingHeight") row.height = event.target.value.trim();
    if (action === "editListingWeight") row.weight = event.target.value.trim();
    if (row.draft) {
      row.draft.title = row.title || row.draft.title;
      row.draft.category_id = extractMercadoCategoryId(row.categoryId) || row.draft.category_id;
      row.draft.price = number(row.price) || row.draft.price;
      if (clean(row.quantity)) row.draft.available_quantity = number(row.quantity);
      else if (row.draft.available_quantity !== undefined) delete row.draft.available_quantity;
    }
    saveProgress();
  });
  el.listingTbody.addEventListener("change", async (event) => {
    const rowEl = event.target.closest("tr[data-listing-row]");
    const row = state.listingRows.find((item) => item.id === Number(rowEl?.dataset.listingRow));
    if (!row) return;
    if (event.target.dataset.action === "selectListingCategory") {
      row.categoryId = extractMercadoCategoryId(event.target.value);
      if (row.draft) row.draft.category_id = row.categoryId;
      try { await loadListingCategoryAttributes(row); }
      catch (error) { listingLog(`读取类目属性失败：${error.message}`); }
      renderListingRows();
      saveProgress();
    }
  });
}

if (el.walmartProductImportBtn) {
  el.walmartProductImportBtn.addEventListener("click", () => el.walmartProductFileInput?.click());
}
if (el.mercadoProductImportBtn) {
  el.mercadoProductImportBtn.addEventListener("click", () => el.mercadoProductFileInput?.click());
}
if (el.mercadoProductFileInput) {
  el.mercadoProductFileInput.addEventListener("change", async (event) => {
    try { await importMercadoProductFile(event.target.files?.[0]); }
    catch (error) { alert(`导入失败：${error.message}`); }
    finally { event.target.value = ""; }
  });
}
if (el.mercadoProductAddBtn) {
  el.mercadoProductAddBtn.addEventListener("click", addMercadoProductRow);
}
if (el.mercadoProductDeleteSelectedBtn) {
  el.mercadoProductDeleteSelectedBtn.addEventListener("click", deleteSelectedMercadoProductRows);
}
if (el.mercadoProductClearBtn) {
  el.mercadoProductClearBtn.addEventListener("click", () => {
    if (!state.mercadoProductDetails.rows.length || confirm("确认清空美客多商品明细？")) {
      state.mercadoProductDetails = { fileName: "", headers: MERCADO_DETAIL_FALLBACK_HEADERS, rows: [] };
      state.mercadoProductFilters = Array.from({ length: state.mercadoProductDetails.headers.length }, () => "");
      renderMercadoProductDetails();
      saveProgress();
      scheduleSharedProductDetailsSave("mercado", 0);
    }
  });
}
if (el.mercadoProductSearch) {
  el.mercadoProductSearch.addEventListener("input", renderMercadoProductDetails);
}
if (el.mercadoProductThead) {
  el.mercadoProductThead.addEventListener("change", (event) => {
    const checkbox = event.target.closest("[data-action='selectAllMercadoProductRows']");
    if (!checkbox) return;
    const visibleIds = new Set([...el.mercadoProductTbody.querySelectorAll("tr[data-mercado-product-row]")]
      .map((row) => Number(row.dataset.mercadoProductRow)));
    (state.mercadoProductDetails.rows || []).forEach((row) => {
      if (visibleIds.has(row.id)) row.selected = checkbox.checked;
    });
    renderMercadoProductDetails();
    saveProgressSoon();
  });
  el.mercadoProductThead.addEventListener("input", (event) => {
    const input = event.target.closest("[data-action='filterMercadoProductColumn']");
    if (!input) return;
    const index = Number(input.dataset.col);
    if (!Array.isArray(state.mercadoProductFilters)) {
      state.mercadoProductFilters = Array.from({ length: state.mercadoProductDetails?.headers?.length || MERCADO_DETAIL_COLUMN_COUNT }, () => "");
    }
    state.mercadoProductFilters[index] = input.value;
    renderMercadoProductDetails();
    requestAnimationFrame(() => {
      const nextInput = el.mercadoProductThead?.querySelector(`[data-action='filterMercadoProductColumn'][data-col="${index}"]`);
      if (nextInput) {
        nextInput.focus();
        const length = nextInput.value.length;
        nextInput.setSelectionRange(length, length);
      }
    });
  });
}
if (el.mercadoProductTbody) {
  el.mercadoProductTbody.addEventListener("change", (event) => {
    const checkbox = event.target.closest("[data-action='selectMercadoProductRow']");
    if (!checkbox) return;
    const rowEl = checkbox.closest("tr[data-mercado-product-row]");
    const row = state.mercadoProductDetails.rows.find((item) => item.id === Number(rowEl?.dataset.mercadoProductRow));
    if (!row) return;
    row.selected = checkbox.checked;
    renderMercadoProductDetails();
    saveProgressSoon();
  });
  el.mercadoProductTbody.addEventListener("input", (event) => {
    const input = event.target.closest("[data-action='editMercadoProductCell']");
    if (!input) return;
    const rowEl = input.closest("tr[data-mercado-product-row]");
    const row = state.mercadoProductDetails.rows.find((item) => item.id === Number(rowEl?.dataset.mercadoProductRow));
    if (!row) return;
    row.values = normalizeMercadoDetailRow(row.values, state.mercadoProductDetails?.headers?.length || MERCADO_DETAIL_COLUMN_COUNT);
    row.values[Number(input.dataset.col)] = input.value;
    saveProgress();
    scheduleSharedProductDetailsSave("mercado");
  });
  el.mercadoProductTbody.addEventListener("click", (event) => {
    const button = event.target.closest("button[data-action='deleteMercadoProductRow']");
    if (!button) return;
    const rowEl = button.closest("tr[data-mercado-product-row]");
    const id = Number(rowEl?.dataset.mercadoProductRow);
    state.mercadoProductDetails.rows = state.mercadoProductDetails.rows.filter((item) => item.id !== id);
    renderMercadoProductDetails();
    saveProgress();
    scheduleSharedProductDetailsSave("mercado", 0);
  });
}
if (el.walmartProductFileInput) {
  el.walmartProductFileInput.addEventListener("change", async (event) => {
    try { await importWalmartProductFile(event.target.files?.[0]); }
    catch (error) { alert(`导入失败：${error.message}`); }
    finally { event.target.value = ""; }
  });
}
if (el.walmartProductAddBtn) {
  el.walmartProductAddBtn.addEventListener("click", addWalmartProductRow);
}
if (el.walmartProductDeleteSelectedBtn) {
  el.walmartProductDeleteSelectedBtn.addEventListener("click", deleteSelectedWalmartProductRows);
}
if (el.walmartProductClearBtn) {
  el.walmartProductClearBtn.addEventListener("click", () => {
    if (!state.walmartProductDetails.rows.length || confirm("确认清空沃尔玛商品明细？")) {
      state.walmartProductDetails = { fileName: "", headers: WALMART_DETAIL_FALLBACK_HEADERS, rows: [] };
      renderWalmartProductDetails();
      saveProgress();
      scheduleSharedProductDetailsSave("walmart", 0);
    }
  });
}
if (el.walmartProductSearch) {
  el.walmartProductSearch.addEventListener("input", renderWalmartProductDetails);
}
if (el.walmartProductThead) {
  el.walmartProductThead.addEventListener("change", (event) => {
    const checkbox = event.target.closest("[data-action='selectAllWalmartProductRows']");
    if (!checkbox) return;
    const visibleIds = new Set([...el.walmartProductTbody.querySelectorAll("tr[data-walmart-product-row]")]
      .map((row) => Number(row.dataset.walmartProductRow)));
    (state.walmartProductDetails.rows || []).forEach((row) => {
      if (visibleIds.has(row.id)) row.selected = checkbox.checked;
    });
    renderWalmartProductDetails();
    saveProgressSoon();
  });
  el.walmartProductThead.addEventListener("input", (event) => {
    const input = event.target.closest("[data-action='filterWalmartProductColumn']");
    if (!input) return;
    const index = Number(input.dataset.col);
    if (!Array.isArray(state.walmartProductFilters)) {
      state.walmartProductFilters = Array.from({ length: walmartDetailColumnCount() }, () => "");
    }
    state.walmartProductFilters[index] = input.value;
    renderWalmartProductDetails();
    requestAnimationFrame(() => {
      const nextInput = el.walmartProductThead?.querySelector(`[data-action='filterWalmartProductColumn'][data-col="${index}"]`);
      if (nextInput) {
        nextInput.focus();
        const length = nextInput.value.length;
        nextInput.setSelectionRange(length, length);
      }
    });
  });
}
if (el.walmartProductTbody) {
  el.walmartProductTbody.addEventListener("change", (event) => {
    const checkbox = event.target.closest("[data-action='selectWalmartProductRow']");
    if (!checkbox) return;
    const rowEl = checkbox.closest("tr[data-walmart-product-row]");
    const row = state.walmartProductDetails.rows.find((item) => item.id === Number(rowEl?.dataset.walmartProductRow));
    if (!row) return;
    row.selected = checkbox.checked;
    renderWalmartProductDetails();
    saveProgressSoon();
  });
  el.walmartProductTbody.addEventListener("input", (event) => {
    const input = event.target.closest("[data-action='editWalmartProductCell']");
    if (!input) return;
    const rowEl = input.closest("tr[data-walmart-product-row]");
    const row = state.walmartProductDetails.rows.find((item) => item.id === Number(rowEl?.dataset.walmartProductRow));
    if (!row) return;
    row.values = normalizeWalmartDetailRow(row.values, state.walmartProductDetails?.headers?.length || WALMART_DETAIL_COLUMN_COUNT);
    row.values[Number(input.dataset.col)] = input.value;
    saveProgress();
    scheduleSharedProductDetailsSave("walmart");
  });
  el.walmartProductTbody.addEventListener("click", (event) => {
    const button = event.target.closest("button[data-action='deleteWalmartProductRow']");
    if (!button) return;
    const rowEl = button.closest("tr[data-walmart-product-row]");
    const id = Number(rowEl?.dataset.walmartProductRow);
    state.walmartProductDetails.rows = state.walmartProductDetails.rows.filter((item) => item.id !== id);
    renderWalmartProductDetails();
    saveProgress();
    scheduleSharedProductDetailsSave("walmart", 0);
  });
}

if (el.walmartShipmentImportBtn) {
  el.walmartShipmentImportBtn.addEventListener("click", () => el.walmartShipmentFileInput?.click());
}
if (el.walmartShipmentFileInput) {
  el.walmartShipmentFileInput.addEventListener("change", async (event) => {
    try { await importWalmartShipmentFile(event.target.files?.[0]); }
    catch (error) { alert(`导入失败：${error.message}`); }
    finally { event.target.value = ""; }
  });
}
if (el.walmartShipmentAddBtn) {
  el.walmartShipmentAddBtn.addEventListener("click", () => {
    state.walmartShipmentRows.push(createWalmartShipmentRow({}));
    renderWalmartShipmentRows();
    saveProgress();
    walmartShipmentLog("已添加 1 行沃尔玛发货商品");
  });
}
if (el.walmartShipmentMatchBtn) {
  el.walmartShipmentMatchBtn.addEventListener("click", matchWalmartShipmentRows);
}
if (el.walmartShipmentCreateBtn) {
  el.walmartShipmentCreateBtn.addEventListener("click", createWalmartShipments);
}
if (el.walmartShipmentClearBtn) {
  el.walmartShipmentClearBtn.addEventListener("click", () => {
    if (!state.walmartShipmentRows.length || confirm("确认清空沃尔玛发货表？")) {
      state.walmartShipmentRows = [];
      renderWalmartShipmentRows();
      saveProgress();
      walmartShipmentLog("已清空沃尔玛发货表");
    }
  });
}
[
  ["walmartWfsStoreFilter", "store"],
  ["walmartWfsMatchFilter", "match"],
  ["walmartWfsLocalStatus", "localStatus"],
  ["walmartWfsShipStatus", "shipStatus"],
  ["walmartWfsDiffFilter", "diff"],
  ["walmartWfsCreatedFrom", "createdFrom"],
  ["walmartWfsCreatedTo", "createdTo"],
  ["walmartWfsSearchType", "searchType"],
  ["walmartWfsSearch", "search"],
].forEach(([elementKey, stateKey]) => {
  if (el[elementKey]) {
    el[elementKey].addEventListener("input", () => {
      state.walmartWfsFilters[stateKey] = el[elementKey].value;
      renderWalmartWfsPreview();
      saveProgress();
    });
    el[elementKey].addEventListener("change", () => {
      state.walmartWfsFilters[stateKey] = el[elementKey].value;
      renderWalmartWfsPreview();
      saveProgress();
    });
  }
});
if (el.walmartWfsResetBtn) {
  el.walmartWfsResetBtn.addEventListener("click", () => {
    state.walmartWfsFilters = {
      store: "",
      match: "",
      localStatus: "",
      shipStatus: "",
      diff: "",
      createdFrom: "",
      createdTo: "",
      searchType: "msku",
      search: "",
    };
    renderWalmartWfsFilters();
    renderWalmartWfsPreview();
    saveProgress();
  });
}
if (el.walmartWfsManualSyncBtn) {
  el.walmartWfsManualSyncBtn.addEventListener("click", matchWalmartShipmentRows);
}
if (el.walmartWfsImportGenerateBtn) {
  el.walmartWfsImportGenerateBtn.addEventListener("click", () => el.walmartShipmentFileInput?.click());
}
if (el.walmartWfsPrintBtn) {
  el.walmartWfsPrintBtn.addEventListener("click", () => {
    const groups = filterWalmartWfsGroups(buildWalmartWfsPreviewGroups());
    walmartShipmentLog(`打印操作待接入箱唛/发货单模板：当前筛选 ${groups.length} 个货件`);
    alert("打印操作已按领星入口预留，后续可接入箱唛或发货单模板。");
  });
}
if (el.walmartWfsGenerateOrderBtn) {
  el.walmartWfsGenerateOrderBtn.addEventListener("click", () => {
    const groups = filterWalmartWfsGroups(buildWalmartWfsPreviewGroups());
    walmartShipmentLog(`生成发货单待接入：当前筛选 ${groups.length} 个货件`);
    alert("生成发货单入口已预留，下一步可以按你的发货单模板导出 Excel/PDF。");
  });
}
if (el.walmartWfsPreviewTbody) {
  el.walmartWfsPreviewTbody.addEventListener("click", (event) => {
    const toggle = event.target.closest("[data-action='toggleWalmartWfsGroup']");
    if (toggle) {
      const group = toggle.dataset.group;
      state.walmartWfsExpanded[group] = !state.walmartWfsExpanded[group];
      renderWalmartWfsPreview();
      return;
    }
    const focus = event.target.closest("[data-action='focusWalmartWfsGroup']");
    if (focus) {
      const group = focus.dataset.group;
      const row = Array.from(el.walmartShipmentTbody?.querySelectorAll("tr[data-walmart-shipment-row]") || [])
        .find((tr) => {
          const shipmentInput = tr.querySelector("[data-field='shipmentName']");
          return clean(shipmentInput?.value) === group || (!clean(shipmentInput?.value) && group === "未命名货件");
        });
      row?.scrollIntoView({ block: "center", behavior: "smooth" });
    }
  });
}
if (el.walmartShipmentSelectAll) {
  el.walmartShipmentSelectAll.addEventListener("change", () => {
    state.walmartShipmentRows.forEach((row) => { row.selected = el.walmartShipmentSelectAll.checked; });
    renderWalmartShipmentRows();
    saveProgress();
  });
}
if (el.walmartShipmentTbody) {
  el.walmartShipmentTbody.addEventListener("input", (event) => {
    const input = event.target.closest("[data-action='editWalmartShipment']");
    if (!input) return;
    const rowEl = input.closest("tr[data-walmart-shipment-row]");
    const row = state.walmartShipmentRows.find((item) => item.id === Number(rowEl?.dataset.walmartShipmentRow));
    if (!row) return;
    const field = input.dataset.field;
    if (["quantity", "packQty", "boxes"].includes(field)) row[field] = number(input.value);
    else row[field] = input.value;
    if (field === "lingxingSku") {
      row.status = "待同步";
      row.platformSku = "";
      row.productRowId = null;
    }
    saveProgress();
  });
  el.walmartShipmentTbody.addEventListener("change", (event) => {
    const checkbox = event.target.closest("[data-action='toggleWalmartShipmentRow']");
    if (!checkbox) return;
    const rowEl = checkbox.closest("tr[data-walmart-shipment-row]");
    const row = state.walmartShipmentRows.find((item) => item.id === Number(rowEl?.dataset.walmartShipmentRow));
    if (!row) return;
    row.selected = checkbox.checked;
    renderWalmartShipmentRows();
    saveProgress();
  });
  el.walmartShipmentTbody.addEventListener("click", (event) => {
    const button = event.target.closest("button[data-action='deleteWalmartShipmentRow']");
    if (!button) return;
    const rowEl = button.closest("tr[data-walmart-shipment-row]");
    const id = Number(rowEl?.dataset.walmartShipmentRow);
    state.walmartShipmentRows = state.walmartShipmentRows.filter((item) => item.id !== id);
    renderWalmartShipmentRows();
    saveProgress();
  });
}
[
  ["walmartReturnName", "returnName"],
  ["walmartReturnPhone", "returnPhone"],
  ["walmartReturnAddress1", "returnAddress1"],
  ["walmartReturnCity", "returnCity"],
  ["walmartReturnState", "returnState"],
  ["walmartReturnPostalCode", "returnPostalCode"],
  ["walmartExpectedDeliveryDate", "expectedDeliveryDate"],
].forEach(([elementKey, stateKey]) => {
  if (!el[elementKey]) return;
  el[elementKey].addEventListener("input", () => {
    state.walmartShipmentConfig[stateKey] = el[elementKey].value;
    saveProgress();
  });
});
if (el.journeyPrevBtn) el.journeyPrevBtn.addEventListener("click", () => moveJourneySlide(-1));
if (el.journeyNextBtn) el.journeyNextBtn.addEventListener("click", () => moveJourneySlide(1));
if (el.journeyDots) {
  el.journeyDots.addEventListener("click", (event) => {
    const button = event.target.closest("button[data-journey-dot]");
    if (!button) return;
    journeySlideIndex = Number(button.dataset.journeyDot) || 0;
    renderJourneyDeck();
  });
}
document.addEventListener("keydown", (event) => {
  if (!document.getElementById("journeyPage")?.classList.contains("active")) return;
  if (event.key === "ArrowLeft") moveJourneySlide(-1);
  if (event.key === "ArrowRight") moveJourneySlide(1);
});

el.authPlatformTabs?.addEventListener("click", (event) => {
  const button = event.target.closest("[data-auth-platform]");
  if (!button) return;
  state.authPlatform = button.dataset.authPlatform || "mercado";
  renderAccounts();
});

el.authGrid.addEventListener("click", async (event) => {
  const target = event.target.closest("button");
  if (!target) {
    const row = event.target.closest("tr[data-auth-account]");
    if (row?.dataset.authAccount) {
      state.selectedAuthAccount = row.dataset.authAccount;
      renderAccounts();
    }
    return;
  }
  if (target.dataset.authPlatform) {
    state.authPlatform = target.dataset.authPlatform;
    renderAccounts();
    return;
  }
  if (target.dataset.action === "focusAddStore") {
    el.authGrid.querySelector("[data-add-store-card]")?.scrollIntoView({ behavior: "smooth", block: "center" });
    return;
  }
  if (target.dataset.action === "selectAuthAccount") {
    state.selectedAuthAccount = target.dataset.code || "";
    renderAccounts();
    return;
  }
  const card = target.closest(".auth-card");
  try {
    if (target.dataset.action === "addStore") await addStore(card);
    if (target.dataset.action === "testWalmartAuth") await testWalmartAuth();
    if (target.dataset.action === "saveConfig") await saveConfig(card, target.dataset.code);
    if (target.dataset.action === "saveCookie") await saveBackendCookie(card, target.dataset.code);
    if (target.dataset.action === "testCookie") await testBackendCookie(target.dataset.code);
    if (target.dataset.action === "clearCookie") await clearBackendCookie(target.dataset.code);
    if (target.dataset.action === "openCookieBrowser") await openCookieBrowser(target.dataset.code);
    if (target.dataset.action === "captureBrowserCookie") await captureBrowserCookie(target.dataset.code);
    if (target.dataset.action === "authorize") await authorize(target.dataset.code);
    if (target.dataset.action === "browserBind") await browserBind(target.dataset.code, target);
  } catch (error) {
    alert(error.message);
  }
});

el.tbody.addEventListener("change", (event) => {
  const target = event.target;
  const row = state.rows.find((item) => item.id === Number(target.dataset.row));
  if (!row) return;
  if (target.dataset.action === "selectCandidate") {
    row.selectedIndex = Number(target.value);
    renderRows();
    saveProgress();
  }
  if (target.dataset.action === "selectRow") {
    row.selected = target.checked;
    updateSummary();
    saveProgress();
  }
  if (target.dataset.action === "editField") {
    updateEditableField(target, row);
  }
});

el.selectAllRows.addEventListener("change", () => {
  state.rows.forEach((row) => {
    row.selected = el.selectAllRows.checked;
  });
  renderRows();
  saveProgress();
});

el.tbody.addEventListener("input", (event) => {
  const target = event.target;
  const row = state.rows.find((item) => item.id === Number(target.dataset.row));
  if (!row) return;
  if (target.dataset.action === "shipmentName") {
    row.shipmentName = target.value;
    saveProgress();
    updateSummary();
  }
  if (target.dataset.action === "editField") {
    updateEditableField(target, row);
  }
});

async function init() {
  busyDepth = 0;
  hideBusy();
  checkHealth().catch((error) => log(`检查授权失败：${error.message}`));
  refreshPlatformCacheStatus().catch((error) => log(`读取平台缓存状态失败：${error.message}`));
  try { await loadAccounts(); } catch (error) { log(`读取授权店铺失败：${error.message}`); }
  restoreProgress();
  reconcileRowStores();
  renderRows();
  renderGeneratedShipments();
  renderListingStoreOptions();
  renderListingRows();
  renderMercadoListings();
  renderWalmartShipmentRows();
  renderWalmartShipmentConfig();
  renderWalmartWfsFilters();
  renderWalmartWfsPreview();
  if (state.rows.length) setTimeout(() => matchFromPlatformCache({ silent: true }), 0);
  setTimeout(async () => {
    try {
      await loadSharedProductDetails("mercado");
      if (el.mercadoProductDetailsPage?.classList.contains("active")) renderMercadoProductDetails();
    } catch (error) { log(`读取共享美客多商品明细失败：${error.message}`); }
    try {
      await loadSharedProductDetails("walmart");
      if (el.walmartProductDetailsPage?.classList.contains("active")) renderWalmartProductDetails();
    } catch (error) { log(`读取共享沃尔玛商品明细失败：${error.message}`); }
    try { await loadWalmartProductSeed(); }
    catch (error) { log(`读取沃尔玛默认商品明细失败：${error.message}`); }
    if (el.mercadoProductDetailsPage?.classList.contains("active")) renderMercadoProductDetails();
    if (el.walmartProductDetailsPage?.classList.contains("active")) renderWalmartProductDetails();
  }, 0);
}

init();

document.addEventListener("click", async (event) => {
  const button = event.target.closest('[data-action="copy"]');
  if (!button) return;
  const text = button.dataset.copy || "";
  if (!text) return;
  await navigator.clipboard.writeText(text);
  button.textContent = "已复制";
  setTimeout(() => { button.textContent = COPY_ICON; }, 900);
});








