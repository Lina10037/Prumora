// Código de barras: leitor pela câmera, etiquetas (Code 128) e chave da nota fiscal
import { h, limpar, modal, aviso } from "./ui.js";
import { icone } from "./icones.js";

// ---------------------------------------------------------------------
// Leitor pela câmera. Usa o leitor do próprio Android/Chrome (BarcodeDetector)
// e, se não tiver, a biblioteca ZXing. Leitor USB/Bluetooth funciona no campo de texto.
// ---------------------------------------------------------------------
const FORMATOS = ["ean_13", "ean_8", "upc_a", "upc_e", "code_128", "code_39", "itf", "qr_code", "data_matrix"];
const ZXING = "https://cdn.jsdelivr.net/npm/@zxing/browser@0.2.0/+esm";

export function lerCodigo({ titulo = "Ler código de barras", dica = "Aponte a câmera para o código. Funciona com o código do produto ou com a etiqueta do Prumora." } = {}) {
  return new Promise((resolve) => {
    let fim = false, stream = null, controles = null, vigia = null, trilha = null;
    const video = h("video", { playsinline: true, muted: true, autoplay: true });
    const estado = h("p", { class: "leitor-estado" }, "Abrindo a câmera…");
    const manual = h("input", { type: "text", inputmode: "text", placeholder: "Ou digite / use o leitor USB", autocomplete: "off", autocapitalize: "characters" });
    const btnLuz = h("button", { type: "button", class: "sec peq", hidden: true, onclick: async () => {
      try { const ligar = !btnLuz.classList.contains("ativo"); await trilha.applyConstraints({ advanced: [{ torch: ligar }] }); btnLuz.classList.toggle("ativo", ligar); } catch { /* sem lanterna */ }
    } }, "Lanterna");

    const parar = () => {
      clearInterval(vigia);
      try { controles?.stop(); } catch { /* já parado */ }
      stream?.getTracks().forEach((t) => t.stop());
    };
    const concluir = (texto) => {
      if (fim) return;
      fim = true; parar();
      if (texto) navigator.vibrate?.(80);
      fechar(); resolve(texto ? String(texto).trim() : null);
    };

    const fechar = modal(titulo, [
      h("div", { class: "leitor" }, video, h("div", { class: "leitor-mira" })),
      estado,
      h("form", { class: "leitor-manual", onsubmit: (e) => { e.preventDefault(); if (manual.value.trim()) concluir(manual.value); } },
        manual, h("button", { type: "submit", class: "peq" }, "Usar")),
      h("div", { class: "acoes-linha" }, btnLuz),
      h("small", { class: "dica" }, dica),
    ]);
    if (matchMedia("(pointer: coarse)").matches) manual.blur();
    // fechado pelo X ou pelo voltar do Android
    vigia = setInterval(() => { if (!video.isConnected && !fim) { fim = true; parar(); resolve(null); } }, 400);

    (async () => {
      try {
        if (!navigator.mediaDevices?.getUserMedia) throw new Error("sem câmera");
        if ("BarcodeDetector" in window) {
          const suportados = await window.BarcodeDetector.getSupportedFormats().catch(() => []);
          const formatos = FORMATOS.filter((f) => suportados.includes(f));
          if (formatos.length) {
            stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: { ideal: "environment" }, width: { ideal: 1280 }, height: { ideal: 720 } }, audio: false });
            if (fim) return parar();
            video.srcObject = stream; await video.play().catch(() => {});
            ligarLanterna(stream);
            estado.textContent = "Procurando código…";
            const detector = new window.BarcodeDetector({ formats: formatos });
            const passo = async () => {
              if (fim) return;
              try {
                if (video.readyState >= 2) {
                  const achados = await detector.detect(video);
                  if (achados.length) return concluir(achados[0].rawValue);
                }
              } catch { /* quadro ruim */ }
              setTimeout(passo, 120);
            };
            return passo();
          }
        }
        const { BrowserMultiFormatReader } = await import(ZXING);
        if (fim) return;
        const leitor = new BrowserMultiFormatReader();
        controles = await leitor.decodeFromConstraints({ video: { facingMode: { ideal: "environment" } }, audio: false }, video, (res) => {
          if (res) concluir(res.getText());
        });
        if (fim) return parar();
        stream = video.srcObject;
        if (stream) ligarLanterna(stream);
        estado.textContent = "Procurando código…";
      } catch (e) {
        estado.textContent = /Permission|NotAllowed/i.test(e?.name || e?.message || "")
          ? "Sem permissão para a câmera. Libere a câmera para o Prumora ou digite o código abaixo."
          : "Não deu para abrir a câmera aqui. Digite o código abaixo.";
        estado.classList.add("erro");
      }
    })();

    function ligarLanterna(s) {
      trilha = s.getVideoTracks?.()[0];
      try { if (trilha?.getCapabilities?.().torch) btnLuz.hidden = false; } catch { /* sem suporte */ }
    }
  });
}

