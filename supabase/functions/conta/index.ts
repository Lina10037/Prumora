// Edge Function "conta": recuperação de senha sem e-mail.
//  - acao "recuperar": usuario + codigo de recuperação + nova_senha (sem login)
//  - acao "resetar_profissional": gestor gera senha temporária para profissional da sua obra
import { clienteServico, cors, erro, json, novoCodigo, senhaTemporaria, usuarioDaRequisicao } from "../_shared/comum.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return erro("Método não permitido.", 405);

  let corpo: any;
  try { corpo = await req.json(); } catch { return erro("Corpo inválido."); }
  const adm = clienteServico();

  if (corpo.acao === "recuperar") {
    const { usuario, codigo, nova_senha } = corpo;
    if (!usuario || !codigo || !nova_senha) return erro("Informe usuário, código e nova senha.");
    if (String(nova_senha).length < 8) return erro("A senha precisa ter pelo menos 8 caracteres.");

    // Atraso fixo dificulta tentativas em massa
    await new Promise((r) => setTimeout(r, 800));
    const { data: id, error } = await adm.rpc("verificar_codigo_recuperacao", { p_usuario: usuario, p_codigo: codigo });
    if (error) return erro("Falha ao verificar o código.", 500);
    if (!id) return erro("Usuário ou código de recuperação inválidos.", 401);

    const up = await adm.auth.admin.updateUserById(id, { password: nova_senha, user_metadata: { trocar_senha: false } });
    if (up.error) return erro("Não foi possível trocar a senha: " + up.error.message, 500);

    const novo = novoCodigo();
    await adm.rpc("definir_codigo_recuperacao", { p_usuario: id, p_codigo: novo });
    await adm.rpc("encerrar_sessoes", { p_usuario: id });
    await adm.from("auditoria").insert({ usuario_id: id, acao: "senha_recuperada", tabela: "usuarios", registro_id: id });
    return json({ ok: true, novo_codigo: novo });
  }

  if (corpo.acao === "resetar_profissional") {
    const gestor = await usuarioDaRequisicao(req);
    if (!gestor) return erro("Faça login novamente.", 401);
    const { profissional_id } = corpo;
    const { data: pode } = await adm.rpc("gestor_pode_resetar", { p_gestor: gestor.id, p_profissional: profissional_id });
    if (!pode) return erro("Você só pode redefinir a senha de profissionais ativos nas suas obras.", 403);

    const temp = senhaTemporaria();
    const up = await adm.auth.admin.updateUserById(profissional_id, { password: temp, user_metadata: { trocar_senha: true } });
    if (up.error) return erro("Não foi possível redefinir: " + up.error.message, 500);
    await adm.rpc("encerrar_sessoes", { p_usuario: profissional_id });
    await adm.from("auditoria").insert({
      usuario_id: gestor.id, acao: "senha_resetada_pelo_gestor", tabela: "usuarios", registro_id: profissional_id,
    });
    return json({ ok: true, senha_temporaria: temp });
  }

  return erro("Ação desconhecida.");
});
