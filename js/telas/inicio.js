import { sb, q, rpc, moeda, data, urlsAssinadas } from "../sb.js";
import { h, limpar, formulario, aviso, secao, modal, barra, selo, carregando, botao, kpi } from "../ui.js";
import { icone } from "../icones.js";
import { estado, irPara } from "../app.js";
import { definirFab } from "../layout.js";
import { secaoGanhos, secaoVinculos, secaoAPagar } from "./ganhos.js";
import { unidadeForma } from "../constantes.js";

export const STATUS_OBRA = { planejamento: ["Planejamento", "amarelo"], em_andamento: ["Em andamento", "azul"], finalizada: ["Finalizada", "cinza"] };

export async function telaInicio(app) {
  limpar(app, carregando());
  if ((estado.eu.modo || estado.eu.perfil) === "gestor") return inicioGestor(app);
  return inicioProfissional(app);
}

/** Conta de gestor: troca entre ver as próprias obras e as obras em que foi chamado como profissional */
export function trocaModo(app) {
  if (estado.eu.perfil !== "gestor") return null;
  const modo = estado.eu.modo || "gestor";
  const trocar = async (novo) => {
    if (novo === modo) return;
    await rpc("definir_modo", { p_modo: novo });
    estado.eu.modo = novo;
    aviso(novo === "profissional" ? "Modo profissional: aqui aparecem as obras em que outro gestor chamou você." : "Modo gestor: suas obras.");
    if (location.hash !== "#/inicio") location.hash = "#/inicio"; else telaInicio(app);
  };
  return h("div", { class: "troca-modo", role: "group", "aria-label": "Modo de uso" },
    h("button", { type: "button", class: modo === "gestor" ? "ativa" : "", onclick: () => trocar("gestor") }, icone("obras", { tam: 16 }), "Gestor"),
    h("button", { type: "button", class: modo === "profissional" ? "ativa" : "", onclick: () => trocar("profissional") }, icone("ferramentas", { tam: 16 }), "Profissional"));
}

const pctObra = (o) => {
  const raiz = (o.etapas || []).filter((e) => !e.parent_id);
  return raiz.length ? Math.round(raiz.reduce((s, e) => s + e.percentual, 0) / raiz.length) : 0;
};

async function inicioGestor(app) {
  const [proprias, comoFin] = await Promise.all([
    q(sb.from("obras").select("*, etapas(percentual, parent_id)").eq("gestor_id", estado.eu.id).order("criado_em", { ascending: false })),
    q(sb.from("obra_membros").select("obras(*, etapas(percentual, parent_id))").eq("usuario_id", estado.eu.id).eq("status", "ativo").eq("papel", "financeiro")),
  ]);
  const extras = comoFin.map((m) => m.obras).filter(Boolean).map((o) => ({ ...o, _financeiro: true }));
  const obras = [...proprias, ...extras];
  const capas = await urlsAssinadas("fotos", obras.map((o) => o.foto_capa));
  const ativas = obras.filter((o) => o.status !== "finalizada");
  const aPagar = obras.length ? await secaoAPagar(() => telaInicio(app)).catch(() => null) : null;
  const orcTotal = ativas.reduce((s, o) => s + Number(o.orcamento_total || 0), 0);

  limpar(app,
    h("div", { class: "titulo-linha" },
      h("div", null, h("h1", null, `Olá, ${estado.eu.nome_exibicao.split(" ")[0]}`), h("small", null, "Acompanhe suas obras e o que precisa da sua atenção.")),
      h("div", { class: "acoes-linha" }, trocaModo(app), h("button", { class: "ouro", onclick: novaObra }, icone("mais"), "Nova obra"))),
    obras.length ? h("div", { class: "kpis" },
      kpi("Obras ativas", String(ativas.length), `${obras.length} no total`),
      kpi("Em andamento", String(obras.filter((o) => o.status === "em_andamento").length), null, "azul"),
      kpi("Orçamento ativo", moeda(orcTotal), "soma das obras não finalizadas", "verde"),
      kpi("Progresso médio", `${ativas.length ? Math.round(ativas.reduce((s, o) => s + pctObra(o), 0) / ativas.length) : 0}%`, "das obras ativas")) : null,
    aPagar,
    obras.length === 0
      ? secao(null, h("div", { class: "vazio" },
          icone("obras", { tam: 40 }), h("p", null, "Você ainda não cadastrou nenhuma obra."),
          h("button", { class: "ouro", onclick: novaObra }, icone("mais"), "Cadastrar a primeira obra")))
      : listaFiltravel(obras, capas));
  definirFab({ texto: "Nova obra", icone: "mais", fn: novaObra });
}

