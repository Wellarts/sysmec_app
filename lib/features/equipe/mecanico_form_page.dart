import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/armazem.dart';
import '../../core/ui/campos.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../../core/util/mascaras.dart';
import '../auth/perfil.dart';

/// Cadastro de mecânico e da sua regra de comissão.
class MecanicoFormPage extends ConsumerStatefulWidget {
  const MecanicoFormPage({super.key, required this.perfil, this.mecanicoId});

  final Perfil perfil;
  final String? mecanicoId;

  @override
  ConsumerState<MecanicoFormPage> createState() => _MecanicoFormPageState();
}

class _MecanicoFormPageState extends ConsumerState<MecanicoFormPage> {
  final _chave = GlobalKey<FormState>();
  final _nome = TextEditingController();
  final _telefone = TextEditingController();
  final _especialidade = TextEditingController();
  final _maoObra = TextEditingController(text: '0');
  final _pecas = TextEditingController(text: '0');
  final _fixo = TextEditingController();
  bool _ativo = true;
  String? _regraId;
  bool _carregando = true;
  Json _mecanicoAoAbrir = const {};
  Json _regraAoAbrir = const {};

  bool get _novo => widget.mecanicoId == null;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    if (!_novo) {
      final armazem = ref.read(armazemProvider);
      final m = await armazem.obter('mecanicos', widget.mecanicoId!);
      if (m != null) {
        _nome.text = m.str('nome');
        _telefone.text = formatarTelefone(m.str('telefone'));
        _especialidade.text = m.str('especialidade');
        _ativo = m.flag('ativo');
        _mecanicoAoAbrir = _dadosMecanico();
      }
      final regra = ref
          .read(tabelaProvider('comissao_regras'))
          .valueOrNull
          ?.where((r) => r.str('mecanico_id') == widget.mecanicoId)
          .firstOrNull;
      if (regra != null) {
        _regraId = regra.str('id');
        _maoObra.text =
            formatarQuantidade(regra.decimal('percentual_mao_obra'));
        _pecas.text = formatarQuantidade(regra.decimal('percentual_pecas'));
        final fixo = regra.inteiro('valor_fixo_servico_centavos');
        _fixo.text =
            fixo == 0 ? '' : formatarMoeda(fixo).replaceFirst('R\$ ', '');
        _regraAoAbrir = _dadosRegra();
      }
    }
    if (mounted) setState(() => _carregando = false);
  }

  @override
  void dispose() {
    for (final c in [
      _nome,
      _telefone,
      _especialidade,
      _maoObra,
      _pecas,
      _fixo
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _validarPercentual(String? v) =>
      (v == null || v.trim().isEmpty || lerPercentual(v) != null)
          ? null
          : 'Use um valor de 0 a 100';

  /// O que será gravado, conforme está na tela.
  Json _dadosMecanico() => {
        'nome': _nome.text.trim(),
        'telefone': vazioParaNulo(_telefone.text),
        'especialidade': vazioParaNulo(_especialidade.text),
        'ativo': _ativo,
      };

  Json _dadosRegra() => {
        'percentual_mao_obra': lerPercentual(_maoObra.text) ?? 0,
        'percentual_pecas': lerPercentual(_pecas.text) ?? 0,
        'valor_fixo_servico_centavos': lerMoeda(_fixo.text) ?? 0,
      };

  Future<void> _salvar() async {
    if (!_chave.currentState!.validate()) return;
    final armazem = ref.read(armazemProvider);
    final oficinaId = widget.perfil.oficinaId;
    final dadosMecanico = _dadosMecanico();
    final dadosRegra = _dadosRegra();
    await armazem.emLote(() async {
      String mecanicoId;
      if (_novo) {
        mecanicoId = await armazem
            .inserir('mecanicos', {'oficina_id': oficinaId, ...dadosMecanico});
      } else {
        mecanicoId = widget.mecanicoId!;
        await armazem.atualizar('mecanicos', mecanicoId,
            camposAlterados(_mecanicoAoAbrir, dadosMecanico));
      }
      if (_regraId == null) {
        await armazem.inserir('comissao_regras', {
          'oficina_id': oficinaId,
          'mecanico_id': mecanicoId,
          ...dadosRegra,
        });
      } else {
        await armazem.atualizar('comissao_regras', _regraId!,
            camposAlterados(_regraAoAbrir, dadosRegra));
      }
    });
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_novo ? 'Novo mecânico' : 'Mecânico')),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : Form(
              autovalidateMode: AutovalidateMode.onUserInteractionIfError,
              key: _chave,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  CampoTexto(
                      controlador: _nome, rotulo: 'Nome', obrigatorio: true),
                  CampoTexto(
                      controlador: _telefone,
                      rotulo: 'Telefone',
                      dica: '(00) 00000-0000',
                      teclado: TextInputType.phone,
                      formatadores: [telefoneFormatter],
                      validador: validarTelefone),
                  CampoTexto(
                      controlador: _especialidade, rotulo: 'Especialidade'),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Ativo'),
                    value: _ativo,
                    onChanged: (v) => setState(() => _ativo = v),
                  ),
                  const TituloSecao('Regra de comissão'),
                  CampoTexto(
                    controlador: _maoObra,
                    rotulo: '% sobre mão de obra',
                    teclado:
                        const TextInputType.numberWithOptions(decimal: true),
                    validador: _validarPercentual,
                  ),
                  CampoTexto(
                    controlador: _pecas,
                    rotulo: '% sobre peças',
                    teclado:
                        const TextInputType.numberWithOptions(decimal: true),
                    validador: _validarPercentual,
                  ),
                  CampoMoeda(
                      controlador: _fixo,
                      rotulo: 'Valor fixo por serviço (opcional)'),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                        onPressed: _salvar, child: const Text('Salvar')),
                  ),
                ],
              ),
            ),
    );
  }
}
