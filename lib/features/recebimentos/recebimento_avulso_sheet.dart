import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/tema.dart';
import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/data/contas.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/conta.dart';
import '../../core/ui/selecionar.dart';
import '../../core/util/calculos.dart';
import '../../core/util/formatos.dart';
import '../auth/perfil.dart';
import '../../core/ui/seletor.dart';

/// Lança um recebimento sem OS nem venda, único ou parcelado.
class RecebimentoAvulsoSheet extends ConsumerStatefulWidget {
  const RecebimentoAvulsoSheet({super.key, required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<RecebimentoAvulsoSheet> createState() =>
      _RecebimentoAvulsoSheetState();
}

class _RecebimentoAvulsoSheetState
    extends ConsumerState<RecebimentoAvulsoSheet> {
  final _chave = GlobalKey<FormState>();
  final _descricao = TextEditingController();
  final _valor = TextEditingController();
  final _taxa = TextEditingController();
  final _parcelas = TextEditingController(text: '2');
  bool _parcelado = false;
  String? _escolhida;
  String? _clienteId;
  String? _contaId;
  DateTime _vencimento = DateTime.now();

  /// Único: o valor todo já entrou. Parcelado: a primeira parcela já entrou.
  bool _jaRecebido = false;
  bool _salvando = false;

  @override
  void dispose() {
    for (final c in [_descricao, _valor, _taxa, _parcelas]) {
      c.dispose();
    }
    super.dispose();
  }

  int get _quantidade =>
      _parcelado ? int.tryParse(_parcelas.text.trim()) ?? 0 : 1;

  Future<void> _data() async {
    final hoje = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _vencimento,
      firstDate: DateTime(hoje.year - 1),
      lastDate: DateTime(hoje.year + 6),
    );
    if (d != null) setState(() => _vencimento = d);
  }

  Future<void> _salvar(String forma, String? conta) async {
    if (!_chave.currentState!.validate()) return;
    final valor = lerMoeda(_valor.text) ?? 0;
    final total = _quantidade;
    final recebido = _jaRecebido && forma != 'fiado';
    final cartao = forma == 'credito' || forma == 'debito';
    final taxa = !_parcelado && cartao ? lerMoeda(_taxa.text) ?? 0 : 0;
    if (valor <= 0) {
      return avisar(context, 'Informe um valor maior que zero.');
    }
    if (valor < total) {
      return avisar(context, 'O valor é pequeno demais para $total parcelas.');
    }
    if (taxa >= valor) {
      return avisar(context, 'A taxa precisa ser menor que o valor.');
    }
    if (forma == 'fiado' && _clienteId == null) {
      return avisar(context, 'Recebimento no fiado exige cliente.');
    }

    setState(() => _salvando = true);
    final valores = dividirParcelas(valor, total);
    final hoje = dataSql(DateTime.now());
    final armazem = ref.read(armazemProvider);
    await armazem.emLote(() async {
      for (var i = 0; i < total; i++) {
        final entrou = recebido && i == 0;
        await armazem.inserir('recebimentos', {
          'oficina_id': widget.perfil.oficinaId,
          'cliente_id': _clienteId,
          'descricao': _descricao.text.trim(),
          'forma': forma,
          'valor_centavos': valores[i],
          'taxa_centavos': taxa,
          'data_prevista': !_parcelado && entrou
              ? hoje
              : dataSql(somarMeses(_vencimento, i)),
          if (entrou) 'data_recebimento': hoje,
          if (entrou && conta != null) 'conta_id': conta,
          'status': entrou ? 'recebido' : 'pendente',
          if (_parcelado) 'parcela_numero': i + 1,
          if (_parcelado) 'parcelas_total': total,
        });
      }
    });
    if (!mounted) return;
    avisar(context,
        _parcelado ? '$total parcelas lançadas.' : 'Recebimento lançado.');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final formas = formasAceitas(lerTabela(ref, 'parametros'));
    final forma = _escolhida ?? (formas.contains('pix') ? 'pix' : formas.first);
    final contas = contasAtivas(lerTabela(ref, 'contas_financeiras'));
    final conta = _contaId ?? contaPadrao(contas, forma);
    final clientes = lerClientes(ref);
    final texto = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final valor = lerMoeda(_valor.text) ?? 0;
    final n = _quantidade;
    final mostraData = _parcelado || !_jaRecebido || forma == 'fiado';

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
              Text('Novo recebimento avulso', style: texto.titleLarge),
              const SizedBox(height: 4),
              Text('Para valores que não vêm de uma OS nem de uma venda.',
                  style: texto.bodySmall
                      ?.copyWith(color: esquema.onSurfaceVariant)),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: RotuloSeletor('Único')),
                  ButtonSegment(value: true, label: RotuloSeletor('Parcelado')),
                ],
                selected: {_parcelado},
                onSelectionChanged: (s) => setState(() {
                  _parcelado = s.first;
                  _jaRecebido = false;
                }),
              ),
              const SizedBox(height: 12),
              CampoTexto(
                  controlador: _descricao,
                  rotulo: 'Descrição',
                  dica: 'Ex.: venda de sucata, aluguel do box',
                  obrigatorio: true),
              CampoEscolha<String>(
                rotulo: 'Cliente (opcional)',
                icone: Icons.person_outline,
                opcoes: [
                  for (final c in clientes.values) Opcao<String>(c.id, c.nome)
                ],
                valor: _clienteId,
                aoEscolher: (v) => setState(() => _clienteId = v),
                aoLimpar: () => setState(() => _clienteId = null),
              ),
              CampoMoeda(
                  controlador: _valor,
                  rotulo: _parcelado ? 'Valor total' : 'Valor',
                  obrigatorio: true,
                  aoMudar: (_) => setState(() {})),
              if (_parcelado)
                CampoTexto(
                  controlador: _parcelas,
                  rotulo: 'Número de parcelas',
                  teclado: TextInputType.number,
                  formatadores: [FilteringTextInputFormatter.digitsOnly],
                  validador: (v) {
                    final q = int.tryParse((v ?? '').trim());
                    return q == null || q < 2 || q > 60
                        ? 'Informe de 2 a 60'
                        : null;
                  },
                  aoMudar: (_) => setState(() {}),
                ),
              CampoEscolha<String>(
                rotulo: 'Forma de pagamento',
                icone: Icons.payments_outlined,
                obrigatorio: true,
                opcoes: [for (final f in formas) Opcao(f, rotulosForma[f]!)],
                valor: forma,
                aoEscolher: (v) => setState(() {
                  _escolhida = v;
                  _contaId = null;
                }),
              ),
              if (!_parcelado && (forma == 'credito' || forma == 'debito'))
                CampoMoeda(
                    controlador: _taxa,
                    rotulo: 'Taxa da maquininha (opcional)'),
              if (forma != 'fiado')
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(_parcelado
                      ? 'Primeira parcela já recebida'
                      : 'Já recebido'),
                  subtitle: const Text('Entra na conta hoje'),
                  value: _jaRecebido,
                  onChanged: (v) => setState(() => _jaRecebido = v),
                ),
              if (_jaRecebido && forma != 'fiado')
                CampoConta(
                  contas: contas,
                  valor: conta,
                  rotulo: 'Entrou em qual conta?',
                  aoEscolher: (v) => setState(() => _contaId = v),
                ),
              if (mostraData)
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: _data,
                  child: InputDecorator(
                    decoration: decoracaoCampo(context,
                        _parcelado ? 'Primeiro vencimento' : 'Vencimento',
                        icone: Icons.event),
                    child: Text(formatarData(_vencimento)),
                  ),
                ),
              if (_parcelado && n >= 2 && valor >= n)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                      '$n parcelas de ${formatarMoeda(valor ~/ n)}'
                      '${valor % n == 0 ? '' : ' (sobras de centavos nas primeiras)'}'
                      ', todo mês no mesmo dia.',
                      style: texto.bodySmall
                          ?.copyWith(color: esquema.onSurfaceVariant)),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _salvando ? null : () => _salvar(forma, conta),
                child:
                    Text(_parcelado ? 'Lançar parcelas' : 'Lançar recebimento'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
