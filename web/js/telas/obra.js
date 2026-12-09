import { sb, q, rpc, dataHora, urlsAssinadas } from "../sb.js";
import { h, limpar, carregando, selo } from "../ui.js";
import { icone } from "../icones.js";
import { estado } from "../app.js";
import { STATUS_OBRA } from "./inicio.js";
import { ESPECIALIDADES } from "../constantes.js";
import { lateralObra, definirTitulo, barraObra, definirFab } from "../layout.js";

const MODULOS = {
  painel:       { t: "Visão geral",       i: "painel",       m: () => import("./modulos/painel.js") },
  cronograma:   { t: "Etapas e tarefas",  i: "cronograma",   m: () => import("./modulos/cronograma.js") },
  compras:      { t: "Compras",           i: "compras",      m: () => import("./modulos/compras.js") },
  almoxarifado: { t: "Almoxarifado",      i: "almoxarifado", m: () => import("./modulos/almoxarifado.js") },
  equipe:       { t: "Equipe",            i: "equipe",       m: () => import("./modulos/equipe.js"),       gestor: true },
  ferramentas:  { t: "Ferramentas",       i: "ferramentas",  m: () => import("./modulos/ferramentas.js") },
  diario:       { t: "Diário e fotos",    i: "diario",       m: () => import("./modulos/diario.js") },
  projeto:      { t: "Planta e projeto",  i: "planta",       m: () => import("./modulos/projeto.js") },
  financeiro:   { t: "Financeiro",        i: "financeiro",   m: () => import("./modulos/financeiro.js") },
  fornecedores: { t: "Fornecedores",      i: "caminhao",     m: () => import("./modulos/fornecedores.js"), gestor: true },
  auditoria:    { t: "Auditoria",         i: "auditoria",    m: () => import("./modulos/auditoria.js"),    gestor: true },
  ajustes:      { t: "Dados da obra",     i: "ajustes",      m: () => import("./modulos/ajustes.js"),      gestor: true },
  kit:          { t: "Ferramentas do app", i: "calculadora", m: () => import("./kit.js") },
};

