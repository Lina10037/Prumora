// Auditoria: só o que importa (etapas e tarefas, compras e almoxarifado). Só o gestor apaga.
import { sb, q, rpc, dataHora, num } from "../../sb.js";
import { h, limpar, cartao, aviso, botao, confirmar, selo } from "../../ui.js";
import { icone } from "../../icones.js";

const TABELAS = ["etapas", "tarefas", "apontamentos", "requisicoes", "recebimentos", "movimentacoes", "retiradas", "epi_entregas"];
const GRUPO = { etapas: "etapas", tarefas: "etapas", apontamentos: "etapas", requisicoes: "compras", recebimentos: "compras",
                movimentacoes: "almox", retiradas: "almox", epi_entregas: "almox" };
const GRUPOS = [["todos", "Tudo"], ["etapas", "Etapas e tarefas"], ["compras", "Compras"], ["almox", "Almoxarifado"]];
const ST_REQ = { solicitado: "pedida", cotando: "em orçamento", aprovado: "aprovada", comprado: "comprada", entregue: "recebida na obra", devolvido: "devolvida ao fornecedor", cancelado: "cancelada" };
const MOV = { entrada_compra: "Entrada por compra", entrada_avulsa: "Entrada avulsa", saida_uso: "Saída para uso", devolucao: "Devolução ao estoque",
  transferencia_saida: "Transferência para outra obra", transferencia_entrada: "Transferência recebida", perda: "Perda / avaria", ajuste_mais: "Ajuste +",
  ajuste_menos: "Ajuste −", estorno: "Estorno", venda: "Venda de sobra", doacao: "Doação de sobra", devolucao_compra: "Devolução ao fornecedor" };
let filtro = "todos";

