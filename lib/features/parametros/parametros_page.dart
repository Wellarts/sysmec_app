import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/tema.dart';
import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/data/fotos.dart';
import '../../core/providers.dart';
import '../../core/sync/sync_providers.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/foto.dart';
import '../../core/ui/selecionar.dart';
import '../../core/util/comprimir_foto.dart';
import '../../core/util/erros.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../../core/util/mascaras.dart';
import '../auth/perfil.dart';
import 'textos_parametros.dart';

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

  static String _titulo(Json p) =>
      textosParametros[p.str('chave')]?.titulo ??
      p.str('descricao', 'Outra regra');

  static String _exibir(Json p) {
    final valor = p.str('valor');
    final texto = textosParametros[p.str('chave')];
    if (p.str('chave') == chaveFormasPagamento) {
      return [
        for (final f in valor.split(',')) texto?.opcoes[f.trim()] ?? f.trim()
      ].join(', ');
    }
    return switch (p.str('tipo')) {
      'booleano' => valor == 'true' ? 'Sim' : 'Não',
      'moeda' => valor == '0'
          ? 'Sem limite'
          : formatarMoeda(int.tryParse(valor) ?? 0),
      'numero' =>
        '${formatarQuantidade(num.tryParse(valor) ?? 0)}${texto?.unidade ?? ''}',
      _ => texto?.opcoes[valor] ?? valor,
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
      if (context.mounted) avisar(context, mensagemServidor(e));
    } catch (_) {
      if (context.mounted) {
        avisar(context, 'Sem conexão: alterar parâmetros exige internet.');
      }
    }
  }

  Future<void> _editar(BuildContext context, WidgetRef ref, Json p) async {
    final tipo = p.str('tipo');
    final texto = textosParametros[p.str('chave')];
    if (p.str('chave') == chaveFormasPagamento) {
      final novo = await showDialog<String>(
        context: context,
        builder: (_) => _FormasPagamentoDialog(
            titulo: _titulo(p),
            formas: texto!.opcoes,
            marcadas: p.str('valor').split(',').map((f) => f.trim()).toSet()),
      );
      if (novo != null && context.mounted) await _gravar(context, ref, p, novo);
      return;
    }
    if (tipo == 'opcao') {
      final opcoes =
          (p['opcoes'] as List?)?.map((e) => e.toString()).toList() ??
              const <String>[];
      final novo = await escolher<String>(
        context,
        titulo: _titulo(p),
        opcoes: [for (final o in opcoes) Opcao(o, texto?.opcoes[o] ?? o)],
      );
      if (novo != null && context.mounted) await _gravar(context, ref, p, novo);
      return;
    }

    final controlador = TextEditingController(
      text: tipo == 'moeda'
          ? formatarMoeda(int.tryParse(p.str('valor')) ?? 0)
              .replaceFirst('R\$ ', '')
          : tipo == 'numero'
              ? formatarQuantidade(num.tryParse(p.str('valor')) ?? 0)
              : p.str('valor'),
    );
    final novo = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_titulo(p)),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (texto != null) ...[
                Text(texto.explicacao),
                const SizedBox(height: 16),
              ],
              TextField(
                controller: controlador,
                autofocus: true,
                keyboardType: tipo == 'texto'
                    ? TextInputType.text
                    : const TextInputType.numberWithOptions(decimal: true),
                decoration: decoracaoCampo(ctx, 'Valor').copyWith(
                    suffixText: texto == null || texto.unidade.isEmpty
                        ? null
                        : texto.unidade.trim()),
              ),
            ],
          ),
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

  Widget? _explicacao(BuildContext context, Json p) {
    final texto = textosParametros[p.str('chave')];
    if (texto == null) return null;
    final estilo = Theme.of(context).textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(texto.explicacao, style: estilo),
        ],
      ),
    );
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
                  if (oficina?.strN('logo_url') case final logo?)
                    _Logo(caminho: logo, largura: 72, altura: 48)
                  else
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
                          'A logo e estes dados aparecem no cabeçalho dos PDFs.',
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
                    // Guarda se está aberto: sem isto, fecha ao sair da tela.
                    key: PageStorageKey('parametros-$g'),
                    shape: const Border(),
                    collapsedShape: const Border(),
                    title: Text(_rotulosGrupo[g] ?? 'Outras regras', style: texto.titleSmall),
                    children: [
                      for (final p in (grupos[g]!
                        ..sort((a, b) =>
                            a.str('chave').compareTo(b.str('chave')))))
                        ListTile(
                          title: Text(_titulo(p)),
                          subtitle: _explicacao(context, p),
                          trailing: p.str('tipo') == 'booleano'
                              ? Switch(
                                  value: p.str('valor') == 'true',
                                  onChanged: (v) => _gravar(
                                      context, ref, p, v ? 'true' : 'false'),
                                )
                              : ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 130),
                                  child: Text(_exibir(p),
                                      textAlign: TextAlign.end,
                                      style: texto.titleSmall),
                                ),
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

