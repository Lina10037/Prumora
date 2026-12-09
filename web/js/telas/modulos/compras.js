import { sb, q, rpc, num, moeda, data, dataHora, hoje, enviarImagem, urlsAssinadas } from "../../sb.js";
import { h, limpar, tabela, selo, modal, formulario, aviso, botao, confirmar } from "../../ui.js";
import { icone } from "../../icones.js";
import { FORMAS_COMPRA, nomeFormaCompra, FORMAS_PARCELADAS, FORMAS_A_VISTA, numReq } from "../../constantes.js";
import { botaoLer, lerChaveNF, formatarChave, soNumeros } from "../../codigos.js";
import { acharPorCodigo } from "./almoxarifado.js";

const ST = {
  solicitado: ["Solicitado", "azul"], cotando: ["Em orçamento", "amarelo"], aprovado: ["Aprovado", "roxo"],
  comprado: ["Comprado · entrega prevista", "escuro"], entregue: ["Recebido na obra", "verde"], cancelado: ["Cancelado", "cinza"],
};
const URG = { baixa: "Baixa", media: "Média", alta: "Alta" };
const PASSOS = [["solicitado", "Solicitado"], ["cotando", "Orçamento"], ["aprovado", "Aprovado"], ["comprado", "Comprado"], ["entregue", "Recebido"]];
let segmento = null;

/** Diferença em verde: "+2" / "−1" */
function ajuste(base, novo, unidade = "") {
  if (base === null || base === undefined || novo === null || novo === undefined) return null;
  const d = Number(novo) - Number(base);
  if (Math.abs(d) < 0.0005) return null;
  return h("span", { class: "ajuste", title: "Ajuste de quantidade" }, `${d > 0 ? "+" : "−"}${num(Math.abs(d), 3)} ${unidade}`.trim());
}

export async function render(ctx, el) {
  const obra = ctx.obra.id;
  const fin = ctx.gestor || ctx.financeiro;
  const [reqs, itens, fornecedores, recebimentos, creditos, parcelas] = await Promise.all([
    q(sb.from("requisicoes").select("*, solicitante:usuarios!requisicoes_solicitante_id_fkey(nome_exibicao), comprador:usuarios!requisicoes_comprador_id_fkey(nome_exibicao), fornecedores(nome, documento), requisicao_itens(*, itens(nome, unidade, codigo)), cotacoes(*, fornecedores(nome), cotacao_itens(*))")
      .eq("obra_id", obra).order("criado_em", { ascending: false })),
    q(sb.from("itens").select("id, nome, unidade, codigo, situacao, codigos_barras").eq("ativo", true).neq("tipo", "ferramenta").order("nome")),
    fin ? q(sb.from("fornecedores").select("*").order("nome")) : Promise.resolve([]),
    q(sb.from("recebimentos").select("*, usuarios(nome_exibicao)").eq("obra_id", obra)),
    fin ? q(sb.from("creditos_fornecedor").select("fornecedor_id, valor")) : Promise.resolve([]),
    fin ? q(sb.from("parcelas_compra").select("*").eq("obra_id", obra).order("numero")) : Promise.resolve([]),
  ]);
  const saldos = {};
  for (const c of creditos) saldos[c.fornecedor_id] = (saldos[c.fornecedor_id] || 0) + Number(c.valor);
  fornecedores.forEach((f) => { f.saldo_credito = saldos[f.id] || 0; });
  const parcelasDe = (id) => parcelas.filter((p) => p.requisicao_id === id);
  const notas = await urlsAssinadas("notas", recebimentos.map((r) => r.nota_foto));
  const recDe = (id) => recebimentos.find((r) => r.requisicao_id === id);
  const recarregar = () => render(ctx, el);

  const paraReceber = (r) => r.status === "comprado" || (r.status === "aprovado" && r.modalidade === "profissional");
  const grupos = {
    requisicoes: { t: "Requisições", f: (r) => ["solicitado", "cotando"].includes(r.status) },
    aprovadas: { t: "Aprovadas", f: (r) => r.status === "aprovado" && r.modalidade === "fornecedor" },
    entregas: { t: ctx.gestor ? "Entregas previstas" : "Para receber", f: paraReceber },
    historico: { t: "Recebidas e encerradas", f: (r) => ["entregue", "devolvido", "cancelado"].includes(r.status) },
  };
  if (!ctx.gestor) delete grupos.aprovadas;
  if (!segmento || !grupos[segmento]) segmento = reqs.some(grupos.entregas.f) ? "entregas" : "requisicoes";
  const lista = reqs.filter(grupos[segmento].f)
    .sort((a, b) => segmento === "entregas" ? String(a.previsao_entrega || "9").localeCompare(String(b.previsao_entrega || "9")) : 0);

  if (ctx.pode("compras")) ctx.fab({ texto: "Requisição", icone: "mais", fn: () => novaRequisicao(ctx, itens, recarregar) });
  limpar(el,
    h("div", { class: "titulo-linha" },
      h("div", null, h("h2", { style: { margin: 0 } }, "Compras e recebimento de material"),
        h("small", null, "Todo material entra no sistema com requisição aprovada e foto da nota fiscal.")),
      h("div", { class: "acoes-linha" },
        ctx.pode("compras") ? h("button", { class: "ouro", onclick: () => novaRequisicao(ctx, itens, recarregar) }, icone("mais"), "Nova requisição") : null,
        ctx.gestor ? h("a", { href: `#/obra/${ctx.obra.id}/fornecedores`, class: "botao-link" }, "Fornecedores e preços") : null)),
    !ctx.gestor ? h("div", { class: "aviso-compra" }, icone("nota"),
      h("span", null, "Precisa comprar na loja com dinheiro da obra? Abra uma requisição. Quando o gestor aprovar para você, ela aparece em ",
        h("strong", null, "Para receber"), ". Depois da compra, tire foto da nota fiscal e confirme as quantidades.")) : null,
    h("div", { class: "segmentos" }, Object.entries(grupos).map(([k, g]) => {
      const n = reqs.filter(g.f).length;
      return h("button", { type: "button", class: k === segmento ? "ativa" : "", onclick: () => { segmento = k; recarregar(); } },
        g.t, n && k !== "historico" ? h("span", { class: "badge" }, n) : null);
    })),
    lista.length ? lista.map((r) => cartaoReq(ctx, r, { itens, fornecedores, rec: recDe(r.id), notas, recarregar, parcelas: parcelasDe(r.id) }))
      : h("div", { class: "cartao vazio" }, {
          requisicoes: "Nenhuma requisição aguardando aprovação.",
          aprovadas: "Nenhuma compra aprovada aguardando o pedido ao fornecedor.",
          entregas: ctx.gestor ? "Nenhuma entrega prevista." : "Nada para receber agora.",
          historico: "Nenhuma compra recebida ainda.",
        }[segmento]));
}

