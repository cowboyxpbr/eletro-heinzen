// ============================================================================
// MOTOR DE AUTO-ATUALIZACAO E DIAGNOSTICO (ANDROID APK + WEB)
// lib/servico_atualizador.dart
// ============================================================================
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'app_base.dart';
import 'universal_io.dart';

enum StatusAtualizacaoApp {
  disponivel,
  atualizado,
  erroConexao,
}

class InfoAtualizacaoApp {
  final bool temAtualizacao;
  final StatusAtualizacaoApp status;
  final int versaoRemota;
  final int versaoInstalada;
  final String versaoInstaladaTexto;
  final String versaoRemotaTag;
  final String urlDownloadApk;
  final String nomeVersao;
  final String dataBuildRemoto;
  final String fonteUtilizada;
  final DateTime? ultimaConsulta;
  final String erroDetalhe;
  final int apkTamanhoBytes;

  InfoAtualizacaoApp({
    required this.temAtualizacao,
    required this.status,
    required this.versaoRemota,
    required this.versaoInstalada,
    this.versaoInstaladaTexto = '',
    this.versaoRemotaTag = '',
    this.urlDownloadApk = '',
    this.nomeVersao = '',
    this.dataBuildRemoto = '',
    this.fonteUtilizada = '',
    this.ultimaConsulta,
    this.erroDetalhe = '',
    this.apkTamanhoBytes = 0,
  });
}

class ServicoAtualizadorApp {
  static const int _versaoDefine = int.fromEnvironment('APP_BUILD_NUMBER', defaultValue: 0);
  static const String _repo = 'cowboyxpbr/eletro-heinzen';
  static const String _urlApiVersao = 'https://eletro-heinzen.vercel.app/api/versao';

  static int? _versaoInstaladaCache;
  static String _versaoInstaladaTextoCache = '';
  static DateTime? _ultimaConsultaOk;
  static InfoAtualizacaoApp? _ultimoResultadoOk;
  static InfoAtualizacaoApp? ultimoDiagnostico;
  static int? _versaoInicialSessaoWeb;

  /// Comparacao semantica/numerica real entre duas versoes (ex: "1.0.189" vs "1.0.190" ou "v189" vs "v190")
  static int compararVersoes(String a, String b) {
    List<int> parseTuple(String s) {
      final semver = RegExp(r'(\d+)\.(\d+)\.(\d+)').firstMatch(s);
      if (semver != null) {
        return [
          int.tryParse(semver.group(1)!) ?? 0,
          int.tryParse(semver.group(2)!) ?? 0,
          int.tryParse(semver.group(3)!) ?? 0,
        ];
      }
      final numOnly = RegExp(r'(\d+)').firstMatch(s);
      return [1, 0, numOnly != null ? (int.tryParse(numOnly.group(1)!) ?? 0) : 0];
    }

    final ta = parseTuple(a);
    final tb = parseTuple(b);
    for (int i = 0; i < 3; i++) {
      if (ta[i] != tb[i]) return ta[i].compareTo(tb[i]);
    }
    return 0;
  }

  static int _extrairNumeroTag(String tag, String nome) {
    final semver = RegExp(r'(\d+)\.(\d+)\.(\d+)').firstMatch(tag);
    if (semver != null) return int.tryParse(semver.group(3)!) ?? 0;
    final m = RegExp(r'(\d+)').firstMatch(tag) ?? RegExp(r'v(\d+)', caseSensitive: false).firstMatch(nome);
    return m != null ? (int.tryParse(m.group(1)!) ?? 0) : 0;
  }

  static String _formatarDataIso(String raw) {
    if (raw.trim().isEmpty) return '-';
    final dt = DateTime.tryParse(raw.trim());
    if (dt == null) return raw.trim();
    return DateFormat('dd/MM/yyyy HH:mm').format(dt.toLocal());
  }

