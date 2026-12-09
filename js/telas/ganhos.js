// Ganhos do profissional, "a pagar" do gestor, dados de Pix e contas a pagar das compras
import { sb, q, rpc, moeda, data, hoje } from "../sb.js";
import { h, limpar, secao, modal, formulario, aviso, botao, selo, kpi, tabela, confirmar } from "../ui.js";
import { estado } from "../app.js";
import { PREFERENCIAS_PAG, TIPOS_PIX, FORMAS_PAGTO, unidadeForma, nomeFormaCompra } from "../constantes.js";

const nomeForma = (k) => FORMAS_PAGTO.find((f) => f[0] === k)?.[1] || "Sem valor combinado";
const TIPO_PAG = { diaria: "diaria", semanal: "semanal", mensal: "mensal", empreitada: "empreitada" };

// ---------------------------------------------------------------------
// Pix "copia e cola" (BR Code estático com valor)
// ---------------------------------------------------------------------
const campoPix = (id, v) => `${id}${String(v.length).padStart(2, "0")}${v}`;
const semAcento = (t, max) => String(t || "").normalize("NFD").replace(/[̀-ͯ]/g, "").replace(/[^A-Za-z0-9 ]/g, "").toUpperCase().slice(0, max).trim();
function crc16(txt) {
  let crc = 0xffff;
  for (let i = 0; i < txt.length; i++) {
    crc ^= txt.charCodeAt(i) << 8;
    for (let j = 0; j < 8; j++) crc = crc & 0x8000 ? ((crc << 1) ^ 0x1021) & 0xffff : (crc << 1) & 0xffff;
  }
  return crc.toString(16).toUpperCase().padStart(4, "0");
}
export function chavePixNormalizada(tipo, chave) {
  const c = String(chave || "").trim();
  if (tipo === "cpf" || tipo === "cnpj") return c.replace(/\D/g, "");
  if (tipo === "telefone") { const d = c.replace(/\D/g, ""); return c.startsWith("+") ? `+${d}` : `+55${d.replace(/^55(?=\d{10,11}$)/, "")}`; }
  if (tipo === "email") return c.toLowerCase();
  return c;
}
export function pixCopiaECola({ tipo, chave, nome, cidade = "BRASIL", valor, txid = "PRUMORA" }) {
  const conta = campoPix("00", "br.gov.bcb.pix") + campoPix("01", chavePixNormalizada(tipo, chave));
  let p = campoPix("00", "01") + campoPix("26", conta) + campoPix("52", "0000") + campoPix("53", "986");
  if (valor > 0) p += campoPix("54", Number(valor).toFixed(2));
  p += campoPix("58", "BR") + campoPix("59", semAcento(nome, 25) || "RECEBEDOR") + campoPix("60", semAcento(cidade, 15) || "BRASIL");
  p += campoPix("62", campoPix("05", semAcento(txid, 25).replace(/ /g, "") || "***")) + "6304";
  return p + crc16(p);
}
const copiar = async (texto, msg = "Copiado.") => {
  try { await navigator.clipboard.writeText(texto); aviso(msg); }
  catch { modal("Copie", h("textarea", { rows: 4, readonly: true, onfocus: (e) => e.target.select() }, texto)); }
};