export async function render(ctx, el) {
  const [linhas, itens] = await Promise.all([
    q(sb.from("auditoria").select("*").eq("obra_id", ctx.obra.id).in("tabela", TABELAS).order("criado_em", { ascending: false }).limit(600)),
    q(sb.from("itens").select("id, nome, unidade")),
  ]);
  const recarregar = () => render(ctx, el);
  const nomes = { [ctx.eu.id]: ctx.eu.nome_exibicao };
  for (const m of ctx.membros) nomes[m.usuario_id] = m.usuarios.nome_exibicao;
  const quem = (id) => (id ? nomes[id] || "Alguém" : "Sistema");
  const item = (id) => itens.find((i) => i.id === id);
  const etapa = (id) => ctx.nomeEtapa(id);

  /** transforma o registro bruto num texto curto; null = não mostra (edições, aceites…) */
  const descrever = (a) => {
    const d = a.depois || {}, v = a.antes || {};
    const mudou = (k) => a.acao === "update" && JSON.stringify(d[k]) !== JSON.stringify(v[k]);
    switch (a.tabela) {
      case "etapas":
        if (a.acao === "insert") return [`Nova ${d.parent_id ? "subetapa" : "etapa"} pendente: ${d.nome}`, "cinza"];
        if (mudou("percentual")) return d.percentual >= 100 ? [`${d.nome} concluída`, "verde"] : [`${d.nome}: ${v.percentual}% → ${d.percentual}%`, "azul"];
        return null;
      case "tarefas":
        if (a.acao === "insert") return [`Nova tarefa pendente: ${d.titulo} (${etapa(d.etapa_id)})`, "cinza"];
        if (mudou("status") && d.status === "concluida") return [`Tarefa concluída: ${d.titulo}`, "verde"];
        if (mudou("status") && d.status === "pendente") return [`Tarefa voltou para pendente: ${d.titulo}`, "amarelo"];
        if (mudou("percentual")) return [`${d.titulo}: ${v.percentual}% → ${d.percentual}%`, "azul"];
        return null;
      case "apontamentos":
        return a.acao === "insert" ? [`Registro de trabalho: ${d.situacao === "concluida" ? "concluiu" : `chegou a ${d.percentual}%`}${d.observacao ? ` · ${d.observacao}` : ""}`, "azul"] : null;
      case "requisicoes":
        if (a.acao === "insert") return ["Requisição de compra pedida", "cinza"];
        if (a.acao === "delete") return ["Requisição apagada", "vermelho"];
        if (mudou("status")) return [`Requisição ${ST_REQ[d.status] || d.status}${d.valor_aprovado && d.status === "aprovado" ? "" : ""}`, d.status === "entregue" ? "verde" : d.status === "cancelado" ? "vermelho" : "roxo"];
        return null;
      case "recebimentos":
        return a.acao === "insert" ? [`Material recebido com nota fiscal ${d.nota_numero || "s/n"}`, "verde"] : null;
      case "movimentacoes": {
        if (a.acao !== "insert") return null;
        const i = item(d.item_id);
        return [`${MOV[d.tipo] || d.tipo}: ${num(d.quantidade, 3)} ${i?.unidade || ""} de ${i?.nome || "material"}${d.motivo ? ` · ${d.motivo}` : ""}`, d.sinal > 0 ? "verde" : "cinza"];
      }
      case "retiradas": {
        const i = item(d.item_id);
        const txt = `${num(d.quantidade, 3)} ${i?.unidade || ""} de ${i?.nome || "material"}`;
        if (a.acao === "insert") return [`Pediu ${d.tipo === "retirada" ? "retirada" : "devolução"}: ${txt}`, "cinza"];
        if (mudou("status") && ["aprovada", "recusada"].includes(d.status)) return [`${d.tipo === "retirada" ? "Retirada" : "Devolução"} ${d.status}: ${txt}${d.epi_liberado_por ? " (EPI liberada fora do prazo)" : ""}`, d.status === "aprovada" ? "verde" : "vermelho"];
        return null;
      }
      case "epi_entregas": {
        const i = item(d.item_id);
        if (a.acao === "insert") return [`EPI ${i?.nome || ""} entregue para ${quem(d.usuario_id)}${d.fora_do_prazo ? " (fora do prazo, liberada pelo gestor)" : ""}`, d.fora_do_prazo ? "amarelo" : "azul"];
        if (mudou("devolvido_em")) return [`EPI ${i?.nome || ""} devolvida por ${quem(d.usuario_id)} (${d.estado_devolucao})`, "verde"];
        return null;
      }
    }
    return null;
  };

  const eventos = linhas.map((a) => ({ a, txt: descrever(a) })).filter((x) => x.txt && (filtro === "todos" || GRUPO[x.a.tabela] === filtro));
  const apagarUm = async (a) => {
    if (!(await confirmar("Apagar este registro da auditoria?", { perigo: true, ok: "Apagar" }))) return;
    await q(sb.from("auditoria").delete().eq("id", a.id)); aviso("Registro apagado."); recarregar();
  };
  const apagarTudo = async (dias) => {
    const ate = dias ? new Date(Date.now() - dias * 86400000).toISOString() : null;
    if (!(await confirmar(dias ? `Apagar todo o histórico com mais de ${dias} dias desta obra?` : "Apagar TODO o histórico de auditoria desta obra? Não dá para desfazer.", { perigo: true, ok: "Apagar" }))) return;
    const n = await rpc("limpar_auditoria", { p_obra: ctx.obra.id, p_ate: ate }); aviso(`${n} registro(s) apagado(s).`); recarregar();
  };

  limpar(el,
    cartao("Auditoria da obra", ctx.gestor ? h("div", { class: "acoes-linha" },
        botao("Apagar mais de 90 dias", () => apagarTudo(90), "fantasma peq"), botao("Apagar tudo", () => apagarTudo(null), "perigo peq")) : null,
      h("p", { class: "dica", style: { marginTop: 0 } }, "Mostra só o que importa: andamento das etapas e tarefas (feitas e pendentes), compras e almoxarifado. Somente o gestor pode apagar."),
      h("div", { class: "chips", style: { marginBottom: ".8rem" } }, GRUPOS.map(([k, t]) =>
        h("button", { type: "button", class: "chip" + (k === filtro ? " ativa" : ""), onclick: () => { filtro = k; recarregar(); } }, t))),
      eventos.length ? h("ul", { class: "linha-tempo auditoria" }, eventos.map(({ a, txt: [t, cor] }) =>
        h("li", null,
          h("div", { class: "aud-topo" }, selo({ etapas: "Etapas", compras: "Compras", almox: "Almoxarifado" }[GRUPO[a.tabela]], cor),
            h("small", null, `${dataHora(a.criado_em)} · ${quem(a.usuario_id)}`),
            ctx.gestor ? h("button", { type: "button", class: "fantasma", "aria-label": "Apagar registro", onclick: () => apagarUm(a) }, icone("lixo", { tam: 14 })) : null),
          h("span", null, t))))
        : h("p", { class: "vazio" }, "Nada registrado ainda.")));
}
