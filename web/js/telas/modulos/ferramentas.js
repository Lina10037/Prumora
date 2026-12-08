import { sb, q, rpc, funcao, num, moeda, data, dataHora, hoje } from "../../sb.js";
import { h, limpar, cartao, tabela, selo, modal, formulario, aviso, botao, confirmar } from "../../ui.js";
import { icone } from "../../icones.js";
import { COBRANCA } from "../../constantes.js";
import { lerCodigo, imprimirEtiquetas } from "../../codigos.js";

const EST = { disponivel: ["Disponível", "verde"], em_uso: ["Em uso", "azul"], quebrada: ["Quebrada", "vermelho"],
              manutencao: ["Em manutenção", "amarelo"], inativa: ["Inativa", "cinza"], alugada: ["Alugada p/ terceiro", "roxo"] };
const FONTE = { rede: "Energia elétrica", bateria: "Bateria", solar: "Energia solar" };
let filtroEstado = "todas", filtroTexto = "";

export async function render(ctx, el) {
  const obra = ctx.obra.id;
  const vindo = sessionStorage.getItem("prumora_busca_ferr");
  if (vindo) { filtroTexto = vindo; filtroEstado = "todas"; sessionStorage.removeItem("prumora_busca_ferr"); }
  const inicioMes = new Date(); inicioMes.setDate(1);
  const [ferramentas, emprestimos, plugs, usos, ocorr, alugueis, fornecedores] = await Promise.all([
    q(sb.from("ferramentas").select("*, plugs(id, nome, online, ligado, potencia_atual_w, amperagem), dono:usuarios!ferramentas_dono_id_fkey(nome_exibicao), fornecedores(nome)").order("nome")),
    q(sb.from("emprestimos").select("*, usuarios!emprestimos_profissional_id_fkey(nome_exibicao)").eq("obra_id", obra).is("devolvido_em", null)),
    q(sb.from("plugs").select("*").eq("obra_id", obra).order("nome")),
    q(sb.from("usos_ferramenta").select("*").eq("obra_id", obra).gte("inicio", inicioMes.toISOString().slice(0, 10))),
    q(sb.from("ocorrencias_ferramenta").select("*, resp:usuarios!ocorrencias_ferramenta_responsavel_id_fkey(nome_exibicao)").eq("obra_id", obra).order("criado_em", { ascending: false })),
    ctx.financeiro ? q(sb.from("alugueis_ferramenta").select("*").eq("obra_id", obra).eq("status", "ativo")) : Promise.resolve([]),
    ctx.gestor ? q(sb.from("fornecedores").select("id, nome").order("nome")) : Promise.resolve([]),
  ]);
  const recarregar = () => render(ctx, el);
  const empDe = (id) => emprestimos.find((e) => e.ferramenta_id === id);
  const usoAberto = (id) => usos.find((u) => u.ferramenta_id === id && !u.fim);
  const aluguelDe = (id) => alugueis.find((a) => a.ferramenta_id === id);
  const kwhSim = usos.reduce((t, u) => t + Number(u.kwh || 0), 0);
  const pendIndeniz = ocorr.filter((o) => o.tipo === "quebra" && o.indenizar === null &&
    ferramentas.find((f) => f.id === o.ferramenta_id)?.propriedade === "propria_profissional");
  const pode = ctx.pode("ferramentas");

  const cartaoFerr = (f) => {
    const e = empDe(f.id), u = usoAberto(f.id), a = aluguelDe(f.id);
    const comigo = e && e.profissional_id === ctx.eu.id;
    const acoes = [];
    if (pode) {
      if (f.estado === "disponivel") {
        acoes.push(botao(ctx.gestor ? "Pegar / emprestar" : "Pegar ferramenta", () => ctx.gestor ? emprestar(ctx, f, recarregar) : pegar(ctx, f, recarregar), "ouro peq"));
        if (ctx.financeiro && f.propriedade === "obra") acoes.push(botao("Alugar p/ terceiro", () => alugar(ctx, f, recarregar), "sec peq"));
      }
      if (f.estado === "em_uso" && e && (comigo || ctx.gestor)) acoes.push(botao("Devolver", () => devolver(e, f, recarregar), "sec peq"));
      if (f.eletrica && f.fonte_energia === "rede" && f.medir_consumo && !f.plug_id && ["em_uso", "disponivel"].includes(f.estado)) {
        acoes.push(u ? botao("Parar uso", async () => { const k = await rpc("parar_uso", { p_uso: u.id }); aviso(`Uso encerrado: ${num(k, 3)} kWh (simulado).`); recarregar(); }, "perigo peq")
          : botao("Iniciar uso", async () => { await rpc("iniciar_uso", { p_ferramenta: f.id, p_obra: obra }); aviso("Contando o tempo de uso."); recarregar(); }, "verde peq"));
      }
      if (f.plugs) acoes.push(controlePlug(f.plugs, recarregar));
      if (!["quebrada", "inativa", "alugada"].includes(f.estado)) acoes.push(botao("Informar quebra", () => quebra(ctx, f, recarregar), "fantasma peq"));
      if (ctx.gestor) {
        if (f.estado === "quebrada") acoes.push(botao("Enviar p/ manutenção", () => estado(f, "manutencao", recarregar, obra), "sec peq"), botao("Inativar", () => estado(f, "inativa", recarregar, obra), "fantasma peq"));
        if (f.estado === "manutencao") acoes.push(botao("Voltou da manutenção", () => estado(f, "disponivel", recarregar, obra), "verde peq"), botao("Inativar", () => estado(f, "inativa", recarregar, obra), "fantasma peq"));
        if (f.estado === "inativa") acoes.push(botao("Reativar", () => estado(f, "disponivel", recarregar, obra), "sec peq"));
      }
      if (f.estado === "alugada" && a && ctx.financeiro) acoes.push(botao("Receber de volta", () => receberAluguel(a, f, recarregar), "verde peq"));
    }
    acoes.push(botao("Histórico", () => historico(ctx, f), "fantasma peq"));
    if (ctx.gestor) acoes.push(h("button", { type: "button", class: "fantasma", title: "Etiqueta", "aria-label": "Etiqueta",
      onclick: () => imprimirEtiquetas([etiquetaFerr(f)], { titulo: `Etiqueta ${f.codigo}` }) }, icone("codigo", { tam: 16 })));
    if (ctx.gestor) acoes.push(h("button", { type: "button", class: "fantasma", onclick: () => editar(ctx, f, plugs, fornecedores, recarregar), "aria-label": "Editar" }, icone("editar", { tam: 16 })));

    return h("article", { class: "ferr" },
      h("div", { class: "ferr-ico" }, icone(f.eletrica ? "raio" : "ferramentas", { tam: 22 })),
      h("div", { class: "ferr-info" },
        h("div", { class: "linha" }, h("strong", null, f.nome), selo(...EST[f.estado])),
        h("small", null, h("code", null, f.codigo), f.tipo ? ` · ${f.tipo}` : "",
          f.eletrica ? ` · ${FONTE[f.fonte_energia] || "Elétrica"}${f.potencia_w ? ` ${f.potencia_w} W` : ""}` : " · Não elétrica",
          f.usa_acessorio ? " · usa acessórios" : ""),
        h("div", { class: "acoes-linha", style: { marginTop: ".25rem" } },
          f.propriedade === "propria_profissional" ? selo(`Própria de ${f.dono?.nome_exibicao || "profissional"}`, "amarelo")
            : f.propriedade === "alugada_terceiro" ? selo(`Alugada de ${f.fornecedores?.nome || "terceiro"}`, "roxo") : null,
          e ? h("small", null, `Com ${e.usuarios?.nome_exibicao || "alguém"} desde ${dataHora(e.saida_em)}`) : null,
          u ? selo(`Em uso desde ${dataHora(u.inicio)}`, "verde") : null,
          a ? h("small", null, `Alugada para ${a.cliente}${a.previsao_retorno ? " até " + data(a.previsao_retorno) : ""}`) : null),
        h("div", { class: "acoes-linha", style: { marginTop: ".5rem" } }, acoes)));
  };

  const lista = h("div", { class: "lista-ferr" });
  let visiveis = [];
  const desenhar = () => {
    const t = filtroTexto.trim().toLowerCase();
    const fs = ferramentas.filter((f) => (filtroEstado === "todas" ? f.estado !== "inativa" : f.estado === filtroEstado) &&
      (!t || `${f.nome} ${f.codigo} ${f.tipo || ""} ${f.patrimonio || ""} ${(f.codigos_barras || []).join(" ")}`.toLowerCase().includes(t)));
    visiveis = fs;
    limpar(lista, fs.length ? fs.map(cartaoFerr) : h("p", { class: "vazio" }, "Nenhuma ferramenta com esse filtro."));
  };
  desenhar();
  if (ctx.gestor) ctx.fab({ texto: "Ferramenta", icone: "mais", fn: () => editar(ctx, null, plugs, fornecedores, recarregar) });

  limpar(el,
    h("div", { class: "titulo-linha" },
      h("div", null, h("h2", { style: { margin: 0 } }, "Ferramentas"),
        h("small", null, `${ferramentas.filter((f) => f.estado === "disponivel").length} disponíveis · ${ferramentas.filter((f) => f.estado === "em_uso").length} em uso · ${ferramentas.filter((f) => f.estado === "quebrada").length} quebradas`)),
      ctx.gestor ? h("button", { class: "ouro", onclick: () => editar(ctx, null, plugs, fornecedores, recarregar) }, icone("mais"), "Nova ferramenta") : null),
    pendIndeniz.length && ctx.financeiro ? cartao("Indenização a decidir", null, pendIndeniz.map((o) => {
      const f = ferramentas.find((x) => x.id === o.ferramenta_id);
      return h("div", { class: "linha", style: { padding: ".5rem 0", borderTop: "1px solid var(--linha)" } },
        h("span", null, h("strong", null, `${f.nome} (${f.codigo})`), ` de ${f.dono?.nome_exibicao || "profissional"} quebrou em ${data(o.criado_em)}`,
          h("br"), h("small", null, `Estava com: ${o.resp?.nome_exibicao || "—"} · ${o.observacao || ""}`)),
        h("span", { class: "acoes-linha" },
          botao("Indenizar", () => indenizar(o, f, recarregar), "verde peq"),
          botao("Não indenizar", async () => { await rpc("decidir_indenizacao", { p_ocorrencia: o.id, p_indenizar: false }); recarregar(); }, "sec peq")));
    })) : null,
    cartao("Todas as ferramentas", null,
      h("div", { class: "filtros" },
        h("div", { class: "filtros-linha" },
          h("label", { class: "busca" }, icone("busca", { tam: 18 }),
            h("input", { type: "search", placeholder: "Nome, tipo ou código (FER-…)", value: filtroTexto, oninput: (e) => { filtroTexto = e.target.value; desenhar(); } })),
          botao([icone("codigo", { tam: 18 }), " Escanear"], async (ev) => {
            const cod = await lerCodigo({ dica: "Leia a etiqueta da ferramenta (FER-…) ou o código de patrimônio." });
            if (!cod) return;
            const c = cod.replace(/\s/g, "").toUpperCase();
            const f = ferramentas.find((x) => [x.codigo, x.patrimonio, ...(x.codigos_barras || [])].some((k) => String(k || "").toUpperCase() === c));
            if (!f) {
              const r = await rpc("buscar_codigo", { p_obra: obra, p_codigo: cod });
              if (r?.tipo === "material") { aviso(`É o material ${r.codigo} · ${r.nome} (veja no Almoxarifado).`); return; }
              return aviso(`Nenhuma ferramenta com o código ${cod}.`, "erro");
            }
            filtroTexto = f.codigo; filtroEstado = "todas";
            const inp = ev.target.closest(".filtros").querySelector("input"); if (inp) inp.value = f.codigo;
            desenhar();
          }, "ouro peq botao-ler"),
          ctx.gestor ? botao("Etiquetas", () => imprimirEtiquetas(visiveis.map(etiquetaFerr), { titulo: "Etiquetas das ferramentas" }), "sec peq") : null),
        h("div", { class: "chips" }, [["todas", "Todas"], ["disponivel", "Disponíveis"], ["em_uso", "Em uso"], ["quebrada", "Quebradas"], ["manutencao", "Manutenção"], ["alugada", "Alugadas"], ["inativa", "Inativas"]]
          .map(([k, t]) => h("button", { type: "button", class: "chip" + (k === filtroEstado ? " ativa" : ""), onclick: (ev) => {
            filtroEstado = k; ev.currentTarget.parentNode.querySelectorAll(".chip").forEach((c) => c.classList.toggle("ativa", c === ev.currentTarget)); desenhar(); } }, t)))),
      lista),
    cartao("Energia das ferramentas neste mês", null,
      h("p", null, `Uso simulado (Iniciar/Parar uso): `, h("strong", null, `${num(kwhSim, 2)} kWh`),
        h("small", null, " — é só um cálculo da obra, não entra no financeiro.")),
      ctx.gestor ? [h("h3", null, "Tomadas inteligentes"), tabela([
        { t: "Tomada", v: (p) => [p.nome, h("small", null, ` ${p.amperagem}A`)] },
        { t: "Status", v: (p) => p.online ? selo("Online", "verde") : selo("Offline", "cinza") },
        { t: "Potência", v: (p) => p.potencia_atual_w === null ? "—" : `${num(p.potencia_atual_w, 0)} W`, classe: "num" },
        { t: "Controle", v: (p) => controlePlug(p, recarregar) },
      ], plugs, { vazio: "Sem tomadas cadastradas (Dados da obra → Tomadas). Sem tomada, use Iniciar/Parar uso." })] : null));
}

