// Ferramentas do app: calculadoras e utilidades para pedreiro, eletricista, pintor e cia.
import { h, limpar } from "../ui.js";
import { icone } from "../icones.js";

const n2 = (v, c = 2) => (Number.isFinite(v) ? v.toLocaleString("pt-BR", { maximumFractionDigits: c, minimumFractionDigits: 0 }) : "—");
const lerNum = (v) => { const x = Number(String(v ?? "").trim().replace(/\s/g, "").replace(",", ".")); return Number.isFinite(x) ? x : NaN; };

// ---------------------------------------------------------------------
// Formulário com resultado ao vivo: campos -> calcular(valores) -> [[rótulo, valor, destaque?], aviso?]
// ---------------------------------------------------------------------
function calculo({ campos, calcular, dica }) {
  const res = h("div", { class: "kit-res" });
  const ctrls = {};
  const form = h("div", { class: "form kit-form" }, campos.map((c) => {
    let el;
    if (c.opcoes) el = h("select", null, c.opcoes.map(([v, t]) => h("option", { value: v, selected: String(v) === String(c.valor) }, t)));
    else el = h("input", { type: "text", inputmode: c.texto ? "text" : "decimal", value: c.valor ?? "", placeholder: c.ph || "" });
    ctrls[c.nome] = el;
    el.addEventListener(c.opcoes ? "change" : "input", atualizar);
    return h("div", { class: "campo" }, h("label", null, c.rotulo, c.un ? h("small", null, ` (${c.un})`) : null), el);
  }));
  function atualizar() {
    const v = {};
    for (const c of campos) v[c.nome] = c.opcoes || c.texto ? ctrls[c.nome].value : lerNum(ctrls[c.nome].value);
    let saida;
    try { saida = calcular(v); } catch (e) { saida = { aviso: e.message }; }
    limpar(res, (saida.linhas || []).map(([r, val, forte]) => h("div", { class: "kit-linha" + (forte ? " forte" : "") }, h("span", null, r), h("strong", null, val))),
      saida.aviso ? h("p", { class: "kit-aviso" }, saida.aviso) : null);
  }
  atualizar();
  return [form, res, dica ? h("p", { class: "dica" }, dica) : null];
}

// ---------------------------------------------------------------------
// 1. Calculadora de precisão
// ---------------------------------------------------------------------
function avaliar(expr) {
  const t = expr.replace(/×/g, "*").replace(/÷/g, "/").replace(/,/g, ".").replace(/\s/g, "");
  if (!t) return NaN;
  if (!/^[0-9.+\-*/()%^]+$/.test(t)) throw new Error("Conta inválida");
  let i = 0;
  const ver = () => t[i];
  function numero() {
    const m = t.slice(i).match(/^\d*\.?\d+(e[+-]?\d+)?|^\d+\./i);
    if (!m) throw new Error("Conta incompleta");
    i += m[0].length; let v = parseFloat(m[0]);
    if (ver() === "%") { i++; v /= 100; }
    return v;
  }
  function fator() {
    if (ver() === "-") { i++; return -fator(); }
    if (ver() === "+") { i++; return fator(); }
    let v;
    if (ver() === "(") { i++; v = soma(); if (ver() !== ")") throw new Error("Falta fechar parêntese"); i++; if (ver() === "%") { i++; v /= 100; } }
    else v = numero();
    if (ver() === "^") { i++; v = Math.pow(v, fator()); }
    return v;
  }
  function produto() {
    let v = fator();
    while (ver() === "*" || ver() === "/") { const op = t[i++]; const d = fator(); if (op === "/" && d === 0) throw new Error("Divisão por zero"); v = op === "*" ? v * d : v / d; }
    return v;
  }
  function soma() {
    let v = produto();
    while (ver() === "+" || ver() === "-") { const op = t[i++]; v = op === "+" ? v + produto() : v - produto(); }
    return v;
  }
  const r = soma();
  if (i < t.length) throw new Error("Conta inválida");
  return Math.round(r * 1e10) / 1e10;
}
function fracao(v) {
  if (!Number.isFinite(v) || Number.isInteger(v)) return null;
  for (const d of [2, 4, 8, 16, 32, 64]) { const n = Math.round(v * d); if (Math.abs(n / d - v) < 1e-9) { const int = Math.trunc(n / d), r = Math.abs(n % d); return `${int ? int + " " : ""}${r}/${d}`; } }
  return null;
}
function calculadora() {
  const visor = h("input", { class: "kit-visor", inputmode: "none", autocomplete: "off", "aria-label": "Conta" });
  const result = h("div", { class: "kit-resultado" }, "0");
  const hist = h("ul", { class: "kit-hist" });
  let ultimo = null;
  const mostrar = () => {
    try { const v = avaliar(visor.value); ultimo = v; result.textContent = Number.isFinite(v) ? `= ${n2(v, 10)}${fracao(v) ? `  (${fracao(v)})` : ""}` : "0"; result.classList.remove("erro"); }
    catch (e) { result.textContent = e.message; result.classList.add("erro"); ultimo = null; }
  };
  visor.addEventListener("input", mostrar);
  const tecla = (t, cls = "") => h("button", { type: "button", class: "kit-tecla " + cls, onclick: () => {
    if (t === "C") visor.value = "";
    else if (t === "⌫") visor.value = visor.value.slice(0, -1);
    else if (t === "=") {
      if (ultimo !== null && visor.value) { hist.prepend(h("li", null, `${visor.value} = `, h("strong", null, n2(ultimo, 10)))); visor.value = String(ultimo).replace(".", ","); }
    } else visor.value += t;
    mostrar();
  } }, t);
  return [h("div", { class: "kit-calc" }, visor, result,
    h("div", { class: "kit-teclado" }, ["C", "(", ")", "÷", "7", "8", "9", "×", "4", "5", "6", "-", "1", "2", "3", "+", "%", "0", ",", "⌫"].map((t) =>
      tecla(t, /[÷×\-+]/.test(t) ? "op" : t === "C" ? "limpa" : "")), tecla("=", "igual"))),
    h("p", { class: "dica" }, "Conta com prioridade (× e ÷ antes de + e −), parênteses, % e potência (^). Mostra a fração em polegadas quando dá (ex.: 0,375 = 3/8)."),
    hist];
}

