import { sb, q, dataHora } from "../../sb.js";
import { h, limpar, secao, tabela } from "../../ui.js";

const TABELAS = {
  obras: "Obra", obra_membros: "Equipe", convites: "Convite", liberacoes_edicao: "Liberação", etapas: "Etapa",
  tarefas: "Tarefa", movimentacoes: "Estoque", retiradas: "Retirada", emprestimos: "Empréstimo", requisicoes: "Requisição",
  cotacoes: "Cotação", pagamentos: "Pagamento", plugs: "Tomada", tarifas: "Tarifa", diario: "Diário", fotos: "Foto", usuarios: "Conta",
};
const ACOES = { insert: "criou", update: "alterou", delete: "excluiu" };

export async function render(ctx, el) {
  const linhas = await q(sb.from("auditoria").select("*").eq("obra_id", ctx.obra.id).order("criado_em", { ascending: false }).limit(300));
  const nomes = { [ctx.eu.id]: ctx.eu.nome_exibicao };
  for (const m of ctx.membros) nomes[m.usuario_id] = m.usuarios.nome_exibicao;

  limpar(el, secao("Histórico (últimos 300 eventos)",
    h("p", { class: "dica" }, "Registro permanente de quem fez o quê. Não pode ser apagado."),
    tabela([
      { t: "Quando", v: (a) => dataHora(a.criado_em) },
      { t: "Quem", v: (a) => a.usuario_id ? (nomes[a.usuario_id] || "Usuário removido") : "Sistema" },
      { t: "Ação", v: (a) => `${ACOES[a.acao] || a.acao.replaceAll("_", " ")} ${ACOES[a.acao] ? (TABELAS[a.tabela] || a.tabela).toLowerCase() : ""}` },
      { t: "Detalhe", v: (a) => resumo(a) },
      { t: "IP", v: (a) => a.ip || "" },
    ], linhas)));
}

function resumo(a) {
  const d = a.depois || a.antes || {};
  if (a.acao === "update" && a.antes && a.depois) {
    const mud = Object.keys(a.depois).filter((k) => !["atualizado_em"].includes(k) && JSON.stringify(a.depois[k]) !== JSON.stringify(a.antes[k]));
    return mud.slice(0, 4).map((k) => `${k}: ${fmt(a.antes[k])} → ${fmt(a.depois[k])}`).join("; ");
  }
  return d.nome || d.titulo || d.referencia || d.motivo || d.texto?.slice(0, 60) || d.status || "";
}
const fmt = (v) => (v === null || v === undefined ? "—" : typeof v === "object" ? JSON.stringify(v) : String(v).slice(0, 40));