function fluxo(status) {
  if (status === "cancelado") return h("div", { class: "fluxo" }, h("span", { class: "atual" }, "Cancelado"));
  const idx = PASSOS.findIndex(([k]) => k === status);
  return h("div", { class: "fluxo" }, PASSOS.map(([k, t], i) => h("span", { class: i < idx ? "feito" : i === idx ? "atual" : "" }, t)));
}

function cartaoReq(ctx, r, { itens, fornecedores, rec, notas, recarregar, parcelas = [] }) {
  const g = ctx.gestor && ctx.pode("compras");
  const podeReceber = ctx.pode("compras") && (r.status === "comprado" ||
    (r.status === "aprovado" && r.modalidade === "profissional" && (ctx.gestor || r.comprador_id === ctx.eu.id)));
  const total = r.requisicao_itens.reduce((s, l) => s + (l.valor_unitario || 0) * (l.quantidade_recebida ?? l.quantidade_aprovada ?? l.quantidade), 0);
  const fin = ctx.gestor || ctx.financeiro;

  return h("article", { class: "req" },
    h("div", { class: "req-topo" },
      h("div", null,
        h("div", { class: "titulo" }, h("code", null, numReq(r.numero)), ` Requisição de ${r.solicitante?.nome_exibicao || "—"}`),
        h("small", null, `${dataHora(r.criado_em)} · ${ctx.nomeEtapa(r.etapa_id)}${r.observacao ? " · " + r.observacao : ""}`)),
      h("div", { class: "acoes-linha" }, selo(...ST[r.status]), selo(`Urgência ${URG[r.urgencia]}`, r.urgencia === "alta" ? "vermelho" : "cinza"))),
    fluxo(r.status),
    r.modalidade ? h("div", { class: "aviso-compra" }, icone(r.modalidade === "profissional" ? "compras" : "caminhao"),
      h("span", null, r.modalidade === "profissional"
        ? [h("strong", null, `${r.comprador?.nome_exibicao || "Profissional"} autorizado a comprar na loja`), r.valor_aprovado && (fin || r.comprador_id === ctx.eu.id) ? ` · limite ${moeda(r.valor_aprovado)}` : ""]
        : [h("strong", null, `Fornecedor: ${r.fornecedores?.nome || "a definir"}`), r.valor_aprovado && fin ? ` · ${moeda(r.valor_aprovado)}` : ""],
        r.previsao_entrega ? ` · entrega prevista ${data(r.previsao_entrega)}` : "")) : null,
    r.pagamento_forma && (fin || r.comprador_id === ctx.eu.id) ? h("div", { class: "aviso-compra" }, icone("dinheiro"),
      h("span", null, h("strong", null, `Pagamento: ${nomeFormaCompra(r.pagamento_forma)}`),
        FORMAS_PARCELADAS.includes(r.pagamento_forma) ? ` em ${r.parcelas}x` : "",
        fin && r.juros ? ` · juros ${moeda(r.valor_juros)}` : fin && FORMAS_PARCELADAS.includes(r.pagamento_forma) ? " · sem juros" : "",
        fin && Number(r.credito_usado) > 0 && r.pagamento_forma !== "credito_loja" ? ` · ${moeda(r.credito_usado)} do crédito na loja` : "",
        fin && parcelas.length && !FORMAS_A_VISTA.includes(r.pagamento_forma)
          ? ` · ${parcelas.filter((p) => p.pago_em).length} de ${parcelas.length} parcela(s) paga(s)` : "",
        r.pagamento_obs ? ` · ${r.pagamento_obs}` : "")) : null,
    r.status === "devolvido" ? h("div", { class: "aviso-compra" }, icone("alerta"), h("span", null, h("strong", null, "Compra devolvida ao fornecedor: "), r.devolucao_motivo || "")) : null,
    tabela([
      { t: "Item", v: (l) => l.itens ? [h("code", null, l.itens.codigo), ` ${l.itens.nome}`] : [l.descricao, " ", selo(r.status === "entregue" ? "novo no almoxarifado" : "sem vínculo", "amarelo")] },
      { t: "Solicitado", v: (l) => `${num(l.quantidade, 3)} ${l.itens?.unidade || l.unidade || ""}`, classe: "num" },
      { t: "Aprovado", v: (l) => l.quantidade_aprovada === null ? "—"
          : h("span", { class: "qtd-linha" }, `${num(l.quantidade_aprovada, 3)}`, ajuste(l.quantidade, l.quantidade_aprovada, l.itens?.unidade)), classe: "num" },
      { t: "Recebido", v: (l) => l.quantidade_recebida === null ? "—"
          : h("span", { class: "qtd-linha" }, `${num(l.quantidade_recebida, 3)}`, ajuste(l.quantidade_aprovada ?? l.quantidade, l.quantidade_recebida, l.itens?.unidade)), classe: "num" },
      fin ? { t: "Valor unit.", v: (l) => l.valor_unitario === null ? "—" : moeda(l.valor_unitario), classe: "num" } : null,
    ].filter(Boolean), r.requisicao_itens, { rodape: total && fin ? ["Total", "", "", "", h("strong", null, moeda(total))] : null }),
    r.cotacoes.length && fin ? h("div", null, h("h3", null, "Orçamentos"), tabela([
      { t: "Fornecedor", v: (c) => c.fornecedores?.nome },
      { t: "Total", v: (c) => moeda(c.valor_total), classe: "num" },
      { t: "Prazo", v: (c) => c.prazo_dias ? `${c.prazo_dias} dias` : "—" },
      { t: "", v: (c) => c.escolhida ? selo("Escolhido", "verde") : c.observacao || "" },
    ], r.cotacoes)) : null,
    rec ? h("div", { class: "aviso-compra", style: { background: "var(--verde-claro)", borderColor: "#86efac", color: "#14532d" } }, icone("nota"),
      h("span", null, h("strong", null, `Recebido por ${rec.usuarios?.nome_exibicao} em ${dataHora(rec.recebido_em)}`),
        ` · NF ${rec.nota_numero || "s/n"}`, rec.nota_chave ? h("span", { class: "chave-nf", title: "Chave de acesso" }, ` · ${formatarChave(rec.nota_chave)}`) : "", rec.valor_nota ? ` · ${moeda(rec.valor_nota)}` : "", " · ",
        notas[rec.nota_foto] ? h("a", { href: notas[rec.nota_foto], target: "_blank", rel: "noopener" }, "ver nota fiscal") : "nota anexada",
        rec.observacao ? ` · ${rec.observacao}` : "")) : null,
    h("div", { class: "acoes esquerda" },
      g && ["solicitado", "cotando"].includes(r.status) ? botao("Aprovar orçamento", () => aprovar(ctx, r, itens, fornecedores, recarregar), "verde") : null,
      g && ["solicitado", "cotando"].includes(r.status) ? botao("Comparar fornecedores", () => comparar(ctx, r, itens, fornecedores, recarregar), "sec") : null,
      g && ["solicitado", "cotando"].includes(r.status) ? botao("+ Orçamento", () => novaCotacao(r, fornecedores, recarregar), "sec") : null,
      (g && ["solicitado", "cotando"].includes(r.status)) || (r.status === "solicitado" && r.solicitante_id === ctx.eu.id)
        ? botao("Editar", () => editarRequisicao(ctx, r, itens, recarregar), "sec") : null,
      g && r.status === "entregue" ? botao("Devolver compra", () => devolverCompra(ctx, r, recarregar), "sec") : null,
      fin && ["aprovado", "comprado", "entregue"].includes(r.status) ? botao("Pagamento", () => editarPagamento(r, fornecedores, rec, recarregar), "sec") : null,
      g && r.status === "aprovado" && r.modalidade === "fornecedor" ? botao("Registrar compra", () => registrarCompra(r, fornecedores, recarregar)) : null,
      podeReceber ? botao(r.modalidade === "profissional" && r.status === "aprovado" ? "Registrar compra e nota fiscal" : "Receber material",
        () => receber(ctx, r, recarregar), "ouro") : null,
      (g && ["solicitado", "cotando", "aprovado", "comprado"].includes(r.status)) || (r.status === "solicitado" && r.solicitante_id === ctx.eu.id)
        ? botao("Cancelar", async () => {
            if (!(await confirmar("Cancelar esta requisição?", { perigo: true, ok: "Cancelar requisição" }))) return;
            await rpc("mudar_status_requisicao", { p_id: r.id, p_status: "cancelado" }); recarregar();
          }, "sec") : null,
      g && !["entregue", "devolvido"].includes(r.status) ? botao("Apagar", async () => {
        if (!(await confirmar("Apagar esta requisição de vez?", { perigo: true, ok: "Apagar" }))) return;
        await q(sb.from("requisicoes").delete().eq("id", r.id)); aviso("Requisição apagada."); recarregar();
      }, "fantasma") : null));
}

