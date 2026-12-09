import { sb, q, rpc, moeda, num, data, hoje, enviarImagem, urlsAssinadas } from "../../sb.js";
import { h, limpar, cartao, tabela, modal, formulario, aviso, botao, confirmar, kpi, selo } from "../../ui.js";
import { icone } from "../../icones.js";
import { CATEGORIAS_DESPESA, CATEGORIAS_RECEITA, nomeCat, FORMAS_PAGTO } from "../../constantes.js";
import { secaoGanhos, registrarPagamento, tabelaContas } from "../ganhos.js";
import { botaoLer, lerChaveNF, formatarChave } from "../../codigos.js";

const TIPO_PAG = { diaria: "Diárias", semanal: "Semana", mensal: "Salário mensal", empreitada: "Empreitada", equipamento: "Equipamento / aluguel", outro: "Outro" };
let aba = "resumo";

export async function render(ctx, el) {
  const obra = ctx.obra.id;
  const recarregar = () => render(ctx, el);
  const pagamentos = await q(sb.from("pagamentos").select("*, usuarios!pagamentos_profissional_id_fkey(nome_exibicao)").eq("obra_id", obra).order("pago_em", { ascending: false }));

  if (!ctx.financeiro) {
    const total = pagamentos.reduce((s, p) => s + Number(p.valor), 0);
    const ganhos = await secaoGanhos(recarregar, { obraId: obra }).catch(() => null);
    return limpar(el, ganhos, cartao("Meus pagamentos nesta obra", null,
      h("p", null, "Total recebido: ", h("strong", null, moeda(total))),
      tabela([
        { t: "Data", v: (p) => data(p.pago_em) }, { t: "Tipo", v: (p) => TIPO_PAG[p.tipo] || p.tipo },
        { t: "Referência", v: (p) => p.referencia }, { t: "Valor", v: (p) => moeda(p.valor), classe: "num" },
      ], pagamentos, { vazio: "Nenhum pagamento lançado." })));
  }

  const [r, lanc, apur, movs, energia, dadosPag, contas] = await Promise.all([
    rpc("resumo_obra", { p_obra: obra }),
    q(sb.from("lancamentos").select("*, usuarios!lancamentos_profissional_id_fkey(nome_exibicao), fornecedores(nome)").eq("obra_id", obra).order("data", { ascending: false })),
    rpc("apurar_mao_obra", { p_obra: obra }),
    q(sb.from("movimentacoes").select("etapa_id, sinal, quantidade, custo_unitario").eq("obra_id", obra).eq("origem_tipo", "requisicao")),
    q(sb.from("vw_energia_diaria").select("etapa_id, kwh, custo").eq("obra_id", obra)),
    q(sb.from("dados_pagamento").select("*")).catch(() => []),
    rpc("contas_a_pagar").then((l) => l.filter((c) => c.obra_id === obra)).catch(() => []),
  ]);
  const dadosDe = (id) => dadosPag.find((d) => d.usuario_id === id) || null;
  const notas = await urlsAssinadas("notas", lanc.map((l) => l.nota_foto));
  const c = r.custos;
  const orc = c.categorias.reduce((t, x) => t + Number(x.orcado), 0) || Number(c.orcamento_total) || 0;
  const gasto = c.categorias.reduce((t, x) => t + Number(x.realizado), 0);
  const pode = ctx.pode("financeiro");

  const abas = { resumo: "Resumo", mao: "Mão de obra", contas: `Contas a pagar${contas.length ? ` (${contas.length})` : ""}`, despesas: "Despesas", receitas: "Receitas" };
  if (pode) ctx.fab({ texto: "Despesa", icone: "mais", fn: () => lancamento(ctx, "despesa", recarregar) });

  const porEtapa = ctx.raizes.map((e) => {
    const ids = new Set([e.id, ...ctx.etapas.filter((x) => x.parent_id === e.id).map((x) => x.id)]);
    const mat = movs.filter((m) => ids.has(m.etapa_id)).reduce((s, m) => s + m.sinal * m.quantidade * (m.custo_unitario || 0), 0);
    const mao = pagamentos.filter((p) => ids.has(p.etapa_id)).reduce((s, p) => s + Number(p.valor), 0)
      + lanc.filter((l) => l.tipo === "despesa" && ids.has(l.etapa_id)).reduce((s, l) => s + Number(l.valor), 0);
    const en = energia.filter((x) => ids.has(x.etapa_id)).reduce((s, x) => s + Number(x.custo), 0);
    return { e, mat, mao, en, total: mat + mao + en };
  });

  const corpo = {
    resumo: () => [
      cartao("Gasto por etapa", null, tabela([
        { t: "Etapa", v: (x) => `${x.e.numero}. ${x.e.nome}` },
        { t: "Material", v: (x) => moeda(x.mat), classe: "num" },
        { t: "Mão de obra e serviços", v: (x) => moeda(x.mao), classe: "num" },
        { t: "Energia", v: (x) => moeda(x.en), classe: "num" },
        { t: "Total", v: (x) => h("strong", null, moeda(x.total)), classe: "num" },
      ], porEtapa), h("small", null, "Lançamentos sem etapa entram só no total geral.")),
      cartao("Categorias", null, tabela([
        { t: "Categoria", v: (x) => x.nome }, { t: "Orçado", v: (x) => moeda(x.orcado), classe: "num" },
        { t: "Realizado", v: (x) => moeda(x.realizado), classe: "num" },
        { t: "Saldo", v: (x) => h("span", { class: x.orcado - x.realizado < 0 ? "negativo" : "" }, moeda(x.orcado - x.realizado)), classe: "num" },
      ], c.categorias)),
    ],
    mao: () => [
      cartao("Apuração da mão de obra", pode ? botao("+ Pagamento", () => pagamento(ctx, null, recarregar), "ouro peq") : null,
        h("p", { class: "dica" }, "Dias contados pela presença no diário e pelos registros de trabalho. Dias em etapa de empreitada não contam diária. Empreitada conta pelo andamento da etapa. Cada profissional vê só os próprios valores."),
        tabela([
          { t: "Profissional", v: (x) => [h("strong", null, x.nome), h("small", null, ` ${x.funcao || ""}`)] },
          { t: "Forma", v: (x) => x.forma ? `${FORMAS_PAGTO.find((f) => f[0] === x.forma)?.[1]}${x.forma !== "empreitada" ? " " + moeda(x.valor) : ""}` : h("span", { class: "alerta" }, "não definida") },
          { t: "Dias", v: (x) => [`${x.dias}${x.forma === "semanal" ? ` (${x.semanas} sem.)` : x.forma === "mensal" ? ` (${x.meses} mês)` : ""}`,
              x.faltas ? h("small", { class: "alerta" }, ` · ${x.faltas} falta(s)`) : null], classe: "num" },
          { t: "Pelos dias", v: (x) => moeda(x.apurado), classe: "num" },
          { t: "Empreitadas", v: (x) => Number(x.empreitadas) ? [moeda(x.empreitadas_ganho), h("small", null, ` de ${moeda(x.empreitadas)}`)] : "—", classe: "num" },
          { t: "Pago", v: (x) => moeda(x.pago), classe: "num" },
          { t: "A pagar", v: (x) => h("strong", { class: x.saldo > 0 ? "alerta" : "positivo" }, x.saldo < 0 ? `${moeda(-x.saldo)} adiantado` : moeda(x.saldo)), classe: "num" },
          pode ? { t: "", v: (x) => botao("Pagar", () => registrarPagamento({ obra_id: obra, usuario_id: x.usuario_id, nome: x.nome, forma: x.forma, saldo: x.saldo, dados: dadosDe(x.usuario_id) }, recarregar), "ouro peq") } : null,
        ].filter(Boolean), apur, { vazio: "Sem profissionais na obra." }),
        h("small", null, "Defina diária, semanal ou mensal em Equipe → Editar.")),
      cartao("Pagamentos", null, tabela([
        { t: "Data", v: (p) => data(p.pago_em) }, { t: "Profissional", v: (p) => p.usuarios?.nome_exibicao || "—" },
        { t: "Tipo", v: (p) => TIPO_PAG[p.tipo] || p.tipo }, { t: "Referência", v: (p) => p.referencia },
        { t: "Etapa", v: (p) => ctx.nomeEtapa(p.etapa_id) }, { t: "Valor", v: (p) => moeda(p.valor), classe: "num" },
        pode ? { t: "", v: (p) => botao("Excluir", async () => {
          if (!(await confirmar("Excluir este pagamento?", { perigo: true, ok: "Excluir" }))) return;
          await q(sb.from("pagamentos").delete().eq("id", p.id)); recarregar();
        }, "fantasma peq") } : null,
      ].filter(Boolean), pagamentos, { vazio: "Nenhum pagamento lançado." })),
    ],
    contas: () => cartao("Contas a pagar das compras", null,
      h("p", { class: "dica" }, "Parcelas de cartão de crédito, boleto, crediário e fiado. Compra à vista já entra como paga."),
      tabelaContas(contas, recarregar, { comObra: false })),
    despesas: () => listaLanc("despesa"),
    receitas: () => listaLanc("receita"),
  };

  function listaLanc(tipo) {
    const ls = lanc.filter((l) => l.tipo === tipo);
    const total = ls.reduce((t, l) => t + Number(l.valor), 0);
    return cartao(tipo === "despesa" ? `Despesas · ${moeda(total)}` : `Receitas · ${moeda(total)}`,
      pode ? botao(tipo === "despesa" ? "+ Despesa" : "+ Receita", () => lancamento(ctx, tipo, recarregar), "ouro peq") : null,
      tipo === "despesa" ? h("p", { class: "dica" }, "Serviço terceirizado (vidraceiro, empresa de gesso…), refeição por funcionário, caçamba de entulho, aluguéis, transporte, indenizações.")
        : h("p", { class: "dica" }, "Vendas de sobra de material e aluguel de ferramentas para terceiros entram aqui sozinhos."),
      tabela([
        { t: "Data", v: (l) => data(l.data) },
        { t: "Categoria", v: (l) => selo(nomeCat(l.categoria), tipo === "receita" ? "verde" : l.categoria === "terceirizado" ? "roxo" : "cinza") },
        { t: "Descrição", v: (l) => [l.descricao, l.empresa ? h("small", null, ` · ${l.empresa}`) : null, l.usuarios ? h("small", null, ` · ${l.usuarios.nome_exibicao}`) : null] },
        { t: "Etapa", v: (l) => ctx.nomeEtapa(l.etapa_id) },
        { t: "NF", v: (l) => l.nota_foto && notas[l.nota_foto] ? h("a", { href: notas[l.nota_foto], target: "_blank", rel: "noopener" }, l.nota_numero || "ver") : l.nota_numero || "—" },
        { t: "Valor", v: (l) => h("strong", { class: tipo === "receita" ? "positivo" : "" }, moeda(l.valor)), classe: "num" },
        pode ? { t: "", v: (l) => l.origem_tipo ? null : botao("Excluir", async () => {
          if (!(await confirmar("Excluir este lançamento?", { perigo: true, ok: "Excluir" }))) return;
          await q(sb.from("lancamentos").delete().eq("id", l.id)); recarregar();
        }, "fantasma peq") } : null,
      ].filter(Boolean), ls, { vazio: "Nada lançado." }));
  }

  limpar(el,
    h("div", { class: "kpis" },
      kpi("Orçamento", moeda(orc)),
      kpi("Gasto real", moeda(gasto), orc ? `${Math.round(gasto / orc * 100)}% do orçado` : null, "azul"),
      kpi("Saldo", moeda(orc - gasto), null, orc - gasto < 0 ? "vermelho" : "verde"),
      kpi("Receitas", moeda(c.receitas), "vendas e aluguéis")),
    h("div", { class: "segmentos" }, Object.entries(abas).map(([k, t]) =>
      h("button", { type: "button", class: k === aba ? "ativa" : "", onclick: () => { aba = k; recarregar(); } }, t))),
    corpo[aba]());
}

