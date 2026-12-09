// Planta baixa, imagens 3D, 360° e referências (obra, etapa e tarefa)
import { sb, q, enviarImagem, urlsAssinadas, hoje } from "../sb.js";
import { h, limpar, modal, aviso, botao, confirmar } from "../ui.js";
import { icone } from "../icones.js";

export const CATEGORIAS = {
  planta: { t: "Planta baixa", i: "planta" },
  "3d": { t: "Imagens 3D", i: "cubo" },
  "360": { t: "Visualização 360° / 3D", i: "cubo" },
  referencia: { t: "Modelos e referências", i: "camera" },
  documento: { t: "Documentos e links (Drive)", i: "link" },
};

export async function carregarMidias(obraId) {
  const lista = await q(sb.from("midias").select("*").eq("obra_id", obraId).order("criado_em")).catch(() => []);
  const urls = await urlsAssinadas("fotos", lista.map((m) => m.caminho));
  lista.forEach((m) => { m.img = m.caminho ? urls[m.caminho] : null; });
  return lista;
}

const dominio = (u) => { try { return new URL(u).hostname.replace(/^www\./, ""); } catch { return u; } };
const ehVisual = (m) => m.categoria === "360" || /planner5d|matterport|kuula|momento360|sketchfab|roomsketcher|floorplanner|homestyler|3dwarehouse|kujiale|coohom/i.test(m.url || "");

export function verImagem(m) {
  modal(m.titulo || CATEGORIAS[m.categoria]?.t || "Imagem", [
    h("img", { src: m.img, alt: m.titulo || "", class: "midia-grande" }),
    h("div", { class: "acoes-linha" },
      h("a", { href: m.img, target: "_blank", rel: "noopener", class: "botao-link" }, "Abrir em tela cheia (dá zoom)"),
      m.url ? h("a", { href: m.url, target: "_blank", rel: "noopener", class: "botao-link" }, `Abrir link (${dominio(m.url)})`) : null),
  ], { largo: true });
}

/** Mostra imagens (miniaturas) e links. Some sozinho se não tiver nada (a não ser para o gestor, com o botão de adicionar). */
export function blocoMidias(ctx, lista, { alvo = {}, titulo = "Modelos e referências", categoria = "referencia", depois, compacto = true } = {}) {
  const g = ctx.gestor && ctx.pode("cronograma");
  if (!lista.length && !g) return null;
  const imgs = lista.filter((m) => m.img), links = lista.filter((m) => m.url && !m.img);
  return h("div", { class: "midias" + (compacto ? " compacto" : "") },
    lista.length ? h("small", { class: "midias-tit" }, icone("camera", { tam: 14 }), ` ${titulo}`) : null,
    imgs.length ? h("div", { class: "midias-grade" }, imgs.map((m) => h("button", { type: "button", class: "midia", onclick: () => verImagem(m), title: m.titulo || "" },
      h("img", { src: m.img, alt: m.titulo || "", loading: "lazy" }), m.titulo ? h("span", null, m.titulo) : null))) : null,
    links.length ? h("div", { class: "acoes-linha" }, links.map((m) => linkMidia(m))) : null,
    g ? h("div", { class: "acoes-linha" },
      botao([icone("mais", { tam: 14 }), " Imagem ou link"], () => adicionarMidia(ctx, alvo, categoria, depois), "fantasma peq"),
      lista.length ? botao("Gerenciar", () => gerenciar(ctx, lista, depois), "fantasma peq") : null) : null);
}

export const linkMidia = (m) => h("a", { href: m.url, target: "_blank", rel: "noopener", class: "midia-link" + (ehVisual(m) ? " visual" : "") },
  icone(ehVisual(m) ? "cubo" : "link", { tam: 16 }), m.titulo || dominio(m.url));

