import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../app/tema.dart';

/// Abre a câmera e devolve o código lido (null se o usuário desistir). É null
/// onde não há leitura pela câmera: no computador, use o leitor USB.
final leitorCodigoProvider =
    Provider<Future<String?> Function(BuildContext)?>((ref) {
  final celular = !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  if (!celular) return null;
  return (context) => Navigator.of(context, rootNavigator: true).push<String>(
      MaterialPageRoute(builder: (_) => const LeitorCodigoPage()));
});

/// Botão que lê um código de barras pela câmera. Some onde não há suporte.
class BotaoLerCodigo extends ConsumerWidget {
  const BotaoLerCodigo({super.key, required this.aoLer});

  final ValueChanged<String> aoLer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ler = ref.watch(leitorCodigoProvider);
    if (ler == null) return const SizedBox.shrink();
    return IconButton(
      icon: const Icon(Icons.qr_code_scanner),
      tooltip: 'Ler código de barras',
      onPressed: () async {
        final codigo = await ler(context);
        if (codigo != null && context.mounted) aoLer(codigo);
      },
    );
  }
}

/// Campo de busca que também aceita código de barras, pela câmera ou por um
/// leitor USB. O leitor USB funciona como um teclado: digita o código no campo
/// e aperta Enter.
class CampoBuscaCodigo extends StatefulWidget {
  const CampoBuscaCodigo({
    super.key,
    required this.aoMudar,
    required this.aoLer,
    this.dica,
  });

  final ValueChanged<String> aoMudar;

  /// Código lido pela câmera, ou texto confirmado com Enter.
  final ValueChanged<String> aoLer;
  final String? dica;

  @override
  State<CampoBuscaCodigo> createState() => _CampoBuscaCodigoState();
}

class _CampoBuscaCodigoState extends State<CampoBuscaCodigo> {
  final _texto = TextEditingController();
  final _foco = FocusNode();

  /// No computador o campo já abre pronto para o leitor USB. No celular isso
  /// abriria o teclado na tela.
  bool get _computador => switch (defaultTargetPlatform) {
        TargetPlatform.android || TargetPlatform.iOS => false,
        _ => true,
      };

  @override
  void dispose() {
    _texto.dispose();
    _foco.dispose();
    super.dispose();
  }

  void _ler(String codigo) {
    // Texto selecionado: a próxima leitura substitui esta em vez de emendar.
    _texto.value = TextEditingValue(
      text: codigo,
      selection: TextSelection(baseOffset: 0, extentOffset: codigo.length),
    );
    widget.aoMudar(codigo);
    widget.aoLer(codigo);
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _texto,
      focusNode: _foco,
      autofocus: _computador,
      textInputAction: TextInputAction.search,
      decoration: decoracaoCampo(context, 'Buscar',
              icone: Icons.search, dica: widget.dica)
          .copyWith(suffixIcon: BotaoLerCodigo(aoLer: _ler)),
      onChanged: widget.aoMudar,
      // No computador o foco fica no campo, para ler uma peça atrás da outra.
      onEditingComplete: _computador ? () {} : null,
      onSubmitted: (v) => _ler(v.trim()),
    );
  }
}

/// Câmera em tela cheia. Fecha sozinha no primeiro código lido.
class LeitorCodigoPage extends StatefulWidget {
  const LeitorCodigoPage({super.key});

  @override
  State<LeitorCodigoPage> createState() => _LeitorCodigoPageState();
}

class _LeitorCodigoPageState extends State<LeitorCodigoPage> {
  // Só códigos de produto: uma embalagem pode ter também um QR com um link.
  final _camera = MobileScannerController(formats: const [
    BarcodeFormat.ean13,
    BarcodeFormat.ean8,
    BarcodeFormat.upcA,
    BarcodeFormat.upcE,
    BarcodeFormat.code128,
    BarcodeFormat.code39,
    BarcodeFormat.code93,
    BarcodeFormat.itf14,
  ]);
  bool _lido = false;

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  void _aoDetectar(BarcodeCapture captura) {
    if (_lido || !mounted) return;
    final codigo = captura.barcodes
        .map((b) => b.rawValue?.trim() ?? '')
        .where((c) => c.isNotEmpty)
        .firstOrNull;
    if (codigo == null) return;
    _lido = true;
    Navigator.of(context).pop(codigo);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Ler código de barras'),
        actions: [
          IconButton(
            icon: const Icon(Icons.flashlight_on_outlined),
            tooltip: 'Lanterna',
            onPressed: () => _camera.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _camera,
            onDetect: _aoDetectar,
            errorBuilder: (_, erro) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  erro.errorCode == MobileScannerErrorCode.permissionDenied
                      ? 'O SysMec não tem permissão para usar a câmera. '
                          'Libere em Configurações do aparelho, Aplicativos, SysMec, Permissões.'
                      : 'Não foi possível abrir a câmera. '
                          'Volte e digite o código na busca.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 16),
                ),
              ),
            ),
          ),
          const Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Text(
                'Aponte para o código de barras',
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    shadows: [Shadow(blurRadius: 8)]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
