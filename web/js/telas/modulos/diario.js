import { sb, q, rpc, data, hoje } from "../../sb.js";
import { h, limpar, secao, modal, formulario, aviso, botao, confirmar, selo } from "../../ui.js";
import { icone } from "../../icones.js";
import { IMPEDIMENTOS, nomeImp } from "../../constantes.js";

const CLIMA = [["", "—"], ["Sol", "Sol"], ["Nublado", "Nublado"], ["Chuva", "Chuva"], ["Chuva forte (parado)", "Chuva forte (parado)"]];

export async function render(ctx, el, filtroEtapa = "") {
  const obra = ctx.obra.id;
  const [registros, fotos, apont] = await Promise.all([
    q(sb.from("diario").select("*, usuarios(nome_exibicao)").eq("obra_id", obra).order("data", { ascending: false }).order("criado_em", { ascending: false }).limit(60)),
    q(sb.from("apontamentos").select("*, usuarios(nome_exibicao), tarefas(titulo, etapa_id)").eq("obra_id", obra).not("diario_id", "is", null).order("criado_em", { ascending: false }).limit(300)),
    (() => { let c = sb.from("fotos").select("*").eq("obra_id", obra).order("tirada_em", { ascending: false }).limit(200);
             if (filtroEtapa) c = c.eq("etapa_id", filtroEtapa); return q(c); })(),
  ]);
  const urls = await urlsAssinadas(fotos.map((f) => f.caminho));
  const recarregar = () => render(ctx, el, filtroEtapa);
  const pode = ctx.pode("diario");

  const filtro = h("select", { onchange: (e) => render(ctx, el, e.target.value) },
    [["", "Todas as etapas"], ...ctx.opcoesEtapas()].map(([v, t]) => h("option", { value: v, selected: v === filtroEtapa }, t)));

  const miniatura = (f) => h("figure", { class: "foto" },
    h("a", { href: urls[f.caminho], target: "_blank", rel: "noopener" }, h("img", { src: urls[f.caminho], alt: f.legenda || "Foto da obra", loading: "lazy" })),
    h("figcaption", null, `${data(f.tirada_em)} · ${ctx.nomeEtapa(f.etapa_id)}`, f.legenda ? h("br") : null, f.legenda || ""),
    (f.autor_id === ctx.eu.id || ctx.gestor) && pode ? botao("Apagar", async () => {
      if (!(await confirmar("Apagar esta foto?", { perigo: true, ok: "Apagar" }))) return;
      await sb.storage.from("fotos").remove([f.caminho]);
      await q(sb.from("fotos").delete().eq("id", f.id));
      recarregar();
    }, "sec peq") : null);

  if (pode) ctx.fab({ texto: "Registro do dia", icone: "diario", fn: () => novoRegistro(ctx, recarregar) });
  limpar(el,
    pode ? h("div", { class: "barra-acoes" },
      botao("+ Registro do dia", () => novoRegistro(ctx, recarregar)),
      botao("Enviar fotos", () => enviarFotos(ctx, null, recarregar), "sec")) : null,
    secao("Fotos por etapa",
      h("p", { class: "dica" }, "Fotografe os conduítes e a passagem do fio neutro antes do reboco."),
      filtro,
      fotos.length ? h("div", { class: "galeria" }, fotos.map(miniatura)) : h("p", { class: "vazio" }, "Nenhuma foto.")),
    secao("Diário de obra", registros.length ? registros.map((r) => h("article", { class: "diario" + (r.situacao !== "normal" ? " com-impedimento" : "") },
      h("div", { class: "linha" }, h("strong", null, data(r.data)), h("small", null, `${r.clima || ""} · ${r.usuarios?.nome_exibicao}`)),
      r.situacao !== "normal" || r.impedimento ? h("div", { class: "acoes-linha" },
        r.situacao === "parada" ? selo("Obra parada", "vermelho") : r.situacao === "remanejada" ? selo("Equipe remanejada", "amarelo") : null,
        r.impedimento ? selo(nomeImp(r.impedimento), "vermelho") : null,
        r.etapa_parada ? h("small", null, ` Parou: ${ctx.nomeEtapa(r.etapa_parada)}`) : null,
        r.remanejado_para ? h("small", null, ` → foi para: ${ctx.nomeEtapa(r.remanejado_para)}`) : null) : null,
      r.equipe ? h("p", null, h("small", null, "Equipe: "), r.equipe) : null,
      h("p", null, r.texto),
      apont.some((a) => a.diario_id === r.id) ? h("ul", { class: "linha-tempo" }, apont.filter((a) => a.diario_id === r.id).map((a) =>
        h("li", null, h("strong", null, a.usuarios?.nome_exibicao), a.situacao === "concluida" ? " concluiu " : ` deixou em ${a.percentual}% `,
          h("em", null, a.tarefas?.titulo), h("small", null, ` · ${ctx.nomeEtapa(a.tarefas?.etapa_id)}`)))) : null,
      r.ocorrencias ? h("p", { class: "alerta" }, "Ocorrências: ", r.ocorrencias) : null,
      h("div", { class: "galeria peq" }, fotos.filter((f) => f.diario_id === r.id).map(miniatura)),
      pode && (r.autor_id === ctx.eu.id || ctx.gestor) ? botao("+ Fotos neste dia", () => enviarFotos(ctx, r, recarregar), "sec peq") : null,
    )) : h("p", { class: "vazio" }, "Nenhum registro ainda.")));
}

