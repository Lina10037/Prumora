import { sb, q, rpc, data, hoje } from "../../sb.js";
import { h, limpar, secao, modal, formulario, aviso, botao, confirmar, selo, iniciais } from "../../ui.js";
import { icone } from "../../icones.js";
import { IMPEDIMENTOS, nomeImp, MOTIVOS_FALTA, nomeMotivoFalta, SITUACAO_PRESENCA, CLIMAS, nomeEsp } from "../../constantes.js";

const SIT = { presente: ["Veio", "verde"], faltou: ["Faltou", "vermelho"], folga: ["Não era dia", "cinza"] };

export async function render(ctx, el, filtroEtapa = "") {
  const obra = ctx.obra.id;
  const [registros, apont, fotos, presencas] = await Promise.all([
    q(sb.from("diario").select("*, usuarios(nome_exibicao)").eq("obra_id", obra).order("data", { ascending: false }).order("criado_em", { ascending: false }).limit(60)),
    q(sb.from("apontamentos").select("*, usuarios(nome_exibicao), tarefas(titulo, etapa_id)").eq("obra_id", obra).not("diario_id", "is", null).order("criado_em", { ascending: false }).limit(300)),
    (() => { let c = sb.from("fotos").select("*").eq("obra_id", obra).order("tirada_em", { ascending: false }).limit(200);
             if (filtroEtapa) c = c.eq("etapa_id", filtroEtapa); return q(c); })(),
    q(sb.from("diario_presencas").select("*, usuarios(nome_exibicao)").eq("obra_id", obra)),
  ]);
  const urls = await urlsAssinadas(fotos.map((f) => f.caminho));
  const recarregar = () => render(ctx, el, filtroEtapa);
  const pode = ctx.pode("diario");
  const podeFotos = ctx.obra.status !== "finalizada" || pode;
  const hojeJa = registros.find((r) => r.data === hoje());
  const presDe = (id) => presencas.filter((p) => p.diario_id === id);

  const filtro = h("select", { onchange: (e) => render(ctx, el, e.target.value) },
    [["", "Todas as etapas"], ...ctx.opcoesEtapas()].map(([v, t]) => h("option", { value: v, selected: v === filtroEtapa }, t)));

  const miniatura = (f) => h("figure", { class: "foto" },
    h("a", { href: urls[f.caminho], target: "_blank", rel: "noopener" }, h("img", { src: urls[f.caminho], alt: f.legenda || "Foto da obra", loading: "lazy" })),
    h("figcaption", null, `${data(f.tirada_em)} · ${ctx.nomeEtapa(f.etapa_id)}`, f.legenda ? h("br") : null, f.legenda || ""),
    (f.autor_id === ctx.eu.id || ctx.gestor) && podeFotos ? botao("Apagar", async () => {
      if (!(await confirmar("Apagar esta foto?", { perigo: true, ok: "Apagar" }))) return;
      await sb.storage.from("fotos").remove([f.caminho]);
      await q(sb.from("fotos").delete().eq("id", f.id));
      recarregar();
    }, "sec peq") : null);

  const abrir = (reg = null) => registroDoDia(ctx, recarregar, reg, reg ? presDe(reg.id) : null);
  if (pode) ctx.fab({ texto: hojeJa ? "Diário de hoje" : "Presença de hoje", icone: "diario", fn: () => abrir(hojeJa || null) });
  const quem = ctx.perms.responsavel_nome;
  limpar(el,
    h("div", { class: "aviso-compra" }, icone("equipe"),
      h("span", null, quem ? ["Quem preenche o diário é o responsável da obra: ", h("strong", null, quem), "."]
        : ctx.gestor ? ["Ainda não tem responsável da obra. Escolha um em ", h("a", { href: `#/obra/${obra}/equipe` }, "Equipe"), " (até lá, você preenche)."]
        : "O gestor ainda não escolheu o responsável da obra.")),
    pode ? h("div", { class: "barra-acoes" },
      botao(hojeJa ? "Editar o dia de hoje" : "Marcar presença de hoje", () => abrir(hojeJa || null), "ouro"),
      botao("Outro dia", () => abrir(null), "sec"),
      podeFotos ? botao("Enviar fotos", () => enviarFotos(ctx, null, recarregar), "sec") : null)
      : podeFotos ? h("div", { class: "barra-acoes" }, botao("Enviar fotos", () => enviarFotos(ctx, null, recarregar), "sec")) : null,
    secao("Diário de obra", registros.length ? registros.map((r) => {
      const ps = presDe(r.id);
      return h("article", { class: "diario" + (r.situacao !== "normal" ? " com-impedimento" : "") },
        h("div", { class: "linha" }, h("strong", null, data(r.data)), h("small", null, `${r.clima || ""} · ${r.usuarios?.nome_exibicao}`)),
        r.situacao !== "normal" || r.impedimento ? h("div", { class: "acoes-linha" },
          r.situacao === "parada" ? selo("Obra parada", "vermelho") : r.situacao === "remanejada" ? selo("Equipe remanejada", "amarelo") : null,
          r.impedimento ? selo(nomeImp(r.impedimento), "vermelho") : null,
          r.etapa_parada ? h("small", null, ` Parou: ${ctx.nomeEtapa(r.etapa_parada)}`) : null,
          r.remanejado_para ? h("small", null, ` → foi para: ${ctx.nomeEtapa(r.remanejado_para)}`) : null) : null,
        ps.length ? h("div", { class: "presenca-resumo" }, ps.map((p) => selo(
          `${p.usuarios?.nome_exibicao}${p.situacao === "faltou" ? ` · faltou (${nomeMotivoFalta(p.motivo)})` : p.situacao === "folga" ? " · não era dia" : ""}`, SIT[p.situacao][1])))
          : r.equipe ? h("p", null, h("small", null, "Equipe: "), r.equipe) : null,
        r.texto ? h("p", null, r.texto) : null,
        apont.some((a) => a.diario_id === r.id) ? h("ul", { class: "linha-tempo" }, apont.filter((a) => a.diario_id === r.id).map((a) =>
          h("li", null, h("strong", null, a.usuarios?.nome_exibicao), a.situacao === "concluida" ? " concluiu " : ` deixou em ${a.percentual}% `,
            h("em", null, a.tarefas?.titulo), h("small", null, ` · ${ctx.nomeEtapa(a.tarefas?.etapa_id)}`)))) : null,
        r.ocorrencias ? h("p", { class: "alerta" }, "Ocorrências: ", r.ocorrencias) : null,
        h("div", { class: "galeria peq" }, fotos.filter((f) => f.diario_id === r.id).map(miniatura)),
        h("div", { class: "acoes-linha" },
          pode || ctx.gestor ? botao("Editar", () => abrir(r), "sec peq") : null,
          podeFotos && (pode || r.autor_id === ctx.eu.id || ctx.gestor) ? botao("+ Fotos neste dia", () => enviarFotos(ctx, r, recarregar), "sec peq") : null));
    }) : h("p", { class: "vazio" }, "Nenhum registro ainda.")),
    secao("Fotos por etapa",
      h("p", { class: "dica" }, "Fotografe os conduítes e a passagem do fio neutro antes do reboco."),
      filtro,
      fotos.length ? h("div", { class: "galeria" }, fotos.map(miniatura)) : h("p", { class: "vazio" }, "Nenhuma foto.")));
}

