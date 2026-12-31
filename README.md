# SysMec · app Flutter (esqueleto inicial)

Aplicativo único para celular e desktop, offline-first, que fala com o projeto
**SysMec SP** do Supabase (região São Paulo). Esta primeira versão entrega:

- **Login** (e-mail e senha) e **primeiro acesso**: criar a oficina (vira admin) ou
  entrar com convite (código).
- **Perfil por função** (admin, atendente, mecânico): a tela inicial mostra só os
  módulos que a função pode usar. O perfil fica guardado no aparelho, então o app
  abre sem internet.
- **Banco local (Drift/SQLite)** com fila de saída (outbox).
- **Motor de sincronização**: envia a fila em ordem, recebe mudanças por cursor
  (`updated_at`) e roda ao abrir, ao voltar a conexão, a cada minuto e após cada gravação.
- **Primeira entidade sincronizada: Clientes** (lista, busca, cadastro, edição e
  exclusão lógica).

## Módulos

Todos funcionam offline (leem do banco local e gravam numa fila que sincroniza depois),
**exceto** as ações marcadas como "online", que são feitas direto no servidor.

| Módulo | Quem usa | O que faz |
|---|---|---|
| Clientes | todos (mecânico só cadastra) | lista, busca, cadastro, edição, exclusão lógica |
| Veículos | todos (mecânico só cadastra) | carro, moto, bicicleta e elétrico; cliente, placa ou quadro, medidor |
| Ordens de serviço | todos (mecânico vê as suas) | abrir, lançar serviços e peças, desconto, laudo, checklist de entrada (por tipo de veículo) e de saída, foto dos problemas, aprovação só com laudo e pelo menos uma peça ou serviço, andamento por função, recebimentos, orçamento em PDF ou WhatsApp |
| Agenda | todos (mecânico só vê os seus, sem alterar) | agendamento de serviços por dia: marcar, remarcar, cancelar e concluir; aviso quando o mecânico já tem outro serviço no horário; abrir a OS com um toque; lembrete pronto no WhatsApp e lista dos lembretes de amanhã |
| Peças e estoque | todos (mecânico só consulta) | cadastro, busca por código de barras (câmera do celular ou leitor USB), saldo disponível, estoque baixo, ajuste de estoque, fornecedores; **registrar compra (admin, online)** |
| Vendas de balcão | admin e atendente | carrinho, cliente opcional, desconto, pagamento dividido, comprovante (imprimir, PDF, WhatsApp), cancelamento e devolução |
| Recebimentos | admin e atendente | contas a receber (fiado, boleto), baixa e estorno (admin) |
| Financeiro e caixa | admin | fluxo de caixa por período, contas a pagar com foto do comprovante, fechamento do dia |
| Relatórios | admin | entradas, saídas e saldo por conta no período, com os mesmos números do extrato; lucro por OS e venda, 10 maiores clientes, mecânicos e atendentes, e rentabilidade de peças; exporta em PDF ou planilha (CSV) |
| Comissões | todos (cada um vê as suas) | totais por situação; admin **aprova e fecha período (online)** |
| Mecânicos e usuários | admin | mecânicos com regra de comissão, função e situação dos usuários, **convites (online)** |
| Parâmetros | admin | regras da oficina e dados que saem nos comprovantes; **alterar parâmetros é online** |
| Assinatura | admin | plano, validade, usuários ativos e os planos, com preços, contratação e link de pagamento do Asaas (online), no computador e no celular |

O ícone de nuvem na barra mostra o estado da sincronização. Tocando nele abre o painel com
o que o servidor **rejeitou e o motivo** (por exemplo, estoque insuficiente ou desconto acima
do limite), com as opções de tentar de novo ou descartar.

## Layout

- **Tela inicial:** saudação por horário, cartão de destaque com o estado da sincronização,
  indicadores (clientes e alterações a enviar), grade de módulos com ícones arredondados
  (os ainda não prontos aparecem esmaecidos com "Em breve") e botão principal "Novo cliente".
- **Celular (menos de 840 px):** menu em gaveta (botão no canto superior esquerdo) com
  perfil, módulos, itens "Em breve" e "Sair", mais barra de navegação inferior
  (Início, Clientes e "Menu", que abre a gaveta).
- **Desktop e tablet (840 px ou mais):** menu lateral que o usuário **recolhe e expande**
  pelo botão no topo do menu (modo só com ícones ou com rótulos).
- **Tema:** azul como cor principal e laranja como destaque, claro e escuro automáticos.
  O estilo dos cartões e campos fica em `lib/app/tema.dart` e `lib/core/ui/cartao.dart`.

> **Importante:** este código foi escrito e checado quanto à sintaxe, mas **não foi
> compilado nem executado**, porque o ambiente onde foi gerado não tem o Flutter.
> Espere pequenos ajustes de versão de pacotes na primeira compilação.

