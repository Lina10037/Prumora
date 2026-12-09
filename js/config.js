// Configuração pública do Prumora (pode ficar no navegador).
// NUNCA coloque aqui a chave secreta (service_role / sb_secret_...).
export const SUPABASE_URL = "https://capvsuxxlplootdknubj.supabase.co";
export const SUPABASE_CHAVE_PUBLICA = "sb_publishable_Hxg9jz8_qhCe0Pshf9gjug_-u5YawjX";

// O login é só usuário + senha. Por baixo, o Supabase Auth exige um e-mail,
// então o sistema monta um e-mail interno que a pessoa nunca vê nem recebe.
// Se o cadastro der "email inválido", troque o domínio (ex.: "prumora.app").
export const DOMINIO_LOGIN = "usuarios.prumora.app";

export const FUSO = "America/Sao_Paulo";