const etiquetaFerr = (f) => ({ codigo: f.codigo, nome: f.nome, linha2: [f.tipo, f.patrimonio && f.patrimonio !== f.codigo ? `Patr. ${f.patrimonio}` : null].filter(Boolean).join(" · ") });

function controlePlug(p, recarregar) {
  const acionar = (ligar) => botao(ligar ? "Ligar" : "Desligar", async () => {
    await funcao("plug", { plug_id: p.id, ligar }); aviso(ligar ? "Tomada ligada." : "Tomada desligada."); recarregar();
  }, ligar ? "verde peq" : "sec peq");
  return h("span", { class: "acoes-linha" }, p.online ? selo(p.ligado ? "Tomada ligada" : "Tomada desligada", p.ligado ? "verde" : "cinza") : selo("Tomada offline", "cinza"), acionar(true), acionar(false));
}

async function pegar(ctx, f, recarregar) {
  if (!(await confirmar(`Pegar ${f.nome} (${f.codigo})? Ela fica no seu nome até devolver.`, { ok: "Pegar" }))) return;
  await rpc("pegar_ferramenta", { p_ferramenta: f.id, p_obra: ctx.obra.id }); aviso("Ferramenta no seu nome."); recarregar();
}

function emprestar(ctx, f, recarregar) {
  modal(`Entregar ${f.nome}`, (fechar) => formulario([
    { nome: "profissional", rotulo: "Para", tipo: "select", obrigatorio: true,
      opcoes: [[ctx.eu.id, "Eu mesmo (gestor)"], ...ctx.profissionais.map((m) => [m.usuario_id, m.usuarios.nome_exibicao])] },
    { nome: "prevista", rotulo: "Devolver até", tipo: "date" },
  ], async (v) => {
    await rpc("emprestar_ferramenta", { p_ferramenta: f.id, p_obra: ctx.obra.id, p_profissional: v.profissional, p_prevista: v.prevista });
    fechar(); aviso("Ferramenta entregue."); recarregar();
  }, { botao: "Entregar" }));
}