// ---------------------------------------------------------------------
// 2. Nível de bolha e inclinômetro (sensor do celular)
// ---------------------------------------------------------------------
function nivel() {
  const bolha = h("div", { class: "kit-bolha" });
  const alvo = h("div", { class: "kit-nivel" }, h("div", { class: "kit-nivel-centro" }), bolha);
  const leitura = h("div", { class: "kit-nivel-leitura" }, "Toque em Começar");
  let zeroB = 0, zeroG = 0, ultimo = { b: 0, g: 0 }, ligado = false;
  const aoMover = (e) => {
    if (!alvo.isConnected) { window.removeEventListener("deviceorientation", aoMover); return; }
    const b = (e.beta ?? 0) - zeroB, g = (e.gamma ?? 0) - zeroG; ultimo = { b: e.beta ?? 0, g: e.gamma ?? 0 };
    const lim = 10, x = Math.max(-1, Math.min(1, g / lim)), y = Math.max(-1, Math.min(1, b / lim));
    bolha.style.transform = `translate(${x * 42}%, ${y * 42}%)`;
    const ang = Math.max(Math.abs(b), Math.abs(g));
    const nivelado = ang < 0.3;
    alvo.classList.toggle("ok", nivelado);
    leitura.replaceChildren(h("strong", null, nivelado ? "NIVELADO" : `${n2(ang, 1)}°`),
      h("span", null, `Frente/trás ${n2(b, 1)}° · Lados ${n2(g, 1)}°`),
      h("span", null, `Caimento: ${n2(Math.tan(ang * Math.PI / 180) * 100, 1)}% · ${n2(Math.tan(ang * Math.PI / 180) * 1000, 0)} mm por metro`));
  };
  const comecar = async () => {
    try {
      if (typeof DeviceOrientationEvent !== "undefined" && typeof DeviceOrientationEvent.requestPermission === "function") {
        if (await DeviceOrientationEvent.requestPermission() !== "granted") throw new Error();
      }
      if (!ligado) window.addEventListener("deviceorientation", aoMover);
      ligado = true;
      setTimeout(() => { if (leitura.textContent === "Toque em Começar") leitura.textContent = "Este aparelho não tem sensor de inclinação (ou está no computador)."; }, 1500);
      leitura.textContent = "Lendo o sensor…";
    } catch { leitura.textContent = "Sem permissão para o sensor de movimento."; }
  };
  return [alvo, leitura,
    h("div", { class: "acoes-linha" },
      h("button", { type: "button", class: "ouro", onclick: comecar }, "Começar"),
      h("button", { type: "button", class: "sec", onclick: () => { zeroB = ultimo.b; zeroG = ultimo.g; } }, "Calibrar (zerar aqui)"),
      h("button", { type: "button", class: "fantasma", onclick: () => { zeroB = 0; zeroG = 0; } }, "Tirar calibração")),
    h("p", { class: "dica" }, "Deite o celular sobre a superfície (piso, bancada, viga). Para calibrar, ponha numa superfície que você sabe que está no nível e toque em Calibrar. Use como conferência: para serviço fino, confirme com nível de bolha de verdade.")];
}

// ---------------------------------------------------------------------
// 3. Medir por foto (com um objeto de tamanho conhecido)
// ---------------------------------------------------------------------
const REFS = [["8.56", "Cartão de banco / RG novo (8,56 cm)"], ["29.7", "Folha A4 – lado maior (29,7 cm)"], ["21", "Folha A4 – lado menor (21 cm)"],
  ["19", "Bloco cerâmico/concreto 19 cm"], ["100", "Trena aberta em 1 m"], ["0", "Outra medida…"]];