// ---------- nova requisição ----------
function novaRequisicao(ctx, itens, recarregar) {
  const opItens = [["", "Material novo (descrever)"], ...itens.filter((i) => i.situacao !== "parado").map((i) => [i.id, `${i.codigo} · ${i.nome} (${i.unidade})`])];
  const linhas = h("div", { class: "linhas-req" });
  const addLinha = () => {
    const linha = h("div", { class: "linha-req" },
      h("select", { name: "item" }, opItens.map(([v, t]) => h("option", { value: v }, t))),
      h("input", { name: "descricao", placeholder: "Descrição (se for novo)" }),
      h("input", { name: "unidade", placeholder: "Unid. (saco, m³…)" }),
      h("input", { name: "qtd", type: "number", step: "0.001", min: "0.001", placeholder: "Qtd.", inputmode: "decimal" }),
      h("button", { type: "button", class: "sec peq", onclick: () => linha.remove(), "aria-label": "Remover linha" }, "×"));
    linhas.append(linha);
  };
  addLinha();

  const porCodigo = (cod) => {
    const i = acharPorCodigo(itens, cod);
    if (!i) return aviso(`Código ${cod} não cadastrado. Escolha o material pelo nome ou descreva.`, "erro");
    let vazia = [...linhas.children].find((l) => !l.querySelector("[name=item]").value && !l.querySelector("[name=descricao]").value);
    if (!vazia) { addLinha(); vazia = linhas.lastChild; }
    vazia.querySelector("[name=item]").value = i.id;
    vazia.querySelector("[name=qtd]").focus();
  };
  modal("Nova requisição de compra", (fechar) => {
    const form = formulario([
      { nome: "etapa_id", rotulo: "Etapa / subetapa", tipo: "select", opcoes: [["", "—"], ...ctx.opcoesEtapas()] },
      { nome: "urgencia", rotulo: "Urgência", tipo: "select", valor: "media", opcoes: Object.entries(URG) },
      { nome: "observacao", rotulo: "Observação", tipo: "textarea", linhas: 2, placeholder: "Ex.: posso comprar na loja da esquina" },
    ], async (v) => {
      const itensReq = [...linhas.children].map((l) => ({
        item_id: l.querySelector("[name=item]").value || null,
        descricao: l.querySelector("[name=descricao]").value.trim() || null,
        unidade: l.querySelector("[name=unidade]").value.trim() || null,
        quantidade: Number(l.querySelector("[name=qtd]").value.replace(",", ".")),
      })).filter((x) => x.quantidade > 0 && (x.item_id || x.descricao));
      if (!itensReq.length) throw new Error("Adicione pelo menos um item com quantidade.");
      const r = await q(sb.from("requisicoes").insert({ ...v, obra_id: ctx.obra.id, solicitante_id: ctx.eu.id }).select("id").single());
      await q(sb.from("requisicao_itens").insert(itensReq.map((x) => ({ ...x, requisicao_id: r.id }))));
      fechar(); aviso("Requisição enviada ao gestor."); segmento = "requisicoes"; recarregar();
    }, { botao: "Enviar requisição" });
    form.insertBefore(h("div", { class: "campo largo" }, h("label", null, "Itens"), linhas,
      h("div", { class: "acoes-linha" }, h("button", { type: "button", class: "sec peq", onclick: addLinha }, "+ Linha"),
        botaoLer(porCodigo, "Escanear material"))), form.lastChild);
    return form;
  }, { largo: true });
}

