import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/armazem.dart';
import '../../core/data/contas.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/selecionar.dart';
import '../../core/util/busca.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import 'transferencia_sheet.dart';

const _iconesTipo = {
  'caixa': Icons.payments_outlined,
  'banco': Icons.account_balance_outlined,
  'maquininha': Icons.credit_card,
};

const _precisaCaixa =
    'A oficina precisa ter ao menos uma conta do tipo Caixa ativa.';

/// Onde o dinheiro da oficina fica, com o saldo de cada lugar (somente admin).
class ContasPage extends ConsumerStatefulWidget {
  const ContasPage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<ContasPage> createState() => _ContasPageState();
}

class _ContasPageState extends ConsumerState<ContasPage> {
  static const _porVez = 10;

  /// Quantas transferências aparecem na lista.
  int _visiveis = _porVez;

  Perfil get perfil => widget.perfil;

  Future<void> _desfazer(Json t, String resumo) async {
    final ok = await confirmar(context,
        titulo: 'Desfazer a transferência?',
        mensagem: '${formatarMoeda(t.inteiro('valor_centavos'))} · $resumo. '
            'O dinheiro volta para a conta de onde saiu.',
        confirmacao: 'Desfazer');
    if (!ok || !mounted) return;
    await ref.read(armazemProvider).excluir('transferencias', t.str('id'));
    if (mounted) avisar(context, 'Transferência desfeita.');
  }

  @override
  Widget build(BuildContext context) {
    final contas = contasOrdenadas(lerTabela(ref, 'contas_financeiras'));
    final transferencias = [...lerTabela(ref, 'transferencias')]..sort((a, b) {
        final dia = b.str('data').compareTo(a.str('data'));
        return dia != 0
            ? dia
            : (b.strN('created_at') ?? '').compareTo(a.strN('created_at') ?? '');
      });
    final saldos =
        saldosPorConta(lerTabela(ref, 'lancamentos'), transferencias);
    final total =
        contas.fold<int>(0, (s, c) => s + (saldos[c.str('id')] ?? 0));
    final nomes = {for (final c in contas) c.str('id'): c.str('nome')};
    final texto = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;

    void abrir([Json? conta]) => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (_) => _ContaSheet(perfil: perfil, conta: conta),
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Total nas contas', style: texto.bodySmall),
                  Text(formatarMoeda(total),
                      style: texto.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w700)),
                ],
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: abrir,
              icon: const Icon(Icons.add),
              label: const Text('Nova conta'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (contas.isEmpty)
          const EstadoVazio(
              mensagem: 'Nenhuma conta',
              icone: Icons.account_balance_outlined),
        for (final c in contas)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Cartao(
              padding: const EdgeInsets.all(14),
              onTap: () => abrir(c),
              child: Row(
                children: [
                  Icon(_iconesTipo[c.str('tipo')], color: esquema.primary),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(c.str('nome'), style: texto.titleSmall),
                        Text(rotulosTipoConta[c.str('tipo')] ?? '',
                            style: texto.bodySmall
                                ?.copyWith(color: esquema.onSurfaceVariant)),
                        if (!c.flag('ativa'))
                          const Padding(
                              padding: EdgeInsets.only(top: 4),
                              child: Etiqueta('Desativada',
                                  tom: TomEtiqueta.alerta)),
                      ],
                    ),
                  ),
                  Text(formatarMoeda(saldos[c.str('id')] ?? 0),
                      style: texto.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: (saldos[c.str('id')] ?? 0) < 0
                              ? esquema.error
                              : null)),
                  const SizedBox(width: 8),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
          ),
        if (contasAtivas(contas).length > 1) ...[
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (_) => TransferenciaSheet(perfil: perfil),
              ),
              icon: const Icon(Icons.swap_horiz),
              label: const Text('Transferir entre contas'),
            ),
          ),
        ],
        const SizedBox(height: 8),
        Text(
          'Ao receber, o app já sugere a conta: dinheiro no Caixa, Pix e boleto '
          'no Banco, cartão na Maquininha. Você pode trocar na hora.',
          style: texto.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
        ),
        if (transferencias.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text('Transferências', style: texto.titleMedium),
          for (final t in transferencias.take(_visiveis))
            _linhaTransferencia(t, nomes),
          if (transferencias.length > _visiveis)
            TextButton(
              onPressed: () => setState(() => _visiveis += _porVez),
              child: const Text('Mostrar mais'),
            ),
        ],
      ],
    );
  }

  Widget _linhaTransferencia(Json t, Map<String, String> nomes) {
    final resumo = '${nomes[t.str('conta_origem_id')] ?? 'Conta'} para '
        '${nomes[t.str('conta_destino_id')] ?? 'Conta'}';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.swap_horiz),
      title: Text(resumo),
      subtitle: Text([
        formatarDataIso(t.strN('data')),
        if (t.strN('observacao') != null) t.str('observacao'),
      ].join(' · ')),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(formatarMoeda(t.inteiro('valor_centavos')),
              style: Theme.of(context).textTheme.titleSmall),
          IconButton(
            tooltip: 'Desfazer transferência',
            icon: const Icon(Icons.undo),
            onPressed: () => _desfazer(t, resumo),
          ),
        ],
      ),
    );
  }
}