/** Caixa com o jeito de pagar a pessoa (Pix, dinheiro ou banco) */
export function caixaPagamento(dados, nome, valor) {
  if (!dados) return h("div", { class: "pix-caixa" }, h("small", null, `${nome} ainda não informou como prefere receber. Ele preenche em “Meus ganhos”.`));
  if (dados.preferencia === "dinheiro") return h("div", { class: "pix-caixa" }, h("strong", null, "Prefere receber em dinheiro"), dados.observacao ? h("small", null, dados.observacao) : null);
  if (dados.preferencia === "transferencia") return h("div", { class: "pix-caixa" }, h("strong", null, "Transferência bancária"),
    h("span", null, [dados.titular, dados.banco, dados.agencia && `Ag. ${dados.agencia}`, dados.conta && `Conta ${dados.conta}`].filter(Boolean).join(" · ")),
    dados.pix_chave ? h("small", null, `Também tem Pix: ${dados.pix_chave}`) : null);
  const cc = pixCopiaECola({ tipo: dados.pix_tipo, chave: dados.pix_chave, nome: dados.titular || nome, valor });
  return h("div", { class: "pix-caixa" },
    h("strong", null, `Pix · ${TIPOS_PIX.find((t) => t[0] === dados.pix_tipo)?.[1] || "chave"}: `, h("code", null, dados.pix_chave)),
    dados.titular ? h("small", null, `Titular: ${dados.titular}`) : null,
    h("div", { class: "acoes-linha" },
      botao("Copiar chave", () => copiar(dados.pix_chave, "Chave Pix copiada."), "sec peq"),
      valor > 0 ? botao(`Copiar Pix de ${moeda(valor)}`, () => copiar(cc, "Pix copia e cola copiado. Cole no app do banco."), "ouro peq") : null),
    h("small", null, "Confira o nome do recebedor no app do banco antes de confirmar."));
}

export function editarDadosPagamento(atual, depois) {
  modal("Como quer receber", (fechar) => {
    const form = formulario([
      { nome: "preferencia", rotulo: "Prefere receber por", tipo: "select", valor: atual?.preferencia || "pix", opcoes: PREFERENCIAS_PAG },
      { nome: "pix_tipo", rotulo: "Tipo da chave Pix", tipo: "select", valor: atual?.pix_tipo || "cpf", opcoes: TIPOS_PIX },
      { nome: "pix_chave", rotulo: "Chave Pix", valor: atual?.pix_chave, placeholder: "CPF, celular, e-mail ou chave aleatória" },
      { nome: "titular", rotulo: "Nome do titular da conta", valor: atual?.titular },
      { nome: "banco", rotulo: "Banco", valor: atual?.banco },
      { nome: "agencia", rotulo: "Agência", valor: atual?.agencia },
      { nome: "conta", rotulo: "Conta", valor: atual?.conta },
      { nome: "observacao", rotulo: "Observação", valor: atual?.observacao, placeholder: "Ex.: pagar toda sexta" },
    ], async (v) => {
      if (v.preferencia === "pix" && !v.pix_chave) throw new Error("Informe a chave Pix.");
      await q(sb.from("dados_pagamento").upsert({ ...v, usuario_id: estado.eu.id, atualizado_em: new Date().toISOString() }));
      fechar(); aviso("Dados de recebimento salvos. Só o gestor das suas obras vê."); depois?.();
    });
    const ajustar = () => {
      const p = form.querySelector("[name=preferencia]").value;
      for (const n of ["banco", "agencia", "conta"]) form.querySelector(`[name=${n}]`).closest(".campo").hidden = p !== "transferencia";
      for (const n of ["pix_tipo", "pix_chave"]) form.querySelector(`[name=${n}]`).closest(".campo").hidden = p === "dinheiro";
      form.querySelector("[name=titular]").closest(".campo").hidden = p === "dinheiro";
    };
    form.addEventListener("change", ajustar); ajustar();
    return form;
  });
}