## Como rodar

> **Nome do projeto:** `sysmec` (com “y”, e “c” no final). Use uma pasta chamada `sysmec_app` e
> passe `--project-name sysmec` ao `flutter create`; assim o pacote, o executável do Windows e o
> identificador do Android saem com o nome certo.

Requisitos: Flutter 3.24 ou superior.

```bash
cd sysmec_app

# 1) gera as pastas de plataforma (android, ios, windows...) sem tocar em lib/ e pubspec.yaml
flutter create --org br.com.wsys --project-name sysmec --platforms=android,ios,windows,macos,linux .
rm -f test/widget_test.dart          # teste de exemplo criado pelo flutter create

# 2) dependências e código gerado do Drift
flutter pub get
dart run build_runner build --delete-conflicting-outputs

# 3) testes (usam SQLite em memória) e verificação da lógica pura
flutter test
dart tool/verificar_logica.dart

# 4) rodar apontando para o Supabase (env.json já traz a URL e a chave pública)
flutter run --dart-define-from-file=env.json
```

### Ajustes de plataforma

- **Android (release):** adicione no `android/app/src/main/AndroidManifest.xml`
  `<uses-permission android:name="android.permission.INTERNET"/>`.
- **macOS:** habilite `com.apple.security.network.client` nos arquivos `.entitlements`.
- **Android (WhatsApp e impressão):** para abrir o WhatsApp, inclua no `AndroidManifest.xml`, dentro de
  `<manifest>`, o bloco `<queries><intent><action android:name="android.intent.action.VIEW"/><data android:scheme="https"/></intent></queries>`.
- **Windows e Linux:** confira na documentação do Drift o requisito da biblioteca SQLite
  para desktop.

## Configuração no painel do Supabase

Em **Authentication → Providers → Email**:

- Durante os testes, desligue "Confirm email" para entrar logo após criar a conta.
- Antes de convidar usuários de verdade, configure um **SMTP próprio** e ligue a
  confirmação de e-mail de novo.

A chave em `env.json` é a **publishable** (pública por desenho): quem protege os dados
são as regras de acesso (RLS) do banco. **Nunca** coloque a chave `service_role` no app.

## Estrutura

```
lib/
├─ main.dart                      inicializa o Supabase e o Riverpod
├─ app/                           MaterialApp (app.dart) e tema (tema.dart)
├─ core/
│  ├─ config/env.dart             URL e chave via --dart-define
│  ├─ providers.dart              cliente Supabase e banco local
│  ├─ database/app_database.dart  tabelas Drift: clientes, fila de envio, cursores
│  ├─ sync/                       motor de sincronização, providers e ícone de status
│  └─ ui/cartao.dart              cartão padrão do app
└─ features/
   ├─ auth/                       login, onboarding, perfil, sair
   ├─ home/                       menu (gaveta, barra inferior, menu recolhível), tela inicial e módulos
   └─ clientes/                   repositório, lista e formulário
test/clientes_repository_test.dart
```

## Como a sincronização funciona (contrato com o banco)

1. **Toda gravação** vai para o SQLite e, na mesma transação, para a fila de saída.
2. **Envio:** `INSERT` com "ignorar duplicados" e `UPDATE` só com os campos alterados,
   sempre na ordem da fila. Erro de rede interrompe a rodada e tenta de novo depois.
   Erro de regra ou permissão marca a operação como `erro` (sem travar o resto) e
   aparece no ícone de nuvem.
3. **Recebimento:** busca `updated_at > cursor` (com margem de 2 minutos no início de
   cada rodada), em páginas de 500. Registros apagados chegam com `deleted_at`.
4. Registros com alteração local pendente **não são sobrescritos** pelo servidor.
5. **Nunca enviados:** `created_at`, `updated_at`, `numero`, saldos de estoque, totais e
   colunas geradas (o servidor define ou ignora).
6. Ao **sair da conta**, o banco local é apagado (avisa antes se houver alterações não
   enviadas).
7. **Fotos:** reduzidas no aparelho (60 KB na OS, 120 KB no comprovante), esperam na mesma
   fila e sobem **antes** do registro que aponta para elas. Ficam no espaço fechado `fotos`
   do Storage. O app não apaga fotos de lá: trocar ou tirar só desfaz a ligação.
   A **logo da oficina** (Parâmetros, Editar) segue o mesmo caminho e sai no cabeçalho de todos os PDFs.
   Precisa da migração 032. A aparência comum dos PDFs fica em `lib/core/ui/estilo_pdf.dart`.

## Assinatura da oficina (migração 031)