function medirFoto() {
  const arquivo = h("input", { type: "file", accept: "image/*", capture: "environment" });
  const canvas = h("canvas", { class: "kit-canvas" });
  const ref = h("select", null, REFS.map(([v, t]) => h("option", { value: v }, t)));
  const refOutra = h("input", { inputmode: "decimal", placeholder: "Medida real (cm)", hidden: true });
  const estado = h("p", { class: "kit-aviso" }, "1) Tire ou escolha a foto.");
  const lista = h("ul", { class: "kit-hist" });
  let img = null, pts = [], escala = null, medidas = [];
  ref.addEventListener("change", () => { refOutra.hidden = ref.value !== "0"; });
  const refCm = () => ref.value === "0" ? lerNum(refOutra.value) : Number(ref.value);
  const desenhar = () => {
    if (!img) return;
    const c = canvas.getContext("2d");
    c.drawImage(img, 0, 0, canvas.width, canvas.height);
    const linha = (a, b, cor, txt) => {
      c.strokeStyle = cor; c.lineWidth = Math.max(3, canvas.width / 300); c.beginPath(); c.moveTo(a.x, a.y); c.lineTo(b.x, b.y); c.stroke();
      for (const p of [a, b]) { c.fillStyle = cor; c.beginPath(); c.arc(p.x, p.y, c.lineWidth * 2, 0, 7); c.fill(); }
      if (txt) { c.font = `bold ${Math.max(18, canvas.width / 30)}px sans-serif`; c.fillStyle = "#000"; c.fillText(txt, (a.x + b.x) / 2 + 6, (a.y + b.y) / 2 - 6); c.fillStyle = cor; c.fillText(txt, (a.x + b.x) / 2 + 4, (a.y + b.y) / 2 - 8); }
    };
    if (escala) linha(escala.a, escala.b, "#f2b33d", "ref");
    medidas.forEach((m) => linha(m.a, m.b, "#22c55e", `${n2(m.cm, 1)} cm`));
    pts.forEach((p) => { c.fillStyle = "#ef4444"; c.beginPath(); c.arc(p.x, p.y, Math.max(6, canvas.width / 120), 0, 7); c.fill(); });
  };
  arquivo.addEventListener("change", () => {
    const f = arquivo.files[0]; if (!f) return;
    const im = new Image();
    im.onload = () => {
      const max = 1600, k = Math.min(1, max / Math.max(im.width, im.height));
      canvas.width = Math.round(im.width * k); canvas.height = Math.round(im.height * k);
      img = im; pts = []; escala = null; medidas = []; limpar(lista); desenhar();
      estado.textContent = "2) Toque nas duas pontas do objeto de referência (cartão, folha, bloco).";
    };
    im.src = URL.createObjectURL(f);
  });
  canvas.addEventListener("click", (e) => {
    if (!img) return;
    const r = canvas.getBoundingClientRect();
    const p = { x: (e.clientX - r.left) * canvas.width / r.width, y: (e.clientY - r.top) * canvas.height / r.height };
    pts.push(p);
    if (pts.length === 2) {
      const [a, b] = pts; pts = [];
      const px = Math.hypot(b.x - a.x, b.y - a.y);
      if (!escala) {
        const cm = refCm();
        if (!(cm > 0)) { estado.textContent = "Informe a medida real da referência."; desenhar(); return; }
        escala = { a, b, pxPorCm: px / cm };
        estado.textContent = "3) Agora toque nas duas pontas do que quer medir. Pode medir várias coisas.";
      } else {
        const cm = px / escala.pxPorCm;
        medidas.push({ a, b, cm });
        lista.prepend(h("li", null, `Medida ${medidas.length}: `, h("strong", null, `${n2(cm, 1)} cm`), ` (${n2(cm / 100, 3)} m)`));
      }
    }
    desenhar();
  });
  return [
    h("div", { class: "form" },
      h("div", { class: "campo" }, h("label", null, "Objeto de referência na foto"), ref, refOutra),
      h("div", { class: "campo" }, h("label", null, "Foto"), arquivo)),
    estado, canvas,
    h("div", { class: "acoes-linha" },
      h("button", { type: "button", class: "sec peq", onclick: () => { escala = null; medidas = []; pts = []; limpar(lista); desenhar(); estado.textContent = "2) Toque nas duas pontas da referência."; } }, "Refazer referência"),
      h("button", { type: "button", class: "fantasma peq", onclick: () => { medidas.pop(); lista.firstChild?.remove(); desenhar(); } }, "Desfazer medida")),
    lista,
    h("p", { class: "dica" }, "Para dar certo: a referência tem que estar encostada na mesma parede/superfície do que você vai medir, e a foto tirada de frente (celular paralelo à parede), de longe o suficiente. Serve para estimar; medida final é com trena.")];
}