  /// Identifica com precisao a versao instalada combinando APP_BUILD_NUMBER e PackageInfo real do Android
  static Future<int> obterVersaoInstalada() async {
    if (_versaoInstaladaCache != null && _versaoInstaladaCache! > 0) {
      return _versaoInstaladaCache!;
    }
    if (kIsWeb) {
      _versaoInstaladaTextoCache = _versaoDefine > 0 ? 'Web v$_versaoDefine' : 'Web (Vercel)';
      return _versaoDefine;
    }

    int detectada = _versaoDefine;
    String versaoPkg = '';
    String buildPkg = '';

    try {
      final pkg = await PackageInfo.fromPlatform();
      versaoPkg = pkg.version.trim();
      buildPkg = pkg.buildNumber.trim();
      final bn = int.tryParse(buildPkg) ?? 0;

      int fromPkg = 0;
      if (bn >= 1000000) {
        fromPkg = bn - 1000000;
      } else if (buildPkg.startsWith('100') && buildPkg.length > 3) {
        fromPkg = int.tryParse(buildPkg.substring(3)) ?? 0;
      } else {
        final partes = versaoPkg.split('.');
        final patch = partes.length >= 3 ? (int.tryParse(partes[2]) ?? 0) : 0;
        fromPkg = patch > bn ? patch : bn;
      }

      if (detectada <= 0 && fromPkg > 0) {
        detectada = fromPkg;
      }
    } catch (_) {}

    _versaoInstaladaCache = detectada;
    _versaoInstaladaTextoCache = detectada > 0
        ? 'v$detectada${versaoPkg.isNotEmpty ? " ($versaoPkg+$buildPkg)" : ""}'
        : (versaoPkg.isNotEmpty ? '$versaoPkg+$buildPkg (sem build)' : 'Não identificada');
    return detectada;
  }

