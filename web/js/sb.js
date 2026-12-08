import { createClient } from "https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm";
import { SUPABASE_URL, SUPABASE_CHAVE_PUBLICA, DOMINIO_LOGIN, FUSO } from "./config.js";

export const sb = createClient(SUPABASE_URL, SUPABASE_CHAVE_PUBLICA, {
  auth: { persistSession: true, autoRefreshToken: true, storageKey: "prumora-sessao" },
});

export const emailDoUsuario = (u) => `${u.trim().toLowerCase()}@${DOMINIO_LOGIN}`;
export const USUARIO_VALIDO = /^[a-z0-9._]{3,30}$/;

/** Traduz erros comuns do Supabase para português */
export function mensagemErro(e) {
  const m = e?.message || String(e);
  if (/Invalid login credentials/i.test(m)) return "Usuário ou senha inválidos.";
  if (/User already registered/i.test(m)) return "Este nome de usuário já está em uso.";
  if (/duplicate key.*usuario/i.test(m)) return "Este nome de usuário já está em uso.";
  if (/Password should be at least/i.test(m)) return "A senha precisa ter pelo menos 8 caracteres.";
  if (/row-level security/i.test(m)) return "Você não tem permissão para isso.";
  if (/rate limit/i.test(m)) return "Muitas tentativas. Aguarde alguns minutos.";
  if (/Failed to fetch|NetworkError/i.test(m)) return "Sem conexão com o servidor.";
  return m;
}

/** Executa uma consulta e lança erro em português se falhar */
export async function q(promessa) {
  const { data, error } = await promessa;
  if (error) throw new Error(mensagemErro(error));
  return data;
}

export const rpc = (nome, args) => q(sb.rpc(nome, args));

/** Chama uma Edge Function e devolve o JSON (lança a mensagem de erro do servidor) */
export async function funcao(nome, corpo) {
  const { data, error } = await sb.functions.invoke(nome, { body: corpo });
  if (error) {
    let msg = error.message;
    try { const j = await error.context.json(); msg = j.erro || msg; } catch { /* sem corpo */ }
    throw new Error(msg);
  }
  return data;
}

// ---- formatação ----
export const moeda = (v) => Number(v || 0).toLocaleString("pt-BR", { style: "currency", currency: "BRL" });
export const num = (v, casas = 2) => Number(v || 0).toLocaleString("pt-BR", { maximumFractionDigits: casas });
export const data = (d) => (d ? new Date(d.length === 10 ? d + "T12:00:00" : d).toLocaleDateString("pt-BR", { timeZone: FUSO }) : "—");
export const dataHora = (d) => (d ? new Date(d).toLocaleString("pt-BR", { timeZone: FUSO, dateStyle: "short", timeStyle: "short" }) : "—");
export const hoje = () => new Date().toLocaleDateString("sv-SE", { timeZone: FUSO });
