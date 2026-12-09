import { sb, q, rpc, moeda, data, dataHora, hoje, enviarImagem } from "../../sb.js";
import { h, limpar, secao, tabela, modal, formulario, aviso, botao, confirmar, selo } from "../../ui.js";
import { irPara } from "../../app.js";

const DIAS = ["Domingo", "Segunda", "Terça", "Quarta", "Quinta", "Sexta", "Sábado"];
const MODULOS = [["todos", "Tudo"], ["cronograma", "Cronograma"], ["diario", "Diário e fotos"], ["almoxarifado", "Almoxarifado"],
                 ["compras", "Compras"], ["ferramentas", "Ferramentas e tomadas"], ["financeiro", "Financeiro"]];

export async function render(ctx, el) {
  const o = ctx.obra;
  const fin = o.status === "finalizada";
  const [liberacoes, horarios, tarifas, plugs] = await Promise.all([
    q(sb.from("liberacoes_edicao").select("*").eq("obra_id", o.id).order("criado_em", { ascending: false })),
    q(sb.from("horarios_obra").select("*").eq("obra_id", o.id)),
    q(sb.from("tarifas").select("*").eq("obra_id", o.id).order("vigencia_inicio", { ascending: false })),
    q(sb.from("plugs").select("*").eq("obra_id", o.id).order("nome")),
  ]);
  const recarregar = () => ctx.recarregar();
  const podeCfg = ctx.pode("ferramentas");
  const nome = (id) => id ? ctx.membros.find((m) => m.usuario_id === id)?.usuarios.nome_exibicao : "Todos";

  limpar(el,
    secao("Foto de capa",
      h("div", { class: "obra-heroi", style: { gridTemplateColumns: "1fr", marginBottom: ".6rem" } },
        h("div", { class: "capa", style: ctx.capaUrl ? { backgroundImage: `url("${ctx.capaUrl}")`, minHeight: "180px" } : { minHeight: "120px" } },
          ctx.capaUrl ? null : h("span", null, "Sem foto"))),
      fin ? null : h("label", { class: "botao-foto" },
        h("input", { type: "file", accept: "image/*", onchange: async (ev) => {
          const arq = ev.target.files[0]; if (!arq) return;
          try {
            aviso("Enviando foto…", "info");
            const caminho = await enviarImagem("fotos", `${o.id}/capa`, arq);
            await q(sb.from("obras").update({ foto_capa: caminho }).eq("id", o.id));
            aviso("Foto de capa atualizada."); recarregar();
          } catch (e) { aviso(e.message, "erro"); }
        } }),
        "Escolher foto da obra", h("small", null, "Aparece no painel, na lista de obras e no menu"))),

    secao("Dados da obra", fin ? h("dl", { class: "dados" },
        h("dt", null, "Orçamento"), h("dd", null, moeda(o.orcamento_total)),
        h("dt", null, "Período"), h("dd", null, `${data(o.data_inicio)} a ${data(o.data_fim)}`),
        h("dt", null, "Finalizada em"), h("dd", null, dataHora(o.finalizada_em)))
      : formulario([
        { nome: "nome", rotulo: "Nome", obrigatorio: true, valor: o.nome },
        { nome: "status", rotulo: "Situação", tipo: "select", valor: o.status,
          opcoes: [["planejamento", "Planejamento"], ["em_andamento", "Em andamento"]] },
        { nome: "endereco", rotulo: "Endereço", valor: o.endereco },
        { nome: "cidade", rotulo: "Cidade / UF", valor: o.cidade },
        { nome: "proprietario", rotulo: "Proprietário / cliente", valor: o.proprietario },
        { nome: "telefone", rotulo: "Telefone", tipo: "tel", valor: o.telefone },
        { nome: "area_m2", rotulo: "Área construída (m²)", tipo: "number", passo: "0.01", min: 0, valor: o.area_m2 },
        { nome: "data_inicio", rotulo: "Início", tipo: "date", valor: o.data_inicio },
        { nome: "data_fim", rotulo: "Término previsto", tipo: "date", valor: o.data_fim },
        { nome: "orc_mao_obra", rotulo: "Orçamento mão de obra (R$)", tipo: "number", passo: "0.01", min: 0, valor: o.orc_mao_obra },
        { nome: "orc_material", rotulo: "Orçamento material (R$)", tipo: "number", passo: "0.01", min: 0, valor: o.orc_material },
        { nome: "orc_equipamentos", rotulo: "Orçamento equipamentos e energia (R$)", tipo: "number", passo: "0.01", min: 0, valor: o.orc_equipamentos },
        { nome: "orc_outros", rotulo: "Orçamento outros (R$)", tipo: "number", passo: "0.01", min: 0, valor: o.orc_outros },
      ], async (v) => {
        for (const k of ["orc_mao_obra", "orc_material", "orc_equipamentos", "orc_outros"]) v[k] = v[k] || 0;
        await q(sb.from("obras").update(v).eq("id", o.id));
        aviso("Obra atualizada."); recarregar();
      })),

    secao(fin ? "Obra finalizada" : "Finalizar obra",
      fin ? [
        h("p", null, "A obra está somente leitura. Você pode liberar edição temporária de partes específicas ou reabrir a obra inteira."),
        h("div", { class: "acoes esquerda" },
          botao("Liberar edição temporária", () => liberar(ctx, recarregar)),
          botao("Reabrir obra", async () => {
            if (!(await confirmar("Reabrir a obra? Ela volta para Em andamento e todos os profissionais ativos podem editar de novo."))) return;
            await rpc("reabrir_obra", { p_obra: o.id }); aviso("Obra reaberta."); recarregar();
          }, "sec")),
      ] : [
        h("p", null, "Ao finalizar, ninguém altera mais nada (nem você) até liberar edição ou reabrir. Ferramentas emprestadas precisam ser devolvidas antes."),
        botao("Finalizar obra", () => finalizar(ctx, recarregar), "perigo"),
      ],
      o.status === "planejamento" ? botao("Excluir obra (só em planejamento)", async () => {
        if (!(await confirmar(`Excluir "${o.nome}" e tudo dela? Não dá para desfazer.`, { perigo: true, ok: "Excluir" }))) return;
        await q(sb.from("obras").delete().eq("id", o.id)); aviso("Obra excluída."); irPara("#/inicio");
      }, "perigo peq") : null),

    liberacoes.length ? secao("Liberações de edição", tabela([
      { t: "Para", v: (l) => nome(l.usuario_id) },
      { t: "Módulos", v: (l) => l.modulos.map((m) => MODULOS.find((x) => x[0] === m)?.[1] || m).join(", ") },
      { t: "Motivo", v: (l) => l.motivo },
      { t: "Até", v: (l) => dataHora(l.fim) },
      { t: "Situação", v: (l) => l.revogada_em ? selo("Revogada", "cinza") : new Date(l.fim) < new Date() ? selo("Vencida", "cinza") : selo("Vigente", "verde") },
      { t: "", v: (l) => !l.revogada_em && new Date(l.fim) > new Date()
          ? botao("Revogar", async () => { await rpc("revogar_liberacao", { p_id: l.id }); recarregar(); }, "sec peq") : null },
    ], liberacoes)) : null,

    secao("Horário da obra",
      h("p", { class: "dica" }, "Fora deste horário as tomadas das ferramentas são desligadas automaticamente e profissionais não conseguem ligá-las."),
      formulario(DIAS.flatMap((d, i) => {
        const x = horarios.find((hh) => hh.dia_semana === i);
        return [
          { nome: `i${i}`, rotulo: `${d} — início`, tipo: "time", valor: x?.inicio?.slice(0, 5) },
          { nome: `f${i}`, rotulo: `${d} — fim`, tipo: "time", valor: x?.fim?.slice(0, 5) },
        ];
      }), async (v) => {
        const linhas = [];
        for (let i = 0; i < 7; i++) {
          if (v[`i${i}`] && v[`f${i}`]) {
            if (v[`f${i}`] <= v[`i${i}`]) throw new Error(`${DIAS[i]}: o fim precisa ser depois do início.`);
            linhas.push({ obra_id: o.id, dia_semana: i, inicio: v[`i${i}`], fim: v[`f${i}`] });
          }
        }
        await q(sb.from("horarios_obra").delete().eq("obra_id", o.id));
        if (linhas.length) await q(sb.from("horarios_obra").insert(linhas));
        aviso("Horário salvo. Deixe em branco os dias sem obra.");
      }, { botao: "Salvar horário", classe: "duas-colunas" + (podeCfg ? "" : " bloqueado") })),

    secao("Tarifa de energia",
      tabela([
        { t: "Distribuidora", v: (t) => t.distribuidora },
        { t: "R$/kWh", v: (t) => Number(t.valor_kwh).toLocaleString("pt-BR", { minimumFractionDigits: 4 }) },
        { t: "Vigência", v: (t) => `${data(t.vigencia_inicio)} a ${t.vigencia_fim ? data(t.vigencia_fim) : "hoje"}` },
      ], tarifas, { vazio: "Sem tarifa: o custo da energia aparecerá como R$ 0." }),
      h("p", { class: "dica" }, "Use o valor final da conta (com impostos e bandeira) dividido pelos kWh."),
      formulario([
        { nome: "distribuidora", rotulo: "Distribuidora", tipo: "select", opcoes: [["Light", "Light"], ["Enel RJ", "Enel RJ"], ["Outra", "Outra"]] },
        { nome: "valor_kwh", rotulo: "R$ por kWh", tipo: "number", passo: "0.00001", min: 0.00001, obrigatorio: true },
        { nome: "vigencia_inicio", rotulo: "Vale a partir de", tipo: "date", obrigatorio: true, valor: hoje() },
      ], async (v) => {
        const atual = tarifas.find((t) => !t.vigencia_fim);
        if (atual) {
          const fim = new Date(new Date(v.vigencia_inicio + "T12:00:00") - 864e5).toISOString().slice(0, 10);
          await q(sb.from("tarifas").update({ vigencia_fim: fim }).eq("id", atual.id));
        }
        await q(sb.from("tarifas").insert({ ...v, obra_id: o.id }));
        aviso("Tarifa cadastrada."); recarregar();
      }, { botao: "Adicionar tarifa", classe: podeCfg ? "" : "bloqueado" })),

    ctx.gestor ? secao("Histórico de movimentações do estoque",
      h("p", { class: "dica" }, "Limpa a lista de movimentações do Almoxarifado desta obra. O saldo do estoque e os custos no financeiro continuam certos; a limpeza fica registrada na auditoria."),
      h("div", { class: "acoes-linha" },
        botao("Limpar mais de 30 dias", () => limparMov(o, 30), "sec"),
        botao("Limpar mais de 90 dias", () => limparMov(o, 90), "sec"),
        botao("Limpar tudo", () => limparMov(o, null), "perigo"))) : null,
    secao("Tomadas inteligentes",
      h("p", { class: "dica" }, "O Device ID fica no app Smart Life/Avant Neo (Dispositivo > ✎ > Informações) ou na Tuya IoT Platform. Ferramentas acima de 1000 W: só tomadas de 16A ou 20A."),
      h("p", { class: "dica" }, "Para configurar a tomada de uma ferramenta específica, com passo a passo e teste: abra ", h("a", { href: `#/obra/${o.id}/ferramentas` }, "Ferramentas"), " e toque em “Configurar tomada” na ferramenta."),
      tabela([
        { t: "Nome", v: (p) => p.nome },
        { t: "Device ID", v: (p) => p.device_id },
        { t: "Amperagem", v: (p) => `${p.amperagem}A` },
        { t: "", v: (p) => !podeCfg ? null : botao("Remover", async () => {
            if (!(await confirmar(`Remover a tomada ${p.nome}? O histórico de energia dela será apagado.`, { perigo: true, ok: "Remover" }))) return;
            await q(sb.from("plugs").delete().eq("id", p.id)); recarregar();
          }, "sec peq") },
      ], plugs, { vazio: "Nenhuma tomada cadastrada." }),
      formulario([
        { nome: "nome", rotulo: "Nome", obrigatorio: true, placeholder: "Tomada martelete" },
        { nome: "device_id", rotulo: "Device ID", obrigatorio: true },
        { nome: "amperagem", rotulo: "Amperagem", tipo: "select", valor: "16", opcoes: [["10", "10A (carregadores, iluminação)"], ["16", "16A"], ["20", "20A"]] },
      ], async (v) => {
        await q(sb.from("plugs").insert({ ...v, amperagem: Number(v.amperagem), obra_id: o.id, plataforma: "tuya" }));
        aviso("Tomada cadastrada. A primeira leitura chega em até 15 minutos."); recarregar();
      }, { botao: "Adicionar tomada", classe: podeCfg ? "" : "bloqueado" })));
}

