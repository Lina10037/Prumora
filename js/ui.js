// Pequena biblioteca de interface (sem framework)
import { icone } from "./icones.js";

export function h(tag, attrs, ...filhos) {
  const el = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v === null || v === undefined || v === false) continue;
    if (k.startsWith("on") && typeof v === "function") el.addEventListener(k.slice(2).toLowerCase(), v);
    else if (k === "class") el.className = v;
    else if (k === "style" && typeof v === "object") Object.assign(el.style, v);
    else if (k in el && typeof v !== "string") el[k] = v;
    else el.setAttribute(k, v === true ? "" : v);
  }
  for (const f of filhos.flat(Infinity)) {
    if (f === null || f === undefined || f === false) continue;
    el.append(f instanceof Node ? f : document.createTextNode(String(f)));
  }
  return el;
}

export function limpar(el, ...filhos) {
  el.replaceChildren(...filhos.flat(Infinity).filter((f) => f !== null && f !== undefined && f !== false));
  return el;
}

// ---- avisos ----
export function aviso(msg, tipo = "ok") {
  const zona = document.getElementById("avisos");
  const t = h("div", { class: `aviso ${tipo}`, role: "status" }, msg);
  zona.append(t);
  setTimeout(() => t.remove(), tipo === "erro" ? 6000 : 3500);
}
export const erro = (e) => aviso(e?.message || String(e), "erro");

// ---- janela modal ----
export function modal(titulo, conteudo, { largo = false } = {}) {
  const fundo = h("div", { class: "modal-fundo" });
  const fechar = () => fundo.remove();
  const caixa = h("div", { class: "modal" + (largo ? " largo" : ""), role: "dialog", "aria-modal": "true" },
    h("div", { class: "modal-topo" }, h("h3", null, titulo), h("button", { class: "fechar", onclick: fechar, "aria-label": "Fechar" }, "×")),
    h("div", { class: "modal-corpo" }, typeof conteudo === "function" ? conteudo(fechar) : conteudo));
  fundo.append(caixa);
  fundo.addEventListener("click", (e) => { if (e.target === fundo) fechar(); });
  document.body.append(fundo);
  caixa.querySelector("input, select, textarea")?.focus();
  return fechar;
}

export function confirmar(texto, { ok = "Confirmar", perigo = false } = {}) {
  return new Promise((resolve) => {
    const fechar = modal("Confirmar", (f) => [
      h("p", null, texto),
      h("div", { class: "acoes" },
        h("button", { class: "sec", onclick: () => { f(); resolve(false); } }, "Cancelar"),
        h("button", { class: perigo ? "perigo" : "", onclick: () => { f(); resolve(true); } }, ok)),
    ]);
    void fechar;
  });
}

// ---- formulários ----
// campos: [{ nome, rotulo, tipo, opcoes:[[valor, texto]], obrigatorio, valor, passo, min, max, dica, multiplo }]
export function formulario(campos, aoEnviar, { botao = "Salvar", classe = "" } = {}) {
  const form = h("form", { class: "form " + classe, novalidate: false });
  for (const c of campos) form.append(campo(c));
  const btn = h("button", { type: "submit" }, botao);
  form.append(h("div", { class: "acoes" }, btn));
  form.addEventListener("submit", async (e) => {
    e.preventDefault();
    const valores = lerForm(form, campos);
    btn.disabled = true;
    const original = btn.textContent;
    btn.textContent = "Aguarde…";
    try { await aoEnviar(valores, form); }
    catch (err) { erro(err); }
    finally { btn.disabled = false; btn.textContent = original; }
  });
  return form;
}