// ---------------------------------------------------------------------
// 4. Concreto e argamassa por traço
// ---------------------------------------------------------------------
const consumoTraco = (a, b, ac = 0.55) => {
  // traço em volume (cimento : areia : brita). Rendimento ~65% do volume solto; cimento solto ~1420 kg/m³
  const volCim = 1 / ((1 + a + b) * 0.65);
  const kg = volCim * 1420;
  return { kg, areia: volCim * a, brita: volCim * b, agua: kg * ac };
};
function concreto() {
  return calculo({
    campos: [
      { nome: "c", rotulo: "Comprimento", un: "m", valor: "4" }, { nome: "l", rotulo: "Largura", un: "m", valor: "3" },
      { nome: "e", rotulo: "Espessura / altura", un: "cm", valor: "10" }, { nome: "qt", rotulo: "Quantidade de peças", valor: "1" },
      { nome: "traco", rotulo: "Traço (cimento : areia : brita)", valor: "1:2:3", opcoes: [["1:2:3", "1 : 2 : 3 — estrutural (laje, viga, pilar)"], ["1:2.5:3.5", "1 : 2,5 : 3,5 — piso, calçada"],
        ["1:3:4", "1 : 3 : 4 — contrapiso, base"], ["1:3:5", "1 : 3 : 5 — concreto magro"], ["1:3:0", "1 : 3 — argamassa de reboco/assentamento"], ["1:4:0", "1 : 4 — argamassa de chapisco/contrapiso"]] },
      { nome: "perda", rotulo: "Perda", un: "%", valor: "5" }, { nome: "saco", rotulo: "Saco de cimento", un: "kg", valor: "50", opcoes: [["50", "50 kg"], ["25", "25 kg"], ["40", "40 kg"]] },
    ],
    calcular: (v) => {
      const vol = v.c * v.l * (v.e / 100) * (v.qt || 1) * (1 + (v.perda || 0) / 100);
      if (!(vol > 0)) return { aviso: "Preencha as medidas." };
      const [, a, b] = v.traco.split(":").map(Number);
      const k = consumoTraco(a, b);
      return { linhas: [["Volume", `${n2(vol, 3)} m³`, true], ["Cimento", `${n2(Math.ceil(k.kg * vol / Number(v.saco)), 0)} sacos de ${v.saco} kg (${n2(k.kg * vol, 0)} kg)`, true],
        ["Areia", `${n2(k.areia * vol, 2)} m³`], b ? ["Brita", `${n2(k.brita * vol, 2)} m³`] : null, ["Água (aprox.)", `${n2(k.agua * vol, 0)} litros`]].filter(Boolean) };
    },
    dica: "Traço em volume (latas/padiolas), com rendimento de obra. Para concreto estrutural com resistência exigida em projeto, siga o traço do engenheiro ou use concreto usinado.",
  });
}

// ---------------------------------------------------------------------
// 5. Parede: blocos/tijolos e argamassa
// ---------------------------------------------------------------------
const BLOCOS = [["19x19x9", "Cerâmico 9×19×19 cm"], ["19x29x14", "Cerâmico 14×19×29 cm"], ["19x39x14", "Bloco de concreto 14×19×39 cm"], ["19x39x9", "Bloco de concreto 9×19×39 cm"],
  ["5.5x19x9", "Tijolo maciço 5,5×9×19 cm (deitado)"], ["outro", "Outro (digite abaixo)"]];
function parede() {
  return calculo({
    campos: [
      { nome: "c", rotulo: "Comprimento da parede", un: "m", valor: "5" }, { nome: "a", rotulo: "Altura", un: "m", valor: "2.8" },
      { nome: "vaos", rotulo: "Desconto de portas/janelas", un: "m²", valor: "2.1" },
      { nome: "bloco", rotulo: "Bloco / tijolo", valor: "19x19x9", opcoes: BLOCOS },
      { nome: "alt", rotulo: "Outro: altura × comprimento × largura", un: "cm", valor: "", texto: true, ph: "19x29x14" },
      { nome: "junta", rotulo: "Junta", un: "cm", valor: "1" }, { nome: "perda", rotulo: "Perda", un: "%", valor: "5" },
    ],
    calcular: (v) => {
      const area = v.c * v.a - (v.vaos || 0);
      const dims = (v.bloco === "outro" ? v.alt : v.bloco).replace(/,/g, ".").split(/x|×/i).map(Number);
      if (!(area > 0) || dims.length !== 3 || dims.some((x) => !(x > 0))) return { aviso: "Preencha as medidas da parede e do bloco." };
      const [hb, lb, eb] = dims, j = v.junta || 0;
      const porM2 = 10000 / ((hb + j) * (lb + j));
      const qtd = Math.ceil(area * porM2 * (1 + (v.perda || 0) / 100));
      const argM3 = area * (eb / 100) * (j / 100) * (100 / (hb + j) + 100 / (lb + j)) * 1.1;
      const k = consumoTraco(4, 0);
      return { linhas: [["Área de parede", `${n2(area, 2)} m²`], ["Blocos por m²", n2(porM2, 1)], ["Total de blocos", `${n2(qtd, 0)} un`, true],
        ["Argamassa de assentamento", `${n2(argM3, 3)} m³`], ["≈ Cimento (traço 1:4)", `${n2(Math.ceil(k.kg * argM3 / 50), 0)} sacos de 50 kg`], ["≈ Areia", `${n2(k.areia * argM3, 2)} m³`]] };
    },
    dica: "Argamassa calculada pelo volume das juntas com 10% de folga. Reboco: use a calculadora de concreto com o traço de argamassa e a espessura do reboco.",
  });
}