// ---------- aprovação do orçamento ----------
function aprovar(ctx, r, itens, fornecedores, recarregar, pre = {}) {
  const linhas = r.requisicao_itens.map((l) => {
    const sel = h("select", null, [["", l.item_id ? "Vincular ao catálogo…" : "Criar no almoxarifado ao receber"], ...itens.map((i) => [i.id, `${i.codigo} · ${i.nome} (${i.unidade})`])]
      .map(([v, t]) => h("option", { value: v, selected: v === (l.item_id || "") }, t)));
    const qa = h("input", { type: "number", step: "0.001", min: "0.001", value: l.quantidade_aprovada ?? l.quantidade, inputmode: "decimal", required: true });
    const vu = h("input", { type: "number", step: "0.0001", min: "0", value: pre.precos?.[l.id] ?? l.valor_unitario ?? "", placeholder: "R$ unit.", inputmode: "decimal" });
    const dif = h("span");
    const atualizar = () => { limpar(dif, ajuste(l.quantidade, qa.value === "" ? null : Number(qa.value), l.itens?.unidade)); calcTotal(); };
    qa.addEventListener("input", atualizar); vu.addEventListener("input", () => calcTotal());
    return { l, sel, qa, vu, dif, atualizar };
  });
  const total = h("strong", null, "R$ 0,00");
  function calcTotal() { total.textContent = moeda(linhas.reduce((s, x) => s + Number(x.qa.value || 0) * Number(x.vu.value || 0), 0)); pag?.atualizar(); }

  const modalidade = h("select", null, [["fornecedor", "Fornecedor entrega na obra"], ["profissional", "Profissional compra na loja (dinheiro da obra)"]]
    .map(([v, t]) => h("option", { value: v }, t)));
  const comprador = h("select", null, [["", "Escolha…"], ...ctx.membrosAtivos.map((m) => [m.usuario_id, `${m.usuarios.nome_exibicao} (${m.funcao})`])]
    .map(([v, t]) => h("option", { value: v, selected: v === r.solicitante_id }, t)));
  const fornecedor = h("select", null, [["", "—"], ...fornecedores.filter((f) => f.ativo !== false).map((f) => [f.id, f.nome])].map(([v, t]) => h("option", { value: v, selected: v === (pre.fornecedor_id || "") }, t)));
  const cotacao = h("select", null, [["", "Nenhum (usar valores acima)"], ...r.cotacoes.map((c) => [c.id, `${c.fornecedores?.nome} · ${moeda(c.valor_total)}`])]
    .map(([v, t]) => h("option", { value: v }, t)));
  const previsao = h("input", { type: "date" });
  const campoComprador = h("div", { class: "campo" }, h("label", null, "Quem vai comprar"), comprador);
  const campoFornecedor = h("div", { class: "campo" }, h("label", null, "Fornecedor"), fornecedor);
  const trocar = () => { campoComprador.hidden = modalidade.value !== "profissional"; campoFornecedor.hidden = modalidade.value !== "fornecedor"; pag.atualizar(); };
  modalidade.addEventListener("change", trocar);
  const totalNum = () => linhas.reduce((s, x) => s + Number(x.qa.value || 0) * Number(x.vu.value || 0), 0);
  const pag = blocoPagamento({ total: totalNum, fornecedor: () => fornecedores.find((f) => f.id === fornecedor.value) });
  fornecedor.addEventListener("change", () => pag.atualizar());

  modal("Aprovar orçamento e compra", (fechar) => {
    const btn = h("button", { type: "submit", class: "verde" }, icone("check"), "Aprovar compra");
    const form = h("form", { class: "pilha", onsubmit: async (ev) => {
      ev.preventDefault();
      btn.disabled = true;
      try {
        if (modalidade.value === "profissional" && !comprador.value) throw new Error("Escolha quem vai comprar.");
        const pagamento = pag.ler();
        await rpc("aprovar_requisicao", {
          p_id: r.id, p_modalidade: modalidade.value,
          p_itens: linhas.map((x) => ({ id: x.l.id, item_id: x.sel.value || null, quantidade_aprovada: Number(x.qa.value), valor_unitario: x.vu.value === "" ? null : Number(x.vu.value) })),
          p_comprador: modalidade.value === "profissional" ? comprador.value : null,
          p_fornecedor: fornecedor.value || null, p_previsao: previsao.value || null, p_cotacao: cotacao.value || null,
          p_pagamento: pagamento,
        });
        fechar(); aviso(modalidade.value === "profissional" ? "Compra autorizada. O profissional foi avisado." : "Orçamento aprovado. Registre a compra quando fizer o pedido.");
        segmento = modalidade.value === "profissional" ? "entregas" : "aprovadas"; recarregar();
      } catch (e) { aviso(e.message, "erro"); } finally { btn.disabled = false; }
    } },
      h("p", { class: "dica" }, "Ajuste as quantidades se for comprar diferente do pedido: a diferença aparece em verde para todos."),
      pre.ultimo ? h("div", { class: "aviso-compra" }, icone("caminhao"), h("span", null, "Última compra destes materiais: ", h("strong", null, pre.ultimo.nome), ` em ${data(pre.ultimo.data)}.`)) : null,
      h("div", { class: "tabela-rolagem" }, h("table", { class: "responsiva" },
        h("thead", null, h("tr", null, ["Pedido", "Item do almoxarifado", "Qtd. aprovada", "Valor unit.", ""].map((t) => h("th", null, t)))),
        h("tbody", null, linhas.map((x) => h("tr", null,
          h("td", { "data-t": "Pedido" }, h("span", { class: "celula" }, `${num(x.l.quantidade, 3)} ${x.l.itens?.unidade || ""} ${x.l.itens?.nome || x.l.descricao}`)),
          h("td", { "data-t": "Item" }, x.sel),
          h("td", { "data-t": "Qtd. aprovada" }, x.qa),
          h("td", { "data-t": "Valor unit." }, x.vu),
          h("td", { "data-t": "" }, x.dif)))))),
      h("div", { class: "linha" }, h("span", null, "Total aprovado"), total),
      h("div", { class: "form" },
        h("div", { class: "campo" }, h("label", null, "Como será a compra"), modalidade),
        campoComprador, campoFornecedor,
        r.cotacoes.length ? h("div", { class: "campo" }, h("label", null, "Orçamento escolhido"), cotacao) : null,
        h("div", { class: "campo" }, h("label", null, "Entrega / compra prevista"), previsao)),
      pag.el,
      h("div", { class: "acoes" }, btn));
    linhas.forEach((x) => x.atualizar());
    trocar();
    return form;
  }, { largo: true });
}