/** Botão pequeno de "escanear" para colocar ao lado de um campo */
export const botaoLer = (aoLer, rotulo = "Escanear", opcoes) =>
  h("button", { type: "button", class: "sec peq botao-ler", onclick: async () => { const c = await lerCodigo(opcoes); if (c) aoLer(c); } },
    icone("codigo", { tam: 18 }), rotulo);

// ---------------------------------------------------------------------
// Chave de acesso da NF-e / NFC-e (44 números)
// ---------------------------------------------------------------------
const UF = { 11: "RO", 12: "AC", 13: "AM", 14: "RR", 15: "PA", 16: "AP", 17: "TO", 21: "MA", 22: "PI", 23: "CE", 24: "RN", 25: "PB", 26: "PE",
  27: "AL", 28: "SE", 29: "BA", 31: "MG", 32: "ES", 33: "RJ", 35: "SP", 41: "PR", 42: "SC", 43: "RS", 50: "MS", 51: "MT", 52: "GO", 53: "DF" };

export function lerChaveNF(texto) {
  const so = String(texto || "").replace(/\s/g, "");
  const achado = so.match(/\d{44}/) || so.replace(/\D/g, "").match(/^\d{44}$/);
  if (!achado) return null;
  const c = achado[0];
  let soma = 0, peso = 2;
  for (let i = 42; i >= 0; i--) { soma += Number(c[i]) * peso; peso = peso === 9 ? 2 : peso + 1; }
  const resto = soma % 11, dv = resto < 2 ? 0 : 11 - resto;
  const cnpj = c.slice(6, 20);
  return {
    chave: c, valida: dv === Number(c[43]), uf: UF[c.slice(0, 2)] || c.slice(0, 2),
    mes: `${c.slice(4, 6)}/20${c.slice(2, 4)}`, cnpj, cnpjFormatado: cnpj.replace(/^(\d{2})(\d{3})(\d{3})(\d{4})(\d{2})$/, "$1.$2.$3/$4-$5"),
    modelo: c.slice(20, 22) === "65" ? "NFC-e" : "NF-e", serie: String(Number(c.slice(22, 25))), numero: String(Number(c.slice(25, 34))),
  };
}
export const formatarChave = (c) => (c || "").replace(/(\d{4})(?=\d)/g, "$1 ");
export const soNumeros = (t) => String(t || "").replace(/\D/g, "");

// ---------------------------------------------------------------------
// Code 128 (B, ou C quando é só número par) desenhado em SVG
// ---------------------------------------------------------------------
const P = ["BaBbBb","BbBaBb","BbBbBa","AbAbBc","AbAcBb","AcAbBb","AbBbAc","AbBcAb","AcBbAb","BbAbAc","BbAcAb","BcAbAb","AaBbCb","AbBaCb","AbBbCa","AaCbBb","AbCaBb","AbCbBa","BbCbAa","BbAaCb","BbAbCa","BaCbAb","BbCaAb","CaBaCa","CaAbBb","CbAaBb","CbAbBa","CaBbAb","CbBaAb","CbBbAa","BaBaBc","BaBcBa","BcBaBa","AaAcBc","AcAaBc","AcAcBa","AaBcAc","AcBaAc","AcBcAa","BaAcAc","BcAaAc","BcAcAa","AaBaCc","AaBcCa","AcBaCa","AaCaBc","AaCcBa","AcCaBa","CaCaBa","BaAcCa","BcAaCa","BaCaAc","BaCcAa","BaCaCa","CaAaBc","CaAcBa","CcAaBa","CaBaAc","CaBcAa","CcBaAa","CaDaAa","BbAdAa","DcAaAa","AaAbBd","AaAdBb","AbAaBd","AbAdBa","AdAaBb","AdAbBa","AaBbAd","AaBdAb","AbBaAd","AbBdAa","AdBaAb","AdBbAa","BdAbAa","BbAaAd","DaCaAa","BdAaAb","AcDaAa","AaAbDb","AbAaDb","AbAbDa","AaDbAb","AbDaAb","AbDbAa","DaAbAb","DbAaAb","DbAbAa","BaBaDa","BaDaBa","DaBaBa","AaAaDc","AaAcDa","AcAaDa","AaDaAc","AaDcAa","DaAaAc","DaAcAa","AaCaDa","AaDaCa","CaAaDa","DaAaCa","BaAdAb","BaAbAd","BaAbCb","BcCaAaB"];

