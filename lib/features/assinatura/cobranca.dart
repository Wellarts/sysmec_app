import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/consultas.dart';
import '../../core/providers.dart';
import '../../core/sync/sync_providers.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/util/erros.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../../core/util/mascaras.dart';
import '../auth/auth_ui.dart';

/// Renovação contratada no Asaas (migração 036), direto do servidor. null = nada
/// contratado. Dá erro sem internet: a tela continua, sem a parte da cobrança.
final cobrancaProvider = FutureProvider.autoDispose<Json?>((ref) async {
  final r = await ref.watch(supabaseProvider).rpc('minha_cobranca');
  return r == null ? null : Json.from(r as Map);
});

const _semConexao =
    'Não foi possível conectar. Verifique a internet e tente de novo.';

/// Abre a página de pagamento no navegador ou, se não der, copia o endereço.
Future<void> abrirPagamento(BuildContext context, String link) async {
  var abriu = false;
  try {
    abriu = await launchUrl(Uri.parse(link),
        mode: LaunchMode.externalApplication);
  } catch (_) {
    // Sem navegador: copia o endereço.
  }
  if (abriu) return;
  await Clipboard.setData(ClipboardData(text: link));
  if (context.mounted) {
    avisar(context, 'Link de pagamento copiado. Cole no navegador.');
  }
}

/// Renovação automática e a cobrança em aberto. Sem [precos] (na versão das
/// lojas de celular), não mostra valores nem leva ao pagamento.
class CartaoCobranca extends ConsumerStatefulWidget {
  const CartaoCobranca(
      {super.key,
      required this.dados,
      required this.nomePlano,
      required this.precos});

  final Json dados;
  final String nomePlano;
  final bool precos;

  @override
  ConsumerState<CartaoCobranca> createState() => _CartaoCobrancaState();
}

class _CartaoCobrancaState extends ConsumerState<CartaoCobranca> {
  bool _ocupado = false;

  void _atualizar() {
    ref.invalidate(cobrancaProvider);
    ref.read(syncEngineProvider).sincronizar();
  }

