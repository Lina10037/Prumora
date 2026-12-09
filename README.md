# Prumora — gestão de obra

Funciona **na web e no Android** (APK). Os dados de cada conta ficam **no servidor** (Supabase):
o celular e o navegador guardam só o login. Trocar de aparelho não perde nada.

Sistema de gestão de obra com dois perfis (**Gestor** e **Profissional**), login só com usuário e senha,
convites para obras, trava de obra finalizada, almoxarifado, compras, ferramentas com tomadas inteligentes
(Tuya / Smart Life / Avant Neo), diário com fotos, financeiro e auditoria.

- **Site:** HTML + JavaScript puro em `web/` (sem build). Publica no GitHub Pages e pode ser instalado como app (PWA).
- **Android:** o mesmo site empacotado com Capacitor. O GitHub Actions gera o **Prumora.apk** sozinho.
- **Tempo real:** quando alguém muda algo na obra, a tela de todo mundo se atualiza; convites, pedidos e
  aprovações chegam como notificação (🔔) na hora.
- **Servidor:** Supabase — banco PostgreSQL com regras de segurança (RLS), funções SQL e 3 Edge Functions.

```
web/                      site (abre direto no navegador) — também é o conteúdo do APK
capacitor.config.json     configuração do app Android
android-config/           chave fixa de teste para o APK atualizar sem desinstalar
supabase/migrations/      tabelas, regras de acesso, funções e fotos
supabase/functions/       conta (senha) · plug (liga/desliga) · energia-coletor (leituras a cada 15 min)
supabase/agendamento_coletor.sql   agenda o coletor (rodar uma vez)
.github/workflows/        publicação automática pelo celular
```

## Instalação (dá para fazer tudo pelo celular)

### 1. Configurar o Supabase (painel web)

1. **Authentication → Sign In / Providers → Email**: desligue **Confirm email**.
   O login usa um e-mail interno (`usuario@usuarios.prumora.app`) que ninguém recebe.
2. **Authentication → Providers → Email**: senha mínima **8**.
3. **Authentication → URL Configuration → Site URL**: coloque o endereço do GitHub Pages
   (ex.: `https://SEU_USUARIO.github.io/Prumora/`).

### 2. Criar o banco

**Opção A — pelo SQL Editor (mais simples):** abra *SQL Editor → New query*, cole e rode, nesta ordem:

1. `supabase/migrations/20261208000001_prumora_schema.sql`
2. `supabase/migrations/20261208000002_prumora_funcoes.sql`
3. `supabase/migrations/20261208000003_prumora_storage.sql`
4. `supabase/migrations/20261208000004_prumora_notificacoes_realtime.sql`
5. `supabase/migrations/20261208000005_prumora_permissoes.sql`
6. `supabase/migrations/20261208000006_prumora_v2.sql`
7. `supabase/migrations/20261208000007_prumora_v3.sql`
8. `supabase/migrations/20261208000008_prumora_v4.sql`
9. `supabase/migrations/20261208000009_prumora_v5.sql`
10. `supabase/migrations/20261208000010_prumora_v6.sql`
11. `supabase/migrations/20261208000011_prumora_v7.sql`

Ou cole de uma vez só `supabase/PRUMORA_COLAR_NO_SUPABASE.sql` (banco vazio).
Já tem o banco da versão anterior? Rode só os `supabase/ATUALIZAR_V*.sql` que faltam, em ordem (V3, V4, V5, V6, depois V7).

**Opção B — pelo GitHub Actions:** crie os secrets `SUPABASE_ACCESS_TOKEN` e `SUPABASE_DB_PASSWORD`
e rode o workflow **Publicar banco e funções** com a opção `banco`.

### 3. Publicar as Edge Functions

Rode o workflow **Publicar banco e funções** com a opção `funcoes`
(precisa do secret `SUPABASE_ACCESS_TOKEN`). Sem elas, o site funciona, mas não há
recuperação de senha, senha temporária nem controle das tomadas.

### 4. Publicar o site

