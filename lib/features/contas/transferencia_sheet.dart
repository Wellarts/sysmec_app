import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/tema.dart';
import '../../core/data/armazem.dart';
import '../../core/data/contas.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/conta.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';

/// Passa dinheiro de uma conta para outra (somente admin).
class TransferenciaSheet extends ConsumerStatefulWidget {
  const TransferenciaSheet({super.key, required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<TransferenciaSheet> createState() => _TransferenciaSheetState();
}

class _TransferenciaSheetState extends ConsumerState<TransferenciaSheet> {
  final _chave = GlobalKey<FormState>();
  final _valor = TextEditingController();
  final _observacao = TextEditingController();
  String? _origemId;
  String? _destinoId;
  DateTime _data = DateTime.now();
  String? _erro;
  bool _salvando = false;

  @override
  void dispose() {
    _valor.dispose();
    _observacao.dispose();
    super.dispose();
  }

  Future<void> _escolherData() async {
    final hoje = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _data,
      firstDate: DateTime(hoje.year - 1),
      lastDate: hoje,
    );
    if (d != null) setState(() => _data = d);
  }

  Future<void> _salvar(Json origem, Json destino, int saldo) async {
    if (!_chave.currentState!.validate()) return;
    if (origem.str('id') == destino.str('id')) {
      return setState(() => _erro = 'Escolha duas contas diferentes.');
    }
    final valor = lerMoeda(_valor.text) ?? 0;
    if (valor <= 0) {
      return setState(() => _erro = 'Informe um valor maior que zero.');
    }
    setState(() => _erro = null);
    final sobra = saldo - valor;
    final ok = await confirmar(context,
        titulo: 'Transferir?',
        mensagem: '${formatarMoeda(valor)} de ${origem.str('nome')} para '
            '${destino.str('nome')}, no dia ${formatarData(_data)}. '
            'Você pode desfazer depois.'
            '${sobra < 0 ? '\n\nAtenção: ${origem.str('nome')} vai ficar com ${formatarMoeda(sobra)}.' : ''}',
        confirmacao: 'Transferir');
    if (!ok || !mounted) return;
    setState(() => _salvando = true);
    final observacao = _observacao.text.trim();
    await ref.read(armazemProvider).inserir('transferencias', {
      'oficina_id': widget.perfil.oficinaId,
      'conta_origem_id': origem.str('id'),
      'conta_destino_id': destino.str('id'),
      'valor_centavos': valor,
      'data': dataSql(_data),
      if (observacao.isNotEmpty) 'observacao': observacao,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
    if (!mounted) return;
    avisar(context, 'Transferência registrada.');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final contas = contasAtivas(lerTabela(ref, 'contas_financeiras'));
    final saldos = saldosPorConta(
        lerTabela(ref, 'lancamentos'), lerTabela(ref, 'transferencias'));
    final texto = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final (origemId, destinoId) =
        contasDaTransferencia(contas, _origemId, _destinoId);
    Json? conta(String? id) =>
        contas.where((c) => c.str('id') == id).firstOrNull;
    final origem = conta(origemId);
    final destino = conta(destinoId);
    final saldo = saldos[origemId] ?? 0;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Form(
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          key: _chave,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Transferir entre contas', style: texto.titleLarge),
              const SizedBox(height: 12),
              CampoConta(
                contas: contas,
                valor: origemId,
                rotulo: 'Sai de',
                aoEscolher: (v) => setState(() {
                  _origemId = v;
                  // Se a conta já era o destino, o destino volta à sugestão.
                  if (v == destinoId) _destinoId = null;
                  _erro = null;
                }),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 12, bottom: 12),
                child: Text('Saldo hoje: ${formatarMoeda(saldo)}',
                    style: texto.bodySmall
                        ?.copyWith(color: esquema.onSurfaceVariant)),
              ),
              CampoConta(
                contas: contas,
                valor: destinoId,
                rotulo: 'Entra em',
                aoEscolher: (v) => setState(() {
                  _origemId = origemId == v ? null : origemId;
                  _destinoId = v;
                  _erro = null;
                }),
              ),
              CampoMoeda(
                  controlador: _valor, rotulo: 'Valor', obrigatorio: true),
              InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: _escolherData,
                child: InputDecorator(
                  decoration:
                      decoracaoCampo(context, 'Data', icone: Icons.event),
                  child: Text(formatarData(_data)),
                ),
              ),
              const SizedBox(height: 12),
              CampoTexto(
                  controlador: _observacao,
                  rotulo: 'Observação (opcional)',
                  capitalizacao: TextCapitalization.sentences),
              if (_erro != null) ...[
                Text(_erro!, style: TextStyle(color: esquema.error)),
                const SizedBox(height: 12),
              ],
              FilledButton(
                onPressed: _salvando || origem == null || destino == null
                    ? null
                    : () => _salvar(origem, destino, saldo),
                child: const Text('Transferir'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
