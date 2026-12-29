import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/data/armazem.dart';
import '../../core/providers.dart';
import '../../core/sync/sync_providers.dart';
import '../../core/ui/seletor.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/documento_pdf.dart';
import '../../core/ui/selecionar.dart';
import '../../core/util/busca.dart';
import '../../core/util/calculos.dart';
import '../../core/util/erros.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import 'mecanico_form_page.dart';
import 'senha_usuario.dart';

/// Equipe (somente admin): mecânicos e suas comissões, usuários e convites.
class EquipePage extends ConsumerWidget {
  const EquipePage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: 3,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: double.infinity),
          child: Column(
            children: [
              const TabBar(tabs: [
                Tab(child: RotuloSeletor('Mecânicos')),
                Tab(child: RotuloSeletor('Usuários')),
                Tab(child: RotuloSeletor('Convites')),
              ]),
              Expanded(
                child: TabBarView(
                  children: [
                    _MecanicosTab(perfil: perfil),
                    _UsuariosTab(perfil: perfil),
                    _ConvitesTab(perfil: perfil),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MecanicosTab extends ConsumerWidget {
  const _MecanicosTab({required this.perfil});

  final Perfil perfil;

  void _abrir(BuildContext context, [String? id]) {
    Navigator.of(context).push(
      MaterialPageRoute(
          builder: (_) => MecanicoFormPage(perfil: perfil, mecanicoId: id)),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mecanicos = [...lerTabela(ref, 'mecanicos')]..sort((a, b) =>
        normalizar(a.str('nome')).compareTo(normalizar(b.str('nome'))));
    final regras = {
      for (final r in lerTabela(ref, 'comissao_regras')) r.str('mecanico_id'): r
    };
    final texto = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _abrir(context),
        icon: const Icon(Icons.add),
        label: const Text('Novo mecânico'),
      ),
      body: mecanicos.isEmpty
          ? const EstadoVazio(
              mensagem: 'Nenhum mecânico cadastrado',
              icone: Icons.badge_outlined)
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              itemCount: mecanicos.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final m = mecanicos[i];
                final r = regras[m.str('id')];
                return Cartao(
                  padding: const EdgeInsets.all(14),
                  onTap: () => _abrir(context, m.str('id')),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(m.str('nome'), style: texto.titleMedium),
                            Text(
                              r == null
                                  ? 'Sem regra de comissão'
                                  : 'Mão de obra ${formatarPercentual(r.decimal('percentual_mao_obra'))}'
                                      ' · peças ${formatarPercentual(r.decimal('percentual_pecas'))}',
                              style: texto.bodySmall
                                  ?.copyWith(color: esquema.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      if (!m.flag('ativo')) const Etiqueta('Inativo'),
                      if (m.strN('usuario_id') != null) ...[
                        const SizedBox(width: 6),
                        const Etiqueta('Com login', tom: TomEtiqueta.destaque),
                      ],
                    ],
                  ),
                );
              },
            ),
    );
  }
}

class _UsuariosTab extends ConsumerWidget {
  const _UsuariosTab({required this.perfil});

  final Perfil perfil;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usuarios = [...lerTabela(ref, 'usuarios')]..sort((a, b) =>
        normalizar(a.str('nome')).compareTo(normalizar(b.str('nome'))));
    final texto = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      itemCount: usuarios.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final u = usuarios[i];
        final eu = u.str('id') == perfil.id;
        return Cartao(
          padding: const EdgeInsets.all(14),
          onTap: eu
              ? null
              : () async {
                  final nova = await escolher<String>(
                    context,
                    titulo: 'Função de ${u.str('nome')}',
                    opcoes: [
                      for (final e in rotulosFuncao.entries)
                        Opcao(e.key, e.value)
                    ],
                  );
                  if (nova != null && nova != u.str('funcao')) {
                    await ref
                        .read(armazemProvider)
                        .atualizar('usuarios', u.str('id'), {'funcao': nova});
                  }
                },
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${u.str('nome')}${eu ? ' (você)' : ''}',
                        style: texto.titleMedium),
                    Text(u.str('email'),
                        style: texto.bodySmall
                            ?.copyWith(color: esquema.onSurfaceVariant)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, children: [
                      Etiqueta(
                          rotulosFuncao[u.str('funcao')] ?? u.str('funcao'),
                          tom: TomEtiqueta.destaque),
                      if (u.flag('desativado_por_plano'))
                        const Etiqueta('Inativo pelo plano',
                            tom: TomEtiqueta.alerta),
                    ]),
                  ],
                ),
              ),
              if (!eu)
                IconButton(
                  icon: const Icon(Icons.key_outlined),
                  tooltip: 'Alterar senha',
                  onPressed: () => definirSenhaDeUsuario(context, ref,
                      usuarioId: u.str('id'), nome: u.str('nome')),
                ),
              Switch(
                value: u.flag('ativo'),
                onChanged: eu
                    ? null
                    : (v) => ref
                        .read(armazemProvider)
                        .atualizar('usuarios', u.str('id'), {'ativo': v}),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ConvitesTab extends ConsumerWidget {
  const _ConvitesTab({required this.perfil});

  final Perfil perfil;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agora = DateTime.now();
    final convites = [...lerTabela(ref, 'convites')]..sort((a, b) =>
        (b.data('created_at') ?? agora)
            .compareTo(a.data('created_at') ?? agora));
    final texto = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (_) => _ConviteSheet(perfil: perfil),
        ),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Novo convite'),
      ),
      body: convites.isEmpty
          ? const EstadoVazio(
              mensagem: 'Nenhum convite criado', icone: Icons.mail_outline)
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              itemCount: convites.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final c = convites[i];
                final usado = c.strN('usado_em') != null;
                final validade = c.data('validade_em');
                final expirado =
                    !usado && validade != null && validade.isBefore(agora);
                final codigo = c.str('codigo');
                return Cartao(
                  padding: const EdgeInsets.all(14),
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: codigo));
                    if (context.mounted) avisar(context, 'Código copiado');
                  },
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                rotulosFuncao[c.str('funcao')] ??
                                    c.str('funcao'),
                                style: texto.titleSmall),
                            Text(
                              codigo.length > 14
                                  ? '${codigo.substring(0, 12)}...'
                                  : codigo,
                              style: texto.bodyMedium
                                  ?.copyWith(fontFamily: 'monospace'),
                            ),
                            Text(
                                'Válido até ${formatarDataIso(c.strN('validade_em'))} · toque para copiar',
                                style: texto.bodySmall?.copyWith(
                                    color: esquema.onSurfaceVariant)),
                          ],
                        ),
                      ),
                      Etiqueta(
                        usado ? 'Usado' : (expirado ? 'Expirado' : 'Aberto'),
                        tom: usado
                            ? TomEtiqueta.sucesso
                            : (expirado
                                ? TomEtiqueta.erro
                                : TomEtiqueta.alerta),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

/// Cria o convite direto no servidor (o código é gerado lá) e mostra o resultado.
class _ConviteSheet extends ConsumerStatefulWidget {
  const _ConviteSheet({required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<_ConviteSheet> createState() => _ConviteSheetState();
}

class _ConviteSheetState extends ConsumerState<_ConviteSheet> {
  final _form = GlobalKey<FormState>();
  String _funcao = 'atendente';
  String? _mecanicoId;
  bool _salvando = false;
  String? _codigo;

  Future<void> _criar() async {
    // Sem o vínculo, o mecânico entra mas não vê as OS nem as comissões dele,
    // e não há como vincular depois.
    if (!_form.currentState!.validate()) return;
    setState(() => _salvando = true);
    try {
      final linha = await ref
          .read(supabaseProvider)
          .from('convites')
          .insert({
            'oficina_id': widget.perfil.oficinaId,
            'funcao': _funcao,
            'modo': 'codigo',
            'mecanico_id': _funcao == 'mecanico' ? _mecanicoId : null,
          })
          .select()
          .single();
      ref.read(syncEngineProvider).sincronizar();
      if (mounted) setState(() => _codigo = linha['codigo'] as String?);
    } on PostgrestException catch (e) {
      if (mounted) avisar(context, mensagemServidor(e));
    } catch (_) {
      if (mounted) {
        avisar(
            context, 'Sem conexão: o convite precisa ser criado com internet.');
      }
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mecanicos = lerTabela(ref, 'mecanicos')
        .where((m) => m.strN('usuario_id') == null && m.flag('ativo'))
        .toList();
    final semMecanico = _funcao == 'mecanico' && mecanicos.isEmpty;
    final texto = Theme.of(context).textTheme;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: _codigo != null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Convite criado', style: texto.titleLarge),
                  const SizedBox(height: 12),
                  SelectableText(_codigo!,
                      style:
                          texto.titleMedium?.copyWith(fontFamily: 'monospace')),
                  const SizedBox(height: 4),
                  const Text('Vale por 7 dias e só pode ser usado uma vez.'),
                  const SizedBox(height: 12),
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: _codigo!));
                      if (context.mounted) avisar(context, 'Código copiado');
                    },
                    icon: const Icon(Icons.copy),
                    label: const Text('Copiar código'),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: () => abrirWhatsapp(
                      texto:
                          'Convite para o SysMec: instale o app, toque em "Criar conta", '
                          'escolha "Tenho convite" e informe o código:\n$_codigo',
                    ),
                    icon: const Icon(Icons.send),
                    label: const Text('Enviar por WhatsApp'),
                  ),
                ],
              )
            : Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Novo convite', style: texto.titleLarge),
                    const SizedBox(height: 12),
                    CampoEscolha<String>(
                      rotulo: 'Função',
                      opcoes: [
                        for (final e in rotulosFuncao.entries)
                          Opcao(e.key, e.value)
                      ],
                      valor: _funcao,
                      aoEscolher: (v) => setState(() => _funcao = v),
                    ),
                    if (semMecanico)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 12),
                        child: Text(
                            'Não há mecânico ativo sem acesso ao app. Cadastre '
                            'o mecânico na aba Mecânicos antes de convidar.'),
                      )
                    else if (_funcao == 'mecanico')
                      CampoEscolha<String>(
                        rotulo: 'Mecânico que vai usar este convite',
                        opcoes: [
                          for (final m in mecanicos)
                            Opcao<String>(m.str('id'), m.str('nome'))
                        ],
                        valor: _mecanicoId,
                        obrigatorio: true,
                        aoEscolher: (v) => setState(() => _mecanicoId = v),
                        aoLimpar: () => setState(() => _mecanicoId = null),
                      ),
                    FilledButton(
                      onPressed: _salvando || semMecanico ? null : _criar,
                      child: _salvando
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text('Criar convite'),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