// ---------------------------------------------------------------------
// Profissional: meus ganhos
// ---------------------------------------------------------------------
export async function secaoGanhos(depois, { obraId = null } = {}) {
  const g = await rpc("meus_ganhos");
  const obras = g.obras.filter((o) => !obraId || o.obra_id === obraId);
  const props = g.propostas.filter((p) => !obraId || p.obra_id === obraId);
  const aReceber = obras.reduce((s, o) => s + Math.max(0, Number(o.saldo)), 0);
  const ganho = obras.reduce((s, o) => s + Number(o.devido), 0);
  const pago = obras.reduce((s, o) => s + Number(o.pago), 0);

  const cartaoProposta = (p) => h("div", { class: "proposta-cartao" },
    h("strong", null, p.tipo === "empreitada" ? `Proposta de empreitada · ${p.obra}` : `Nova proposta de valor · ${p.obra}`),
    h("span", { class: "ganho-valor" }, p.forma === "empreitada" ? moeda(p.valor) : `${moeda(p.valor)} ${unidadeForma(p.forma)}`),
    p.etapa ? h("small", null, `Etapa: ${p.etapa}`) : null,
    p.descricao ? h("small", null, p.descricao) : null,
    h("div", { class: "acoes-linha" },
      botao("Aceitar", async () => {
        await rpc(p.tipo === "empreitada" ? "responder_empreitada" : "responder_proposta", { p_id: p.id, p_aceitar: true });
        aviso("Proposta aceita."); depois();
      }, "verde"),
      botao("Recusar", () => modal("Recusar proposta", (fechar) => formulario([{ nome: "motivo", rotulo: "Motivo (o gestor vê)", tipo: "textarea" }], async (v) => {
        await rpc(p.tipo === "empreitada" ? "responder_empreitada" : "responder_proposta", { p_id: p.id, p_aceitar: false, p_motivo: v.motivo });
        fechar(); aviso("Proposta recusada."); depois();
      }, { botao: "Recusar" })), "sec")));

  const cartaoObra = (o) => h("div", { class: "ganho-cartao" },
    h("div", { class: "ganho-topo" }, h("strong", null, o.obra),
      h("span", { class: "ganho-valor" + (o.saldo > 0 ? " positivo" : "") }, o.saldo >= 0 ? moeda(o.saldo) : `${moeda(-o.saldo)} adiantado`)),
    h("small", null, o.forma ? (o.forma === "empreitada" ? "Empreitada" : `${nomeForma(o.forma)} · ${moeda(o.valor)} ${unidadeForma(o.forma)}`) : "Sem valor combinado",
      o.vinculo === "interno" ? " · funcionário interno" : ""),
    h("div", { class: "ganho-linhas" },
      h("span", null, `Dias trabalhados`), h("span", null, String(o.dias)),
      o.faltas ? [h("span", null, "Faltas"), h("span", null, String(o.faltas))] : null,
      Number(o.apurado) ? [h("span", null, "Pelos dias"), h("span", null, moeda(o.apurado))] : null,
      Number(o.empreitadas) ? [h("span", null, `Empreitadas (${moeda(o.empreitadas)} combinadas)`), h("span", null, moeda(o.empreitadas_ganho))] : null,
      h("span", null, "Já recebeu"), h("span", null, moeda(o.pago)),
      h("span", null, h("strong", null, "A receber")), h("span", null, h("strong", null, moeda(Math.max(0, o.saldo))))));

  return secao(obraId ? "Meus ganhos nesta obra" : "Meus ganhos",
    !obraId ? h("div", { class: "kpis" },
      kpi("A receber", moeda(aReceber), "somando as obras", "verde"),
      kpi("Ganho até agora", moeda(ganho), "dias + empreitadas"),
      kpi("Já recebido", moeda(pago), null, "azul")) : null,
    props.length ? h("div", { class: "pilha" }, props.map(cartaoProposta)) : null,
    obras.length ? h("div", { class: "pilha" }, obras.map(cartaoObra)) : h("p", { class: "vazio" }, "Quando entrar numa obra, seus ganhos aparecem aqui."),
    h("p", { class: "dica" }, "Dias contam pela presença no diário e pelos registros de trabalho. Empreitada conta pelo andamento da etapa."),
    h("div", { class: "acoes-linha" },
      g.dados ? h("small", null, `Recebe por: ${PREFERENCIAS_PAG.find((p) => p[0] === g.dados.preferencia)?.[1]}${g.dados.pix_chave ? ` (${g.dados.pix_chave})` : ""} `) : h("small", { class: "alerta" }, "Informe sua chave Pix para o gestor pagar. "),
      botao(g.dados ? "Alterar Pix / forma de receber" : "Informar Pix / forma de receber", () => editarDadosPagamento(g.dados, depois), "sec peq")),
    !obraId && g.pagamentos.length ? h("details", null, h("summary", null, "Últimos pagamentos"), tabela([
      { t: "Data", v: (p) => data(p.pago_em) }, { t: "Obra", v: (p) => p.obra }, { t: "Referência", v: (p) => p.referencia },
      { t: "Valor", v: (p) => moeda(p.valor), classe: "num" },
    ], g.pagamentos)) : null);
}

