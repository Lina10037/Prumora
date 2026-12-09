// Gráficos simples em SVG, sem biblioteca externa
import { h } from "./ui.js";
import { moeda } from "./sb.js";

const NS = "http://www.w3.org/2000/svg";
const el = (tag, attrs = {}, ...filhos) => {
  const e = document.createElementNS(NS, tag);
  for (const [k, v] of Object.entries(attrs)) e.setAttribute(k, v);
  e.append(...filhos);
  return e;
};

export const CORES = ["#f2b33d", "#2f6fbf", "#8b5cf6", "#16a34a", "#ef4444", "#14b8a6"];

/** Rosca com legenda: itens = [{ nome, valor, cor }] */
export function rosca(itens, { centro = "", sub = "" } = {}) {
  const total = itens.reduce((s, i) => s + Math.max(0, Number(i.valor) || 0), 0);
  const r = 70, c = 2 * Math.PI * r;
  const svg = el("svg", { viewBox: "0 0 200 200", class: "rosca", role: "img", "aria-label": "Distribuição dos custos" });
  svg.append(el("circle", { cx: 100, cy: 100, r, fill: "none", stroke: "#e8edf3", "stroke-width": 26 }));
  let acum = 0;
  for (const i of itens) {
    const v = Math.max(0, Number(i.valor) || 0);
    if (!total || !v) continue;
    const frac = v / total;
    svg.append(el("circle", {
      cx: 100, cy: 100, r, fill: "none", stroke: i.cor, "stroke-width": 26,
      "stroke-dasharray": `${frac * c} ${c}`, "stroke-dashoffset": `${-acum * c}`,
      transform: "rotate(-90 100 100)",
    }, el("title", {}, `${i.nome}: ${moeda(v)} (${Math.round(frac * 100)}%)`)));
    acum += frac;
  }
  svg.append(el("text", { x: 100, y: 98, "text-anchor": "middle", class: "rosca-centro" }, centro));
  svg.append(el("text", { x: 100, y: 118, "text-anchor": "middle", class: "rosca-sub" }, sub));

  return h("div", { class: "grafico-rosca" }, svg,
    h("ul", { class: "legenda" }, itens.map((i) => h("li", null,
      h("span", { class: "ponto", style: { background: i.cor } }),
      h("span", null, i.nome),
      h("strong", null, moeda(i.valor)),
      h("small", null, total ? `${((Number(i.valor) || 0) / total * 100).toFixed(1).replace(".", ",")}%` : "0%")))));
}

/** Barras horizontais: itens = [{ nome, valor, cor }] */
export function barrasH(itens) {
  const max = Math.max(1, ...itens.map((i) => Math.abs(Number(i.valor) || 0)));
  return h("div", { class: "barras-h" }, itens.map((i) => h("div", { class: "barra-h" },
    h("span", { class: "rotulo" }, i.nome),
    h("div", { class: "trilho" }, h("div", { class: "preench", style: { width: `${Math.abs(i.valor) / max * 100}%`, background: i.cor } })),
    h("strong", { class: Number(i.valor) < 0 ? "negativo" : "" }, moeda(i.valor)))));
}

/** Barra de evolução: verde até 90%, amarela até 100%, vermelha acima */
export function evolucao(realizado, orcado) {
  if (!orcado) return h("span", { class: "dica" }, realizado ? "sem orçamento" : "—");
  const pct = Math.round((realizado / orcado) * 100);
  const cls = pct > 100 ? "vermelho" : pct >= 90 ? "amarelo" : "verde";
  return h("div", { class: `evolucao ${cls}${pct < 35 ? " baixo" : ""}` },
    h("div", { style: { width: `${Math.min(100, pct)}%` } }), h("span", null, `${pct}%`));
}
