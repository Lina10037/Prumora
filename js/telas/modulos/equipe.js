import { sb, q, rpc, funcao, data, moeda, enviarImagem, urlsAssinadas } from "../../sb.js";
import { h, limpar, cartao, tabela, selo, modal, formulario, aviso, botao, confirmar, iniciais } from "../../ui.js";
import { icone } from "../../icones.js";
import { ESPECIALIDADES, nomeEsp, FORMAS_PAGTO, unidadeForma } from "../../constantes.js";
import { imprimirEtiquetas, botaoLer } from "../../codigos.js";

const ST_CONV = { pendente: ["Pendente", "azul"], aceito: ["Aceito", "verde"], recusado: ["Recusado", "vermelho"],
                  cancelado: ["Cancelado", "cinza"], expirado: ["Expirado", "cinza"] };
const FORMAS_INTERNO = FORMAS_PAGTO.filter(([k]) => k !== "empreitada");
const nomeForma = (k) => FORMAS_PAGTO.find((f) => f[0] === k)?.[1] || "—";
const textoValor = (forma, valor) => forma === "empreitada" ? `Empreitada ${moeda(valor)}` : `${moeda(valor)} ${unidadeForma(forma)}`;

export async function render(ctx, el) {
  const obra = ctx.obra.id;
  const [convites, membros, remun, propostas, internos] = await Promise.all([
    q(sb.from("convites").select("*, usuarios!convites_convidado_id_fkey(usuario, nome_exibicao)").eq("obra_id", obra).order("criado_em", { ascending: false })),
    q(sb.from("obra_membros").select("*, usuarios(id, usuario, nome_exibicao, codigo)").eq("obra_id", obra).order("entrou_em")),
    ctx.financeiro ? q(sb.from("remuneracoes").select("*").eq("obra_id", obra)) : Promise.resolve([]),
    ctx.financeiro ? q(sb.from("propostas").select("*").eq("obra_id", obra).order("criado_em", { ascending: false })) : Promise.resolve([]),
    ctx.gestor ? rpc("meus_internos").catch(() => []) : Promise.resolve([]),
  ]);
  const recarregar = () => ctx.recarregar();
  const remDe = (id) => remun.find((r) => r.usuario_id === id);
  const pendenteDe = (id) => propostas.find((p) => p.usuario_id === id && p.status === "pendente" && !p.convite_id);
  const propostaConvite = (c) => propostas.find((p) => p.convite_id === c.id);
  const finalizada = ctx.obra.status === "finalizada";
  const ativos = membros.filter((m) => m.status === "ativo");
  const profs = ativos.filter((m) => m.papel !== "financeiro");
  const internosFora = internos.filter((i) => i.status === "ativo" && !ativos.some((m) => m.usuario_id === i.usuario_id));

  limpar(el,
    !finalizada && ctx.gestor ? cartao("Convidar autônomo", null,
      h("p", { class: "dica", style: { marginTop: 0 } }, "Profissional autônomo recebe o convite com a proposta de valor e só entra na obra se aceitar. ",
        "Funcionário da empresa? Use ", h("strong", null, "Funcionários internos"), " abaixo: entra direto, sem proposta."),
      formConvite(ctx, () => render(ctx, el))) : null,

    ctx.gestor ? cartao("Responsável da obra", null,
      h("p", { class: "dica", style: { marginTop: 0 } }, "É quem preenche o diário: marca quem veio, quem faltou e o motivo. O gestor só acompanha."),
      profs.length ? h("div", { class: "campo-com-botao" },
        (() => {
          const sel = h("select", null, [["", "Ninguém (o gestor preenche)"], ...profs.map((m) => [m.usuario_id, `${m.usuarios.nome_exibicao} (@${m.usuarios.usuario})`])]
            .map(([v, t]) => h("option", { value: v, selected: v === (ctx.obra.responsavel_id || "") }, t)));
          sel.addEventListener("change", async () => {
            try { await rpc("definir_responsavel", { p_obra: obra, p_usuario: sel.value || null }); aviso(sel.value ? "Responsável definido e avisado." : "Sem responsável: o gestor preenche o diário."); recarregar(); }
            catch (e) { aviso(e.message, "erro"); }
          });
          return sel;
        })()) : h("p", { class: "vazio" }, "Coloque alguém na equipe primeiro.")) : null,

    cartao(`Equipe (${ativos.length})`, profs.some((m) => m.usuarios.codigo) ? botao("Crachás", () => imprimirEtiquetas(profs.filter((m) => m.usuarios.codigo).map(cracha), { titulo: "Crachás da equipe" }), "sec peq") : null,
      membros.length > 3 ? h("div", { class: "filtros-linha", style: { marginBottom: ".6rem" } },
        h("label", { class: "busca" }, icone("busca", { tam: 18 }), h("input", { type: "search", placeholder: "Nome, @usuario ou código (FUN-…)", oninput: (e) => filtrarPessoas(el, e.target.value) })),
        botaoLer((c) => { const i = el.querySelector(".busca input"); i.value = c; filtrarPessoas(el, c); }, "Crachá")) : null,
      membros.length ? h("div", { class: "lista-pessoas" }, membros.map((m) => {
      const r = remDe(m.usuario_id), pend = pendenteDe(m.usuario_id);
      const ativo = m.status === "ativo";
      return h("div", { class: "pessoa-linha" + (ativo ? "" : " inativa"), "data-busca": `${m.usuarios.nome_exibicao} @${m.usuarios.usuario} ${m.usuarios.codigo || ""}`.toLowerCase() },
        h("span", { class: "avatar grande" }, iniciais(m.usuarios.nome_exibicao)),
        h("div", { class: "pl-info" },
          h("strong", null, m.usuarios.nome_exibicao), h("small", null, ` @${m.usuarios.usuario}`),
          m.usuarios.codigo ? [" ", h("code", null, m.usuarios.codigo)] : null,
          h("div", { class: "acoes-linha", style: { marginTop: ".25rem" } },
            m.papel === "financeiro" ? selo("Financeiro / co-gestor", "roxo") : [
              selo(m.vinculo === "interno" ? "Interno" : "Autônomo", m.vinculo === "interno" ? "escuro" : "cinza"),
              ...(m.especialidades || []).map((e) => selo(nomeEsp(e), "azul"))],
            ctx.obra.responsavel_id === m.usuario_id ? selo("Responsável da obra", "amarelo") : null,
            ativo ? null : selo(`Saiu em ${data(m.saiu_em)}`, "cinza")),
          ctx.financeiro && m.papel !== "financeiro" ? h("small", null,
            r ? (r.forma === "empreitada" ? "Só empreitada" : textoValor(r.forma, r.valor)) : "Sem valor combinado",
            pend ? [" · ", h("strong", { class: "alerta" }, `proposta de ${textoValor(pend.forma, pend.valor)} aguardando aceite`)] : "") : null),
        ativo ? h("div", { class: "acoes-linha" },
          botao("Editar", () => editarMembro(ctx, m, r, pend, recarregar), "sec peq"),
          m.papel !== "financeiro" && ctx.gestor ? botao("Senha temporária", () => resetarSenha(m), "sec peq") : null,
          m.usuarios.codigo ? botao("Crachá", () => imprimirEtiquetas([cracha(m)], { titulo: `Crachá ${m.usuarios.codigo}` }), "fantasma peq") : null,
          ctx.gestor ? botao("Remover", async () => {
            if (!(await confirmar(`Remover ${m.usuarios.nome_exibicao} da obra? Perde o acesso na hora; o histórico fica.`, { perigo: true, ok: "Remover" }))) return;
            await rpc("remover_membro", { p_obra: obra, p_usuario: m.usuario_id }); aviso("Removido."); recarregar();
          }, "perigo peq") : null) : null);
    })) : h("p", { class: "vazio" }, "Ninguém na equipe ainda.")),

    ctx.gestor ? cartao("Funcionários internos da empresa", h("button", { type: "button", class: "sec peq", onclick: () => registrarInterno(ctx, () => render(ctx, el)) }, "+ Registrar"),
      h("p", { class: "dica", style: { marginTop: 0 } }, "Registre uma vez com o comprovante do vínculo (carteira, contrato ou crachá). Depois de ele confirmar, você coloca em qualquer obra, sem convite e sem proposta."),
      internos.length ? tabela([
        { t: "Funcionário", v: (i) => [h("strong", null, i.nome), h("small", null, ` @${i.usuario}`), i.cargo ? h("small", null, ` · ${i.cargo}`) : null] },
        { t: "Salário", v: (i) => textoValor(i.forma, i.valor) },
        { t: "Situação", v: (i) => i.status === "ativo" ? selo("Confirmado", "verde") : selo("Aguardando ele confirmar", "azul") },
        { t: "", v: (i) => h("div", { class: "acoes-linha" },
            i.status === "ativo" && !finalizada && internosFora.includes(i) ? botao("Colocar nesta obra", () => colocarInterno(ctx, i, recarregar), "ouro peq") : null,
            i.status === "ativo" && !internosFora.includes(i) ? h("small", null, "Já está na obra") : null,
            botao("Comprovante", async () => { const u = await urlsAssinadas("documentos", [i.comprovante]); if (u[i.comprovante]) window.open(u[i.comprovante], "_blank", "noopener"); }, "fantasma peq"),
            botao("Encerrar", async () => {
              if (!(await confirmar(`Encerrar o vínculo interno de ${i.nome}? Ele continua nas obras onde já está.`, { perigo: true, ok: "Encerrar" }))) return;
              await rpc("encerrar_vinculo", { p_id: i.id }); render(ctx, el);
            }, "fantasma peq")) },
      ], internos) : h("p", { class: "vazio" }, "Nenhum funcionário interno registrado.")) : null,

    cartao("Convites enviados", null, tabela([
      { t: "Pessoa", v: (c) => [c.usuarios?.nome_exibicao, h("small", null, ` @${c.usuarios?.usuario}`)] },
      { t: "Para", v: (c) => c.papel === "financeiro" ? "Financeiro" : (c.especialidades || []).map(nomeEsp).join(", ") || c.funcao },
      ctx.financeiro ? { t: "Proposta", v: (c) => { const p = propostaConvite(c); return p ? textoValor(p.forma, p.valor) : "—"; } } : null,
      { t: "Situação", v: (c) => [selo(...ST_CONV[c.status]), c.motivo_recusa ? h("small", null, ` “${c.motivo_recusa}”`) : null] },
      { t: "Enviado", v: (c) => data(c.criado_em) },
      { t: "", v: (c) => c.status === "pendente" && ctx.gestor ? botao("Cancelar", async () => { await rpc("cancelar_convite", { p_convite: c.id }); render(ctx, el); }, "sec peq") : null },
    ].filter(Boolean), convites, { vazio: "Nenhum convite enviado." })));
}

