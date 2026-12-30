# SysMec na Microsoft Store

## Antes de começar

- **Tipo de conta.** A conta individual é gratuita, mas a Microsoft a reserva para apps sem relação com
  negócio ou profissão. Para vender assinatura, o caminho é a conta de **empresa**, também gratuita, que
  pede CNPJ (documentos da empresa ou D-U-N-S). Cadastro: https://storedeveloper.microsoft.com
- **Política de privacidade.** É obrigatória. Publique o painel, que leva o site junto, e use
  `https://sysmec.wsys-app.com.br/site/privacidade.html`.
- **Conta de demonstração.** O app exige login, então a Microsoft precisa de um e-mail e senha para testar.
  Crie uma oficina só com dados fictícios. Não guarde a senha no Git.

## Passo a passo

1. No Partner Center, crie um produto **MSIX ou PWA** e reserve o nome.
2. Copie da identidade do produto os três valores e troque os de exemplo em `msix_config`, no `pubspec.yaml`:
   `identity_name`, `publisher` e `publisher_display_name`.
3. Confira se `msix_version` e `output_name` têm a mesma versão do app. O último número fica em 0.
4. Gere o pacote: `dart run msix:create`. Ele sai em `build/entrega`.
5. No envio, suba o `.msix`, as imagens desta pasta e os textos abaixo.
6. Declare que a cobrança é feita fora da loja e informe a conta de demonstração nas notas de certificação.
7. Aprovado o app, troque o botão "Windows: em breve" em `public/site/index.html` (projeto do painel) pelo link da loja (o modelo está
   em um comentário ao lado) e atualize o trecho "Instalar no Windows".

O pacote feito para a loja não instala com dois cliques: quem assina é a Microsoft, depois da aprovação.

## Textos

**Nome:** SysMec
**Categoria:** Negócios
**Preço:** grátis
**Idioma:** português (Brasil)

**Descrição curta**

Ordens de serviço, agenda, estoque, vendas, caixa e comissões para oficinas. Funciona com ou sem internet.

**Descrição**

O SysMec cuida do dia a dia da oficina de carro, moto, bicicleta e veículos elétricos. Quando a internet cai,
você continua trabalhando. Quando ela volta, tudo é enviado.

- Ordens de serviço do orçamento à entrega, com checklist, fotos e laudo
- Orçamento em PDF ou pelo WhatsApp
- Agenda de serviços, com lembrete para o cliente pelo WhatsApp
- Estoque com código de barras e aviso de estoque baixo
- Vendas de balcão com pagamento dividido
- Caixa, contas a pagar e a receber
- Relatórios de lucro por OS e por venda
- Comissão calculada para cada mecânico
- Acessos de administrador, atendente e mecânico

O teste é de 14 dias, com todos os recursos. Depois, o uso depende de uma assinatura contratada fora da loja.
É preciso ter internet no primeiro acesso. O SysMec não emite nota fiscal.

**Palavras de busca:** oficina, oficina mecânica, ordem de serviço, mecânico, estoque de peças, auto center, bicicletaria

**Imagens** (1920 x 1200): `tela_os.png`, `tela_agenda.png`, `tela_inicio.png`, `tela_caixa.png`, `tela_pecas.png`, `tela_relatorios.png`.
Para gerar de novo: `flutter test tool/capturas_test.dart` e copie de `build/capturas`.