async function urlsAssinadas(caminhos) {
  if (!caminhos.length) return {};
  const { data: lista } = await sb.storage.from("fotos").createSignedUrls(caminhos, 3600);
  return Object.fromEntries((lista || []).map((x) => [x.path, x.signedUrl]));
}

async function novoRegistro(ctx, recarregar) {
  const tarefas = await q(sb.from("tarefas").select("*").eq("obra_id", ctx.obra.id).neq("status", "concluida").order("criado_em"));
  const minhas = ctx.perms.especialidades || [];
  const espDe = (t) => { const e = ctx.etapas.find((x) => x.id === t.etapa_id); const p = e && ctx.etapas.find((x) => x.id === e.parent_id); return t.especialidade || e?.especialidade || p?.especialidade || null; };
  const possiveis = tarefas.filter((t) => ctx.gestor || t.responsavel_id === ctx.eu.id || !espDe(t) || minhas.includes(espDe(t)));
  const escolhas = possiveis.map((t) => ({ t, sel: h("select", null, [["", "Não trabalhei"], ["100", "Terminei"], ["25", "Fiz até 25%"], ["50", "Fiz até 50%"], ["75", "Fiz até 75%"], ["90", "Fiz até 90%"]]
    .map(([v, x]) => h("option", { value: v }, x))) }));

  modal("Registro do dia", (fechar) => {
    const form = formulario([
      { nome: "data", rotulo: "Data", tipo: "date", obrigatorio: true, valor: hoje() },
      { nome: "clima", rotulo: "Clima", tipo: "select", opcoes: CLIMA },
      { nome: "situacao", rotulo: "Como foi o dia", tipo: "select", valor: "normal",
        opcoes: [["normal", "Trabalho normal"], ["parada", "Obra parada"], ["remanejada", "Parou uma etapa e fomos para outra"]] },
      { nome: "impedimento", rotulo: "Motivo (se teve problema)", tipo: "select", opcoes: [["", "Nenhum"], ...IMPEDIMENTOS] },
      { nome: "etapa_parada", rotulo: "Etapa que parou", tipo: "select", opcoes: [["", "—"], ...ctx.opcoesEtapas()] },
      { nome: "remanejado_para", rotulo: "Foi trabalhar em", tipo: "select", opcoes: [["", "—"], ...ctx.opcoesEtapas()], dica: "Para não parar a obra; depois volta para a etapa que parou." },
      { nome: "equipe", rotulo: "Equipe presente", placeholder: "João (pedreiro), Carlos (servente)…" },
      { nome: "texto", rotulo: "Resumo do dia", tipo: "textarea", obrigatorio: true, linhas: 3 },
      { nome: "ocorrencias", rotulo: "Detalhes do problema", tipo: "textarea", linhas: 2, placeholder: "Ex.: faltou cimento, chegou só às 14h" },
      { nome: "etapa_id", rotulo: "Etapa das fotos", tipo: "select", opcoes: [["", "—"], ...ctx.opcoesEtapas()] },
      { nome: "arquivos", rotulo: "Fotos", tipo: "arquivo", aceita: "image/*", multiplo: true },
    ], async (v) => {
      const { arquivos, etapa_id, ...dados } = v;
      for (const k of ["impedimento", "etapa_parada", "remanejado_para"]) if (!dados[k]) dados[k] = null;
      if (dados.situacao !== "normal" && !dados.impedimento) throw new Error("Informe o motivo da obra parar ou mudar de etapa.");
      const reg = await q(sb.from("diario").insert({ ...dados, obra_id: ctx.obra.id, autor_id: ctx.eu.id }).select().single());
      let n = 0;
      for (const x of escolhas) {
        if (!x.sel.value) continue;
        await rpc("apontar", { p_tarefa: x.t.id, p_percentual: Number(x.sel.value) === 100 ? 100 : Math.min(95, Math.max(Number(x.sel.value), x.t.percentual)), p_data: dados.data, p_diario: reg.id });
        n++;
      }
      await subir(ctx, arquivos, { etapa_id, diario_id: reg.id, tirada_em: dados.data });
      fechar(); aviso(n ? `Registro salvo com ${n} tarefa(s) atualizada(s).` : "Registro salvo."); recarregar();
    });
    if (escolhas.length) {
      form.insertBefore(h("fieldset", null, h("legend", null, "Tarefas que você trabalhou hoje"),
        h("p", { class: "dica", style: { marginTop: 0 } }, "Marque o quanto ficou pronto. A barra da tarefa e da etapa sobe sozinha."),
        h("div", { class: "lista-apont" }, escolhas.map((x) => h("div", { class: "linha" },
          h("span", null, h("strong", null, x.t.titulo), h("br"), h("small", null, `${ctx.nomeEtapa(x.t.etapa_id)} · está em ${x.t.percentual}%`)), x.sel)))),
        form.querySelector(".campo:has([name=etapa_id])"));
    }
    return form;
  }, { largo: true });
}

