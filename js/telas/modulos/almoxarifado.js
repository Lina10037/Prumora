import { sb, q, rpc, num, moeda, data, dataHora } from "../../sb.js";
import { h, limpar, cartao, tabela, selo, modal, formulario, aviso, botao, confirmar } from "../../ui.js";
import { icone } from "../../icones.js";
import { CATEGORIAS_MATERIAL, numReq } from "../../constantes.js";
import { lerCodigo, botaoLer, imprimirEtiquetas } from "../../codigos.js";

const TIPOS_ITEM = [["consumivel", "Material / consumível"], ["epi", "EPI"], ["acessorio", "Acessório de ferramenta (desgaste)"]];
const NOME_MOV = {
  entrada_compra: "Entrada (compra)", entrada_avulsa: "Entrada avulsa", saida_uso: "Saída para uso", devolucao: "Devolução",
  transferencia_saida: "Transferência (saída)", transferencia_entrada: "Transferência (entrada)", perda: "Perda/avaria",
  ajuste_mais: "Ajuste +", ajuste_menos: "Ajuste −", estorno: "Estorno", venda: "Venda de sobra", doacao: "Doação de sobra",
  devolucao_compra: "Devolução ao fornecedor",
};
const ST_RET = { pendente: ["Pendente", "azul"], aprovada: ["Aprovada", "verde"], recusada: ["Recusada", "vermelho"], cancelada: ["Cancelada", "cinza"] };
let filtroTexto = "", filtroTipo = "todos";

const normCod = (c) => String(c || "").replace(/\s/g, "").toUpperCase();
/** acha o material pelo código do sistema (MAT-…) ou pelo código de barras do produto */
export const acharPorCodigo = (itens, cod) => { const c = normCod(cod); return itens.find((i) => normCod(i.codigo) === c || (i.codigos_barras || []).includes(c)); };
const etiquetaDe = (i) => ({ codigo: i.codigo, nome: i.nome, linha2: [i.unidade, i.categoria].filter(Boolean).join(" · ") });

const unidadesDe = (i) => [[i.unidade, 1], ...(i.unidades_uso || []).filter((u) => u.unidade && u.fator > 0).map((u) => [u.unidade, Number(u.fator)])];