/** Vínculo de funcionário interno aguardando confirmação */
export async function secaoVinculos(depois) {
  const vs = (await rpc("meus_vinculos").catch(() => [])).filter((v) => v.status === "pendente");
  if (!vs.length) return null;
  return secao("Confirme seu vínculo", vs.map((v) => h("div", { class: "proposta-cartao" },
    h("strong", null, `${v.gestor} registrou você como funcionário interno`),
    h("small", null, [v.cargo, `${moeda(v.valor)} ${unidadeForma(v.forma)}`].filter(Boolean).join(" · ")),
    h("small", null, "Confirmando, o gestor pode colocar você nas obras dele sem convite."),
    h("div", { class: "acoes-linha" },
      botao("Confirmar", async () => { await rpc("responder_vinculo", { p_id: v.id, p_aceitar: true }); aviso("Vínculo confirmado."); depois(); }, "verde"),
      botao("Não sou funcionário", async () => { await rpc("responder_vinculo", { p_id: v.id, p_aceitar: false }); depois(); }, "sec")))));
}

// ---------------------------------------------------------------------
// Gestor / financeiro: quanto deve pagar e contas das compras
// ---------------------------------------------------------------------
export function registrarPagamento({ obra_id, usuario_id, nome, forma, saldo, dados }, depois) {
  const sugest = Math.max(0, Number(saldo || 0));
  modal(`Pagar ${nome}`, (fechar) => {
    const caixa = h("div");
    const form = formulario([
      { nome: "valor", rotulo: "Valor (R$)", tipo: "number", passo: "0.01", min: 0.01, obrigatorio: true, valor: sugest ? sugest.toFixed(2) : null },
      { nome: "tipo", rotulo: "Tipo", tipo: "select", valor: TIPO_PAG[forma] || "diaria",
        opcoes: [["diaria", "Diárias"], ["semanal", "Semana"], ["mensal", "Salário mensal"], ["empreitada", "Empreitada"], ["outro", "Outro / adiantamento"]] },
      { nome: "referencia", rotulo: "Referência", obrigatorio: true, valor: `Pagamento ${data(hoje())}`, placeholder: "Semana 12/12 a 18/12" },
      { nome: "pago_em", rotulo: "Pago em", tipo: "date", obrigatorio: true, valor: hoje() },
    ], async (v) => {
      await q(sb.from("pagamentos").insert({ ...v, obra_id, profissional_id: usuario_id }));
      fechar(); aviso("Pagamento lançado."); depois?.();
    }, { botao: "Lançar pagamento" });
    const valor = form.querySelector("[name=valor]");
    const atualizar = () => limpar(caixa, caixaPagamento(dados, nome, Number(valor.value || 0)));
    valor.addEventListener("input", atualizar); atualizar();
    return [caixa, form];
  });
}