// ---------------------------------------------------------------------
// 6. Piso e revestimento
// ---------------------------------------------------------------------
function piso() {
  return calculo({
    campos: [
      { nome: "c", rotulo: "Comprimento do ambiente", un: "m", valor: "4" }, { nome: "l", rotulo: "Largura", un: "m", valor: "3" },
      { nome: "pa", rotulo: "Peça: largura", un: "cm", valor: "60" }, { nome: "pb", rotulo: "Peça: comprimento", un: "cm", valor: "60" },
      { nome: "esp", rotulo: "Espessura da peça", un: "mm", valor: "8" }, { nome: "junta", rotulo: "Junta", un: "mm", valor: "2" },
      { nome: "cx", rotulo: "m² por caixa", un: "m²", valor: "1.44" },
      { nome: "pag", rotulo: "Paginação", valor: "10", opcoes: [["10", "Reta (10% de perda)"], ["15", "Diagonal (15% de perda)"], ["20", "Muitos recortes (20%)"]] },
      { nome: "dupla", rotulo: "Argamassa colante", valor: "5", opcoes: [["5", "Colagem simples (~5 kg/m²)"], ["8", "Dupla colagem, peças grandes (~8 kg/m²)"]] },
    ],
    calcular: (v) => {
      const area = v.c * v.l;
      if (!(area > 0)) return { aviso: "Preencha as medidas." };
      const comPerda = area * (1 + Number(v.pag) / 100);
      const cx = v.cx > 0 ? Math.ceil(comPerda / v.cx) : null;
      const A = v.pa * 10, B = v.pb * 10;
      const rejKgM2 = A > 0 && B > 0 ? ((A + B) / (A * B)) * v.esp * v.junta * 1.58 : NaN;
      return { linhas: [["Área", `${n2(area, 2)} m²`], ["Com perda", `${n2(comPerda, 2)} m²`, true], cx ? ["Caixas", `${cx} caixas (${n2(cx * v.cx, 2)} m²)`, true] : null,
        ["Argamassa colante", `${n2(Math.ceil(area * Number(v.dupla) / 20), 0)} sacos de 20 kg`], ["Rejunte", `${n2(rejKgM2 * area, 1)} kg`]].filter(Boolean) };
    },
    dica: "Rejunte pela fórmula dos fabricantes: ((A+B)÷(A×B)) × espessura × junta × 1,58 kg/m² (A e B em mm). Compre todas as caixas do mesmo lote.",
  });
}

// ---------------------------------------------------------------------
// 7. Pintura
// ---------------------------------------------------------------------
function pintura() {
  return calculo({
    campos: [
      { nome: "c", rotulo: "Comprimento do cômodo", un: "m", valor: "4" }, { nome: "l", rotulo: "Largura", un: "m", valor: "3" },
      { nome: "pd", rotulo: "Pé-direito", un: "m", valor: "2.7" }, { nome: "vaos", rotulo: "Desconto de portas/janelas", un: "m²", valor: "3" },
      { nome: "teto", rotulo: "Pintar o teto?", valor: "1", opcoes: [["1", "Sim"], ["0", "Não"]] },
      { nome: "demaos", rotulo: "Demãos", valor: "2" }, { nome: "rend", rotulo: "Rendimento por demão", un: "m²/litro", valor: "10" },
    ],
    calcular: (v) => {
      const paredes = 2 * (v.c + v.l) * v.pd - (v.vaos || 0);
      const area = paredes + (v.teto === "1" ? v.c * v.l : 0);
      if (!(area > 0) || !(v.rend > 0)) return { aviso: "Preencha as medidas." };
      const litros = area * (v.demaos || 1) / v.rend;
      const latas18 = Math.floor(litros / 18), resto = litros - latas18 * 18, galoes = Math.ceil(resto / 3.6);
      return { linhas: [["Área a pintar", `${n2(area, 2)} m²`], ["Tinta", `${n2(litros, 1)} litros`, true],
        ["Sugestão de compra", `${latas18 ? `${latas18} lata(s) de 18 L` : ""}${latas18 && galoes ? " + " : ""}${galoes ? `${galoes} galão(ões) de 3,6 L` : ""}` || "—", true],
        ["Massa/selador (1 demão)", `${n2(area / 6, 1)} litros aprox.`]] };
    },
    dica: "O rendimento muda conforme a tinta e a parede: confira o que está na lata. Parede nova pede selador antes.",
  });
}