const cracha = (m) => ({ codigo: m.usuarios.codigo, nome: m.usuarios.nome_exibicao, linha2: (m.especialidades || []).map(nomeEsp).join(", ") || m.funcao });
function filtrarPessoas(el, texto) {
  const t = String(texto || "").trim().toLowerCase();
  el.querySelectorAll(".lista-pessoas .pessoa-linha").forEach((p) => { p.hidden = !!t && !p.dataset.busca.includes(t); });
}

/** Campo de busca estilo rede social: @nome → lista → escolhido */
function buscaPessoa(aoEscolher, { soProfissional = false } = {}) {
  let timer = null, escolhido = null;
  const busca = h("input", { type: "search", placeholder: "Digite @usuario ou o nome", autocomplete: "off", autocapitalize: "none" });
  const lista = h("div", { class: "sugestoes", hidden: true });
  const cartaoEscolhido = h("div");
  const escolher = (u) => {
    escolhido = u; lista.hidden = true; busca.value = ""; busca.hidden = true;
    limpar(cartaoEscolhido, h("div", { class: "pessoa-linha escolhida" },
      h("span", { class: "avatar grande" }, iniciais(u.nome_exibicao)),
      h("div", { class: "pl-info" }, h("strong", null, u.nome_exibicao), h("small", null, ` @${u.usuario} · ${u.perfil === "gestor" ? "conta de gestor" : "profissional"}`)),
      h("button", { type: "button", class: "fantasma", onclick: () => { escolhido = null; limpar(cartaoEscolhido); busca.hidden = false; busca.focus(); aoEscolher(null); } }, "Trocar")));
    aoEscolher(u);
  };
  busca.addEventListener("input", () => {
    clearTimeout(timer);
    const t = busca.value.trim();
    if (t.replace("@", "").length < 2) { lista.hidden = true; return; }
    timer = setTimeout(async () => {
      let r = await rpc("buscar_usuarios", { p_texto: t }).catch(() => []);
      if (soProfissional) r = r.filter((u) => u.perfil === "profissional");
      limpar(lista, r.length ? r.map((u) => h("button", { type: "button", class: "sugestao", onclick: () => escolher(u) },
        h("span", { class: "avatar" }, iniciais(u.nome_exibicao)),
        h("span", null, h("strong", null, u.nome_exibicao), h("br"), h("small", null, `@${u.usuario}${u.perfil === "gestor" ? " · gestor" : ""}`))))
        : h("div", { class: "sugestao vazia" }, `Ninguém encontrado com “${t}”. A pessoa precisa criar a conta no Prumora antes.`));
      lista.hidden = false;
    }, 250);
  });
  return { el: h("div", null, busca, lista, cartaoEscolhido), get: () => escolhido };
}