function enviarFotos(ctx, registro, recarregar) {
  modal("Enviar fotos", (fechar) => formulario([
    { nome: "arquivos", rotulo: "Fotos", tipo: "arquivo", aceita: "image/*", multiplo: true, obrigatorio: true },
    { nome: "etapa_id", rotulo: "Etapa", tipo: "select", opcoes: [["", "—"], ...ctx.opcoesEtapas()] },
    { nome: "legenda", rotulo: "Legenda", placeholder: "Conduítes da cozinha antes do reboco" },
    { nome: "tirada_em", rotulo: "Data", tipo: "date", valor: registro?.data || hoje() },
  ], async (v) => {
    const n = await subir(ctx, v.arquivos, { etapa_id: v.etapa_id, legenda: v.legenda, tirada_em: v.tirada_em, diario_id: registro?.id || null });
    fechar(); aviso(`${n} foto(s) enviada(s).`); recarregar();
  }, { botao: "Enviar" }));
}

async function subir(ctx, arquivos, meta) {
  let n = 0;
  for (const arq of arquivos || []) {
    if (arq.size > 10 * 1024 * 1024) { aviso(`${arq.name} passa de 10 MB e foi ignorada.`, "erro"); continue; }
    const img = await reduzir(arq);
    const ext = img.type === "image/jpeg" ? "jpg" : (arq.name.split(".").pop() || "jpg").toLowerCase();
    const caminho = `${ctx.obra.id}/${(meta.tirada_em || hoje()).slice(0, 7)}/${crypto.randomUUID()}.${ext}`;
    const up = await sb.storage.from("fotos").upload(caminho, img, { contentType: img.type });
    if (up.error) throw new Error(up.error.message);
    await q(sb.from("fotos").insert({ obra_id: ctx.obra.id, autor_id: ctx.eu.id, caminho,
      etapa_id: meta.etapa_id || null, diario_id: meta.diario_id || null, legenda: meta.legenda || null,
      tirada_em: meta.tirada_em || hoje() }));
    n++;
  }
  return n;
}

/** Reduz fotos grandes do celular para no máximo 1920 px (economiza espaço e dados) */
async function reduzir(arq) {
  if (!/^image\/(jpeg|png|webp)$/.test(arq.type)) return arq;
  try {
    const bmp = await createImageBitmap(arq);
    const esc = Math.min(1, 1920 / Math.max(bmp.width, bmp.height));
    if (esc === 1 && arq.size < 1.5e6) return arq;
    const c = document.createElement("canvas");
    c.width = Math.round(bmp.width * esc); c.height = Math.round(bmp.height * esc);
    c.getContext("2d").drawImage(bmp, 0, 0, c.width, c.height);
    return await new Promise((r) => c.toBlob((b) => r(b || arq), "image/jpeg", 0.82));
  } catch { return arq; }
}
