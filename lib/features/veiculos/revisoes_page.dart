import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/ui/documento_pdf.dart';
import '../../core/util/formatos.dart';
import '../../core/util/json.dart';
import '../../core/util/lembretes.dart';

/// Veículos para lembrar da revisão, conforme os parâmetros de lembrete.
List<RevisaoDevida> lerRevisoes(WidgetRef ref) {
  final parametros = lerTabela(ref, 'parametros');
  return revisoesDevidas(
    veiculos: lerTabela(ref, 'veiculos'),
    ordens: lerTabela(ref, 'ordens_servico'),
    dias: parametroNumero(parametros, 'lembrete.revisao_dias').round(),
    uso: parametroNumero(parametros, 'lembrete.revisao_medidor'),
  );
}

/// Clientes para lembrar da revisão: abre o WhatsApp com a mensagem pronta e
/// marca quem já foi avisado.
class RevisoesPage extends ConsumerWidget {
  const RevisoesPage({super.key});

  Future<void> _avisado(
      BuildContext context, WidgetRef ref, RevisaoDevida r) async {
    final ok = await confirmar(context,
        titulo: 'Cliente já avisado?',
        mensagem: 'O veículo sai desta lista. Ele volta se o cliente não '
            'fizer a revisão e o prazo passar de novo.',
        confirmacao: 'Já avisei');
    if (!ok) return;
    await ref.read(armazemProvider).atualizar('veiculos', r.veiculo.str('id'),
        {'lembrete_revisao_em': DateTime.now().toUtc().toIso8601String()});
    if (context.mounted) avisar(context, 'Marcado como avisado.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista = lerRevisoes(ref);
    final clientes = lerClientes(ref);
    final oficina = dadosOficina(lerOficina(ref)).nome;
    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: Text('Revisões para lembrar (${lista.length})')),
      body: lista.isEmpty
          ? const EstadoVazio(
              mensagem: 'Nenhum cliente para lembrar agora',
              icone: Icons.event_available_outlined)
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              itemCount: lista.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final r = lista[i];
                final cliente = clientes[r.veiculo.str('cliente_id')];
                final unidade = r.veiculo.str('unidade_medidor', 'km');
                final detalhes = [
                  'Último serviço em ${formatarData(r.ultimoServico)}',
                  if (r.porUso)
                    'rodou ${formatarQuantidade(r.rodou!)} $unidade desde então',
                ].join(' · ');
                return Cartao(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(cliente?.nome ?? '-', style: texto.titleMedium),
                      Text(rotuloVeiculo(r.veiculo)),
                      Text(detalhes,
                          style: texto.bodySmall
                              ?.copyWith(color: esquema.onSurfaceVariant)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: () => abrirWhatsapp(
                              telefone: cliente?.whatsapp ?? cliente?.telefone,
                              texto: mensagemRevisao(
                                  cliente: cliente?.nome,
                                  oficina: oficina,
                                  veiculo: rotuloVeiculo(r.veiculo),
                                  ultimoServico: r.ultimoServico),
                            ),
                            icon: const Icon(Icons.send),
                            label: const Text('Lembrar no WhatsApp'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _avisado(context, ref, r),
                            icon: const Icon(Icons.check),
                            label: const Text('Já avisei'),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

String mensagemRevisao({
  required String? cliente,
  required String oficina,
  required String veiculo,
  required DateTime ultimoServico,
}) {
  final nome = (cliente ?? '').trim().split(' ').first;
  return 'Olá${nome.isEmpty ? '' : ', $nome'}! Aqui é da $oficina. '
      'O último serviço do seu veículo $veiculo foi em ${formatarData(ultimoServico)} '
      'e já está na hora da revisão. Quer agendar um horário?';
}
