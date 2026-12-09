import { sb, q, rpc, data, moeda, hoje } from "../../sb.js";
import { h, limpar, barra, selo, modal, formulario, aviso, botao, confirmar, iniciais } from "../../ui.js";
import { icone } from "../../icones.js";
import { ESPECIALIDADES, nomeEsp } from "../../constantes.js";
import { imprimirOS } from "./os.js";
import { carregarMidias, blocoMidias, adicionarMidia } from "../midias.js";

const ST = { pendente: ["Pendente", "cinza"], em_andamento: ["Em andamento", "azul"], concluida: ["Concluída", "verde"] };
const abertas = new Set();
let soMinhas = true;

export async function render(ctx, el) {
  const [etapas, tarefas, empreitadas, apont, midias] = await Promise.all([
    q(sb.from("etapas").select("*").eq("obra_id", ctx.obra.id).order("numero")),
    q(sb.from("tarefas").select("*").eq("obra_id", ctx.obra.id).order("criado_em")),
    ctx.financeiro ? q(sb.from("empreitadas").select("*").eq("obra_id", ctx.obra.id).neq("status", "cancelada")) : Promise.resolve([]),
    q(sb.from("apontamentos").select("*, usuarios(nome_exibicao)").eq("obra_id", ctx.obra.id).order("criado_em", { ascending: false }).limit(300)),
    carregarMidias(ctx.obra.id),
  ]);
  const midiasEtapa = (id) => midias.filter((m) => m.etapa_id === id && !m.tarefa_id);
  const midiasTarefa = (id) => midias.filter((m) => m.tarefa_id === id);
  const recarregar = () => render(ctx, el);
  const raizes = etapas.filter((e) => !e.parent_id);
  const subs = (id) => etapas.filter((e) => e.parent_id === id);
  const g = ctx.gestor && ctx.pode("cronograma");
  const minhas = ctx.perms.especialidades || [];
  const espDe = (t) => { const e = etapas.find((x) => x.id === t.etapa_id); const p = e && etapas.find((x) => x.id === e.parent_id); return t.especialidade || e?.especialidade || p?.especialidade || null; };
  const possoTrabalhar = (t) => ctx.pode("cronograma") && (ctx.gestor || t.responsavel_id === ctx.eu.id || !espDe(t) || minhas.includes(espDe(t)));
  const filtra = (ts) => (!ctx.gestor && soMinhas) ? ts.filter(possoTrabalhar) : ts;
  const tarefasDe = (id) => filtra(tarefas.filter((t) => t.etapa_id === id));
  const ultimoApont = (t) => apont.find((a) => a.tarefa_id === t.id);
  if (!abertas.size && raizes[0]) abertas.add(raizes.find((e) => e.percentual < 100)?.id || raizes[0].id);

  const pessoa = (id) => id ? h("span", { class: "pessoa" }, h("span", { class: "mini" }, iniciais(ctx.nomePessoa(id))), ctx.nomePessoa(id)) : null;
  const espSelo = (k) => k ? selo(nomeEsp(k), "azul") : null;

  const itemTarefa = (t) => {
    const pode = possoTrabalhar(t);
    const ua = ultimoApont(t);
    return h("li", { class: "tarefa" },
      h("div", { class: "check-tarefa" + (t.status === "concluida" ? " feita" : "") },
        h("span", { class: "caixa", style: { background: t.status === "concluida" ? "var(--verde)" : "#fff" } }, t.status === "concluida" ? icone("check", { tam: 14 }) : null),
        h("div", null, h("span", null, t.titulo), h("br"),
          h("small", null, [ctx.nomePessoa(t.responsavel_id), t.previsto_fim ? `prazo ${data(t.previsto_fim)}` : null].filter(Boolean).join(" · ")),
          h("div", { class: "mini-barra" }, barra(t.percentual), h("small", null, `${t.percentual}%`)),
          midiasTarefa(t.id).length ? blocoMidias({ ...ctx, gestor: false }, midiasTarefa(t.id), { titulo: "Modelo / referência" }) : null,
          ua ? h("small", { class: "ultimo-apont" }, `Último registro: ${ua.usuarios?.nome_exibicao} · ${data(ua.data)} · ${ua.situacao === "concluida" ? "concluiu" : `parou em ${ua.percentual}%`}${ua.observacao ? " · " + ua.observacao : ""}`) : null)),
      h("div", { class: "acoes-linha" },
        espSelo(t.especialidade), selo(...ST[t.status]),
        pode && t.status !== "concluida" ? botao("Registrar trabalho", () => apontar(ctx, t, recarregar), "ouro peq") : null,
        h("button", { class: "fantasma", type: "button", onclick: () => imprimirOS(ctx, t, etapas), "aria-label": "Imprimir O.S.", title: "Imprimir O.S." }, icone("nota", { tam: 16 })),
        g ? h("button", { class: "fantasma", type: "button", onclick: () => adicionarMidia(ctx, { tarefa_id: t.id }, "referencia", recarregar), "aria-label": "Imagem ou link de referência", title: "Imagem ou link de referência" }, icone("camera", { tam: 16 })) : null,
        g ? h("button", { class: "fantasma", type: "button", onclick: () => editarTarefa(ctx, t.etapa_id, t, recarregar, etapas), "aria-label": "Editar tarefa" }, icone("editar", { tam: 16 })) : null));
  };
  const listaTarefas = (id) => { const ts = tarefasDe(id); return ts.length ? h("ul", { class: "tarefas" }, ts.map(itemTarefa)) : null; };

  const blocoEmpreitada = (e) => {
    if (!ctx.financeiro) return null;
    const es = empreitadas.filter((x) => x.etapa_id === e.id);
    return h("div", { class: "empreitada" },
      es.map((x) => h("div", { class: "linha" },
        h("span", null, icone("financeiro", { tam: 16 }), ` Empreitada: ${ctx.nomePessoa(x.profissional_id)} · ${moeda(x.valor)}`, x.descricao ? ` · ${x.descricao}` : ""),
        h("span", { class: "acoes-linha" }, selo({ proposta: "Aguardando aceite", aberta: "Em aberto", concluida: "Concluída", paga: "Paga", recusada: "Recusada" }[x.status] || x.status, x.status === "paga" ? "verde" : x.status === "recusada" ? "vermelho" : x.status === "proposta" ? "azul" : "amarelo"),
          botao("Editar", () => editarEmpreitada(ctx, e, x, recarregar), "fantasma peq")))),
      botao("+ Empreitada nesta " + (e.parent_id ? "subetapa" : "etapa"), () => editarEmpreitada(ctx, e, null, recarregar), "fantasma peq"));
  };

  const blocoSub = (pai, s) => {
    const ts = tarefasDe(s.id);
    if (!ctx.gestor && soMinhas && !ts.length && s.responsavel_id !== ctx.eu.id) return null;
    return h("div", { class: "subetapa" },
      h("div", { class: "cab" },
        h("div", null, h("strong", null, `${pai.numero}.${s.numero} ${s.nome}`), " ", espSelo(s.especialidade), h("br"),
          pessoa(s.responsavel_id), h("small", null, s.previsto_inicio ? ` ${data(s.previsto_inicio)} a ${data(s.previsto_fim)}` : "")),
        h("div", { class: "acoes-linha" }, h("strong", null, `${s.percentual}%`),
          g ? h("button", { class: "fantasma", type: "button", onclick: () => editarEtapa(ctx, s, etapas, tarefas, recarregar), "aria-label": "Editar subetapa" }, icone("editar", { tam: 16 })) : null)),
      barra(s.percentual),
      blocoMidias(ctx, midiasEtapa(s.id), { alvo: { etapa_id: s.id }, depois: recarregar }),
      listaTarefas(s.id),
      blocoEmpreitada(s),
      g ? h("button", { class: "fantasma", type: "button", onclick: () => editarTarefa(ctx, s.id, null, recarregar, etapas) }, icone("mais", { tam: 16 }), "Tarefa") : null);
  };

  if (g) ctx.fab({ texto: "Etapa", icone: "mais", fn: () => editarEtapa(ctx, { obra_id: ctx.obra.id }, etapas, tarefas, recarregar) });

  limpar(el,
    h("div", { class: "titulo-linha" },
      h("div", null, h("h2", { style: { margin: 0 } }, "Etapas, subetapas e tarefas"),
        h("small", null, ctx.gestor ? "O andamento sobe sozinho com os registros de trabalho: tarefa → subetapa → etapa."
          : `Você pode trabalhar em qualquer etapa das suas especialidades: ${minhas.map(nomeEsp).join(", ") || "—"}.`)),
      g ? h("button", { class: "ouro", onclick: () => editarEtapa(ctx, { obra_id: ctx.obra.id }, etapas, tarefas, recarregar) }, icone("mais"), "Nova etapa") : null),
    !ctx.gestor ? h("div", { class: "chips", style: { marginBottom: "1rem" } },
      h("button", { type: "button", class: "chip" + (soMinhas ? " ativa" : ""), onclick: () => { soMinhas = true; recarregar(); } }, "Minhas especialidades"),
      h("button", { type: "button", class: "chip" + (!soMinhas ? " ativa" : ""), onclick: () => { soMinhas = false; recarregar(); } }, "Todas as etapas")) : null,
    raizes.map((e) => {
      const aberta = abertas.has(e.id);
      const filhos = subs(e.id);
      const nTarefas = tarefas.filter((t) => t.etapa_id === e.id || filhos.some((s) => s.id === t.etapa_id)).length;
      return h("div", { class: "etapa" },
        h("div", { class: "etapa-cab", role: "button", tabindex: "0", onclick: () => { aberta ? abertas.delete(e.id) : abertas.add(e.id); recarregar(); } },
          h("div", { class: "etapa-num" }, e.numero),
          h("div", null,
            h("h3", null, e.nome, " ", espSelo(e.especialidade)),
            h("div", { class: "meta" }, pessoa(e.responsavel_id),
              e.previsto_inicio ? h("span", null, `Previsto ${data(e.previsto_inicio)} a ${data(e.previsto_fim)}`) : null,
              h("span", null, `${filhos.length} subetapa(s) · ${nTarefas} tarefa(s)`)),
            barra(e.percentual)),
          h("div", { class: "pct" }, `${e.percentual}%`)),
        aberta ? h("div", { class: "etapa-corpo" },
          e.descricao ? h("p", { class: "dica", style: { marginTop: 0 } }, e.descricao) : null,
          g ? h("div", { class: "acoes-linha" },
            botao("Editar etapa", () => editarEtapa(ctx, e, etapas, tarefas, recarregar), "sec peq"),
            botao("+ Subetapa", () => editarEtapa(ctx, { obra_id: ctx.obra.id, parent_id: e.id, especialidade: e.especialidade }, etapas, tarefas, recarregar), "sec peq"),
            botao("+ Tarefa na etapa", () => editarTarefa(ctx, e.id, null, recarregar, etapas), "sec peq")) : null,
          blocoMidias(ctx, midiasEtapa(e.id), { alvo: { etapa_id: e.id }, depois: recarregar }),
          listaTarefas(e.id),
          blocoEmpreitada(e),
          filhos.map((s) => blocoSub(e, s)),
          !filhos.length && !nTarefas ? h("p", { class: "dica" }, g ? "Crie subetapas (ex.: 2.1 Fundação) e tarefas. A equipe registra o trabalho do dia em cada tarefa." : "Nenhuma tarefa ainda.") : null) : null);
    }),
    apont.length ? h("section", { class: "cartao" }, h("h2", null, "Últimos registros de trabalho"),
      h("ul", { class: "linha-tempo" }, apont.slice(0, 12).map((a) => {
        const t = tarefas.find((x) => x.id === a.tarefa_id);
        return h("li", null, h("strong", null, a.usuarios?.nome_exibicao), ` ${a.situacao === "concluida" ? "concluiu" : `avançou até ${a.percentual}% em`} `,
          h("em", null, t?.titulo || "tarefa"), h("br"), h("small", null, `${data(a.data)} · ${ctx.nomeEtapa(t?.etapa_id)}${a.observacao ? " · " + a.observacao : ""}`));
      }))) : null);
}

