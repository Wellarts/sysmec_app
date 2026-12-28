import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/providers.dart';
import '../../core/sync/status_sync.dart';
import '../../core/sync/sync_providers.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/util/erros.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../../core/util/revisao.dart';

/// Alterações de usuários desativados que esperam a decisão do administrador,
/// na ordem em que foram feitas.
List<Json> lerAlteracoesParaRevisar(WidgetRef ref) =>
    lerTabela(ref, 'alteracoes_em_revisao')
        .where((a) => a.str('status') == 'pendente')
        .toList()
      ..sort((a, b) => a.str('created_at').compareTo(b.str('created_at')));

class RevisaoAlteracoesPage extends ConsumerStatefulWidget {
  const RevisaoAlteracoesPage({super.key});

  @override
  ConsumerState<RevisaoAlteracoesPage> createState() =>
      _RevisaoAlteracoesPageState();
}

class _RevisaoAlteracoesPageState extends ConsumerState<RevisaoAlteracoesPage> {
  bool _ocupado = false;
  final _erros = <String, String>{};

  /// Resolve em ordem: um item de OS depende da OS, que depende do cliente.
  Future<void> _resolver(List<Json> itens, bool aprovar) async {
    final ok = await confirmar(context,
        titulo: aprovar ? 'Aprovar?' : 'Descartar?',
        mensagem: aprovar
            ? '${itens.length} alteração(ões) serão gravadas no sistema.'
            : '${itens.length} alteração(ões) serão ignoradas. '
                'Isso não pode ser desfeito.',
        confirmacao: aprovar ? 'Aprovar' : 'Descartar');
    if (!ok || !mounted) return;
    setState(() {
      _ocupado = true;
      _erros.clear();
    });
    var feitas = 0;
    var semConexao = false;
    for (final a in itens) {
      try {
        await ref.read(supabaseProvider).rpc<dynamic>('resolver_alteracao',
            params: {
              'p_id': a.str('id'),
              'p_status': aprovar ? 'aprovada' : 'descartada'
            });
        feitas++;
      } on PostgrestException catch (e) {
        _erros[a.str('id')] = mensagemServidor(e);
      } catch (_) {
        semConexao = true;
        break;
      }
    }
    if (!mounted) return;
    await ref.read(syncEngineProvider).sincronizar();
    if (!mounted) return;
    setState(() => _ocupado = false);
    avisar(
        context,
        semConexao
            ? 'Sem conexão: esta ação precisa de internet.'
            : '$feitas ${aprovar ? 'aprovada(s)' : 'descartada(s)'}'
                '${_erros.isEmpty ? '.' : ', ${_erros.length} com problema.'}');
  }

  @override
  Widget build(BuildContext context) {
    final lista = lerAlteracoesParaRevisar(ref);
    final usuarios = porId(lerTabela(ref, 'usuarios'));
    final nomes = <String, String>{
      for (final e in lerClientes(ref).entries) e.key: e.value.nome,
      for (final v in lerTabela(ref, 'veiculos')) v.str('id'): rotuloVeiculo(v),
      for (final p in lerTabela(ref, 'pecas')) p.str('id'): p.str('nome'),
      for (final m in lerTabela(ref, 'mecanicos')) m.str('id'): m.str('nome'),
      for (final c in lerTabela(ref, 'contas_financeiras'))
        c.str('id'): c.str('nome'),
      for (final o in lerTabela(ref, 'ordens_servico'))
        if (o.strN('numero') != null) o.str('id'): 'OS #${o.str('numero')}',
      // Registros que também estão nesta lista e ainda não existem no sistema.
      for (final a in lista)
        if (a.str('operacao') == 'insert' &&
            (a['dados'] as Map)['nome'] != null)
          a.str('registro_id'): '${(a['dados'] as Map)['nome']}',
    };
    final texto = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text('Alterações para conferir (${lista.length})')),
      body: lista.isEmpty
          ? const EstadoVazio(
              mensagem: 'Nada para conferir', icone: Icons.fact_check_outlined)
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                const Text(
                    'Estes registros foram feitos sem internet por alguém que '
                    'depois foi desativado. Eles só entram no sistema se você aprovar.'),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  FilledButton.tonalIcon(
                      onPressed: _ocupado ? null : () => _resolver(lista, true),
                      icon: const Icon(Icons.done_all),
                      label: const Text('Aprovar todas')),
                  OutlinedButton.icon(
                      onPressed:
                          _ocupado ? null : () => _resolver(lista, false),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Descartar todas')),
                ]),
                const SizedBox(height: 12),
                for (final a in lista)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Cartao(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              '${rotulosTabela[a.str('tabela')] ?? 'Registro'} · '
                              '${tipoAlteracao(a)}',
                              style: texto.titleMedium),
                          Text(
                              'De ${usuarios[a.str('usuario_id')]?.str('nome') ?? 'usuário'}'
                              ', enviado em ${formatarDataIso(a.strN('created_at'), hora: true)}',
                              style: texto.bodySmall
                                  ?.copyWith(color: esquema.onSurfaceVariant)),
                          const SizedBox(height: 6),
                          if (a.str('operacao') != 'insert' &&
                              nomes[a.str('registro_id')] != null)
                            Text(nomes[a.str('registro_id')]!),
                          for (final l in resumoAlteracao(a, nomes)) Text(l),
                          if (_erros[a.str('id')] != null)
                            Text(_erros[a.str('id')]!,
                                style: TextStyle(color: esquema.error)),
                          const SizedBox(height: 8),
                          Wrap(spacing: 8, children: [
                            TextButton(
                                onPressed: _ocupado
                                    ? null
                                    : () => _resolver([a], true),
                                child: const Text('Aprovar')),
                            TextButton(
                                onPressed: _ocupado
                                    ? null
                                    : () => _resolver([a], false),
                                child: const Text('Descartar')),
                          ]),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