function devolver(e, f, recarregar) {
  modal(`Devolver ${f.nome}`, (fechar) => formulario([
    { nome: "estado", rotulo: "Como voltou", tipo: "select", opcoes: [["ok", "Funcionando"], ["avariada", "Quebrada / com defeito"]] },
    { nome: "obs", rotulo: "Observação", tipo: "textarea", linhas: 2 },
  ], async (v) => {
    const plug = await rpc("devolver_ferramenta", { p_emprestimo: e.id, p_estado: v.estado, p_obs: v.obs });
    if (plug) { try { await funcao("plug", { plug_id: plug, ligar: false }); } catch { /* tomada offline */ } }
    fechar(); aviso("Devolução registrada."); recarregar();
  }, { botao: "Devolver" }));
}

function quebra(ctx, f, recarregar) {
  modal(`Informar quebra: ${f.nome}`, (fechar) => [
    h("p", { class: "dica" }, "Fica registrado quem estava com a ferramenta neste momento. O gestor decide manutenção ou inativação."),
    formulario([{ nome: "obs", rotulo: "O que aconteceu", tipo: "textarea", obrigatorio: true }], async (v) => {
      await rpc("informar_quebra", { p_ferramenta: f.id, p_obra: ctx.obra.id, p_obs: v.obs }); fechar(); aviso("Quebra informada ao gestor."); recarregar();
    }, { botao: "Informar quebra" }),
  ]);
}