export async function render(ctx, el) {
  const obra = ctx.obra.id;
  const [itens, saldos, retiradas, movs, ferramentas, lotes, reqs, entregas] = await Promise.all([
    q(sb.from("itens").select("*").eq("ativo", true).neq("tipo", "ferramenta").order("nome")),
    q(sb.from("estoque_saldos").select("*").eq("obra_id", obra)),
    q(sb.from("retiradas").select("*, itens(nome, unidade, codigo), usuarios!retiradas_solicitante_id_fkey(nome_exibicao), ferramentas(nome, codigo)")
      .eq("obra_id", obra).order("criado_em", { ascending: false }).limit(100)),
    q(sb.from("movimentacoes").select("*, itens(nome, unidade, codigo), usuarios!movimentacoes_usuario_id_fkey(nome_exibicao), ferramentas(nome, codigo)")
      .eq("obra_id", obra).is("arquivada_em", null).order("criado_em", { ascending: false }).limit(150)),
    q(sb.from("ferramentas").select("id, nome, codigo, usa_acessorio, estado").eq("usa_acessorio", true).order("nome")),
    ctx.financeiro ? q(sb.from("estoque_lotes").select("*, fornecedores(nome)").eq("obra_id", obra).gt("quantidade_restante", 0).order("criado_em")) : Promise.resolve([]),
    q(sb.from("requisicoes").select("id, numero").eq("obra_id", obra)).catch(() => []),
    q(sb.from("epi_entregas").select("*, itens(nome, unidade, epi_retornavel), usuarios!epi_entregas_usuario_id_fkey(nome_exibicao)").eq("obra_id", obra).order("entregue_em", { ascending: false }).limit(300)).catch(() => []),
  ]);
  const estornados = new Set(movs.filter((m) => m.estorno_de).map((m) => m.estorno_de));
  const recarregar = () => render(ctx, el);
  const pode = ctx.pode("almoxarifado");
  const saldoDe = (id) => saldos.find((s) => s.item_id === id) || { quantidade: 0, aberto: 0 };
  const lotesDe = (id) => lotes.filter((l) => l.item_id === id);
  const valorDe = (id) => lotesDe(id).reduce((t, l) => t + l.quantidade_restante * l.custo_unitario, 0);
  const auxilio = { itens, saldoDe, ferramentas, recarregar };
  const podeEntregar = (ctx.gestor || ctx.perms.responsavel) && pode;

  const lista = h("div");
  const desenhar = () => {
    const t = filtroTexto.trim().toLowerCase();
    const filtrados = itens.filter((i) =>
      (filtroTipo === "todos" ? i.situacao !== "parado" : filtroTipo === "parado" ? i.situacao === "parado" : i.tipo === filtroTipo && i.situacao !== "parado") &&
      (!t || `${i.nome} ${i.codigo} ${i.categoria || ""} ${(i.codigos_barras || []).join(" ")}`.toLowerCase().includes(t)) &&
      (ctx.gestor || Number(saldoDe(i.id).quantidade) > 0));
    limpar(lista, tabela([
      { t: "Código", v: (i) => h("code", null, i.codigo) },
      { t: "Material", v: (i) => [h("strong", null, i.nome), i.categoria ? h("small", null, ` · ${i.categoria}`) : null,
          i.tipo === "acessorio" ? [" ", selo("Acessório", "roxo")] : i.tipo === "epi" ? [" ", selo("EPI", "azul")] : null,
          i.uso_geral ? [" ", selo("Uso geral", "cinza")] : null, i.situacao === "parado" ? [" ", selo("Parado", "amarelo")] : null,
          i.retirada_aprova ? [" ", selo("Retirada com aprovação", "roxo")] : i.retirada_max ? [" ", selo(`Até ${num(i.retirada_max, 3)} ${i.unidade} por pedido`, "roxo")] : null] },
      { t: "Saldo", v: (i) => {
          const s = saldoDe(i.id);
          const baixo = i.estoque_minimo > 0 && s.quantidade < i.estoque_minimo;
          return [h("strong", { class: baixo ? "alerta" : "" }, `${num(s.quantidade, 3)} ${i.unidade}`),
            Number(s.aberto) > 0 ? [" ", selo(`${num(s.aberto, 3)} ${i.unidade} aberto`, "amarelo")] : null,
            baixo ? [" ", selo("abaixo do mínimo", "vermelho")] : null];
        }, classe: "num" },
      ctx.financeiro ? { t: "Valor em estoque", v: (i) => lotesDe(i.id).length
          ? h("button", { type: "button", class: "fantasma", onclick: () => verLotes(i, lotesDe(i.id)) }, moeda(valorDe(i.id)), lotesDe(i.id).length > 1 ? ` (${lotesDe(i.id).length} lotes)` : "")
          : "—", classe: "num" } : null,
      ctx.gestor ? { t: "", v: (i) => h("div", { class: "acoes-linha" },
          h("button", { type: "button", class: "fantasma", onclick: () => imprimirEtiquetas([etiquetaDe(i)], { titulo: `Etiqueta ${i.codigo}` }), "aria-label": "Etiqueta", title: "Etiqueta" }, icone("codigo", { tam: 16 })),
          h("button", { type: "button", class: "fantasma", onclick: () => editarItem(i, recarregar), "aria-label": "Editar" }, icone("editar", { tam: 16 }))) } : null,
    ].filter(Boolean), filtrados, { vazio: "Nenhum material com esse filtro." }));
    ultimosFiltrados = filtrados;
    if (filtroTipo === "epi") lista.append(painelEpi(ctx, { itens, entregas, saldoDe, podeEntregar, recarregar }));
  };
  let ultimosFiltrados = [];
  const campoBusca = h("input", { type: "search", placeholder: "Nome, código (MAT-…) ou código de barras", value: filtroTexto,
    oninput: (e) => { filtroTexto = e.target.value; desenhar(); },
    onkeydown: (e) => { if (e.key === "Enter") { e.preventDefault(); const i = acharPorCodigo(itens, campoBusca.value); if (i) acoesDoMaterial(i); } } });
  const acoesDoMaterial = (i) => {
    const s = saldoDe(i.id);
    modal(`${i.codigo} · ${i.nome}`, (fechar) => [
      h("p", null, `Saldo nesta obra: `, h("strong", null, `${num(s.quantidade, 3)} ${i.unidade}`),
        Number(s.aberto) > 0 ? ` (${num(s.aberto, 3)} ${i.unidade} aberto)` : ""),
      h("div", { class: "botoes-grandes" },
        pode ? botao("Pedir retirada", () => { fechar(); pedir(ctx, "retirada", auxilio, i); }, "ouro") : null,
        pode ? botao("Devolver sobra", () => { fechar(); pedir(ctx, "devolucao", auxilio, i); }, "sec") : null,
        ctx.gestor ? botao("Imprimir etiqueta", () => { fechar(); imprimirEtiquetas([etiquetaDe(i)]); }, "sec") : null,
        ctx.gestor ? botao("Editar material", () => { fechar(); editarItem(i, recarregar); }, "sec") : null),
    ]);
  };
  const escanear = async () => {
    const cod = await lerCodigo();
    if (!cod) return;
    const local = acharPorCodigo(itens, cod);
    if (local) { filtroTexto = local.codigo; campoBusca.value = local.codigo; desenhar(); return acoesDoMaterial(local); }
    const achado = await rpc("buscar_codigo", { p_obra: ctx.obra.id, p_codigo: cod });
    if (achado?.tipo === "ferramenta") {
      sessionStorage.setItem("prumora_busca_ferr", achado.codigo);
      aviso(`É a ferramenta ${achado.codigo} · ${achado.nome}.`); location.hash = `#/obra/${ctx.obra.id}/ferramentas`; return;
    }
    if (!ctx.gestor) return aviso(`O código ${cod} não está cadastrado. Peça ao gestor para ligar ao material.`, "erro");
    ligarCodigo(cod, itens, recarregar);
  };
  desenhar();

  if (pode) ctx.fab({ texto: "Pedir retirada", icone: "almoxarifado", fn: () => pedir(ctx, "retirada", auxilio) });

  limpar(el,
    pode ? h("div", { class: "barra-acoes" },
      botao("Pedir retirada", () => pedir(ctx, "retirada", auxilio), "ouro"),
      botao("Devolver sobra", () => pedir(ctx, "devolucao", auxilio), "sec"),
      ctx.gestor ? botao("+ Material", () => editarItem(null, recarregar), "sec") : null,
      ctx.gestor ? botao("Movimentar", () => movimentar(ctx, itens, recarregar), "sec") : null,
      ctx.gestor ? botao("Transferir", () => transferir(ctx, itens, recarregar), "sec") : null,
      ctx.gestor ? botao("Inventário", () => inventario(ctx, itens, saldoDe, recarregar), "sec") : null,
      ctx.financeiro ? botao("Vender / doar sobra", () => sobra(ctx, itens, saldoDe, recarregar), "sec") : null) : null,
    cartao("Estoque da obra", null,
      h("div", { class: "filtros" },
        h("div", { class: "filtros-linha" },
          h("label", { class: "busca" }, icone("busca", { tam: 18 }), campoBusca),
          botao([icone("codigo", { tam: 18 }), " Escanear"], escanear, "ouro peq botao-ler"),
          ctx.gestor ? botao("Etiquetas", () => imprimirEtiquetas(ultimosFiltrados.map(etiquetaDe), { titulo: "Etiquetas dos materiais" }), "sec peq") : null),
        h("div", { class: "chips" }, [["todos", "Todos"], ["consumivel", "Materiais"], ["acessorio", "Acessórios"], ["epi", "EPI"], ["parado", "Parados"]].map(([k, t]) =>
          h("button", { type: "button", class: "chip" + (k === filtroTipo ? " ativa" : ""), onclick: (e) => {
            filtroTipo = k; e.currentTarget.parentNode.querySelectorAll(".chip").forEach((c) => c.classList.toggle("ativa", c === e.currentTarget)); desenhar(); } }, t)))),
      lista),

    cartao(ctx.gestor ? "Pedidos de retirada e devolução" : "Meus pedidos", null, tabela([
      { t: "Quando", v: (r) => dataHora(r.criado_em) },
      { t: "Quem", v: (r) => r.usuarios?.nome_exibicao },
      { t: "Pedido", v: (r) => [`${r.tipo === "retirada" ? "Retirar" : "Devolver"} ${num(r.quantidade, 3)} ${r.itens.unidade} de ${r.itens.nome}`,
          r.epi_alerta && r.status === "pendente" ? [h("br"), h("small", { class: "alerta" }, `⚠ ${r.epi_alerta}`)] : null,
          r.epi_liberado_por ? [" ", selo("EPI liberada fora do prazo", "amarelo")] : null,
          r.unidade_informada && r.unidade_informada !== r.itens.unidade ? h("small", null, ` (${num(r.quantidade_informada, 3)} ${r.unidade_informada})`) : null,
          r.aberta ? [" ", selo("embalagem aberta", "amarelo")] : null,
          r.automatica ? [" ", selo("saída direta", "cinza")] : null,
          r.status === "pendente" && r.aguarda && !r.epi_alerta ? [h("br"), h("small", null, `Esperando o gestor: ${r.aguarda}`)] : null] },
      { t: "Para", v: (r) => r.ferramentas ? `${r.ferramentas.nome} (${r.ferramentas.codigo})` : ctx.nomeEtapa(r.etapa_id) },
      { t: "Situação", v: (r) => [selo(...ST_RET[r.status]), r.observacao ? h("small", null, ` ${r.observacao}`) : null] },
      { t: "", v: (r) => r.status !== "pendente" ? null
          : ctx.gestor ? h("div", { class: "acoes-linha" },
              botao(r.epi_alerta ? "Liberar EPI" : "Aprovar", async () => {
                if (r.epi_alerta && !(await confirmar(`${r.epi_alerta}\n\nLiberar mesmo assim? Fica registrado que você liberou fora do prazo.`, { ok: "Liberar" }))) return;
                await rpc("decidir_retirada", { p_id: r.id, p_aprovar: true, p_liberar_prazo: !!r.epi_alerta }); aviso("Aprovado e lançado."); recarregar();
              }, r.epi_alerta ? "ouro peq" : "verde peq"),
              botao("Recusar", () => recusarRetirada(r, recarregar), "sec peq"))
          : r.solicitante_id === ctx.eu.id ? botao("Cancelar", async () => { await rpc("cancelar_retirada", { p_id: r.id }); recarregar(); }, "sec peq") : null },
    ], retiradas, { vazio: "Nenhum pedido." })),

    cartao("Movimentações", null, tabela([
      { t: "Quando", v: (m) => dataHora(m.criado_em) },
      { t: "Tipo", v: (m) => NOME_MOV[m.tipo] },
      { t: "Material", v: (m) => [h("code", null, m.itens.codigo), ` ${m.itens.nome}`] },
      { t: "Qtd.", v: (m) => h("span", { class: m.sinal > 0 ? "positivo" : "" }, `${m.sinal > 0 ? "+" : "−"}${num(m.quantidade, 3)} ${m.itens.unidade}`), classe: "num" },
      ctx.financeiro ? { t: "Custo un.", v: (m) => m.custo_unitario === null ? "—" : moeda(m.custo_unitario), classe: "num" } : null,
      { t: "Requisição", v: (m) => m.origem_tipo === "requisicao" ? h("code", null, numReq(reqs.find((r) => r.id === m.origem_id)?.numero)) : m.origem_tipo === "retirada" ? "Retirada" : m.origem_tipo === "epi" ? "EPI" : "—" },
      { t: "Onde", v: (m) => m.ferramentas ? `${m.ferramentas.nome} (${m.ferramentas.codigo})` : ctx.nomeEtapa(m.etapa_id) },
      { t: "Por", v: (m) => m.usuarios?.nome_exibicao || "—" },
      { t: "Obs.", v: (m) => m.motivo || "" },
      ctx.gestor && pode ? { t: "", v: (m) => (["estorno", "transferencia_saida", "transferencia_entrada", "venda", "doacao", "devolucao_compra"].includes(m.tipo) || estornados.has(m.id))
          ? null : botao("Estornar", () => estornar(m, recarregar), "fantasma peq") } : null,
    ].filter(Boolean), movs)));
}

