import { sb, q, rpc, dataHora } from "../sb.js";
import { h, limpar, carregando, selo } from "../ui.js";
import { estado } from "../app.js";
import { STATUS_OBRA } from "./inicio.js";

const MODULOS = {
  painel:       { t: "Painel",        m: () => import("./modulos/painel.js") },
  cronograma:   { t: "Cronograma",    m: () => import("./modulos/cronograma.js") },
  equipe:       { t: "Equipe",        m: () => import("./modulos/equipe.js"),       gestor: true },
  almoxarifado: { t: "Almoxarifado",  m: () => import("./modulos/almoxarifado.js") },
  compras:      { t: "Compras",       m: () => import("./modulos/compras.js") },
  ferramentas:  { t: "Ferramentas",   m: () => import("./modulos/ferramentas.js") },
  diario:       { t: "Diário",        m: () => import("./modulos/diario.js") },
  financeiro:   { t: "Financeiro",    m: () => import("./modulos/financeiro.js") },
  auditoria:    { t: "Auditoria",     m: () => import("./modulos/auditoria.js"),    gestor: true },
  ajustes:      { t: "Ajustes",       m: () => import("./modulos/ajustes.js"),      gestor: true },
};

// ---- tempo real: quando alguém muda algo nesta obra, a tela atual se atualiza ----
let canal = null, canalObra = null, renderAtual = null, timer = null;
const TABELAS_AO_VIVO = ["plugs", "retiradas", "requisicoes", "emprestimos", "diario", "tarefas", "etapas", "estoque_saldos", "obra_membros"];

export function sairDaObra() {
  if (canal) { sb.removeChannel(canal); canal = null; canalObra = null; }
  renderAtual = null;
}

function assinarObra(obraId, aoMudar) {
  if (canalObra === obraId && canal) return;
  if (canal) sb.removeChannel(canal);
  canalObra = obraId;
  canal = sb.channel("obra-" + obraId);
  for (const t of TABELAS_AO_VIVO) {
    canal.on("postgres_changes", { event: "*", schema: "public", table: t, filter: `obra_id=eq.${obraId}` }, aoMudar);
  }
  canal.on("postgres_changes", { event: "UPDATE", schema: "public", table: "obras", filter: `id=eq.${obraId}` }, () => aoMudar({ obra: true }));
  canal.subscribe();
}

function agendarAtualizacao(motivo) {
  clearTimeout(timer);
  timer = setTimeout(() => {
    // não atrapalha quem está digitando numa janela aberta
    if (document.querySelector(".modal-fundo") || document.activeElement?.matches?.("input, textarea, select")) {
      return agendarAtualizacao(motivo);
    }
    renderAtual?.(motivo);
  }, 1200);
}

export async function telaObra(app, obraId, aba) {
  limpar(app, carregando());
  const [obra, perms, etapas, membros] = await Promise.all([
    q(sb.from("obras").select("*").eq("id", obraId).single()),
    rpc("minhas_permissoes", { p_obra: obraId }),
    q(sb.from("etapas").select("*").eq("obra_id", obraId).order("numero")),
    q(sb.from("obra_membros").select("*, usuarios(id, usuario, nome_exibicao)").eq("obra_id", obraId).order("entrou_em")),
  ]);
  if (!perms.gestor && !perms.membro) throw new Error("Você não tem acesso a esta obra.");

  const ctx = {
    obra, perms, etapas, eu: estado.eu,
    gestor: perms.gestor,
    membrosAtivos: membros.filter((m) => m.status === "ativo"),
    membros,
    pode: (modulo) => !!perms.editar?.[modulo],
    nomeEtapa: (id) => { const e = etapas.find((x) => x.id === id); return e ? `${e.numero}. ${e.nome}` : "—"; },
    opcoesEtapas: () => etapas.map((e) => [e.id, `${e.numero}. ${e.nome}`]),
    recarregar: () => telaObra(app, obraId, aba),
  };

  const abas = Object.entries(MODULOS).filter(([, d]) => !d.gestor || ctx.gestor);
  if (!MODULOS[aba] || (MODULOS[aba].gestor && !ctx.gestor)) aba = "painel";

  const [st, cor] = STATUS_OBRA[obra.status];
  const conteudo = h("div", { class: "modulo" }, carregando());
  const liberacoes = obra.status === "finalizada"
    ? await q(sb.from("liberacoes_edicao").select("*").eq("obra_id", obraId).is("revogada_em", null).gt("fim", new Date().toISOString()))
    : [];
  const minhas = liberacoes.filter((l) => !l.usuario_id || l.usuario_id === estado.eu.id);

  limpar(app,
    h("div", { class: "obra-topo" },
      h("a", { href: "#/inicio", class: "voltar" }, "← Obras"),
      h("div", { class: "linha" }, h("h1", null, obra.nome), selo(st, cor)),
      obra.endereco ? h("small", null, obra.endereco) : null,
      !ctx.gestor && perms.funcao ? h("small", null, ` · Sua função: ${perms.funcao}`) : null),
    obra.status === "finalizada"
      ? h("div", { class: "faixa-finalizada" },
          h("strong", null, "Obra finalizada — somente leitura."),
          minhas.length
            ? h("span", null, " Edição liberada em: ", minhas.map((l) => `${l.modulos.join(", ")} até ${dataHora(l.fim)}`).join("; "))
            : h("span", null, ctx.gestor ? " Use Ajustes para liberar edição ou reabrir." : " Só o gestor pode liberar alterações."))
      : null,
    h("nav", { class: "abas-obra" }, abas.map(([k, d]) =>
      h("a", { href: `#/obra/${obraId}/${k}`, class: k === aba ? "ativa" : "" }, d.t))),
    conteudo);

  document.querySelector(".abas-obra .ativa")?.scrollIntoView({ inline: "center", block: "nearest" });
  const mod = await MODULOS[aba].m();
  await mod.render(ctx, conteudo);

  renderAtual = (motivo) => {
    if (motivo?.obra) return telaObra(app, obraId, aba);         // status da obra mudou: recarrega tudo
    if (location.hash.startsWith(`#/obra/${obraId}/${aba}`)) {
      const y = window.scrollY;
      mod.render(ctx, conteudo).then(() => window.scrollTo(0, y)).catch(() => {});
      conteudo.classList.add("atualizou");
      setTimeout(() => conteudo.classList.remove("atualizou"), 900);
    }
  };
  assinarObra(obraId, agendarAtualizacao);
}