function pagamento(ctx, x, recarregar) {
  const sugest = x ? Math.max(0, Number(x.apurado) + Number(x.empreitadas) - Number(x.pago)) : null;
  modal(x ? `Pagar ${x.nome}` : "Lançar pagamento", (fechar) => formulario([
    { nome: "profissional_id", rotulo: "Profissional", tipo: "select", valor: x?.usuario_id,
      opcoes: [["", "— (outro)"], ...ctx.membros.map((m) => [m.usuario_id, m.usuarios.nome_exibicao])] },
    { nome: "tipo", rotulo: "Tipo", tipo: "select", valor: x?.forma && x.forma !== "empreitada" ? x.forma : "diaria", opcoes: Object.entries(TIPO_PAG) },
    { nome: "referencia", rotulo: "Referência", obrigatorio: true, placeholder: "Semana 12/12 a 18/12, empreitada do muro…" },
    { nome: "etapa_id", rotulo: "Etapa", tipo: "select", opcoes: [["", "—"], ...ctx.opcoesEtapas()] },
    { nome: "valor", rotulo: "Valor (R$)", tipo: "number", passo: "0.01", min: 0.01, obrigatorio: true, valor: sugest || null },
    { nome: "pago_em", rotulo: "Pago em", tipo: "date", obrigatorio: true, valor: hoje() },
  ], async (v) => {
    v.profissional_id = v.profissional_id || null; v.etapa_id = v.etapa_id || null;
    await q(sb.from("pagamentos").insert({ ...v, obra_id: ctx.obra.id }));
    fechar(); aviso("Pagamento lançado."); recarregar();
  }));
}