function campo(c) {
  const id = "f_" + c.nome + "_" + Math.random().toString(36).slice(2, 7);
  let ctrl;
  if (c.tipo === "select") {
    ctrl = h("select", { id, name: c.nome, required: c.obrigatorio },
      (c.opcoes || []).map(([v, t]) => h("option", { value: v ?? "", selected: String(v ?? "") === String(c.valor ?? "") }, t)));
  } else if (c.tipo === "textarea") {
    ctrl = h("textarea", { id, name: c.nome, required: c.obrigatorio, rows: c.linhas || 3, placeholder: c.placeholder || "" }, c.valor ?? "");
  } else if (c.tipo === "checks") {
    const marcados = new Set((c.valor || []).map(String));
    ctrl = h("div", { class: "checks", id },
      (c.opcoes || []).map(([v, t]) => h("label", { class: "check" },
        h("input", { type: "checkbox", name: c.nome, value: v, checked: marcados.has(String(v)) }), " ", t)));
  } else if (c.tipo === "arquivo") {
    ctrl = h("input", { id, name: c.nome, type: "file", accept: c.aceita || "", multiple: c.multiplo, required: c.obrigatorio });
  } else {
    ctrl = h("input", {
      id, name: c.nome, type: c.tipo || "text", required: c.obrigatorio, value: c.valor ?? "",
      step: c.passo, min: c.min, max: c.max, placeholder: c.placeholder || "",
      autocomplete: c.autocomplete || "off", autocapitalize: c.tipo === "password" || c.nome === "usuario" ? "none" : null,
      pattern: c.padrao, minlength: c.minimo,
    });
  }
  if (c.tipo === "password") {
    const olho = h("button", { type: "button", class: "ver-senha", "aria-label": "Mostrar senha",
      onclick: () => { ctrl.type = ctrl.type === "password" ? "text" : "password"; olho.classList.toggle("ativo"); } }, icone("olho", { tam: 20 }));
    ctrl = h("div", { class: "senha" }, ctrl, olho);
  }
  return h("div", { class: "campo" + (c.tipo === "checks" ? " largo" : "") },
    h("label", { for: id }, c.rotulo, c.obrigatorio ? h("span", { class: "obr" }, " *") : null),
    ctrl, c.dica ? h("small", null, c.dica) : null);
}

function lerForm(form, campos) {
  const fd = new FormData(form);
  const v = {};
  for (const c of campos) {
    if (c.tipo === "checks") v[c.nome] = fd.getAll(c.nome);
    else if (c.tipo === "arquivo") v[c.nome] = [...form.querySelector(`[name="${c.nome}"]`).files];
    else {
      let x = fd.get(c.nome);
      if (typeof x === "string") x = x.trim();
      if (x === "") x = null;
      if (c.tipo === "number" && x !== null) x = Number(String(x).replace(",", "."));
      v[c.nome] = x;
    }
  }
  return v;
}

// ---- tabela ----
// colunas: [{ t: "Título", v: (linha) => conteúdo, classe }]
export function tabela(colunas, linhas, { vazio = "Nada por aqui ainda.", classe = "responsiva", rodape = null } = {}) {
  if (!linhas || linhas.length === 0) return h("p", { class: "vazio" }, vazio);
  return h("div", { class: "tabela-rolagem" },
    h("table", { class: classe },
      h("thead", null, h("tr", null, colunas.map((c) => h("th", { class: c.classe }, c.t)))),
      h("tbody", null, linhas.map((l) => h("tr", null, colunas.map((c) => h("td", { class: c.classe, "data-t": c.t }, h("span", { class: "celula" }, c.v(l))))))),
      rodape ? h("tfoot", null, h("tr", null, rodape.map((c, i) => h("td", { class: colunas[i]?.classe, "data-t": colunas[i]?.t ?? "" }, h("span", { class: "celula" }, c))))) : null));
}

export const barra = (pct) =>
  h("div", { class: "barra", title: `${pct}%` }, h("div", { style: { width: `${Math.max(0, Math.min(100, pct))}%` } }));

export const selo = (texto, tipo = "") => h("span", { class: `selo ${tipo}` }, texto);

export function secao(titulo, ...conteudo) {
  return h("section", { class: "cartao" }, titulo ? h("h2", null, titulo) : null, ...conteudo);
}

/** Cartão com título e ações à direita */
export function cartao(titulo, acoes, ...conteudo) {
  return h("section", { class: "cartao" },
    h("div", { class: "cartao-topo" }, h("h2", null, titulo), acoes ? h("div", { class: "acoes-linha" }, acoes) : null),
    ...conteudo);
}

export const kpi = (rotulo, valor, sub, cor = "") =>
  h("div", { class: `kpi ${cor}` }, h("small", null, rotulo), h("strong", null, valor), sub ? h("span", { class: "sub" }, sub) : null);

export const iniciais = (nome) => (nome || "?").split(/\s+/).filter(Boolean).slice(0, 2).map((p) => p[0]).join("").toUpperCase();

export const carregando = () => h("div", { class: "esqueleto", "aria-label": "Carregando", role: "status" },
  h("div", { class: "esq-linha largo" }), h("div", { class: "esq-grade" }, [1, 2, 3, 4].map(() => h("div", { class: "esq-bloco" }))),
  h("div", { class: "esq-bloco alto" }), h("div", { class: "esq-linha" }), h("div", { class: "esq-linha curto" }));

export const botao = (texto, aoClicar, classe = "") => h("button", {
  class: classe, type: "button",
  onclick: async (e) => {
    const b = e.currentTarget; b.disabled = true;
    try { await aoClicar(e); } catch (err) { erro(err); } finally { b.disabled = false; }
  },
}, texto);