  static Future<InfoAtualizacaoApp> verificarAtualizacao({bool forcar = false}) async {
    final agora = DateTime.now();

    // Cache leve de 30s APENAS para resultados bem-sucedidos (NUNCA cacheia erro!)
    if (!forcar &&
        _ultimoResultadoOk != null &&
        _ultimaConsultaOk != null &&
        agora.difference(_ultimaConsultaOk!).inSeconds < 30) {
      return _ultimoResultadoOk!;
    }

    final int versaoAtual = await obterVersaoInstalada();
    final ts = agora.millisecondsSinceEpoch;

    int versaoRemota = 0;
    String versaoRemotaTag = '';
    String urlApk = '';
    String nomeVersao = '';
    String dataBuild = '';
    String fonte = '';
    int apkTam = 0;
    final List<String> erros = [];

    // FONTE 1 (Primaria): Endpoint oficial na Vercel (sem cache, sem rate limit no IP do celular, escolhe max(versao))
    try {
      final uri = Uri.parse('$_urlApiVersao?t=$ts');
      final resp = await http.get(uri, headers: {
        'Cache-Control': 'no-cache, no-store, must-revalidate',
        'Pragma': 'no-cache',
      }).timeout(const Duration(seconds: 10));

      if (resp.statusCode == 200) {
        final dec = jsonDecode(resp.body);
        if (dec is Map && dec['ok'] == true) {
          versaoRemota = int.tryParse((dec['versao_numero'] ?? 0).toString()) ?? 0;
          versaoRemotaTag = (dec['tag'] ?? 'v$versaoRemota').toString().trim();
          urlApk = (dec['apk_url'] ?? '').toString().trim();
          nomeVersao = (dec['nome'] ?? versaoRemotaTag).toString().trim();
          dataBuild = _formatarDataIso((dec['publicado_em'] ?? '').toString());
          apkTam = int.tryParse((dec['apk_tamanho'] ?? 0).toString()) ?? 0;
          fonte = 'Vercel /api/versao (${dec['fonte'] ?? 'ok'})';
        } else {
          erros.add('Vercel /api/versao: ${dec is Map ? (dec['erro'] ?? 'resposta inválida') : 'HTTP 200 inválido'}');
        }
      } else {
        erros.add('Vercel /api/versao HTTP ${resp.statusCode}');
      }
    } catch (e) {
      erros.add('Vercel /api/versao: $e');
    }

    // FONTE 2 (Fallback 1): Lista real das 15 ultimas releases no GitHub escolhendo matematicamente max(versao) com APK valido
    if (versaoRemota <= 0 || urlApk.isEmpty) {
      try {
        final uriList = Uri.parse('https://api.github.com/repos/$_repo/releases?per_page=15');
        final resp = await http.get(uriList, headers: {
          'Accept': 'application/vnd.github.v3+json',
          'User-Agent': 'EletroHeinzen-App',
          'Cache-Control': 'no-cache, no-store, must-revalidate',
        }).timeout(const Duration(seconds: 10));

        if (resp.statusCode == 200) {
          final dec = jsonDecode(resp.body);
          if (dec is List) {
            int melhorNum = 0;
            String melhorTag = '';
            String melhorNome = '';
            String melhorUrl = '';
            String melhorData = '';
            int melhorTam = 0;

            for (final rel in dec) {
              if (rel is! Map) continue;
              if (rel['draft'] == true || rel['prerelease'] == true) continue;
              final assets = rel['assets'];
              if (assets is! List) continue;
              Map? apkAsset;
              for (final a in assets) {
                if (a is Map) {
                  final nm = (a['name'] ?? '').toString().toLowerCase();
                  final sz = (a['size'] is num) ? (a['size'] as num).toInt() : 0;
                  if (nm.endsWith('.apk') && sz > 1000000) {
                    apkAsset = a;
                    break;
                  }
                }
              }
              if (apkAsset == null) continue;
              final tag = (rel['tag_name'] ?? '').toString().trim();
              final nmRel = (rel['name'] ?? tag).toString().trim();
              final numV = _extrairNumeroTag(tag, nmRel);
              if (numV > melhorNum) {
                melhorNum = numV;
                melhorTag = tag;
                melhorNome = nmRel;
                melhorUrl = (apkAsset['browser_download_url'] ?? '').toString().trim();
                melhorData = _formatarDataIso((rel['published_at'] ?? '').toString());
                melhorTam = (apkAsset['size'] is num) ? (apkAsset['size'] as num).toInt() : 0;
              }
            }

            if (melhorNum > 0 && melhorUrl.isNotEmpty) {
              versaoRemota = melhorNum;
              versaoRemotaTag = melhorTag;
              urlApk = melhorUrl;
              nomeVersao = melhorNome;
              dataBuild = melhorData;
              apkTam = melhorTam;
              fonte = 'GitHub Releases List (max)';
            } else {
              erros.add('GitHub Releases List: nenhum APK válido encontrado');
            }
          }
        } else {
          erros.add('GitHub Releases List HTTP ${resp.statusCode}');
        }
      } catch (e) {
        erros.add('GitHub Releases List: $e');
      }
    }

    // FONTE 3 (Fallback 2): version.json direto (sem query string para nao quebrar redirect assinado)
    if (versaoRemota <= 0 || urlApk.isEmpty) {
      try {
        final uriJson = Uri.parse('https://github.com/$_repo/releases/latest/download/version.json');
        final resp = await http.get(uriJson, headers: {
          'User-Agent': 'EletroHeinzen-App',
          'Cache-Control': 'no-cache, no-store, must-revalidate',
        }).timeout(const Duration(seconds: 10));

        if (resp.statusCode == 200) {
          final bodyStr = utf8.decode(resp.bodyBytes);
          final dec = jsonDecode(bodyStr);
          if (dec is Map) {
            versaoRemota = int.tryParse((dec['version_code'] ?? 0).toString()) ?? 0;
            versaoRemotaTag = (dec['tag'] ?? 'v$versaoRemota').toString().trim();
            urlApk = (dec['apk_url'] ?? '').toString().trim();
            nomeVersao = (dec['name'] ?? versaoRemotaTag).toString().trim();
            fonte = 'GitHub version.json';
          }
        } else {
          erros.add('GitHub version.json HTTP ${resp.statusCode}');
        }
      } catch (e) {
        erros.add('GitHub version.json: $e');
      }
    }

    // Se todas as fontes falharam: informa erro de conexao SEM fingir que esta atualizado e SEM cachear erro!
    if (versaoRemota <= 0 || urlApk.isEmpty) {
      final errInfo = InfoAtualizacaoApp(
        temAtualizacao: false,
        status: StatusAtualizacaoApp.erroConexao,
        versaoRemota: 0,
        versaoInstalada: versaoAtual,
        versaoInstaladaTexto: _versaoInstaladaTextoCache,
        fonteUtilizada: 'Falha em todas as fontes',
        ultimaConsulta: agora,
        erroDetalhe: erros.isNotEmpty ? erros.join(' | ') : 'Sem conexão com o servidor de versões.',
      );
      ultimoDiagnostico = errInfo;
      return errInfo;
    }

    bool precisaAtualizar = false;
    if (kIsWeb) {
      _versaoInicialSessaoWeb ??= versaoRemota;
      precisaAtualizar = versaoRemota > _versaoInicialSessaoWeb!;
    } else {
      // No Android APK: compara numericamente/semanticamente; se versaoAtual nao foi gravada (0), permite atualizar
      precisaAtualizar = versaoAtual <= 0 ||
          compararVersoes('1.0.$versaoRemota', '1.0.$versaoAtual') > 0;
    }

    final res = InfoAtualizacaoApp(
      temAtualizacao: precisaAtualizar,
      status: precisaAtualizar ? StatusAtualizacaoApp.disponivel : StatusAtualizacaoApp.atualizado,
      versaoRemota: versaoRemota,
      versaoInstalada: versaoAtual,
      versaoInstaladaTexto: _versaoInstaladaTextoCache,
      versaoRemotaTag: versaoRemotaTag,
      urlDownloadApk: urlApk,
      nomeVersao: nomeVersao,
      dataBuildRemoto: dataBuild,
      fonteUtilizada: fonte,
      ultimaConsulta: agora,
      erroDetalhe: '',
      apkTamanhoBytes: apkTam,
    );

    _ultimaConsultaOk = agora;
    _ultimoResultadoOk = res;
    ultimoDiagnostico = res;
    return res;
  }

