// ============================================================================
// MOTOR DE AUTO-ATUALIZACAO DIRETA NO APP VIA GITHUB RELEASES
// lib/servico_atualizador.dart
// ============================================================================
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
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
  static const int _versaoDefine = int.fromEnvironment('APP_BUILD_NUMBER', defaultValue: 0);
  static int? _versaoInstaladaCache;
  static DateTime? _ultimaConsulta;
  static InfoAtualizacaoApp? _ultimoResultado;

  /// Identifica com precisao a versao instalada combinando APP_BUILD_NUMBER e PackageInfo real do Android
  static Future<int> obterVersaoInstalada() async {
    if (_versaoInstaladaCache != null && _versaoInstaladaCache! > 0) {
      return _versaoInstaladaCache!;
    }
    if (_versaoDefine > 0) {
      _versaoInstaladaCache = _versaoDefine;
      return _versaoDefine;
    }
    if (kIsWeb) return 0;

    try {
      final pkg = await PackageInfo.fromPlatform();
      final bn = int.tryParse(pkg.buildNumber.trim()) ?? 0;
      if (bn >= 1000000) {
        _versaoInstaladaCache = bn - 1000000;
      } else if (pkg.buildNumber.trim().startsWith('100') && pkg.buildNumber.trim().length > 3) {
        final sufixo = int.tryParse(pkg.buildNumber.trim().substring(3)) ?? 0;
        _versaoInstaladaCache = sufixo > 0 ? sufixo : bn;
      } else {
        // Tambem verifica se versionName segue 1.0.<run_number>
        final partes = pkg.version.split('.');
        final patch = partes.length >= 3 ? (int.tryParse(partes[2]) ?? 0) : 0;
        _versaoInstaladaCache = patch > bn ? patch : bn;
      }
      return _versaoInstaladaCache ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<InfoAtualizacaoApp> verificarAtualizacao({bool forcar = false}) async {
    if (kIsWeb) {
      return InfoAtualizacaoApp(temAtualizacao: false, versaoRemota: 0, versaoInstalada: 0);
    }

    final agora = DateTime.now();
    if (!forcar &&
        _ultimoResultado != null &&
        _ultimaConsulta != null &&
        agora.difference(_ultimaConsulta!).inSeconds < 90) {
      return _ultimoResultado!;
    }

    final int versaoAtual = await obterVersaoInstalada();
    final ts = agora.millisecondsSinceEpoch;
    int versaoRemota = 0;
    String urlApk = '';
    String nomeVersao = '';

    // 1) Fonte primaria SEM rate limit: version.json publicado na Release oficial
    try {
      final uriJson = Uri.parse(
        'https://github.com/cowboyxpbr/eletro-heinzen/releases/latest/download/version.json?t=$ts',
      );
      final respJson = await http.get(uriJson, headers: {
        'User-Agent': 'EletroHeinzen-App',
        'Cache-Control': 'no-cache, no-store, must-revalidate',
        'Pragma': 'no-cache',
      }).timeout(const Duration(seconds: 8));

      if (respJson.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(respJson.body);
        final rawCode = data['version_code'];
        versaoRemota = rawCode is int ? rawCode : (int.tryParse((rawCode ?? '').toString()) ?? 0);
        urlApk = (data['apk_url'] ?? '').toString().trim();
        nomeVersao = (data['name'] ?? data['tag'] ?? 'v$versaoRemota').toString().trim();
      }
    } catch (_) {}

    // 2) Fallback seguro para GitHub Releases API (para releases anteriores a existencia do version.json)
    if (versaoRemota <= 0 || urlApk.isEmpty) {
      try {
        final uriApi = Uri.parse('https://api.github.com/repos/cowboyxpbr/eletro-heinzen/releases/latest?t=$ts');
        final resp = await http.get(uriApi, headers: {
          'Accept': 'application/vnd.github.v3+json',
          'User-Agent': 'EletroHeinzen-App',
          'Cache-Control': 'no-cache, no-store, must-revalidate',
          'Pragma': 'no-cache',
        }).timeout(const Duration(seconds: 8));

        if (resp.statusCode == 200) {
          final Map<String, dynamic> data = jsonDecode(resp.body);
          final tag = (data['tag_name'] ?? '').toString().trim();
          final match = RegExp(r'(\d+)').firstMatch(tag);
          versaoRemota = match != null ? (int.tryParse(match.group(1)!) ?? 0) : 0;

          final assets = data['assets'];
          if (assets is List && assets.isNotEmpty) {
            for (final a in assets) {
              final name = (a['name'] ?? '').toString().toLowerCase();
              if (name.endsWith('.apk')) {
                urlApk = (a['browser_download_url'] ?? '').toString().trim();
                break;
              }
            }
          }
          nomeVersao = (data['name'] ?? tag).toString().trim();
        }
      } catch (_) {}
    }

    // Regra estrita: botao Atualizar so aparece quando existe versao REALMENTE mais recente e APK valido
    final bool precisaAtualizar = versaoRemota > 0 &&
        versaoAtual > 0 &&
        versaoRemota > versaoAtual &&
        urlApk.isNotEmpty;

    final res = InfoAtualizacaoApp(
      temAtualizacao: precisaAtualizar,
      versaoRemota: versaoRemota,
      versaoInstalada: versaoAtual,
      urlDownloadApk: urlApk,
      nomeVersao: nomeVersao,
    );

    _ultimaConsulta = agora;
    _ultimoResultado = res;
    return res;
  }

  static void exibirModalAtualizacao(BuildContext context, InfoAtualizacaoApp info) {
    int progresso = 0;
    bool baixando = false;
    String statusTexto = 'Pronto para baixar a nova versão (${info.nomeVersao}).';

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
                  'Versão instalada: v${info.versaoInstalada}  →  Nova versão: v${info.versaoRemota}',
                  style: const TextStyle(color: corCianoSuave, fontSize: 12, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(
                  'Uma nova versão oficial está disponível (${info.nomeVersao}).',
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
                          progresso = 0;
                          statusTexto = 'Iniciando download seguro...';
                        });

                        final client = http.Client();
                        try {
                          final req = http.Request('GET', Uri.parse(info.urlDownloadApk));
                          req.headers['User-Agent'] = 'EletroHeinzen-App';
                          final streamedResp = await client.send(req).timeout(const Duration(seconds: 30));

                          if (streamedResp.statusCode != 200) {
                            throw Exception('Servidor retornou HTTP ${streamedResp.statusCode}');
                          }

                          final total = streamedResp.contentLength ?? 0;
                          int recebidos = 0;
                          final List<int> bytesList = [];

                          await for (final chunk in streamedResp.stream) {
                            bytesList.addAll(chunk);
                            recebidos += chunk.length;
                            if (total > 0) {
                              final pct = ((recebidos / total) * 100).clamp(0, 100).toInt();
                              if (pct != progresso) {
                                setD(() {
                                  progresso = pct;
                                  statusTexto = 'Baixando APK ($pct%)...';
                                });
                              }
                            }
                          }

                          if (total > 0 && recebidos != total) {
                            throw Exception('Download incompleto ($recebidos de $total bytes). Tente novamente.');
                          }
                          if (bytesList.length < 1024 * 1024) {
                            throw Exception('Arquivo APK inválido ou corrompido (${bytesList.length} bytes).');
                          }

                          setD(() => statusTexto = 'Salvando instalador validado...');
                          final dir = await getTemporaryDirectory();
                          final caminhoApk = '${dir.path}/eletro_heinzen_v${info.versaoRemota}.apk';
                          final file = File(caminhoApk);
                          await file.writeAsBytes(bytesList);

                          setD(() => statusTexto = 'Abrindo instalador oficial do Android...');
                          final resultado = await OpenFilex.open(
                            caminhoApk,
                            type: 'application/vnd.android.package-archive',
                          );

                          if (ctx.mounted) Navigator.pop(ctx);

                          if (resultado.type != ResultType.done && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                backgroundColor: Colors.amber,
                                duration: const Duration(seconds: 7),
                                content: Text(
                                  'Permita "Instalar apps desconhecidos" para o Eletro Heinzen nas Configurações do Android. (${resultado.message})',
                                ),
                              ),
                            );
                          }
                        } catch (e) {
                          if (ctx.mounted) {
                            setD(() {
                              baixando = false;
                              statusTexto = 'Falha ao baixar atualização: $e';
                            });
                          }
                        } finally {
                          client.close();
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