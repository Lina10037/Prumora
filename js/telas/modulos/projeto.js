// Planta e projeto da obra: só aparece o que foi cadastrado
import { h, limpar, cartao, botao } from "../../ui.js";
import { icone } from "../../icones.js";
import { carregarMidias, CATEGORIAS, verImagem, linkMidia, adicionarMidia, blocoMidias, gerenciar } from "../midias.js";

export async function render(ctx, el) {
  const todas = await carregarMidias(ctx.obra.id);
  const recarregar = () => render(ctx, el);
  const g = ctx.gestor && ctx.pode("cronograma");
  const daObra = todas.filter((m) => !m.etapa_id && !m.tarefa_id);
  const deEtapas = todas.filter((m) => m.etapa_id || m.tarefa_id);
  if (g) ctx.fab({ texto: "Adicionar", icone: "mais", fn: () => adicionarMidia(ctx, {}, "planta", recarregar) });

  const secaoCat = (cat) => {
    const ls = daObra.filter((m) => m.categoria === cat);
    if (!ls.length) return null;
    const imgs = ls.filter((m) => m.img), links = ls.filter((m) => m.url && !m.img);
    return cartao(CATEGORIAS[cat].t, g ? botao("Gerenciar", () => gerenciar(ctx, ls, recarregar), "fantasma peq") : null,
      cat === "360" ? h("p", { class: "dica", style: { marginTop: 0 } }, "Abre no navegador. Precisa de internet e de um celular bom (com celular simples pode travar).") : null,
      imgs.length ? h("div", { class: cat === "planta" ? "midias-grade grande" : "midias-grade" }, imgs.map((m) =>
        h("button", { type: "button", class: "midia", onclick: () => verImagem(m) }, h("img", { src: m.img, alt: m.titulo || "", loading: "lazy" }), m.titulo ? h("span", null, m.titulo) : null))) : null,
      links.length ? h("div", { class: cat === "360" ? "botoes-grandes" : "acoes-linha" }, links.map((m) => cat === "360"
        ? h("a", { href: m.url, target: "_blank", rel: "noopener", class: "botao-360" }, icone("cubo", { tam: 22 }), h("span", null, m.titulo || "Abrir visualização 360° / 3D"))
        : linkMidia(m))) : null);
  };

  limpar(el,
    h("div", { class: "titulo-linha" },
      h("div", null, h("h2", { style: { margin: 0 } }, "Planta e projeto"),
        h("small", null, "Planta baixa, imagens 3D, tour 360° e links do Drive. As referências de cada etapa aparecem também em Etapas e tarefas.")),
      g ? h("button", { class: "ouro", onclick: () => adicionarMidia(ctx, {}, "planta", recarregar) }, icone("mais"), "Adicionar") : null),
    !todas.length ? h("div", { class: "cartao vazio" }, icone("planta", { tam: 40 }),
      h("p", null, g ? "Nada cadastrado ainda. Envie a planta baixa (foto ou imagem), imagens 3D feitas em outro programa, o link do 360° (Planner 5D, Kuula…) ou o link da pasta do Drive."
        : "O gestor ainda não colocou a planta nem o projeto desta obra.")) : null,
    ["planta", "3d", "360", "documento", "referencia"].map(secaoCat),
    deEtapas.length ? cartao("Referências das etapas e tarefas", null,
      ctx.etapas.filter((e) => deEtapas.some((m) => m.etapa_id === e.id)).map((e) =>
        h("div", { class: "pilha", style: { marginBottom: ".8rem" } }, h("strong", null, ctx.nomeEtapa(e.id)),
          blocoMidias({ ...ctx, gestor: false }, deEtapas.filter((m) => m.etapa_id === e.id), { titulo: "" }))),
      deEtapas.some((m) => m.tarefa_id && !m.etapa_id) ? h("small", null, "Referências de tarefas aparecem dentro de cada tarefa, em Etapas e tarefas.") : null) : null);
}
