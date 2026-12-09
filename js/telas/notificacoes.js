import { sb, q, dataHora } from "../sb.js";
import { h, limpar, secao, botao, carregando } from "../ui.js";
import { estado, atualizarContador } from "../app.js";

export async function telaNotificacoes(app) {
  limpar(app, carregando());
  const lista = await q(sb.from("notificacoes").select("*, obras(nome)").eq("usuario_id", estado.eu.id)
    .order("criado_em", { ascending: false }).limit(100));
  const recarregar = () => telaNotificacoes(app);

  const abrir = async (n) => {
    if (!n.lida) await sb.from("notificacoes").update({ lida: true }).eq("id", n.id);
    await atualizarContador();
    location.hash = n.link || "#/inicio";
  };

  limpar(app,
    h("div", { class: "titulo-linha" },
      h("h1", null, "Notificações"),
      lista.some((n) => !n.lida) ? botao("Marcar todas como lidas", async () => {
        await q(sb.from("notificacoes").update({ lida: true }).eq("usuario_id", estado.eu.id).eq("lida", false));
        await atualizarContador(); recarregar();
      }, "sec peq") : null),
    secao(null, lista.length ? h("ul", { class: "notificacoes" }, lista.map((n) =>
      h("li", { class: n.lida ? "" : "nova" },
        h("button", { type: "button", class: "notif", onclick: () => abrir(n) },
          h("span", null, n.texto),
          h("small", null, `${dataHora(n.criado_em)}${n.obras?.nome ? " · " + n.obras.nome : ""}`)))))
      : h("p", { class: "vazio" }, "Nenhuma notificação. Convites, pedidos e mudanças nas suas obras aparecem aqui na hora.")));
}