No repositório: **Settings → Pages → Source: GitHub Actions**. Cada push em `web/` publica sozinho.

### 5. App Android (APK)

Cada push no `main` que mexe em `web/` roda o workflow **Gerar APK Android** e publica o
**Prumora.apk** na página **Releases** do repositório. No celular: abra Releases, baixe o Prumora.apk
e instale (permita "instalar apps desconhecidos"). Também dá para rodar manualmente em **Actions → Gerar APK Android → Run workflow**.

Sem configuração extra, o APK é assinado com a chave de teste de `android-config/` — as próximas versões
instalam por cima da anterior. Para distribuir para outras pessoas com segurança, crie uma chave própria e
cadastre os secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_SENHA` e `ANDROID_KEY_ALIAS`
(trocar de chave exige desinstalar a versão de teste uma vez).

**No navegador:** abra o site no Chrome do Android → menu ⋮ → **Instalar app** para ter o ícone na tela inicial.

### 6. Tomadas inteligentes (quando tiver)

1. Crie um projeto em [platform.tuya.com](https://platform.tuya.com) (Cloud → Development),
   data center **Western America**, e vincule a conta do app Smart Life/Avant Neo (*Devices → Link App Account*).
2. Crie os secrets `TUYA_CLIENT_ID`, `TUYA_CLIENT_SECRET` e `COLETOR_CHAVE` (uma senha longa qualquer)
   e rode o workflow com `funcoes`.
3. Rode `supabase/agendamento_coletor.sql` no SQL Editor, trocando a chave pela mesma do `COLETOR_CHAVE`.
4. No site: **Obra → Ajustes → Tomadas inteligentes**, cadastre o Device ID de cada tomada.

**Cálculo do kWh.** Os plugs Tuya mudam de modelo para modelo. Por padrão (`TUYA_ADD_ELE_MODO=potencia`) o sistema
estima o consumo pela potência medida × tempo entre leituras — funciona em qualquer plug, mas é aproximado.
Se o seu plug informa o total acumulado em `add_ele`, defina o secret `TUYA_ADD_ELE_MODO=acumulado` para ter o valor exato.
Escalas (`TUYA_ESCALA_POTENCIA`, `TUYA_ESCALA_ENERGIA`…) podem ser ajustadas se a potência aparecer 10× maior ou menor.
Só a plataforma Tuya está implementada; SmartThings fica para depois.

## Como funciona

| Regra | Onde é garantida |
| --- | --- |
| Só gestor cria obra, convida, compra, aprova retirada | Banco (RLS + funções) |
| Profissional só vê a obra depois de aceitar o convite | Banco (RLS) |
| Obra finalizada é somente leitura para todos | Gatilho no banco em todas as tabelas da obra |
| Liberação temporária por profissional, módulo e prazo | Tabela `liberacoes_edicao` |
| Estoque nunca negativo, movimentação nunca apagada (só estorno) | Gatilhos no banco |
| Tomada só liga para quem está com a ferramenta, no horário | Função `motivo_bloqueio_plug` + Edge Function |
| Tudo que muda fica na auditoria | Gatilho `z_auditoria` |

**Recuperação de senha sem e-mail:** cada conta recebe um código de recuperação ao ser criada
(aparece uma vez; dá para gerar outro em *Conta*). Profissional que perdeu o código pede ao gestor
uma senha temporária (*Equipe → Senha temporária*); ele troca no primeiro acesso.

**Limites conhecidos:** o bloqueio após várias senhas erradas é o do próprio Supabase Auth (limite por IP);
a lista de aparelhos conectados não é exibida — existe o botão *Sair de todos os aparelhos*.

## Segurança

- `web/js/config.js` tem só a chave **publicável** (`sb_publishable_…`), feita para ficar no navegador.
  Quem protege os dados são as regras RLS do banco.
- **Nunca** coloque a chave secreta (`service_role` / `sb_secret_…`) no site nem no repositório.
  Ela só existe dentro das Edge Functions, injetada pelo Supabase.
