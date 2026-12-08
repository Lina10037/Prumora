import { sb, q, rpc, num, moeda, dataHora } from "../../sb.js";
import { h, limpar, secao, tabela, selo, modal, formulario, aviso, botao } from "../../ui.js";

const TIPOS_ITEM = [["consumivel", "Consumível"], ["epi", "EPI"], ["ferramenta", "Ferramenta (catálogo)"]];
const NOME_MOV = {
  entrada_compra: "Entrada (compra)", entrada_avulsa: "Entrada avulsa", saida_uso: "Saída para uso", devolucao: "Devolução",
  transferencia_saida: "Transferência (saída)", transferencia_entrada: "Transferência (entrada)", perda: "Perda/avaria",
  ajuste_mais: "Ajuste +", ajuste_menos: "Ajuste −", estorno: "Estorno",
};
const ST_RET = { pendente: ["Pendente", "azul"], aprovada: ["Aprovada", "verde"], recusada: ["Recusada", "vermelho"], cancelada: ["Cancelada", "cinza"] };

export async function render(ctx, el) {
  const obra = ctx.obra.id;
  const [itens, saldos, retiradas, movs] = await Promise.all([
    q(sb.from("itens").select("*").eq("ativo", true).neq("tipo", "ferramenta").order("nome")),
    q(sb.from("estoque_saldos").select("*, itens(nome, unidade, estoque_minimo, custo_medio, tipo)").eq("obra_id", obra)),
    q(sb.from("retiradas").select("*, itens(nome, unidade), usuarios!retiradas_solicitante_id_fkey(nome_exibicao)")
      .eq("obra_id", obra).order("criado_em", { ascending: false }).limit(100)),
    q(sb.from("movimentacoes").select("*, itens(nome, unidade), usuarios!movimentacoes_usuario_id_fkey(nome_exibicao)")
      .eq("obra_id", obra).order("criado_em", { ascending: false }).limit(100)),
  ]);
  const estornados = new Set(movs.filter((m) => m.estorno_de).map((m) => m.estorno_de));
  const recarregar = () => render(ctx, el);
  const pode = ctx.pode("almoxarifado");
  const opItens = itens.map((i) => [i.id, `${i.nome} (${i.unidade})`]);

  if (pode) ctx.fab({ texto: "Pedir retirada", icone: "almoxarifado", fn: () => pedir(ctx, "retirada", opItens, recarregar) });
  limpar(el,
    pode ? h("div", { class: "barra-acoes" },
      botao("Pedir retirada", () => pedir(ctx, "retirada", opItens, recarregar)),
      botao("Devolver sobra", () => pedir(ctx, "devolucao", opItens, recarregar), "sec"),
      ctx.gestor ? botao("Movimentar estoque", () => movimentar(ctx, opItens, recarregar), "sec") : null,
      ctx.gestor ? botao("Transferir p/ outra obra", () => transferir(ctx, opItens, recarregar), "sec") : null,
      ctx.gestor ? botao("Inventário", () => inventario(ctx, saldos, recarregar), "sec") : null) : null,

    secao("Saldo nesta obra", tabela([
      { t: "Item", v: (s) => s.itens.nome },
      { t: "Saldo", v: (s) => {
          const baixo = s.itens.estoque_minimo > 0 && s.quantidade < s.itens.estoque_minimo;
          return [`${num(s.quantidade, 3)} ${s.itens.unidade}`, baixo ? [" ", selo("abaixo do mínimo", "vermelho")] : null];
        } },
      { t: "Mínimo", v: (s) => `${num(s.itens.estoque_minimo, 3)}` },
      ctx.gestor ? { t: "Valor", v: (s) => moeda(s.quantidade * s.itens.custo_medio) } : null,
    ].filter(Boolean), saldos.filter((s) => Number(s.quantidade) !== 0 || s.itens.estoque_minimo > 0),
      { vazio: "Sem itens em estoque. O estoque entra pelas compras entregues ou por entrada avulsa." })),

    secao(ctx.gestor ? "Pedidos de retirada e devolução" : "Meus pedidos", tabela([
      { t: "Quando", v: (r) => dataHora(r.criado_em) },
      { t: "Quem", v: (r) => r.usuarios?.nome_exibicao },
      { t: "Pedido", v: (r) => `${r.tipo === "retirada" ? "Retirar" : "Devolver"} ${num(r.quantidade, 3)} ${r.itens.unidade} de ${r.itens.nome}` },
      { t: "Etapa", v: (r) => ctx.nomeEtapa(r.etapa_id) },
      { t: "Situação", v: (r) => { const [t, c] = ST_RET[r.status]; return [selo(t, c), r.observacao ? h("small", null, ` ${r.observacao}`) : null]; } },
      { t: "", v: (r) => r.status !== "pendente" ? null
          : ctx.gestor ? h("div", { class: "acoes-linha" },
              botao("Aprovar", async () => { await rpc("decidir_retirada", { p_id: r.id, p_aprovar: true }); aviso("Aprovado e lançado no estoque."); recarregar(); }, "peq"),
              botao("Recusar", () => recusarRetirada(r, recarregar), "sec peq"))
          : r.solicitante_id === ctx.eu.id ? botao("Cancelar", async () => { await rpc("cancelar_retirada", { p_id: r.id }); recarregar(); }, "sec peq") : null },
    ], retiradas, { vazio: "Nenhum pedido." })),

    ctx.gestor ? secao("Catálogo de itens",
      h("p", { class: "dica" }, "O catálogo é seu e vale para todas as suas obras."),
      botao("+ Novo item", () => editarItem(null, recarregar), "sec peq"),
      tabela([
        { t: "Item", v: (i) => i.nome },
        { t: "Tipo", v: (i) => TIPOS_ITEM.find((t) => t[0] === i.tipo)?.[1] },
        { t: "Unidade", v: (i) => i.unidade },
        { t: "Mínimo", v: (i) => num(i.estoque_minimo, 3) },
        { t: "Custo médio", v: (i) => moeda(i.custo_medio) },
        { t: "", v: (i) => botao("Editar", () => editarItem(i, recarregar), "sec peq") },
      ], itens)) : null,

    secao("Movimentações recentes", tabela([
      { t: "Quando", v: (m) => dataHora(m.criado_em) },
      { t: "Tipo", v: (m) => NOME_MOV[m.tipo] },
      { t: "Item", v: (m) => m.itens.nome },
      { t: "Qtd.", v: (m) => `${m.sinal > 0 ? "+" : "−"}${num(m.quantidade, 3)} ${m.itens.unidade}` },
      { t: "Etapa", v: (m) => ctx.nomeEtapa(m.etapa_id) },
      { t: "Por", v: (m) => m.usuarios?.nome_exibicao || "—" },
      { t: "Obs.", v: (m) => m.motivo || "" },
      ctx.gestor ? { t: "", v: (m) => (m.tipo === "estorno" || m.tipo.startsWith("transferencia") || estornados.has(m.id) || !pode) ? null
          : botao("Estornar", () => estornar(m, recarregar), "sec peq") } : null,
    ].filter(Boolean), movs)));
}