function formConvite(ctx, depois) {
  const papel = h("select", null, h("option", { value: "profissional" }, "Profissional autônomo"), h("option", { value: "financeiro" }, "Financeiro / co-gestor (vê e lança valores)"));
  const pessoa = buscaPessoa((u) => { if (u?.perfil === "gestor") aviso("É uma conta de gestor: pode entrar como profissional (ele vê esta obra no modo profissional) ou como financeiro."); });
  const esps = h("div", { class: "checks" }, ESPECIALIDADES.map(([k, t]) => h("label", { class: "check" }, h("input", { type: "checkbox", value: k }), " ", t)));
  const forma = h("select", null, FORMAS_PAGTO.map(([k, t]) => h("option", { value: k }, k === "empreitada" ? "Empreitada (valor fechado por etapa)" : t)));
  const valor = h("input", { type: "number", step: "0.01", min: "0.01", inputmode: "decimal", placeholder: "R$" });
  const etapa = h("select", null, [["", "Escolha a etapa…"], ...ctx.opcoesEtapas()].map(([v, t]) => h("option", { value: v }, t)));
  const proposta = h("textarea", { rows: 2, placeholder: "O que está incluso: horário, almoço, transporte, prazo, ferramentas…" });
  const msg = h("textarea", { rows: 2, placeholder: "Mensagem (opcional)" });
  const rotValor = h("label", null, "Valor *");
  const campoEtapa = h("div", { class: "campo" }, h("label", null, "Etapa da empreitada *"), etapa);
  const blocoProf = h("div", { class: "form", style: { gridColumn: "1 / -1" } },
    h("div", { class: "campo largo" }, h("label", null, "Especialidades (o que ele pode fazer na obra)"), esps),
    h("div", { class: "campo" }, h("label", null, "Proposta: forma de pagamento *"), forma),
    h("div", { class: "campo" }, rotValor, valor),
    campoEtapa,
    h("div", { class: "campo largo" }, h("label", null, "Detalhes da proposta"), proposta));
  function trocar() {
    blocoProf.hidden = papel.value === "financeiro";
    campoEtapa.hidden = forma.value !== "empreitada";
    rotValor.textContent = forma.value === "empreitada" ? "Valor total da empreitada *" : `Valor ${unidadeForma(forma.value)} *`;
  }
  papel.addEventListener("change", trocar); forma.addEventListener("change", trocar); trocar();

  const btn = h("button", { type: "submit", class: "ouro" }, icone("equipe"), "Enviar convite com proposta");
  return h("form", { class: "form", onsubmit: async (e) => {
    e.preventDefault();
    try {
      const u = pessoa.get();
      if (!u) throw new Error("Pesquise e escolha a pessoa pelo @usuario.");
      const prof = papel.value === "profissional";
      const marcadas = [...esps.querySelectorAll("input:checked")].map((i) => i.value);
      if (prof) {
        if (!marcadas.length) throw new Error("Marque pelo menos uma especialidade.");
        if (!(Number(valor.value) > 0)) throw new Error("A proposta precisa de valor. O autônomo só entra se aceitar.");
        if (forma.value === "empreitada" && !etapa.value) throw new Error("Escolha a etapa da empreitada.");
      }
      btn.disabled = true;
      await rpc("convidar", { p_obra: ctx.obra.id, p_usuario: u.usuario, p_funcao: marcadas.map(nomeEsp).join(", "),
        p_especialidades: prof ? marcadas : [], p_mensagem: msg.value || null, p_papel: papel.value,
        p_forma: prof ? forma.value : null, p_valor: prof ? Number(valor.value) : null, p_proposta: prof ? proposta.value || null : null,
        p_etapa: prof && forma.value === "empreitada" ? etapa.value : null });
      aviso(`Convite enviado para @${u.usuario}.`); depois();
    } catch (err) { aviso(err.message, "erro"); } finally { btn.disabled = false; }
  } },
    h("div", { class: "campo largo busca-pessoa" }, h("label", null, "Quem você quer convidar"), pessoa.el),
    h("div", { class: "campo" }, h("label", null, "Entra como"), papel),
    blocoProf,
    h("div", { class: "campo largo" }, h("label", null, "Mensagem"), msg),
    h("div", { class: "acoes" }, btn));
}

