import { sb, q, rpc, funcao, num, moeda, data, dataHora } from "../../sb.js";
import { h, limpar, secao, tabela, selo, modal, formulario, aviso, botao } from "../../ui.js";

const EST = { disponivel: ["Disponível", "verde"], em_uso: ["Em uso", "azul"], manutencao: ["Manutenção", "amarelo"], baixada: ["Baixada", "cinza"] };

export async function render(ctx, el) {
  const obra = ctx.obra.id;
  const desde = new Date(Date.now() - 30 * 864e5).toISOString().slice(0, 10);
  const [ferramentas, emprestimos, plugs, energia] = await Promise.all([
    q(sb.from("ferramentas").select("*, plugs(id, nome, online, ligado, potencia_atual_w, amperagem)").order("nome")),
    q(sb.from("emprestimos").select("*, ferramentas(nome, patrimonio, plug_id, potencia_w), usuarios!emprestimos_profissional_id_fkey(nome_exibicao)")
      .eq("obra_id", obra).order("saida_em", { ascending: false }).limit(100)),
    q(sb.from("plugs").select("*").eq("obra_id", obra).order("nome")),
    q(sb.from("vw_energia_diaria").select("*").eq("obra_id", obra).gte("dia", desde)),
  ]);
  const recarregar = () => render(ctx, el);
  const abertos = emprestimos.filter((e) => !e.devolvido_em);
  const meus = ctx.gestor ? abertos : abertos.filter((e) => e.profissional_id === ctx.eu.id);
  const plugDe = (id) => plugs.find((p) => p.id === id);
  const kwhFerr = {};
  for (const d of energia) if (d.ferramenta_id) {
    kwhFerr[d.ferramenta_id] ??= { kwh: 0, custo: 0 };
    kwhFerr[d.ferramenta_id].kwh += Number(d.kwh); kwhFerr[d.ferramenta_id].custo += Number(d.custo);
  }

  limpar(el,
    secao(ctx.gestor ? "Ferramentas emprestadas agora" : "Ferramentas comigo", tabela([
      { t: "Ferramenta", v: (e) => `${e.ferramentas.nome} (${e.ferramentas.patrimonio})` },
      { t: "Com", v: (e) => e.usuarios?.nome_exibicao },
      { t: "Desde", v: (e) => dataHora(e.saida_em) },
      { t: "Devolver até", v: (e) => data(e.devolucao_prevista) },
      { t: "Tomada", v: (e) => controlePlug(plugDe(e.ferramentas.plug_id), recarregar) },
      ctx.gestor && ctx.pode("almoxarifado") ? { t: "", v: (e) => botao("Registrar devolução", () => devolver(e, recarregar), "sec peq") } : null,
    ].filter(Boolean), meus, { vazio: "Nenhuma ferramenta emprestada." })),

    ctx.gestor ? secao("Ferramentas (patrimônio)",
      h("div", { class: "acoes esquerda" },
        botao("+ Ferramenta", () => editarFerramenta(null, plugs, recarregar), "sec peq"),
        ctx.pode("almoxarifado") ? botao("Emprestar", () => emprestar(ctx, ferramentas, recarregar), "peq") : null),
      tabela([
        { t: "Ferramenta", v: (f) => [f.nome, h("br"), h("small", null, f.patrimonio + (f.potencia_w ? ` · ${f.potencia_w} W` : ""))] },
        { t: "Estado", v: (f) => selo(...EST[f.estado]) },
        { t: "Tomada", v: (f) => f.plugs ? `${f.plugs.nome} (${f.plugs.amperagem}A)` : "—" },
        { t: "Últimos 30 dias", v: (f) => kwhFerr[f.id] ? `${num(kwhFerr[f.id].kwh, 2)} kWh · ${moeda(kwhFerr[f.id].custo)}` : "—" },
        { t: "", v: (f) => botao("Editar", () => editarFerramenta(f, plugs, recarregar), "sec peq") },
      ], ferramentas)) : null,

    ctx.gestor ? secao("Tomadas desta obra", tabela([
      { t: "Tomada", v: (p) => [p.nome, h("br"), h("small", null, `${p.amperagem}A · ${p.device_id}`)] },
      { t: "Status", v: (p) => p.online ? selo("Online", "verde") : selo("Offline", "cinza") },
      { t: "Potência", v: (p) => p.potencia_atual_w === null ? "—" : `${num(p.potencia_atual_w, 0)} W` },
      { t: "Leitura", v: (p) => dataHora(p.ultima_leitura_em) },
      { t: "Controle", v: (p) => controlePlug(p, recarregar) },
    ], plugs, { vazio: "Cadastre as tomadas em Ajustes." })) : null,

    secao("Histórico de empréstimos", tabela([
      { t: "Ferramenta", v: (e) => e.ferramentas.nome },
      { t: "Com", v: (e) => e.usuarios?.nome_exibicao },
      { t: "Saída", v: (e) => dataHora(e.saida_em) },
      { t: "Devolução", v: (e) => e.devolvido_em ? [dataHora(e.devolvido_em), " ", selo(e.estado_devolucao === "ok" ? "OK" : "Avariada", e.estado_devolucao === "ok" ? "verde" : "vermelho")] : "—" },
      { t: "Horas fora", v: (e) => num(((e.devolvido_em ? new Date(e.devolvido_em) : new Date()) - new Date(e.saida_em)) / 36e5, 1) },
    ], emprestimos.filter((e) => e.devolvido_em))));
}

