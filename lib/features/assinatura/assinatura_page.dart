import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/armazem.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/util/assinatura.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import 'faixa_assinatura.dart';

/// Os preços só aparecem no computador. Google e Apple têm regras para o app que
/// mostra o preço de uma assinatura vendida fora da loja.
bool mostraPrecos(TargetPlatform plataforma) => switch (plataforma) {
      TargetPlatform.android || TargetPlatform.iOS => false,
      _ => true,
    };

/// Assinatura da oficina (somente admin): plano, validade, usuários e os planos.
/// Só mostra: a contratação e o pagamento são feitos fora do app.
class AssinaturaPage extends ConsumerWidget {
  const AssinaturaPage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final assinatura = lerAssinatura(ref);
    final planos = [...lerTabela(ref, 'planos')]
      ..sort((a, b) => a.inteiro('ordem').compareTo(b.inteiro('ordem')));
    if (assinatura == null || planos.isEmpty) {
      return const EstadoVazio(
          mensagem: 'Os dados da assinatura ainda não chegaram.\n'
              'Conecte-se à internet para sincronizar.',
          icone: Icons.workspace_premium_outlined);
    }
    final ativos =
        lerTabela(ref, 'usuarios').where((u) => u.flag('ativo')).length;
    final precos = mostraPrecos(defaultTargetPlatform);
    final texto = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        _Atual(
          assinatura: assinatura,
          plano:
              planos.where((p) => p.str('id') == assinatura.planoId).firstOrNull,
          ativos: ativos,
        ),
        const SizedBox(height: 20),
        Text('Planos',
            style: texto.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        const Text('Todos têm os mesmos recursos. Muda o número de usuários.'),
        const SizedBox(height: 12),
        for (final p in planos) ...[
          _Plano(
              plano: p,
              atual: p.str('id') == assinatura.planoId,
              precos: precos),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 8),
        const Text(
            'Para contratar, renovar ou mudar de plano, fale com a equipe do '
            'SysMec. Antes de ir para um plano menor, desative em "Mecânicos e '
            'usuários" quem não vai continuar.'),
      ],
    );
  }
}

class _Atual extends StatelessWidget {
  const _Atual(
      {required this.assinatura, required this.plano, required this.ativos});

  final Assinatura assinatura;
  final Json? plano;
  final int ativos;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    final situacao = assinatura.situacao(DateTime.now());
    final validade = formatarData(assinatura.validaAte);
    final suspensao = formatarData(assinatura.suspensaEm);
    final (rotulo, tom, prazo) = switch (situacao) {
      SituacaoAssinatura.teste => (
          'Período de teste',
          TomEtiqueta.destaque,
          'Teste até $validade'
        ),
      SituacaoAssinatura.emDia => (
          'Em dia',
          TomEtiqueta.sucesso,
          '${assinatura.anual ? 'Plano anual' : 'Plano mensal'}, válido até $validade'
        ),
      SituacaoAssinatura.atrasada => (
          'Vencida',
          TomEtiqueta.alerta,
          'Venceu em $validade. A partir de $suspensao, só consulta'
        ),
      SituacaoAssinatura.suspensa => (
          'Suspensa',
          TomEtiqueta.erro,
          '${assinatura.teste ? 'O teste terminou' : 'Venceu'} em $validade. '
              'Você ainda consulta e exporta tudo. O que faltava enviar '
              'continua guardado no aparelho'
        ),
    };
    final maximo = plano?.inteiro('max_usuarios');
    return Cartao(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(plano?.str('nome') ?? 'Seu plano',
                  style: texto.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w600)),
              Etiqueta(rotulo, tom: tom),
            ],
          ),
          const SizedBox(height: 8),
          Text('$prazo.'),
          if (maximo != null) ...[
            const SizedBox(height: 4),
            Text('$ativos de $maximo usuários ativos.'),
          ],
        ],
      ),
    );
  }
}

class _Plano extends StatelessWidget {
  const _Plano(
      {required this.plano, required this.atual, required this.precos});

  final Json plano;
  final bool atual;
  final bool precos;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    return Cartao(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(plano.str('nome'), style: texto.titleMedium),
              if (atual) const Etiqueta('Seu plano', tom: TomEtiqueta.destaque),
            ],
          ),
          const SizedBox(height: 4),
          Text('Até ${plano.inteiro('max_usuarios')} usuários ativos'),
          if (precos) ...[
            const SizedBox(height: 8),
            Text('${formatarMoeda(plano.inteiro('mensal_centavos'))} por mês',
                style: texto.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600)),
            Text(
                'ou ${formatarMoeda(plano.inteiro('anual_centavos'))} por ano'),
          ],
        ],
      ),
    );
  }
}
