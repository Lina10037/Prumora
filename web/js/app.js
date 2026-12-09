import { sb, q } from "./sb.js";
import { h, limpar, erro, aviso, iniciais } from "./ui.js";
import { icone } from "./icones.js";
import { lateralGeral, esconderLateral, definirTitulo, barraGeral, esconderBarra, definirFab } from "./layout.js";
import { telaEntrar, telaTrocarSenha } from "./telas/entrar.js";
import { telaInicio } from "./telas/inicio.js";
import { telaConta } from "./telas/conta.js";
import { telaObra, sairDaObra } from "./telas/obra.js";
import { telaNotificacoes } from "./telas/notificacoes.js";
import { iniciarNativo, ehAppAndroid } from "./nativo.js";

export const estado = { sessao: null, eu: null, naoLidas: 0 };
const app = document.getElementById("app");
const topo = document.getElementById("topo");
let canalNotif = null;

async function carregarEu() {
  const { data } = await sb.auth.getSession();
  estado.sessao = data.session;
  estado.eu = null;
  if (estado.sessao) {
    estado.eu = await q(sb.from("usuarios").select("*").eq("id", estado.sessao.user.id).single());
    iniciarNotificacoes();
  } else {
    pararNotificacoes();
  }
}

export async function rotear() {
  const partes = (location.hash.replace(/^#\/?/, "") || "inicio").split("/");
  const [rota, ...args] = partes;
  if (rota !== "obra") sairDaObra();
  document.querySelectorAll(".modal-fundo, .folha-fundo").forEach((m) => m.remove());
  definirFab(null);
  try {
    if (!estado.sessao) {
      topo.hidden = true;
      esconderLateral();
      esconderBarra();
      if (rota !== "entrar") { location.hash = "#/entrar"; return; }
      return await telaEntrar(app);
    }
    if (estado.sessao.user.user_metadata?.trocar_senha && rota !== "trocar-senha") {
      location.hash = "#/trocar-senha"; return;
    }
    topo.hidden = false;
    document.getElementById("avatar").textContent = iniciais(estado.eu?.nome_exibicao);
    window.scrollTo(0, 0);
    if (rota !== "obra") {
      lateralGeral(rota === "entrar" ? "inicio" : rota, estado.naoLidas);
      barraGeral(["conta", "notificacoes", "kit"].includes(rota) ? rota : "inicio", estado.naoLidas);
      definirTitulo({ conta: "Minha conta", notificacoes: "Notificações", "trocar-senha": "Nova senha", kit: "Ferramentas do app" }[rota] ||
        ((estado.eu?.modo || estado.eu?.perfil) === "gestor" ? "Minhas obras" : "Minhas obras e convites"));
    }
    switch (rota) {
      case "entrar": location.hash = "#/inicio"; return;
      case "trocar-senha": return await telaTrocarSenha(app);
      case "conta": return await telaConta(app);
      case "notificacoes": return await telaNotificacoes(app);
      case "kit": return await (await import("./telas/kit.js")).telaKit(app);
      case "obra": return await telaObra(app, args[0], args[1] || "painel");
      default: return await telaInicio(app);
    }
  } catch (e) {
    erro(e);
    const desatualizado = /desatualizado/.test(e.message);
    limpar(app, h("section", { class: "cartao" },
      h("h2", null, desatualizado ? "Falta atualizar o banco no Supabase" : "Algo deu errado"),
      h("p", null, e.message),
      desatualizado ? h("ol", null,
        h("li", null, "Se ainda não rodou as versões anteriores, rode antes, em ordem: ", ...["V2", "V3", "V4", "V5", "V6"].flatMap((v, i) => [i ? ", " : "", h("a", { href: `https://raw.githubusercontent.com/Lina10037/Prumora/main/supabase/ATUALIZAR_${v}.sql`, target: "_blank", rel: "noopener" }, `ATUALIZAR_${v}.sql`)]), "."),
        h("li", null, "Abra o ", h("a", { href: "https://raw.githubusercontent.com/Lina10037/Prumora/main/supabase/ATUALIZAR_V7.sql", target: "_blank", rel: "noopener" }, "ATUALIZAR_V7.sql"), " e copie todo o texto."),
        h("li", null, "No Supabase: SQL Editor → New query → cole → Run."),
        h("li", null, "Volte aqui e toque em Tentar de novo.")) : null,
      h("div", { class: "acoes esquerda" },
        h("button", { type: "button", onclick: () => rotear() }, "Tentar de novo"),
        h("a", { href: "#/inicio", style: { alignSelf: "center" } }, "Voltar ao início"))));
  }
}

// ---------- notificações em tempo real ----------
export async function atualizarContador() {
  if (!estado.eu) return;
  const { count } = await sb.from("notificacoes").select("id", { count: "exact", head: true })
    .eq("usuario_id", estado.eu.id).eq("lida", false);
  estado.naoLidas = count || 0;
  const el = document.getElementById("contador-sino");
  el.hidden = estado.naoLidas === 0;
  el.textContent = estado.naoLidas > 99 ? "99+" : String(estado.naoLidas);
  const bi = document.querySelector('#barra-inferior a[href="#/notificacoes"] .bi-ico');
  if (bi) {
    bi.querySelector(".bi-badge")?.remove();
    if (estado.naoLidas) bi.append(h("span", { class: "bi-badge" }, estado.naoLidas > 99 ? "99+" : String(estado.naoLidas)));
  }
  const badge = document.querySelector('#lateral a[href="#/notificacoes"] .badge');
  if (badge) badge.textContent = estado.naoLidas || "";
}

function iniciarNotificacoes() {
  if (canalNotif) return;
  atualizarContador();
  canalNotif = sb.channel("notif-" + estado.eu.id)
    .on("postgres_changes", { event: "INSERT", schema: "public", table: "notificacoes", filter: `usuario_id=eq.${estado.eu.id}` },
      (msg) => {
        atualizarContador();
        aviso(msg.new.texto, "info");
        if (location.hash.startsWith("#/notificacoes") || location.hash === "#/inicio") rotear();
      })
    .subscribe();
}

function pararNotificacoes() {
  if (canalNotif) { sb.removeChannel(canalNotif); canalNotif = null; }
}

// ---------- conexão ----------
const faixaOffline = document.getElementById("offline");
const mostrarConexao = () => { faixaOffline.hidden = navigator.onLine; };
window.addEventListener("online", () => { mostrarConexao(); aviso("Conexão restabelecida."); rotear(); });
window.addEventListener("offline", mostrarConexao);
mostrarConexao();

// ---------- autenticação ----------
sb.auth.onAuthStateChange(async (evento, sessao) => {
  if (evento === "TOKEN_REFRESHED") { estado.sessao = sessao; return; }
  if (evento === "SIGNED_OUT") { estado.sessao = null; estado.eu = null; pararNotificacoes(); irPara("#/entrar"); }
  if (evento === "USER_UPDATED") estado.sessao = sessao;
});

window.addEventListener("hashchange", rotear);

// Celular com "Site para computador" ligado: o navegador finge tela larga, então forçamos o layout de celular
const ehCelular = () => matchMedia("(pointer: coarse)").matches && Math.min(screen.width, screen.height) < 600;
if (ehCelular()) document.documentElement.classList.add("celular");

// Instalação como app (PWA) no navegador; dentro do APK não é necessário
if ("serviceWorker" in navigator && !ehAppAndroid() && location.protocol === "https:") {
  navigator.serviceWorker.register("sw.js").catch(() => {});
}
iniciarNativo();
document.getElementById("ico-sino").append(icone("sino", { tam: 22 }));

(async () => {
  try { await carregarEu(); } catch (e) { erro(e); await sb.auth.signOut(); }
  rotear();
})();

export async function aposLogin() {
  await carregarEu();
  irPara("#/inicio");
}

export function irPara(hash) {
  if (location.hash === hash) rotear();
  else location.hash = hash;
}