// ---------- retirada / devolução com unidade, aberto e acessório ----------
function pedir(ctx, tipo, { itens, saldoDe, ferramentas, recarregar }, pre = null) {
  const disponiveis = itens.filter((i) => i.situacao !== "parado" && (tipo === "devolucao" || Number(saldoDe(i.id).quantidade) > 0));
  if (!disponiveis.length) throw new Error(tipo === "retirada" ? "Não há material com saldo nesta obra." : "Nenhum material cadastrado.");
  const selItem = h("select", { required: true }, [h("option", { value: "" }, "Escolha o material…"),
    ...disponiveis.map((i) => h("option", { value: i.id }, `${i.codigo} · ${i.nome} (${num(saldoDe(i.id).quantidade, 3)} ${i.unidade})`))]);
  const selUn = h("select");
  const qtd = h("input", { type: "number", step: "0.001", min: "0.001", required: true, inputmode: "decimal" });
  const etapa = h("select", null, [["", "—"], ...ctx.opcoesEtapas()].map(([v, t]) => h("option", { value: v }, t)));
  const ferr = h("select", null, [h("option", { value: "" }, "Escolha a ferramenta…"), ...ferramentas.map((f) => h("option", { value: f.id }, `${f.codigo} · ${f.nome}`))]);
  const aberta = h("input", { type: "checkbox" });
  const obs = h("textarea", { rows: 2, placeholder: "Observação" });
  const info = h("div");
  const regra = h("div");
  const campoEtapa = h("div", { class: "campo" }, h("label", null, "Etapa / tarefa onde vai usar"), etapa);
  const campoFerr = h("div", { class: "campo", hidden: true }, h("label", null, "Em qual ferramenta (acessório)"), ferr);
  const campoAberta = h("label", { class: "check", hidden: tipo !== "devolucao" }, aberta, " É uma embalagem aberta (ex.: meio saco de cimento)");
  const item = () => itens.find((i) => i.id === selItem.value);

  const atualizar = () => {
    const i = item();
    limpar(selUn, (i ? unidadesDe(i) : [["un", 1]]).map(([u, f]) => h("option", { value: u, "data-f": f }, f === 1 ? u : `${u} (1 ${i.unidade} = ${num(f, 3)} ${u})`)));
    const s = i ? saldoDe(i.id) : null;
    campoFerr.hidden = !(i && i.tipo === "acessorio" && tipo === "retirada");
    campoEtapa.querySelector("label").textContent = i && (i.uso_geral || i.tipo === "acessorio") ? "Etapa (opcional: material de uso geral)" : "Etapa / tarefa onde vai usar";
    limpar(info, i && s ? h("div", { class: "aviso-compra" }, icone("almoxarifado"),
      h("span", null, `Saldo: ${num(s.quantidade, 3)} ${i.unidade}`,
        Number(s.aberto) > 0 && tipo === "retirada" ? h("strong", null, ` · Tem ${num(s.aberto, 3)} ${i.unidade} aberto: ele vai junto com o seu pedido.`) : null)) : null);
    if (i && s && Number(s.aberto) > 0 && tipo === "retirada" && !qtd.value) qtd.value = Number(s.aberto);
    limpar(regra, i ? regraRetirada(i, Number(String(qtd.value).replace(",", ".")) / Number(selUn.selectedOptions[0]?.dataset.f || 1), tipo) : null);
    if (i?.tipo === "epi" && tipo === "retirada") {
      campoEtapa.hidden = true;
      Promise.all([rpc("ultima_epi", { p_obra: ctx.obra.id, p_usuario: ctx.eu.id, p_item: i.id }), rpc("epi_bloqueio", { p_obra: ctx.obra.id, p_item: i.id, p_usuario: ctx.eu.id })])
        .then(([u, bloq]) => { if (item()?.id !== i.id) return; info.append(infoEpi(i, u, bloq, false)); }).catch(() => {});
    } else campoEtapa.hidden = false;
  };
  selItem.addEventListener("change", atualizar);
  const atualizarRegra = () => { const i = item(); limpar(regra, i ? regraRetirada(i, Number(String(qtd.value).replace(",", ".")) / Number(selUn.selectedOptions[0]?.dataset.f || 1), tipo) : null); };
  qtd.addEventListener("input", atualizarRegra); selUn.addEventListener("change", atualizarRegra);

  modal(tipo === "retirada" ? "Pedir retirada de material" : "Devolver sobra ao almoxarifado", (fechar) => {
    const btn = h("button", { type: "submit", class: "ouro" }, "Enviar pedido");
    return h("form", { class: "form", onsubmit: async (e) => {
      e.preventDefault();
      try {
        const i = item(); if (!i) throw new Error("Escolha o material.");
        const fator = Number(selUn.selectedOptions[0]?.dataset.f || 1);
        const informado = Number(String(qtd.value).replace(",", "."));
        const principal = Math.round((informado / fator) * 1000) / 1000;
        if (!(principal > 0)) throw new Error("Informe a quantidade.");
        const s = saldoDe(i.id);
        if (tipo === "retirada" && Number(s.aberto) > 0 && principal < Number(s.aberto))
          throw new Error(`Tem ${num(s.aberto, 3)} ${i.unidade} aberto: pegue pelo menos essa quantidade (o aberto vai junto).`);
        btn.disabled = true;
        const ret = await q(sb.from("retiradas").insert({ obra_id: ctx.obra.id, item_id: i.id, tipo, quantidade: principal,
          unidade_informada: selUn.value, quantidade_informada: informado, etapa_id: etapa.value || null,
          ferramenta_id: ferr.value || null, aberta: tipo === "devolucao" && aberta.checked, observacao: obs.value || null, solicitante_id: ctx.eu.id })
          .select("status, aguarda").single());
        fechar();
        aviso(ret?.status === "aprovada" ? (tipo === "retirada" ? "Retirada lançada. Pode pegar o material." : "Devolução lançada no estoque.")
          : ctx.gestor ? `Pedido criado (${ret?.aguarda || "aguardando"}). Aprove-o na lista.` : `Enviado ao gestor: ${ret?.aguarda || "precisa de aprovação"}.`);
        recarregar();
      } catch (err) { aviso(err.message, "erro"); btn.disabled = false; }
    } },
      h("div", { class: "campo largo" }, h("label", null, "Material (nome ou código)"),
        h("div", { class: "campo-com-botao" }, selItem, botaoLer((cod) => {
          const i = acharPorCodigo(disponiveis, cod);
          if (!i) return aviso(`Código ${cod} não encontrado${tipo === "retirada" ? " (ou sem saldo nesta obra)" : ""}. Escolha pelo nome.`, "erro");
          selItem.value = i.id; atualizar();
        }))), info,
      h("div", { class: "campo" }, h("label", null, "Quantidade"), qtd),
      h("div", { class: "campo" }, h("label", null, "Unidade"), selUn),
      regra, campoEtapa, campoFerr, campoAberta,
      h("div", { class: "campo largo" }, h("label", null, "Observação"), obs),
      h("div", { class: "acoes" }, btn));
  }, { largo: true });
  if (pre && disponiveis.some((i) => i.id === pre.id)) selItem.value = pre.id;
  atualizar();
}

