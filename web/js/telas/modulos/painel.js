import { rpc, moeda, num, data, dataHora } from "../../sb.js";
import { h, limpar, barra, selo, tabela, kpi, cartao } from "../../ui.js";
import { icone } from "../../icones.js";
import { rosca, barrasH, evolucao, CORES } from "../../graficos.js";
import { secaoGanhos } from "../ganhos.js";
import { carregarMidias, verImagem } from "../midias.js";

export async function render(ctx, el) {
  const r = await rpc("resumo_obra", { p_obra: ctx.obra.id });
  const e = r.energia, p = r.pendencias, o = ctx.obra;
  const link = (aba) => `#/obra/${o.id}/${aba}`;

  const pend = (ico, texto, n, aba) => h("li", null, h("a", { href: link(aba) }, icone(ico, { tam: 18 }), texto, h("strong", { class: n ? "" : "zero" }, String(n ?? 0))));
  const pendencias = cartao("O que precisa de atenção", null, h("ul", { class: "pendencias" },
    ctx.gestor ? pend("equipe", "Convites aguardando resposta", p.convites_pendentes, "equipe") : null,
    pend("compras", ctx.gestor ? "Requisições para aprovar" : "Minhas requisições em aberto", p.requisicoes_abertas, "compras"),
    pend("caminhao", ctx.gestor ? "Entregas previstas" : "Entregas / compras para receber", p.entregas_previstas, "compras"),
    pend("almoxarifado", "Pedidos de retirada", p.retiradas_pendentes, "almoxarifado"),
    pend("cronograma", "Minhas tarefas abertas", p.minhas_tarefas, "cronograma"),
    pend("ferramentas", "Ferramentas emprestadas", p.ferramentas_emprestadas, "ferramentas"),
    ctx.gestor && p.ferramentas_quebradas ? pend("alerta", "Ferramentas quebradas", p.ferramentas_quebradas, "ferramentas") : null),
    r.ultimo_impedimento ? h("p", { class: "alerta", style: { marginTop: ".7rem" } }, icone("alerta", { tam: 16 }),
      ` Último problema registrado: ${r.ultimo_impedimento.situacao === "parada" ? "obra parada" : r.ultimo_impedimento.situacao === "remanejada" ? "equipe remanejada" : "ocorrência"}${r.ultimo_impedimento.impedimento ? " (" + r.ultimo_impedimento.impedimento.replaceAll("_", " ") + ")" : ""} em ${data(r.ultimo_impedimento.data)}.`) : null);

  const etapas = cartao("Etapas", h("a", { href: link("cronograma") }, "Ver etapas e tarefas"),
    tabela([
      { t: "Etapa", v: (x) => `${x.numero}. ${x.nome}` },
      { t: "Previsto", v: (x) => x.previsto_inicio ? `${data(x.previsto_inicio)} a ${data(x.previsto_fim)}` : "—" },
      { t: "Andamento", v: (x) => h("div", { style: { minWidth: "120px", flex: 1 } }, barra(x.percentual)) },
      { t: "%", v: (x) => h("strong", null, `${x.percentual}%`), classe: "num" },
    ], r.etapas || []));

  const energia = cartao("Energia das ferramentas", h("a", { href: link("ferramentas") }, "Tomadas"),
    h("div", { class: "kpis", style: { gridTemplateColumns: "repeat(3, 1fr)", marginBottom: ".6rem" } },
      kpi("Agora", `${num(e.potencia_atual_w, 0)} W`, `${e.plugs.filter((x) => x.online).length}/${e.plugs.length} online`),
      kpi("No mês", `${num(e.kwh_mes, 1)} kWh`),
      kpi("Custo mês", moeda(e.custo_mes))),
    e.plugs.length ? tabela([
      { t: "Tomada", v: (x) => x.nome },
      { t: "Status", v: (x) => x.online ? selo(x.ligado ? "Ligada" : "Desligada", x.ligado ? "verde" : "cinza") : selo("Offline", "cinza") },
      { t: "Potência", v: (x) => x.potencia_w === null ? "—" : `${num(x.potencia_w, 0)} W`, classe: "num" },
      { t: "Leitura", v: (x) => dataHora(x.ultima_leitura_em) },
    ], e.plugs) : h("p", { class: "dica" }, "Nenhuma tomada inteligente cadastrada."));

  const local = (o.endereco || o.cidade) ? cartao("Localização", null,
    h("iframe", { class: "mapa", loading: "lazy", title: "Mapa da obra", referrerpolicy: "no-referrer-when-downgrade",
      src: `https://maps.google.com/maps?q=${encodeURIComponent([o.endereco, o.cidade].filter(Boolean).join(", "))}&z=15&output=embed` })) : null;

  const alertas = r.alertas_estoque.length ? cartao("Estoque abaixo do mínimo", h("a", { href: link("almoxarifado") }, "Almoxarifado"),
    tabela([
      { t: "Item", v: (x) => x.item },
      { t: "Saldo", v: (x) => h("span", { class: "alerta" }, `${num(x.saldo, 3)} ${x.unidade}`), classe: "num" },
      { t: "Mínimo", v: (x) => `${num(x.minimo, 3)} ${x.unidade}`, classe: "num" },
    ], r.alertas_estoque)) : null;

  const midias = await carregarMidias(o.id).catch(() => []);
  const plantas = midias.filter((m) => !m.etapa_id && !m.tarefa_id && ["planta", "3d"].includes(m.categoria) && m.img).slice(0, 4);
  const tem360 = midias.some((m) => m.categoria === "360");
  const projeto = plantas.length || tem360 ? cartao("Planta e projeto", h("a", { href: link("projeto") }, "Ver tudo"),
    plantas.length ? h("div", { class: "midias-grade" }, plantas.map((m) => h("button", { type: "button", class: "midia", onclick: () => verImagem(m) },
      h("img", { src: m.img, alt: m.titulo || "", loading: "lazy" }), m.titulo ? h("span", null, m.titulo) : null))) : null,
    tem360 ? h("a", { href: link("projeto"), class: "botao-link" }, "Ver visualização 360° / 3D") : null) : null;

  if (!r.custos) {
    return limpar(el,
      h("div", { class: "kpis" },
        kpi("Progresso da obra", `${r.progresso}%`, "média das etapas"),
        kpi("Minhas tarefas", String(p.minhas_tarefas), "em aberto", "azul"),
        kpi("Para receber", String(p.entregas_previstas), "compras / entregas", "verde"),
        kpi("Ferramentas comigo", String(p.ferramentas_emprestadas), null)),
      h("div", { class: "duas largura-7-5" }, h("div", { class: "pilha" }, projeto, etapas, alertas), h("div", { class: "pilha" }, pendencias, local)),
      await secaoGanhos(() => render(ctx, el), { obraId: ctx.obra.id }).catch(() => null));
  }

  // ---------- painel do gestor: custos ----------
  const c = r.custos;
  const orcado = c.categorias.reduce((s, x) => s + Number(x.orcado), 0) || Number(c.orcamento_total) || 0;
  const realizado = c.categorias.reduce((s, x) => s + Number(x.realizado), 0);
  const saldo = orcado - realizado;
  const pctGasto = orcado ? Math.round(realizado / orcado * 100) : 0;
  const porM2 = (v) => c.area_m2 ? `${moeda(v / c.area_m2)} / m²` : null;

  const tabelaCustos = cartao("Orçado x realizado", h("a", { href: link("financeiro") }, "Lançamentos"),
    tabela([
      { t: "Categoria", v: (x) => x.nome },
      { t: "Orçado", v: (x) => moeda(x.orcado), classe: "num" },
      { t: "Realizado", v: (x) => moeda(x.realizado), classe: "num" },
      { t: "Saldo", v: (x) => h("span", { class: x.orcado - x.realizado < 0 ? "negativo" : "" }, moeda(x.orcado - x.realizado)), classe: "num" },
      { t: "Evolução", v: (x) => evolucao(Number(x.realizado), Number(x.orcado)) },
    ], c.categorias, {
      classe: "responsiva tabela-custos",
      rodape: ["Custo total", moeda(orcado), moeda(realizado), h("span", { class: saldo < 0 ? "negativo" : "" }, moeda(saldo)), evolucao(realizado, orcado)],
    }),
    h("p", { class: "dica" }, `Estoque disponível na obra: ${moeda(c.estoque_disponivel)}${!orcado ? " · Cadastre o orçamento por categoria em Dados da obra." : ""}`));

  const distribuicao = cartao("Distribuição dos custos realizados", null,
    rosca(c.categorias.map((x, i) => ({ nome: x.nome, valor: Number(x.realizado), cor: CORES[i] })),
      { centro: realizado >= 1e6 ? `${num(realizado / 1e6, 1)} mi` : realizado >= 1e3 ? `${num(realizado / 1e3, 0)} mil` : num(realizado, 0), sub: "R$ realizados" }),
    c.area_m2 ? h("p", { class: "dica" }, `Custo realizado: ${porM2(realizado)}`) : null);

  const resumo = cartao("Resumo de custos", null, barrasH([
    { nome: "Orçado", valor: orcado, cor: "#2f6fbf" },
    { nome: "Realizado", valor: realizado, cor: "#f2b33d" },
    { nome: "Saldo", valor: saldo, cor: saldo < 0 ? "#dc2626" : "#16a34a" },
  ]));

  const porEtapa = cartao("Custo por etapa", null, tabela([
    { t: "Etapa", v: (x) => `${x.numero}. ${x.nome}` },
    { t: "Material", v: (x) => moeda(x.material), classe: "num" },
    { t: "Mão de obra", v: (x) => moeda(x.mao_obra), classe: "num" },
    { t: "Energia", v: (x) => moeda(x.energia), classe: "num" },
    { t: "Total", v: (x) => h("strong", null, moeda(Number(x.material) + Number(x.mao_obra) + Number(x.energia))), classe: "num" },
  ], c.por_etapa));

  limpar(el,
    h("div", { class: "kpis" },
      kpi("Evolução física", `${r.progresso}%`, "média das etapas"),
      kpi("Custo realizado", moeda(realizado), orcado ? `${pctGasto}% do orçado` : "sem orçamento", pctGasto > 100 ? "vermelho" : "azul"),
      kpi("Saldo do orçamento", moeda(saldo), porM2(orcado), saldo < 0 ? "vermelho" : "verde"),
      kpi("Energia no mês", moeda(e.custo_mes), `${num(e.kwh_mes, 1)} kWh`)),
    tabelaCustos,
    h("div", { class: "duas", style: { marginBottom: "1rem" } }, distribuicao, resumo),
    h("div", { class: "duas largura-7-5" },
      h("div", { class: "pilha" }, etapas, porEtapa, energia),
      h("div", { class: "pilha" }, projeto, pendencias, alertas, local)));
}