function lancamento(ctx, tipo, recarregar) {
  const cats = tipo === "despesa" ? CATEGORIAS_DESPESA : CATEGORIAS_RECEITA;
  modal(tipo === "despesa" ? "Nova despesa" : "Nova receita", (fechar) => {
    const form = formulario([
      { nome: "categoria", rotulo: "Categoria", tipo: "select", opcoes: cats },
      { nome: "descricao", rotulo: "Descrição", obrigatorio: true, placeholder: tipo === "despesa" ? "Instalação dos vidros Blindex" : "Venda de 5 sacos de cimento" },
      { nome: "empresa", rotulo: tipo === "despesa" ? "Empresa / prestador" : "Cliente", placeholder: "Vidraçaria Exemplo" },
      { nome: "valor", rotulo: "Valor (R$)", tipo: "number", passo: "0.01", min: 0.01, obrigatorio: true },
      { nome: "data", rotulo: "Data", tipo: "date", obrigatorio: true, valor: hoje() },
      { nome: "etapa_id", rotulo: "Etapa", tipo: "select", opcoes: [["", "—"], ...ctx.opcoesEtapas()] },
      { nome: "profissional_id", rotulo: "Funcionário (refeição, transporte…)", tipo: "select", opcoes: [["", "—"], ...ctx.membros.map((m) => [m.usuario_id, m.usuarios.nome_exibicao])] },
      { nome: "nota_numero", rotulo: "Número da nota fiscal" },
      { nome: "nota_chave", rotulo: "Chave da nota (44 números)", placeholder: "Leia o código de barras da nota" },
      { nome: "nota", rotulo: "Foto da nota fiscal", tipo: "arquivo", aceita: "image/*,application/pdf" },
    ], async (v) => {
      const terc = v.categoria === "terceirizado";
      if (terc && !v.empresa) throw new Error("Informe a empresa que prestou o serviço.");
      if (terc && !v.nota?.length) throw new Error("Serviço terceirizado precisa da foto da nota fiscal.");
      let nota_foto = null;
      if (v.nota?.length) nota_foto = await enviarImagem("notas", `${ctx.obra.id}/financeiro`, v.nota[0]);
      const { nota, ...dados } = v;
      for (const k of ["etapa_id", "profissional_id", "empresa", "nota_numero", "nota_chave"]) dados[k] = dados[k] || null;
      if (dados.nota_chave) { const nf = lerChaveNF(dados.nota_chave); if (!nf) throw new Error("A chave da nota precisa ter 44 números."); dados.nota_chave = nf.chave; }
      await q(sb.from("lancamentos").insert({ ...dados, nota_foto, tipo, obra_id: ctx.obra.id }));
      fechar(); aviso("Lançado no financeiro."); recarregar();
    });
    const ajustar = () => {
      const cat = form.querySelector("[name=categoria]").value;
      form.querySelector("[name=profissional_id]").closest(".campo").hidden = !["alimentacao", "transporte", "outros"].includes(cat);
      form.querySelector("[name=nota]").closest(".campo").querySelector("label").textContent = cat === "terceirizado" ? "Foto da nota fiscal *" : "Foto da nota fiscal";
    };
    form.addEventListener("change", ajustar); ajustar();
    const campoChave = form.querySelector("[name=nota_chave]");
    campoChave.closest(".campo").append(botaoLer((t) => {
      const nf = lerChaveNF(t);
      if (!nf) return aviso("Isso não é o código de uma nota fiscal.", "erro");
      campoChave.value = formatarChave(nf.chave);
      form.querySelector("[name=nota_numero]").value = nf.numero;
      aviso(`${nf.modelo} nº ${nf.numero} · CNPJ ${nf.cnpjFormatado}${nf.valida ? "" : " (confira: dígito não bate)"}`);
    }, "Ler código da nota", { titulo: "Código da nota fiscal", dica: "Leia o código de barras do DANFE ou o QR Code do cupom." }));
    return form;
  }, { largo: true });
}