async function estado(f, novo, recarregar, obra) {
  const txt = { manutencao: "Enviar para manutenção", disponivel: "Marcar como disponível", inativa: "Inativar (não vamos consertar)" }[novo];
  modal(txt, (fechar) => formulario([{ nome: "obs", rotulo: "Observação", tipo: "textarea" }], async (v) => {
    await rpc("mudar_estado_ferramenta", { p_ferramenta: f.id, p_estado: novo, p_obs: v.obs, p_obra: obra }); fechar(); recarregar();
  }, { botao: "Confirmar" }));
}

function indenizar(o, f, recarregar) {
  modal(`Indenizar ${f.dono?.nome_exibicao || "profissional"}`, (fechar) => formulario([
    { nome: "valor", rotulo: "Valor da indenização (R$)", tipo: "number", passo: "0.01", min: 0.01, obrigatorio: true },
  ], async (v) => {
    await rpc("decidir_indenizacao", { p_ocorrencia: o.id, p_indenizar: true, p_valor: v.valor }); fechar(); aviso("Indenização lançada no financeiro."); recarregar();
  }, { botao: "Lançar indenização" }));
}

function alugar(ctx, f, recarregar) {
  modal(`Alugar ${f.nome} para terceiro`, (fechar) => formulario([
    { nome: "cliente", rotulo: "Para quem", obrigatorio: true },
    { nome: "contato", rotulo: "Telefone / contato", tipo: "tel" },
    { nome: "cobranca", rotulo: "Tipo de cobrança", tipo: "select", opcoes: COBRANCA },
    { nome: "valor", rotulo: "Valor (R$)", tipo: "number", passo: "0.01", min: 0.01, obrigatorio: true },
    { nome: "previsao", rotulo: "Previsão de devolução", tipo: "date" },
    { nome: "obs", rotulo: "Observação", tipo: "textarea", linhas: 2 },
  ], async (v) => {
    await rpc("alugar_ferramenta", { p_ferramenta: f.id, p_obra: ctx.obra.id, p_cliente: v.cliente, p_contato: v.contato, p_cobranca: v.cobranca,
      p_valor: v.valor, p_previsao: v.previsao, p_obs: v.obs });
    fechar(); aviso("Ferramenta alugada. Fica como Alugada até voltar."); recarregar();
  }, { botao: "Alugar" }), { largo: true });
}