export function code128(texto) {
  const t = String(texto);
  const valores = [];
  if (/^\d+$/.test(t) && t.length % 2 === 0 && t.length >= 4) {
    valores.push(105);
    for (let i = 0; i < t.length; i += 2) valores.push(Number(t.slice(i, i + 2)));
  } else {
    valores.push(104);
    for (const ch of t) {
      const c = ch.charCodeAt(0);
      if (c < 32 || c > 126) throw new Error("Código com caractere inválido para etiqueta.");
      valores.push(c - 32);
    }
  }
  valores.push(valores.reduce((s, v, i) => s + v * (i || 1), 0) % 103, 106);
  // larguras: maiúscula = barra, minúscula = espaço, a..d = 1..4 módulos
  const larguras = valores.flatMap((v) => [...P[v]].map((l) => ({ barra: l === l.toUpperCase(), w: l.toLowerCase().charCodeAt(0) - 96 })));
  return larguras;
}

export function svgCodigo(texto, { altura = 50, modulo = 2, margem = 10 } = {}) {
  const partes = code128(texto);
  const total = partes.reduce((s, p) => s + p.w, 0) * modulo + margem * 2;
  let x = margem, rects = "";
  for (const p of partes) {
    if (p.barra) rects += `<rect x="${x}" y="0" width="${p.w * modulo}" height="${altura}"/>`;
    x += p.w * modulo;
  }
  const svg = new DOMParser().parseFromString(
    `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${total} ${altura}" preserveAspectRatio="none" class="cod-barras" role="img" aria-label="${texto}"><g fill="#000">${rects}</g></svg>`,
    "image/svg+xml").documentElement;
  return document.importNode(svg, true);
}

// ---------------------------------------------------------------------
// Etiquetas para imprimir. itens: [{ codigo, nome, linha2 }]
// ---------------------------------------------------------------------
export function imprimirEtiquetas(itens, { titulo = "Etiquetas" } = {}) {
  if (!itens.length) throw new Error("Escolha pelo menos um item.");
  const copias = new Map(itens.map((i) => [i.codigo, 1]));
  let tamanho = "media";
  const folha = h("div", { class: "etiquetas media" });
  const desenhar = () => {
    folha.className = `etiquetas ${tamanho}`;
    limpar(folha, itens.flatMap((i) => Array.from({ length: copias.get(i.codigo) || 0 }, () =>
      h("div", { class: "etiqueta" },
        h("strong", null, i.nome),
        svgCodigo(i.codigo, { altura: tamanho === "pequena" ? 34 : 50 }),
        h("span", { class: "et-cod" }, i.codigo),
        i.linha2 ? h("small", null, i.linha2) : null))));
  };
  const controles = h("div", { class: "et-controles" },
    h("label", null, "Tamanho ", h("select", { onchange: (e) => { tamanho = e.target.value; desenhar(); } },
      h("option", { value: "pequena" }, "Pequena (4 por linha)"), h("option", { value: "media", selected: true }, "Média (3 por linha)"),
      h("option", { value: "grande" }, "Grande (2 por linha)"))),
    itens.length <= 30 ? h("div", { class: "et-copias" }, itens.map((i) =>
      h("label", null, h("span", null, `${i.codigo} · ${i.nome}`),
        h("input", { type: "number", min: 0, max: 200, value: 1, inputmode: "numeric", oninput: (e) => { copias.set(i.codigo, Math.max(0, Math.min(200, Number(e.target.value) || 0))); desenhar(); } }))))
      : h("p", { class: "dica" }, `${itens.length} etiquetas, uma de cada.`));
  desenhar();
  const fundo = h("div", { class: "os-fundo" },
    h("div", { class: "os-barra" },
      h("button", { type: "button", class: "ouro", onclick: () => window.print() }, "Imprimir / salvar PDF"),
      h("button", { type: "button", class: "sec", onclick: () => fundo.remove() }, "Fechar")),
    h("div", { class: "os-folha et-folha" }, h("h3", { class: "so-tela" }, titulo), h("div", { class: "so-tela" }, controles), folha));
  document.body.append(fundo);
  aviso("Cole as etiquetas no material, na prateleira ou na ferramenta.");
}