function registrarCompra(r, fornecedores, recarregar) {
  modal("Registrar compra no fornecedor", (fechar) => formulario([
    { nome: "fornecedor", rotulo: "Fornecedor", tipo: "select", valor: r.fornecedor_id, opcoes: [["", "—"], ...fornecedores.map((f) => [f.id, f.nome])] },
    { nome: "previsao", rotulo: "Entrega prevista", tipo: "date", obrigatorio: true, valor: r.previsao_entrega || hoje() },
  ], async (v) => {
    await rpc("registrar_compra", { p_id: r.id, p_previsao: v.previsao, p_fornecedor: v.fornecedor || null });
    fechar(); aviso("Compra registrada. Agora aparece em Entregas previstas."); segmento = "entregas"; recarregar();
  }, { botao: "Confirmar compra" }));
}

// ---------- recebimento com nota fiscal ----------
function receber(ctx, r, recarregar) {
  let arquivo = null;
  const preview = h("div");
  const inputFoto = h("input", { type: "file", accept: "image/*,application/pdf", capture: "environment" });
  const rotuloFoto = h("label", { class: "botao-foto" }, inputFoto, icone("camera", { tam: 32 }),
    h("span", null, "Tirar foto da nota fiscal"), h("small", null, "Obrigatório para o material entrar no sistema"));
  inputFoto.addEventListener("change", () => {
    arquivo = inputFoto.files[0] || null;
    rotuloFoto.classList.toggle("ok", !!arquivo);
    rotuloFoto.querySelector("span").textContent = arquivo ? "Nota fiscal anexada ✓ (toque para trocar)" : "Tirar foto da nota fiscal";
    limpar(preview, arquivo && arquivo.type.startsWith("image/") ? h("img", { class: "nota-preview", src: URL.createObjectURL(arquivo), alt: "Prévia da nota fiscal" }) : null);
  });

  const linhas = r.requisicao_itens.map((l) => {
    const esperado = l.quantidade_aprovada ?? l.quantidade;
    const inp = h("input", { type: "number", step: "0.001", min: "0", value: esperado, inputmode: "decimal", required: true });
    const dif = h("span");
    const atualizar = () => limpar(dif, ajuste(esperado, inp.value === "" ? null : Number(inp.value), l.itens?.unidade));
    inp.addEventListener("input", atualizar);
    return { l, esperado, inp, dif, atualizar };
  });
  const numero = h("input", { placeholder: "Número da nota", inputmode: "numeric" });
  let chave = null;
  const infoNF = h("div");
  const lerNF = (texto) => {
    const nf = lerChaveNF(texto);
    if (!nf) return aviso("Isso não é o código da nota fiscal. Leia o código de barras grande do DANFE ou o QR Code do cupom.", "erro");
    chave = nf.chave; numero.value = nf.numero;
    const docForn = soNumeros(r.fornecedores?.documento);
    const outroEmitente = docForn.length === 14 && docForn !== nf.cnpj;
    limpar(infoNF, h("div", { class: "nf-lida" + (!nf.valida || outroEmitente ? " atencao" : "") },
      h("strong", null, `${nf.modelo} nº ${nf.numero} · série ${nf.serie} · ${nf.uf} · ${nf.mes}`),
      h("span", null, `Emitente CNPJ ${nf.cnpjFormatado}`),
      h("span", { class: "chave-nf" }, formatarChave(nf.chave)),
      !nf.valida ? h("small", null, "⚠ O dígito da chave não confere. Leia de novo para garantir.") : null,
      outroEmitente ? h("small", null, `⚠ O CNPJ da nota é diferente do fornecedor ${r.fornecedores?.nome}. Confira se é a nota certa.`) : null));
  };
  const valor = h("input", { type: "number", step: "0.01", min: "0", placeholder: "Valor total da nota (R$)", inputmode: "decimal" });
  const obs = h("textarea", { rows: 2, placeholder: "Observação (ex.: 1 saco rasgado)" });

  modal(r.modalidade === "profissional" && r.status === "aprovado" ? "Registrar compra e nota fiscal" : "Receber material", (fechar) => {
    const btn = h("button", { type: "submit", class: "verde" }, icone("check"), "Confirmar recebimento");
    const form = h("form", { class: "pilha", onsubmit: async (ev) => {
      ev.preventDefault();
      btn.disabled = true; btn.textContent = "Enviando…";
      try {
        if (!arquivo) throw new Error("Tire a foto da nota fiscal antes de confirmar.");
        if (arquivo.size > 10 * 1024 * 1024) throw new Error("A foto passa de 10 MB.");
        if (chave) {
          const { data: ja } = await sb.from("recebimentos").select("id").eq("nota_chave", chave).limit(1);
          if (ja?.length && !(await confirmar("Esta nota fiscal já foi lançada em outro recebimento desta obra. Lançar de novo?", { ok: "Lançar mesmo assim" }))) {
            btn.disabled = false; btn.replaceChildren(icone("check"), "Confirmar recebimento"); return;
          }
        }
        const caminho = await enviarImagem("notas", `${ctx.obra.id}/${hoje().slice(0, 7)}`, arquivo);
        await rpc("receber_requisicao", {
          p_id: r.id, p_nota_foto: caminho,
          p_itens: linhas.map((x) => ({ id: x.l.id, quantidade: Number(x.inp.value) })),
          p_nota_numero: numero.value || null, p_valor_nota: valor.value === "" ? null : Number(valor.value), p_obs: obs.value || null,
          p_nota_chave: chave,
        });
        fechar(); aviso("Material recebido e lançado no almoxarifado."); segmento = "historico"; recarregar();
      } catch (e) { aviso(e.message, "erro"); btn.disabled = false; btn.replaceChildren(icone("check"), "Confirmar recebimento"); }
    } },
      rotuloFoto, preview,
      h("div", { class: "acoes-linha" }, botaoLer(lerNF, "Ler código da nota fiscal",
        { titulo: "Código da nota fiscal", dica: "Leia o código de barras grande do DANFE (NF-e) ou o QR Code do cupom (NFC-e). Preenche o número e confere o fornecedor." })),
      infoNF,
      h("div", { class: "form" },
        h("div", { class: "campo" }, h("label", null, "Número da nota"), numero),
        h("div", { class: "campo" }, h("label", null, "Valor total da nota"), valor)),
      h("h3", { style: { margin: ".3rem 0 0" } }, "Confira as quantidades recebidas"),
      h("p", { class: "dica", style: { margin: 0 } }, "Se veio diferente do aprovado, corrija: o ajuste aparece em verde."),
      h("div", { class: "tabela-rolagem" }, h("table", { class: "responsiva tabela-receb" },
        h("thead", null, h("tr", null, ["Item", "Aprovado", "Recebido", ""].map((t) => h("th", null, t)))),
        h("tbody", null, linhas.map((x) => h("tr", null,
          h("td", { "data-t": "Item" }, h("span", { class: "celula" }, x.l.itens?.nome || x.l.descricao)),
          h("td", { "data-t": "Aprovado" }, h("span", { class: "celula" }, `${num(x.esperado, 3)} ${x.l.itens?.unidade || ""}`)),
          h("td", { "data-t": "Recebido" }, x.inp),
          h("td", { "data-t": "" }, x.dif)))))),
      h("div", { class: "campo" }, h("label", null, "Observação"), obs),
      h("div", { class: "acoes" }, btn));
    linhas.forEach((x) => x.atualizar());
    return form;
  }, { largo: true });
}

