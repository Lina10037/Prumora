// Edge Function "energia-coletor": roda a cada 15 min (pg_cron).
//  1. Lê cada tomada Tuya e grava a leitura de energia
//  2. Desliga tomadas ligadas fora do horário da obra
//  3. Expira convites vencidos
// Protegida pelo cabeçalho x-coletor-chave = segredo COLETOR_CHAVE.
import { clienteServico, cors, erro, json } from "../_shared/comum.ts";
import { ligarDesligar, lerDispositivo } from "../_shared/tuya.ts";

// Como calcular o kWh de cada leitura (veja o README):
//  "acumulado" -> add_ele é o total do plug; grava a diferença para a leitura anterior
//  "incremento" -> add_ele já é o consumo desde o último envio do plug
//  "potencia"  -> estima pela potência instantânea × tempo desde a última leitura
const MODO = Deno.env.get("TUYA_ADD_ELE_MODO") ?? "potencia";
const INTERVALO_MAX_H = 0.5; // não estima além de 30 min sem leitura

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const chave = Deno.env.get("COLETOR_CHAVE");
  if (!chave || req.headers.get("x-coletor-chave") !== chave) return erro("Não autorizado.", 401);

  const adm = clienteServico();
  const agora = new Date();
  const relatorio = { lidos: 0, falhas: [] as string[], desligados_fora_horario: 0, convites_expirados: 0 };

  const { data: plugs, error } = await adm
    .from("plugs")
    .select("id, obra_id, nome, device_id, plataforma, kwh_total_bruto, ultima_leitura_em, potencia_atual_w, obras!inner(status)")
    .eq("plataforma", "tuya");
  if (error) return erro(error.message, 500);

  for (const p of plugs ?? []) {
    try {
      const l = await lerDispositivo(p.device_id);

      let kwh = 0;
      if (MODO === "acumulado" && l.add_ele_kwh !== null) {
        if (p.kwh_total_bruto !== null && l.add_ele_kwh >= Number(p.kwh_total_bruto)) {
          kwh = l.add_ele_kwh - Number(p.kwh_total_bruto);
        }
      } else if (MODO === "incremento" && l.add_ele_kwh !== null) {
        kwh = l.add_ele_kwh;
      } else if (p.ultima_leitura_em && l.potencia_w !== null) {
        const horas = Math.min((agora.getTime() - new Date(p.ultima_leitura_em).getTime()) / 3_600_000, INTERVALO_MAX_H);
        const potMedia = ((Number(p.potencia_atual_w ?? 0)) + l.potencia_w) / 2;
        kwh = (potMedia * horas) / 1000;
      }

      // Quem está com a ferramenta ligada nesta tomada
      const { data: ferr } = await adm.from("ferramentas").select("id").eq("plug_id", p.id).maybeSingle();
      let profissional: string | null = null;
      if (ferr) {
        const { data: emp } = await adm.from("emprestimos").select("profissional_id")
          .eq("ferramenta_id", ferr.id).is("devolvido_em", null).maybeSingle();
        profissional = emp?.profissional_id ?? null;
      }
      const { data: etapa } = await adm.rpc("etapa_atual", { p_obra: p.obra_id });

      if (l.online) {
        await adm.from("leituras_energia").insert({
          plug_id: p.id, obra_id: p.obra_id, ferramenta_id: ferr?.id ?? null, profissional_id: profissional,
          etapa_id: etapa ?? null, lido_em: agora.toISOString(), potencia_w: l.potencia_w,
          tensao_v: l.tensao_v, corrente_a: l.corrente_a, kwh_incremento: Math.max(0, Number(kwh.toFixed(4))),
        });
      }
      await adm.from("plugs").update({
        online: l.online, ligado: l.ligado, potencia_atual_w: l.potencia_w,
        kwh_total_bruto: l.add_ele_kwh ?? p.kwh_total_bruto, ultima_leitura_em: agora.toISOString(),
      }).eq("id", p.id);
      relatorio.lidos++;

      // Corte automático fora do horário
      if (l.online && l.ligado) {
        const { data: dentro } = await adm.rpc("dentro_horario", { p_obra: p.obra_id });
        const { count } = await adm.from("horarios_obra").select("*", { count: "exact", head: true }).eq("obra_id", p.obra_id);
        if (!dentro && (count ?? 0) > 0) {
          await ligarDesligar(p.device_id, false);
          await adm.from("plugs").update({ ligado: false }).eq("id", p.id);
          await adm.from("auditoria").insert({
            obra_id: p.obra_id, acao: "plug_desligado_fora_horario", tabela: "plugs", registro_id: p.id,
          });
          relatorio.desligados_fora_horario++;
        }
      }
    } catch (e) {
      relatorio.falhas.push(`${p.nome}: ${(e as Error).message}`);
      await adm.from("plugs").update({ online: false }).eq("id", p.id);
    }
  }

  const { data: exp } = await adm.from("convites").update({ status: "expirado" })
    .eq("status", "pendente").lt("expira_em", agora.toISOString()).select("id");
  relatorio.convites_expirados = exp?.length ?? 0;
  await adm.rpc("limpar_notificacoes");

  return json(relatorio);
});