export function adicionarMidia(ctx, alvo, categoria, depois, { categorias = null } = {}) {
  const cats = categorias || (alvo.etapa_id || alvo.tarefa_id ? ["referencia", "planta", "3d", "360", "documento"] : ["planta", "3d", "360", "documento", "referencia"]);
  const sel = h("select", null, cats.map((k) => h("option", { value: k, selected: k === categoria }, CATEGORIAS[k].t)));
  const titulo = h("input", { placeholder: "Ex.: Planta térreo, Fachada, Banheiro modelo" });
  const arq = h("input", { type: "file", accept: "image/*", multiple: true });
  const url = h("input", { type: "url", inputmode: "url", placeholder: "https://drive.google.com/… ou link do Planner 5D" });
  const dica = h("small");
  const ajustar = () => {
    dica.textContent = sel.value === "360" ? "Cole o link de visualização 360°/3D (Planner 5D, Kuula, Matterport…). Abre no navegador; precisa de internet e de um celular bom."
      : sel.value === "documento" ? "Cole o link da pasta ou arquivo (Google Drive, OneDrive, Dropbox). Lembre de liberar o acesso no Drive."
      : "Envie a imagem, coloque um link, ou os dois. Só precisa de um.";
  };
  sel.addEventListener("change", ajustar); ajustar();
  modal("Adicionar ao projeto", (fechar) => {
    const btn = h("button", { type: "submit", class: "ouro" }, "Salvar");
    return h("form", { class: "pilha", onsubmit: async (e) => {
      e.preventDefault();
      try {
        const arquivos = [...arq.files], link = url.value.trim();
        if (!arquivos.length && !link) throw new Error("Coloque uma imagem ou um link (ou os dois).");
        if (link && !/^https?:\/\//i.test(link)) throw new Error("O link precisa começar com https://");
        btn.disabled = true; btn.textContent = "Enviando…";
        const base = { obra_id: ctx.obra.id, etapa_id: alvo.etapa_id || null, tarefa_id: alvo.tarefa_id || null, categoria: sel.value, titulo: titulo.value.trim() || null, criado_por: ctx.eu.id };
        if (!arquivos.length) await q(sb.from("midias").insert({ ...base, url: link }));
        for (const [i, f] of arquivos.entries()) {
          if (f.size > 10 * 1024 * 1024) { aviso(`${f.name} passa de 10 MB e foi ignorada.`, "erro"); continue; }
          const caminho = await enviarImagem("fotos", `${ctx.obra.id}/projeto/${hoje().slice(0, 7)}`, f);
          await q(sb.from("midias").insert({ ...base, caminho, url: i === 0 && link ? link : null,
            titulo: base.titulo && arquivos.length > 1 ? `${base.titulo} (${i + 1})` : base.titulo }));
        }
        fechar(); aviso("Adicionado."); depois?.();
      } catch (err) { aviso(err.message, "erro"); btn.disabled = false; btn.textContent = "Salvar"; }
    } },
      h("div", { class: "campo" }, h("label", null, "O que é"), sel),
      h("div", { class: "campo" }, h("label", null, "Nome (opcional)"), titulo),
      h("div", { class: "campo" }, h("label", null, "Imagem (opcional)"), arq),
      h("div", { class: "campo" }, h("label", null, "Link (opcional)"), url, dica),
      h("div", { class: "acoes" }, btn));
  });
}

export function gerenciar(ctx, lista, depois) {
  modal("Imagens e links", (fechar) => h("div", { class: "pilha" }, lista.map((m) => h("div", { class: "linha" },
    h("span", null, m.img ? h("img", { src: m.img, alt: "", class: "midia-mini" }) : icone("link", { tam: 18 }), " ",
      h("strong", null, m.titulo || CATEGORIAS[m.categoria].t), h("small", null, ` · ${CATEGORIAS[m.categoria].t}${m.url ? " · " + dominio(m.url) : ""}`)),
    botao("Apagar", async () => {
      if (!(await confirmar("Apagar este item do projeto?", { perigo: true, ok: "Apagar" }))) return;
      if (m.caminho) await sb.storage.from("fotos").remove([m.caminho]);
      await q(sb.from("midias").delete().eq("id", m.id)); fechar(); depois?.();
    }, "perigo peq")))));
}