class _ContaSheet extends ConsumerStatefulWidget {
  const _ContaSheet({required this.perfil, this.conta});

  final Perfil perfil;

  /// null = conta nova.
  final Json? conta;

  @override
  ConsumerState<_ContaSheet> createState() => _ContaSheetState();
}

class _ContaSheetState extends ConsumerState<_ContaSheet> {
  final _chave = GlobalKey<FormState>();
  late final _nome =
      TextEditingController(text: widget.conta?.str('nome') ?? '');
  late final TextEditingController _saldo;
  late String _tipo = widget.conta?.str('tipo') ?? 'banco';
  bool _salvando = false;

  /// Mostrado na própria folha: o aviso do rodapé ficaria atrás dela.
  String? _erro;

  @override
  void initState() {
    super.initState();
    // Os lançamentos já estão carregados: a lista de contas atrás depende deles.
    final valor = _saldoInicial(
            ref.read(tabelaProvider('lancamentos')).valueOrNull ?? const [])
        ?.inteiro('valor_centavos');
    _saldo = TextEditingController(
        text: valor == null
            ? ''
            : formatarMoeda(valor).replaceFirst('R\$ ', ''));
  }

  @override
  void dispose() {
    _nome.dispose();
    _saldo.dispose();
    super.dispose();
  }

  Json? _saldoInicial(List<Json> lancamentos) => lancamentos
      .where((l) =>
          l.str('origem') == origemSaldoInicial &&
          l.str('conta_id') == widget.conta?.str('id'))
      .firstOrNull;

  /// É o único Caixa ativo? Dele saem as devoluções, então precisa existir.
  bool _unicoCaixa(List<Json> contas) =>
      widget.conta?.str('tipo') == 'caixa' &&
      widget.conta!.flag('ativa') &&
      contas
              .where((c) => c.flag('ativa') && c.str('tipo') == 'caixa')
              .length <
          2;

  Future<void> _salvar(List<Json> contas, List<Json> lancamentos) async {
    if (!_chave.currentState!.validate()) return;
    final nome = _nome.text.trim();
    final id = widget.conta?.str('id');
    if (_tipo != 'caixa' && _unicoCaixa(contas)) {
      return setState(() => _erro = _precisaCaixa);
    }
    final digitado = _saldo.text.trim();
    final valor = digitado.isEmpty ? 0 : lerMoeda(digitado);
    if (valor == null) {
      return setState(() => _erro = 'Saldo inicial inválido.');
    }

    setState(() => _salvando = true);
    final armazem = ref.read(armazemProvider);
    final inicial = _saldoInicial(lancamentos);
    await armazem.emLote(() async {
      var contaId = id;
      if (contaId == null) {
        contaId = await armazem.inserir('contas_financeiras', {
          'oficina_id': widget.perfil.oficinaId,
          'nome': nome,
          'tipo': _tipo,
          'ativa': true,
          'created_at': DateTime.now().toUtc().toIso8601String(),
        });
      } else if (nome != widget.conta!.str('nome') ||
          _tipo != widget.conta!.str('tipo')) {
        await armazem.atualizar(
            'contas_financeiras', contaId, {'nome': nome, 'tipo': _tipo});
      }
      if (inicial != null && valor == 0) {
        await armazem.excluir('lancamentos', inicial.str('id'));
      } else if (inicial != null) {
        if (valor != inicial.inteiro('valor_centavos')) {
          await armazem.atualizar('lancamentos', inicial.str('id'),
              {'valor_centavos': valor, 'tipo': 'entrada'});
        }
      } else if (valor > 0) {
        // Vale desde o primeiro movimento, para os fechamentos antigos baterem.
        final datas = [
          dataSql(DateTime.now()),
          for (final l in lancamentos)
            if (l.str('conta_id') == contaId &&
                l.strN('data_realizada') != null)
              l.str('data_realizada')
        ]..sort();
        await armazem.inserir('lancamentos', {
          'oficina_id': widget.perfil.oficinaId,
          'tipo': 'entrada',
          'conta_id': contaId,
          'categoria': origemSaldoInicial,
          'descricao': 'Saldo inicial',
          'valor_centavos': valor,
          'data_prevista': datas.first,
          'data_realizada': datas.first,
          'origem': origemSaldoInicial,
        });
      }
    });
    if (!mounted) return;
    avisar(context, 'Conta salva.');
    Navigator.of(context).pop();
  }

