import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../app/tema.dart';
import '../util/formatos.dart';
import 'selecionar.dart';

/// Campo de texto padrão dos formulários.
class CampoTexto extends StatelessWidget {
  const CampoTexto({
    super.key,
    required this.controlador,
    required this.rotulo,
    this.obrigatorio = false,
    this.teclado,
    this.linhas = 1,
    this.habilitado = true,
    this.icone,
    this.dica,
    this.validador,
    this.aoMudar,
    this.formatadores,
    this.acao,
    this.capitalizacao = TextCapitalization.none,
  });

  final TextEditingController controlador;
  final String rotulo;
  final bool obrigatorio;
  final TextInputType? teclado;
  final int linhas;
  final bool habilitado;
  final IconData? icone;
  final String? dica;
  final String? Function(String? valor)? validador;
  final ValueChanged<String>? aoMudar;
  final List<TextInputFormatter>? formatadores;

  /// Botão no fim do campo.
  final Widget? acao;
  final TextCapitalization capitalizacao;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controlador,
        inputFormatters: formatadores,
        textCapitalization: capitalizacao,
        enabled: habilitado,
        keyboardType: teclado,
        minLines: linhas,
        maxLines: linhas,
        decoration: decoracaoCampo(context, rotulo, icone: icone, dica: dica)
            // Campo de várias linhas: o rótulo fica no alto, onde se escreve.
            .copyWith(suffixIcon: acao, alignLabelWithHint: linhas > 1),
        onChanged: aoMudar,
        validator: (v) {
          if (obrigatorio && (v == null || v.trim().isEmpty)) {
            return 'Campo obrigatório';
          }
          return validador?.call(v);
        },
      ),
    );
  }
}

/// Valor em reais (digita "12,50"; o app guarda centavos).
class CampoMoeda extends StatelessWidget {
  const CampoMoeda({
    super.key,
    required this.controlador,
    required this.rotulo,
    this.obrigatorio = false,
    this.habilitado = true,
    this.aoMudar,
  });

  final TextEditingController controlador;
  final String rotulo;
  final bool obrigatorio;
  final bool habilitado;
  final ValueChanged<String>? aoMudar;

  @override
  Widget build(BuildContext context) {
    return CampoTexto(
      controlador: controlador,
      rotulo: rotulo,
      obrigatorio: obrigatorio,
      habilitado: habilitado,
      icone: Icons.attach_money,
      teclado: const TextInputType.numberWithOptions(decimal: true),
      aoMudar: aoMudar,
      validador: (v) => (v == null || v.trim().isEmpty || lerMoeda(v) != null)
          ? null
          : 'Valor inválido',
    );
  }
}

/// Quantidade positiva (aceita vírgula).
class CampoQuantidade extends StatelessWidget {
  const CampoQuantidade({
    super.key,
    required this.controlador,
    required this.rotulo,
    this.obrigatorio = true,
    this.habilitado = true,
    this.comSinal = false,
    this.aoMudar,
  });

  final TextEditingController controlador;
  final String rotulo;
  final bool obrigatorio;
  final bool habilitado;
  final bool comSinal;
  final ValueChanged<String>? aoMudar;

  @override
  Widget build(BuildContext context) {
    return CampoTexto(
      controlador: controlador,
      rotulo: rotulo,
      obrigatorio: obrigatorio,
      habilitado: habilitado,
      aoMudar: aoMudar,
      teclado: TextInputType.numberWithOptions(decimal: true, signed: comSinal),
      validador: (v) {
        if (v == null || v.trim().isEmpty) return null;
        final valor = comSinal ? lerNumeroComSinal(v) : lerQuantidade(v);
        if (valor == null || (comSinal && valor == 0)) {
          return 'Quantidade inválida';
        }
        return null;
      },
    );
  }
}