  Future<void> _cancelar() async {
    if (!await confirmar(context,
        titulo: 'Cancelar a renovação?',
        mensagem: 'Não haverá novas cobranças. A oficina continua usando o app '
            'até o fim do período já pago ou do teste.',
        confirmacao: 'Parar de renovar')) {
      return;
    }
    setState(() => _ocupado = true);
    String? erro;
    try {
      await ref.read(supabaseProvider).rpc<void>('cancelar_renovacao');
    } on PostgrestException catch (e) {
      erro = mensagemServidor(e);
    } catch (_) {
      erro = _semConexao;
    }
    if (!mounted) return;
    setState(() => _ocupado = false);
    avisar(context, erro ?? 'Renovação cancelada.');
    if (erro == null) _atualizar();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.dados;
    final c = d['cobranca'] == null ? null : Json.from(d['cobranca'] as Map);
    final link = c?.strN('link');
    final ciclo = d.str('ciclo') == 'anual' ? 'anual' : 'mensal';
    final vencimento = DateTime.tryParse(c?.str('vencimento') ?? '');
    return Cartao(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Renovação automática',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Text(widget.precos
              ? 'Plano ${widget.nomePlano} $ciclo, ${formatarMoeda(d.inteiro('valor_centavos'))}.'
              : 'Plano ${widget.nomePlano} $ciclo.'),
          if (widget.precos) ...[
            const SizedBox(height: 4),
            Text(c == null || vencimento == null
                ? 'Nenhuma cobrança em aberto. A próxima chega por e-mail antes '
                    'do vencimento.'
                : switch (c.str('situacao')) {
                    'recusada' =>
                      'O cartão foi recusado. Pague de novo ou escolha outra forma.',
                    'vencida' =>
                      'Cobrança vencida em ${formatarData(vencimento)}.',
                    _ => 'Cobrança em aberto, vence em ${formatarData(vencimento)}.',
                  }),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (widget.precos && link != null) ...[
                FilledButton.icon(
                  onPressed: () => abrirPagamento(context, link),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Pagar'),
                ),
                OutlinedButton(
                    onPressed: _atualizar,
                    child: const Text('Já paguei, atualizar')),
              ],
              TextButton(
                onPressed: _ocupado ? null : _cancelar,
                child: const Text('Cancelar renovação'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Escolhe mensal ou anual, confirma o CPF ou CNPJ e contrata o [plano].
class ContratarDialog extends ConsumerStatefulWidget {
  const ContratarDialog({super.key, required this.plano, required this.troca});

  final Json plano;

  /// Já existe uma renovação, que será substituída.
  final bool troca;

  @override
  ConsumerState<ContratarDialog> createState() => _ContratarDialogState();
}

class _ContratarDialogState extends ConsumerState<ContratarDialog> {
  final _form = GlobalKey<FormState>();
  late final _documento = TextEditingController(
      text: formatarCpfCnpj(lerOficina(ref)?.str('documento') ?? ''));
  String _ciclo = 'mensal';
  bool _ocupado = false;
  String? _erro;

  @override
  void dispose() {
    _documento.dispose();
    super.dispose();
  }

  Future<void> _contratar() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _ocupado = true;
      _erro = null;
    });
    try {
      final r = await ref
          .read(supabaseProvider)
          .functions
          .invoke('contratar-assinatura', body: {
        'plano': widget.plano.str('id'),
        'ciclo': _ciclo,
        'documento': apenasDigitos(_documento.text),
      });
      if (!mounted) return;
      final link = (r.data as Map)['link'] as String?;
      ref.invalidate(cobrancaProvider);
      if (link != null) {
        await abrirPagamento(context, link);
      } else {
        avisar(context, 'Contratado. A cobrança chega por e-mail.');
      }
      if (mounted) Navigator.pop(context);
      return;
    } on FunctionException catch (e) {
      final detalhes = e.details;
      _erro = detalhes is Map && detalhes['erro'] is String
          ? detalhes['erro'] as String
          : 'Não foi possível contratar agora. Tente de novo em instantes.';
    } catch (_) {
      _erro = _semConexao;
    }
    if (mounted) setState(() => _ocupado = false);
  }

  @override
  Widget build(BuildContext context) {
    String preco(String campo) => formatarMoeda(widget.plano.inteiro(campo));
    return AlertDialog(
      title: Text('Plano ${widget.plano.str('nome')}'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'mensal', label: Text('Mensal')),
                    ButtonSegment(value: 'anual', label: Text('Anual')),
                  ],
                  selected: {_ciclo},
                  onSelectionChanged: _ocupado
                      ? null
                      : (s) => setState(() => _ciclo = s.first),
                ),
                const SizedBox(height: 12),
                Text(_ciclo == 'anual'
                    ? '${preco('anual_centavos')} por ano.'
                    : '${preco('mensal_centavos')} por mês.'),
                const SizedBox(height: 16),
                CampoTexto(
                    controlador: _documento,
                    rotulo: 'CPF ou CNPJ de quem paga',
                    obrigatorio: true,
                    teclado: TextInputType.number,
                    formatadores: [cpfCnpjFormatter],
                    validador: validarCpfCnpj),
                const Text(
                    'O pagamento é por Pix, boleto ou cartão, na página do Asaas. '
                    'A cobrança vence no fim do período já pago ou do teste, e '
                    'renova sozinha até você cancelar.'),
                if (widget.troca) ...[
                  const SizedBox(height: 8),
                  const Text('A renovação atual será substituída. O plano muda '
                      'quando o pagamento for confirmado.'),
                ],
                if (_erro != null) ...[
                  const SizedBox(height: 12),
                  AvisoErro(_erro!),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: _ocupado ? null : () => Navigator.pop(context),
            child: const Text('Voltar')),
        FilledButton(
            onPressed: _ocupado ? null : _contratar,
            child: Text(_ocupado ? 'Aguarde...' : 'Ir para o pagamento')),
      ],
    );
  }
}
