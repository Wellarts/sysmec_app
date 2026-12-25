import 'package:flutter_test/flutter_test.dart';
import 'package:sysmec/core/data/consultas.dart';
import 'package:sysmec/core/util/calculos.dart';
import 'package:sysmec/core/util/formatos.dart';
import 'package:sysmec/core/util/json.dart';
import 'package:sysmec/core/util/lembretes.dart';
import 'package:sysmec/core/util/revisao.dart';
import 'package:sysmec/features/auth/perfil.dart';
import 'package:sysmec/features/home/modulos.dart';

void main() {
  test('sem exigir aprovação, o serviço começa direto do orçamento', () {
    expect(proximosStatusOs('orcamento', 'mecanico'), isEmpty);
    expect(proximosStatusOs('orcamento', 'mecanico', exigirAprovacao: false),
        ['em_andamento']);
    expect(proximosStatusOs('orcamento', 'admin', exigirAprovacao: false),
        ['em_andamento', 'aprovada', 'cancelada']);
    expect(proximosStatusOs('concluida', 'admin', exigirAprovacao: false),
        ['entregue', 'cancelada']);
    expect(exigeAprovacao([]), isTrue);
    expect(
        exigeAprovacao([
          {'chave': 'os.exigir_aprovacao_orcamento', 'valor': 'false'}
        ]),
        isFalse);
  });

  test('período sugerido para fechar comissões', () {
    String p(String? periodo, List<String> datas, DateTime hoje) {
      final r = periodoFechamento(
          periodo, [for (final d in datas) {'competencia': d}], hoje: hoje);
      return '${dataSql(r.inicio)} ${dataSql(r.fim)}';
    }

    final hoje = DateTime(2026, 12, 25, 18); // sexta
    expect(p('mensal', ['2026-12-20'], hoje), '2026-12-01 2026-12-25');
    expect(p('mensal', ['2026-12-20', '2026-11-03'], hoje),
        '2026-11-01 2026-11-30');
    expect(p('quinzenal', ['2026-12-03'], hoje), '2026-12-01 2026-12-15');
    expect(p('quinzenal', ['2026-12-16'], hoje), '2026-12-16 2026-12-25');
    expect(p('semanal', ['2026-12-14'], hoje), '2026-12-14 2026-12-20');
    expect(p('semanal', ['2026-12-20'], hoje), '2026-12-14 2026-12-20');
    expect(p('semanal', [], hoje), '2026-12-21 2026-12-25');
    // À noite o servidor já data a comissão de amanhã: ela precisa entrar.
    expect(p('mensal', ['2026-12-26'], hoje), '2026-12-01 2026-12-26');
    expect(p('mensal', ['2027-02-10'], DateTime(2027, 3, 5)),
        '2027-02-01 2027-02-28');
  });

  group('lembrete de revisão', () {
    final agora = DateTime(2026, 12, 25, 12);
    Json os(String veiculo, String status, String fim, [num? medidor]) => {
          'veiculo_id': veiculo,
          'status': status,
          'concluida_em': fim,
          'created_at': fim,
          'medidor_entrada': medidor,
        };
    List<RevisaoDevida> devidas(Json veiculo, List<Json> ordens,
            {int dias = 180, double uso = 5000}) =>
        revisoesDevidas(
            veiculos: [veiculo],
            ordens: ordens,
            dias: dias,
            uso: uso,
            agora: agora);
    final antiga = os('v', 'entregue', '2026-05-01T12:00:00Z', 1000);

    test('por tempo', () {
      expect(devidas({'id': 'v'}, [antiga]).single.porTempo, isTrue);
      expect(devidas({'id': 'v'}, [antiga], dias: 0), isEmpty);
      expect(devidas({'id': 'v'}, []), isEmpty);
      expect(
          devidas({'id': 'v'},
              [antiga, os('v', 'concluida', '2026-12-01T12:00:00Z')]),
          isEmpty);
      expect(
          devidas({'id': 'v'},
              [antiga, os('v', 'orcamento', '2026-12-24T12:00:00Z')]),
          isEmpty,
          reason: 'está na oficina');
      expect(
          devidas({'id': 'v'},
              [antiga, os('v', 'cancelada', '2026-12-24T12:00:00Z')]),
          hasLength(1));
    });

    test('por uso', () {
      final recente = os('v', 'concluida', '2026-12-01T12:00:00Z', 1000);
      final r = devidas({'id': 'v', 'medidor_atual': 6000}, [recente]).single;
      expect((r.porUso, r.porTempo, r.rodou), (true, false, 5000));
      expect(devidas({'id': 'v', 'medidor_atual': 5999}, [recente]), isEmpty);
      expect(devidas({'id': 'v', 'medidor_atual': 9000}, [recente], uso: 0),
          isEmpty);
      expect(devidas({'id': 'v', 'medidor_atual': 500}, [recente]), isEmpty);
    });

    test('quem já foi avisado sai da lista até o prazo passar de novo', () {
      Json v(String quando) => {'id': 'v', 'lembrete_revisao_em': quando};
      expect(devidas(v('2026-12-20T12:00:00Z'), [antiga]), isEmpty);
      expect(devidas(v('2026-06-01T12:00:00Z'), [antiga]), hasLength(1));
      expect(devidas(v('2026-04-01T12:00:00Z'), [antiga]), hasLength(1),
          reason: 'aviso de antes do último serviço');
    });
  });

  test('menu de vendas do mecânico segue o parâmetro', () {
    bool vende(Funcao f, {bool ligado = false}) =>
        modulosPara(f, mecanicoVende: ligado)
            .any((m) => m.titulo == 'Vendas de balcão');
    expect(vende(Funcao.mecanico), isFalse);
    expect(vende(Funcao.mecanico, ligado: true), isTrue);
    expect(vende(Funcao.atendente), isTrue);
    expect(vende(Funcao.admin), isTrue);
  });

  test('resumo das alterações para conferir', () {
    const nomes = {'c1': 'Ana', 'p1': 'Óleo'};
    expect(
        resumoAlteracao({
          'operacao': 'rpc',
          'dados': {
            'params': {
              'p_venda': {
                'cliente_id': 'c1',
                'desconto_centavos': 0,
                'itens': [
                  {'peca_id': 'p1', 'quantidade': 2, 'preco_unitario_centavos': 4500}
                ],
                'recebimentos': [
                  {'forma': 'pix', 'valor_centavos': 9000}
                ],
              }
            }
          }
        }, nomes),
        ['Cliente: Ana', '2 x Óleo a R\$ 45,00', 'Pix: R\$ 90,00']);
    expect(
        resumoAlteracao({
          'operacao': 'update',
          'dados': {'status': 'concluida', 'laudo': null}
        }, nomes),
        ['Situação: Concluída', 'Laudo: (vazio)']);
    expect(
        tipoAlteracao({
          'operacao': 'update',
          'dados': {'deleted_at': '2026-12-25'}
        }),
        'exclusão');
  });
}
