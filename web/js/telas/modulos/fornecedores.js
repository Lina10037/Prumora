import { sb, q, rpc, moeda, data, dataHora } from "../../sb.js";
import { h, limpar, cartao, tabela, selo, modal, formulario, aviso, botao, confirmar } from "../../ui.js";
import { icone } from "../../icones.js";

const FRETE = [["gratis", "Frete grátis"], ["valor", "Taxa fixa (R$)"], ["percentual", "Percentual do pedido (%)"]];
const freteTxt = (f) => f.frete_tipo === "valor" ? `Frete ${moeda(f.frete_valor)}` : f.frete_tipo === "percentual" ? `Frete ${String(f.frete_valor).replace(".", ",")}%` : "Frete grátis";

export async function render(ctx, el) {
  const [fornecedores, precos, itens, creditos] = await Promise.all([
    q(sb.from("fornecedores").select("*").order("nome")),
    q(sb.from("precos_fornecedor").select("*, itens(nome, codigo, unidade)").order("criado_em", { ascending: false }).limit(1000)),
    q(sb.from("itens").select("id, nome, codigo, unidade").eq("ativo", true).neq("tipo", "ferramenta").order("nome")),
    q(sb.from("creditos_fornecedor").select("*").order("criado_em", { ascending: false })).catch(() => []),
  ]);
  const saldoDe = (fid) => creditos.filter((c) => c.fornecedor_id === fid).reduce((t, c) => t + Number(c.valor), 0);
  const recarregar = () => render(ctx, el);
  // último preço de cada material por fornecedor
  const ultimos = {};
  for (const p of precos) { const k = `${p.fornecedor_id}|${p.item_id}`; if (!ultimos[k]) ultimos[k] = p; }
  const precosDe = (fid) => Object.values(ultimos).filter((p) => p.fornecedor_id === fid);
  // melhor preço por material
  const melhor = {};
  for (const p of Object.values(ultimos)) if (!melhor[p.item_id] || p.valor_unitario < melhor[p.item_id].valor_unitario) melhor[p.item_id] = p;

  ctx.fab({ texto: "Fornecedor", icone: "mais", fn: () => editar(null, recarregar) });
  limpar(el,
    h("div", { class: "titulo-linha" },
      h("div", null, h("h2", { style: { margin: 0 } }, "Fornecedores e preços"),
        h("small", null, "Os preços vêm dos orçamentos e das compras recebidas. Valem para todas as suas obras.")),
      h("button", { class: "ouro", onclick: () => editar(null, recarregar) }, icone("mais"), "Novo fornecedor")),
    fornecedores.length ? h("div", { class: "grade" }, fornecedores.map((f) => {
      const ps = precosDe(f.id);
      return h("section", { class: "cartao", style: { margin: 0, opacity: f.ativo ? 1 : 0.6 } },
        h("div", { class: "cartao-topo" }, h("h2", null, f.nome), f.ativo ? selo(freteTxt(f), f.frete_tipo === "gratis" ? "verde" : "cinza") : selo("Inativo", "cinza")),
        h("dl", { class: "dados" },
          f.contato_nome ? [h("dt", null, "Contato"), h("dd", null, f.contato_nome)] : null,
          f.telefone || f.contato ? [h("dt", null, "Telefone"), h("dd", null, h("a", { href: `tel:${(f.telefone || f.contato).replace(/\D/g, "")}` }, f.telefone || f.contato))] : null,
          f.email ? [h("dt", null, "E-mail"), h("dd", null, f.email)] : null,
          f.documento ? [h("dt", null, "CNPJ/CPF"), h("dd", null, f.documento)] : null,
          f.cidade || f.endereco ? [h("dt", null, "Endereço"), h("dd", null, [f.endereco, f.cidade].filter(Boolean).join(" · "))] : null,
          f.prazo_dias ? [h("dt", null, "Prazo"), h("dd", null, `${f.prazo_dias} dia(s)`)] : null,
          saldoDe(f.id) ? [h("dt", null, "Crédito na loja"), h("dd", null, h("strong", { class: "positivo" }, moeda(saldoDe(f.id))))] : null),
        h("h3", null, `Preços (${ps.length})`),
        ps.length ? tabela([
          { t: "Material", v: (p) => [h("code", null, p.itens.codigo), ` ${p.itens.nome}`] },
          { t: "Preço", v: (p) => [moeda(p.valor_unitario), `/${p.itens.unidade}`, melhor[p.item_id]?.id === p.id && Object.values(ultimos).filter((x) => x.item_id === p.item_id).length > 1 ? [" ", selo("menor", "verde")] : null], classe: "num" },
          { t: "Desde", v: (p) => `${data(p.data)} · ${p.origem === "compra" ? "compra" : p.origem === "cotacao" ? "orçamento" : "manual"}` },
        ], ps.slice(0, 8)) : h("p", { class: "dica" }, "Sem preços ainda."),
        h("div", { class: "acoes-linha" },
          botao("Editar", () => editar(f, recarregar), "sec peq"),
          botao("+ Preço", () => novoPreco(f, itens, recarregar), "sec peq"),
          botao("Crédito na loja", () => credito(f, creditos.filter((c) => c.fornecedor_id === f.id), saldoDe(f.id), recarregar), "fantasma peq")));
    })) : h("div", { class: "cartao vazio" }, "Nenhum fornecedor cadastrado."));
}

