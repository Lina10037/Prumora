import { sb, q, rpc, num, moeda, data, dataHora, hoje, enviarImagem, urlsAssinadas } from "../../sb.js";
import { h, limpar, tabela, selo, modal, formulario, aviso, botao, confirmar } from "../../ui.js";
import { icone } from "../../icones.js";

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
  const [reqs, itens, fornecedores, recebimentos] = await Promise.all([
    q(sb.from("requisicoes").select("*, solicitante:usuarios!requisicoes_solicitante_id_fkey(nome_exibicao), comprador:usuarios!requisicoes_comprador_id_fkey(nome_exibicao), fornecedores(nome), requisicao_itens(*, itens(nome, unidade)), cotacoes(*, fornecedores(nome))")
      .eq("obra_id", obra).order("criado_em", { ascending: false })),
    q(sb.from("itens").select("id, nome, unidade").eq("ativo", true).neq("tipo", "ferramenta").order("nome")),
    ctx.gestor ? q(sb.from("fornecedores").select("*").order("nome")) : Promise.resolve([]),
    q(sb.from("recebimentos").select("*, usuarios(nome_exibicao)").eq("obra_id", obra)),
  ]);
  const notas = await urlsAssinadas("notas", recebimentos.map((r) => r.nota_foto));
  const recDe = (id) => recebimentos.find((r) => r.requisicao_id === id);
  const recarregar = () => render(ctx, el);

  const paraReceber = (r) => r.status === "comprado" || (r.status === "aprovado" && r.modalidade === "profissional");
  const grupos = {
    requisicoes: { t: "Requisições", f: (r) => ["solicitado", "cotando"].includes(r.status) },
    aprovadas: { t: "Aprovadas", f: (r) => r.status === "aprovado" && r.modalidade === "fornecedor" },
    entregas: { t: ctx.gestor ? "Entregas previstas" : "Para receber", f: paraReceber },
    historico: { t: "Recebidas e canceladas", f: (r) => ["entregue", "cancelado"].includes(r.status) },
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
        ctx.gestor ? botao("Fornecedores", () => gerirFornecedores(fornecedores, recarregar), "sec") : null)),
    !ctx.gestor ? h("div", { class: "aviso-compra" }, icone("nota"),
      h("span", null, "Precisa comprar na loja com dinheiro da obra? Abra uma requisição. Quando o gestor aprovar para você, ela aparece em ",
        h("strong", null, "Para receber"), ". Depois da compra, tire foto da nota fiscal e confirme as quantidades.")) : null,
    h("div", { class: "segmentos" }, Object.entries(grupos).map(([k, g]) => {
      const n = reqs.filter(g.f).length;
      return h("button", { type: "button", class: k === segmento ? "ativa" : "", onclick: () => { segmento = k; recarregar(); } },
        g.t, n && k !== "historico" ? h("span", { class: "badge" }, n) : null);
    })),
    lista.length ? lista.map((r) => cartaoReq(ctx, r, { itens, fornecedores, rec: recDe(r.id), notas, recarregar }))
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