/** Registro do trabalho do dia numa tarefa: concluída ou feita em parte */
export function apontar(ctx, t, recarregar, extra = {}) {
  let pct = Math.max(t.percentual, 5);
  const valor = h("strong", { class: "pct-grande" }, `${pct}%`);
  const faixa = h("input", { type: "range", min: 5, max: 95, step: 5, value: Math.min(pct, 95), oninput: (e) => { pct = Number(e.target.value); valor.textContent = `${pct}%`; } });
  const obs = h("textarea", { rows: 2, placeholder: "O que foi feito / o que falta (ex.: falta rebocar a parede da cozinha)" });
  const dia = h("input", { type: "date", value: extra.data || hoje(), max: hoje() });
  modal(`Registrar trabalho: ${t.titulo}`, (fechar) => {
    const salvar = async (final) => {
      try {
        await rpc("apontar", { p_tarefa: t.id, p_percentual: final, p_obs: obs.value || null, p_data: dia.value || null, p_diario: extra.diario || null });
        fechar(); aviso(final >= 100 ? "Tarefa concluída! O andamento da etapa foi atualizado." : "Registrado. A tarefa continua em andamento."); recarregar?.();
      } catch (e) { aviso(e.message, "erro"); }
    };
    const parcial = h("div", { class: "pilha", hidden: true },
      h("label", null, "Até quanto ficou pronto?"), h("div", { class: "linha" }, faixa, valor),
      h("button", { type: "button", class: "ouro", onclick: () => salvar(Math.min(pct, 95)) }, "Salvar andamento"));
    return h("div", { class: "pilha" },
      h("p", { class: "dica", style: { margin: 0 } }, `${ctx.nomeEtapa(t.etapa_id)} · hoje está em ${t.percentual}%`),
      h("div", { class: "botoes-grandes" },
        h("button", { type: "button", class: "verde", onclick: () => salvar(100) }, icone("check"), "Terminei a tarefa"),
        h("button", { type: "button", class: "sec", onclick: () => { parcial.hidden = false; } }, "Fiz uma parte (continuo outro dia)")),
      parcial,
      h("div", { class: "form" },
        h("div", { class: "campo" }, h("label", null, "Dia do trabalho"), dia),
        h("div", { class: "campo largo" }, h("label", null, "Observação"), obs)));
  });
}

