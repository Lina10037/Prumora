// Ordem de Serviço (O.S.) de uma tarefa, pronta para imprimir ou salvar em PDF
import { sb, data, dataHora, hoje, urlsAssinadas } from "../../sb.js";
import { h } from "../../ui.js";
import { nomeEsp } from "../../constantes.js";

export async function imprimirOS(ctx, t, etapas) {
  const { data: apont } = await sb.from("apontamentos").select("*, usuarios(nome_exibicao)").eq("tarefa_id", t.id).order("data");
  const { data: refs } = await sb.from("midias").select("*").or(`tarefa_id.eq.${t.id},etapa_id.eq.${t.etapa_id}`);
  const urls = await urlsAssinadas("fotos", (refs || []).map((m) => m.caminho));
  const imgsRef = (refs || []).filter((m) => m.caminho && urls[m.caminho]).slice(0, 4);
  const linksRef = (refs || []).filter((m) => m.url);
  const etapa = etapas.find((e) => e.id === t.etapa_id);
  const pai = etapa && etapas.find((e) => e.id === etapa.parent_id);
  const num = `OS-${t.id.slice(0, 8).toUpperCase()}`;
  const linha = (rot, val) => h("tr", null, h("th", null, rot), h("td", null, val || "—"));

  const folha = h("div", { class: "os-folha" },
    h("div", { class: "os-cab" },
      h("div", null, h("img", { src: "icones/icone-96.png", alt: "", width: 44, height: 44 }), h("strong", null, "Prumora")),
      h("div", { class: "os-num" }, h("strong", null, "ORDEM DE SERVIÇO"), h("span", null, num), h("small", null, `Emitida em ${data(hoje())}`))),
    h("table", { class: "os-tabela" },
      linha("Obra", ctx.obra.nome),
      linha("Endereço", [ctx.obra.endereco, ctx.obra.cidade].filter(Boolean).join(" · ")),
      linha("Etapa", pai ? `${pai.numero}. ${pai.nome}` : etapa ? `${etapa.numero}. ${etapa.nome}` : "—"),
      pai ? linha("Subetapa", `${pai.numero}.${etapa.numero} ${etapa.nome}`) : null,
      linha("Serviço", t.titulo),
      linha("Especialidade", nomeEsp(t.especialidade || etapa?.especialidade || pai?.especialidade)),
      linha("Responsável", ctx.nomePessoa(t.responsavel_id)),
      linha("Prazo", t.previsto_fim ? data(t.previsto_fim) : null),
      linha("Andamento", `${t.percentual}%`)),
    h("h3", null, "Descrição do serviço"),
    h("div", { class: "os-caixa" }, t.descricao || " "),
    imgsRef.length || linksRef.length ? [h("h3", null, "Modelo / referência"),
      imgsRef.length ? h("div", { class: "os-refs" }, imgsRef.map((m) => h("figure", null, h("img", { src: urls[m.caminho], alt: "" }), m.titulo ? h("figcaption", null, m.titulo) : null))) : null,
      linksRef.map((m) => h("p", { class: "os-link" }, `${m.titulo || "Link"}: ${m.url}`))] : null,
    h("h3", null, "Registros de trabalho"),
    (apont || []).length
      ? h("table", { class: "os-tabela grade" }, h("tr", null, h("th", null, "Data"), h("th", null, "Profissional"), h("th", null, "Situação"), h("th", null, "Obs.")),
          apont.map((a) => h("tr", null, h("td", null, data(a.data)), h("td", null, a.usuarios?.nome_exibicao), h("td", null, a.situacao === "concluida" ? "Concluiu" : `${a.percentual}%`), h("td", null, a.observacao || ""))))
      : h("div", { class: "os-caixa baixa" }, " "),
    h("h3", null, "Materiais utilizados"),
    h("div", { class: "os-caixa" }, " "),
    h("div", { class: "os-assin" },
      h("div", null, h("span", null), "Profissional"),
      h("div", null, h("span", null), "Gestor da obra"),
      h("div", null, h("span", null), "Data de conclusão")),
    h("small", { class: "os-rodape" }, `Gerado pelo Prumora em ${dataHora(new Date().toISOString())}`));

  const fundo = h("div", { class: "os-fundo" },
    h("div", { class: "os-barra" },
      h("button", { type: "button", class: "ouro", onclick: () => window.print() }, "Imprimir / salvar PDF"),
      h("button", { type: "button", class: "sec", onclick: () => fundo.remove() }, "Fechar")),
    folha);
  document.body.append(fundo);
}