let filtroStatus = "ativas", filtroTexto = "";
function listaFiltravel(obras, capas) {
  const grade = h("div", { class: "grade" });
  const desenhar = () => {
    const t = filtroTexto.trim().toLowerCase();
    const lista = obras.filter((o) =>
      (filtroStatus === "todas" || (filtroStatus === "ativas" ? o.status !== "finalizada" : o.status === filtroStatus)) &&
      (!t || [o.nome, o.endereco, o.cidade, o.proprietario].filter(Boolean).join(" ").toLowerCase().includes(t)));
    limpar(grade, lista.length ? lista.map((o) => cartaoObra(o, capas[o.foto_capa]))
      : h("p", { class: "vazio", style: { gridColumn: "1 / -1" } }, "Nenhuma obra com esse filtro."));
  };
  const chips = h("div", { class: "chips" }, [["ativas", "Ativas"], ["em_andamento", "Em andamento"], ["planejamento", "Planejamento"], ["finalizada", "Finalizadas"], ["todas", "Todas"]]
    .map(([k, t]) => h("button", { type: "button", class: "chip" + (k === filtroStatus ? " ativa" : ""),
      onclick: (e) => { filtroStatus = k; chips.querySelectorAll(".chip").forEach((c) => c.classList.toggle("ativa", c === e.currentTarget)); desenhar(); } }, t)));
  const busca = h("label", { class: "busca" }, icone("busca", { tam: 18 }),
    h("input", { type: "search", placeholder: "Buscar obra, endereço ou cliente", value: filtroTexto,
      oninput: (e) => { filtroTexto = e.target.value; desenhar(); } }));
  desenhar();
  return [h("div", { class: "filtros" }, busca, chips), grade];
}

function cartaoObra(o, capaUrl, extra) {
  const pct = pctObra(o);
  const [st, cor] = STATUS_OBRA[o.status];
  return h("a", { class: "cartao cartao-obra", href: `#/obra/${o.id}/painel` },
    h("div", { class: "capa", style: capaUrl ? { backgroundImage: `url("${capaUrl}")` } : null },
      selo(st, cor), capaUrl ? null : icone("obras", { tam: 44 })),
    h("div", { class: "corpo" },
      h("strong", null, o.nome, o._financeiro ? [" ", selo("Financeiro", "roxo")] : null),
      h("small", null, [o.endereco, o.cidade].filter(Boolean).join(" · ") || "Sem endereço"),
      h("div", { class: "linha" }, h("small", null, "Progresso"), h("strong", null, `${pct}%`)),
      barra(pct),
      h("small", null, o.orcamento_total ? `Orçamento ${moeda(o.orcamento_total)}` : "Orçamento não informado",
        o.area_m2 ? ` · ${String(o.area_m2).replace(".", ",")} m²` : ""),
      extra || null));
}

function novaObra() {
  modal("Nova obra", (fechar) => formulario([
    { nome: "nome", rotulo: "Nome da obra", obrigatorio: true, placeholder: "Ex.: Casa Boulevard" },
    { nome: "endereco", rotulo: "Endereço", placeholder: "Rua, número, bairro" },
    { nome: "cidade", rotulo: "Cidade / UF", placeholder: "Rio de Janeiro / RJ" },
    { nome: "proprietario", rotulo: "Proprietário / cliente" },
    { nome: "telefone", rotulo: "Telefone do proprietário", tipo: "tel" },
    { nome: "area_m2", rotulo: "Área construída (m²)", tipo: "number", passo: "0.01", min: 0 },
    { nome: "data_inicio", rotulo: "Início previsto", tipo: "date" },
    { nome: "data_fim", rotulo: "Término previsto", tipo: "date" },
    { nome: "orc_mao_obra", rotulo: "Orçamento mão de obra (R$)", tipo: "number", passo: "0.01", min: 0 },
    { nome: "orc_material", rotulo: "Orçamento material (R$)", tipo: "number", passo: "0.01", min: 0 },
    { nome: "orc_equipamentos", rotulo: "Orçamento equipamentos (R$)", tipo: "number", passo: "0.01", min: 0 },
    { nome: "orc_outros", rotulo: "Orçamento outros (R$)", tipo: "number", passo: "0.01", min: 0 },
  ], async (v) => {
    for (const k of ["orc_mao_obra", "orc_material", "orc_equipamentos", "orc_outros"]) v[k] = v[k] || 0;
    const o = await q(sb.from("obras").insert({ ...v, gestor_id: estado.eu.id }).select("id").single());
    fechar();
    aviso("Obra criada com as 5 etapas. Agora monte as subetapas e convide a equipe.");
    irPara(`#/obra/${o.id}/painel`);
  }, { botao: "Criar obra" }), { largo: true });
}