function opcoesPessoas(ctx) {
  return [["", "— ninguém —"], [ctx.obra.gestor_id, `${ctx.gestor ? ctx.eu.nome_exibicao : "Gestor"} (gestor)`],
    ...ctx.profissionais.map((m) => [m.usuario_id, `${m.usuarios.nome_exibicao} (${(m.especialidades || []).map(nomeEsp).join(", ") || m.funcao})`])];
}
const OPC_ESP = [["", "Qualquer especialidade"], ...ESPECIALIDADES];

// nomes e lista de etapas sempre a partir da lista atual (inclui subetapas recém-criadas)
const codigoEtapa = (etapas, e) => { const p = etapas.find((x) => x.id === e.parent_id); return p ? `${p.numero}.${e.numero}` : `${e.numero}`; };
const nomeDe = (etapas, id) => { const e = etapas.find((x) => x.id === id); return e ? `${codigoEtapa(etapas, e)} ${e.nome}` : "—"; };
const opcoesDe = (etapas) => etapas.filter((e) => !e.parent_id).sort((a, b) => a.numero - b.numero)
  .flatMap((r) => [r, ...etapas.filter((e) => e.parent_id === r.id).sort((a, b) => a.numero - b.numero)])
  .map((e) => [e.id, `${e.parent_id ? "\u00a0\u00a0\u00a0" : ""}${codigoEtapa(etapas, e)} ${e.nome}`]);