function receberAluguel(a, f, recarregar) {
  const dias = Math.max(1, Math.ceil((Date.now() - new Date(a.inicio + "T12:00:00")) / 864e5));
  const sugestao = a.cobranca === "diaria" ? a.valor * dias : a.cobranca === "semanal" ? a.valor * Math.ceil(dias / 7)
    : a.cobranca === "mensal" ? a.valor * Math.ceil(dias / 30) : a.valor;
  modal(`Devolução do aluguel: ${f.nome}`, (fechar) => [
    h("p", { class: "dica" }, `${a.cliente} · desde ${data(a.inicio)} (${dias} dia(s)) · ${moeda(a.valor)} ${COBRANCA.find((c) => c[0] === a.cobranca)?.[1].toLowerCase()}`),
    formulario([
      { nome: "valor", rotulo: "Valor recebido (R$)", tipo: "number", passo: "0.01", min: 0, valor: Number(sugestao.toFixed(2)) },
      { nome: "estado", rotulo: "Como voltou", tipo: "select", opcoes: [["ok", "Funcionando"], ["avariada", "Com defeito"]] },
    ], async (v) => {
      await rpc("receber_aluguel", { p_aluguel: a.id, p_valor_recebido: v.valor, p_estado: v.estado }); fechar(); aviso("Recebido e lançado como receita."); recarregar();
    }, { botao: "Confirmar" }),
  ]);
}

