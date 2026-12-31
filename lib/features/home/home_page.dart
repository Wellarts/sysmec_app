import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/tema_modo.dart';
import '../../core/ui/politica_privacidade.dart';
import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/sync/status_sync.dart';
import '../../core/sync/sync_providers.dart';
import '../assinatura/faixa_assinatura.dart';
import '../conta/excluir_conta_page.dart';
import '../conta/faixa_exclusao.dart';
import '../auth/perfil.dart';
import '../auth/alterar_senha_page.dart';
import '../auth/sair.dart';
import '../../core/util/versao.dart';
import '../ordens_servico/os_detalhe_page.dart';
import '../ordens_servico/os_form_page.dart';
import '../vendas/venda_nova_page.dart';
import 'inicio_page.dart';
import 'modulos.dart';

class _Destino {
  const _Destino(this.icone, this.rotulo);
  final IconData icone;
  final String rotulo;
}

/// Largura do menu lateral aberto. Acompanha o tamanho da letra do computador,
/// para não cortar os nomes, sem passar de 40% da janela.
double larguraMenuAberto(TextScaler letra, double janela) =>
    (88 + letra.scale(156)).clamp(244.0, math.max(244.0, janela * 0.4));

/// Estrutura principal do app, adaptada ao tamanho da tela:
///  * telas largas (desktop/tablet): menu lateral que o usuário recolhe ou expande;
///  * telas estreitas (celular): menu em gaveta + barra de navegação inferior.
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  static const _larguraDesktop = 840.0;

  final _chave = GlobalKey<ScaffoldState>();
  int _indice = 0; // 0 = Início; 1.. = módulos prontos, na ordem de _prontos
  bool _expandido = true; // menu lateral expandido (rótulos visíveis)

  bool _mecanicoVende = false;
  late List<Modulo> _todos = modulosPara(widget.perfil.funcao);

  List<Modulo> get _prontos => _todos.where((m) => m.pronto).toList();
  List<Modulo> get _emBreve => _todos.where((m) => !m.pronto).toList();
  List<_Destino> get _destinos => [
    const _Destino(Icons.home_outlined, 'Início'),
    for (final m in _prontos) _Destino(m.icone, m.titulo),
  ];

  bool get _podeVender =>
      widget.perfil.funcao != Funcao.mecanico || _mecanicoVende;

  /// O administrador pode ligar ou desligar as vendas do mecânico com o app
  /// aberto: refaz o menu e mantém a tela atual.
  void _atualizarModulos(bool mecanicoVende) {
    if (mecanicoVende == _mecanicoVende) return;
    final atual = _indice == 0 ? null : _prontos[_indice - 1];
    _mecanicoVende = mecanicoVende;
    _todos =
        modulosPara(widget.perfil.funcao, mecanicoVende: mecanicoVende);
    _indice = atual == null ? 0 : _prontos.indexOf(atual) + 1;
  }

  void _ir(int indice) => setState(() => _indice = indice);

  void _abrirModulo(Modulo modulo) {
    final i = _prontos.indexOf(modulo);
    if (i >= 0) {
      _ir(i + 1);
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('${modulo.titulo}: em breve')));
    }
  }

  Future<void> _novaOs() async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => OsFormPage(perfil: widget.perfil)),
    );
    if (id != null && mounted) {
      Navigator.of(context).push(
        MaterialPageRoute(
            builder: (_) => OsDetalhePage(perfil: widget.perfil, osId: id)),
      );
    }
  }

  void _novaVenda() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => VendaNovaPage(perfil: widget.perfil)),
    );
  }

  Widget _conteudo() {
    final assinatura = _prontos.indexWhere((m) => m.titulo == 'Assinatura');
    return Column(
      children: [
        FaixaExclusao(perfil: widget.perfil, aoTocar: _excluirConta),
        FaixaAssinatura(
          perfil: widget.perfil,
          aoTocar: assinatura < 0 || _indice == assinatura + 1
              ? null
              : () => _ir(assinatura + 1),
        ),
        Expanded(child: _pagina()),
      ],
    );
  }

  Widget _pagina() {
    if (_indice == 0) {
      return InicioPage(
        perfil: widget.perfil,
        modulos: _todos,
        aoAbrirModulo: _abrirModulo,
        aoNovaOs: _novaOs,
        aoNovaVenda:
            _podeVender ? _novaVenda : null,
      );
    }
    return _prontos[_indice - 1].conteudo!(widget.perfil);
  }

  String get _iniciais {
    final partes = widget.perfil.nome.trim().split(RegExp(r'\s+'));
    final primeira = partes.first.isEmpty ? '?' : partes.first[0];
    final ultima = partes.length > 1 ? partes.last[0] : '';
    return (primeira + ultima).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    // Mantém o motor de sincronização ativo enquanto o usuário está logado.
    ref.watch(syncEngineProvider);
    _atualizarModulos(parametroLigado(
        lerTabela(ref, 'parametros'), 'venda.mecanico_pode_vender'));

    final largo = MediaQuery.sizeOf(context).width >= _larguraDesktop;
    final titulo = _indice == 0 ? 'SysMec' : _prontos[_indice - 1].titulo;

    final barra = AppBar(
      automaticallyImplyLeading: false,
      leading: largo
          ? null
          : IconButton(
              icon: const Icon(Icons.menu),
              tooltip: 'Menu',
              onPressed: () => _chave.currentState?.openDrawer(),
            ),
      // Encolhe com letra grande, em vez de cortar o nome da tela.
      title: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(titulo,
            style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
      centerTitle: false,
      actions: const [StatusSync(), SizedBox(width: 4)],
    );

    if (largo) {
      return Scaffold(
        key: _chave,
        appBar: barra,
        body: Row(
          children: [
            _menuLateral(),
            const VerticalDivider(width: 1),
            Expanded(child: _conteudo()),
          ],
        ),
      );
    }

    return Scaffold(
      key: _chave,
      appBar: barra,
      drawer: _gaveta(),
      body: _conteudo(),
      bottomNavigationBar: _barraInferior(),
    );
  }

  // --- desktop: menu lateral recolhível -----------------------------------

  Widget _menuLateral() {
    final cores = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;
    final letra = MediaQuery.textScalerOf(context);
    final largura = _expandido
        ? larguraMenuAberto(letra, MediaQuery.sizeOf(context).width)
        : 68.0;

    Widget item(IconData icone, String rotulo, VoidCallback aoTocar,
        {bool selecionado = false, Color? cor}) {
      final corTexto = selecionado ? cores.onSecondaryContainer : cor;
      final conteudo = _expandido
          ? Row(children: [
              Icon(icone, size: 22, color: corTexto),
              const SizedBox(width: 14),
              Expanded(
                child: Text(rotulo,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: texto.bodyMedium?.copyWith(
                        color: corTexto,
                        fontWeight:
                            selecionado ? FontWeight.w600 : FontWeight.w500)),
              ),
            ])
          : Center(child: Icon(icone, size: 22, color: corTexto));
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
        child: Tooltip(
          message: _expandido ? '' : rotulo,
          child: Material(
            color: selecionado ? cores.secondaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: aoTocar,
              child: SizedBox(
                height: math.max(40, letra.scale(20) + 4),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: _expandido ? 14 : 0),
                  child: conteudo,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: largura,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: Row(
              mainAxisAlignment: _expandido
                  ? MainAxisAlignment.start
                  : MainAxisAlignment.center,
              children: [
                IconButton(
                  icon: Icon(_expandido ? Icons.menu_open : Icons.menu),
                  tooltip: _expandido ? 'Recolher menu' : 'Expandir menu',
                  onPressed: () => setState(() => _expandido = !_expandido),
                ),
                if (_expandido) ...[
                  CircleAvatar(radius: 16, child: Text(_iniciais)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.perfil.nome,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: texto.titleSmall),
                        Text(widget.perfil.funcao.rotulo,
                            style: texto.bodySmall),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 4),
              children: [
                for (final (i, d) in _destinos.indexed)
                  item(d.icone, d.rotulo, () => _ir(i),
                      selecionado: i == _indice),
              ],
            ),
          ),
          const Divider(height: 1),
          const SizedBox(height: 4),
          item(Icons.brightness_6_outlined, 'Aparência',
              () => escolherTema(context),
              cor: cores.primary),
          item(Icons.key_outlined, 'Alterar senha', _alterarSenha,
              cor: cores.primary),
          item(Icons.privacy_tip_outlined, 'Privacidade',
              () => abrirPoliticaPrivacidade(context),
              cor: cores.primary),
          item(Icons.person_remove_outlined, 'Excluir conta', _excluirConta,
              cor: cores.primary),
          item(Icons.logout, 'Sair', () => sair(context, ref),
              cor: cores.primary),
          if (_expandido)
            const Padding(
                padding: EdgeInsets.fromLTRB(0, 4, 0, 10),
                child: TextoVersao()),
          if (!_expandido) const SizedBox(height: 10),
        ],
      ),
    );
  }

  void _alterarSenha() => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const AlterarSenhaPage()));

  void _excluirConta() => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ExcluirContaPage(perfil: widget.perfil)));

  // --- celular: gaveta e barra inferior -----------------------------------

  Widget _gaveta() {
    final texto = Theme.of(context).textTheme;
    return NavigationDrawer(
      selectedIndex: _indice,
      onDestinationSelected: (i) {
        _chave.currentState?.closeDrawer();
        _ir(i);
      },
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 24, 16, 16),
          child: Row(
            children: [
              CircleAvatar(radius: 24, child: Text(_iniciais)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.perfil.nome,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: texto.titleMedium),
                    Text(widget.perfil.funcao.rotulo, style: texto.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
        for (final d in _destinos)
          NavigationDrawerDestination(
              icon: Icon(d.icone), label: Text(d.rotulo)),
        if (_emBreve.isNotEmpty) ...[
          const Padding(
              padding: EdgeInsets.fromLTRB(28, 8, 28, 0), child: Divider()),
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 8, 16, 4),
            child: Text('Em breve', style: texto.labelLarge),
          ),
          for (final m in _emBreve)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ListTile(
                enabled: false,
                leading: Icon(m.icone),
                title: Text(m.titulo),
              ),
            ),
        ],
        const Padding(
            padding: EdgeInsets.fromLTRB(28, 8, 28, 0), child: Divider()),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: ListTile(
            leading: const Icon(Icons.brightness_6_outlined),
            title: const Text('Aparência'),
            subtitle: Text(rotuloTema(ref.watch(temaModoProvider))),
            onTap: () {
              _chave.currentState?.closeDrawer();
              escolherTema(context);
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: ListTile(
            leading: const Icon(Icons.key_outlined),
            title: const Text('Alterar senha'),
            onTap: () {
              _chave.currentState?.closeDrawer();
              _alterarSenha();
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('Política de privacidade'),
            onTap: () {
              _chave.currentState?.closeDrawer();
              abrirPoliticaPrivacidade(context);
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: ListTile(
            leading: const Icon(Icons.person_remove_outlined),
            title: const Text('Excluir conta'),
            onTap: () {
              _chave.currentState?.closeDrawer();
              _excluirConta();
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Sair'),
            onTap: () {
              _chave.currentState?.closeDrawer();
              sair(context, ref);
            },
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(28, 8, 28, 16),
          child: TextoVersao(alinhamento: TextAlign.start),
        ),
      ],
    );
  }

  Widget _barraInferior() {
    // Até 3 destinos fixos + "Menu", que abre a gaveta com todos os módulos.
    final fixos = _destinos.take(3).toList();
    final indiceMenu = fixos.length;
    return NavigationBar(
      selectedIndex: _indice < fixos.length ? _indice : indiceMenu,
      onDestinationSelected: (i) {
        if (i == indiceMenu) {
          _chave.currentState?.openDrawer();
        } else {
          _ir(i);
        }
      },
      destinations: [
        for (final d in fixos)
          NavigationDestination(icon: Icon(d.icone), label: d.rotulo),
        const NavigationDestination(
            icon: Icon(Icons.apps_outlined), label: 'Menu'),
      ],
    );
  }
}