function cartaoReq(ctx, r, { itens, fornecedores, rec, notas, recarregar }) {
  const g = ctx.gestor && ctx.pode("compras");
  const podeReceber = ctx.pode("compras") && (r.status === "comprado" ||
    (r.status === "aprovado" && r.modalidade === "profissional" && (ctx.gestor || r.comprador_id === ctx.eu.id)));
  const total = r.requisicao_itens.reduce((s, l) => s + (l.valor_unitario || 0) * (l.quantidade_recebida ?? l.quantidade_aprovada ?? l.quantidade), 0);

  return h("article", { class: "req" },
    h("div", { class: "req-topo" },
      h("div", null,
        h("div", { class: "titulo" }, `Requisição de ${r.solicitante?.nome_exibicao || "—"}`),
        h("small", null, `${dataHora(r.criado_em)} · ${ctx.nomeEtapa(r.etapa_id)}${r.observacao ? " · " + r.observacao : ""}`)),
      h("div", { class: "acoes-linha" }, selo(...ST[r.status]), selo(`Urgência ${URG[r.urgencia]}`, r.urgencia === "alta" ? "vermelho" : "cinza"))),
    fluxo(r.status),
    r.modalidade ? h("div", { class: "aviso-compra" }, icone(r.modalidade === "profissional" ? "compras" : "caminhao"),
      h("span", null, r.modalidade === "profissional"
        ? [h("strong", null, `${r.comprador?.nome_exibicao || "Profissional"} autorizado a comprar na loja`), r.valor_aprovado ? ` · limite ${moeda(r.valor_aprovado)}` : ""]
        : [h("strong", null, `Fornecedor: ${r.fornecedores?.nome || "a definir"}`), r.valor_aprovado ? ` · ${moeda(r.valor_aprovado)}` : ""],
        r.previsao_entrega ? ` · entrega prevista ${data(r.previsao_entrega)}` : "")) : null,
    tabela([
      { t: "Item", v: (l) => l.itens ? l.itens.nome : [l.descricao, " ", selo("sem vínculo", "amarelo")] },
      { t: "Solicitado", v: (l) => `${num(l.quantidade, 3)} ${l.itens?.unidade || ""}`, classe: "num" },
      { t: "Aprovado", v: (l) => l.quantidade_aprovada === null ? "—"
          : h("span", { class: "qtd-linha" }, `${num(l.quantidade_aprovada, 3)}`, ajuste(l.quantidade, l.quantidade_aprovada, l.itens?.unidade)), classe: "num" },
      { t: "Recebido", v: (l) => l.quantidade_recebida === null ? "—"
          : h("span", { class: "qtd-linha" }, `${num(l.quantidade_recebida, 3)}`, ajuste(l.quantidade_aprovada ?? l.quantidade, l.quantidade_recebida, l.itens?.unidade)), classe: "num" },
      { t: "Valor unit.", v: (l) => l.valor_unitario === null ? "—" : moeda(l.valor_unitario), classe: "num" },
    ], r.requisicao_itens, { rodape: total ? ["Total", "", "", "", h("strong", null, moeda(total))] : null }),
    r.cotacoes.length ? h("div", null, h("h3", null, "Orçamentos"), tabela([
      { t: "Fornecedor", v: (c) => c.fornecedores?.nome },
      { t: "Total", v: (c) => moeda(c.valor_total), classe: "num" },
      { t: "Prazo", v: (c) => c.prazo_dias ? `${c.prazo_dias} dias` : "—" },
      { t: "", v: (c) => c.escolhida ? selo("Escolhido", "verde") : c.observacao || "" },
    ], r.cotacoes)) : null,
    rec ? h("div", { class: "aviso-compra", style: { background: "var(--verde-claro)", borderColor: "#86efac", color: "#14532d" } }, icone("nota"),
      h("span", null, h("strong", null, `Recebido por ${rec.usuarios?.nome_exibicao} em ${dataHora(rec.recebido_em)}`),
        ` · NF ${rec.nota_numero || "s/n"}`, rec.valor_nota ? ` · ${moeda(rec.valor_nota)}` : "", " · ",
        notas[rec.nota_foto] ? h("a", { href: notas[rec.nota_foto], target: "_blank", rel: "noopener" }, "ver nota fiscal") : "nota anexada",
        rec.observacao ? ` · ${rec.observacao}` : "")) : null,
    h("div", { class: "acoes esquerda" },
      g && ["solicitado", "cotando"].includes(r.status) ? botao("Aprovar orçamento", () => aprovar(ctx, r, itens, fornecedores, recarregar), "verde") : null,
      g && ["solicitado", "cotando"].includes(r.status) ? botao("+ Orçamento de fornecedor", () => novaCotacao(r, fornecedores, recarregar), "sec") : null,
      g && r.status === "aprovado" && r.modalidade === "fornecedor" ? botao("Registrar compra", () => registrarCompra(r, fornecedores, recarregar)) : null,
      podeReceber ? botao(r.modalidade === "profissional" && r.status === "aprovado" ? "Registrar compra e nota fiscal" : "Receber material",
        () => receber(ctx, r, recarregar), "ouro") : null,
      (g && ["solicitado", "cotando", "aprovado", "comprado"].includes(r.status)) || (r.status === "solicitado" && r.solicitante_id === ctx.eu.id)
        ? botao("Cancelar", async () => {
            if (!(await confirmar("Cancelar esta requisição?", { perigo: true, ok: "Cancelar requisição" }))) return;
            await rpc("mudar_status_requisicao", { p_id: r.id, p_status: "cancelado" }); recarregar();
          }, "sec") : null));
}