async function historico(ctx, f) {
  const [oc, emp, aces, usos] = await Promise.all([
    q(sb.from("ocorrencias_ferramenta").select("*, resp:usuarios!ocorrencias_ferramenta_responsavel_id_fkey(nome_exibicao), inf:usuarios!ocorrencias_ferramenta_informado_por_fkey(nome_exibicao)").eq("ferramenta_id", f.id).order("criado_em", { ascending: false })),
    q(sb.from("emprestimos").select("*, usuarios!emprestimos_profissional_id_fkey(nome_exibicao)").eq("ferramenta_id", f.id).order("saida_em", { ascending: false }).limit(30)),
    q(sb.from("movimentacoes").select("*, itens(nome, codigo, unidade), usuarios!movimentacoes_usuario_id_fkey(nome_exibicao)").eq("ferramenta_id", f.id).order("criado_em", { ascending: false })),
    q(sb.from("usos_ferramenta").select("*").eq("ferramenta_id", f.id).order("inicio", { ascending: false }).limit(30)),
  ]);
  const TIPO = { quebra: "Quebra", manutencao: "Manutenção", retorno: "Voltou", inativacao: "Inativada", reativacao: "Reativada" };
  modal(`${f.nome} · ${f.codigo}`, [
    h("h3", null, "Ocorrências"), tabela([
      { t: "Data", v: (o) => dataHora(o.criado_em) }, { t: "O quê", v: (o) => TIPO[o.tipo] },
      { t: "Responsável no momento", v: (o) => o.resp?.nome_exibicao || "—" }, { t: "Informado por", v: (o) => o.inf?.nome_exibicao || "—" },
      { t: "Obs.", v: (o) => [o.observacao || "", o.indenizar ? ` · indenizado ${moeda(o.valor_indenizacao)}` : o.indenizar === false ? " · sem indenização" : ""] },
    ], oc, { vazio: "Sem ocorrências." }),
    f.usa_acessorio ? [h("h3", null, "Acessórios usados (troca por desgaste)"), tabela([
      { t: "Data", v: (m) => dataHora(m.criado_em) }, { t: "Acessório / modelo", v: (m) => `${m.itens.codigo} · ${m.itens.nome}` },
      { t: "Qtd.", v: (m) => `${num(m.quantidade, 3)} ${m.itens.unidade}` }, { t: "Retirado por", v: (m) => m.usuarios?.nome_exibicao },
    ], aces.filter((m) => m.tipo === "saida_uso"), { vazio: "Nenhum acessório retirado." })] : null,
    h("h3", null, "Quem usou"), tabela([
      { t: "Com", v: (e) => e.usuarios?.nome_exibicao }, { t: "Saída", v: (e) => dataHora(e.saida_em) },
      { t: "Devolução", v: (e) => e.devolvido_em ? `${dataHora(e.devolvido_em)} · ${e.estado_devolucao === "ok" ? "ok" : "com defeito"}` : "Em uso" },
    ], emp, { vazio: "Nunca foi emprestada." }),
    f.medir_consumo ? [h("h3", null, "Uso simulado"), tabela([
      { t: "Início", v: (u) => dataHora(u.inicio) }, { t: "Fim", v: (u) => u.fim ? dataHora(u.fim) : "em uso" },
      { t: "kWh", v: (u) => u.kwh === null ? "—" : num(u.kwh, 3), classe: "num" },
    ], usos, { vazio: "Nenhum uso registrado." })] : null,
  ], { largo: true });
}