function ligarCodigo(cod, itens, recarregar) {
  modal("Código não cadastrado", (fechar) => [
    h("p", null, "O código ", h("code", null, cod), " ainda não está em nenhum material. Escolha o material para ligar: nas próximas leituras ele aparece direto."),
    formulario([{ nome: "item", rotulo: "Material", tipo: "select", obrigatorio: true, opcoes: [["", "Escolha…"], ...itens.map((i) => [i.id, `${i.codigo} · ${i.nome}`])] }],
      async (v) => {
        const i = itens.find((x) => x.id === v.item);
        await q(sb.from("itens").update({ codigos_barras: [...(i.codigos_barras || []), cod] }).eq("id", i.id));
        fechar(); aviso(`Código ligado a ${i.nome}.`); recarregar();
      }, { botao: "Ligar código" }),
    h("p", { class: "dica" }, "Material novo? Cadastre em “+ Material” e leia o código lá."),
  ]);
}

function recusarRetirada(r, recarregar) {
  modal("Recusar pedido", (fechar) => formulario([{ nome: "obs", rotulo: "Motivo", tipo: "textarea" }], async (v) => {
    await rpc("decidir_retirada", { p_id: r.id, p_aprovar: false, p_obs: v.obs }); fechar(); recarregar();
  }, { botao: "Recusar" }));
}

