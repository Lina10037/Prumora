import { sb, q, rpc, moeda, data } from "../sb.js";
import { h, limpar, formulario, aviso, secao, modal, barra, selo, carregando, botao } from "../ui.js";
import { estado, irPara } from "../app.js";

export const STATUS_OBRA = { planejamento: ["Planejamento", ""], em_andamento: ["Em andamento", "azul"], finalizada: ["Finalizada", "cinza"] };

export async function telaInicio(app) {
  limpar(app, carregando());
  if (estado.eu.perfil === "gestor") return inicioGestor(app);
  return inicioProfissional(app);
}

async function inicioGestor(app) {
  const obras = await q(sb.from("obras").select("*, etapas(percentual)").eq("gestor_id", estado.eu.id).order("criado_em", { ascending: false }));
  limpar(app,
    h("div", { class: "titulo-linha" }, h("h1", null, "Minhas obras"), h("button", { onclick: novaObra }, "+ Nova obra")),
    obras.length === 0
      ? secao(null, h("p", null, "Você ainda não cadastrou nenhuma obra."), h("button", { onclick: novaObra }, "Cadastrar a primeira obra"))
      : h("div", { class: "grade" }, obras.map(cartaoObra)));
}

function cartaoObra(o) {
  const pct = o.etapas?.length ? Math.round(o.etapas.reduce((s, e) => s + e.percentual, 0) / o.etapas.length) : 0;
  const [st, cor] = STATUS_OBRA[o.status];
  return h("a", { class: "cartao obra", href: `#/obra/${o.id}/painel` },
    h("div", { class: "linha" }, h("strong", null, o.nome), selo(st, cor)),
    h("small", null, o.endereco || "Sem endereço"),
    barra(pct), h("small", null, `${pct}% concluído`, o.orcamento_total ? ` · Orçamento ${moeda(o.orcamento_total)}` : ""));
}

function novaObra() {
  modal("Nova obra", (fechar) => formulario([
    { nome: "nome", rotulo: "Nome da obra", obrigatorio: true, placeholder: "Ex.: Casa Rua das Flores" },
    { nome: "endereco", rotulo: "Endereço" },
    { nome: "orcamento_total", rotulo: "Orçamento total (R$)", tipo: "number", passo: "0.01", min: 0 },
    { nome: "data_inicio", rotulo: "Início previsto", tipo: "date" },
    { nome: "data_fim", rotulo: "Término previsto", tipo: "date" },
  ], async (v) => {
    const o = await q(sb.from("obras").insert({ ...v, orcamento_total: v.orcamento_total || 0 }).select().single());
    fechar();
    aviso("Obra criada com as 5 etapas.");
    irPara(`#/obra/${o.id}/painel`);
  }, { botao: "Criar obra" }));
}

async function inicioProfissional(app) {
  const [convites, vinculos] = await Promise.all([
    q(sb.from("convites").select("*, obras(nome, endereco), gestor:usuarios!convites_convidado_por_fkey(nome_exibicao)")
      .eq("convidado_id", estado.eu.id).eq("status", "pendente").gt("expira_em", new Date().toISOString())
      .order("criado_em", { ascending: false })),
    q(sb.from("obra_membros").select("funcao, etapas, obras(*, etapas(percentual))")
      .eq("usuario_id", estado.eu.id).eq("status", "ativo")),
  ]);

  limpar(app,
    h("h1", null, "Olá, ", estado.eu.nome_exibicao.split(" ")[0]),
    h("p", { class: "dica" }, "Seu usuário para convites: ", h("strong", null, estado.eu.usuario)),
    convites.length ? secao(`Convites (${convites.length})`, convites.map((c) => cartaoConvite(c, app))) : null,
    h("h2", { class: "sub" }, "Minhas obras"),
    vinculos.length === 0
      ? secao(null, h("p", null, "Você ainda não está em nenhuma obra. Passe seu nome de usuário ao gestor para receber um convite."))
      : h("div", { class: "grade" }, vinculos.map((v) => {
          const c = cartaoObra(v.obras);
          c.append(h("small", { class: "funcao" }, `${v.funcao} · etapas ${v.etapas.join(", ") || "—"}`));
          return c;
        })));
}

function cartaoConvite(c, app) {
  return h("div", { class: "convite" },
    h("div", null,
      h("strong", null, c.obras?.nome), h("br"),
      h("small", null, `${c.obras?.endereco || ""}`), h("br"),
      h("small", null, `Gestor: ${c.gestor?.nome_exibicao} · Função: ${c.funcao} · Etapas: ${c.etapas.join(", ") || "—"}`),
      c.mensagem ? h("p", { class: "mensagem" }, `“${c.mensagem}”`) : null,
      h("small", null, `Vence em ${data(c.expira_em)}`)),
    h("div", { class: "acoes" },
      botao("Recusar", () => recusar(c, app), "sec"),
      botao("Aceitar", async () => {
        await rpc("responder_convite", { p_convite: c.id, p_aceitar: true });
        aviso("Convite aceito! Você já faz parte da obra.");
        irPara(`#/obra/${c.obra_id}/painel`);
      })));
}

function recusar(c, app) {
  modal("Recusar convite", (fechar) => formulario([
    { nome: "motivo", rotulo: "Motivo (opcional)", tipo: "textarea" },
  ], async (v) => {
    await rpc("responder_convite", { p_convite: c.id, p_aceitar: false, p_motivo: v.motivo });
    fechar(); aviso("Convite recusado."); telaInicio(app);
  }, { botao: "Recusar convite" }));
}