export async function secaoAPagar(depois) {
  const [linhas, contas] = await Promise.all([rpc("a_pagar").catch(() => []), rpc("contas_a_pagar").catch(() => [])]);
  const pessoas = new Map();
  for (const l of linhas) {
    const p = pessoas.get(l.usuario_id) || { ...l, obras: [], total: 0 };
    p.obras.push(l); p.total += Math.max(0, Number(l.saldo));
    pessoas.set(l.usuario_id, p);
  }
  const lista = [...pessoas.values()].filter((p) => p.total > 0 || p.obras.some((o) => Number(o.devido) > 0)).sort((a, b) => b.total - a.total);
  const totalMao = lista.reduce((s, p) => s + p.total, 0);
  const hojeStr = hoje();
  const vencidas = contas.filter((c) => c.vencimento && c.vencimento < hojeStr);
  const proximas = contas.filter((c) => !c.vencimento || c.vencimento >= hojeStr);
  const totalContas = contas.reduce((s, c) => s + Number(c.valor), 0);
  if (!lista.length && !contas.length) return null;

  return secao("A pagar",
    h("div", { class: "kpis" },
      kpi("Mão de obra", moeda(totalMao), `${lista.filter((p) => p.total > 0).length} pessoa(s)`, totalMao > 0 ? "vermelho" : "verde"),
      kpi("Contas de compras", moeda(totalContas), vencidas.length ? `${vencidas.length} vencida(s)` : `${contas.length} parcela(s)`, vencidas.length ? "vermelho" : "azul")),
    lista.length ? h("div", { class: "pilha" }, lista.map((p) => h("div", { class: "ganho-cartao" },
      h("div", { class: "ganho-topo" }, h("span", null, h("strong", null, p.nome), h("small", null, ` @${p.usuario}${p.vinculo === "interno" ? " · interno" : ""}`)),
        h("span", { class: "ganho-valor" + (p.total > 0 ? "" : " positivo") }, moeda(p.total))),
      h("div", { class: "ganho-linhas" }, p.obras.flatMap((o) => [
        h("span", null, `${o.obra} · ${o.forma === "empreitada" ? "empreitada" : `${o.dias} dia(s)`}${Number(o.empreitadas_ganho) && o.forma !== "empreitada" ? " + empreitada" : ""}`),
        h("span", null, o.saldo > 0 ? moeda(o.saldo) : o.saldo < 0 ? `${moeda(-o.saldo)} adiantado` : "em dia")])),
      caixaPagamento(p.pagamento, p.nome, p.total),
      h("div", { class: "acoes-linha" }, p.obras.filter((o) => o.saldo > 0).map((o) =>
        botao(p.obras.length > 1 ? `Lançar pagamento · ${o.obra}` : "Lançar pagamento", () => registrarPagamento({ ...o, dados: p.pagamento }, depois), "ouro peq")))))) : null,
    contas.length ? h("details", { open: vencidas.length > 0 }, h("summary", null, `Contas das compras (${contas.length})`),
      tabelaContas([...vencidas, ...proximas], depois)) : null);
}

export function tabelaContas(contas, depois, { comObra = true } = {}) {
  const hojeStr = hoje();
  return tabela([
    { t: "Vence", v: (c) => c.vencimento ? h("span", { class: c.vencimento < hojeStr ? "conta-vencida" : "" }, data(c.vencimento)) : "a combinar" },
    comObra ? { t: "Obra", v: (c) => c.obra } : null,
    { t: "Fornecedor", v: (c) => c.fornecedor || "—" },
    { t: "Forma", v: (c) => `${nomeFormaCompra(c.forma)}${c.total > 1 ? ` · ${c.numero}/${c.total}` : ""}` },
    { t: "Valor", v: (c) => h("strong", null, moeda(c.valor)), classe: "num" },
    { t: "", v: (c) => botao("Marcar paga", async () => {
        if (!(await confirmar(`Marcar a parcela de ${moeda(c.valor)} como paga hoje?`, { ok: "Paga" }))) return;
        await q(sb.from("parcelas_compra").update({ pago_em: hoje() }).eq("id", c.id)); aviso("Parcela paga."); depois?.();
      }, "verde peq") },
  ].filter(Boolean), contas, { vazio: "Nenhuma conta em aberto." });
}

