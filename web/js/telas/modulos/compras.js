import { sb, q, rpc, num, moeda, dataHora } from "../../sb.js";
import { h, limpar, secao, tabela, selo, modal, formulario, aviso, botao } from "../../ui.js";

const ST = { solicitado: ["Solicitado", "azul"], cotando: ["Cotando", "amarelo"], comprado: ["Comprado", "roxo"],
             entregue: ["Entregue na obra", "verde"], cancelado: ["Cancelado", "cinza"] };
const URG = { baixa: "Baixa", media: "Média", alta: "Alta" };

export async function render(ctx, el) {
  const obra = ctx.obra.id;
  const [reqs, itens, fornecedores] = await Promise.all([
    q(sb.from("requisicoes").select("*, usuarios!requisicoes_solicitante_id_fkey(nome_exibicao), requisicao_itens(*, itens(nome, unidade)), cotacoes(*, fornecedores(nome))")
      .eq("obra_id", obra).order("criado_em", { ascending: false })),
    q(sb.from("itens").select("id, nome, unidade").eq("ativo", true).neq("tipo", "ferramenta").order("nome")),
    ctx.gestor ? q(sb.from("fornecedores").select("*").order("nome")) : Promise.resolve([]),
  ]);
  const recarregar = () => render(ctx, el);
  const abertas = reqs.filter((r) => !["entregue", "cancelado"].includes(r.status));
  const fechadas = reqs.filter((r) => ["entregue", "cancelado"].includes(r.status));

  limpar(el,
    ctx.pode("compras") ? h("div", { class: "barra-acoes" },
      botao("+ Nova requisição", () => novaRequisicao(ctx, itens, recarregar)),
      ctx.gestor ? botao("Fornecedores", () => gerirFornecedores(fornecedores, recarregar), "sec") : null) : null,
    h("p", { class: "dica" }, "Fluxo: Solicitado → Cotando → Comprado → Entregue (entra no almoxarifado)."),
    secao(`Em aberto (${abertas.length})`, abertas.length ? abertas.map((r) => cartaoReq(ctx, r, itens, fornecedores, recarregar)) : h("p", { class: "vazio" }, "Nenhuma requisição em aberto.")),
    fechadas.length ? secao("Concluídas e canceladas", tabela([
      { t: "Data", v: (r) => dataHora(r.criado_em) },
      { t: "Itens", v: (r) => r.requisicao_itens.map(nomeLinha).join("; ") },
      { t: "Situação", v: (r) => selo(...ST[r.status]) },
      { t: "Total", v: (r) => moeda(totalReq(r)) },
    ], fechadas)) : null);
}

const nomeLinha = (l) => `${num(l.quantidade, 3)} ${l.itens?.unidade || ""} ${l.itens?.nome || l.descricao}`.trim();
const totalReq = (r) => r.requisicao_itens.reduce((s, l) => s + (l.valor_unitario || 0) * l.quantidade, 0);

function cartaoReq(ctx, r, itens, fornecedores, recarregar) {
  const g = ctx.gestor && ctx.pode("compras");
  return h("div", { class: "req" },
    h("div", { class: "linha" },
      h("strong", null, `${dataHora(r.criado_em)} · ${r.usuarios?.nome_exibicao}`),
      selo(...ST[r.status]), selo(`Urgência ${URG[r.urgencia]}`, r.urgencia === "alta" ? "vermelho" : "")),
    h("small", null, ctx.nomeEtapa(r.etapa_id), r.observacao ? ` · ${r.observacao}` : ""),
    tabela([
      { t: "Item", v: (l) => l.itens ? l.itens.nome : [l.descricao, " ", selo("sem vínculo", "amarelo")] },
      { t: "Qtd.", v: (l) => `${num(l.quantidade, 3)} ${l.itens?.unidade || ""}` },
      { t: "Valor unit.", v: (l) => l.valor_unitario === null ? "—" : moeda(l.valor_unitario) },
      g && r.status !== "entregue" ? { t: "", v: (l) => botao("Editar", () => editarLinha(l, itens, recarregar), "sec peq") } : null,
    ].filter(Boolean), r.requisicao_itens),
    r.cotacoes.length || g ? h("div", { class: "cotacoes" },
      h("strong", null, "Cotações"),
      tabela([
        { t: "Fornecedor", v: (c) => c.fornecedores?.nome },
        { t: "Total", v: (c) => moeda(c.valor_total) },
        { t: "Prazo", v: (c) => c.prazo_dias ? `${c.prazo_dias} dias` : "—" },
        { t: "", v: (c) => c.escolhida ? selo("Escolhida", "verde")
            : g ? botao("Escolher", async () => { await rpc("escolher_cotacao", { p_cotacao: c.id }); recarregar(); }, "sec peq") : null },
      ], r.cotacoes, { vazio: "Nenhuma cotação." })) : null,
    g ? h("div", { class: "acoes esquerda" },
      ["solicitado", "cotando"].includes(r.status) ? botao("+ Cotação", () => novaCotacao(r, fornecedores, recarregar), "sec peq") : null,
      r.status === "solicitado" ? botao("Marcar cotando", () => status(r, "cotando", recarregar), "sec peq") : null,
      ["solicitado", "cotando"].includes(r.status) ? botao("Marcar comprado", () => status(r, "comprado", recarregar), "peq") : null,
      r.status === "comprado" ? botao("Confirmar entrega na obra", async () => {
        await rpc("entregar_requisicao", { p_id: r.id }); aviso("Entregue! Itens lançados no almoxarifado."); recarregar();
      }, "peq") : null,
      botao("Cancelar", () => status(r, "cancelado", recarregar), "perigo peq")) : null);
}