// ---------- orçamento de fornecedor com preço por material ----------
function novaCotacao(r, fornecedores, recarregar) {
  const ativos = fornecedores.filter((f) => f.ativo !== false);
  if (!ativos.length) throw new Error("Cadastre um fornecedor primeiro (aba Fornecedores).");
  const forn = h("select", { required: true }, ativos.map((f) => h("option", { value: f.id }, f.nome)));
  const frete = h("input", { type: "number", step: "0.01", min: "0", value: "", placeholder: "Frete (R$)", inputmode: "decimal" });
  const prazo = h("input", { type: "number", min: "0", placeholder: "dias" });
  const total = h("strong", null, "R$ 0,00");
  const linhas = r.requisicao_itens.map((l) => {
    const vu = h("input", { type: "number", step: "0.0001", min: "0", placeholder: "R$ por unidade", inputmode: "decimal" });
    vu.addEventListener("input", calc);
    return { l, vu };
  });
  function calc() {
    total.textContent = moeda(linhas.reduce((t, x) => t + Number(x.vu.value || 0) * (x.l.quantidade_aprovada ?? x.l.quantidade), 0) + Number(frete.value || 0));
  }
  const sugerirFrete = () => { const f = ativos.find((x) => x.id === forn.value); if (f && frete.value === "") frete.placeholder = f.frete_tipo === "gratis" ? "grátis" : f.frete_tipo === "valor" ? String(f.frete_valor) : `${f.frete_valor}% do pedido`; };
  forn.addEventListener("change", sugerirFrete); frete.addEventListener("input", calc);
  modal("Orçamento de fornecedor", (fechar) => {
    const btn = h("button", { type: "submit", class: "ouro" }, "Salvar orçamento");
    const f = h("form", { class: "pilha", onsubmit: async (e) => {
      e.preventDefault();
      try {
        const preenchidos = linhas.filter((x) => x.vu.value !== "");
        if (!preenchidos.length) throw new Error("Informe o preço de pelo menos um material.");
        btn.disabled = true;
        const c = await q(sb.from("cotacoes").insert({ requisicao_id: r.id, fornecedor_id: forn.value, valor_total: 0, frete: Number(frete.value || 0), prazo_dias: prazo.value || null }).select("id").single());
        await q(sb.from("cotacao_itens").insert(preenchidos.map((x) => ({ cotacao_id: c.id, requisicao_item_id: x.l.id, valor_unitario: Number(x.vu.value) }))));
        if (r.status === "solicitado") await rpc("mudar_status_requisicao", { p_id: r.id, p_status: "cotando" });
        fechar(); aviso("Orçamento salvo. Os preços do fornecedor foram atualizados."); recarregar();
      } catch (err) { aviso(err.message, "erro"); btn.disabled = false; }
    } },
      h("div", { class: "form" },
        h("div", { class: "campo" }, h("label", null, "Fornecedor"), forn),
        h("div", { class: "campo" }, h("label", null, "Frete (R$)"), frete),
        h("div", { class: "campo" }, h("label", null, "Prazo de entrega"), prazo)),
      h("div", { class: "tabela-rolagem" }, h("table", { class: "responsiva" },
        h("thead", null, h("tr", null, ["Material", "Quantidade", "Preço por unidade"].map((t) => h("th", null, t)))),
        h("tbody", null, linhas.map((x) => h("tr", null,
          h("td", { "data-t": "Material" }, h("span", { class: "celula" }, x.l.itens?.nome || x.l.descricao)),
          h("td", { "data-t": "Quantidade" }, h("span", { class: "celula" }, `${num(x.l.quantidade_aprovada ?? x.l.quantidade, 3)} ${x.l.itens?.unidade || x.l.unidade || ""}`)),
          h("td", { "data-t": "Preço un." }, x.vu)))))),
      h("div", { class: "linha" }, h("span", null, "Total com frete"), total),
      h("div", { class: "acoes" }, btn));
    sugerirFrete();
    return f;
  }, { largo: true });
}

// ---------- comparação de preços + recomendação ----------
async function comparar(ctx, r, itens, fornecedores, recarregar) {
  const res = await rpc("comparar_fornecedores", { p_req: r.id });
  const lista = res.fornecedores || [];
  const melhor = lista.find((f) => f.itens_cotados === f.itens_total);
  const cot = r.cotacoes.map((c) => ({ c, tot: Number(c.valor_total) })).sort((a, b) => a.tot - b.tot);
  modal("Comparar fornecedores", (fechar) => [
    res.ultimo_fornecedor ? h("div", { class: "aviso-compra" }, icone("caminhao"),
      h("span", null, "Você comprou estes materiais por último em ", h("strong", null, res.ultimo_fornecedor.nome), ` (${data(res.ultimo_fornecedor.data)}).`)) : null,
    lista.length ? tabela([
      { t: "Fornecedor", v: (f) => [h("strong", null, f.nome), melhor && f.fornecedor_id === melhor.fornecedor_id ? [" ", selo("Recomendado", "verde")] : null] },
      { t: "Materiais com preço", v: (f) => `${f.itens_cotados} de ${f.itens_total}` },
      { t: "Materiais", v: (f) => moeda(f.subtotal), classe: "num" },
      { t: "Frete", v: (f) => Number(f.frete) ? moeda(f.frete) : "grátis", classe: "num" },
      { t: "Total", v: (f) => h("strong", null, moeda(f.total)), classe: "num" },
      { t: "Preço de", v: (f) => data(f.atualizado) },
      { t: "", v: (f) => botao("Usar este", () => {
          fechar();
          const precos = Object.fromEntries((f.precos || []).map((p) => [p.linha, p.valor_unitario]));
          aprovar(ctx, r, itens, fornecedores, recarregar, { fornecedor_id: f.fornecedor_id, precos, ultimo: res.ultimo_fornecedor });
        }, "verde peq") },
    ], lista) : h("p", { class: "dica" }, "Ainda não há preços desses materiais. Registre um orçamento ou cadastre preços na aba Fornecedores."),
    h("p", { class: "dica" }, "O total já inclui o frete de cada fornecedor (grátis, taxa fixa ou percentual). Se o preço mudou ao ligar para o fornecedor, registre um novo orçamento: o sistema atualiza e recalcula."),
    cot.length ? [h("h3", null, "Orçamentos desta requisição"), tabela([
      { t: "Fornecedor", v: (x) => x.c.fornecedores?.nome }, { t: "Total", v: (x) => moeda(x.tot), classe: "num" },
      { t: "Frete", v: (x) => moeda(x.c.frete || 0), classe: "num" }, { t: "Prazo", v: (x) => x.c.prazo_dias ? `${x.c.prazo_dias} dias` : "—" },
    ], cot)] : null,
    h("div", { class: "acoes" }, botao("+ Novo orçamento", () => { fechar(); novaCotacao(r, fornecedores, recarregar); }, "sec")),
  ], { largo: true });
}