// ---------- nova requisição ----------
function novaRequisicao(ctx, itens, recarregar) {
  const opItens = [["", "Item não cadastrado (descrever)"], ...itens.map((i) => [i.id, `${i.nome} (${i.unidade})`])];
  const linhas = h("div", { class: "linhas-req" });
  const addLinha = () => {
    const linha = h("div", { class: "linha-req" },
      h("select", { name: "item" }, opItens.map(([v, t]) => h("option", { value: v }, t))),
      h("input", { name: "descricao", placeholder: "Descrição (se não cadastrado)" }),
      h("input", { name: "qtd", type: "number", step: "0.001", min: "0.001", placeholder: "Qtd.", inputmode: "decimal" }),
      h("button", { type: "button", class: "sec peq", onclick: () => linha.remove(), "aria-label": "Remover linha" }, "×"));
    linhas.append(linha);
  };
  addLinha();

  modal("Nova requisição de compra", (fechar) => {
    const form = formulario([
      { nome: "etapa_id", rotulo: "Etapa / subetapa", tipo: "select", opcoes: [["", "—"], ...ctx.opcoesEtapas()] },
      { nome: "urgencia", rotulo: "Urgência", tipo: "select", valor: "media", opcoes: Object.entries(URG) },
      { nome: "observacao", rotulo: "Observação", tipo: "textarea", linhas: 2, placeholder: "Ex.: posso comprar na loja da esquina" },
    ], async (v) => {
      const itensReq = [...linhas.children].map((l) => ({
        item_id: l.querySelector("[name=item]").value || null,
        descricao: l.querySelector("[name=descricao]").value.trim() || null,
        quantidade: Number(l.querySelector("[name=qtd]").value.replace(",", ".")),
      })).filter((x) => x.quantidade > 0 && (x.item_id || x.descricao));
      if (!itensReq.length) throw new Error("Adicione pelo menos um item com quantidade.");
      const r = await q(sb.from("requisicoes").insert({ ...v, obra_id: ctx.obra.id, solicitante_id: ctx.eu.id }).select("id").single());
      await q(sb.from("requisicao_itens").insert(itensReq.map((x) => ({ ...x, requisicao_id: r.id }))));
      fechar(); aviso("Requisição enviada ao gestor."); segmento = "requisicoes"; recarregar();
    }, { botao: "Enviar requisição" });
    form.insertBefore(h("div", { class: "campo largo" }, h("label", null, "Itens"), linhas,
      h("button", { type: "button", class: "sec peq", onclick: addLinha }, "+ Linha")), form.lastChild);
    return form;
  }, { largo: true });
}