function editarEtapa(ctx, e, etapas, tarefas, recarregar) {
  const nova = !e.id, sub = !!e.parent_id;
  const calculada = !nova && (tarefas.some((t) => t.etapa_id === e.id) || etapas.some((x) => x.parent_id === e.id));
  const campos = [
    { nome: "nome", rotulo: sub ? "Nome da subetapa" : "Nome da etapa", obrigatorio: true, valor: e.nome, placeholder: sub ? "Ex.: Instalação elétrica do térreo" : "Ex.: Estrutura" },
    { nome: "especialidade", rotulo: "Especialidade", tipo: "select", valor: e.especialidade || "", opcoes: OPC_ESP, dica: "Só quem tem essa especialidade registra trabalho aqui." },
    { nome: "responsavel_id", rotulo: "Responsável", tipo: "select", valor: e.responsavel_id, opcoes: opcoesPessoas(ctx) },
    { nome: "previsto_inicio", rotulo: "Início previsto", tipo: "date", valor: e.previsto_inicio },
    { nome: "previsto_fim", rotulo: "Fim previsto", tipo: "date", valor: e.previsto_fim },
    { nome: "real_inicio", rotulo: "Início real", tipo: "date", valor: e.real_inicio },
    { nome: "real_fim", rotulo: "Fim real", tipo: "date", valor: e.real_fim },
    calculada ? null : { nome: "percentual", rotulo: "Percentual concluído", tipo: "number", min: 0, max: 100, valor: e.percentual ?? 0 },
    { nome: "descricao", rotulo: "Descrição", tipo: "textarea", linhas: 2, valor: e.descricao },
  ].filter(Boolean);
  modal(nova ? (sub ? "Nova subetapa" : "Nova etapa") : (sub ? "Editar subetapa" : "Editar etapa"), (fechar) => [
    nova && sub ? h("div", { class: "aviso-compra" }, icone("cronograma"), h("span", null, "Vai ficar dentro de ", h("strong", null, nomeDe(etapas, e.parent_id)), ".")) : null,
    calculada ? h("p", { class: "dica" }, "O percentual vem das tarefas e subetapas.") : null,
    formulario(campos, async (v) => {
      if ("percentual" in v) v.percentual = Math.max(0, Math.min(100, Math.round(v.percentual ?? 0)));
      for (const k of ["responsavel_id", "especialidade"]) if (!v[k]) v[k] = null;
      if (nova) await q(sb.from("etapas").insert({ ...v, obra_id: e.obra_id, parent_id: e.parent_id || null }));
      else await q(sb.from("etapas").update(v).eq("id", e.id));
      fechar(); aviso(nova ? (sub ? `Subetapa criada em ${nomeDe(etapas, e.parent_id)}.` : "Etapa criada.") : "Salvo.");
      ctx.recarregar(); // recarrega a obra inteira: a nova subetapa aparece em todas as listas
    }, { botao: nova ? "Criar" : "Salvar" }),
    !nova ? botao(sub ? "Excluir subetapa" : "Excluir etapa", async () => {
      if (!(await confirmar(`Excluir "${e.nome}" com tudo dentro?`, { perigo: true, ok: "Excluir" }))) return;
      await q(sb.from("etapas").delete().eq("id", e.id)); fechar(); ctx.recarregar();
    }, "perigo peq") : null,
  ], { largo: true });
}