// ---------------------------------------------------------------------
// 8. Escada (Blondel)
// ---------------------------------------------------------------------
function escada() {
  return calculo({
    campos: [{ nome: "h", rotulo: "Altura total (piso a piso)", un: "cm", valor: "288" }, { nome: "e", rotulo: "Espelho desejado", un: "cm", valor: "18" }, { nome: "larg", rotulo: "Largura da escada", un: "cm", valor: "90" }],
    calcular: (v) => {
      if (!(v.h > 0 && v.e > 0)) return { aviso: "Preencha a altura." };
      const n = Math.round(v.h / v.e), e = v.h / n, p = 63 - 2 * e;
      const ok = e >= 16 && e <= 19 && p >= 25 && p <= 32;
      return { linhas: [["Degraus (espelhos)", `${n}`, true], ["Espelho (altura do degrau)", `${n2(e, 1)} cm`, true], ["Piso (pisada)", `${n2(p, 1)} cm`, true],
        ["Comprimento ocupado", `${n2((n - 1) * p / 100, 2)} m`], ["Fórmula de Blondel (2e + p)", `${n2(2 * e + p, 1)} cm`]],
        aviso: ok ? (v.larg < 80 ? "Largura abaixo de 80 cm fica apertada para uso comum." : "Dimensões confortáveis.") : "Fora do confortável: espelho entre 16 e 19 cm e piso entre 25 e 32 cm." };
    },
    dica: "Blondel: 2 × espelho + piso entre 63 e 64 cm. Confira as exigências do código de obras da sua cidade.",
  });
}

// ---------------------------------------------------------------------
// 9. Telhado e esquadro
// ---------------------------------------------------------------------
function telhado() {
  return calculo({
    campos: [{ nome: "vao", rotulo: "Vão (largura da casa)", un: "m", valor: "8" },
      { nome: "aguas", rotulo: "Tipo", valor: "2", opcoes: [["2", "Duas águas"], ["1", "Uma água (meia-água)"]] },
      { nome: "inc", rotulo: "Inclinação", un: "%", valor: "30" }, { nome: "beiral", rotulo: "Beiral", un: "m", valor: "0.6" }, { nome: "comp", rotulo: "Comprimento da casa", un: "m", valor: "10" }],
    calcular: (v) => {
      const corrida = v.aguas === "2" ? v.vao / 2 : v.vao;
      if (!(corrida > 0)) return { aviso: "Preencha o vão." };
      const alt = corrida * v.inc / 100, graus = Math.atan(v.inc / 100) * 180 / Math.PI;
      const caibro = Math.hypot(corrida, alt) + (v.beiral || 0) / Math.cos(graus * Math.PI / 180);
      const area = caibro * (v.comp + 2 * (v.beiral || 0)) * Number(v.aguas);
      return { linhas: [["Inclinação", `${n2(v.inc, 1)}% = ${n2(graus, 1)}°`], ["Altura da cumeeira", `${n2(alt, 2)} m`, true], ["Comprimento do caibro (com beiral)", `${n2(caibro, 2)} m`, true],
        ["Área do telhado", `${n2(area, 1)} m²`]] };
    },
    dica: "Inclinação mínima depende da telha: cerâmica ~30–35%, fibrocimento ~10–15%, metálica ~5–10%. Confira no catálogo do fabricante.",
  });
}
function esquadro() {
  return calculo({
    campos: [{ nome: "a", rotulo: "Lado A", un: "m", valor: "3" }, { nome: "b", rotulo: "Lado B", un: "m", valor: "4" }, { nome: "d", rotulo: "Diagonal medida (opcional)", un: "m", valor: "" }],
    calcular: (v) => {
      if (!(v.a > 0 && v.b > 0)) return { aviso: "Preencha os lados." };
      const diag = Math.hypot(v.a, v.b);
      const linhas = [["Diagonal certa para 90°", `${n2(diag, 3)} m`, true]];
      let aviso = "Regra do 3-4-5: marque 3 num lado e 4 no outro; a diagonal tem que dar 5 (ou 0,60-0,80-1,00; 1,5-2-2,5…).";
      if (v.d > 0) {
        const ang = Math.acos((v.a ** 2 + v.b ** 2 - v.d ** 2) / (2 * v.a * v.b)) * 180 / Math.PI;
        linhas.push(["Ângulo real", `${n2(ang, 2)}°`, true], ["Diferença na diagonal", `${n2((v.d - diag) * 1000, 0)} mm`]);
        aviso = Math.abs(ang - 90) < 0.15 ? "No esquadro." : ang > 90 ? "Ângulo aberto: feche o canto." : "Ângulo fechado: abra o canto.";
      }
      return { linhas, aviso };
    },
  });
}

