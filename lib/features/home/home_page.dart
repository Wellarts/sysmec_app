import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/sync/status_sync.dart';
import '../../core/sync/sync_providers.dart';
import '../auth/perfil.dart';
import '../auth/sair.dart';
import '../clientes/cliente_form_page.dart';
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

  late final List<Modulo> _todos = modulosPara(widget.perfil.funcao);
  late final List<Modulo> _prontos = _todos.where((m) => m.pronto).toList();
  late final List<Modulo> _emBreve = _todos.where((m) => !m.pronto).toList();
  late final List<_Destino> _destinos = [
    const _Destino(Icons.home_outlined, 'Início'),
    for (final m in _prontos) _Destino(m.icone, m.titulo),
  ];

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

  void _novoCliente() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ClienteFormPage(perfil: widget.perfil)),
    );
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
    if (_indice == 0) {
      return InicioPage(
        perfil: widget.perfil,
        modulos: _todos,
        aoAbrirModulo: _abrirModulo,
        aoNovoCliente: _novoCliente,
        aoNovaOs: _novaOs,
        aoNovaVenda:
            widget.perfil.funcao == Funcao.mecanico ? null : _novaVenda,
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
      title: Text(titulo, style: const TextStyle(fontWeight: FontWeight.w700)),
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
    return NavigationRail(
      extended: _expandido,
      minExtendedWidth: 232,
      selectedIndex: _indice,
      onDestinationSelected: _ir,
      leading: Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 8),
        child: Column(
          children: [
            IconButton(
              icon: Icon(_expandido ? Icons.menu_open : Icons.menu),
              tooltip: _expandido ? 'Recolher menu' : 'Expandir menu',
              onPressed: () => setState(() => _expandido = !_expandido),
            ),
            const SizedBox(height: 8),
            CircleAvatar(child: Text(_iniciais)),
            if (_expandido) ...[
              const SizedBox(height: 8),
              Text(widget.perfil.nome,
                  style: Theme.of(context).textTheme.titleSmall),
              Text(widget.perfil.funcao.rotulo,
                  style: Theme.of(context).textTheme.bodySmall),
            ],
          ],
        ),
      ),
      destinations: [
        for (final d in _destinos)
          NavigationRailDestination(icon: Icon(d.icone), label: Text(d.rotulo)),
      ],
      trailing: Expanded(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: _expandido
                ? TextButton.icon(
                    onPressed: () => sair(context, ref),
                    icon: const Icon(Icons.logout),
                    label: const Text('Sair'),
                  )
                : IconButton(
                    icon: const Icon(Icons.logout),
                    tooltip: 'Sair',
                    onPressed: () => sair(context, ref),
                  ),
          ),
        ),
      ),
    );
  }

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
            leading: const Icon(Icons.logout),
            title: const Text('Sair'),
            onTap: () {
              _chave.currentState?.closeDrawer();
              sair(context, ref);
            },
          ),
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