function registrarInterno(ctx, depois) {
  let arquivo = null;
  const pessoa = buscaPessoa(() => {});
  const foto = h("input", { type: "file", accept: "image/*,application/pdf", capture: "environment" });
  const rotFoto = h("label", { class: "botao-foto" }, foto, icone("camera", { tam: 28 }), h("span", null, "Foto do comprovante do vínculo"),
    h("small", null, "Carteira de trabalho, contrato, crachá ou holerite"));
  foto.addEventListener("change", () => { arquivo = foto.files[0] || null; rotFoto.classList.toggle("ok", !!arquivo); rotFoto.querySelector("span").textContent = arquivo ? "Comprovante anexado ✓" : "Foto do comprovante do vínculo"; });
  const cargo = h("input", { placeholder: "Pedreiro, servente, mestre de obras…" });
  const matricula = h("input", { placeholder: "Opcional" });
  const forma = h("select", null, FORMAS_INTERNO.map(([k, t]) => h("option", { value: k, selected: k === "mensal" }, t)));
  const valor = h("input", { type: "number", step: "0.01", min: "0.01", inputmode: "decimal", placeholder: "R$", required: true });
  modal("Registrar funcionário interno", (fechar) => {
    const btn = h("button", { type: "submit", class: "ouro" }, "Registrar e pedir confirmação");
    return h("form", { class: "pilha", onsubmit: async (e) => {
      e.preventDefault();
      try {
        const u = pessoa.get();
        if (!u) throw new Error("Escolha o funcionário pelo @usuario.");
        if (!arquivo) throw new Error("Anexe a foto do comprovante do vínculo.");
        btn.disabled = true;
        const caminho = await enviarImagem("documentos", ctx.eu.id, arquivo);
        await rpc("registrar_interno", { p_usuario: u.usuario, p_comprovante: caminho, p_forma: forma.value, p_valor: Number(valor.value),
          p_cargo: cargo.value || null, p_matricula: matricula.value || null });
        fechar(); aviso(`Registrado. ${u.nome_exibicao} precisa confirmar no app dele.`); depois();
      } catch (err) { aviso(err.message, "erro"); btn.disabled = false; }
    } },
      h("div", { class: "campo" }, h("label", null, "Funcionário"), pessoa.el),
      rotFoto,
      h("div", { class: "form" },
        h("div", { class: "campo" }, h("label", null, "Cargo"), cargo),
        h("div", { class: "campo" }, h("label", null, "Matrícula"), matricula),
        h("div", { class: "campo" }, h("label", null, "Salário: forma"), forma),
        h("div", { class: "campo" }, h("label", null, "Valor"), valor)),
      h("p", { class: "dica" }, "O comprovante fica guardado só para você e para o funcionário. Ele confirma uma vez e pronto."),
      h("div", { class: "acoes" }, btn));
  }, { largo: true });
}