// ---------- editar requisição ----------
function editarRequisicao(ctx, r, itens, recarregar) {
  const linhas = r.requisicao_itens.map((l) => ({ l, qtd: h("input", { type: "number", step: "0.001", min: "0", value: l.quantidade, inputmode: "decimal" }), apagar: false }));
  const novas = h("div", { class: "linhas-req" });
  const addNova = () => {
    const linha = h("div", { class: "linha-req" },
      h("select", { name: "item" }, [["", "Material novo (descrever)"], ...itens.map((i) => [i.id, `${i.codigo} · ${i.nome}`])].map(([v, t]) => h("option", { value: v }, t))),
      h("input", { name: "descricao", placeholder: "Descrição" }), h("input", { name: "qtd", type: "number", step: "0.001", min: "0.001", placeholder: "Qtd." }),
      h("button", { type: "button", class: "sec peq", onclick: () => linha.remove() }, "×"));
    novas.append(linha);
  };
  modal("Editar requisição", (fechar) => {
    const form = formulario([
      { nome: "etapa_id", rotulo: "Etapa / subetapa", tipo: "select", valor: r.etapa_id, opcoes: [["", "—"], ...ctx.opcoesEtapas()] },
      { nome: "urgencia", rotulo: "Urgência", tipo: "select", valor: r.urgencia, opcoes: Object.entries(URG) },
      { nome: "observacao", rotulo: "Observação", tipo: "textarea", linhas: 2, valor: r.observacao },
    ], async (v) => {
      v.etapa_id = v.etapa_id || null;
      await q(sb.from("requisicoes").update(v).eq("id", r.id));
      for (const x of linhas) {
        const nq = Number(x.qtd.value);
        if (!nq) await q(sb.from("requisicao_itens").delete().eq("id", x.l.id));
        else if (nq !== Number(x.l.quantidade)) await q(sb.from("requisicao_itens").update({ quantidade: nq }).eq("id", x.l.id));
      }
      const add = [...novas.children].map((l) => ({ requisicao_id: r.id, item_id: l.querySelector("[name=item]").value || null,
        descricao: l.querySelector("[name=descricao]").value.trim() || null, quantidade: Number(l.querySelector("[name=qtd]").value) }))
        .filter((x) => x.quantidade > 0 && (x.item_id || x.descricao));
      if (add.length) await q(sb.from("requisicao_itens").insert(add));
      fechar(); aviso("Requisição atualizada."); recarregar();
    });
    form.insertBefore(h("fieldset", null, h("legend", null, "Materiais (0 = remover)"),
      linhas.map((x) => h("div", { class: "linha" }, h("span", null, x.l.itens?.nome || x.l.descricao), x.qtd)),
      novas, h("button", { type: "button", class: "sec peq", onclick: addNova }, "+ Material")), form.lastChild);
    return form;
  }, { largo: true });
}

// ---------- devolução de compra ----------
function devolverCompra(ctx, r, recarregar) {
  const linhas = r.requisicao_itens.filter((l) => Number(l.quantidade_recebida) > 0)
    .map((l) => ({ l, q: h("input", { type: "number", step: "0.001", min: "0", max: l.quantidade_recebida, value: l.quantidade_recebida, inputmode: "decimal" }) }));
  const acao = h("select", null, h("option", { value: "refazer" }, "Corrigir: gerar nova requisição igual (comprar de novo do mesmo ou de outro)"),
    h("option", { value: "cancelar" }, "Cancelar: desisti / pedi estorno, não quero mais"));
  const motivo = h("textarea", { rows: 2, placeholder: "Ex.: veio cimento errado, saco rasgado…", required: true });
  const reembolso = h("select", null, h("option", { value: "dinheiro" }, "A loja devolveu o dinheiro / estornou"),
    r.fornecedor_id ? h("option", { value: "credito_loja" }, `Ficou como crédito na loja (${r.fornecedores?.nome})`) : null,
    h("option", { value: "nenhum" }, "Não teve reembolso (troca direta)"));
  modal("Devolver compra ao fornecedor", (fechar) => {
    const btn = h("button", { type: "submit", class: "perigo" }, "Confirmar devolução");
    return h("form", { class: "pilha", onsubmit: async (e) => {
      e.preventDefault();
      try {
        btn.disabled = true;
        const nova = await rpc("devolver_compra", { p_id: r.id, p_itens: linhas.map((x) => ({ id: x.l.id, quantidade: Number(x.q.value || 0) })), p_motivo: motivo.value, p_acao: acao.value, p_reembolso: reembolso.value });
        fechar(); aviso(nova ? "Devolvido. Uma nova requisição igual foi criada em Requisições." : "Compra cancelada e material baixado do estoque.");
        segmento = nova ? "requisicoes" : "historico"; recarregar();
      } catch (err) { aviso(err.message, "erro"); btn.disabled = false; }
    } },
      h("p", { class: "dica" }, "O material devolvido sai do estoque e o custo é estornado do financeiro."),
      linhas.map((x) => h("div", { class: "linha" }, h("span", null, `${x.l.itens?.nome} (recebido ${num(x.l.quantidade_recebida, 3)})`), x.q)),
      h("div", { class: "campo" }, h("label", null, "O que fazer"), acao),
      h("div", { class: "campo" }, h("label", null, "E o valor?"), reembolso,
        h("small", null, "Crédito na loja fica guardado no fornecedor e pode ser usado nas próximas compras.")),
      h("div", { class: "campo" }, h("label", null, "Motivo"), motivo),
      h("div", { class: "acoes" }, btn));
  }, { largo: true });
}

