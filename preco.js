// Consulta de preço sem login. Lê o banco só pela função consulta_preco.
// A chave abaixo é a pública (a mesma do app.js).
const supabaseClient = window.supabase?.createClient("https://upozyqpdmxhhnynqoefs.supabase.co",
  "sb_publishable_CyoDQRGvNzohmPjijToDAQ_9zYdIcIy", { auth: { persistSession: false, storageKey: "consulta-preco" } });

const $ = (selector) => document.querySelector(selector);
let timer = null;
let lastRequest = 0;
let scanner = null;

const escapeHtml = (value) => String(value ?? "").replace(/[&<>'"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", "'": "&#039;", '"': "&quot;" }[c]));
const money = (value) => new Intl.NumberFormat("pt-BR", { style: "currency", currency: "BRL" }).format(Number(value));
const displayBarcode = (code) => String(code).startsWith("SEM-CODIGO:") ? "Sem código de barras" : code;

async function search() {
  const request = ++lastRequest;
  const text = $("#lookupSearch").value.trim();
  const status = $("#lookupStatus");
  const results = $("#lookupResults");
  if (text.length < 2) { results.innerHTML = ""; status.textContent = ""; return; }
  if (!supabaseClient) { status.textContent = "Sem conexão. Recarregue a página."; return; }
  status.textContent = "Procurando...";
  const { data, error } = await supabaseClient.rpc("consulta_preco", { p_busca: text });
  if (request !== lastRequest) return;
  if (error) { results.innerHTML = ""; status.textContent = "Não foi possível consultar agora. Tente de novo."; return; }
  const found = data || [];
  status.textContent = !found.length ? "Nenhum produto encontrado." : found.length >= 20 ? "Mostrando os primeiros resultados. Digite mais para filtrar." : "";
  results.innerHTML = found.map((p) => {
    const none = p.erp_price == null;
    return `<article class="lookup-card"><div class="lookup-main"><h3>${escapeHtml(p.description)}</h3>` +
      `<p class="code-line">Código: ${escapeHtml(displayBarcode(p.barcode))}</p>` +
      (p.erp_id ? `<p class="code-line">ID: ${escapeHtml(p.erp_id)}</p>` : "") +
      (p.erp_reference ? `<p class="code-line">Referência: ${escapeHtml(p.erp_reference)}</p>` : "") +
      `</div><strong class="lookup-price${none ? " none" : ""}">${none ? "Sem preço no ERP" : escapeHtml(money(p.erp_price))}</strong></article>`;
  }).join("");
}

function readCode(value) {
  $("#lookupSearch").value = String(value || "").trim();
  stopScanner();
  $("#lookupScanStatus").textContent = `Código lido: ${$("#lookupSearch").value}`;
  search();
}

function photo() {
  $("#lookupScanStatus").textContent = "Fotografe o código de barras de perto.";
  $("#lookupPhotoInput").value = "";
  $("#lookupPhotoInput").click();
}

async function startScanner() {
  if (!window.isSecureContext || !window.Html5Qrcode) return photo();
  try {
    scanner = new Html5Qrcode("lookupReader");
    $("#lookupReader").classList.add("active");
    $("#lookupScannerFallback").hidden = true;
    $("#startLookupScan").disabled = true;
    $("#stopLookupScan").disabled = false;
    $("#lookupScanStatus").textContent = "Aponte a câmera para o código.";
    await scanner.start({ facingMode: "environment" }, { fps: 8, qrbox: { width: 280, height: 150 } }, readCode);
  } catch (_) {
    await stopScanner();
    photo();
  }
}

async function stopScanner() {
  const current = scanner;
  scanner = null;
  if (current) {
    try { await current.stop(); } catch (_) { /* não iniciado */ }
    try { await current.clear(); } catch (_) { /* já limpo */ }
  }
  $("#lookupReader").classList.remove("active");
  $("#lookupScannerFallback").hidden = false;
  $("#startLookupScan").disabled = false;
  $("#stopLookupScan").disabled = true;
}

$("#lookupSearch").addEventListener("input", () => { clearTimeout(timer); timer = setTimeout(search, 400); });
// Leitor USB/Bluetooth manda Enter: busca e seleciona o texto para a próxima leitura substituir.
$("#lookupSearch").addEventListener("keydown", (event) => {
  if (event.key !== "Enter") return;
  event.preventDefault();
  clearTimeout(timer);
  search();
  event.target.select();
});
$("#lookupClear").addEventListener("click", () => { $("#lookupSearch").value = ""; search(); $("#lookupScanStatus").textContent = ""; $("#lookupSearch").focus(); });
$("#startLookupScan").addEventListener("click", startScanner);
$("#stopLookupScan").addEventListener("click", stopScanner);
$("#lookupPhotoInput").addEventListener("change", async () => {
  const file = $("#lookupPhotoInput").files?.[0];
  if (!file || !window.Html5Qrcode) return;
  const reader = new Html5Qrcode("lookupReader");
  try {
    readCode(await reader.scanFile(file, false));
  } catch (_) {
    $("#lookupScanStatus").textContent = "Não consegui ler. Tente outra foto ou digite o código.";
  } finally {
    try { await reader.clear(); } catch (_) { /* nada para limpar */ }
  }
});
$("#lookupSearch").focus();