// ---- tempo real: quando alguém muda algo nesta obra, a tela atual se atualiza ----
let canal = null, canalObra = null, renderAtual = null, timer = null;
const TABELAS_AO_VIVO = ["plugs", "retiradas", "requisicoes", "recebimentos", "emprestimos", "diario", "tarefas", "etapas", "estoque_saldos", "obra_membros"];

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
  const [obra, permsBase, etapas, membros] = await Promise.all([
    q(sb.from("obras").select("*").eq("id", obraId).single()),
    rpc("minhas_permissoes", { p_obra: obraId }),
    q(sb.from("etapas").select("*").eq("obra_id", obraId).order("numero")),
    q(sb.from("obra_membros").select("*, usuarios(id, usuario, nome_exibicao, codigo)").eq("obra_id", obraId).order("entrou_em")),
  ]);
  const perms = { ...permsBase };
  if (!perms.gestor && !perms.membro) throw new Error("Você não tem acesso a esta obra.");
  // Gestor no modo profissional: a obra dele abre com a tela e os botões de profissional
  const comoProfissional = perms.gestor && estado.eu.perfil === "gestor" && estado.eu.modo === "profissional";
  if (comoProfissional) {
    perms.gestor = false; perms.financeiro = false; perms.membro = true;
    perms.funcao = perms.funcao || "Gestor trabalhando como profissional";
    if (!perms.especialidades?.length) perms.especialidades = ESPECIALIDADES.map(([k]) => k);
  }

  // Etapas principais e subetapas, em ordem (1, 1.1, 1.2, 2, ...)
  const raizes = etapas.filter((e) => !e.parent_id).sort((a, b) => a.numero - b.numero);
  const codigo = (e) => { const p = etapas.find((x) => x.id === e.parent_id); return p ? `${p.numero}.${e.numero}` : `${e.numero}`; };
  const ordenadas = raizes.flatMap((r) => [r, ...etapas.filter((e) => e.parent_id === r.id).sort((a, b) => a.numero - b.numero)]);
  const capaUrl = (await urlsAssinadas("fotos", [obra.foto_capa]))[obra.foto_capa] || null;

  const ctx = {
    obra, perms, etapas, raizes, codigo, capaUrl, eu: estado.eu,
    gestor: perms.gestor,
    financeiro: !!perms.financeiro,
    membrosAtivos: membros.filter((m) => m.status === "ativo"),
    profissionais: membros.filter((m) => m.status === "ativo" && (m.papel || "profissional") === "profissional"),
    membros,
    pode: (modulo) => !!perms.editar?.[modulo],
    nomeEtapa: (id) => { const e = etapas.find((x) => x.id === id); return e ? `${codigo(e)} ${e.nome}` : "—"; },
    opcoesEtapas: () => ordenadas.map((e) => [e.id, `${e.parent_id ? "\u00a0\u00a0\u00a0" : ""}${codigo(e)} ${e.nome}`]),
    nomePessoa: (id) => id === obra.gestor_id && id === estado.eu.id ? estado.eu.nome_exibicao
      : membros.find((m) => m.usuario_id === id)?.usuarios?.nome_exibicao || (id ? "Gestor" : null),
    recarregar: () => telaObra(app, obraId, aba),
    fab: (acao) => definirFab(acao),
  };

  const abas = Object.entries(MODULOS).filter(([, d]) => !d.gestor || ctx.gestor);
  if (!MODULOS[aba] || (MODULOS[aba].gestor && !ctx.gestor)) aba = "painel";

  const [st, cor] = STATUS_OBRA[obra.status];
  const conteudo = h("div", { class: "modulo" }, carregando());
  const liberacoes = obra.status === "finalizada"
    ? await q(sb.from("liberacoes_edicao").select("*").eq("obra_id", obraId).is("revogada_em", null).gt("fim", new Date().toISOString()))
    : [];
  const minhas = liberacoes.filter((l) => !l.usuario_id || l.usuario_id === estado.eu.id);

  const progresso = raizes.length ? Math.round(raizes.reduce((t, e) => t + e.percentual, 0) / raizes.length) : 0;
  lateralObra({ obra, capaUrl, abas, ativa: aba });
  barraObra(obraId, abas, aba);
  definirTitulo(matchMedia("(min-width: 960px)").matches && !document.documentElement.classList.contains("celular")
    ? `${obra.nome} · ${MODULOS[aba].t}` : obra.nome);

  const heroi = aba === "painel"
    ? h("section", { class: "obra-heroi" + (capaUrl ? "" : " sem-capa") },
        h("div", { class: "capa", style: capaUrl ? { backgroundImage: `url("${capaUrl}")` } : null },
          capaUrl ? null : h("div", { style: { textAlign: "center" } }, icone("obras", { tam: 48 }),
            ctx.gestor ? h("div", null, h("a", { href: `#/obra/${obraId}/ajustes`, style: { color: "#c9d6e6" } }, "Adicionar foto da obra")) : null)),
        h("div", { class: "info" },
          h("div", { class: "linha" }, h("h1", null, obra.nome), selo(st, cor)),
          h("div", { class: "meta" },
            obra.endereco || obra.cidade ? h("span", null, icone("local", { tam: 16 }), [obra.endereco, obra.cidade].filter(Boolean).join(" · ")) : null,
            obra.proprietario ? h("span", null, icone("usuario", { tam: 16 }), obra.proprietario) : null,
            obra.telefone ? h("a", { href: `tel:${obra.telefone.replace(/\D/g, "")}`, style: { display: "inline-flex", gap: ".3rem", alignItems: "center" } }, icone("telefone", { tam: 16 }), obra.telefone) : null,
            obra.area_m2 ? h("span", null, `${String(obra.area_m2).replace(".", ",")} m²`) : null,
            !ctx.gestor && perms.funcao ? h("span", null, icone("ferramentas", { tam: 16 }), `Sua função: ${perms.funcao}`) : null),
          h("div", { class: "progresso-grande" }, h("strong", null, `${progresso}%`),
            h("div", { class: "barra" }, h("div", { style: { width: `${progresso}%` } })), h("small", null, "concluído"))))
    : h("div", { class: "titulo-modulo" },
        h("span", { class: "tm-ico" }, icone(MODULOS[aba].i, { tam: 22 })),
        h("div", null, h("small", null, obra.nome), h("h1", null, MODULOS[aba].t)),
        selo(st, cor));

  const faixaModo = comoProfissional ? h("div", { class: "aviso-compra" }, icone("ferramentas"),
    h("span", null, "Você está vendo esta obra como profissional (com os mesmos botões da equipe). Para administrar, ",
      h("button", { type: "button", class: "fantasma peq", onclick: async (e) => {
        e.currentTarget.disabled = true;
        await rpc("definir_modo", { p_modo: "gestor" }); estado.eu.modo = "gestor"; telaObra(app, obraId, aba);
      } }, "volte para o modo Gestor"), ".")) : null;
  limpar(app,
    heroi,
    faixaModo,
    obra.status === "finalizada"
      ? h("div", { class: "faixa-finalizada" }, icone("alerta"),
          h("div", null, h("strong", null, "Obra finalizada — somente leitura."),
            minhas.length
              ? h("span", null, " Edição liberada em: ", minhas.map((l) => `${l.modulos.join(", ")} até ${dataHora(l.fim)}`).join("; "))
              : h("span", null, ctx.gestor ? " Em Dados da obra você libera edição ou reabre." : " Só o gestor pode liberar alterações.")))
      : null,
    conteudo);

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