/// Escolha das formas de pagamento por caixas de marcar.
class _FormasPagamentoDialog extends StatefulWidget {
  const _FormasPagamentoDialog(
      {required this.titulo, required this.formas, required this.marcadas});

  final String titulo;
  final Map<String, String> formas;
  final Set<String> marcadas;

  @override
  State<_FormasPagamentoDialog> createState() => _FormasPagamentoDialogState();
}

class _FormasPagamentoDialogState extends State<_FormasPagamentoDialog> {
  late final _marcadas = {...widget.marcadas};

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.titulo),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final f in widget.formas.entries)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(f.value),
                value: _marcadas.contains(f.key),
                onChanged: (v) => setState(() =>
                    v! ? _marcadas.add(f.key) : _marcadas.remove(f.key)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar')),
        FilledButton(
          onPressed: _marcadas.isEmpty
              ? null
              : () => Navigator.pop(
                  context,
                  [
                    for (final f in widget.formas.keys)
                      if (_marcadas.contains(f)) f
                  ].join(',')),
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}

/// Logo inteira sobre fundo branco, como sai no papel.
class _Logo extends ConsumerWidget {
  const _Logo(
      {this.bytes, this.caminho, required this.largura, required this.altura});

  final Uint8List? bytes;
  final String? caminho;
  final double largura;
  final double altura;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget imagem(Uint8List b) => Image.memory(b,
        fit: BoxFit.contain, semanticLabel: 'Logo da oficina');
    return Container(
      width: largura,
      height: altura,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: bytes != null
          ? imagem(bytes!)
          : ref.watch(fotoProvider(caminho!)).when(
                data: imagem,
                loading: () => const SizedBox(),
                error: (_, __) => const Icon(Icons.cloud_off_outlined,
                    color: Color(0xFF6B7280)),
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

  late final Json _aoAbrir;

  /// Imagem escolhida agora; só é gravada no Salvar.
  Uint8List? _novaLogo;
  late String? _logo = widget.oficina.strN('logo_url');

  @override
  void initState() {
    super.initState();
    _aoAbrir = _dados();
  }

  @override
  void dispose() {
    for (final c in [_nome, _documento, _telefone, _endereco]) {
      c.dispose();
    }
    super.dispose();
  }

  /// O que será gravado, conforme está na tela.
  Json _dados() => {
        'nome': _nome.text.trim(),
        'documento': vazioParaNulo(_documento.text),
        'telefone': vazioParaNulo(_telefone.text),
        'endereco': vazioParaNulo(_endereco.text),
      };

  Future<void> _escolherLogo() async {
    final bytes = await pedirFoto(context, ref,
        titulo: 'Logo da oficina', tamanho: fotoLogo);
    if (bytes != null && mounted) setState(() => _novaLogo = bytes);
  }

  Future<void> _salvar() async {
    if (!_chave.currentState!.validate()) return;
    final armazem = ref.read(armazemProvider);
    final id = widget.oficina.str('id');
    final nova = _novaLogo;
    final alteracoes = camposAlterados(_aoAbrir, _dados());
    await armazem.emLote(() async {
      if (nova != null) {
        final caminho = novoCaminhoFoto(armazem,
            oficinaId: id, pasta: 'logo', donoId: id);
        await armazem.anexarFoto('oficinas', id, caminho, nova);
        alteracoes['logo_url'] = caminho;
      } else if (_logo != widget.oficina.strN('logo_url')) {
        alteracoes['logo_url'] = null;
      }
      await armazem.atualizar('oficinas', id, alteracoes);
    });
    if (mounted) Navigator.of(context).pop();
  }

  Widget _campoLogo(BuildContext context) {
    final temLogo = _novaLogo != null || _logo != null;
    final tema = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Logo', style: tema.textTheme.titleSmall),
        Text('Aparece no cabeçalho dos PDFs. Prefira fundo branco.',
            style: tema.textTheme.bodySmall
                ?.copyWith(color: tema.colorScheme.onSurfaceVariant)),
        if (temLogo) ...[
          const SizedBox(height: 8),
          _Logo(
              bytes: _novaLogo, caminho: _logo, largura: 180, altura: 96),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _escolherLogo,
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: Text(temLogo ? 'Trocar logo' : 'Escolher logo'),
            ),
            if (temLogo)
              TextButton.icon(
                onPressed: () => setState(() => _novaLogo = _logo = null),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Tirar logo'),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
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
              Text('Dados da oficina',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              _campoLogo(context),
              const SizedBox(height: 16),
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