// ---------------------------------------------------------------------
// 10. Elétrica (referência NBR 5410, cobre, PVC 70 °C, método B1, 2 condutores carregados)
// ---------------------------------------------------------------------
const CABOS = [[1.5, 17.5], [2.5, 24], [4, 32], [6, 41], [10, 57], [16, 76], [25, 101], [35, 125], [50, 151], [70, 192], [95, 232]];
const DISJ = [6, 10, 16, 20, 25, 32, 40, 50, 63, 70, 80, 100, 125];
function eletrica() {
  return calculo({
    campos: [
      { nome: "p", rotulo: "Potência do circuito", un: "W", valor: "5500" },
      { nome: "v", rotulo: "Tensão", valor: "220", opcoes: [["127", "127 V"], ["220", "220 V"]] },
      { nome: "fp", rotulo: "Tipo de carga", valor: "1", opcoes: [["1", "Resistiva (chuveiro, forno, aquecedor)"], ["0.92", "Iluminação LED / eletrônicos"], ["0.8", "Motor (bomba, compressor, ar-condicionado)"]] },
      { nome: "l", rotulo: "Distância do quadro até a carga", un: "m", valor: "15" },
      { nome: "qv", rotulo: "Queda de tensão máxima", un: "%", valor: "4" },
      { nome: "uso", rotulo: "Circuito", valor: "tug", opcoes: [["ilu", "Iluminação (mín. 1,5 mm²)"], ["tug", "Tomadas e cargas (mín. 2,5 mm²)"]] },
    ],
    calcular: (v) => {
      if (!(v.p > 0 && v.l >= 0)) return { aviso: "Preencha a potência e a distância." };
      const I = v.p / (Number(v.v) * Number(v.fp));
      const minimo = v.uso === "ilu" ? 1.5 : 2.5;
      const porCorrente = CABOS.find(([s, a]) => a >= I && s >= minimo);
      const porQueda = CABOS.find(([s]) => s >= minimo && (2 * 0.0175 * v.l * I / s) / Number(v.v) * 100 <= (v.qv || 4));
      const cabo = [porCorrente, porQueda].filter(Boolean).sort((a, b) => b[0] - a[0])[0];
      if (!cabo) return { linhas: [["Corrente", `${n2(I, 1)} A`, true]], aviso: "Corrente alta demais para esta tabela: projeto com eletricista/engenheiro." };
      const disj = [...DISJ].reverse().find((d) => d >= I && d <= cabo[1]) || DISJ.find((d) => d >= I);
      const queda = (2 * 0.0175 * v.l * I / cabo[0]) / Number(v.v) * 100;
      return { linhas: [["Corrente", `${n2(I, 1)} A`, true], ["Fio (cobre)", `${String(cabo[0]).replace(".", ",")} mm²`, true], ["Disjuntor", `${disj} A`, true],
        ["Capacidade do fio", `${cabo[1]} A`], ["Queda de tensão", `${n2(queda, 2)}%`]],
        aviso: disj > cabo[1] ? "Disjuntor maior que a capacidade do fio: aumente a bitola." : porQueda && porCorrente && porQueda[0] > porCorrente[0] ? "Bitola aumentada por causa da distância (queda de tensão)." : null };
    },
    dica: "Estimativa de referência (NBR 5410, eletroduto embutido, até 3 circuitos juntos). Chuveiro e circuitos de banheiro pedem DR. Instalação real: dimensionada e feita por eletricista qualificado.",
  });
}
function ohm() {
  return calculo({
    campos: [{ nome: "v", rotulo: "Tensão (V)", valor: "220" }, { nome: "i", rotulo: "Corrente (A)", valor: "" }, { nome: "r", rotulo: "Resistência (Ω)", valor: "" }, { nome: "p", rotulo: "Potência (W)", valor: "2200" }],
    calcular: (x) => {
      let { v, i, r, p } = x; const tem = (k) => Number.isFinite(k) && k > 0;
      const n = [v, i, r, p].filter(tem).length;
      if (n < 2) return { aviso: "Preencha 2 valores quaisquer (deixe os outros em branco)." };
      if (tem(v) && tem(i)) { r = v / i; p = v * i; } else if (tem(v) && tem(r)) { i = v / r; p = v * i; } else if (tem(v) && tem(p)) { i = p / v; r = v / i; }
      else if (tem(i) && tem(r)) { v = i * r; p = v * i; } else if (tem(i) && tem(p)) { v = p / i; r = v / i; } else if (tem(r) && tem(p)) { i = Math.sqrt(p / r); v = i * r; }
      return { linhas: [["Tensão", `${n2(v, 2)} V`, true], ["Corrente", `${n2(i, 3)} A`, true], ["Resistência", `${n2(r, 3)} Ω`, true], ["Potência", `${n2(p, 1)} W`, true]],
        aviso: n > 2 ? "Usei os 2 primeiros valores preenchidos (na ordem V, I, R, P)." : null };
    },
    dica: "V = R × I e P = V × I. Para circuitos de corrente alternada com motor, a potência real depende do fator de potência.",
  });
}