async function status(r, novo, recarregar) {
  await rpc("mudar_status_requisicao", { p_id: r.id, p_status: novo });
  aviso("Situação atualizada."); recarregar();
}

function novaRequisicao(ctx, itens, recarregar) {
  const opItens = [["", "Item não cadastrado (descrever)"], ...itens.map((i) => [i.id, `${i.nome} (${i.unidade})`])];
  const linhas = h("div", { class: "linhas-req" });
  const addLinha = () => {
    const sel = h("select", { name: "item" }, opItens.map(([v, t]) => h("option", { value: v }, t)));
    const desc = h("input", { name: "descricao", placeholder: "Descrição (se não cadastrado)" });
    const qtd = h("input", { name: "qtd", type: "number", step: "0.001", min: "0.001", placeholder: "Qtd." });
    const rem = h("button", { type: "button", class: "sec peq", onclick: () => linha.remove() }, "×");
    const linha = h("div", { class: "linha-req" }, sel, desc, qtd, rem);
    linhas.append(linha);
  };
  addLinha();

  modal("Nova requisição de compra", (fechar) => {
    const form = formulario([
      { nome: "etapa_id", rotulo: "Etapa", tipo: "select", opcoes: [["", "—"], ...ctx.opcoesEtapas()] },
      { nome: "urgencia", rotulo: "Urgência", tipo: "select", valor: "media", opcoes: Object.entries(URG) },
      { nome: "observacao", rotulo: "Observação", tipo: "textarea", linhas: 2 },
    ], async (v) => {
      const itensReq = [...linhas.children].map((l) => ({
        item_id: l.querySelector("[name=item]").value || null,
        descricao: l.querySelector("[name=descricao]").value.trim() || null,
        quantidade: Number(l.querySelector("[name=qtd]").value),
      })).filter((x) => x.quantidade > 0 && (x.item_id || x.descricao));
      if (!itensReq.length) throw new Error("Adicione pelo menos um item com quantidade.");
      const r = await q(sb.from("requisicoes").insert({ ...v, obra_id: ctx.obra.id, solicitante_id: ctx.eu.id }).select().single());
      await q(sb.from("requisicao_itens").insert(itensReq.map((x) => ({ ...x, requisicao_id: r.id }))));
      fechar(); aviso("Requisição enviada."); recarregar();
    }, { botao: "Enviar requisição" });
    form.insertBefore(h("div", { class: "campo largo" }, h("label", null, "Itens"), linhas,
      h("button", { type: "button", class: "sec peq", onclick: addLinha }, "+ Linha")), form.lastChild);
    return form;
  }, { largo: true });
}

function editarLinha(l, itens, recarregar) {
  modal("Item da requisição", (fechar) => formulario([
    { nome: "item_id", rotulo: "Item do almoxarifado", tipo: "select", obrigatorio: true, valor: l.item_id,
      opcoes: [["", "Escolha…"], ...itens.map((i) => [i.id, `${i.nome} (${i.unidade})`])],
      dica: l.descricao ? `Pedido como: “${l.descricao}”. Cadastre no catálogo do Almoxarifado se não existir.` : null },
    { nome: "quantidade", rotulo: "Quantidade", tipo: "number", passo: "0.001", min: 0.001, valor: l.quantidade, obrigatorio: true },
    { nome: "valor_unitario", rotulo: "Valor unitário pago (R$)", tipo: "number", passo: "0.0001", min: 0, valor: l.valor_unitario },
  ], async (v) => {
    await q(sb.from("requisicao_itens").update(v).eq("id", l.id));
    fechar(); recarregar();
  }));
}

function novaCotacao(r, fornecedores, recarregar) {
  if (!fornecedores.length) throw new Error("Cadastre um fornecedor primeiro (botão Fornecedores).");
  modal("Nova cotação", (fechar) => formulario([
    { nome: "fornecedor_id", rotulo: "Fornecedor", tipo: "select", obrigatorio: true, opcoes: fornecedores.map((f) => [f.id, f.nome]) },
    { nome: "valor_total", rotulo: "Valor total (R$)", tipo: "number", passo: "0.01", min: 0, obrigatorio: true },
    { nome: "prazo_dias", rotulo: "Prazo de entrega (dias)", tipo: "number", min: 0 },
    { nome: "observacao", rotulo: "Observação" },
  ], async (v) => {
    await q(sb.from("cotacoes").insert({ ...v, requisicao_id: r.id }));
    if (r.status === "solicitado") await rpc("mudar_status_requisicao", { p_id: r.id, p_status: "cotando" });
    fechar(); recarregar();
  }));
}

function gerirFornecedores(fornecedores, recarregar) {
  modal("Fornecedores", (fechar) => [
    tabela([{ t: "Nome", v: (f) => f.nome }, { t: "Contato", v: (f) => f.contato || "" }, { t: "CNPJ/CPF", v: (f) => f.documento || "" }],
      fornecedores, { vazio: "Nenhum fornecedor." }),
    h("h3", null, "Novo fornecedor"),
    formulario([
      { nome: "nome", rotulo: "Nome", obrigatorio: true },
      { nome: "contato", rotulo: "Telefone / contato" },
      { nome: "documento", rotulo: "CNPJ ou CPF" },
    ], async (v) => { await q(sb.from("fornecedores").insert(v)); fechar(); aviso("Fornecedor cadastrado."); recarregar(); }, { botao: "Adicionar" }),
  ], { largo: true });
}
