// ============================================================================
// MOTOR DE AUTO-ATUALIZACAO DIRETA NO APP VIA GITHUB RELEASES
// lib/servico_atualizador.dart
// ============================================================================
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'app_base.dart';
import 'universal_io.dart';

class InfoAtualizacaoApp {
  final bool temAtualizacao;
  final int versaoRemota;
  final int versaoInstalada;
  final String urlDownloadApk;
  final String nomeVersao;

  InfoAtualizacaoApp({
    required this.temAtualizacao,
    required this.versaoRemota,
    required this.versaoInstalada,
    this.urlDownloadApk = '',
    this.nomeVersao = '',
  });
}

class ServicoAtualizadorApp {
  static const int versaoInstalada = int.fromEnvironment('APP_BUILD_NUMBER', defaultValue: 0);

  static Future<InfoAtualizacaoApp> verificarAtualizacao() async {
    if (kIsWeb) {
      return InfoAtualizacaoApp(temAtualizacao: false, versaoRemota: 0, versaoInstalada: versaoInstalada);
    }

    try {
      final ts = DateTime.now().millisecondsSinceEpoch;
      final uri = Uri.parse('https://api.github.com/repos/cowboyxpbr/eletro-heinzen/releases/latest?t=$ts');
      final resp = await http.get(uri, headers: {
        'Accept': 'application/vnd.github.v3+json',
        'User-Agent': 'EletroHeinzen-App',
        'Cache-Control': 'no-cache, no-store, must-revalidate',
        'Pragma': 'no-cache',
      }).timeout(const Duration(seconds: 6));

      if (resp.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(resp.body);
        final tag = (data['tag_name'] ?? '').toString().trim(); // Ex: "v85"
        final match = RegExp(r'(\d+)').firstMatch(tag);
        final int versaoRemota = match != null ? (int.tryParse(match.group(1)!) ?? 0) : 0;

        String urlApk = '';
        final assets = data['assets'];
        if (assets is List && assets.isNotEmpty) {
          for (final a in assets) {
            final name = (a['name'] ?? '').toString().toLowerCase();
            if (name.endsWith('.apk')) {
              urlApk = (a['browser_download_url'] ?? '').toString();
              break;
            }
          }
        }

        final bool precisaAtualizar = versaoRemota > 0 && (versaoInstalada == 0 || versaoRemota > versaoInstalada) && urlApk.isNotEmpty;

        return InfoAtualizacaoApp(
          temAtualizacao: precisaAtualizar,
          versaoRemota: versaoRemota,
          versaoInstalada: versaoInstalada,
          urlDownloadApk: urlApk,
          nomeVersao: (data['name'] ?? tag).toString(),
        );
      }
    } catch (_) {}

    return InfoAtualizacaoApp(temAtualizacao: false, versaoRemota: 0, versaoInstalada: versaoInstalada);
  }

  static void exibirModalAtualizacao(BuildContext context, InfoAtualizacaoApp info) {
    int progresso = 0;
    bool baixando = false;
    String statusTexto = 'Pronto para baixar a nova versão (${info.nomeVersao})';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          return AlertDialog(
            backgroundColor: corCardFundo,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: corCianoEletrico, width: 1.5),
            ),
            title: const Row(
              children: [
                Icon(Icons.system_update_rounded, color: corCianoEletrico, size: 24),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Atualização do Aplicativo',
                    style: TextStyle(color: corCianoEletrico, fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Uma nova versão oficial foi publicada no GitHub (${info.nomeVersao}).',
                  style: const TextStyle(color: corTextoClaro, fontSize: 13),
                ),
                const SizedBox(height: 12),
                if (baixando) ...[
                  LinearProgressIndicator(
                    value: progresso > 0 ? (progresso / 100.0) : null,
                    backgroundColor: Colors.white12,
                    valueColor: const AlwaysStoppedAnimation<Color>(corVerdeWhats),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '$progresso% - $statusTexto',
                    style: const TextStyle(color: corCianoSuave, fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ] else
                  Text(
                    statusTexto,
                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                  ),
              ],
            ),
            actions: [
              if (!baixando)
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Lembrar Depois', style: TextStyle(color: Colors.grey)),
                ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white),
                icon: baixando
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : const Icon(Icons.download_rounded, size: 18),
                label: Text(baixando ? 'Baixando...' : 'Atualizar Agora'),
                onPressed: baixando
                    ? null
                    : () async {
                        setD(() {
                          baixando = true;
                          statusTexto = 'Iniciando download seguro...';
                        });

                        try {
                          final dir = await getTemporaryDirectory();
                          final caminhoApk = '${dir.path}/eletro_heinzen_v${info.versaoRemota}.apk';
                          final file = File(caminhoApk);

                          final req = http.Request('GET', Uri.parse(info.urlDownloadApk));
                          final streamedResp = await http.Client().send(req);
                          final total = streamedResp.contentLength ?? 0;
                          int recebidos = 0;
                          final List<int> bytesList = [];

                          await for (final chunk in streamedResp.stream) {
                            bytesList.addAll(chunk);
                            recebidos += chunk.length;
                            if (total > 0) {
                              final pct = ((recebidos / total) * 100).toInt();
                              setD(() {
                                progresso = pct;
                                statusTexto = 'Baixando APK ($pct%)...';
                              });
                            }
                          }

                          await file.writeAsBytes(bytesList);
                          setD(() => statusTexto = 'Abrindo instalador oficial...');

                          final resultado = await OpenFilex.open(
                            caminhoApk,
                            type: 'application/vnd.android.package-archive',
                          );

                          if (ctx.mounted) Navigator.pop(ctx);

                          if (resultado.type != ResultType.done && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                backgroundColor: Colors.amber,
                                content: Text('APK salvo em: $caminhoApk (${resultado.message})'),
                              ),
                            );
                          }
                        } catch (e) {
                          setD(() {
                            baixando = false;
                            statusTexto = 'Erro ao baixar: $e';
                          });
                        }
                      },
              ),
            ],
          );
        },
      ),
    );
  }
}