function editarTarefa(ctx, etapaId, t, recarregar, etapas) {
  const campos = [
    { nome: "titulo", rotulo: "Tarefa", obrigatorio: true, valor: t?.titulo, placeholder: "Ex.: Armar ferragem das sapatas" },
    // nova tarefa: fica onde foi clicado (etapa ou subetapa), sem precisar escolher
    t ? { nome: "etapa_id", rotulo: "Mover para etapa / subetapa", tipo: "select", valor: t.etapa_id, opcoes: opcoesDe(etapas) } : null,
    { nome: "especialidade", rotulo: "Especialidade", tipo: "select", valor: t?.especialidade || "", opcoes: [["", "A mesma da etapa"], ...ESPECIALIDADES] },
    { nome: "responsavel_id", rotulo: "Designar para", tipo: "select", valor: t?.responsavel_id, opcoes: opcoesPessoas(ctx) },
    { nome: "previsto_fim", rotulo: "Prazo", tipo: "date", valor: t?.previsto_fim },
    { nome: "descricao", rotulo: "Descrição (sai na O.S.)", tipo: "textarea", linhas: 3, valor: t?.descricao },
  ].filter(Boolean);
  const alvo = etapas.find((x) => x.id === etapaId);
  modal(t ? "Editar tarefa" : `Nova tarefa · ${nomeDe(etapas, etapaId)}`, (fechar) => [
    !t ? h("div", { class: "aviso-compra" }, icone("cronograma"), h("span", null, `Vai ficar ${alvo?.parent_id ? "na subetapa" : "na etapa"} `, h("strong", null, nomeDe(etapas, etapaId)), ".")) : null,
    formulario(campos, async (v) => {
      for (const k of ["responsavel_id", "especialidade"]) if (!v[k]) v[k] = null;
      if (t) await q(sb.from("tarefas").update(v).eq("id", t.id));
      else await q(sb.from("tarefas").insert({ ...v, obra_id: ctx.obra.id, etapa_id: etapaId }));
      fechar(); aviso(t ? "Tarefa salva." : `Tarefa criada em ${nomeDe(etapas, etapaId)}.`); recarregar();
    }),
    t ? botao("Excluir tarefa", async () => {
      if (!(await confirmar("Excluir esta tarefa?", { perigo: true, ok: "Excluir" }))) return;
      await q(sb.from("tarefas").delete().eq("id", t.id)); fechar(); recarregar();
    }, "perigo peq") : null,
  ], { largo: true });
}

