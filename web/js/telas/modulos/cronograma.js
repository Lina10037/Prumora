import { sb, q, data } from "../../sb.js";
import { h, limpar, barra, selo, modal, formulario, aviso, botao, confirmar, iniciais } from "../../ui.js";
import { icone } from "../../icones.js";

const ST = { pendente: ["Pendente", "cinza"], em_andamento: ["Em andamento", "azul"], concluida: ["Concluída", "verde"] };
const abertas = new Set();

export async function render(ctx, el) {
  const [etapas, tarefas] = await Promise.all([
    q(sb.from("etapas").select("*").eq("obra_id", ctx.obra.id).order("numero")),
    q(sb.from("tarefas").select("*").eq("obra_id", ctx.obra.id).order("criado_em")),
  ]);
  const recarregar = () => render(ctx, el);
  const raizes = etapas.filter((e) => !e.parent_id);
  const subs = (id) => etapas.filter((e) => e.parent_id === id);
  const tarefasDe = (id) => tarefas.filter((t) => t.etapa_id === id);
  const g = ctx.gestor && ctx.pode("cronograma");
  if (!abertas.size && raizes[0]) abertas.add(raizes.find((e) => e.percentual < 100)?.id || raizes[0].id);

  const pessoa = (id) => id ? h("span", { class: "pessoa" }, h("span", { class: "mini" }, iniciais(ctx.nomePessoa(id))), ctx.nomePessoa(id))
    : h("span", { class: "pessoa", style: { color: "var(--suave)" } }, "Sem responsável");
  const podeEtapa = (e) => ctx.pode("cronograma") && (ctx.gestor || e.responsavel_id === ctx.eu.id ||
    ctx.perms.etapas.includes((e.parent_id ? etapas.find((x) => x.id === e.parent_id) : e).numero));

  const itemTarefa = (t) => {
    const podeT = ctx.pode("cronograma") && (ctx.gestor || t.responsavel_id === ctx.eu.id);
    const [st, cor] = ST[t.status];
    return h("li", null,
      h("div", { class: "check-tarefa" + (t.status === "concluida" ? " feita" : "") },
        h("button", {
          type: "button", class: "caixa", style: { minHeight: "auto", padding: 0, background: t.status === "concluida" ? "var(--verde)" : "#fff" },
          "aria-label": "Marcar como concluída", disabled: !podeT,
          onclick: async () => {
            const feita = t.status !== "concluida";
            await q(sb.from("tarefas").update({ status: feita ? "concluida" : "em_andamento", percentual: feita ? 100 : Math.min(t.percentual, 90) }).eq("id", t.id));
            recarregar();
          },
        }, t.status === "concluida" ? icone("check", { tam: 14 }) : null),
        h("div", null, h("span", null, t.titulo), h("br"),
          h("small", null, ctx.nomePessoa(t.responsavel_id) || "Sem responsável", t.previsto_fim ? ` · prazo ${data(t.previsto_fim)}` : "", ` · ${t.percentual}%`))),
      h("div", { class: "acoes-linha" }, selo(st, cor),
        podeT ? h("button", { class: "fantasma", onclick: () => editarTarefa(ctx, t.etapa_id, t, recarregar), "aria-label": "Editar tarefa" }, icone("editar", { tam: 16 })) : null));
  };

  const listaTarefas = (etapaId) => {
    const ts = tarefasDe(etapaId);
    return ts.length ? h("ul", { class: "tarefas" }, ts.map(itemTarefa)) : null;
  };

  const blocoSub = (pai, s) => h("div", { class: "subetapa" },
    h("div", { class: "cab" },
      h("div", null,
        h("strong", null, `${pai.numero}.${s.numero} ${s.nome}`), h("br"),
        pessoa(s.responsavel_id),
        h("small", null, s.previsto_inicio ? ` · ${data(s.previsto_inicio)} a ${data(s.previsto_fim)}` : "")),
      h("div", { class: "acoes-linha" },
        h("strong", null, `${s.percentual}%`),
        podeEtapa(s) ? h("button", { class: "fantasma", onclick: () => editarEtapa(ctx, s, etapas, tarefas, recarregar), "aria-label": "Editar subetapa" }, icone("editar", { tam: 16 })) : null)),
    barra(s.percentual),
    s.descricao ? h("small", null, s.descricao) : null,
    listaTarefas(s.id),
    g ? h("button", { class: "fantasma", onclick: () => editarTarefa(ctx, s.id, null, recarregar) }, icone("mais", { tam: 16 }), "Tarefa") : null);

  if (g) ctx.fab({ texto: "Etapa", icone: "mais", fn: () => editarEtapa(ctx, { obra_id: ctx.obra.id }, etapas, tarefas, recarregar) });
  limpar(el,
    h("div", { class: "titulo-linha" },
      h("div", null, h("h2", { style: { margin: 0 } }, "Etapas, subetapas e tarefas"),
        h("small", null, "O andamento sobe sozinho: tarefas → subetapa → etapa.")),
      g ? h("button", { class: "ouro", onclick: () => editarEtapa(ctx, { obra_id: ctx.obra.id }, etapas, tarefas, recarregar) }, icone("mais"), "Nova etapa") : null),
    raizes.map((e) => {
      const aberta = abertas.has(e.id);
      const filhos = subs(e.id);
      return h("div", { class: "etapa" },
        h("div", { class: "etapa-cab", role: "button", tabindex: "0",
          onclick: () => { aberta ? abertas.delete(e.id) : abertas.add(e.id); recarregar(); } },
          h("div", { class: "etapa-num" }, e.numero),
          h("div", null,
            h("h3", null, e.nome),
            h("div", { class: "meta" },
              pessoa(e.responsavel_id),
              e.previsto_inicio ? h("span", null, `Previsto ${data(e.previsto_inicio)} a ${data(e.previsto_fim)}`) : null,
              e.real_inicio ? h("span", null, `Real ${data(e.real_inicio)}${e.real_fim ? " a " + data(e.real_fim) : ""}`) : null,
              h("span", null, `${filhos.length} subetapa(s) · ${tarefasDe(e.id).length + filhos.reduce((n, s) => n + tarefasDe(s.id).length, 0)} tarefa(s)`)),
            barra(e.percentual)),
          h("div", { class: "pct" }, `${e.percentual}%`)),
        aberta ? h("div", { class: "etapa-corpo" },
          e.descricao || e.profissionais ? h("p", { class: "dica", style: { marginTop: 0 } }, [e.descricao, e.profissionais].filter(Boolean).join(" · ")) : null,
          h("div", { class: "acoes-linha" },
            podeEtapa(e) ? botao("Editar etapa", () => editarEtapa(ctx, e, etapas, tarefas, recarregar), "sec peq") : null,
            g ? botao("+ Subetapa", () => editarEtapa(ctx, { obra_id: ctx.obra.id, parent_id: e.id }, etapas, tarefas, recarregar), "sec peq") : null,
            g ? botao("+ Tarefa na etapa", () => editarTarefa(ctx, e.id, null, recarregar), "sec peq") : null),
          listaTarefas(e.id),
          filhos.map((s) => blocoSub(e, s)),
          !filhos.length && !tarefasDe(e.id).length ? h("p", { class: "dica" }, g ? "Divida esta etapa em subetapas (ex.: 2.1 Fundação baldrame) e crie tarefas com responsáveis." : "Nenhuma subetapa ou tarefa ainda.") : null) : null);
    }));
}