| Plano | Usuários ativos | Mensal | Anual |
|---|---|---|---|
| Essencial | 2 | R$ 69,90 | R$ 699,00 |
| Profissional | 5 | R$ 119,90 | R$ 1.199,00 |
| Equipe | 15 | R$ 189,90 | R$ 1.899,00 |

- Oficina nova: 14 dias de teste no Profissional. As que já existiam na migração: 60 dias.
- Pagamento vencido: 7 dias de tolerância. Depois disso, ou no fim do teste, a oficina **só consulta**:
  o servidor recusa gravações com `P0402`, o app também não grava, e a fila espera sem perder nada.
- Passar do limite de usuários é recusado com `P0403`. Para um plano menor, o admin desativa antes quem sai.
- O painel registra o pagamento recebido com `painel.registrar_pagamento_assinatura` e corrige com
  `painel.ajustar_assinatura`. As situações ficam em `painel.v_assinaturas`.
- Para mudar um preço, altere a tabela `planos`.
- Contato mostrado no app: `sysmecapp@gmail.com` (`emailContato`, em `lib/features/assinatura/assinatura_page.dart`).
- Tabela nova com `oficina_id` precisa do gatilho `trg_exigir_assinatura` (veja a 031).

## Cobrança pelo Asaas (migrações 036 e 037)

O admin contrata no computador ou no celular, paga na página do Asaas (Pix, boleto ou cartão) e a assinatura renova sozinha.

| Função (`supabase/functions`) | Quem chama | JWT |
|---|---|---|
| `contratar-assinatura` | o app, com o login do admin | verificar |
| `asaas-webhook` | o Asaas; confere o token do cabeçalho | **sem** |
| `asaas-rotina` | a rotina da 037, a cada 5 minutos, se houver pendência | **sem** |

- A primeira cobrança vence no fim do teste ou do período já pago. Só o pagamento confirmado renova.
- Cada cobrança renova uma vez só, mesmo com avisos repetidos ou fora de ordem.
- Trocar de plano ou de período cria outra assinatura no Asaas e cancela a anterior. Quem usava Pix Automático ou cartão
  autoriza de novo.
- Mudar o preço em `planos` vale só para novas contratações.
- Marcar a exclusão da oficina encerra a cobrança na hora. Se a exclusão for cancelada, é preciso contratar de novo.
- Estorno só aparece no painel: não suspende ninguém.
- **Play Store ou App Store:** as lojas restringem assinatura paga por fora. Para publicar lá, compile com
  `--dart-define=LOJA_CELULAR=true`, que esconde preços, contratação e pagamento no celular, e confira a regra da loja
  na época. O APK do site não precisa disso.
- SMS, WhatsApp e ligação do Asaas ficam desligados. O e-mail continua.

**Ativar nos testes**

1. Crie a conta em <https://sandbox.asaas.com>, cadastre uma chave Pix e gere a chave da API (começa com `$aact_hmlg_`).
2. Aplique a migração 036 e publique as três funções, com o JWT da tabela (feito em 30/12/2026).
3. Em Supabase → Edge Functions → Secrets, cadastre (nunca no Git nem no app):
   - `ASAAS_CHAVE`: a chave da API. O prefixo dela escolhe entre testes e produção.
   - `ASAAS_TOKEN_AVISOS`: um texto aleatório de 32 a 255 caracteres, sem espaços.
   - `ASAAS_OFICINAS_TESTE`: id da oficina de demonstração. Com a chave de testes, **só** as oficinas daqui contratam,
     porque lá o pagamento é de mentira e renovaria uma oficina de verdade.
4. No Asaas, em Integrações → Webhooks, crie um com a URL `https://jrmpibugrzzbukcantxd.supabase.co/functions/v1/asaas-webhook`,
   o mesmo token, envio sequencial e todos os eventos de cobranças e de assinaturas.
5. Aplique a 037 (feito em 30/12/2026). Contrate pela oficina de demonstração e confirme o pagamento no site de testes do Asaas.

**Passar para a produção**

Com chave de produção (`$aact_prod_`), ninguém contrata até existir o segredo `ASAAS_PRODUCAO` com o valor `sim`.
Cancelar a renovação funciona sem ele.

1. Cancele a renovação da oficina de demonstração e espere a rotina rodar. Só depois troque `ASAAS_CHAVE` e
   `ASAAS_TOKEN_AVISOS`, crie o webhook na conta de produção e, por último,
   cadastre `ASAAS_PRODUCAO` = `sim`.
2. Inclua o Asaas na política de privacidade: ele recebe nome da oficina, CPF ou CNPJ e e-mail do admin.
3. Só então distribua a versão do app com o botão "Contratar".

**Testes:** com o banco descartável do painel ligado, `node --test supabase/testes/asaas.test.ts` (Node 22.18 ou mais novo).

## Agenda (migração 033)

