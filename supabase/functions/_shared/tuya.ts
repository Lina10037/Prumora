// Cliente mínimo da Tuya IoT Platform (Open API v1.0) com assinatura HMAC-SHA256.
// Documentação: https://developer.tuya.com/en/docs/iot/new-singnature

const ENDPOINT = Deno.env.get("TUYA_ENDPOINT") ?? "https://openapi.tuyaus.com";
const CLIENT_ID = Deno.env.get("TUYA_CLIENT_ID") ?? "";
const SECRET = Deno.env.get("TUYA_CLIENT_SECRET") ?? "";

const enc = new TextEncoder();

async function sha256Hex(texto: string): Promise<string> {
  const h = await crypto.subtle.digest("SHA-256", enc.encode(texto));
  return [...new Uint8Array(h)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function hmacUpper(texto: string): Promise<string> {
  const chave = await crypto.subtle.importKey("raw", enc.encode(SECRET), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("HMAC", chave, enc.encode(texto));
  return [...new Uint8Array(sig)].map((b) => b.toString(16).padStart(2, "0")).join("").toUpperCase();
}

let tokenCache: { token: string; expira: number } | null = null;

async function chamar(metodo: "GET" | "POST", caminho: string, corpo?: unknown, comToken = true): Promise<any> {
  if (!CLIENT_ID || !SECRET) throw new Error("TUYA_CLIENT_ID e TUYA_CLIENT_SECRET não configurados.");
  const body = corpo === undefined ? "" : JSON.stringify(corpo);
  const t = Date.now().toString();
  const nonce = crypto.randomUUID();
  const texto = [metodo, await sha256Hex(body), "", caminho].join("\n");
  const token = comToken ? await obterToken() : "";
  const sign = await hmacUpper(CLIENT_ID + token + t + nonce + texto);

  const headers: Record<string, string> = {
    client_id: CLIENT_ID, sign, t, nonce, sign_method: "HMAC-SHA256", "Content-Type": "application/json",
  };
  if (comToken) headers.access_token = token;

  const resp = await fetch(ENDPOINT + caminho, { method: metodo, headers, body: body || undefined });
  const dados = await resp.json();
  if (!dados.success) throw new Error(`Tuya ${caminho}: ${dados.code} ${dados.msg}`);
  return dados.result;
}

async function obterToken(): Promise<string> {
  if (tokenCache && tokenCache.expira > Date.now() + 60_000) return tokenCache.token;
  const r = await chamar("GET", "/v1.0/token?grant_type=1", undefined, false);
  tokenCache = { token: r.access_token, expira: Date.now() + r.expire_time * 1000 };
  return tokenCache.token;
}

export interface LeituraTuya {
  online: boolean;
  ligado: boolean | null;
  potencia_w: number | null;
  tensao_v: number | null;
  corrente_a: number | null;
  add_ele_kwh: number | null;
}

// Escalas mais comuns dos plugs Tuya/Smart Life/Avant Neo. Confira no plug real
// (Tuya IoT Platform > Device > Standard Instruction Set) e ajuste por variável de ambiente.
const ESC_POT = Number(Deno.env.get("TUYA_ESCALA_POTENCIA") ?? "10");     // cur_power  /10 = W
const ESC_TEN = Number(Deno.env.get("TUYA_ESCALA_TENSAO") ?? "10");       // cur_voltage /10 = V
const ESC_COR = Number(Deno.env.get("TUYA_ESCALA_CORRENTE") ?? "1000");   // cur_current mA -> A
const ESC_ENE = Number(Deno.env.get("TUYA_ESCALA_ENERGIA") ?? "1000");    // add_ele /1000 = kWh

export async function lerDispositivo(deviceId: string): Promise<LeituraTuya> {
  const r = await chamar("GET", `/v1.0/devices/${encodeURIComponent(deviceId)}`);
  const st: Record<string, unknown> = {};
  for (const s of r.status ?? []) st[s.code] = s.value;
  const num = (v: unknown, esc: number) => (typeof v === "number" ? v / esc : null);
  const sw = st["switch_1"] ?? st["switch"];
  return {
    online: !!r.online,
    ligado: typeof sw === "boolean" ? sw : null,
    potencia_w: num(st["cur_power"], ESC_POT),
    tensao_v: num(st["cur_voltage"], ESC_TEN),
    corrente_a: num(st["cur_current"], ESC_COR),
    add_ele_kwh: num(st["add_ele"], ESC_ENE),
  };
}

export async function ligarDesligar(deviceId: string, ligar: boolean): Promise<void> {
  const codigo = Deno.env.get("TUYA_CODIGO_SWITCH") ?? "switch_1";
  await chamar("POST", `/v1.0/devices/${encodeURIComponent(deviceId)}/commands`, {
    commands: [{ code: codigo, value: ligar }],
  });
}
