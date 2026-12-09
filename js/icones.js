// Ícones de linha (24×24) desenhados para o Prumora
const P = {
  obras: "M3 21h18M5 21V10l7-5 7 5v11M9 21v-6h6v6",
  sino: "M6 16V11a6 6 0 0 1 12 0v5l2 2H4l2-2zM10 20a2 2 0 0 0 4 0",
  usuario: "M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4 21a8 8 0 0 1 16 0",
  painel: "M4 4h7v7H4zM13 4h7v4h-7zM13 10h7v10h-7zM4 13h7v7H4z",
  cronograma: "M4 6h16v14H4zM4 10h16M8 3v5M16 3v5M8 14h3M8 17h6",
  equipe: "M9 11a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7zM2 20a7 7 0 0 1 14 0M16 4.5a3.5 3.5 0 0 1 0 6.5M18 13.5a6 6 0 0 1 4 6.5",
  almoxarifado: "M3 8l9-5 9 5v11l-9 3-9-3zM3 8l9 4 9-4M12 12v10",
  compras: "M3 4h2l2.2 11h11.3L21 7H6.2M9 20a1 1 0 1 0 0-2 1 1 0 0 0 0 2zM18 20a1 1 0 1 0 0-2 1 1 0 0 0 0 2z",
  ferramentas: "M14.5 5.5a4 4 0 0 0 5 5L12 18l-3 3-3-3 3-3 7.5-7.5zM5 5l4 4",
  diario: "M5 4h11l3 3v13H5zM9 9h6M9 13h6M9 17h4",
  financeiro: "M3 7h18v12H3zM3 11h18M7 15h3M16 7V5H5v2",
  auditoria: "M12 3l8 3v6c0 5-3.5 8-8 9-4.5-1-8-4-8-9V6zM9 12l2 2 4-4",
  ajustes: "M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z",
  mais: "M12 5v14M5 12h14",
  camera: "M4 8h3l2-3h6l2 3h3v11H4zM12 17a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7z",
  check: "M5 12l4 4 10-10",
  raio: "M13 3L5 14h6l-1 7 8-11h-6z",
  local: "M12 21s-7-6.2-7-11a7 7 0 0 1 14 0c0 4.8-7 11-7 11zM12 12.5a2.5 2.5 0 1 0 0-5 2.5 2.5 0 0 0 0 5z",
  telefone: "M5 4h4l2 5-2.5 1.5a11 11 0 0 0 5 5L15 13l5 2v4a2 2 0 0 1-2 2A16 16 0 0 1 3 6a2 2 0 0 1 2-2z",
  voltar: "M15 18l-6-6 6-6",
  editar: "M4 20h4L19 9l-4-4L4 16zM14 6l4 4",
  lixo: "M4 7h16M10 11v6M14 11v6M6 7l1 13h10l1-13M9 7V4h6v3",
  nota: "M6 3h12v18l-3-2-3 2-3-2-3 2zM9 8h6M9 12h6M9 16h3",
  caminhao: "M3 6h11v10H3zM14 10h4l3 3v3h-7M7 19a2 2 0 1 0 0-4 2 2 0 0 0 0 4zM17 19a2 2 0 1 0 0-4 2 2 0 0 0 0 4z",
  sair: "M15 4h4v16h-4M10 8l-4 4 4 4M6 12h10",
  subetapa: "M6 4v10a3 3 0 0 0 3 3h9M14 13l4 4-4 4",
  relogio: "M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 7v5l3 2",
  alerta: "M12 3l9 17H3zM12 10v4M12 17v.5",
  menu: "M4 7h16M4 12h16M4 17h16",
  busca: "M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14zM20 20l-4.2-4.2",
  codigo: "M3 5v14M6 5v14M9 5v14M12 5v14M15 5v14M18 5v14M21 5v14M3 5V3h4M21 5V3h-4M3 19v2h4M21 19v2h-4",
  dinheiro: "M3 7h18v10H3zM12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM6 10v4M18 10v4",
  calculadora: "M6 3h12v18H6zM8.5 6h7v3h-7zM9 13h.01M12 13h.01M15 13h.01M9 16h.01M12 16h.01M15 16h.01M9 19h.01M12 19h3",
  nivel: "M2 9h20v6H2zM9 9v6M15 9v6M12 11.2a.8.8 0 1 0 0 1.6.8.8 0 0 0 0-1.6z",
  esquadro: "M4 4v16h16zM8 12v4h4",
  grade: "M4 4h16v16H4zM4 10h16M4 15h16M10 4v16M15 4v16",
  pincel: "M4 4h12v5H4zM16 6.5h3v5h-8v3M10 14.5h2v6h-2z",
  escada: "M4 20h4v-4h4v-4h4V8h4V4",
  telhado: "M2 12l10-8 10 8M5 10v10h14V10",
  regua: "M3 15l12-12 6 6-12 12zM7 11l2 2M10 8l2 2M13 5l2 2",
  planta: "M3 3h18v18H3zM3 12h8V3M11 16v5M15 12h6M15 12v4",
  cubo: "M12 2l9 5v10l-9 5-9-5V7zM3 7l9 5 9-5M12 12v10",
  link: "M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1",
  capacete: "M4 16a8 8 0 0 1 16 0M2 16h20v3H2zM12 5v4M8.5 7.5l1.5 3M15.5 7.5l-1.5 3",
  olho: "M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12zM12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6z",
};

export function icone(nome, { tam = 20, classe = "" } = {}) {
  const ns = "http://www.w3.org/2000/svg";
  const svg = document.createElementNS(ns, "svg");
  svg.setAttribute("viewBox", "0 0 24 24");
  svg.setAttribute("width", tam); svg.setAttribute("height", tam);
  svg.setAttribute("fill", "none"); svg.setAttribute("stroke", "currentColor");
  svg.setAttribute("stroke-width", "1.8"); svg.setAttribute("stroke-linecap", "round"); svg.setAttribute("stroke-linejoin", "round");
  svg.setAttribute("aria-hidden", "true");
  svg.setAttribute("class", "ico " + classe);
  const p = document.createElementNS(ns, "path");
  p.setAttribute("d", P[nome] || P.painel);
  svg.append(p);
  return svg;
}