/// Campo que abre a folha de escolha com busca.
class CampoEscolha<T> extends StatelessWidget {
  const CampoEscolha({
    super.key,
    required this.rotulo,
    required this.opcoes,
    required this.valor,
    required this.aoEscolher,
    this.icone,
    this.habilitado = true,
    this.obrigatorio = false,
    this.aoLimpar,
  });

  final String rotulo;
  final List<Opcao<T>> opcoes;
  final T? valor;
  final ValueChanged<T> aoEscolher;
  final IconData? icone;
  final bool habilitado;
  final bool obrigatorio;

  /// Se informado, mostra um botão para limpar a escolha (campo opcional).
  final VoidCallback? aoLimpar;

  @override
  Widget build(BuildContext context) {
    final atual = opcoes.where((o) => o.valor == valor).firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: FormField<T>(
        // Escolha nova recomeça o campo e apaga o aviso de erro anterior.
        key: ValueKey(valor),
        validator: (_) =>
            (obrigatorio && valor == null) ? 'Selecione uma opção' : null,
        builder: (estado) => InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: habilitado
              ? () async {
                  final escolhido = await escolher<T>(context,
                      titulo: rotulo, opcoes: opcoes);
                  if (escolhido != null) aoEscolher(escolhido);
                }
              : null,
          child: InputDecorator(
            isEmpty: atual == null,
            decoration: decoracaoCampo(context, rotulo, icone: icone).copyWith(
              errorText: estado.errorText,
              suffixIcon: (aoLimpar != null && atual != null && habilitado)
                  ? IconButton(
                      icon: const Icon(Icons.clear), onPressed: aoLimpar)
                  : const Icon(Icons.arrow_drop_down),
            ),
            child: Text(atual?.titulo ?? ''),
          ),
        ),
      ),
    );
  }
}

class TituloSecao extends StatelessWidget {
  const TituloSecao(this.texto, {super.key, this.acao});

  final String texto;
  final Widget? acao;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(texto,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
          ),
          if (acao != null) acao!,
        ],
      ),
    );
  }
}

class EstadoVazio extends StatelessWidget {
  const EstadoVazio(
      {super.key, required this.mensagem, this.icone = Icons.inbox_outlined});

  final String mensagem;
  final IconData icone;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icone, size: 64, color: esquema.onSurfaceVariant),
            const SizedBox(height: 8),
            Text(mensagem, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

/// Etiqueta colorida (status, função...).
class Etiqueta extends StatelessWidget {
  const Etiqueta(this.texto, {super.key, this.tom = TomEtiqueta.neutro});

  final String texto;
  final TomEtiqueta tom;

  @override
  Widget build(BuildContext context) {
    final e = Theme.of(context).colorScheme;
    final (fundo, letra) = switch (tom) {
      TomEtiqueta.sucesso => (const Color(0xFFD7F2DC), const Color(0xFF14532D)),
      TomEtiqueta.alerta => (e.tertiaryContainer, e.onTertiaryContainer),
      TomEtiqueta.erro => (e.errorContainer, e.onErrorContainer),
      TomEtiqueta.destaque => (e.primaryContainer, e.onPrimaryContainer),
      TomEtiqueta.neutro => (e.surfaceContainerHighest, e.onSurfaceVariant),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration:
          BoxDecoration(color: fundo, borderRadius: BorderRadius.circular(20)),
      child: Text(texto,
          style: Theme.of(context)
              .textTheme
              .labelSmall
              ?.copyWith(color: letra, fontWeight: FontWeight.w600)),
    );
  }
}

enum TomEtiqueta { neutro, destaque, sucesso, alerta, erro }

/// Mostra uma mensagem curta na parte de baixo da tela.
void avisar(BuildContext context, String mensagem) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(mensagem)));
}

/// Pergunta de confirmação. Devolve true se o usuário confirmou.
Future<bool> confirmar(BuildContext context,
    {required String titulo,
    required String mensagem,
    String confirmacao = 'Confirmar'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(titulo),
      content: Text(mensagem),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirmacao)),
      ],
    ),
  );
  return r == true;
}