async function finalizar(ctx, recarregar) {
  if (!(await confirmar("Finalizar a obra? Tudo fica somente leitura.", { perigo: true, ok: "Finalizar" }))) return;
  let r = await rpc("finalizar_obra", { p_obra: ctx.obra.id, p_forcar: false });
  if (!r.finalizada) {
    const ok = await confirmar(`Existem ${r.requisicoes_abertas} requisição(ões) de compra em aberto e ${r.retiradas_pendentes} pedido(s) de retirada pendente(s). Eles serão cancelados. Finalizar mesmo assim?`,
      { perigo: true, ok: "Cancelar pendências e finalizar" });
    if (!ok) return;
    r = await rpc("finalizar_obra", { p_obra: ctx.obra.id, p_forcar: true });
  }
  aviso("Obra finalizada."); recarregar();
}

function liberar(ctx, recarregar) {
  const amanha = new Date(Date.now() + 2 * 864e5);
  const padrao = new Date(amanha.getTime() - amanha.getTimezoneOffset() * 6e4).toISOString().slice(0, 16);
  modal("Liberar edição temporária", (fechar) => formulario([
    { nome: "usuario", rotulo: "Para quem", tipo: "select",
      opcoes: [["", "Todos (inclusive você)"], ...ctx.membros.map((m) => [m.usuario_id, m.usuarios.nome_exibicao])] },
    { nome: "modulos", rotulo: "O que pode editar", tipo: "checks", opcoes: MODULOS, valor: ["diario"] },
    { nome: "motivo", rotulo: "Motivo", obrigatorio: true, placeholder: "Enviar fotos finais da marcenaria" },
    { nome: "fim", rotulo: "Liberado até", tipo: "datetime-local", obrigatorio: true, valor: padrao, dica: "Máximo de 30 dias." },
  ], async (v) => {
    if (!v.modulos.length) throw new Error("Escolha pelo menos um módulo.");
    await rpc("liberar_edicao", { p_obra: ctx.obra.id, p_usuario: v.usuario || null, p_modulos: v.modulos,
      p_motivo: v.motivo, p_fim: new Date(v.fim).toISOString() });
    fechar(); aviso("Edição liberada."); recarregar();
  }, { botao: "Liberar" }));
}

async function limparMov(o, dias) {
  const ate = dias ? new Date(Date.now() - dias * 86400000).toISOString() : null;
  if (!(await confirmar(dias ? `Limpar as movimentações com mais de ${dias} dias de "${o.nome}"?` : `Limpar TODO o histórico de movimentações de "${o.nome}"? O saldo do estoque não muda.`, { perigo: true, ok: "Limpar" }))) return;
  const n = await rpc("limpar_movimentacoes", { p_obra: o.id, p_ate: ate });
  aviso(n ? `${n} movimentação(ões) tirada(s) do histórico.` : "Nada para limpar nesse período.");
}