// ---------------------------------------------------------------------
// 11. Conversor de medidas
// ---------------------------------------------------------------------
const UNIDADES = {
  comprimento: [["m", 1], ["cm", 0.01], ["mm", 0.001], ["km", 1000], ["pol", 0.0254], ["pé", 0.3048], ["jarda", 0.9144]],
  area: [["m²", 1], ["cm²", 1e-4], ["hectare", 1e4], ["alqueire paulista", 24200], ["pé²", 0.092903]],
  volume: [["m³", 1], ["litro", 0.001], ["lata 18 L", 0.018], ["galão 3,6 L", 0.0036], ["carrinho (60 L)", 0.06]],
  peso: [["kg", 1], ["g", 0.001], ["t", 1000], ["saco 50 kg", 50], ["lb", 0.453592]],
};
function conversor() {
  const tipo = h("select", null, Object.keys(UNIDADES).map((k) => h("option", { value: k }, k[0].toUpperCase() + k.slice(1))));
  const valor = h("input", { inputmode: "decimal", value: "1" });
  const de = h("select");
  const res = h("div", { class: "kit-res" });
  const montar = () => { limpar(de, UNIDADES[tipo.value].map(([u]) => h("option", { value: u }, u))); calc(); };
  const calc = () => {
    const x = lerNum(valor.value), us = UNIDADES[tipo.value], base = x * (us.find(([u]) => u === de.value)?.[1] || 1);
    limpar(res, us.filter(([u]) => u !== de.value).map(([u, f]) => h("div", { class: "kit-linha" }, h("span", null, u), h("strong", null, n2(base / f, 6)))),
      tipo.value === "comprimento" ? h("div", { class: "kit-linha" }, h("span", null, "polegadas (fração)"), h("strong", null, fracao(Math.round(base / 0.0254 * 64) / 64) || n2(base / 0.0254, 3))) : null);
  };
  tipo.addEventListener("change", montar); de.addEventListener("change", calc); valor.addEventListener("input", calc);
  montar();
  return [h("div", { class: "form kit-form" }, h("div", { class: "campo" }, h("label", null, "Medida"), tipo), h("div", { class: "campo" }, h("label", null, "Valor"), valor),
    h("div", { class: "campo" }, h("label", null, "De"), de)), res];
}

// ---------------------------------------------------------------------
const FERRAMENTAS = [
  ["calculadora", "Calculadora", "calculadora", "Conta com prioridade e frações", calculadora],
  ["nivel", "Nível e inclinação", "nivel", "Usa o sensor do celular", nivel],
  ["medir", "Medir por foto", "camera", "Com um objeto de referência", medirFoto],
  ["esquadro", "Esquadro / diagonal", "esquadro", "Regra do 3-4-5", esquadro],
  ["concreto", "Concreto e argamassa", "almoxarifado", "Cimento, areia, brita e água", concreto],
  ["parede", "Blocos e tijolos", "obras", "Quantidade por parede", parede],
  ["piso", "Piso e revestimento", "grade", "Caixas, argamassa e rejunte", piso],
  ["pintura", "Pintura", "pincel", "Litros e latas", pintura],
  ["escada", "Escada", "escada", "Degraus pela fórmula de Blondel", escada],
  ["telhado", "Telhado", "telhado", "Inclinação, cumeeira e caibro", telhado],
  ["eletrica", "Fio e disjuntor", "raio", "Bitola pela corrente e distância", eletrica],
  ["ohm", "Lei de Ohm / potência", "raio", "V, I, R e P", ohm],
  ["conversor", "Conversor de medidas", "regua", "m, pol, pé, litros, sacos…", conversor],
];

export function desenharKit(el, ativa = null) {
  const f = FERRAMENTAS.find((x) => x[0] === ativa);
  if (!f) {
    return limpar(el,
      h("div", { class: "titulo-linha" }, h("div", null, h("h2", { style: { margin: 0 } }, "Ferramentas do app"),
        h("small", null, "Calculadoras e medidores para o dia a dia da obra. Funcionam sem internet depois de abertas."))),
      h("div", { class: "kit-grade" }, FERRAMENTAS.map(([k, t, ico, sub]) =>
        h("button", { type: "button", class: "kit-cartao", onclick: () => desenharKit(el, k) }, h("span", { class: "kit-ico" }, icone(ico, { tam: 26 })), h("strong", null, t), h("small", null, sub)))));
  }
  limpar(el,
    h("div", { class: "titulo-linha" },
      h("div", null, h("button", { type: "button", class: "fantasma peq", onclick: () => desenharKit(el) }, icone("voltar", { tam: 16 }), " Ferramentas"),
        h("h2", { style: { margin: ".3rem 0 0" } }, f[1]))),
    h("section", { class: "cartao kit-corpo" }, f[4]()));
  window.scrollTo(0, 0);
}

/** Tela solta: #/kit */
export async function telaKit(app) { desenharKit(app); }
/** Dentro da obra: aba "Ferramentas do app" */
export async function render(ctx, el) { desenharKit(el); }
