import { sb, q, rpc, funcao, data } from "../../sb.js";
import { h, limpar, secao, tabela, selo, modal, formulario, aviso, botao, confirmar } from "../../ui.js";

const ST_CONV = { pendente: ["Pendente", "azul"], aceito: ["Aceito", "verde"], recusado: ["Recusado", "vermelho"],
                  cancelado: ["Cancelado", "cinza"], expirado: ["Expirado", "cinza"] };
const ETAPAS = [1, 2, 3, 4, 5].map((n) => [n, `Etapa ${n}`]);

export async function render(ctx, el) {
  const convites = await q(sb.from("convites").select("*, usuarios!convites_convidado_id_fkey(usuario, nome_exibicao)")
    .eq("obra_id", ctx.obra.id).order("criado_em", { ascending: false }));
  const membros = await q(sb.from("obra_membros").select("*, usuarios(id, usuario, nome_exibicao)")
    .eq("obra_id", ctx.obra.id).order("entrou_em"));
  const recarregar = () => ctx.recarregar();
  const finalizada = ctx.obra.status === "finalizada";

  limpar(el,
    !finalizada ? secao("Convidar profissional",
      h("p", { class: "dica" }, "Peça ao profissional o nome de usuário dele. Ele precisa ter conta como Profissional e aceitar o convite."),
      formulario([
        { nome: "usuario", rotulo: "Nome de usuário", obrigatorio: true },
        { nome: "funcao", rotulo: "Função", obrigatorio: true, placeholder: "Pedreiro, Eletricista, Gesseiro…" },
        { nome: "etapas", rotulo: "Etapas em que vai atuar", tipo: "checks", opcoes: ETAPAS },
        { nome: "mensagem", rotulo: "Mensagem (opcional)", tipo: "textarea", linhas: 2 },
      ], async (v, form) => {
        await rpc("convidar", { p_obra: ctx.obra.id, p_usuario: v.usuario, p_funcao: v.funcao,
                                p_etapas: v.etapas.map(Number), p_mensagem: v.mensagem });
        form.reset(); aviso("Convite enviado."); render(ctx, el);
      }, { botao: "Enviar convite" })) : null,

    secao("Equipe", tabela([
      { t: "Nome", v: (m) => [m.usuarios.nome_exibicao, h("br"), h("small", null, "@" + m.usuarios.usuario)] },
      { t: "Função", v: (m) => m.funcao },
      { t: "Etapas", v: (m) => m.etapas.join(", ") || "—" },
      { t: "Situação", v: (m) => m.status === "ativo" ? selo("Ativo", "verde") : selo(`Removido ${data(m.saiu_em)}`, "cinza") },
      { t: "", v: (m) => m.status !== "ativo" ? null : h("div", { class: "acoes-linha" },
          botao("Editar", () => editarMembro(ctx, m, recarregar), "sec peq"),
          botao("Senha temporária", () => resetarSenha(m), "sec peq"),
          botao("Remover", async () => {
            if (!(await confirmar(`Remover ${m.usuarios.nome_exibicao} da obra? Ele perde o acesso na hora, mas o histórico fica.`, { perigo: true, ok: "Remover" }))) return;
            await rpc("remover_membro", { p_obra: ctx.obra.id, p_usuario: m.usuario_id });
            aviso("Profissional removido."); recarregar();
          }, "perigo peq")) },
    ], membros, { vazio: "Nenhum profissional vinculado ainda." })),

    secao("Convites", tabela([
      { t: "Profissional", v: (c) => `${c.usuarios?.nome_exibicao} (@${c.usuarios?.usuario})` },
      { t: "Função", v: (c) => c.funcao },
      { t: "Situação", v: (c) => { const [t, cor] = ST_CONV[c.status]; return [selo(t, cor), c.motivo_recusa ? h("small", null, ` “${c.motivo_recusa}”`) : null]; } },
      { t: "Enviado", v: (c) => data(c.criado_em) },
      { t: "", v: (c) => c.status === "pendente" ? botao("Cancelar", async () => {
          await rpc("cancelar_convite", { p_convite: c.id }); aviso("Convite cancelado."); render(ctx, el);
        }, "sec peq") : null },
    ], convites, { vazio: "Nenhum convite enviado." })));
}

function editarMembro(ctx, m, recarregar) {
  modal(`Editar ${m.usuarios.nome_exibicao}`, (fechar) => formulario([
    { nome: "funcao", rotulo: "Função", obrigatorio: true, valor: m.funcao },
    { nome: "etapas", rotulo: "Etapas", tipo: "checks", opcoes: ETAPAS, valor: m.etapas },
  ], async (v) => {
    await rpc("alterar_membro", { p_obra: ctx.obra.id, p_usuario: m.usuario_id, p_funcao: v.funcao, p_etapas: v.etapas.map(Number) });
    fechar(); aviso("Atualizado."); recarregar();
  }));
}

async function resetarSenha(m) {
  if (!(await confirmar(`Gerar senha temporária para ${m.usuarios.nome_exibicao}? A senha atual dele deixa de funcionar.`))) return;
  const r = await funcao("conta", { acao: "resetar_profissional", profissional_id: m.usuario_id });
  modal("Senha temporária", [
    h("p", null, `Passe esta senha para ${m.usuarios.nome_exibicao} (@${m.usuarios.usuario}). Ele terá que criar uma nova senha ao entrar.`),
    h("p", { class: "codigo" }, r.senha_temporaria),
  ]);
}
