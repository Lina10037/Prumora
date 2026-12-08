import { sb, rpc, funcao, emailDoUsuario, USUARIO_VALIDO, mensagemErro } from "../sb.js";
import { h, limpar, formulario, aviso, modal } from "../ui.js";
import { icone } from "../icones.js";
import { aposLogin, irPara } from "../app.js";

export function telaEntrar(app) {
  const corpo = h("div");
  const abas = [
    ["entrar", "Entrar", formEntrar],
    ["criar", "Criar conta", formCriar],
    ["recuperar", "Esqueci a senha", formRecuperar],
  ];
  const nav = h("div", { class: "abas" });
  const mostrar = (chave) => {
    nav.querySelectorAll("button").forEach((b) => b.classList.toggle("ativa", b.dataset.k === chave));
    limpar(corpo, abas.find((a) => a[0] === chave)[2]());
  };
  for (const [k, t] of abas) nav.append(h("button", { type: "button", "data-k": k, onclick: () => mostrar(k) }, t));

  const recurso = (ico, t, d) => h("li", null, h("span", { class: "rec-ico" }, icone(ico, { tam: 20 })), h("div", null, h("strong", null, t), h("small", null, d)));
  limpar(app, h("div", { class: "entrada-fundo" }, h("div", { class: "entrada-dupla" },
    h("div", { class: "entrada-marca" },
      h("div", { class: "logo-grande" }, h("img", { src: "icones/icone-192.png", alt: "" }), "Prumora"),
      h("p", { class: "slogan" }, "A obra no prumo, em tempo real."),
      h("ul", { class: "recursos" },
        recurso("cronograma", "Etapas e subetapas", "Responsáveis, tarefas e andamento automático"),
        recurso("nota", "Compras com nota fiscal", "Material só entra no estoque com a foto da nota"),
        recurso("financeiro", "Orçado x realizado", "Custos por categoria, por etapa e por m²"),
        recurso("raio", "Energia das ferramentas", "Tomadas inteligentes e custo da luz da obra"))),
    h("section", { class: "cartao entrada-cartao" }, nav, corpo))));
  mostrar("entrar");
}

function formEntrar() {
  return formulario([
    { nome: "usuario", rotulo: "Nome de usuário", obrigatorio: true, autocomplete: "username" },
    { nome: "senha", rotulo: "Senha", tipo: "password", obrigatorio: true, autocomplete: "current-password" },
  ], async (v) => {
    const { error } = await sb.auth.signInWithPassword({ email: emailDoUsuario(v.usuario), password: v.senha });
    if (error) throw new Error(mensagemErro(error));
    await aposLogin();
  }, { botao: "Entrar" });
}

function formCriar() {
  return formulario([
    { nome: "perfil", rotulo: "Vou usar como", tipo: "select", obrigatorio: true, valor: "profissional",
      opcoes: [["gestor", "Gestor (dono/responsável pela obra)"], ["profissional", "Profissional (pedreiro, eletricista…)"]] },
    { nome: "nome_exibicao", rotulo: "Seu nome", obrigatorio: true },
    { nome: "usuario", rotulo: "Nome de usuário", obrigatorio: true, autocomplete: "username",
      dica: "3 a 30 caracteres: letras minúsculas, números, ponto e _. Não pode ser trocado depois." },
    { nome: "senha", rotulo: "Senha", tipo: "password", obrigatorio: true, minimo: 8, autocomplete: "new-password" },
    { nome: "senha2", rotulo: "Repita a senha", tipo: "password", obrigatorio: true, autocomplete: "new-password" },
  ], async (v) => {
    const usuario = (v.usuario || "").toLowerCase();
    if (!USUARIO_VALIDO.test(usuario)) throw new Error("Nome de usuário inválido. Use só a-z, 0-9, ponto e _ (3 a 30).");
    if ((v.senha || "").length < 8) throw new Error("A senha precisa ter pelo menos 8 caracteres.");
    if (v.senha !== v.senha2) throw new Error("As senhas não conferem.");

    const { data, error } = await sb.auth.signUp({
      email: emailDoUsuario(usuario), password: v.senha,
      options: { data: { usuario, nome_exibicao: v.nome_exibicao, perfil: v.perfil } },
    });
    if (error) throw new Error(mensagemErro(error));
    if (!data.session) {
      // Conta criada sem sessão (confirmação de e-mail ligada): tenta entrar direto
      const ent = await sb.auth.signInWithPassword({ email: emailDoUsuario(usuario), password: v.senha });
      if (ent.error) throw new Error(mensagemErro(ent.error));
    }
    const { data: { user } } = await sb.auth.getUser();
    const { data: perfil } = await sb.from("usuarios").select("id").eq("id", user.id).maybeSingle();
    if (!perfil) {
      await sb.auth.signOut();
      throw new Error("A conta foi criada, mas o perfil não. Rode supabase/CORRIGIR_LOGIN.sql no Supabase e entre pela aba Entrar.");
    }
    const codigo = await rpc("gerar_codigo_recuperacao");
    mostrarCodigo(codigo, aposLogin);
  }, { botao: "Criar conta" });
}