// ---------- aprovação do orçamento ----------
function aprovar(ctx, r, itens, fornecedores, recarregar) {
  const linhas = r.requisicao_itens.map((l) => {
    const sel = h("select", { required: true }, [["", "Vincular ao catálogo…"], ...itens.map((i) => [i.id, `${i.nome} (${i.unidade})`])]
      .map(([v, t]) => h("option", { value: v, selected: v === (l.item_id || "") }, t)));
    const qa = h("input", { type: "number", step: "0.001", min: "0.001", value: l.quantidade_aprovada ?? l.quantidade, inputmode: "decimal", required: true });
    const vu = h("input", { type: "number", step: "0.0001", min: "0", value: l.valor_unitario ?? "", placeholder: "R$ unit.", inputmode: "decimal" });
    const dif = h("span");
    const atualizar = () => { limpar(dif, ajuste(l.quantidade, qa.value === "" ? null : Number(qa.value), l.itens?.unidade)); calcTotal(); };
    qa.addEventListener("input", atualizar); vu.addEventListener("input", () => calcTotal());
    return { l, sel, qa, vu, dif, atualizar };
  });
  const total = h("strong", null, "R$ 0,00");
  function calcTotal() { total.textContent = moeda(linhas.reduce((s, x) => s + Number(x.qa.value || 0) * Number(x.vu.value || 0), 0)); }

  const modalidade = h("select", null, [["fornecedor", "Fornecedor entrega na obra"], ["profissional", "Profissional compra na loja (dinheiro da obra)"]]
    .map(([v, t]) => h("option", { value: v }, t)));
  const comprador = h("select", null, [["", "Escolha…"], ...ctx.membrosAtivos.map((m) => [m.usuario_id, `${m.usuarios.nome_exibicao} (${m.funcao})`])]
    .map(([v, t]) => h("option", { value: v, selected: v === r.solicitante_id }, t)));
  const fornecedor = h("select", null, [["", "—"], ...fornecedores.map((f) => [f.id, f.nome])].map(([v, t]) => h("option", { value: v }, t)));
  const cotacao = h("select", null, [["", "Nenhum (usar valores acima)"], ...r.cotacoes.map((c) => [c.id, `${c.fornecedores?.nome} · ${moeda(c.valor_total)}`])]
    .map(([v, t]) => h("option", { value: v }, t)));
  const previsao = h("input", { type: "date" });
  const campoComprador = h("div", { class: "campo" }, h("label", null, "Quem vai comprar"), comprador);
  const campoFornecedor = h("div", { class: "campo" }, h("label", null, "Fornecedor"), fornecedor);
  const trocar = () => { campoComprador.hidden = modalidade.value !== "profissional"; campoFornecedor.hidden = modalidade.value !== "fornecedor"; };
  modalidade.addEventListener("change", trocar);

  modal("Aprovar orçamento e compra", (fechar) => {
    const btn = h("button", { type: "submit", class: "verde" }, icone("check"), "Aprovar compra");
    const form = h("form", { class: "pilha", onsubmit: async (ev) => {
      ev.preventDefault();
      btn.disabled = true;
      try {
        if (modalidade.value === "profissional" && !comprador.value) throw new Error("Escolha quem vai comprar.");
        await rpc("aprovar_requisicao", {
          p_id: r.id, p_modalidade: modalidade.value,
          p_itens: linhas.map((x) => ({ id: x.l.id, item_id: x.sel.value || null, quantidade_aprovada: Number(x.qa.value), valor_unitario: x.vu.value === "" ? null : Number(x.vu.value) })),
          p_comprador: modalidade.value === "profissional" ? comprador.value : null,
          p_fornecedor: fornecedor.value || null, p_previsao: previsao.value || null, p_cotacao: cotacao.value || null,
        });
        fechar(); aviso(modalidade.value === "profissional" ? "Compra autorizada. O profissional foi avisado." : "Orçamento aprovado. Registre a compra quando fizer o pedido.");
        segmento = modalidade.value === "profissional" ? "entregas" : "aprovadas"; recarregar();
      } catch (e) { aviso(e.message, "erro"); } finally { btn.disabled = false; }
    } },
      h("p", { class: "dica" }, "Ajuste as quantidades se for comprar diferente do pedido: a diferença aparece em verde para todos."),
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
        const caminho = await enviarImagem("notas", `${ctx.obra.id}/${hoje().slice(0, 7)}`, arquivo);
        await rpc("receber_requisicao", {
          p_id: r.id, p_nota_foto: caminho,
          p_itens: linhas.map((x) => ({ id: x.l.id, quantidade: Number(x.inp.value) })),
          p_nota_numero: numero.value || null, p_valor_nota: valor.value === "" ? null : Number(valor.value), p_obs: obs.value || null,
        });
        fechar(); aviso("Material recebido e lançado no almoxarifado."); segmento = "historico"; recarregar();
      } catch (e) { aviso(e.message, "erro"); btn.disabled = false; btn.replaceChildren(icone("check"), "Confirmar recebimento"); }
    } },
      rotuloFoto, preview,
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

function novaCotacao(r, fornecedores, recarregar) {
  if (!fornecedores.length) throw new Error("Cadastre um fornecedor primeiro (botão Fornecedores).");
  modal("Orçamento de fornecedor", (fechar) => formulario([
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