function opcoesPessoas(ctx) {
  return [["", "— ninguém —"], [ctx.obra.gestor_id, `${ctx.gestor ? ctx.eu.nome_exibicao : "Gestor"} (gestor)`],
    ...ctx.membrosAtivos.map((m) => [m.usuario_id, `${m.usuarios.nome_exibicao} (${m.funcao})`])];
}

function editarEtapa(ctx, e, etapas, tarefas, recarregar) {
  const nova = !e.id;
  const sub = !!e.parent_id;
  const calculada = !nova && (tarefas.some((t) => t.etapa_id === e.id) || etapas.some((x) => x.parent_id === e.id));
  const g = ctx.gestor;
  const campos = [
    g ? { nome: "nome", rotulo: sub ? "Nome da subetapa" : "Nome da etapa", obrigatorio: true, valor: e.nome,
          placeholder: sub ? "Ex.: Infraestrutura baldrame do muro" : "Ex.: Estrutura" } : null,
    g ? { nome: "responsavel_id", rotulo: "Responsável", tipo: "select", valor: e.responsavel_id, opcoes: opcoesPessoas(ctx) } : null,
    { nome: "previsto_inicio", rotulo: "Início previsto", tipo: "date", valor: e.previsto_inicio },
    { nome: "previsto_fim", rotulo: "Fim previsto", tipo: "date", valor: e.previsto_fim },
    { nome: "real_inicio", rotulo: "Início real", tipo: "date", valor: e.real_inicio },
    { nome: "real_fim", rotulo: "Fim real", tipo: "date", valor: e.real_fim },
    calculada ? null : { nome: "percentual", rotulo: "Percentual concluído", tipo: "number", min: 0, max: 100, valor: e.percentual ?? 0 },
    { nome: "descricao", rotulo: "Descrição / observações", tipo: "textarea", linhas: 2, valor: e.descricao },
  ].filter(Boolean);

  modal(nova ? (sub ? "Nova subetapa" : "Nova etapa") : (sub ? "Editar subetapa" : "Editar etapa"), (fechar) => [
    calculada ? h("p", { class: "dica" }, "O percentual é calculado pelas tarefas e subetapas.") : null,
    formulario(campos, async (v) => {
      if ("percentual" in v) v.percentual = Math.max(0, Math.min(100, Math.round(v.percentual ?? 0)));
      if (v.responsavel_id === "") v.responsavel_id = null;
      if (nova) await q(sb.from("etapas").insert({ ...v, obra_id: e.obra_id, parent_id: e.parent_id || null }));
      else await q(sb.from("etapas").update(v).eq("id", e.id));
      fechar(); aviso(nova ? "Criada." : "Salvo."); recarregar();
    }, { botao: nova ? "Criar" : "Salvar" }),
    !nova && g ? botao(sub ? "Excluir subetapa" : "Excluir etapa", async () => {
      if (!(await confirmar(`Excluir "${e.nome}" com todas as subetapas e tarefas dentro dela?`, { perigo: true, ok: "Excluir" }))) return;
      await q(sb.from("etapas").delete().eq("id", e.id));
      fechar(); aviso("Excluída."); recarregar();
    }, "perigo peq") : null,
  ], { largo: true });
}

