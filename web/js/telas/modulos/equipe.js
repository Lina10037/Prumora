import { sb, q, rpc, funcao, data, moeda } from "../../sb.js";
import { h, limpar, cartao, tabela, selo, modal, formulario, aviso, botao, confirmar, iniciais } from "../../ui.js";
import { icone } from "../../icones.js";
import { ESPECIALIDADES, nomeEsp, FORMAS_PAGTO } from "../../constantes.js";

const ST_CONV = { pendente: ["Pendente", "azul"], aceito: ["Aceito", "verde"], recusado: ["Recusado", "vermelho"],
                  cancelado: ["Cancelado", "cinza"], expirado: ["Expirado", "cinza"] };

export async function render(ctx, el) {
  const [convites, membros, remun] = await Promise.all([
    q(sb.from("convites").select("*, usuarios!convites_convidado_id_fkey(usuario, nome_exibicao)").eq("obra_id", ctx.obra.id).order("criado_em", { ascending: false })),
    q(sb.from("obra_membros").select("*, usuarios(id, usuario, nome_exibicao)").eq("obra_id", ctx.obra.id).order("entrou_em")),
    ctx.financeiro ? q(sb.from("remuneracoes").select("*").eq("obra_id", ctx.obra.id)) : Promise.resolve([]),
  ]);
  const recarregar = () => ctx.recarregar();
  const remDe = (id) => remun.find((r) => r.usuario_id === id);
  const finalizada = ctx.obra.status === "finalizada";

  limpar(el,
    !finalizada ? cartao("Convidar para a obra", null, formConvite(ctx, () => render(ctx, el))) : null,

    cartao(`Equipe (${membros.filter((m) => m.status === "ativo").length})`, null, membros.length ? h("div", { class: "lista-pessoas" }, membros.map((m) => {
      const r = remDe(m.usuario_id);
      const ativo = m.status === "ativo";
      return h("div", { class: "pessoa-linha" + (ativo ? "" : " inativa") },
        h("span", { class: "avatar grande" }, iniciais(m.usuarios.nome_exibicao)),
        h("div", { class: "pl-info" },
          h("strong", null, m.usuarios.nome_exibicao), h("small", null, ` @${m.usuarios.usuario}`),
          h("div", { class: "acoes-linha", style: { marginTop: ".25rem" } },
            m.papel === "financeiro" ? selo("Financeiro / co-gestor", "roxo") : (m.especialidades || []).map((e) => selo(nomeEsp(e), "azul")),
            ativo ? null : selo(`Saiu em ${data(m.saiu_em)}`, "cinza")),
          ctx.financeiro && m.papel !== "financeiro" ? h("small", null, r ? `${FORMAS_PAGTO.find((f) => f[0] === r.forma)?.[1]}${r.forma !== "empreitada" ? ": " + moeda(r.valor) : ""}` : "Remuneração não definida") : null),
        ativo ? h("div", { class: "acoes-linha" },
          botao("Editar", () => editarMembro(ctx, m, r, recarregar), "sec peq"),
          m.papel !== "financeiro" ? botao("Senha temporária", () => resetarSenha(m), "sec peq") : null,
          botao("Remover", async () => {
            if (!(await confirmar(`Remover ${m.usuarios.nome_exibicao} da obra? Perde o acesso na hora; o histórico fica.`, { perigo: true, ok: "Remover" }))) return;
            await rpc("remover_membro", { p_obra: ctx.obra.id, p_usuario: m.usuario_id }); aviso("Removido."); recarregar();
          }, "perigo peq")) : null);
    })) : h("p", { class: "vazio" }, "Ninguém na equipe ainda. Convide pelo @usuario.")),

    cartao("Convites enviados", null, tabela([
      { t: "Pessoa", v: (c) => [c.usuarios?.nome_exibicao, h("small", null, ` @${c.usuarios?.usuario}`)] },
      { t: "Para", v: (c) => c.papel === "financeiro" ? "Financeiro" : (c.especialidades || []).map(nomeEsp).join(", ") || c.funcao },
      { t: "Situação", v: (c) => [selo(...ST_CONV[c.status]), c.motivo_recusa ? h("small", null, ` “${c.motivo_recusa}”`) : null] },
      { t: "Enviado", v: (c) => data(c.criado_em) },
      { t: "", v: (c) => c.status === "pendente" ? botao("Cancelar", async () => { await rpc("cancelar_convite", { p_convite: c.id }); render(ctx, el); }, "sec peq") : null },
    ], convites, { vazio: "Nenhum convite enviado." })));
}