function pedir(ctx, tipo, opItens, recarregar) {
  modal(tipo === "retirada" ? "Pedir retirada de material" : "Devolver sobra ao almoxarifado", (fechar) => formulario([
    { nome: "item_id", rotulo: "Item", tipo: "select", obrigatorio: true, opcoes: [["", "Escolha…"], ...opItens] },
    { nome: "quantidade", rotulo: "Quantidade", tipo: "number", passo: "0.001", min: 0.001, obrigatorio: true },
    { nome: "etapa_id", rotulo: "Etapa", tipo: "select", opcoes: [["", "—"], ...ctx.opcoesEtapas()] },
    { nome: "observacao", rotulo: "Observação", tipo: "textarea", linhas: 2 },
  ], async (v) => {
    await q(sb.from("retiradas").insert({ ...v, tipo, obra_id: ctx.obra.id, solicitante_id: ctx.eu.id }));
    fechar(); aviso(ctx.gestor ? "Pedido criado. Aprove-o abaixo." : "Pedido enviado ao gestor."); recarregar();
  }, { botao: "Enviar pedido" }));
}

function recusarRetirada(r, recarregar) {
  modal("Recusar pedido", (fechar) => formulario([{ nome: "obs", rotulo: "Motivo", tipo: "textarea" }], async (v) => {
    await rpc("decidir_retirada", { p_id: r.id, p_aprovar: false, p_obs: v.obs });
    fechar(); recarregar();
  }, { botao: "Recusar" }));
}

