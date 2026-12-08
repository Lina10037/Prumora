import { sb, q } from "./sb.js";
import { h, limpar, erro } from "./ui.js";
import { telaEntrar, telaTrocarSenha } from "./telas/entrar.js";
import { telaInicio } from "./telas/inicio.js";
import { telaConta } from "./telas/conta.js";
import { telaObra } from "./telas/obra.js";

export const estado = { sessao: null, eu: null };
const app = document.getElementById("app");
const topo = document.getElementById("topo");

async function carregarEu() {
  const { data } = await sb.auth.getSession();
  estado.sessao = data.session;
  estado.eu = null;
  if (estado.sessao) {
    estado.eu = await q(sb.from("usuarios").select("*").eq("id", estado.sessao.user.id).single());
  }
}

export async function rotear() {
  const partes = (location.hash.replace(/^#\/?/, "") || "inicio").split("/");
  const [rota, ...args] = partes;
  try {
    if (!estado.sessao) {
      topo.hidden = true;
      if (rota !== "entrar") { location.hash = "#/entrar"; return; }
      return telaEntrar(app);
    }
    if (estado.sessao.user.user_metadata?.trocar_senha && rota !== "trocar-senha") {
      location.hash = "#/trocar-senha"; return;
    }
    topo.hidden = false;
    document.getElementById("link-conta").textContent = estado.eu?.nome_exibicao?.split(" ")[0] || "Conta";
    window.scrollTo(0, 0);
    switch (rota) {
      case "entrar": location.hash = "#/inicio"; return;
      case "trocar-senha": return telaTrocarSenha(app);
      case "conta": return telaConta(app);
      case "obra": return telaObra(app, args[0], args[1] || "painel");
      default: return telaInicio(app);
    }
  } catch (e) {
    erro(e);
    limpar(app, h("section", { class: "cartao" }, h("h2", null, "Algo deu errado"), h("p", null, e.message),
      h("a", { href: "#/inicio" }, "Voltar ao início")));
  }
}

sb.auth.onAuthStateChange(async (evento, sessao) => {
  if (evento === "TOKEN_REFRESHED") { estado.sessao = sessao; return; }
  if (evento === "SIGNED_OUT") { estado.sessao = null; estado.eu = null; irPara("#/entrar"); }
  if (evento === "USER_UPDATED") estado.sessao = sessao;
});

window.addEventListener("hashchange", rotear);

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
