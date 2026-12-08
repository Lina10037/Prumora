import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";

export const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-coletor-chave",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export function json(corpo: unknown, status = 200): Response {
  return new Response(JSON.stringify(corpo), {
    status,
    headers: { ...cors, "Content-Type": "application/json; charset=utf-8" },
  });
}

export function erro(mensagem: string, status = 400): Response {
  return json({ erro: mensagem }, status);
}

const URL = Deno.env.get("SUPABASE_URL")!;
const CHAVE_SERVICO = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const CHAVE_PUBLICA = Deno.env.get("SUPABASE_ANON_KEY")!;

/** Cliente com poderes de servidor (ignora RLS). Nunca expor ao navegador. */
export function clienteServico(): SupabaseClient {
  return createClient(URL, CHAVE_SERVICO, { auth: { persistSession: false, autoRefreshToken: false } });
}

/** Cliente agindo como o usuário que chamou (respeita RLS e auth.uid()). */
export function clienteUsuario(req: Request): SupabaseClient {
  return createClient(URL, CHAVE_PUBLICA, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
  });
}

export async function usuarioDaRequisicao(req: Request) {
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!token) return null;
  const { data, error } = await clienteServico().auth.getUser(token);
  if (error || !data.user) return null;
  return data.user;
}

/** Código de recuperação no formato XXXX-XXXX-XXXX-XXXX */
export function novoCodigo(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(8));
  const hex = Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("").toUpperCase();
  return hex.match(/.{4}/g)!.join("-");
}

/** Senha temporária legível (sem 0/O/1/l) */
export function senhaTemporaria(): string {
  const alfabeto = "ABCDEFGHJKMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789";
  const bytes = crypto.getRandomValues(new Uint8Array(10));
  return Array.from(bytes, (b) => alfabeto[b % alfabeto.length]).join("");
}
