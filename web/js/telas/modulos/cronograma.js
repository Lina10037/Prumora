import { sb, q, data } from "../../sb.js";
import { h, limpar, secao, barra, selo, modal, formulario, aviso, botao, confirmar } from "../../ui.js";

const ST = { pendente: ["Pendente", "cinza"], em_andamento: ["Em andamento", "azul"], concluida: ["Concluída", "verde"] };

export async function render(ctx, el) {
  const tarefas = await q(sb.from("tarefas").select("*, usuarios(nome_exibicao)").eq("obra_id", ctx.obra.id).order("criado_em"));
  const etapas = await q(sb.from("etapas").select("*").eq("obra_id", ctx.obra.id).order("numero"));
  const recarregar = () => render(ctx, el);
  const podeCron = ctx.pode("cronograma");
  const podeEtapa = (e) => podeCron && (ctx.gestor || ctx.perms.etapas.includes(e.numero));

  limpar(el, etapas.map((e) => {
    const lista = tarefas.filter((t) => t.etapa_id === e.id);
    return secao(null,
      h("div", { class: "titulo-linha" },
        h("h2", null, `Etapa ${e.numero} — ${e.nome}`),
        podeEtapa(e) ? h("button", { class: "sec peq", onclick: () => editarEtapa(e, lista.length > 0, recarregar) }, "Editar") : null),
      h("small", null, e.profissionais || ""),
      barra(e.percentual),
      h("small", null, `${e.percentual}% · Previsto ${data(e.previsto_inicio)} a ${data(e.previsto_fim)} · Real ${data(e.real_inicio)} a ${data(e.real_fim)}`),
      h("ul", { class: "tarefas" }, lista.map((t) => itemTarefa(ctx, t, recarregar))),
      ctx.gestor && podeCron ? h("button", { class: "sec peq", onclick: () => editarTarefa(ctx, e, null, recarregar) }, "+ Tarefa") : null);
  }));
}

function itemTarefa(ctx, t, recarregar) {
  const podeEditar = ctx.pode("cronograma") && (ctx.gestor || t.responsavel_id === ctx.eu.id);
  const [st, cor] = ST[t.status];
  return h("li", null,
    h("div", null,
      h("strong", null, t.titulo), " ", selo(st, cor), h("br"),
      h("small", null, `${t.usuarios?.nome_exibicao || "Sem responsável"} · ${t.percentual}% · prazo ${data(t.previsto_fim)}`)),
    podeEditar ? h("button", { class: "sec peq", onclick: () => editarTarefa(ctx, null, t, recarregar) }, "Atualizar") : null);
}

function editarEtapa(e, temTarefas, recarregar) {
  modal(`Etapa ${e.numero}`, (fechar) => formulario([
    { nome: "previsto_inicio", rotulo: "Início previsto", tipo: "date", valor: e.previsto_inicio },
    { nome: "previsto_fim", rotulo: "Fim previsto", tipo: "date", valor: e.previsto_fim },
    { nome: "real_inicio", rotulo: "Início real", tipo: "date", valor: e.real_inicio },
    { nome: "real_fim", rotulo: "Fim real", tipo: "date", valor: e.real_fim },
    { nome: "percentual", rotulo: "Percentual concluído", tipo: "number", min: 0, max: 100, valor: e.percentual,
      dica: temTarefas ? "Calculado automaticamente pela média das tarefas." : null },
    { nome: "profissionais", rotulo: "Profissionais", valor: e.profissionais },
  ], async (v) => {
    if (temTarefas) delete v.percentual;
    else v.percentual = Math.round(v.percentual ?? 0);
    await q(sb.from("etapas").update(v).eq("id", e.id));
    fechar(); aviso("Etapa atualizada."); recarregar();
  }));
}

function editarTarefa(ctx, etapa, t, recarregar) {
  const gestor = ctx.gestor;
  const campos = gestor ? [
    { nome: "titulo", rotulo: "Tarefa", obrigatorio: true, valor: t?.titulo },
    { nome: "responsavel_id", rotulo: "Responsável", tipo: "select", valor: t?.responsavel_id,
      opcoes: [["", "—"], ...ctx.membrosAtivos.map((m) => [m.usuario_id, `${m.usuarios.nome_exibicao} (${m.funcao})`])] },
    { nome: "previsto_fim", rotulo: "Prazo", tipo: "date", valor: t?.previsto_fim },
  ] : [];
  campos.push(
    { nome: "status", rotulo: "Situação", tipo: "select", valor: t?.status || "pendente",
      opcoes: Object.entries(ST).map(([k, [n]]) => [k, n]) },
    { nome: "percentual", rotulo: "Percentual", tipo: "number", min: 0, max: 100, valor: t?.percentual ?? 0 });

  modal(t ? "Atualizar tarefa" : "Nova tarefa", (fechar) => [
    formulario(campos, async (v) => {
      v.percentual = Math.max(0, Math.min(100, Math.round(v.percentual ?? 0)));
      if (v.status === "concluida") v.percentual = 100;
      if (t) await q(sb.from("tarefas").update(v).eq("id", t.id));
      else await q(sb.from("tarefas").insert({ ...v, obra_id: ctx.obra.id, etapa_id: etapa.id }));
      fechar(); aviso("Tarefa salva."); recarregar();
    }),
    t && gestor ? botao("Excluir tarefa", async () => {
      if (!(await confirmar("Excluir esta tarefa?", { perigo: true, ok: "Excluir" }))) return;
      await q(sb.from("tarefas").delete().eq("id", t.id));
      fechar(); recarregar();
    }, "perigo peq") : null,
  ]);
}
