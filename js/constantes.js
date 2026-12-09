// Listas usadas em várias telas
export const ESPECIALIDADES = [
  ["pedreiro", "Pedreiro"], ["servente", "Servente"], ["eletricista", "Eletricista"], ["encanador", "Encanador"],
  ["gesseiro", "Gesseiro"], ["pintor", "Pintor"], ["azulejista", "Azulejista"], ["carpinteiro", "Carpinteiro"],
  ["armador", "Armador"], ["serralheiro", "Serralheiro"], ["vidraceiro", "Vidraceiro"], ["marceneiro", "Marceneiro"],
  ["impermeabilizador", "Impermeabilizador"], ["automacao", "Automação"], ["jardineiro", "Jardineiro"], ["outro", "Outro"],
];
export const nomeEsp = (k) => ESPECIALIDADES.find((e) => e[0] === k)?.[1] || (k ? k[0].toUpperCase() + k.slice(1) : "Qualquer");

export const FORMAS_PAGTO = [["diaria", "Diária"], ["semanal", "Semanal"], ["mensal", "Mensal (CLT)"], ["empreitada", "Só empreitada"]];

export const IMPEDIMENTOS = [
  ["chuva", "Chuva"], ["alagamento", "Alagamento"], ["falta_material", "Falta de material"], ["falta_energia", "Falta de energia"],
  ["falta_agua", "Falta de água"], ["falta_mao_obra", "Falta de mão de obra"], ["equipamento_quebrado", "Equipamento quebrado"],
  ["acesso_bloqueado", "Acesso bloqueado"], ["outro", "Outro motivo"],
];
export const nomeImp = (k) => IMPEDIMENTOS.find((e) => e[0] === k)?.[1] || k;

export const CATEGORIAS_DESPESA = [
  ["terceirizado", "Serviço terceirizado"], ["alimentacao", "Alimentação / refeição"], ["cacamba", "Caçamba de entulho"],
  ["aluguel_equipamento", "Aluguel de equipamento"], ["transporte", "Transporte / frete"], ["taxas", "Taxas e licenças"],
  ["indenizacao", "Indenização"], ["outros", "Outros gastos"],
];
export const CATEGORIAS_RECEITA = [["venda_material", "Venda de material"], ["aluguel_ferramenta", "Aluguel de ferramenta"], ["outras_receitas", "Outras receitas"]];
export const nomeCat = (k) => [...CATEGORIAS_DESPESA, ...CATEGORIAS_RECEITA].find((e) => e[0] === k)?.[1] || k;

export const COBRANCA = [["diaria", "Por dia"], ["semanal", "Por semana"], ["mensal", "Por mês"], ["fixo", "Valor fixo"]];
export const CATEGORIAS_MATERIAL = ["Cimento e argamassa", "Areia, pedra e agregados", "Ferragem e aço", "Blocos e tijolos", "Elétrica",
  "Hidráulica", "Acabamento e revestimento", "Pintura", "Madeira", "Fixação (pregos, parafusos)", "Impermeabilização", "EPI", "Acessórios de ferramentas", "Outros"];

export const numReq = (n) => (n ? `REQ-${String(n).padStart(4, "0")}` : "REQ");

export const FORMAS_COMPRA = [
  ["pix", "Pix (à vista)"], ["dinheiro", "Dinheiro (à vista)"], ["debito", "Cartão de débito"], ["transferencia", "Transferência (à vista)"],
  ["credito", "Cartão de crédito"], ["boleto", "Boleto"], ["fiado", "Fiado (paga depois)"], ["crediario", "Crediário do fornecedor"],
  ["credito_loja", "Crédito na loja (devolução)"],
];
export const nomeFormaCompra = (k) => FORMAS_COMPRA.find((f) => f[0] === k)?.[1] || "—";
export const FORMAS_PARCELADAS = ["credito", "boleto", "crediario"];
export const FORMAS_A_VISTA = ["pix", "dinheiro", "debito", "transferencia"];

export const SITUACAO_PRESENCA = [["presente", "Veio"], ["faltou", "Faltou"], ["folga", "Não era dia"]];
export const MOTIVOS_FALTA = [["doente", "Doente"], ["atestado", "Atestado"], ["sem_aviso", "Faltou sem avisar"], ["pessoal", "Problema pessoal"],
  ["dispensado", "Dispensado"], ["chuva", "Chuva"], ["outro", "Outro"]];
export const nomeMotivoFalta = (k) => MOTIVOS_FALTA.find((m) => m[0] === k)?.[1] || k;
export const CLIMAS = [["sol", "☀️ Sol"], ["nublado", "☁️ Nublado"], ["chuva", "🌧️ Chuva"], ["garoa", "🌦️ Garoa"]];

export const PREFERENCIAS_PAG = [["pix", "Pix"], ["dinheiro", "Dinheiro em mãos"], ["transferencia", "Transferência bancária"]];
export const TIPOS_PIX = [["cpf", "CPF"], ["cnpj", "CNPJ"], ["telefone", "Celular"], ["email", "E-mail"], ["aleatoria", "Chave aleatória"]];
export const unidadeForma = (f) => ({ diaria: "por dia", semanal: "por semana", mensal: "por mês", empreitada: "pela empreitada" }[f] || "");