function editar(ctx, f, plugs, fornecedores, recarregar) {
  const campos = [
    { nome: "nome", rotulo: "Nome", obrigatorio: true, valor: f?.nome, placeholder: "Esmerilhadeira Makita 4½”" },
    { nome: "tipo", rotulo: "Tipo", valor: f?.tipo, placeholder: "Esmerilhadeira, martelo, serra mármore…" },
    { nome: "codigo", rotulo: "Código", valor: f?.codigo, placeholder: "Gerado sozinho (FER-00001)" },
    { nome: "propriedade", rotulo: "De quem é", tipo: "select", valor: f?.propriedade || "obra",
      opcoes: [["obra", "Da obra / da empresa"], ["propria_profissional", "Própria do profissional"], ["alugada_terceiro", "Alugada de terceiro (locadora)"]] },
    { nome: "dono_id", rotulo: "Dono (profissional)", tipo: "select", valor: f?.dono_id, opcoes: [["", "—"], ...ctx.profissionais.map((m) => [m.usuario_id, m.usuarios.nome_exibicao])] },
    { nome: "fornecedor_id", rotulo: "Locadora", tipo: "select", valor: f?.fornecedor_id, opcoes: [["", "—"], ...fornecedores.map((x) => [x.id, x.nome])] },
    { nome: "aluguel_cobranca", rotulo: "Cobrança do aluguel", tipo: "select", valor: f?.aluguel_cobranca || "diaria", opcoes: COBRANCA },
    { nome: "aluguel_valor", rotulo: "Valor do aluguel (R$)", tipo: "number", passo: "0.01", min: 0, valor: f?.aluguel_valor },
    { nome: "aluguel_inicio", rotulo: "Aluguel desde", tipo: "date", valor: f?.aluguel_inicio || hoje() },
    { nome: "aluguel_fim", rotulo: "Devolver à locadora até", tipo: "date", valor: f?.aluguel_fim },
    { nome: "eletrica", rotulo: "É elétrica?", tipo: "select", valor: f?.eletrica ? "1" : "0", opcoes: [["0", "Não (martelo, pá, nível…)"], ["1", "Sim"]] },
    { nome: "fonte_energia", rotulo: "Tipo de consumo", tipo: "select", valor: f?.fonte_energia || "rede", opcoes: [["rede", "Energia elétrica (tomada)"], ["bateria", "Bateria"], ["solar", "Energia solar"]] },
    { nome: "medir_consumo", rotulo: "Contar o consumo de energia?", tipo: "select", valor: f?.medir_consumo ? "1" : "0", opcoes: [["0", "Não"], ["1", "Sim"]] },
    { nome: "potencia_w", rotulo: "Potência (W)", tipo: "number", min: 0, valor: f?.potencia_w, dica: "Acima de 1000 W use tomada de 16A ou 20A." },
    { nome: "plug_id", rotulo: "Tomada inteligente", tipo: "select", valor: f?.plug_id, opcoes: [["", "Sem tomada (usar Iniciar/Parar uso)"], ...plugs.map((p) => [p.id, `${p.nome} (${p.amperagem}A)`])],
      dica: "A tomada precisa da API Tuya configurada. Sem ela, o uso é simulado pelo tempo." },
    { nome: "usa_acessorio", rotulo: "Usa acessório que desgasta?", tipo: "select", valor: f?.usa_acessorio ? "1" : "0", opcoes: [["0", "Não"], ["1", "Sim (disco, broca, bit, lâmina…)"]] },
    { nome: "observacao", rotulo: "Observação", tipo: "textarea", linhas: 2, valor: f?.observacao },
  ];
  modal(f ? `Editar ${f.codigo}` : "Nova ferramenta", (fechar) => {
    const form = formulario(campos, async (v) => {
      for (const k of ["eletrica", "medir_consumo", "usa_acessorio"]) v[k] = v[k] === "1";
      for (const k of ["dono_id", "fornecedor_id", "plug_id", "codigo", "aluguel_fim"]) if (!v[k]) v[k] = null;
      if (v.propriedade !== "propria_profissional") v.dono_id = null;
      if (v.propriedade !== "alugada_terceiro") { v.fornecedor_id = null; v.aluguel_valor = null; v.aluguel_fim = null; v.aluguel_inicio = null; }
      if (v.propriedade === "propria_profissional" && !v.dono_id) throw new Error("Escolha o profissional dono da ferramenta.");
      if (!v.eletrica) { v.fonte_energia = null; v.medir_consumo = false; v.plug_id = null; }
      if (v.fonte_energia !== "rede") { v.medir_consumo = false; v.plug_id = null; }
      const plug = plugs.find((p) => p.id === v.plug_id);
      if (plug && v.potencia_w > 1000 && plug.amperagem === 10) throw new Error("Acima de 1000 W não pode usar tomada de 10A.");
      let salvo;
      if (f) salvo = await q(sb.from("ferramentas").update(v).eq("id", f.id).select().single());
      else salvo = await q(sb.from("ferramentas").insert(v).select().single());
      if (v.propriedade === "alugada_terceiro" && v.aluguel_valor > 0 && !f && ctx.financeiro &&
          await confirmar(`Lançar ${moeda(v.aluguel_valor)} de aluguel no financeiro desta obra agora?`, { ok: "Lançar" })) {
        await q(sb.from("lancamentos").insert({ obra_id: ctx.obra.id, tipo: "despesa", categoria: "aluguel_equipamento",
          descricao: `Aluguel de ${salvo.nome} (${salvo.codigo})`, valor: v.aluguel_valor, fornecedor_id: v.fornecedor_id, origem_tipo: "ferramenta", origem_id: salvo.id }));
      }
      fechar(); aviso(`Ferramenta ${salvo.codigo} salva.`); recarregar();
    });
    const campo = (n) => form.querySelector(`[name="${n}"]`).closest(".campo");
    const val = (n) => form.querySelector(`[name="${n}"]`).value;
    const ajustar = () => {
      const prop = val("propriedade"), el = val("eletrica") === "1", rede = val("fonte_energia") === "rede", med = val("medir_consumo") === "1";
      campo("dono_id").hidden = prop !== "propria_profissional";
      for (const n of ["fornecedor_id", "aluguel_cobranca", "aluguel_valor", "aluguel_inicio", "aluguel_fim"]) campo(n).hidden = prop !== "alugada_terceiro";
      campo("fonte_energia").hidden = !el;
      campo("medir_consumo").hidden = !(el && rede);
      campo("potencia_w").hidden = !(el && rede && med);
      campo("plug_id").hidden = !(el && rede && med);
    };
    form.addEventListener("change", ajustar);
    ajustar();
    if (f && ctx.gestor) form.append(botao("Excluir ferramenta", async () => {
      if (!(await confirmar(`Excluir ${f.nome}? Prefira Inativar para manter o histórico.`, { perigo: true, ok: "Excluir" }))) return;
      await q(sb.from("ferramentas").delete().eq("id", f.id)); fechar(); recarregar();
    }, "perigo peq"));
    return form;
  }, { largo: true });
}