function editarEmpreitada(ctx, etapa, x, recarregar) {
  modal(x ? "Editar empreitada" : `Empreitada: ${etapa.nome}`, (fechar) => [
    h("p", { class: "dica" }, "Os dias nesta etapa não contam diária para este profissional. Autônomo recebe como proposta e precisa aceitar; ele vê só os valores dele."),
    formulario([
      { nome: "profissional_id", rotulo: "Profissional", tipo: "select", obrigatorio: true, valor: x?.profissional_id,
        opcoes: [["", "Escolha…"], ...ctx.profissionais.map((m) => [m.usuario_id, m.usuarios.nome_exibicao])] },
      { nome: "valor", rotulo: "Valor combinado (R$)", tipo: "number", passo: "0.01", min: 0.01, obrigatorio: true, valor: x?.valor },
      { nome: "descricao", rotulo: "O que está incluído", valor: x?.descricao },
      x ? { nome: "status", rotulo: "Situação", tipo: "select", valor: x.status, opcoes: [["aberta", "Em aberto"], ["concluida", "Concluída"], ["paga", "Paga"], ["cancelada", "Cancelada"]] } : null,
    ].filter(Boolean), async (v) => {
      if (x) await q(sb.from("empreitadas").update(v).eq("id", x.id));
      else await q(sb.from("empreitadas").insert({ ...v, obra_id: ctx.obra.id, etapa_id: etapa.id }));
      fechar(); aviso("Empreitada salva."); recarregar();
    }),
  ]);
}
