import { sb, rpc, mensagemErro } from "../sb.js";
import { trocaModo } from "./inicio.js";
import { h, limpar, formulario, aviso, secao, botao, confirmar } from "../ui.js";
import { estado } from "../app.js";
import { mostrarCodigo } from "./entrar.js";

export function telaConta(app) {
  const eu = estado.eu;
  limpar(app,
    h("h1", null, "Minha conta"),
    secao("Dados",
      h("dl", { class: "dados" },
        h("dt", null, "Nome"), h("dd", null, eu.nome_exibicao),
        h("dt", null, "Usuário"), h("dd", null, eu.usuario),
        h("dt", null, "Perfil"), h("dd", null, eu.perfil === "gestor" ? `Gestor (agora no modo ${(eu.modo || "gestor") === "gestor" ? "gestor" : "profissional"})` : "Profissional"),
        eu.codigo ? [h("dt", null, "Código de funcionário"), h("dd", null, h("strong", null, eu.codigo))] : null),
      eu.perfil === "gestor" ? h("div", { class: "pilha" }, h("small", null, "Trabalha também como profissional na obra de outro gestor? Troque o modo. No modo profissional você vê as obras em que foi chamado; no modo gestor, as suas."), trocaModo(app)) : null,
      formulario([{ nome: "nome_exibicao", rotulo: "Nome de exibição", obrigatorio: true, valor: eu.nome_exibicao }],
        async (v) => {
          const { error } = await sb.from("usuarios").update({ nome_exibicao: v.nome_exibicao }).eq("id", eu.id);
          if (error) throw new Error(mensagemErro(error));
          eu.nome_exibicao = v.nome_exibicao;
          aviso("Nome atualizado.");
        }, { botao: "Salvar nome" })),
    secao("Trocar senha",
      formulario([
        { nome: "senha", rotulo: "Nova senha", tipo: "password", obrigatorio: true, minimo: 8, autocomplete: "new-password" },
        { nome: "senha2", rotulo: "Repita a senha", tipo: "password", obrigatorio: true, autocomplete: "new-password" },
      ], async (v, form) => {
        if ((v.senha || "").length < 8) throw new Error("A senha precisa ter pelo menos 8 caracteres.");
        if (v.senha !== v.senha2) throw new Error("As senhas não conferem.");
        const { error } = await sb.auth.updateUser({ password: v.senha });
        if (error) throw new Error(mensagemErro(error));
        form.reset();
        aviso("Senha trocada.");
      }, { botao: "Trocar senha" })),
    secao("Código de recuperação",
      h("p", null, "Gere um código novo se perdeu o anterior. O antigo deixa de valer."),
      botao("Gerar novo código", async () => {
        if (!(await confirmar("Gerar um novo código? O código atual deixará de funcionar."))) return;
        mostrarCodigo(await rpc("gerar_codigo_recuperacao"));
      })),
    secao("Acessos",
      h("p", null, "Você pode estar conectado no celular e no computador ao mesmo tempo."),
      h("div", { class: "acoes esquerda" },
        botao("Sair deste aparelho", () => sb.auth.signOut({ scope: "local" }), "sec"),
        botao("Sair de todos os aparelhos", async () => {
          if (await confirmar("Encerrar o acesso em todos os aparelhos?", { perigo: true, ok: "Sair de todos" }))
            await sb.auth.signOut({ scope: "global" });
        }, "perigo"))));
}
