import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/providers.dart';
import '../../core/util/erros.dart';
import '../../core/ui/seletor.dart';
import 'auth_providers.dart';
import '../conta/excluir_conta_page.dart';
import 'sair.dart';

/// Primeiro acesso: o usuário já tem login, mas ainda não pertence a uma oficina.
/// Ou cria a própria oficina (vira admin) ou entra com o código de um convite.
class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  final _nome = TextEditingController();
  final _oficina = TextEditingController();
  final _codigo = TextEditingController();
  bool _criar = true;
  bool _carregando = false;
  bool _automatico = false;
  String? _mensagem;

  @override
  void initState() {
    super.initState();
    // Cadastro feito na tela "Criar conta": os dados vieram junto com a conta.
    final meta = ref.read(supabaseProvider).auth.currentUser?.userMetadata;
    final cadastro = meta?['cadastro'];
    if (cadastro is Map) {
      _nome.text = '${cadastro['nome'] ?? ''}';
      _criar = cadastro['tipo'] != 'convite';
      _oficina.text = '${cadastro['oficina'] ?? ''}';
      _codigo.text = '${cadastro['codigo'] ?? ''}';
      _automatico = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _confirmar());
    }
  }

  @override
  void dispose() {
    _nome.dispose();
    _oficina.dispose();
    _codigo.dispose();
    super.dispose();
  }

  Future<void> _confirmar() async {
    final nome = _nome.text.trim();
    if (nome.isEmpty) {
      setState(() {
        _mensagem = 'Informe o seu nome.';
        _automatico = false;
      });
      return;
    }
    setState(() {
      _carregando = true;
      _mensagem = null;
    });
    try {
      final client = ref.read(supabaseProvider);
      if (_criar) {
        final oficina = _oficina.text.trim();
        if (oficina.isEmpty) {
          throw const FormatException('Informe o nome da oficina.');
        }
        await client.rpc('criar_oficina',
            params: {'p_nome': oficina, 'p_nome_usuario': nome});
      } else {
        final codigo = _codigo.text.trim();
        if (codigo.isEmpty) {
          throw const FormatException('Informe o código do convite.');
        }
        await client.rpc('aceitar_convite',
            params: {'p_codigo': codigo, 'p_nome': nome});
      }
      ref.invalidate(perfilProvider);
    } on FormatException catch (e) {
      if (mounted) setState(() => _mensagem = e.message);
    } on PostgrestException catch (e) {
      if (mounted) setState(() => _mensagem = mensagemServidor(e));
    } catch (_) {
      if (mounted) {
        setState(() =>
            _mensagem = 'Não foi possível conectar. Verifique a internet.');
      }
    } finally {
      if (mounted) {
        setState(() {
          _carregando = false;
          _automatico = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_automatico) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Configurando a sua conta…'),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bem-vindo ao SysMec'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const ExcluirContaPage(perfil: null))),
              child: const Text('Excluir conta')),
          TextButton(
              onPressed: () => sair(context, ref), child: const Text('Sair'))
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(
                        value: true,
                        label: RotuloSeletor('Criar minha oficina')),
                    ButtonSegment(
                        value: false, label: RotuloSeletor('Tenho um convite')),
                  ],
                  selected: {_criar},
                  onSelectionChanged: (v) => setState(() => _criar = v.first),
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: _nome,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                      labelText: 'Seu nome', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                if (_criar)
                  TextField(
                    controller: _oficina,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                        labelText: 'Nome da oficina',
                        border: OutlineInputBorder()),
                  )
                else
                  TextField(
                    controller: _codigo,
                    decoration: const InputDecoration(
                      labelText: 'Código do convite',
                      border: OutlineInputBorder(),
                    ),
                  ),
                if (_mensagem != null) ...[
                  const SizedBox(height: 12),
                  Text(_mensagem!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _carregando ? null : _confirmar,
                  child: _carregando
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(_criar ? 'Criar oficina' : 'Entrar com convite'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