async function inicioProfissional(app) {
  definirFab(null);
  const [convites, vinculos] = await Promise.all([
    q(sb.from("convites").select("*, obras(nome, endereco, cidade), gestor:usuarios!convites_convidado_por_fkey(nome_exibicao)")
      .eq("convidado_id", estado.eu.id).eq("status", "pendente").gt("expira_em", new Date().toISOString())
      .order("criado_em", { ascending: false })),
    q(sb.from("obra_membros").select("funcao, etapas, obras(*, etapas(percentual, parent_id))")
      .eq("usuario_id", estado.eu.id).eq("status", "ativo").eq("papel", "profissional")),
  ]);
  // conta de gestor no modo profissional: as obras que ele mesmo criou também aparecem, para fazer as tarefas
  if (estado.eu.perfil === "gestor") {
    const proprias = await q(sb.from("obras").select("*, etapas(percentual, parent_id)").eq("gestor_id", estado.eu.id).neq("status", "finalizada").order("criado_em", { ascending: false })).catch(() => []);
    for (const o of proprias) if (!vinculos.some((v) => v.obras?.id === o.id)) vinculos.unshift({ funcao: "Sua obra · você é o gestor", etapas: [], obras: o, propria: true });
  }
  const recarregar = () => telaInicio(app);
  const [capas, propostas, ganhos, pendVinc] = await Promise.all([
    urlsAssinadas("fotos", vinculos.map((v) => v.obras?.foto_capa)),
    convites.length ? q(sb.from("propostas").select("*").in("convite_id", convites.map((c) => c.id))) : Promise.resolve([]),
    secaoGanhos(recarregar).catch(() => null),
    secaoVinculos(recarregar),
  ]);
  convites.forEach((c) => { c.proposta = propostas.find((p) => p.convite_id === c.id); });

  limpar(app,
    h("div", { class: "titulo-linha" },
      h("div", null, h("h1", null, `Olá, ${estado.eu.nome_exibicao.split(" ")[0]}`),
        h("small", null, "Seu usuário para receber convites: ", h("strong", null, estado.eu.usuario),
          estado.eu.codigo ? [" · código ", h("strong", null, estado.eu.codigo)] : null)),
      trocaModo(app)),
    estado.eu.perfil === "gestor" ? h("div", { class: "aviso-compra" }, icone("ferramentas"),
      h("span", null, "Modo profissional: aqui estão as obras em que outro gestor chamou você e as suas, para você mesmo fazer as tarefas. Para criar obra e ver custos e pagamentos, toque em ", h("strong", null, "Gestor"), ".")) : null,
    pendVinc,
    convites.length ? secao(`Convites (${convites.length})`, convites.map((c) => cartaoConvite(c, app))) : null,
    h("h2", null, "Minhas obras"),
    vinculos.length === 0
      ? secao(null, h("p", { class: "vazio" }, "Você ainda não está em nenhuma obra. Passe seu nome de usuário ao gestor para receber um convite."))
      : h("div", { class: "grade" }, vinculos.filter((v) => v.obras).map((v) => cartaoObra(v.obras, capas[v.obras?.foto_capa],
          h("span", { class: "funcao" }, `${v.funcao}${v.etapas.length ? " · etapas " + v.etapas.join(", ") : ""}`)))),
    ganhos);
}

function cartaoConvite(c, app) {
  return h("div", { class: "convite" },
    h("div", null,
      h("strong", null, c.obras?.nome), h("br"),
      h("small", null, [c.obras?.endereco, c.obras?.cidade].filter(Boolean).join(" · ")), h("br"),
      h("small", null, `Gestor: ${c.gestor?.nome_exibicao} · Função: ${c.funcao}`),
      c.proposta ? h("div", { class: "proposta-cartao", style: { margin: ".5rem 0" } },
        h("small", null, "Proposta de pagamento"),
        h("span", { class: "ganho-valor" }, c.proposta.forma === "empreitada" ? `Empreitada ${moeda(c.proposta.valor)}` : `${moeda(c.proposta.valor)} ${unidadeForma(c.proposta.forma)}`),
        c.proposta.descricao ? h("small", null, c.proposta.descricao) : null,
        h("small", null, "Aceitando o convite, você aceita esta proposta.")) : null,
      c.mensagem ? h("p", { class: "mensagem" }, `“${c.mensagem}”`) : null,
      h("small", null, `Vence em ${data(c.expira_em)}`)),
    h("div", { class: "acoes" },
      botao("Recusar", () => recusar(c, app), "sec"),
      botao("Aceitar", async () => {
        await rpc("responder_convite", { p_convite: c.id, p_aceitar: true });
        aviso(c.proposta ? "Convite e proposta aceitos! Você já faz parte da obra." : "Convite aceito! Você já faz parte da obra.");
        irPara(`#/obra/${c.obra_id}/painel`);
      }, "verde")));
}

function recusar(c, app) {
  modal("Recusar convite", (fechar) => formulario([
    { nome: "motivo", rotulo: "Motivo (opcional)", tipo: "textarea" },
  ], async (v) => {
    await rpc("responder_convite", { p_convite: c.id, p_aceitar: false, p_motivo: v.motivo });
    fechar(); aviso("Convite recusado."); telaInicio(app);
  }, { botao: "Recusar convite" }));
}