const opItens = (itens) => itens.map((i) => [i.id, `${i.codigo} · ${i.nome} (${i.unidade})`]);

function movimentar(ctx, itens, recarregar) {
  modal("Movimentar estoque", (fechar) => formulario([
    { nome: "tipo", rotulo: "Tipo", tipo: "select", obrigatorio: true, opcoes: [
      ["entrada_avulsa", "Entrada avulsa (doação recebida, sobra de outra obra)"], ["saida_uso", "Saída para uso"],
      ["perda", "Perda ou avaria"], ["ajuste_mais", "Ajuste +"], ["ajuste_menos", "Ajuste −"]] },
    { nome: "item_id", rotulo: "Material", tipo: "select", obrigatorio: true, opcoes: [["", "Escolha…"], ...opItens(itens)] },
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

async function transferir(ctx, itens, recarregar) {
  const obras = await q(sb.from("obras").select("id, nome").eq("gestor_id", ctx.eu.id).neq("id", ctx.obra.id).neq("status", "finalizada"));
  if (!obras.length) throw new Error("Você não tem outra obra ativa para transferir.");
  modal("Transferir para outra obra", (fechar) => formulario([
    { nome: "item", rotulo: "Material", tipo: "select", obrigatorio: true, opcoes: [["", "Escolha…"], ...opItens(itens)] },
    { nome: "destino", rotulo: "Obra de destino", tipo: "select", obrigatorio: true, opcoes: obras.map((o) => [o.id, o.nome]) },
    { nome: "quantidade", rotulo: "Quantidade", tipo: "number", passo: "0.001", min: 0.001, obrigatorio: true },
    { nome: "motivo", rotulo: "Observação" },
  ], async (v) => {
    await rpc("transferir_item", { p_item: v.item, p_origem: ctx.obra.id, p_destino: v.destino, p_quantidade: v.quantidade, p_motivo: v.motivo });
    fechar(); aviso("Transferido."); recarregar();
  }, { botao: "Transferir" }));
}

function inventario(ctx, itens, saldoDe, recarregar) {
  const com = itens.filter((i) => Number(saldoDe(i.id).quantidade) !== 0);
  if (!com.length) throw new Error("Não há materiais com saldo nesta obra.");
  modal("Inventário físico", (fechar) => [
    h("p", { class: "dica" }, "Digite o que foi contado. As diferenças viram ajustes no estoque."),
    formulario(com.map((i) => ({ nome: i.id, rotulo: `${i.codigo} · ${i.nome} (sistema: ${num(saldoDe(i.id).quantidade, 3)} ${i.unidade})`,
      tipo: "number", passo: "0.001", min: 0, valor: saldoDe(i.id).quantidade })), async (v) => {
      const contagens = Object.entries(v).filter(([, c]) => c !== null).map(([item_id, contado]) => ({ item_id, contado }));
      const n = await rpc("ajustar_inventario", { p_obra: ctx.obra.id, p_contagens: contagens });
      fechar(); aviso(n ? `${n} ajuste(s) lançado(s).` : "Tudo confere."); recarregar();
    }, { botao: "Lançar inventário" }),
  ], { largo: true });
}

function sobra(ctx, itens, saldoDe, recarregar) {
  const com = itens.filter((i) => Number(saldoDe(i.id).quantidade) > 0);
  if (!com.length) throw new Error("Não há sobra em estoque.");
  modal("Vender ou doar sobra de material", (fechar) => formulario([
    { nome: "tipo", rotulo: "O que fazer", tipo: "select", opcoes: [["venda", "Vender (entra como receita)"], ["doacao", "Doar"]] },
    { nome: "item", rotulo: "Material", tipo: "select", obrigatorio: true, opcoes: com.map((i) => [i.id, `${i.codigo} · ${i.nome} (sobra ${num(saldoDe(i.id).quantidade, 3)} ${i.unidade})`]) },
    { nome: "quantidade", rotulo: "Quantidade", tipo: "number", passo: "0.001", min: 0.001, obrigatorio: true },
    { nome: "valor", rotulo: "Valor recebido (R$) — só venda", tipo: "number", passo: "0.01", min: 0 },
    { nome: "destino", rotulo: "Para quem" },
  ], async (v) => {
    await rpc("baixar_sobra", { p_obra: ctx.obra.id, p_item: v.item, p_quantidade: v.quantidade, p_tipo: v.tipo, p_valor: v.valor, p_destino: v.destino });
    fechar(); aviso(v.tipo === "venda" ? "Venda registrada como receita." : "Doação registrada."); recarregar();
  }, { botao: "Confirmar" }));
}

function verLotes(i, lotes) {
  modal(`Lotes de ${i.nome}`, [
    h("p", { class: "dica" }, "Cada compra fica com o próprio valor, mesmo sendo o mesmo material. A saída usa primeiro o lote mais antigo."),
    tabela([
      { t: "Entrada", v: (l) => data(l.criado_em) },
      { t: "Fornecedor", v: (l) => l.fornecedores?.nome || "—" },
      { t: "Custo un.", v: (l) => moeda(l.custo_unitario), classe: "num" },
      { t: "Restante", v: (l) => `${num(l.quantidade_restante, 3)} de ${num(l.quantidade_inicial, 3)} ${i.unidade}`, classe: "num" },
      { t: "Valor", v: (l) => moeda(l.quantidade_restante * l.custo_unitario), classe: "num" },
    ], lotes),
  ], { largo: true });
}

function editarItem(i, recarregar) {
  const usos = (i?.unidades_uso || []).map((u) => ({ ...u }));
  const linhasUso = h("div", { class: "linhas-req" });
  const addUso = (u = { unidade: "", fator: "" }) => {
    const un = h("input", { placeholder: "kg, m, litro…", value: u.unidade });
    const fa = h("input", { type: "number", step: "0.001", min: "0.001", placeholder: "quantos cabem", value: u.fator, inputmode: "decimal" });
    const linha = h("div", { class: "linha-req", style: { gridTemplateColumns: "1fr 1fr auto" } }, un, fa, h("button", { type: "button", class: "sec peq", onclick: () => linha.remove() }, "×"));
    linha._ler = () => ({ unidade: un.value.trim(), fator: Number(fa.value) });
    linhasUso.append(linha);
  };
  usos.forEach(addUso);
  let codigos = [...(i?.codigos_barras || [])];
  const listaCod = h("div", { class: "codigos-lista" });
  const desenharCod = () => limpar(listaCod, codigos.length ? codigos.map((c) => h("span", { class: "selo cinza" }, c,
    h("button", { type: "button", "aria-label": "Tirar", onclick: () => { codigos = codigos.filter((x) => x !== c); desenharCod(); } }, "×")))
    : h("small", null, "Nenhum código do fabricante ligado."));
  const addCod = (c) => { c = normCod(c); if (c && !codigos.includes(c)) codigos.push(c); desenharCod(); };
  const digCod = h("input", { placeholder: "Digite ou leia o código", inputmode: "numeric",
    onkeydown: (e) => { if (e.key === "Enter") { e.preventDefault(); addCod(digCod.value); digCod.value = ""; } } });
  desenharCod();

  modal(i ? `Editar ${i.codigo}` : "Novo material", (fechar) => {
    const form = formulario([
      { nome: "nome", rotulo: "Nome", obrigatorio: true, valor: i?.nome, placeholder: "Cimento CP-II 50kg" },
      { nome: "codigo", rotulo: "Código", valor: i?.codigo, placeholder: "Gerado sozinho (MAT-00001)", dica: "Deixe em branco para gerar." },
      { nome: "tipo", rotulo: "Tipo", tipo: "select", valor: i?.tipo || "consumivel", opcoes: TIPOS_ITEM },
      { nome: "categoria", rotulo: "Categoria", tipo: "select", valor: i?.categoria || "", opcoes: [["", "—"], ...CATEGORIAS_MATERIAL.map((c) => [c, c])] },
      { nome: "unidade", rotulo: "Unidade de compra / estoque", obrigatorio: true, valor: i?.unidade || "un", dica: "saco, m³, rolo, caixa, un…" },
      { nome: "estoque_minimo", rotulo: "Estoque mínimo", tipo: "number", passo: "0.001", min: 0, valor: i?.estoque_minimo ?? 0 },
      { nome: "uso_geral", rotulo: "Uso", tipo: "select", valor: i?.uso_geral ? "1" : "0",
        opcoes: [["0", "Precisa informar a etapa ao retirar"], ["1", "Uso geral (pregos, parafusos…) — sem etapa"]] },
      { nome: "situacao", rotulo: "Situação", tipo: "select", valor: i?.situacao || "ativo", opcoes: [["ativo", "Ativo"], ["parado", "Material parado (não aparece nos pedidos)"]] },
      { nome: "retirada_aprova", rotulo: "Retirada deste material", tipo: "select", valor: i?.retirada_aprova ? "1" : "0",
        opcoes: [["0", "Sai na hora, sem aprovação"], ["1", "Precisa da aprovação do gestor"]] },
      { nome: "retirada_max", rotulo: "Limite por pedido (opcional)", tipo: "number", passo: "0.001", min: 0, valor: i?.retirada_max,
        dica: "Acima disso o pedido espera o gestor aprovar. Em branco = sem limite." },
      { nome: "epi_retornavel", rotulo: "EPI: volta para o almoxarifado?", tipo: "select", valor: i?.epi_retornavel ? "1" : "0",
        opcoes: [["0", "Não volta (bota, luva, máscara, protetor auricular)"], ["1", "Volta no fim da obra (capacete, cinto, óculos, cinto de segurança)"]] },
      { nome: "epi_prazo_dias", rotulo: "EPI: prazo mínimo entre retiradas (dias)", tipo: "number", min: 1, valor: i?.epi_prazo_dias,
        dica: "Ex.: bota 90 dias. Se a pessoa pedir antes, só o gestor libera. Em branco = sem prazo." },
      { nome: "epi_ca", rotulo: "EPI: número do CA", valor: i?.epi_ca, placeholder: "CA 12345" },
    ], async (v) => {
      v.retirada_aprova = v.retirada_aprova === "1";
      v.retirada_max = v.retirada_max > 0 ? v.retirada_max : null;
      v.epi_retornavel = v.tipo === "epi" && v.epi_retornavel === "1";
      v.epi_prazo_dias = v.tipo === "epi" && v.epi_prazo_dias > 0 ? Math.round(v.epi_prazo_dias) : null;
      v.epi_ca = v.tipo === "epi" ? v.epi_ca || null : null;
      v.estoque_minimo = v.estoque_minimo || 0;
      v.uso_geral = v.uso_geral === "1";
      v.codigo = v.codigo || null;
      v.categoria = v.categoria || null;
      v.unidades_uso = [...linhasUso.children].map((l) => l._ler()).filter((u) => u.unidade && u.fator > 0);
      if (digCod.value.trim()) addCod(digCod.value);
      v.codigos_barras = codigos;
      if (i) await q(sb.from("itens").update(v).eq("id", i.id));
      else await q(sb.from("itens").insert(v));
      fechar(); aviso("Material salvo."); recarregar();
    });
    const ajustarEpi = () => {
      const epi = form.querySelector("[name=tipo]").value === "epi";
      for (const n of ["epi_retornavel", "epi_prazo_dias", "epi_ca"]) form.querySelector(`[name=${n}]`).closest(".campo").hidden = !epi;
    };
    form.querySelector("[name=tipo]").addEventListener("change", ajustarEpi); ajustarEpi();
    form.insertBefore(h("fieldset", null, h("legend", null, "Outras unidades de uso"),
      h("p", { class: "dica", style: { marginTop: 0 } }, "Compra em uma unidade e usa em outra. Ex.: 1 saco = 50 kg → unidade “kg”, quantos cabem “50”."),
      linhasUso, h("button", { type: "button", class: "sec peq", onclick: () => addUso() }, "+ Unidade de uso")), form.lastChild);
    form.insertBefore(h("fieldset", null, h("legend", null, "Código de barras do produto"),
      h("p", { class: "dica", style: { marginTop: 0 } }, "Leia o código que já vem no saco/caixa. Pode ligar mais de um (marcas diferentes). Areia, pedra e outros sem código: use a etiqueta do Prumora ou busque pelo nome."),
      listaCod, h("div", { class: "campo-com-botao" }, digCod, botaoLer(addCod, "Ler"))), form.lastChild);
    return form;
  }, { largo: true });
}

function estornar(m, recarregar) {
  modal("Estornar movimentação", (fechar) => [
    h("p", null, `${NOME_MOV[m.tipo]} de ${num(m.quantidade, 3)} ${m.itens.unidade} de ${m.itens.nome}. O estorno lança o movimento contrário; nada é apagado.`),
    formulario([{ nome: "motivo", rotulo: "Motivo", obrigatorio: true }], async (v) => {
      await rpc("estornar_movimentacao", { p_id: m.id, p_motivo: v.motivo }); fechar(); aviso("Estornado."); recarregar();
    }, { botao: "Estornar" }),
  ]);
}

// ---------- EPI: quem está com cada uma, última retirada e prazo ----------
function regraRetirada(i, qtdPrincipal, tipo) {
  if (tipo !== "retirada") return h("small", { class: "dica" }, i.retirada_aprova ? "A devolução espera o gestor confirmar." : "A devolução entra no estoque na hora.");
  if (i.retirada_aprova) return h("small", { class: "dica" }, "Este material precisa da aprovação do gestor.");
  if (i.retirada_max && qtdPrincipal > i.retirada_max) return h("small", { class: "alerta" }, `Acima do limite de ${num(i.retirada_max, 3)} ${i.unidade} por pedido: vai esperar o gestor aprovar.`);
  return h("small", { class: "dica" }, `Sai na hora, sem esperar aprovação${i.retirada_max ? ` (limite ${num(i.retirada_max, 3)} ${i.unidade} por pedido)` : ""}.`);
}

const diasDesde = (d) => Math.max(0, Math.floor((Date.now() - new Date(d).getTime()) / 86400000));
function infoEpi(i, ultima, bloqueio, gestor) {
  return h("div", { class: "aviso-compra" + (bloqueio ? " epi-bloqueio" : "") }, icone(bloqueio ? "alerta" : "capacete"),
    h("span", null,
      ultima ? [`Última vez que pegou ${ultima.item_id === i.id ? "esta EPI" : `EPI (${ultima.item})`}: `, h("strong", null, `há ${ultima.dias} dia(s)`), ` em "${ultima.obra}" (${data(ultima.data)}).`]
        : "Nunca pegou esta EPI nas suas obras.",
      i.epi_prazo_dias ? h("small", null, ` Prazo mínimo: ${i.epi_prazo_dias} dias.`) : null,
      bloqueio ? [h("br"), h("strong", null, gestor ? "Fora do prazo: marque a liberação abaixo para entregar." : "Fora do prazo: só sai com a liberação do gestor.")] : null,
      i.epi_retornavel ? [h("br"), h("small", null, "Esta EPI volta para o almoxarifado no fim da obra.")] : null));
}

function painelEpi(ctx, { itens, entregas, saldoDe, podeEntregar, recarregar }) {
  const comPessoas = entregas.filter((e) => e.retornavel && !e.devolvido_em);
  const minhas = entregas.filter((e) => e.usuario_id === ctx.eu.id);
  return h("div", { class: "pilha", style: { marginTop: "1rem" } },
    podeEntregar ? h("div", { class: "acoes-linha" }, botao([icone("capacete", { tam: 18 }), " Entregar EPI"], () => entregarEpi(ctx, itens, saldoDe, recarregar), "ouro")) : null,
    comPessoas.length ? h("div", { class: "aviso-compra" }, icone("alerta"), h("span", null, `${comPessoas.length} EPI(s) retornável(is) com a equipe. Recolha antes de finalizar a obra.`)) : null,
    h("h3", { style: { margin: ".4rem 0 0" } }, "Com quem está (EPIs que voltam)"),
    tabela([
      { t: "Pessoa", v: (e) => h("strong", null, e.usuarios?.nome_exibicao) },
      { t: "EPI", v: (e) => `${num(e.quantidade, 3)} ${e.itens?.unidade} · ${e.itens?.nome}` },
      { t: "Desde", v: (e) => `${data(e.entregue_em)} (${diasDesde(e.entregue_em)} dias)` },
      podeEntregar ? { t: "", v: (e) => botao("Receber de volta", () => receberEpi(e, recarregar), "sec peq") } : null,
    ].filter(Boolean), comPessoas, { vazio: "Nenhuma EPI retornável com a equipe." }),
    !ctx.gestor && !ctx.perms.responsavel ? [h("h3", { style: { margin: ".4rem 0 0" } }, "Minhas EPIs"), tabela([
      { t: "EPI", v: (e) => e.itens?.nome }, { t: "Recebi em", v: (e) => `${data(e.entregue_em)} (${diasDesde(e.entregue_em)} dias)` },
      { t: "Situação", v: (e) => e.devolvido_em ? selo("Devolvida", "cinza") : e.retornavel ? selo("Comigo · devolver no fim", "amarelo") : selo("É minha", "verde") },
    ], minhas, { vazio: "Você ainda não recebeu EPI nesta obra." })] : null,
    h("h3", { style: { margin: ".4rem 0 0" } }, "Entregas de EPI"),
    tabela([
      { t: "Quando", v: (e) => dataHora(e.entregue_em) },
      { t: "Pessoa", v: (e) => e.usuarios?.nome_exibicao },
      { t: "EPI", v: (e) => [`${num(e.quantidade, 3)} ${e.itens?.unidade} · ${e.itens?.nome}`, e.fora_do_prazo ? [" ", selo("liberada fora do prazo", "amarelo")] : null] },
      { t: "Tipo", v: (e) => e.retornavel ? (e.devolvido_em ? selo(`Devolvida (${e.estado_devolucao})`, e.estado_devolucao === "bom" ? "verde" : "vermelho") : selo("Retornável", "azul")) : selo("Fica com a pessoa", "cinza") },
    ], entregas.slice(0, 60), { vazio: "Nenhuma EPI entregue nesta obra." }));
}

function entregarEpi(ctx, itens, saldoDe, recarregar) {
  const epis = itens.filter((i) => i.tipo === "epi" && i.situacao !== "parado");
  if (!epis.length) throw new Error("Cadastre as EPIs em “+ Material” com o tipo EPI.");
  const pessoa = h("select", null, [h("option", { value: "" }, "Escolha a pessoa…"), ...ctx.profissionais.map((m) => h("option", { value: m.usuario_id }, m.usuarios.nome_exibicao))]);
  const epi = h("select", null, [h("option", { value: "" }, "Escolha a EPI…"), ...epis.map((i) => h("option", { value: i.id }, `${i.nome} (estoque ${num(saldoDe(i.id).quantidade, 3)} ${i.unidade})`))]);
  const qtd = h("input", { type: "number", min: "1", step: "1", value: "1", inputmode: "numeric" });
  const obs = h("input", { placeholder: "Tamanho, cor… (opcional)" });
  const info = h("div");
  const liberar = h("input", { type: "checkbox" });
  const campoLiberar = h("label", { class: "check", hidden: true }, liberar, " Liberar fora do prazo (decisão do gestor)");
  let bloqueio = null;
  const atualizar = async () => {
    limpar(info); campoLiberar.hidden = true; bloqueio = null;
    const i = epis.find((x) => x.id === epi.value);
    if (!pessoa.value) return;
    const [geral, doItem, bloq] = await Promise.all([
      rpc("ultima_epi", { p_obra: ctx.obra.id, p_usuario: pessoa.value }),
      i ? rpc("ultima_epi", { p_obra: ctx.obra.id, p_usuario: pessoa.value, p_item: i.id }) : null,
      i ? rpc("epi_bloqueio", { p_obra: ctx.obra.id, p_item: i.id, p_usuario: pessoa.value }) : null]).catch(() => [null, null, null]);
    bloqueio = bloq;
    limpar(info,
      geral ? h("p", { class: "dica", style: { margin: 0 } }, `Última EPI desta pessoa: ${geral.item}, há ${geral.dias} dia(s), na obra "${geral.obra}".`) : h("p", { class: "dica", style: { margin: 0 } }, "Esta pessoa ainda não pegou EPI nas suas obras."),
      i ? infoEpi(i, doItem, bloq, ctx.gestor) : null);
    campoLiberar.hidden = !(bloq && ctx.gestor);
  };
  pessoa.addEventListener("change", atualizar); epi.addEventListener("change", atualizar);
  modal("Entregar EPI", (fechar) => {
    const btn = h("button", { type: "submit", class: "ouro" }, "Entregar");
    return h("form", { class: "pilha", onsubmit: async (e) => {
      e.preventDefault();
      try {
        if (!pessoa.value || !epi.value) throw new Error("Escolha a pessoa e a EPI.");
        if (bloqueio && !ctx.gestor) throw new Error("Fora do prazo: só o gestor pode liberar.");
        if (bloqueio && !liberar.checked) throw new Error("Fora do prazo: marque a liberação para entregar.");
        btn.disabled = true;
        await rpc("entregar_epi", { p_obra: ctx.obra.id, p_item: epi.value, p_usuario: pessoa.value, p_quantidade: Number(qtd.value || 1), p_liberar_prazo: liberar.checked, p_obs: obs.value || null });
        fechar(); aviso("EPI entregue e baixada do estoque."); recarregar();
      } catch (err) { aviso(err.message, "erro"); btn.disabled = false; }
    } },
      h("div", { class: "form" },
        h("div", { class: "campo" }, h("label", null, "Para quem"), h("div", { class: "campo-com-botao" }, pessoa, botaoLer(async (cod) => {
          const r = await rpc("buscar_codigo", { p_obra: ctx.obra.id, p_codigo: cod }).catch(() => null);
          if (r?.tipo !== "pessoa") return aviso(`Crachá ${cod} não é de ninguém desta obra.`, "erro");
          pessoa.value = r.id; atualizar();
        }, "Crachá", { titulo: "Ler crachá", dica: "Leia o código do crachá (FUN-…) da pessoa." }))),
        h("div", { class: "campo" }, h("label", null, "EPI"), epi),
        h("div", { class: "campo" }, h("label", null, "Quantidade"), qtd),
        h("div", { class: "campo" }, h("label", null, "Observação"), obs)),
      info, campoLiberar,
      h("div", { class: "acoes" }, btn));
  }, { largo: true });
}

function receberEpi(e, recarregar) {
  modal(`Receber ${e.itens?.nome} de ${e.usuarios?.nome_exibicao}`, (fechar) => formulario([
    { nome: "estado", rotulo: "Como voltou", tipo: "select", opcoes: [["bom", "Em bom estado (volta para o estoque)"], ["danificado", "Danificada (não volta para o estoque)"], ["perdido", "Perdida / não devolveu"]] },
    { nome: "obs", rotulo: "Observação" },
  ], async (v) => {
    await rpc("devolver_epi", { p_entrega: e.id, p_estado: v.estado, p_obs: v.obs }); fechar(); aviso("Devolução registrada."); recarregar();
  }, { botao: "Confirmar" }));
}