/** Busca estilo rede social: digite @nome e escolha a pessoa */
function formConvite(ctx, depois) {
  let escolhido = null, timer = null;
  const papel = h("select", null, h("option", { value: "profissional" }, "Profissional da obra"), h("option", { value: "financeiro" }, "Financeiro / co-gestor (vê e lança valores)"));
  const busca = h("input", { type: "search", placeholder: "Digite @usuario ou o nome", autocomplete: "off", autocapitalize: "none" });
  const lista = h("div", { class: "sugestoes", hidden: true });
  const cartaoEscolhido = h("div");
  const esps = h("div", { class: "checks" }, ESPECIALIDADES.map(([k, t]) => h("label", { class: "check" }, h("input", { type: "checkbox", value: k }), " ", t)));
  const campoEsps = h("div", { class: "campo largo" }, h("label", null, "Especialidades (o que ele pode fazer na obra)"), esps);
  const msg = h("textarea", { rows: 2, placeholder: "Mensagem (opcional)" });
  papel.addEventListener("change", () => { campoEsps.hidden = papel.value === "financeiro"; });

  const escolher = (u) => {
    escolhido = u; lista.hidden = true; busca.value = "";
    limpar(cartaoEscolhido, h("div", { class: "pessoa-linha escolhida" },
      h("span", { class: "avatar grande" }, iniciais(u.nome_exibicao)),
      h("div", { class: "pl-info" }, h("strong", null, u.nome_exibicao), h("small", null, ` @${u.usuario} · ${u.perfil === "gestor" ? "conta de gestor" : "profissional"}`)),
      h("button", { type: "button", class: "fantasma", onclick: () => { escolhido = null; limpar(cartaoEscolhido); busca.focus(); } }, "Trocar")));
    if (u.perfil === "gestor") { papel.value = "financeiro"; campoEsps.hidden = true; }
  };
  busca.addEventListener("input", () => {
    clearTimeout(timer);
    const t = busca.value.trim();
    if (t.replace("@", "").length < 2) { lista.hidden = true; return; }
    timer = setTimeout(async () => {
      const r = await rpc("buscar_usuarios", { p_texto: t }).catch(() => []);
      limpar(lista, r.length ? r.map((u) => h("button", { type: "button", class: "sugestao", onclick: () => escolher(u) },
        h("span", { class: "avatar" }, iniciais(u.nome_exibicao)),
        h("span", null, h("strong", null, u.nome_exibicao), h("br"), h("small", null, `@${u.usuario}${u.perfil === "gestor" ? " · gestor" : ""}`))))
        : h("div", { class: "sugestao vazia" }, `Ninguém encontrado com “${t}”. A pessoa precisa criar a conta no Prumora antes.`));
      lista.hidden = false;
    }, 250);
  });

  const btn = h("button", { type: "submit", class: "ouro" }, icone("equipe"), "Enviar convite");
  return h("form", { class: "form", onsubmit: async (e) => {
    e.preventDefault();
    try {
      if (!escolhido) throw new Error("Pesquise e escolha a pessoa pelo @usuario.");
      const marcadas = [...esps.querySelectorAll("input:checked")].map((i) => i.value);
      btn.disabled = true;
      await rpc("convidar", { p_obra: ctx.obra.id, p_usuario: escolhido.usuario, p_funcao: marcadas.map(nomeEsp).join(", "),
        p_especialidades: papel.value === "financeiro" ? [] : marcadas, p_mensagem: msg.value || null, p_papel: papel.value });
      aviso(`Convite enviado para @${escolhido.usuario}.`); depois();
    } catch (err) { aviso(err.message, "erro"); } finally { btn.disabled = false; }
  } },
    h("div", { class: "campo largo busca-pessoa" }, h("label", null, "Quem você quer convidar"), busca, lista, cartaoEscolhido),
    h("div", { class: "campo" }, h("label", null, "Entra como"), papel),
    campoEsps,
    h("div", { class: "campo largo" }, h("label", null, "Mensagem"), msg),
    h("div", { class: "acoes" }, btn));
}

function editarMembro(ctx, m, r, recarregar) {
  const campos = [
    m.papel !== "financeiro" ? { nome: "especialidades", rotulo: "Especialidades", tipo: "checks", opcoes: ESPECIALIDADES, valor: m.especialidades } : null,
    { nome: "papel", rotulo: "Papel", tipo: "select", valor: m.papel || "profissional",
      opcoes: [["profissional", "Profissional"], ["financeiro", "Financeiro / co-gestor"]] },
    ctx.financeiro && m.papel !== "financeiro" ? { nome: "forma", rotulo: "Mão de obra (forma de pagamento)", tipo: "select", valor: r?.forma || "diaria", opcoes: FORMAS_PAGTO,
      dica: "Empreitadas por etapa são combinadas em Etapas e tarefas e não somam diária." } : null,
    ctx.financeiro && m.papel !== "financeiro" ? { nome: "valor", rotulo: "Valor (R$ por dia / semana / mês)", tipo: "number", passo: "0.01", min: 0, valor: r?.valor,
      dica: "O profissional não vê este valor." } : null,
  ].filter(Boolean);
  modal(`Editar ${m.usuarios.nome_exibicao}`, (fechar) => formulario(campos, async (v) => {
    await rpc("alterar_membro", { p_obra: ctx.obra.id, p_usuario: m.usuario_id, p_funcao: (v.especialidades || []).map(nomeEsp).join(", ") || null,
      p_especialidades: v.especialidades || [], p_papel: v.papel });
    if ("forma" in v) {
      await q(sb.from("remuneracoes").upsert({ obra_id: ctx.obra.id, usuario_id: m.usuario_id, forma: v.forma, valor: v.valor || 0 }));
    }
    fechar(); aviso("Atualizado."); recarregar();
  }), { largo: true });
}

async function resetarSenha(m) {
  if (!(await confirmar(`Gerar senha temporária para ${m.usuarios.nome_exibicao}? A senha atual deixa de funcionar.`))) return;
  const r = await funcao("conta", { acao: "resetar_profissional", profissional_id: m.usuario_id });
  modal("Senha temporária", [
    h("p", null, `Passe esta senha para @${m.usuarios.usuario}. Ele vai criar uma nova ao entrar.`),
    h("p", { class: "codigo" }, r.senha_temporaria),
  ]);
}
