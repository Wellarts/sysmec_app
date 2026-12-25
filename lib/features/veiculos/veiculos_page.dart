import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/tema.dart';
import '../../core/data/armazem.dart';
import '../../core/data/consultas.dart';
import '../../core/ui/campos.dart';
import '../../core/ui/cartao.dart';
import '../../core/util/json.dart';
import '../auth/perfil.dart';
import 'veiculo_form_page.dart';

IconData iconeVeiculo(String tipo) => switch (tipo) {
      'moto' => Icons.two_wheeler,
      'bicicleta' => Icons.pedal_bike,
      'eletrico' => Icons.electric_car,
      _ => Icons.directions_car_outlined,
    };

const rotulosTipoVeiculo = {
  'carro': 'Carro',
  'moto': 'Moto',
  'bicicleta': 'Bicicleta',
  'eletrico': 'Elétrico',
};

class VeiculosPage extends ConsumerStatefulWidget {
  const VeiculosPage({super.key, required this.perfil});

  final Perfil perfil;

  @override
  ConsumerState<VeiculosPage> createState() => _VeiculosPageState();
}

class _VeiculosPageState extends ConsumerState<VeiculosPage> {
  String _busca = '';

  void _abrir([String? id]) {
    Navigator.of(context).push(
      MaterialPageRoute(
          builder: (_) =>
              VeiculoFormPage(perfil: widget.perfil, veiculoId: id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final veiculos = lerTabela(ref, 'veiculos');
    final clientes = lerClientes(ref);
    final esquema = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;

    final termo = _busca.trim().toLowerCase();
    final lista = veiculos.where((v) {
      if (termo.isEmpty) return true;
      final cliente = clientes[v.str('cliente_id')]?.nome ?? '';
      return '${v.str('marca')} ${v.str('modelo')} ${v.str('identificador')} $cliente'
          .toLowerCase()
          .contains(termo);
    }).toList()
      ..sort((a, b) => rotuloVeiculo(a)
          .toLowerCase()
          .compareTo(rotuloVeiculo(b).toLowerCase()));

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _abrir(),
        icon: const Icon(Icons.add),
        label: const Text('Novo veículo'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: double.infinity),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  decoration: decoracaoCampo(context, 'Buscar',
                      icone: Icons.search, dica: 'Placa, modelo ou cliente'),
                  onChanged: (v) => setState(() => _busca = v),
                ),
              ),
              Expanded(
                child: lista.isEmpty
                    ? const EstadoVazio(
                        mensagem: 'Nenhum veículo encontrado',
                        icone: Icons.directions_car_outlined)
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                        itemCount: lista.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final v = lista[i];
                          return Cartao(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 12),
                            onTap: () => _abrir(v.str('id')),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  backgroundColor: esquema.tertiaryContainer,
                                  foregroundColor: esquema.onTertiaryContainer,
                                  child: Icon(iconeVeiculo(v.str('tipo'))),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(rotuloVeiculo(v),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: texto.titleMedium),
                                      Text(
                                          clientes[v.str('cliente_id')]?.nome ??
                                              '-',
                                          style: texto.bodySmall?.copyWith(
                                              color: esquema.onSurfaceVariant)),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.chevron_right),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
