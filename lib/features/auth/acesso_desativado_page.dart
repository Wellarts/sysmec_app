import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/providers.dart';
import '../../core/sync/envio_desativado.dart';
import '../../core/util/erros.dart';
import '../../core/util/formatos.dart';
import '../assinatura/assinatura_page.dart' show emailContato;
import 'auth_providers.dart';
import 'sair.dart';

/// Aviso a quem foi desativado. Entrega ao administrador, dentro do prazo, o
/// que ainda não tinha sido enviado deste aparelho.
class AcessoDesativadoPage extends ConsumerStatefulWidget {
  const AcessoDesativadoPage({super.key, required this.situacao});

  final AcessoDesativado situacao;

  @override
  ConsumerState<AcessoDesativadoPage> createState() =>
      _AcessoDesativadoPageState();
}

class _AcessoDesativadoPageState extends ConsumerState<AcessoDesativadoPage> {
  String? _resultado;
  bool _ocupado = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _entregar());
  }

  Future<void> _entregar() async {
    setState(() => _ocupado = true);
    String? texto;
    try {
      final n = await entregarPendentes(
          ref.read(databaseProvider), ref.read(supabaseProvider));
      if (n > 0) {
        texto = 'O que você tinha registrado sem internet ($n '
            '${n == 1 ? 'alteração' : 'alterações'}) foi enviado para o '
            'administrador conferir.';
      }
    } on PostgrestException catch (e) {
      texto = 'Há registros neste aparelho que não foram enviados. '
          '${mensagemServidor(e)}.';
    } catch (_) {
      final prazo = widget.situacao.prazoAte;
      texto = 'Há registros neste aparelho que não foram enviados. '
          'Conecte-se à internet e tente de novo'
          '${prazo == null ? '' : ' até ${formatarDataHora(prazo)}'}.';
    }
    if (!mounted) return;
    setState(() {
      _ocupado = false;
      _resultado = texto ?? _resultado;
    });
  }

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_person_outlined, size: 56),
                const SizedBox(height: 16),
                Text('Seu acesso foi desativado', style: texto.titleLarge),
                const SizedBox(height: 8),
                Text(
                    'Fale com o administrador da ${widget.situacao.oficina} '
                    'para voltar a usar o app.',
                    textAlign: TextAlign.center),
                const SizedBox(height: 8),
                const SelectableText(
                    'Se você é o administrador, escreva para $emailContato.',
                    textAlign: TextAlign.center),
                if (_resultado != null) ...[
                  const SizedBox(height: 16),
                  Text(_resultado!, textAlign: TextAlign.center),
                ],
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _ocupado
                      ? null
                      : () async {
                          await _entregar();
                          ref.invalidate(perfilProvider);
                        },
                  child: const Text('Tentar de novo'),
                ),
                TextButton(
                    onPressed: _ocupado ? null : () => sair(context, ref),
                    child: const Text('Sair')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
