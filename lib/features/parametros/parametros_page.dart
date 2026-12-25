import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/tema.dart';
import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/providers.dart';
import '../../core/sync/sync_providers.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/selecionar.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../../core/util/mascaras.dart';
import '../auth/perfil.dart';

const _rotulosGrupo = {
  'comissoes': 'Comissões',
  'os': 'Ordens de serviço',
  'estoque': 'Estoque',
  'financeiro': 'Financeiro',
  'lembretes': 'Lembretes',
  'vendas': 'Vendas de balcão',
  'usuarios': 'Usuários',
};

/// Parâmetros da oficina (somente admin) e dados que aparecem nos comprovantes.
class ParametrosPage extends ConsumerWidget {
  const ParametrosPage({super.key, required this.perfil});

  final Perfil perfil;

  String _exibir(Json p) {
    final valor = p.str('valor');
    return switch (p.str('tipo')) {
      'booleano' => valor == 'true' ? 'Sim' : 'Não',
      'moeda' => formatarMoeda(int.tryParse(valor) ?? 0),
      _ => valor,
    };
  }

  /// Altera direto no servidor, que valida o valor (tipo e opções permitidas).
  Future<void> _gravar(
      BuildContext context, WidgetRef ref, Json p, String valor) async {
    try {
      await ref
          .read(supabaseProvider)
          .from('parametros')
          .update({'valor': valor}).eq('id', p.str('id'));
      await ref
          .read(armazemProvider)
          .atualizarLocal('parametros', p.str('id'), {'valor': valor});
      ref.read(syncEngineProvider).sincronizar();
    } on PostgrestException catch (e) {
      if (context.mounted) avisar(context, e.message);
    } catch (_) {
      if (context.mounted)
        avisar(context, 'Sem conexão: alterar parâmetros exige internet.');
    }
  }