function colocarInterno(ctx, i, recarregar) {
  modal(`Colocar ${i.nome} na obra`, (fechar) => formulario([
    { nome: "especialidades", rotulo: "O que ele vai fazer aqui", tipo: "checks", opcoes: ESPECIALIDADES },
  ], async (v) => {
    await rpc("vincular_interno", { p_obra: ctx.obra.id, p_usuario: i.usuario_id, p_funcao: (v.especialidades || []).map(nomeEsp).join(", ") || i.cargo, p_especialidades: v.especialidades || [] });
    fechar(); aviso(`${i.nome} entrou na obra (interno, ${textoValor(i.forma, i.valor)}).`); recarregar();
  }, { botao: "Colocar na obra" }), { largo: true });
}

function editarMembro(ctx, m, r, pend, recarregar) {
  const prof = m.papel !== "financeiro";
  const interno = m.vinculo === "interno";
  const campos = [
    prof && ctx.gestor ? { nome: "especialidades", rotulo: "Especialidades", tipo: "checks", opcoes: ESPECIALIDADES, valor: m.especialidades } : null,
    ctx.gestor ? { nome: "papel", rotulo: "Papel", tipo: "select", valor: m.papel || "profissional",
      opcoes: [["profissional", "Profissional"], ["financeiro", "Financeiro / co-gestor"]] } : null,
    ctx.financeiro && prof ? { nome: "forma", rotulo: "Forma de pagamento", tipo: "select", valor: pend?.forma || r?.forma || "diaria",
      opcoes: interno ? FORMAS_INTERNO : FORMAS_PAGTO } : null,
    ctx.financeiro && prof ? { nome: "valor", rotulo: "Valor (R$ por dia / semana / mês ou total da empreitada)", tipo: "number", passo: "0.01", min: 0, valor: pend?.valor ?? r?.valor,
      dica: interno ? "Funcionário interno: vale na hora." : "Autônomo: vira uma nova proposta e só vale quando ele aceitar." } : null,
    ctx.financeiro && prof && !interno ? { nome: "etapa", rotulo: "Etapa (se for empreitada)", tipo: "select", opcoes: [["", "—"], ...ctx.opcoesEtapas()] } : null,
    ctx.financeiro && prof ? { nome: "descricao", rotulo: "Detalhes combinados", tipo: "textarea", linhas: 2, valor: pend?.descricao || r?.descricao } : null,
  ].filter(Boolean);
  modal(`Editar ${m.usuarios.nome_exibicao}`, (fechar) => [
    pend ? h("div", { class: "aviso-compra" }, icone("alerta"), h("span", null, `Proposta de ${textoValor(pend.forma, pend.valor)} aguardando ele aceitar. `,
      botao("Cancelar proposta", async () => { await rpc("cancelar_proposta", { p_id: pend.id }); fechar(); recarregar(); }, "fantasma peq"))) : null,
    formulario(campos, async (v) => {
      if (ctx.gestor) await rpc("alterar_membro", { p_obra: ctx.obra.id, p_usuario: m.usuario_id, p_funcao: (v.especialidades || []).map(nomeEsp).join(", ") || null,
        p_especialidades: v.especialidades || m.especialidades || [], p_papel: v.papel });
      let msg = "Atualizado.";
      const mudou = "forma" in v && v.valor > 0 && (v.forma !== r?.forma || Number(v.valor) !== Number(r?.valor) || (v.descricao || null) !== (r?.descricao || null));
      if (mudou) {
        const res = await rpc("definir_remuneracao", { p_obra: ctx.obra.id, p_usuario: m.usuario_id, p_forma: v.forma, p_valor: v.valor,
          p_descricao: v.descricao, p_etapa: v.etapa || null });
        msg = res === "proposta" ? "Proposta enviada. O novo valor vale quando ele aceitar." : "Valor atualizado.";
      }
      fechar(); aviso(msg); recarregar();
    }),
  ], { largo: true });
}

async function resetarSenha(m) {
  if (!(await confirmar(`Gerar senha temporária para ${m.usuarios.nome_exibicao}? A senha atual deixa de funcionar.`))) return;
  const r = await funcao("conta", { acao: "resetar_profissional", profissional_id: m.usuario_id });
  modal("Senha temporária", [
    h("p", null, `Passe esta senha para @${m.usuarios.usuario}. Ele vai criar uma nova ao entrar.`),
    h("p", { class: "codigo" }, r.senha_temporaria),
  ]);
}
