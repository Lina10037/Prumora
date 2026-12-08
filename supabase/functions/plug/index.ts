// Edge Function "plug": liga/desliga a tomada inteligente de uma ferramenta.
// Corpo: { plug_id: string, ligar: boolean }  ou  { plug_id: string, testar: true } (só o gestor: lê a tomada)
import { clienteServico, clienteUsuario, cors, erro, json, usuarioDaRequisicao } from "../_shared/comum.ts";
import { ligarDesligar, lerDispositivo } from "../_shared/tuya.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return erro("Método não permitido.", 405);

  const usuario = await usuarioDaRequisicao(req);
  if (!usuario) return erro("Faça login novamente.", 401);

  let corpo: any;
  try { corpo = await req.json(); } catch { return erro("Corpo inválido."); }
  const { plug_id, ligar, testar } = corpo;
  if (plug_id && testar === true) {
    // teste de configuração: confere se o Device ID responde e traz a leitura atual
    const { data: meu } = await clienteUsuario(req).from("plugs").select("obra_id").eq("id", plug_id).maybeSingle();
    if (!meu) return erro("Tomada não encontrada.", 404);
    const { data: gestor } = await clienteUsuario(req).rpc("eh_gestor", { p_obra: meu.obra_id });
    if (!gestor) return erro("Só o gestor testa a tomada.", 403);
    const adm = clienteServico();
    const { data: plug } = await adm.from("plugs").select("device_id, plataforma").eq("id", plug_id).single();
    if (plug?.plataforma !== "tuya") return erro("Por enquanto só tomadas Tuya/Smart Life/Avant Neo são suportadas.", 501);
    try {
      const l = await lerDispositivo(plug.device_id);
      await adm.from("plugs").update({ online: l.online, ligado: l.ligado, potencia_atual_w: l.potencia_w, ultima_leitura_em: new Date().toISOString() }).eq("id", plug_id);
      return json({ ok: true, leitura: l });
    } catch (e) {
      const m = (e as Error).message;
      return erro(/TUYA|secret|token|sign/i.test(m) ? "O servidor ainda não tem as chaves da Tuya (TUYA_CLIENT_ID e TUYA_CLIENT_SECRET) ou elas estão erradas: " + m
        : "A Tuya não achou essa tomada. Confira o Device ID e se a conta do app está ligada ao projeto Tuya: " + m, 502);
    }
  }
  if (!plug_id || typeof ligar !== "boolean") return erro("Informe plug_id e ligar.");

  // A regra de permissão roda no banco, como o próprio usuário
  const { data: motivo, error } = await clienteUsuario(req).rpc("motivo_bloqueio_plug", { p_plug: plug_id, p_ligar: ligar });
  if (error) return erro(error.message, 400);
  if (motivo) return erro(motivo, 403);

  const adm = clienteServico();
  const { data: plug } = await adm.from("plugs").select("id, obra_id, device_id, plataforma").eq("id", plug_id).single();
  if (!plug) return erro("Tomada não encontrada.", 404);
  if (plug.plataforma !== "tuya") return erro("Por enquanto só tomadas Tuya/Smart Life/Avant Neo são suportadas.", 501);

  try {
    await ligarDesligar(plug.device_id, ligar);
  } catch (e) {
    return erro("A tomada não respondeu: " + (e as Error).message, 502);
  }
  await adm.from("plugs").update({ ligado: ligar }).eq("id", plug_id);
  await adm.from("auditoria").insert({
    usuario_id: usuario.id, obra_id: plug.obra_id, acao: ligar ? "plug_ligado" : "plug_desligado",
    tabela: "plugs", registro_id: plug_id,
  });
  return json({ ok: true, ligado: ligar });
});