function movimentar(ctx, opItens, recarregar) {
  modal("Movimentar estoque", (fechar) => formulario([
    { nome: "tipo", rotulo: "Tipo", tipo: "select", obrigatorio: true, opcoes: [
      ["entrada_avulsa", "Entrada avulsa (doação, sobra)"], ["saida_uso", "Saída para uso"],
      ["perda", "Perda ou avaria"], ["ajuste_mais", "Ajuste +"], ["ajuste_menos", "Ajuste −"]] },
    { nome: "item_id", rotulo: "Item", tipo: "select", obrigatorio: true, opcoes: [["", "Escolha…"], ...opItens] },
    { nome: "quantidade", rotulo: "Quantidade", tipo: "number", passo: "0.001", min: 0.001, obrigatorio: true },
    { nome: "custo", rotulo: "Custo unitário (entrada)", tipo: "number", passo: "0.01", min: 0 },
    { nome: "etapa_id", rotulo: "Etapa", tipo: "select", opcoes: [["", "—"], ...ctx.opcoesEtapas()] },
    { nome: "motivo", rotulo: "Motivo", tipo: "textarea", linhas: 2, dica: "Obrigatório para perda e ajustes." },
  ], async (v) => {
    await rpc("registrar_movimentacao", { p_obra: ctx.obra.id, p_item: v.item_id, p_tipo: v.tipo, p_quantidade: v.quantidade,
      p_custo: v.custo, p_etapa: v.etapa_id, p_motivo: v.motivo });
    fechar(); aviso("Movimentação registrada."); recarregar();
  }, { botao: "Registrar" }));
}

async function transferir(ctx, opItens, recarregar) {
  const obras = await q(sb.from("obras").select("id, nome").eq("gestor_id", ctx.eu.id).neq("id", ctx.obra.id).neq("status", "finalizada"));
  if (!obras.length) throw new Error("Você não tem outra obra ativa para transferir.");
  modal("Transferir para outra obra", (fechar) => formulario([
    { nome: "item", rotulo: "Item", tipo: "select", obrigatorio: true, opcoes: [["", "Escolha…"], ...opItens] },
    { nome: "destino", rotulo: "Obra de destino", tipo: "select", obrigatorio: true, opcoes: obras.map((o) => [o.id, o.nome]) },
    { nome: "quantidade", rotulo: "Quantidade", tipo: "number", passo: "0.001", min: 0.001, obrigatorio: true },
    { nome: "motivo", rotulo: "Observação" },
  ], async (v) => {
    await rpc("transferir_item", { p_item: v.item, p_origem: ctx.obra.id, p_destino: v.destino, p_quantidade: v.quantidade, p_motivo: v.motivo });
    fechar(); aviso("Transferido."); recarregar();
  }, { botao: "Transferir" }));
}

function inventario(ctx, saldos, recarregar) {
  if (!saldos.length) throw new Error("Não há itens com saldo nesta obra.");
  modal("Inventário físico", (fechar) => [
    h("p", { class: "dica" }, "Digite o que foi contado. As diferenças viram ajustes no estoque."),
    formulario(saldos.map((s) => ({
      nome: s.item_id, rotulo: `${s.itens.nome} (sistema: ${num(s.quantidade, 3)} ${s.itens.unidade})`,
      tipo: "number", passo: "0.001", min: 0, valor: s.quantidade,
    })), async (v) => {
      const contagens = Object.entries(v).filter(([, c]) => c !== null).map(([item_id, contado]) => ({ item_id, contado }));
      const n = await rpc("ajustar_inventario", { p_obra: ctx.obra.id, p_contagens: contagens });
      fechar(); aviso(n ? `${n} ajuste(s) lançado(s).` : "Tudo confere, nenhum ajuste."); recarregar();
    }, { botao: "Lançar inventário" }),
  ], { largo: true });
}

function editarItem(i, recarregar) {
  modal(i ? "Editar item" : "Novo item", (fechar) => formulario([
    { nome: "nome", rotulo: "Nome", obrigatorio: true, valor: i?.nome, placeholder: "Cimento CP-II 50kg" },
    { nome: "tipo", rotulo: "Tipo", tipo: "select", valor: i?.tipo || "consumivel", opcoes: TIPOS_ITEM },
    { nome: "unidade", rotulo: "Unidade", obrigatorio: true, valor: i?.unidade || "un", dica: "saco, m, m³, kg, rolo, un…" },
    { nome: "estoque_minimo", rotulo: "Estoque mínimo", tipo: "number", passo: "0.001", min: 0, valor: i?.estoque_minimo ?? 0 },
  ], async (v) => {
    v.estoque_minimo = v.estoque_minimo || 0;
    if (i) await q(sb.from("itens").update(v).eq("id", i.id));
    else await q(sb.from("itens").insert(v));
    fechar(); aviso("Item salvo."); recarregar();
  }));
}

function estornar(m, recarregar) {
  modal("Estornar movimentação", (fechar) => [
    h("p", null, `${NOME_MOV[m.tipo]} de ${num(m.quantidade, 3)} ${m.itens.unidade} de ${m.itens.nome}. O estorno lança o movimento contrário; nada é apagado.`),
    formulario([{ nome: "motivo", rotulo: "Motivo", obrigatorio: true }], async (v) => {
      await rpc("estornar_movimentacao", { p_id: m.id, p_motivo: v.motivo });
      fechar(); aviso("Estornado."); recarregar();
    }, { botao: "Estornar" }),
  ]);
}
