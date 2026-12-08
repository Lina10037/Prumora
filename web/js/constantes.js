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