// ---------- forma de pagamento da compra ----------
function blocoPagamento({ total, fornecedor, atual = null }) {
  const sel = (opcoes, valor) => h("select", null, opcoes.map(([v, t]) => h("option", { value: v, selected: String(v) === String(valor ?? "") }, t)));
  const forma = sel([["", "Escolha…"], ...FORMAS_COMPRA], atual?.pagamento_forma);
  const parcelas = sel(Array.from({ length: 24 }, (_, i) => [i + 1, `${i + 1}x`]), atual?.parcelas || 1);
  const juros = sel([["0", "Sem juros"], ["1", "Com juros"]], atual?.juros ? "1" : "0");
  const valorJuros = h("input", { type: "number", step: "0.01", min: "0", value: atual?.juros ? atual.valor_juros : "", placeholder: "R$ dos juros", inputmode: "decimal" });
  const venc = h("input", { type: "date", value: atual?.primeiro_vencimento || "" });
  const usarCred = h("input", { type: "number", step: "0.01", min: "0", value: Number(atual?.credito_usado) > 0 && atual.pagamento_forma !== "credito_loja" ? atual.credito_usado : "", placeholder: "R$ do crédito", inputmode: "decimal" });
  const obs = h("input", { value: atual?.pagamento_obs || "", placeholder: "Ex.: cartão da empresa final 4417" });
  const prev = h("p", { class: "parcelas-prev" });
  const c = (rot, ctrl, extra) => h("div", { class: "campo" }, h("label", null, rot), ctrl, extra || null);
  const cParc = c("Parcelas", parcelas), cJuros = c("Juros", juros), cVJ = c("Valor dos juros (R$)", valorJuros);
  const cVenc = c("1º vencimento", venc), cCred = c("Usar crédito na loja (R$)", usarCred, h("small"));
  const atualizar = () => {
    const f = forma.value, forn = fornecedor?.(), saldo = Number(forn?.saldo_credito || 0);
    cParc.hidden = !FORMAS_PARCELADAS.includes(f);
    cJuros.hidden = !(FORMAS_PARCELADAS.includes(f) || f === "fiado");
    cVJ.hidden = cJuros.hidden || juros.value !== "1";
    cVenc.hidden = !(FORMAS_PARCELADAS.includes(f) || f === "fiado");
    cVenc.querySelector("label").textContent = f === "fiado" ? "Combinado pagar até (opcional)" : f === "credito" ? "Vencimento da fatura" : "1º vencimento";
    cCred.hidden = !(saldo > 0 && f && f !== "credito_loja");
    cCred.querySelector("small").textContent = `Saldo em ${forn?.nome || "loja"}: ${moeda(saldo)}`;
    const base = Number(total?.() || 0) + (cVJ.hidden ? 0 : Number(valorJuros.value || 0)) - (cCred.hidden ? 0 : Number(usarCred.value || 0));
    const n = cParc.hidden ? 1 : Number(parcelas.value);
    prev.textContent = !f ? "" : f === "credito_loja" ? `Paga com o crédito na loja (saldo ${moeda(saldo)}).`
      : FORMAS_A_VISTA.includes(f) ? `À vista: ${moeda(base)}. Já entra como pago.`
      : f === "fiado" ? `Fica devendo ${moeda(base)} para o fornecedor (aparece em Contas a pagar).`
      : `${n}x de ${moeda(base / n)}${!cVJ.hidden && Number(valorJuros.value) > 0 ? ` (com ${moeda(valorJuros.value)} de juros)` : ""}.`;
  };
  [forma, parcelas, juros, valorJuros, usarCred].forEach((e) => e.addEventListener(e.tagName === "SELECT" ? "change" : "input", atualizar));
  const el = h("fieldset", null, h("legend", null, "Forma de pagamento *"),
    h("div", { class: "form" }, c("Como vai pagar", forma), cParc, cJuros, cVJ, cVenc, cCred, c("Observação do pagamento", obs)), prev);
  atualizar();
  return {
    el, atualizar,
    ler() {
      if (!forma.value) throw new Error("Escolha a forma de pagamento (Pix, dinheiro, cartão, boleto, fiado…).");
      if (!cVJ.hidden && !(Number(valorJuros.value) > 0)) throw new Error("Informe quanto foi de juros (R$).");
      return { forma: forma.value, parcelas: cParc.hidden ? 1 : Number(parcelas.value), juros: !cVJ.hidden, valor_juros: cVJ.hidden ? 0 : Number(valorJuros.value || 0),
        primeiro_vencimento: cVenc.hidden ? null : venc.value || null, credito_usado: cCred.hidden ? 0 : Number(usarCred.value || 0), obs: obs.value || null };
    },
  };
}

function editarPagamento(r, fornecedores, rec, recarregar) {
  const forn = fornecedores.find((f) => f.id === r.fornecedor_id);
  if (forn && r.pagamento_forma && Number(r.credito_usado) > 0) forn.saldo_credito_edicao = Number(forn.saldo_credito) + Number(r.credito_usado);
  const pag = blocoPagamento({ total: () => Number(rec?.valor_nota || r.valor_aprovado || 0), atual: r,
    fornecedor: () => forn ? { ...forn, saldo_credito: forn.saldo_credito_edicao ?? forn.saldo_credito } : null });
  modal("Forma de pagamento da compra", (fechar) => {
    const btn = h("button", { type: "submit" }, "Salvar pagamento");
    return h("form", { class: "pilha", onsubmit: async (e) => {
      e.preventDefault();
      try {
        btn.disabled = true;
        await rpc("definir_pagamento_compra", { p_id: r.id, p_pagamento: pag.ler() });
        fechar(); aviso("Pagamento atualizado. As parcelas foram refeitas."); recarregar();
      } catch (err) { aviso(err.message, "erro"); btn.disabled = false; }
    } },
      h("p", { class: "dica" }, `Valor da compra: ${moeda(rec?.valor_nota || r.valor_aprovado || 0)}${rec?.valor_nota ? " (pela nota fiscal)" : ""}. Depois que uma parcela é paga, a forma não muda mais.`),
      pag.el, h("div", { class: "acoes" }, btn));
  }, { largo: true });
}