  /// Area tecnica de diagnostico de versao e atualizador (restrita a administracao)
  static void exibirModalDiagnostico(
    BuildContext context, {
    void Function(InfoAtualizacaoApp info)? onResultado,
  }) {
    InfoAtualizacaoApp? diag = ultimoDiagnostico;
    bool verificando = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final st = diag?.status;
          final String statusTexto = st == StatusAtualizacaoApp.disponivel
              ? 'ATUALIZAÇÃO DISPONÍVEL'
              : (st == StatusAtualizacaoApp.atualizado
                  ? 'APLICATIVO ATUALIZADO'
                  : (st == StatusAtualizacaoApp.erroConexao ? 'FALHA DE CONEXÃO / CONSULTA' : 'AGUARDANDO VERIFICAÇÃO'));
          final Color corStatus = st == StatusAtualizacaoApp.disponivel
              ? corVerdeWhats
              : (st == StatusAtualizacaoApp.erroConexao ? Colors.redAccent : corCianoEletrico);
          final mbTxt = (diag != null && diag!.apkTamanhoBytes > 0)
              ? ' (${(diag!.apkTamanhoBytes / (1024 * 1024)).toStringAsFixed(1)} MB)'
              : '';

          Widget linha(String k, String v, {Color? cor}) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 125, child: Text(k, style: const TextStyle(color: Colors.grey, fontSize: 11.5, fontWeight: FontWeight.bold))),
                    Expanded(child: Text(v, style: TextStyle(color: cor ?? corTextoClaro, fontSize: 11.5, fontWeight: FontWeight.bold))),
                  ],
                ),
              );

          return AlertDialog(
            backgroundColor: corCardFundo,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: corStatus, width: 1.5)),
            title: const Row(
              children: [
                Icon(Icons.system_update_alt_rounded, color: corCianoEletrico, size: 22),
                SizedBox(width: 8),
                Expanded(child: Text('Diagnóstico de Versão & Atualizador', style: TextStyle(color: corCianoEletrico, fontSize: 14.5, fontWeight: FontWeight.bold))),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: corStatus.withOpacity(0.16), borderRadius: BorderRadius.circular(8), border: Border.all(color: corStatus)),
                    child: Text(statusTexto, textAlign: TextAlign.center, style: TextStyle(color: corStatus, fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(height: 10),
                  linha('Plataforma:', kIsWeb ? 'Web / Desktop (Vercel)' : 'Android (APK Instalado)'),
                  linha('Versão Instalada:', diag?.versaoInstaladaTexto.isNotEmpty == true ? diag!.versaoInstaladaTexto : 'v${diag?.versaoInstalada ?? _versaoDefine}'),
                  linha('Última Publicada:', diag != null && diag!.versaoRemota > 0 ? '${diag!.nomeVersao}$mbTxt' : '-'),
                  linha('Data Último Build:', diag?.dataBuildRemoto.isNotEmpty == true ? diag!.dataBuildRemoto : '-'),
                  linha('Última Consulta:', diag?.ultimaConsulta != null ? DateFormat('dd/MM/yyyy HH:mm:ss').format(diag!.ultimaConsulta!) : '-'),
                  linha('Fonte:', diag?.fonteUtilizada.isNotEmpty == true ? diag!.fonteUtilizada : '-'),
                  if (diag?.erroDetalhe.isNotEmpty == true) ...[
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: Colors.redAccent.withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
                      child: SelectableText('Erro: ${diag!.erroDetalhe}', style: const TextStyle(color: Colors.redAccent, fontSize: 11)),
                    ),
                  ],
                  if (verificando) ...[
                    const SizedBox(height: 10),
                    const LinearProgressIndicator(color: corCianoEletrico),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar', style: TextStyle(color: Colors.grey))),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(side: const BorderSide(color: corCianoEletrico), foregroundColor: corCianoEletrico),
                icon: const Icon(Icons.refresh_rounded, size: 15),
                label: const Text('Verificar Agora', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                onPressed: verificando
                    ? null
                    : () async {
                        setD(() => verificando = true);
                        final novo = await verificarAtualizacao(forcar: true);
                        onResultado?.call(novo);
                        if (ctx.mounted) {
                          setD(() {
                            diag = novo;
                            verificando = false;
                          });
                        }
                      },
              ),
              if (!kIsWeb && diag != null && diag!.temAtualizacao)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white),
                  icon: const Icon(Icons.download_rounded, size: 16),
                  label: const Text('Atualizar Agora', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                  onPressed: () {
                    Navigator.pop(ctx);
                    exibirModalAtualizacao(context, diag!);
                  },
                ),
            ],
          );
        },
      ),
    );
  }

  static void exibirModalAtualizacao(BuildContext context, InfoAtualizacaoApp info) {
    if (kIsWeb) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: corCianoEletrico,
          content: Text('Nova versão Web (${info.nomeVersao}) publicada! Recarregue a página (F5) para aplicar.'),
        ),
      );
      return;
    }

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
                if (info.dataBuildRemoto.isNotEmpty)
                  Text('Publicado em: ${info.dataBuildRemoto}', style: const TextStyle(color: Colors.grey, fontSize: 11)),
                const SizedBox(height: 6),
                Text(
                  'Uma nova versão oficial está disponível (${info.nomeVersao}). Todos os seus dados e cadastros serão preservados.',
                  style: const TextStyle(color: corTextoClaro, fontSize: 12.5),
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

                          final total = streamedResp.contentLength ?? info.apkTamanhoBytes;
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

                          if (context.mounted) {
                            if (resultado.type == ResultType.done) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  backgroundColor: corCianoEletrico,
                                  duration: Duration(seconds: 6),
                                  content: Text('📲 Instalador do Android aberto. Confirme "Atualizar" no sistema para concluir a instalação.'),
                                ),
                              );
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  backgroundColor: Colors.amber,
                                  duration: const Duration(seconds: 8),
                                  content: Text(
                                    'Permita "Instalar apps desconhecidos" para o Eletro Heinzen nas Configurações do Android. (${resultado.message})',
                                  ),
                                ),
                              );
                            }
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