  Future<void> _ativar(bool ativa, List<Json> contas, int saldo) async {
    if (!ativa && _unicoCaixa(contas)) {
      return setState(() => _erro = _precisaCaixa);
    }
    final ok = await confirmar(context,
        titulo: ativa ? 'Reativar a conta?' : 'Desativar a conta?',
        mensagem: ativa
            ? 'Ela volta a aparecer ao receber e pagar.'
            : 'Ela deixa de aparecer ao receber e pagar. O histórico continua '
                'guardado e dá para reativar depois.'
                '${saldo == 0 ? '' : '\n\nEla ainda tem ${formatarMoeda(saldo)}.'}',
        confirmacao: ativa ? 'Reativar' : 'Desativar');
    if (!ok || !mounted) return;
    await ref.read(armazemProvider).atualizar(
        'contas_financeiras', widget.conta!.str('id'), {'ativa': ativa});
    if (!mounted) return;
    avisar(context, ativa ? 'Conta reativada.' : 'Conta desativada.');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final contas = lerTabela(ref, 'contas_financeiras');
    final lancamentos = lerTabela(ref, 'lancamentos');
    final transferencias = lerTabela(ref, 'transferencias');
    final conta = widget.conta;
    final ativa = conta?.flag('ativa') ?? true;
    final texto = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;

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
              Text(conta == null ? 'Nova conta' : 'Editar conta',
                  style: texto.titleLarge),
              const SizedBox(height: 12),
              CampoTexto(
                  controlador: _nome,
                  rotulo: 'Nome da conta',
                  dica: 'Ex.: Banco do Brasil, Maquininha',
                  obrigatorio: true,
                  validador: (v) {
                    final nome = normalizar((v ?? '').trim());
                    if (nome.isEmpty) return 'Informe o nome da conta';
                    return contas.any((c) =>
                            c.str('id') != conta?.str('id') &&
                            normalizar(c.str('nome')) == nome)
                        ? 'Já existe uma conta com esse nome'
                        : null;
                  }),
              CampoEscolha<String>(
                rotulo: 'Tipo',
                icone: _iconesTipo[_tipo],
                opcoes: [
                  for (final e in rotulosTipoConta.entries)
                    Opcao<String>(e.key, e.value)
                ],
                valor: _tipo,
                aoEscolher: (v) => setState(() {
                  _tipo = v;
                  _erro = null;
                }),
              ),
              CampoMoeda(controlador: _saldo, rotulo: 'Saldo inicial (opcional)'),
              Text(
                'Quanto já havia na conta antes de começar a usar o app. '
                'As entradas e saídas registradas somam a partir daí.',
                style:
                    texto.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
              ),
              if (_erro != null) ...[
                const SizedBox(height: 12),
                Text(_erro!, style: TextStyle(color: esquema.error)),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed:
                    _salvando ? null : () => _salvar(contas, lancamentos),
                child: const Text('Salvar conta'),
              ),
              if (conta != null) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => _ativar(
                      !ativa,
                      contas,
                      saldosPorConta(
                              lancamentos, transferencias)[conta.str('id')] ??
                          0),
                  child: Text(ativa ? 'Desativar conta' : 'Reativar conta'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