async function urlsAssinadas(caminhos) {
  if (!caminhos.length) return {};
  const { data: lista } = await sb.storage.from("fotos").createSignedUrls(caminhos, 3600);
  return Object.fromEntries((lista || []).map((x) => [x.path, x.signedUrl]));
}

/** Registro do dia: toque em quem veio / faltou; o resto é opcional */
async function registroDoDia(ctx, recarregar, reg, presAntes) {
  const tarefas = await q(sb.from("tarefas").select("*").eq("obra_id", ctx.obra.id).neq("status", "concluida").order("criado_em"));
  const equipe = ctx.profissionais;
  if (!equipe.length) throw new Error("Ninguém na equipe ainda. Convide ou adicione os funcionários em Equipe.");
  const estado = new Map(equipe.map((m) => {
    const p = presAntes?.find((x) => x.usuario_id === m.usuario_id);
    return [m.usuario_id, { situacao: p?.situacao || "presente", motivo: p?.motivo || "", observacao: p?.observacao || "" }];
  }));

  const linhaPessoa = (m) => {
    const st = estado.get(m.usuario_id);
    const motivo = h("select", { "aria-label": "Motivo da falta" }, [["", "Motivo da falta…"], ...MOTIVOS_FALTA].map(([v, t]) => h("option", { value: v, selected: v === st.motivo }, t)));
    const obs = h("input", { placeholder: "Detalhe (opcional)", value: st.observacao });
    const caixaMotivo = h("div", { class: "presenca-motivo", hidden: st.situacao !== "faltou" }, motivo, obs);
    motivo.addEventListener("change", () => { st.motivo = motivo.value; });
    obs.addEventListener("input", () => { st.observacao = obs.value; });
    const opcoes = h("div", { class: "presenca-opcoes" }, SITUACAO_PRESENCA.map(([k, t]) =>
      h("button", { type: "button", class: `${k}${st.situacao === k ? " ativa" : ""}`, onclick: (e) => {
        st.situacao = k; opcoes.querySelectorAll("button").forEach((b) => b.classList.toggle("ativa", b === e.currentTarget));
        caixaMotivo.hidden = k !== "faltou"; if (k === "faltou") motivo.focus();
      } }, t)));
    return h("div", { class: "presenca-linha" },
      h("span", { class: "avatar" }, iniciais(m.usuarios.nome_exibicao)),
      h("span", { class: "pl-nome" }, h("strong", null, m.usuarios.nome_exibicao), h("small", null, (m.especialidades || []).map(nomeEsp).join(", ") || m.funcao)),
      opcoes, caixaMotivo);
  };

  const minhas = ctx.perms.especialidades || [];
  const espDe = (t) => { const e = ctx.etapas.find((x) => x.id === t.etapa_id); const p = e && ctx.etapas.find((x) => x.id === e.parent_id); return t.especialidade || e?.especialidade || p?.especialidade || null; };
  const possiveis = tarefas.filter((t) => ctx.gestor || t.responsavel_id === ctx.eu.id || !espDe(t) || minhas.includes(espDe(t)));
  const escolhas = possiveis.map((t) => ({ t, sel: h("select", null, [["", "Não mexeu"], ["100", "Terminou"], ["25", "Até 25%"], ["50", "Até 50%"], ["75", "Até 75%"], ["90", "Até 90%"]]
    .map(([v, x]) => h("option", { value: v }, x))) }));

  let clima = reg?.clima || "";
  const chipsClima = h("div", { class: "chips-clima" }, CLIMAS.map(([k, t]) => h("button", { type: "button", class: "chip" + (clima === k ? " ativa" : ""),
    onclick: (e) => { clima = clima === k ? "" : k; chipsClima.querySelectorAll(".chip").forEach((c) => c.classList.toggle("ativa", c === e.currentTarget && clima === k)); } }, t)));
  const dia = h("input", { type: "date", value: reg?.data || hoje(), max: hoje(), required: true, disabled: !!reg });
  const situacao = h("select", null, [["normal", "Trabalho normal"], ["parada", "Obra parada"], ["remanejada", "Parou uma etapa e foram para outra"]]
    .map(([v, t]) => h("option", { value: v, selected: v === (reg?.situacao || "normal") }, t)));
  const impedimento = h("select", null, [["", "Motivo…"], ...IMPEDIMENTOS].map(([v, t]) => h("option", { value: v, selected: v === (reg?.impedimento || "") }, t)));
  const etapaParada = h("select", null, [["", "Etapa que parou…"], ...ctx.opcoesEtapas()].map(([v, t]) => h("option", { value: v, selected: v === (reg?.etapa_parada || "") }, t)));
  const remanejado = h("select", null, [["", "Foram trabalhar em…"], ...ctx.opcoesEtapas()].map(([v, t]) => h("option", { value: v, selected: v === (reg?.remanejado_para || "") }, t)));
  const caixaProblema = h("div", { class: "form" },
    h("div", { class: "campo" }, h("label", null, "Motivo"), impedimento),
    h("div", { class: "campo" }, h("label", null, "Etapa que parou"), etapaParada),
    h("div", { class: "campo" }, h("label", null, "Foram para (remanejamento)"), remanejado));
  const trocarSit = () => { caixaProblema.hidden = situacao.value === "normal"; remanejado.parentNode.hidden = situacao.value !== "remanejada"; };
  situacao.addEventListener("change", trocarSit);
  const texto = h("textarea", { rows: 2, placeholder: "Resumo do dia (opcional)" }, reg?.texto || "");
  const fotos = h("input", { type: "file", accept: "image/*", multiple: true });

  modal(reg ? `Diário de ${data(reg.data)}` : "Presença e registro do dia", (fechar) => {
    const btn = h("button", { type: "submit", class: "ouro" }, icone("check"), "Salvar o dia");
    const form = h("form", { class: "pilha", onsubmit: async (e) => {
      e.preventDefault();
      try {
        const lista = equipe.map((m) => ({ usuario_id: m.usuario_id, ...estado.get(m.usuario_id) }));
        const semMotivo = lista.find((x) => x.situacao === "faltou" && !x.motivo);
        if (semMotivo) throw new Error(`Escolha o motivo da falta de ${equipe.find((m) => m.usuario_id === semMotivo.usuario_id).usuarios.nome_exibicao}.`);
        if (situacao.value !== "normal" && !impedimento.value) throw new Error("Diga o motivo da obra parar ou mudar de etapa.");
        btn.disabled = true;
        const id = await rpc("salvar_diario", { p_obra: ctx.obra.id, p_data: dia.value, p_presencas: lista,
          p_clima: clima || null, p_texto: texto.value || null, p_situacao: situacao.value, p_impedimento: impedimento.value || null,
          p_etapa_parada: etapaParada.value || null, p_remanejado_para: situacao.value === "remanejada" ? remanejado.value || null : null });
        let n = 0;
        for (const x of escolhas) {
          if (!x.sel.value) continue;
          await rpc("apontar", { p_tarefa: x.t.id, p_percentual: Number(x.sel.value) === 100 ? 100 : Math.min(95, Math.max(Number(x.sel.value), x.t.percentual)), p_data: dia.value, p_diario: id });
          n++;
        }
        await subir(ctx, [...fotos.files], { diario_id: id, tirada_em: dia.value });
        const faltas = lista.filter((x) => x.situacao === "faltou").length;
        fechar(); aviso(`Dia salvo: ${lista.filter((x) => x.situacao === "presente").length} presente(s)${faltas ? `, ${faltas} falta(s)` : ""}${n ? `, ${n} tarefa(s) atualizada(s)` : ""}.`); recarregar();
      } catch (err) { aviso(err.message, "erro"); btn.disabled = false; }
    } },
      h("div", { class: "form" },
        h("div", { class: "campo" }, h("label", null, "Dia"), dia),
        h("div", { class: "campo" }, h("label", null, "Clima"), chipsClima)),
      h("h3", { style: { margin: ".2rem 0 0" } }, "Quem veio hoje?"),
      h("p", { class: "dica", style: { margin: 0 } }, "Todo mundo começa como “Veio”. Toque em “Faltou” e escolha o motivo de quem não veio."),
      h("div", { class: "presenca" }, equipe.map(linhaPessoa)),
      h("div", { class: "campo" }, h("label", null, "Como foi o dia"), situacao), caixaProblema,
      escolhas.length ? h("details", null, h("summary", null, `Andamento das tarefas (${escolhas.length}) — opcional`),
        h("div", { class: "lista-apont" }, escolhas.map((x) => h("div", { class: "linha" },
          h("span", null, h("strong", null, x.t.titulo), h("br"), h("small", null, `${ctx.nomeEtapa(x.t.etapa_id)} · está em ${x.t.percentual}%`)), x.sel)))) : null,
      h("div", { class: "campo" }, h("label", null, "Resumo"), texto),
      h("div", { class: "campo" }, h("label", null, "Fotos (opcional)"), fotos),
      h("div", { class: "acoes" }, btn));
    trocarSit();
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
