// Edge Function "plug": liga/desliga a tomada inteligente de uma ferramenta.
// Corpo: { plug_id: string, ligar: boolean }
import { clienteServico, clienteUsuario, cors, erro, json, usuarioDaRequisicao } from "../_shared/comum.ts";
import { ligarDesligar } from "../_shared/tuya.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return erro("Método não permitido.", 405);

  const usuario = await usuarioDaRequisicao(req);
  if (!usuario) return erro("Faça login novamente.", 401);

  let corpo: any;
  try { corpo = await req.json(); } catch { return erro("Corpo inválido."); }
  const { plug_id, ligar } = corpo;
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