  Future<void> _editar(BuildContext context, WidgetRef ref, Json p) async {
    final tipo = p.str('tipo');
    if (tipo == 'opcao') {
      final opcoes =
          (p['opcoes'] as List?)?.map((e) => e.toString()).toList() ??
              const <String>[];
      final novo = await escolher<String>(
        context,
        titulo: p.str('descricao', p.str('chave')),
        opcoes: [for (final o in opcoes) Opcao(o, o)],
      );
      if (novo != null && context.mounted) await _gravar(context, ref, p, novo);
      return;
    }

    final controlador = TextEditingController(
      text: tipo == 'moeda'
          ? formatarMoeda(int.tryParse(p.str('valor')) ?? 0)
              .replaceFirst('R\$ ', '')
          : p.str('valor'),
    );
    final novo = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(p.str('descricao', p.str('chave'))),
        content: TextField(
          controller: controlador,
          autofocus: true,
          keyboardType: tipo == 'texto'
              ? TextInputType.text
              : const TextInputType.numberWithOptions(decimal: true),
          decoration: decoracaoCampo(ctx, 'Valor'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar')),
          FilledButton(
            onPressed: () {
              final t = controlador.text.trim();
              if (tipo == 'moeda') {
                final c = lerMoeda(t);
                if (c == null) return;
                Navigator.pop(ctx, c.toString());
              } else if (tipo == 'numero') {
                final n = lerNumeroComSinal(t);
                if (n == null) return;
                Navigator.pop(
                    ctx,
                    n == n.truncateToDouble()
                        ? n.toInt().toString()
                        : n.toString());
              } else {
                if (t.isEmpty) return;
                Navigator.pop(ctx, t);
              }
            },
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (novo != null && context.mounted) await _gravar(context, ref, p, novo);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parametros = lerTabela(ref, 'parametros');
    final oficina = lerOficina(ref);
    final texto = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;

    final grupos = <String, List<Json>>{};
    for (final p in parametros) {
      grupos.putIfAbsent(p.str('grupo'), () => []).add(p);
    }
    final chaves = grupos.keys.toList()..sort();

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: double.infinity),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            Cartao(
              child: Row(
                children: [
                  const Icon(Icons.store_outlined),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            oficina?.str('nome', 'Minha oficina') ??
                                'Minha oficina',
                            style: texto.titleMedium),
                        Text(
                          'Estes dados aparecem nos comprovantes e orçamentos.',
                          style: texto.bodySmall
                              ?.copyWith(color: esquema.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: oficina == null
                        ? null
                        : () => showModalBottomSheet<void>(
                              context: context,
                              isScrollControlled: true,
                              showDragHandle: true,
                              builder: (_) => _OficinaSheet(oficina: oficina),
                            ),
                    child: const Text('Editar'),
                  ),
                ],
              ),
            ),
            const TituloSecao('Regras da oficina'),
            if (parametros.isEmpty)
              const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('Aguardando sincronização dos parâmetros...')),
            for (final g in chaves)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Cartao(
                  padding: EdgeInsets.zero,
                  child: ExpansionTile(
                    shape: const Border(),
                    collapsedShape: const Border(),
                    title: Text(_rotulosGrupo[g] ?? g, style: texto.titleSmall),
                    children: [
                      for (final p in (grupos[g]!
                        ..sort((a, b) =>
                            a.str('chave').compareTo(b.str('chave')))))
                        ListTile(
                          title: Text(p.str('descricao', p.str('chave'))),
                          subtitle:
                              Text(p.str('chave'), style: texto.bodySmall),
                          trailing: p.str('tipo') == 'booleano'
                              ? Switch(
                                  value: p.str('valor') == 'true',
                                  onChanged: (v) => _gravar(
                                      context, ref, p, v ? 'true' : 'false'),
                                )
                              : Text(_exibir(p), style: texto.titleSmall),
                          onTap: p.str('tipo') == 'booleano'
                              ? null
                              : () => _editar(context, ref, p),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _OficinaSheet extends ConsumerStatefulWidget {
  const _OficinaSheet({required this.oficina});

  final Json oficina;

  @override
  ConsumerState<_OficinaSheet> createState() => _OficinaSheetState();
}

class _OficinaSheetState extends ConsumerState<_OficinaSheet> {
  final _chave = GlobalKey<FormState>();
  late final _nome = TextEditingController(text: widget.oficina.str('nome'));
  late final _documento =
      TextEditingController(
          text: formatarCpfCnpj(widget.oficina.str('documento')));
  late final _telefone =
      TextEditingController(
          text: formatarTelefone(widget.oficina.str('telefone')));
  late final _endereco =
      TextEditingController(text: widget.oficina.str('endereco'));

  @override
  void dispose() {
    for (final c in [_nome, _documento, _telefone, _endereco]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _salvar() async {
    if (!_chave.currentState!.validate()) return;
    await ref
        .read(armazemProvider)
        .atualizar('oficinas', widget.oficina.str('id'), {
      'nome': _nome.text.trim(),
      'documento': vazioParaNulo(_documento.text),
      'telefone': vazioParaNulo(_telefone.text),
      'endereco': vazioParaNulo(_endereco.text),
    });
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Form(
          key: _chave,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Dados da oficina',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              CampoTexto(controlador: _nome, rotulo: 'Nome', obrigatorio: true),
              CampoTexto(
                  controlador: _documento,
                  rotulo: 'CNPJ ou CPF',
                  dica: '00.000.000/0000-00',
                  teclado: TextInputType.number,
                  formatadores: [cpfCnpjFormatter],
                  validador: validarCpfCnpj),
              CampoTexto(
                  controlador: _telefone,
                  rotulo: 'Telefone',
                  dica: '(00) 00000-0000',
                  teclado: TextInputType.phone,
                  formatadores: [telefoneFormatter],
                  validador: validarTelefone),
              CampoTexto(controlador: _endereco, rotulo: 'Endereço', linhas: 2),
              FilledButton(onPressed: _salvar, child: const Text('Salvar')),
            ],
          ),
        ),
      ),
    );
  }
}
