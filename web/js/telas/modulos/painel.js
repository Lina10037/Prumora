import { rpc, moeda, num, dataHora } from "../../sb.js";
import { h, limpar, secao, barra, selo, tabela } from "../../ui.js";

export async function render(ctx, el) {
  const r = await rpc("resumo_obra", { p_obra: ctx.obra.id });
  const e = r.energia;
  const p = r.pendencias;

  const kpi = (rotulo, valor, sub) => h("div", { class: "kpi" }, h("small", null, rotulo), h("strong", null, valor), sub ? h("small", null, sub) : null);

  limpar(el,
    h("div", { class: "kpis" },
      kpi("Progresso físico", `${r.progresso}%`, "média das 5 etapas"),
      kpi("Potência agora", `${num(e.potencia_atual_w, 0)} W`, `${e.plugs.filter((x) => x.online).length} de ${e.plugs.length} tomadas online`),
      kpi("Energia no mês", `${num(e.kwh_mes, 1)} kWh`, moeda(e.custo_mes)),
      r.financeiro ? kpi("Gasto total", moeda(r.financeiro.gasto_total), `de ${moeda(r.financeiro.orcamento)} orçados`) : null),

    secao("Etapas", (r.etapas || []).map((et) => h("div", { class: "etapa-linha" },
      h("span", null, `${et.numero}. ${et.nome}`), barra(et.percentual), h("small", null, `${et.percentual}%`)))),

    r.financeiro ? secao("Orçamento x gasto real", (() => {
      const f = r.financeiro;
      const pct = f.orcamento > 0 ? Math.round((f.gasto_total / f.orcamento) * 100) : 0;
      return [
        barra(Math.min(pct, 100)),
        h("p", { class: pct > 100 ? "alerta" : "" }, `${pct}% do orçamento usado`),
        h("dl", { class: "dados" },
          h("dt", null, "Material"), h("dd", null, moeda(f.material)),
          h("dt", null, "Mão de obra"), h("dd", null, moeda(f.mao_de_obra)),
          h("dt", null, "Energia"), h("dd", null, moeda(f.energia)),
          h("dt", null, "Saldo"), h("dd", null, moeda(f.orcamento - f.gasto_total))),
      ];
    })()) : null,

    secao("Tomadas inteligentes", tabela([
      { t: "Tomada", v: (x) => x.nome },
      { t: "Status", v: (x) => x.online ? selo("Online", "verde") : selo("Offline", "cinza") },
      { t: "Estado", v: (x) => x.ligado === null ? "—" : x.ligado ? "Ligada" : "Desligada" },
      { t: "Potência", v: (x) => x.potencia_w === null ? "—" : `${num(x.potencia_w, 0)} W` },
      { t: "Última leitura", v: (x) => dataHora(x.ultima_leitura_em) },
    ], e.plugs, { vazio: "Nenhuma tomada cadastrada." })),

    secao("Pendências", h("ul", { class: "pendencias" },
      p.convites_pendentes !== null && p.convites_pendentes !== undefined
        ? h("li", null, h("a", { href: `#/obra/${ctx.obra.id}/equipe` }, `${p.convites_pendentes} convite(s) aguardando resposta`)) : null,
      h("li", null, h("a", { href: `#/obra/${ctx.obra.id}/almoxarifado` }, `${p.retiradas_pendentes} pedido(s) de retirada pendente(s)`)),
      h("li", null, h("a", { href: `#/obra/${ctx.obra.id}/compras` }, `${p.requisicoes_abertas} requisição(ões) de compra em aberto`)),
      h("li", null, h("a", { href: `#/obra/${ctx.obra.id}/ferramentas` }, `${p.ferramentas_emprestadas} ferramenta(s) emprestada(s)`)))),

    r.alertas_estoque.length ? secao("Estoque abaixo do mínimo", tabela([
      { t: "Item", v: (x) => x.item },
      { t: "Saldo", v: (x) => `${num(x.saldo, 3)} ${x.unidade}` },
      { t: "Mínimo", v: (x) => `${num(x.minimo, 3)} ${x.unidade}` },
    ], r.alertas_estoque)) : null);
}