export function mostrarCodigo(codigo, depois) {
  modal("Guarde seu código de recuperação", (fechar) => [
    h("p", null, "Como o Prumora não usa e-mail, este código é a única forma de recuperar sua senha sozinho. Ele aparece só agora."),
    h("p", { class: "codigo" }, codigo),
    h("div", { class: "acoes" },
      h("button", { class: "sec", type: "button", onclick: () => navigator.clipboard?.writeText(codigo).then(() => aviso("Copiado.")) }, "Copiar"),
      h("button", { type: "button", onclick: () => { fechar(); depois?.(); } }, "Anotei, continuar")),
  ]);
}

function formRecuperar() {
  return h("div", null,
    h("p", { class: "dica" }, "Use o código de recuperação mostrado quando você criou a conta. " +
      "Se for profissional e perdeu o código, peça ao gestor da obra uma senha temporária."),
    formulario([
      { nome: "usuario", rotulo: "Nome de usuário", obrigatorio: true },
      { nome: "codigo", rotulo: "Código de recuperação", obrigatorio: true, placeholder: "XXXX-XXXX-XXXX-XXXX" },
      { nome: "senha", rotulo: "Nova senha", tipo: "password", obrigatorio: true, minimo: 8 },
    ], async (v) => {
      const r = await funcao("conta", { acao: "recuperar", usuario: v.usuario, codigo: v.codigo, nova_senha: v.senha });
      mostrarCodigo(r.novo_codigo, () => aviso("Senha trocada. Entre com a nova senha."));
    }, { botao: "Trocar senha" }));
}

export function telaTrocarSenha(app) {
  limpar(app, h("section", { class: "cartao estreito" },
    h("h2", null, "Crie uma nova senha"),
    h("p", null, "O gestor gerou uma senha temporária para você. Defina agora a sua senha definitiva."),
    formulario([
      { nome: "senha", rotulo: "Nova senha", tipo: "password", obrigatorio: true, minimo: 8, autocomplete: "new-password" },
      { nome: "senha2", rotulo: "Repita a senha", tipo: "password", obrigatorio: true, autocomplete: "new-password" },
    ], async (v) => {
      if ((v.senha || "").length < 8) throw new Error("A senha precisa ter pelo menos 8 caracteres.");
      if (v.senha !== v.senha2) throw new Error("As senhas não conferem.");
      const { error } = await sb.auth.updateUser({ password: v.senha, data: { trocar_senha: false } });
      if (error) throw new Error(mensagemErro(error));
      await sb.auth.refreshSession();
      const codigo = await rpc("gerar_codigo_recuperacao");
      mostrarCodigo(codigo, () => irPara("#/inicio"));
    }, { botao: "Salvar senha" })));
}