function editar(f, recarregar) {
  modal(f ? `Editar ${f.nome}` : "Novo fornecedor", (fechar) => [
    formulario([
      { nome: "nome", rotulo: "Nome / razão social", obrigatorio: true, valor: f?.nome },
      { nome: "documento", rotulo: "CNPJ ou CPF", valor: f?.documento },
      { nome: "contato_nome", rotulo: "Pessoa de contato", valor: f?.contato_nome },
      { nome: "telefone", rotulo: "Telefone / WhatsApp", tipo: "tel", valor: f?.telefone || f?.contato },
      { nome: "email", rotulo: "E-mail", tipo: "email", valor: f?.email },
      { nome: "endereco", rotulo: "Endereço", valor: f?.endereco },
      { nome: "cidade", rotulo: "Cidade / UF", valor: f?.cidade },
      { nome: "frete_tipo", rotulo: "Frete", tipo: "select", valor: f?.frete_tipo || "gratis", opcoes: FRETE },
      { nome: "frete_valor", rotulo: "Valor do frete (R$ ou %)", tipo: "number", passo: "0.01", min: 0, valor: f?.frete_valor ?? 0 },
      { nome: "prazo_dias", rotulo: "Prazo de entrega (dias)", tipo: "number", min: 0, valor: f?.prazo_dias },
      { nome: "ativo", rotulo: "Situação", tipo: "select", valor: f?.ativo === false ? "0" : "1", opcoes: [["1", "Ativo"], ["0", "Inativo"]] },
      { nome: "observacoes", rotulo: "Observações", tipo: "textarea", linhas: 2, valor: f?.observacoes },
    ], async (v) => {
      v.ativo = v.ativo === "1"; v.frete_valor = v.frete_valor || 0;
      if (v.frete_tipo === "gratis") v.frete_valor = 0;
      if (f) await q(sb.from("fornecedores").update(v).eq("id", f.id));
      else await q(sb.from("fornecedores").insert(v));
      fechar(); aviso("Fornecedor salvo."); recarregar();
    }),
    f ? botao("Excluir fornecedor", async () => {
      if (!(await confirmar(`Excluir ${f.nome}? Se ele já tem compras, marque como Inativo.`, { perigo: true, ok: "Excluir" }))) return;
      await q(sb.from("fornecedores").delete().eq("id", f.id)); fechar(); recarregar();
    }, "perigo peq") : null,
  ], { largo: true });
}

function novoPreco(f, itens, recarregar) {
  modal(`Preço em ${f.nome}`, (fechar) => formulario([
    { nome: "item_id", rotulo: "Material", tipo: "select", obrigatorio: true, opcoes: [["", "Escolha…"], ...itens.map((i) => [i.id, `${i.codigo} · ${i.nome} (${i.unidade})`])] },
    { nome: "valor_unitario", rotulo: "Preço por unidade (R$)", tipo: "number", passo: "0.0001", min: 0, obrigatorio: true },
  ], async (v) => {
    await q(sb.from("precos_fornecedor").insert({ ...v, fornecedor_id: f.id, origem: "manual" }));
    fechar(); aviso("Preço atualizado."); recarregar();
  }));
}

const TIPO_CRED = { devolucao: "Devolução", uso: "Usado em compra", ajuste: "Ajuste" };
function credito(f, movs, saldo, recarregar) {
  modal(`Crédito na loja · ${f.nome}`, (fechar) => [
    h("p", null, "Saldo: ", h("strong", null, moeda(saldo))),
    h("p", { class: "dica" }, "Entra sozinho quando você devolve uma compra e a loja deixa como crédito. Sai quando usa o crédito no pagamento de uma compra."),
    tabela([
      { t: "Quando", v: (c) => dataHora(c.criado_em) }, { t: "Tipo", v: (c) => TIPO_CRED[c.tipo] },
      { t: "Descrição", v: (c) => c.descricao || "" },
      { t: "Valor", v: (c) => h("strong", { class: c.valor > 0 ? "positivo" : "" }, moeda(c.valor)), classe: "num" },
    ], movs, { vazio: "Sem movimentos de crédito." }),
    h("h3", null, "Ajustar à mão"),
    formulario([
      { nome: "valor", rotulo: "Valor (R$) — negativo para tirar", tipo: "number", passo: "0.01", obrigatorio: true },
      { nome: "descricao", rotulo: "Motivo", obrigatorio: true, placeholder: "Vale-troca recebido na loja" },
    ], async (v) => {
      await rpc("ajustar_credito", { p_fornecedor: f.id, p_valor: v.valor, p_descricao: v.descricao });
      fechar(); aviso("Crédito ajustado."); recarregar();
    }, { botao: "Lançar ajuste" }),
  ], { largo: true });
}
