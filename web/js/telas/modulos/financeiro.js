import { sb, q, rpc, moeda, num, data, hoje } from "../../sb.js";
import { h, limpar, secao, tabela, modal, formulario, aviso, botao } from "../../ui.js";

const TIPO = { empreitada: "Empreitada", diaria: "Diária", equipamento: "Equipamento / aluguel", outro: "Outro" };

export async function render(ctx, el) {
  const obra = ctx.obra.id;
  const pagamentos = await q(sb.from("pagamentos").select("*, usuarios!pagamentos_profissional_id_fkey(nome_exibicao)")
    .eq("obra_id", obra).order("pago_em", { ascending: false }));
  const recarregar = () => render(ctx, el);

  if (!ctx.gestor) {
    const total = pagamentos.reduce((s, p) => s + Number(p.valor), 0);
    return limpar(el, secao("Meus pagamentos nesta obra",
      h("p", null, "Total recebido: ", h("strong", null, moeda(total))),
      tabela(colsPag(ctx, false), pagamentos, { vazio: "Nenhum pagamento lançado." })));
  }

  const [r, movs, energia] = await Promise.all([
    rpc("resumo_obra", { p_obra: obra }),
    q(sb.from("movimentacoes").select("etapa_id, sinal, quantidade, custo_unitario").eq("obra_id", obra).eq("origem_tipo", "requisicao")),
    q(sb.from("vw_energia_diaria").select("etapa_id, kwh, custo").eq("obra_id", obra)),
  ]);
  const cat = r.custos.categorias;
  const orc = cat.reduce((t, x) => t + Number(x.orcado), 0) || Number(r.custos.orcamento_total) || 0;
  const gasto = cat.reduce((t, x) => t + Number(x.realizado), 0);
  const f = { orcamento: orc, gasto_total: gasto, energia: energia.reduce((t, x) => t + Number(x.custo), 0) };

  const porEtapa = ctx.raizes.map((e) => {
    const ids = new Set([e.id, ...ctx.etapas.filter((x) => x.parent_id === e.id).map((x) => x.id)]);
    const mat = movs.filter((m) => ids.has(m.etapa_id)).reduce((s, m) => s + m.sinal * m.quantidade * (m.custo_unitario || 0), 0);
    const mao = pagamentos.filter((p) => ids.has(p.etapa_id)).reduce((s, p) => s + Number(p.valor), 0);
    const en = energia.filter((x) => ids.has(x.etapa_id)).reduce((s, x) => s + Number(x.custo), 0);
    const kwh = energia.filter((x) => ids.has(x.etapa_id)).reduce((s, x) => s + Number(x.kwh), 0);
    return { e, mat, mao, en, kwh, total: mat + mao + en };
  });

  limpar(el,
    h("div", { class: "kpis" },
      kpi("Orçamento", moeda(f.orcamento)),
      kpi("Gasto real", moeda(f.gasto_total)),
      kpi("Saldo", moeda(f.orcamento - f.gasto_total)),
      kpi("Energia", moeda(f.energia))),
    secao("Gasto por etapa", tabela([
      { t: "Etapa", v: (x) => `${x.e.numero}. ${x.e.nome}` },
      { t: "Material", v: (x) => moeda(x.mat) },
      { t: "Mão de obra", v: (x) => moeda(x.mao) },
      { t: "Energia", v: (x) => `${moeda(x.en)} (${num(x.kwh, 1)} kWh)` },
      { t: "Total", v: (x) => h("strong", null, moeda(x.total)) },
    ], porEtapa),
      h("small", null, "Lançamentos sem etapa entram só no total geral.")),
    secao("Pagamentos",
      ctx.pode("financeiro") ? botao("+ Lançar pagamento", () => novoPagamento(ctx, recarregar), "sec peq") : null,
      tabela(colsPag(ctx, true, recarregar), pagamentos, { vazio: "Nenhum pagamento lançado." })));
}

const kpi = (t, v) => h("div", { class: "kpi" }, h("small", null, t), h("strong", null, v));

function colsPag(ctx, gestor, recarregar) {
  return [
    { t: "Data", v: (p) => data(p.pago_em) },
    gestor ? { t: "Profissional", v: (p) => p.usuarios?.nome_exibicao || "—" } : null,
    { t: "Tipo", v: (p) => TIPO[p.tipo] },
    { t: "Referência", v: (p) => p.referencia },
    { t: "Etapa", v: (p) => ctx.nomeEtapa(p.etapa_id) },
    { t: "Valor", v: (p) => moeda(p.valor) },
    gestor && ctx.pode("financeiro") ? { t: "", v: (p) => botao("Excluir", async () => {
      await q(sb.from("pagamentos").delete().eq("id", p.id)); aviso("Pagamento excluído."); recarregar();
    }, "sec peq") } : null,
  ].filter(Boolean);
}

function novoPagamento(ctx, recarregar) {
  modal("Lançar pagamento", (fechar) => formulario([
    { nome: "profissional_id", rotulo: "Profissional", tipo: "select",
      opcoes: [["", "— (outro)"], ...ctx.membros.map((m) => [m.usuario_id, m.usuarios.nome_exibicao])] },
    { nome: "tipo", rotulo: "Tipo", tipo: "select", opcoes: Object.entries(TIPO) },
    { nome: "referencia", rotulo: "Referência", obrigatorio: true, placeholder: "Semana 12/12 a 18/12, empreitada do muro…" },
    { nome: "etapa_id", rotulo: "Etapa", tipo: "select", opcoes: [["", "—"], ...ctx.opcoesEtapas()] },
    { nome: "valor", rotulo: "Valor (R$)", tipo: "number", passo: "0.01", min: 0.01, obrigatorio: true },
    { nome: "pago_em", rotulo: "Pago em", tipo: "date", obrigatorio: true, valor: hoje() },
  ], async (v) => {
    await q(sb.from("pagamentos").insert({ ...v, obra_id: ctx.obra.id }));
    fechar(); aviso("Pagamento lançado."); recarregar();
  }));
}