function editarTarefa(ctx, etapaId, t, recarregar) {
  const g = ctx.gestor;
  const campos = [
    g ? { nome: "titulo", rotulo: "Tarefa", obrigatorio: true, valor: t?.titulo, placeholder: "Ex.: Armar ferragem das sapatas" } : null,
    g ? { nome: "responsavel_id", rotulo: "Designar para", tipo: "select", valor: t?.responsavel_id, opcoes: opcoesPessoas(ctx) } : null,
    g ? { nome: "etapa_id", rotulo: "Etapa / subetapa", tipo: "select", valor: t?.etapa_id || etapaId, opcoes: ctx.opcoesEtapas() } : null,
    g ? { nome: "previsto_fim", rotulo: "Prazo", tipo: "date", valor: t?.previsto_fim } : null,
    { nome: "status", rotulo: "Situação", tipo: "select", valor: t?.status || "pendente", opcoes: Object.entries(ST).map(([k, [n]]) => [k, n]) },
    { nome: "percentual", rotulo: "Percentual", tipo: "number", min: 0, max: 100, valor: t?.percentual ?? 0 },
  ].filter(Boolean);

  modal(t ? "Atualizar tarefa" : "Nova tarefa", (fechar) => [
    formulario(campos, async (v) => {
      v.percentual = Math.max(0, Math.min(100, Math.round(v.percentual ?? 0)));
      if (v.status === "concluida") v.percentual = 100;
      if (v.responsavel_id === "") v.responsavel_id = null;
      if (t) await q(sb.from("tarefas").update(v).eq("id", t.id));
      else await q(sb.from("tarefas").insert({ ...v, obra_id: ctx.obra.id, etapa_id: v.etapa_id || etapaId }));
      fechar(); aviso("Tarefa salva."); recarregar();
    }),
    t && g ? botao("Excluir tarefa", async () => {
      if (!(await confirmar("Excluir esta tarefa?", { perigo: true, ok: "Excluir" }))) return;
      await q(sb.from("tarefas").delete().eq("id", t.id));
      fechar(); recarregar();
    }, "perigo peq") : null,
  ], { largo: true });
}
