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
  if (/User already registered/i.test(m)) return "Este nome de usuário já está em uso. Se a conta é sua, use a aba Entrar.";
  if (/Email not confirmed/i.test(m)) return "Conta ainda não liberada no servidor. Rode o arquivo supabase/CORRIGIR_LOGIN.sql no Supabase.";
  if (/sending confirmation|confirmation email/i.test(m)) return "O Supabase está tentando enviar e-mail de confirmação. Rode supabase/CORRIGIR_LOGIN.sql e desligue Confirm email.";
  if (/Database error saving new user/i.test(m)) return "O banco do Prumora não está instalado no Supabase. Rode supabase/PRUMORA_COLAR_NO_SUPABASE.sql.";
  if (/Signups not allowed/i.test(m)) return "Cadastro desativado no Supabase (Authentication > Sign In / Providers > Allow new users to sign up).";
  if (/invalid.*email|email.*invalid/i.test(m)) return "O Supabase recusou o login interno. Avise o suporte do Prumora.";
  if (/duplicate key.*usuario/i.test(m)) return "Este nome de usuário já está em uso.";
  if (/Password should be at least/i.test(m)) return "A senha precisa ter pelo menos 8 caracteres.";
  if (/column .* does not exist|Could not find the .* column|Could not find the function|function .* does not exist|relationship between/i.test(m))
    return "O banco do Prumora no Supabase está desatualizado (falta rodar o ATUALIZAR_V5.sql).";
  if (/coerce the result to a single JSON object/i.test(m)) return "Sua conta existe, mas está sem perfil no banco. Rode supabase/CORRIGIR_LOGIN.sql no Supabase.";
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

/** Links temporários (1 h) para arquivos privados do Storage: { caminho: url } */
export async function urlsAssinadas(bucket, caminhos) {
  const lista = [...new Set((caminhos || []).filter(Boolean))];
  if (!lista.length) return {};
  const { data } = await sb.storage.from(bucket).createSignedUrls(lista, 3600);
  return Object.fromEntries((data || []).filter((x) => x.signedUrl).map((x) => [x.path, x.signedUrl]));
}

/** Reduz fotos grandes do celular para no máximo 1920 px */
export async function reduzirImagem(arq, max = 1920) {
  if (!/^image\/(jpeg|png|webp)$/.test(arq.type)) return arq;
  try {
    const bmp = await createImageBitmap(arq);
    const esc = Math.min(1, max / Math.max(bmp.width, bmp.height));
    if (esc === 1 && arq.size < 1.5e6) return arq;
    const c = document.createElement("canvas");
    c.width = Math.round(bmp.width * esc); c.height = Math.round(bmp.height * esc);
    c.getContext("2d").drawImage(bmp, 0, 0, c.width, c.height);
    return await new Promise((r) => c.toBlob((b) => r(b || arq), "image/jpeg", 0.85));
  } catch { return arq; }
}

/** Envia uma imagem para o Storage e devolve o caminho salvo */
export async function enviarImagem(bucket, pasta, arq) {
  const img = await reduzirImagem(arq);
  const ext = img.type === "image/jpeg" ? "jpg" : img.type === "application/pdf" ? "pdf" : (arq.name.split(".").pop() || "jpg").toLowerCase();
  const caminho = `${pasta}/${crypto.randomUUID()}.${ext}`;
  const { error } = await sb.storage.from(bucket).upload(caminho, img, { contentType: img.type || arq.type });
  if (error) throw new Error(mensagemErro(error));
  return caminho;
}
