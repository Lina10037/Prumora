// Menu lateral (computador) e título do topo
import { h, limpar } from "./ui.js";
import { icone } from "./icones.js";

const lateral = () => document.getElementById("lateral");

export function definirTitulo(texto) {
  document.getElementById("topo-titulo").textContent = texto || "";
}

/** Menu geral: Obras, Notificações, Conta */
export function lateralGeral(rotaAtiva, naoLidas = 0) {
  const el = lateral();
  el.hidden = false;
  const link = (href, ico, texto, ativo, badge) =>
    h("a", { href, class: "lat-link" + (ativo ? " ativa" : "") }, icone(ico), texto, badge ? h("span", { class: "badge" }, badge) : null);
  limpar(el,
    h("a", { href: "#/inicio", class: "lat-marca" }, h("img", { src: "icones/icone-48.png", alt: "", width: 30, height: 30 }), "Prumora"),
    h("div", { class: "lat-titulo" }, "Menu"),
    link("#/inicio", "obras", "Obras", rotaAtiva === "inicio"),
    link("#/kit", "calculadora", "Ferramentas do app", rotaAtiva === "kit"),
    link("#/notificacoes", "sino", "Notificações", rotaAtiva === "notificacoes", naoLidas || null),
    link("#/conta", "usuario", "Minha conta", rotaAtiva === "conta"),
    h("div", { class: "lat-rodape" }, "A obra no prumo, em tempo real."));
}

/** Menu da obra: capa + módulos */
export function lateralObra({ obra, capaUrl, abas, ativa }) {
  const el = lateral();
  el.hidden = false;
  limpar(el,
    h("a", { href: "#/inicio", class: "lat-marca" }, h("img", { src: "icones/icone-48.png", alt: "", width: 30, height: 30 }), "Prumora"),
    h("a", { href: "#/inicio", class: "lat-link" }, icone("voltar"), "Todas as obras"),
    h("div", { class: "lat-obra" },
      h("div", { class: "capa", style: capaUrl ? { backgroundImage: `url("${capaUrl}")` } : null }, capaUrl ? null : icone("obras", { tam: 34 })),
      h("strong", null, obra.nome),
      h("small", null, obra.cidade || obra.endereco || "")),
    h("div", { class: "lat-titulo" }, "Obra"),
    abas.map(([k, d]) => h("a", { href: `#/obra/${obra.id}/${k}`, class: "lat-link" + (k === ativa ? " ativa" : "") }, icone(d.i), d.t)),
    h("div", { class: "lat-rodape" }, "Prumora"));
}

export function esconderLateral() {
  const el = lateral();
  el.hidden = true;
  limpar(el);
}

// ---------- celular: barra inferior, botão de ação e voltar ----------
const barra = () => document.getElementById("barra-inferior");

export function barraGeral(rota, naoLidas = 0) {
  const el = barra(); el.hidden = false;
  const item = (href, ico, texto, ativo, badge) => h("a", { href, class: ativo ? "ativa" : "" },
    h("span", { class: "bi-ico" }, icone(ico, { tam: 22 }), badge ? h("span", { class: "bi-badge" }, badge > 99 ? "99+" : badge) : null), texto);
  limpar(el,
    item("#/inicio", "obras", "Obras", rota === "inicio"),
    item("#/kit", "calculadora", "Ferramentas", rota === "kit"),
    item("#/notificacoes", "sino", "Avisos", rota === "notificacoes", naoLidas || null),
    item("#/conta", "usuario", "Conta", rota === "conta"));
  topoVoltar(null);
}

/** abas: [[chave, {t, i}], ...] — as 4 primeiras ficam na barra, o resto em "Mais" */
export function barraObra(obraId, abas, ativa) {
  const el = barra(); el.hidden = false;
  const principais = abas.slice(0, 4), resto = abas.slice(4);
  const curto = { painel: "Visão", cronograma: "Etapas", compras: "Compras", almoxarifado: "Estoque" };
  const noResto = resto.some(([k]) => k === ativa);
  limpar(el,
    principais.map(([k, d]) => h("a", { href: `#/obra/${obraId}/${k}`, class: k === ativa ? "ativa" : "" },
      h("span", { class: "bi-ico" }, icone(d.i, { tam: 22 })), curto[k] || d.t)),
    h("button", { type: "button", class: noResto ? "ativa" : "", onclick: () => abrirMais(obraId, resto, ativa) },
      h("span", { class: "bi-ico" }, icone("menu", { tam: 22 })), noResto ? (abas.find(([k]) => k === ativa)?.[1].t.split(" ")[0]) : "Mais"));
  topoVoltar("#/inicio");
}

function abrirMais(obraId, resto, ativa) {
  const fundo = h("div", { class: "folha-fundo", onclick: (e) => { if (e.target === fundo) fundo.remove(); } },
    h("div", { class: "folha" },
      h("div", { class: "folha-alca" }),
      h("div", { class: "folha-grade" }, resto.map(([k, d]) =>
        h("a", { href: `#/obra/${obraId}/${k}`, class: k === ativa ? "ativa" : "", onclick: () => fundo.remove() },
          h("span", { class: "fg-ico" }, icone(d.i, { tam: 24 })), d.t))),
      h("a", { href: "#/inicio", class: "folha-sair", onclick: () => fundo.remove() }, icone("voltar", { tam: 18 }), "Todas as obras")));
  document.body.append(fundo);
}

export function esconderBarra() { barra().hidden = true; definirFab(null); topoVoltar(null); }

function topoVoltar(href) {
  const v = document.getElementById("topo-voltar");
  if (!v.firstChild) v.append(icone("voltar", { tam: 24 }));
  v.hidden = !href;
  if (href) v.href = href;
  document.querySelector("#topo .marca").classList.toggle("com-voltar", !!href);
}

/** Botão flutuante de ação principal (celular). acao = { texto, icone, fn } ou null */
export function definirFab(acao) {
  const f = document.getElementById("fab");
  if (!acao) { f.hidden = true; f.onclick = null; return; }
  limpar(f, icone(acao.icone || "mais", { tam: 22 }), h("span", null, acao.texto));
  f.onclick = acao.fn;
  f.hidden = false;
}