function controlePlug(p, recarregar) {
  if (!p) return "—";
  const acionar = (ligar) => botao(ligar ? "Ligar" : "Desligar", async () => {
    await funcao("plug", { plug_id: p.id, ligar });
    aviso(ligar ? "Tomada ligada." : "Tomada desligada."); recarregar();
  }, ligar ? "peq" : "sec peq");
  return h("div", { class: "acoes-linha" },
    p.online ? selo(p.ligado ? "Ligada" : "Desligada", p.ligado ? "verde" : "cinza") : selo("Offline", "cinza"),
    acionar(true), acionar(false));
}

function editarFerramenta(f, plugs, recarregar) {
  modal(f ? "Editar ferramenta" : "Nova ferramenta", (fechar) => formulario([
    { nome: "nome", rotulo: "Nome", obrigatorio: true, valor: f?.nome, placeholder: "Martelete Makita HR2470" },
    { nome: "patrimonio", rotulo: "Nº de patrimônio", obrigatorio: true, valor: f?.patrimonio },
    { nome: "potencia_w", rotulo: "Potência (W)", tipo: "number", min: 0, valor: f?.potencia_w,
      dica: "Acima de 1000 W use só tomada inteligente de 16A ou 20A." },
    { nome: "plug_id", rotulo: "Tomada inteligente vinculada", tipo: "select", valor: f?.plug_id,
      opcoes: [["", "Nenhuma"], ...plugs.map((p) => [p.id, `${p.nome} (${p.amperagem}A)`])] },
    f ? { nome: "estado", rotulo: "Estado", tipo: "select", valor: f.estado,
          opcoes: Object.entries(EST).filter(([k]) => k !== "em_uso" || f.estado === "em_uso").map(([k, [t]]) => [k, t]) } : null,
  ].filter(Boolean), async (v) => {
    const plug = plugs.find((p) => p.id === v.plug_id);
    if (plug && v.potencia_w > 1000 && plug.amperagem === 10)
      throw new Error("Ferramenta acima de 1000 W não pode usar tomada de 10A. Use uma de 16A ou 20A.");
    if (f) await q(sb.from("ferramentas").update(v).eq("id", f.id));
    else await q(sb.from("ferramentas").insert(v));
    fechar(); aviso("Ferramenta salva."); recarregar();
  }));
}

function emprestar(ctx, ferramentas, recarregar) {
  const livres = ferramentas.filter((f) => f.estado === "disponivel");
  if (!livres.length) throw new Error("Nenhuma ferramenta disponível.");
  modal("Emprestar ferramenta", (fechar) => formulario([
    { nome: "ferramenta", rotulo: "Ferramenta", tipo: "select", obrigatorio: true, opcoes: livres.map((f) => [f.id, `${f.nome} (${f.patrimonio})`]) },
    { nome: "profissional", rotulo: "Para", tipo: "select", obrigatorio: true,
      opcoes: [[ctx.eu.id, "Eu mesmo (gestor)"], ...ctx.membrosAtivos.map((m) => [m.usuario_id, m.usuarios.nome_exibicao])] },
    { nome: "prevista", rotulo: "Devolver até", tipo: "date" },
  ], async (v) => {
    await rpc("emprestar_ferramenta", { p_ferramenta: v.ferramenta, p_obra: ctx.obra.id, p_profissional: v.profissional, p_prevista: v.prevista });
    fechar(); aviso("Empréstimo registrado."); recarregar();
  }, { botao: "Emprestar" }));
}

function devolver(e, recarregar) {
  modal(`Devolução: ${e.ferramentas.nome}`, (fechar) => formulario([
    { nome: "estado", rotulo: "Estado", tipo: "select", opcoes: [["ok", "OK"], ["avariada", "Avariada (vai para manutenção)"]] },
    { nome: "obs", rotulo: "Observação", tipo: "textarea", linhas: 2 },
  ], async (v) => {
    const plug = await rpc("devolver_ferramenta", { p_emprestimo: e.id, p_estado: v.estado, p_obs: v.obs });
    if (plug) {
      try { await funcao("plug", { plug_id: plug, ligar: false }); }
      catch (err) { aviso("Devolução registrada, mas a tomada não desligou: " + err.message, "erro"); }
    }
    fechar(); aviso("Devolução registrada."); recarregar();
  }, { botao: "Confirmar devolução" }));
}