- Um agendamento nasce **agendado** e termina **concluído** ou **cancelado**. O encerrado não muda mais.
- Admin e atendente gravam. O mecânico só recebe os que são dele, sem alterar.
- Dois serviços do mesmo mecânico no mesmo horário são permitidos: o app avisa e pede confirmação.
- O lembrete é manual: o app monta a mensagem e abre o WhatsApp. Remarcar apaga a marca de "Cliente lembrado".
- Abrir a OS pelo agendamento leva cliente, veículo, mecânico e serviço, e o conclui. A observação da oficina não vai,
  porque o defeito relatado sai no PDF do cliente.
- Aplique a 033 no banco **antes** de distribuir uma versão com a Agenda (0.6.0 ou mais nova).

## Exclusão de conta (migrações 034 e 035)

Menu → **Excluir conta** (`lib/features/conta`). Pede a senha e só funciona com internet.

- **Só o acesso** (qualquer pessoa, menos o único administrador): `excluir_minha_conta` apaga o login na hora e
  deixa o cadastro em `usuarios` como "Usuário excluído", porque OS, vendas e comissões apontam para ele.
- **Oficina inteira** (administrador): `solicitar_exclusao_oficina` marca para 7 dias depois, na tabela
  `exclusoes_oficina`. O app mostra uma faixa a todos, e qualquer administrador pode cancelar. Funciona mesmo com a
  assinatura suspensa.
- **No fim do prazo**, a rotina da 035 (de hora em hora) chama a função `supabase/functions/excluir-oficinas`, que
  apaga as fotos pelo Storage e chama `concluir_exclusao_oficina`. Ela percorre todas as tabelas com `oficina_id`:
  **toda tabela nova com dados da oficina precisa ter essa coluna.** Ficam só os pagamentos da assinatura e
  `painel.oficinas_excluidas`.
- **Para publicar:** migração 034, depois a função (sem verificação de JWT), depois a 035.

## Site e lojas

- O site de divulgação e a política de privacidade ficam no projeto do painel (`C:\laragon\www\painel`, pasta
  `public/site`) e são publicados com ele, em `https://sysmec.wsys-app.com.br/site/`. O README do painel explica como
  atualizar o APK e a página a cada versão.
- Em `privacidade.html`, quando houver CNPJ, inclua-o em "Quem é o responsável".
- **Chave de assinatura do Android:** fica fora do Git, em `%USERPROFILE%\sysmec_chave` (`sysmec.jks` e `chave.properties`).
  Sem ela, gerar a versão para distribuir dá erro, para não sair um APK que os celulares recusariam. Em outro computador,
  copie a pasta do backup. **Não crie outra chave** com `tool/criar_chave.ps1`: quem já tem o app teria que desinstalar.
  Rodar em modo de desenvolvimento não precisa dela.
- Instalador do Windows ([Inno Setup 6](https://jrsoftware.org/isinfo.php)): extraia `SysMec-<versão>-Windows.zip` em `build/instalador` (pasta vazia) e rode
  `ISCC.exe /DVersao=<versão> windows\instalador\sysmec.iss`. Ele sai em `build/entrega`, sem assinatura digital, por
  isso o Windows mostra um aviso ao abrir. Copie-o para `public/site/baixar` do painel.
- `loja/microsoft/` tem o passo a passo, os textos e as imagens da Microsoft Store.
- As imagens das telas são geradas com dados fictícios por `flutter test tool/capturas_test.dart`.

## Limitações conhecidas

- **Nada disto foi compilado nem executado** (o ambiente de geração não tem Flutter). Foram
  verificados: a sintaxe dos 53 arquivos Dart, a lógica pura (`dart tool/verificar_logica.dart`,
  49 verificações) e a consistência dos imports. Espere ajustes de versão de pacotes e pequenos
  erros de compilação na primeira rodada.
- O saldo de estoque **não é reduzido localmente** ao vender offline: ele só muda depois que o
  servidor processa a venda. Duas vendas offline da última peça: a segunda é rejeitada e aparece
  no painel de pendências.
- Se uma operação for rejeitada (`erro`), as seguintes do mesmo registro continuam na fila e
  podem falhar em cascata; use o painel para reenviar ou descartar na ordem.
- Usuário desativado: o banco aceita o envio das pendências por 8 dias, mas o app ainda não chama
  essa função.
- A cobrança pelo Asaas está pronta no código e só funciona depois da ativação (veja "Cobrança pelo Asaas").
- Comprovante em PDF A4; impressão térmica de 58 ou 80 mm ainda não foi ajustada.

## Próximos passos sugeridos

1. Rodar, corrigir o que o compilador apontar e testar o fluxo completo: cliente, veículo, OS,
   peça, venda, recebimento e comissão.
2. Ativar a cobrança pelo Asaas: primeiro nos testes, depois na produção.
3. Impressão térmica.
