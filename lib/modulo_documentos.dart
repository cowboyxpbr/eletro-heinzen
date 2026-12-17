import 'package:flutter/foundation.dart';
import 'dart:typed_data';
import 'servico_licenca_bugs.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'servico_arquivo.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
// ============================================================================
// CENTRAL DE ORÇAMENTOS (4 GUIAS INCLUINDO CONCLUÍDOS) & EMISSÃO DE DOCUMENTOS
// lib/modulo_documentos.dart
// ============================================================================
import 'dart:convert';
import 'universal_io.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'app_base.dart';
import 'widgets/equipamentos_os_widget.dart';
import 'models/os_model.dart';

// ============================================================================
// 1. GERENCIADOR LOCAL DE ORÇAMENTOS SALVOS (AUTO-EXPURGO 90 DIAS)
// ============================================================================
class ServicoOrcamentosSalvos {
  static const String _chavePrefs = 'orcamentos_salvos_app_v2';
  static final RegExp _regOrcCloud = RegExp(r'\[ORC_CLOUD\](.*?)\[/ORC_CLOUD\]', dotAll: true);

  static Future<File> _obterArquivo() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/orcamentos_salvos_app.json');
  }

  static String _chaveUnicaOrc(Map<String, dynamic> m) {
    final numOS = (m['numero_os_origem'] ?? '').toString().trim().toLowerCase();
    if (numOS.isNotEmpty) return 'os:$numOS';
    final idOS = (m['id_os_origem'] ?? '').toString().trim();
    if (idOS.isNotEmpty) return 'idos:$idOS';
    return 'id:${(m['id'] ?? '').toString().trim()}';
  }

  static Future<List<Map<String, dynamic>>> _carregarLocal() async {
    final List<Map<String, dynamic>> resultado = [];
    final Set<String> chavesVistas = {};

    try {
      final prefs = await SharedPreferences.getInstance();
      final txtPrefs = prefs.getString(_chavePrefs);
      if (txtPrefs != null && txtPrefs.trim().isNotEmpty) {
        final List dec = jsonDecode(txtPrefs);
        for (final e in dec) {
          final m = Map<String, dynamic>.from(e);
          final k = _chaveUnicaOrc(m);
          if (!chavesVistas.contains(k)) {
            chavesVistas.add(k);
            resultado.add(m);
          }
        }
      }
    } catch (_) {}

    try {
      final f = await _obterArquivo();
      if (await f.exists()) {
        final txt = await f.readAsString();
        final List dec = jsonDecode(txt);
        for (final e in dec) {
          final m = Map<String, dynamic>.from(e);
          final k = _chaveUnicaOrc(m);
          if (!chavesVistas.contains(k)) {
            chavesVistas.add(k);
            resultado.add(m);
          }
        }
      }
    } catch (_) {}

    return resultado;
  }

  static Future<List<Map<String, dynamic>>> carregar() async {
    final locais = await _carregarLocal();
    final Map<String, Map<String, dynamic>> mapaUnificado = {};

    for (final loc in locais) {
      mapaUnificado[_chaveUnicaOrc(loc)] = loc;
    }

    List<Map<String, dynamic>> listaOSFonte = [];
    try {
      final resNuvem = await supabase
          .from('ordens_servico')
          .select()
          .order('id', ascending: false)
          .limit(300)
          .timeout(const Duration(seconds: 7));
      listaOSFonte = List<Map<String, dynamic>>.from(resNuvem as List);
      await ServicoLicencaBugs.salvarCacheTabelaLocal('ordens_servico', listaOSFonte);
    } catch (_) {
      listaOSFonte = await ServicoLicencaBugs.lerCacheTabelaLocal('ordens_servico');
    }

    for (final osMap in listaOSFonte) {
      final obs = (osMap['observacao_tecnico'] ?? '').toString();
      final desc = (osMap['descricao_problema'] ?? '').toString();
      final stOS = (osMap['status'] ?? '').toString().trim();
      final stLower = stOS.toLowerCase();
      if (stLower == 'cancelada' || stLower.contains('exclu')) continue;

      final match = _regOrcCloud.firstMatch(desc) ?? _regOrcCloud.firstMatch(obs);
      if (match != null) {
        try {
          final dec = jsonDecode(match.group(1)!.trim());
          if (dec is Map) {
            final orcNuvem = Map<String, dynamic>.from(dec);
            orcNuvem['id_os_origem'] = osMap['id'];
            if ((orcNuvem['numero_os_origem'] ?? '').toString().trim().isEmpty) {
              orcNuvem['numero_os_origem'] = (osMap['numero_os'] ?? '').toString();
            }
            if (stLower == 'faturada' || stLower == 'faturado' || stLower.contains('faturad') || stLower.contains('concluíd') || stLower.contains('concluid')) {
              orcNuvem['status'] = 'Concluído / Faturado';
            } else if (stLower == 'aguardando orçamento' || stLower == 'aguardando orcamento') {
              orcNuvem['status'] = 'Aguardando Correção';
            } else if (stLower != 'orçamento em aberto' && stLower != 'orcamento em aberto') {
              orcNuvem['status'] = 'Aprovado';
            }
            mapaUnificado[_chaveUnicaOrc(orcNuvem)] = orcNuvem;
          }
        } catch (_) {}
      }
    }

    for (final loc in locais) {
      if (loc['sincronizado_nuvem'] == false) {
        try {
          await _sincronizarOrcamentoNaNuvem(loc);
          mapaUnificado[_chaveUnicaOrc(loc)] = loc;
        } catch (_) {}
      }
    }

    final listaFinal = mapaUnificado.values.toList();
    await salvarLista(listaFinal);
    return listaFinal;
  }

  static Future<void> salvarLista(List<Map<String, dynamic>> lista) async {
    final jsonStr = jsonEncode(lista);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_chavePrefs, jsonStr);
    } catch (_) {}
    try {
      final f = await _obterArquivo();
      await f.writeAsString(jsonStr);
    } catch (_) {}
  }

  static Future<void> _sincronizarOrcamentoNaNuvem(Map<String, dynamic> orc) async {
    final numOS = (orc['numero_os_origem'] ?? '').toString().trim();
    if (numOS.isEmpty) return;

    final copiaSemFotoPesada = Map<String, dynamic>.from(orc)..remove('sincronizado_nuvem');
    final jsonOrc = jsonEncode(copiaSemFotoPesada);
    final tagCloud = '[ORC_CLOUD]$jsonOrc[/ORC_CLOUD]';

    final stOrc = (orc['status'] ?? 'Pendente').toString().toLowerCase();
    final bool jaAprovado = stOrc.startsWith('aprovad');
    final bool jaConcluido = stOrc.contains('faturad') || stOrc.contains('conclu');

    final List<String> itensSemValor = [];
    if (orc['itens_lista'] != null && orc['itens_lista'] is List) {
      for (final raw in (orc['itens_lista'] as List)) {
        if (raw is Map) {
          final d = (raw['descricao'] ?? '').toString().trim();
          final q = raw['quantidade'];
          final qStr = (q is num) ? (q % 1 == 0 ? q.toInt().toString() : q.toString()) : '1';
          if (d.isNotEmpty) itensSemValor.add('${qStr}x $d');
        }
      }
    }

    final laudoManualLimpo = CicloOSHelper.limparObservacaoTecnico((orc['laudo_descritivo'] ?? '').toString());
    final descBase = CicloOSHelper.montarDescricaoEstruturada(
      solicitacaoInicial: laudoManualLimpo.isNotEmpty ? laudoManualLimpo : 'Orçamento #$numOS',
      itensPecas: itensSemValor,
    );
    final descEstruturada = '$descBase\n\n$tagCloud'.trim();

    final obsVisivel = jaAprovado
        ? 'Orçamento enviado para Torre / Ciclo'
        : 'Orçamento emitido — pronto para envio';

    final statusInicialNuvem = jaConcluido
        ? 'Faturado'
        : (jaAprovado ? CicloOSStatus.aguardandoEscritorio : 'Orçamento em Aberto');

    try {
      Map<String, dynamic>? existente;
      if (orc['id_os_origem'] != null) {
        final r = await supabase.from('ordens_servico').select().eq('id', orc['id_os_origem']).maybeSingle().timeout(const Duration(seconds: 6));
        if (r != null) existente = Map<String, dynamic>.from(r);
      }
      if (existente == null) {
        final r = await supabase.from('ordens_servico').select().eq('numero_os', numOS).maybeSingle().timeout(const Duration(seconds: 6));
        if (r != null) existente = Map<String, dynamic>.from(r);
      }

      if (existente != null && existente['id'] != null) {
        orc['id_os_origem'] = existente['id'];
        final obsAntigaLimpa = CicloOSHelper.limparObservacaoTecnico((existente['observacao_tecnico'] ?? '').toString());
        final novaObs = obsAntigaLimpa.isNotEmpty ? obsAntigaLimpa : obsVisivel;

        final Map<String, dynamic> payloadUpdate = {
          'descricao_problema': descEstruturada,
          'observacao_tecnico': novaObs,
        };
        if (jaAprovado && ((existente['status'] ?? '').toString().toLowerCase().contains('orçamento'))) {
          payloadUpdate['status'] = CicloOSStatus.aguardandoEscritorio;
        }
        await supabase.from('ordens_servico').update(payloadUpdate).eq('id', existente['id']).timeout(const Duration(seconds: 6));
      } else {
        final ins = await supabase.from('ordens_servico').insert({
          'numero_os': numOS,
          'cliente': orc['cliente_nome'] ?? 'Cliente',
          'telefone': orc['cliente_telefone'] ?? '',
          'endereco': orc['cliente_endereco'] ?? '',
          'descricao_problema': descEstruturada,
          'tecnico_designado': 'escritorio',
          'prioridade': 'Normal',
          'status': statusInicialNuvem,
          'data_abertura': (orc['data'] ?? DateFormat('dd/MM/yyyy').format(DateTime.now())).toString(),
          'observacao_tecnico': obsVisivel,
          'visualizado_pelo_tecnico': false,
        }).select('id').maybeSingle().timeout(const Duration(seconds: 6));

        if (ins != null && ins['id'] != null) {
          orc['id_os_origem'] = ins['id'];
        }
      }
      orc['sincronizado_nuvem'] = true;
    } catch (_) {
      orc['sincronizado_nuvem'] = false;
      await ServicoLicencaBugs.aplicarUpdateLocalEEnfileirarOS(
        id: orc['id_os_origem'],
        numeroOS: numOS,
        ehInsert: orc['id_os_origem'] == null,
        dados: {
          'numero_os': numOS,
          'cliente': orc['cliente_nome'] ?? 'Cliente',
          'telefone': orc['cliente_telefone'] ?? '',
          'endereco': orc['cliente_endereco'] ?? '',
          'descricao_problema': descEstruturada,
          'tecnico_designado': 'escritorio',
          'prioridade': 'Normal',
          'status': statusInicialNuvem,
          'data_abertura': (orc['data'] ?? DateFormat('dd/MM/yyyy').format(DateTime.now())).toString(),
          'observacao_tecnico': obsVisivel,
          'visualizado_pelo_tecnico': false,
        },
      );
    }
  }

  static Future<void> salvarOuAtualizar(Map<String, dynamic> orcamento) async {
    final lista = await _carregarLocal();
    final id = (orcamento['id'] ?? DateTime.now().millisecondsSinceEpoch.toString()).toString();
    orcamento['id'] = id;

    await _sincronizarOrcamentoNaNuvem(orcamento);

    final numOS = (orcamento['numero_os_origem'] ?? '').toString().trim().toLowerCase();
    final idOS = (orcamento['id_os_origem'] ?? '').toString().trim();

    lista.removeWhere((item) {
      if ((item['id'] ?? '').toString() == id) return true;
      final itemNum = (item['numero_os_origem'] ?? '').toString().trim().toLowerCase();
      final itemIdOS = (item['id_os_origem'] ?? '').toString().trim();
      if (numOS.isNotEmpty && itemNum == numOS) return true;
      if (idOS.isNotEmpty && itemIdOS == idOS) return true;
      return false;
    });

    lista.insert(0, orcamento);
    await salvarLista(lista);
  }

  static Map<String, dynamic>? encontrarPorOS(
    List<Map<String, dynamic>> lista, {
    dynamic idOS,
    String? numeroOS,
  }) {
    final idStr = (idOS ?? '').toString().trim();
    final numLimpo = (numeroOS ?? '').trim().toLowerCase();
    for (final o in lista) {
      final oId = (o['id_os_origem'] ?? '').toString().trim();
      final oNum = (o['numero_os_origem'] ?? '').toString().trim().toLowerCase();
      if (idStr.isNotEmpty && oId.isNotEmpty && oId == idStr) return o;
      if (numLimpo.isNotEmpty && oNum.isNotEmpty && (oNum == numLimpo || numLimpo.contains(oNum) || oNum.contains(numLimpo))) {
        return o;
      }
    }
    return null;
  }

  static Future<void> excluir(String id, {String? numeroOS, dynamic idOS}) async {
    final lista = await _carregarLocal();
    Map<String, dynamic>? removido;
    for (final item in lista) {
      if ((item['id'] ?? '').toString() == id.toString()) {
        removido = item;
        break;
      }
    }
    lista.removeWhere((item) => (item['id'] ?? '').toString() == id.toString());
    await salvarLista(lista);

    try {
      final numAlvo = (numeroOS ?? removido?['numero_os_origem'] ?? '').toString().trim();
      final idOSAlvo = idOS ?? removido?['id_os_origem'];
      Map<String, dynamic>? row;
      if (idOSAlvo != null) {
        final r = await supabase.from('ordens_servico').select().eq('id', idOSAlvo).maybeSingle().timeout(const Duration(seconds: 5));
        if (r != null) row = Map<String, dynamic>.from(r);
      }
      if (row == null && numAlvo.isNotEmpty) {
        final r = await supabase.from('ordens_servico').select().eq('numero_os', numAlvo).maybeSingle().timeout(const Duration(seconds: 5));
        if (r != null) row = Map<String, dynamic>.from(r);
      }
      if (row != null && row['id'] != null) {
        final st = (row['status'] ?? '').toString().trim().toLowerCase();
        if (st == 'orçamento em aberto' || st == 'orcamento em aberto') {
          await supabase.from('ordens_servico').delete().eq('id', row['id']);
        } else {
          final obsLimpa = (row['observacao_tecnico'] ?? '').toString().replaceAll(_regOrcCloud, '').trim();
          await supabase.from('ordens_servico').update({'observacao_tecnico': obsLimpa}).eq('id', row['id']);
        }
      }
    } catch (_) {}
  }

  static Future<void> limparAntigos90Dias() async {
    try {
      final lista = await _carregarLocal();
      final hoje = DateTime.now();
      final fmt = DateFormat('dd/MM/yyyy');
      bool alterou = false;

      lista.removeWhere((orc) {
        try {
          final dataStr = (orc['data'] ?? '').toString();
          if (dataStr.isNotEmpty) {
            final dt = fmt.parse(dataStr);
            if (hoje.difference(dt).inDays >= 90) {
              alterou = true;
              return true;
            }
          }
        } catch (_) {}
        return false;
      });

      if (alterou) {
        await salvarLista(lista);
      }
    } catch (_) {}
  }
}

// ============================================================================
// 2. TELA CENTRAL DE ORÇAMENTOS: AGUARDANDO, EM ABERTO, APROVADOS E CONCLUÍDOS
// ============================================================================
class TelaListaOrcamentosSalvos extends StatefulWidget {
  const TelaListaOrcamentosSalvos({super.key});

  @override
  State<TelaListaOrcamentosSalvos> createState() => _TelaListaOrcamentosSalvosState();
}

class _TelaListaOrcamentosSalvosState extends State<TelaListaOrcamentosSalvos> {
  List<Map<String, dynamic>> _lista = [];
  List<Map<String, dynamic>> _osAguardandoOrcamento = [];
  List<Map<String, dynamic>> _todasOSDoBanco = [];
  List<Map<String, dynamic>> _todosServicosDoBanco = [];
  String _abaOrcamentos = 'AguardandoOS';
  String _filtro = '';
  bool _carregando = true;

  @override
  void initState() {
    super.initState();
    _iniciar();
  }

  Future<void> _iniciar() async {
    await ServicoOrcamentosSalvos.limparAntigos90Dias();
    final orcs = await ServicoOrcamentosSalvos.carregar();

    List<Map<String, dynamic>> todasOS = [];
    List<Map<String, dynamic>> todosServicos = [];
    List<Map<String, dynamic>> listaOS = [];

    try {
      final resOS = await supabase
          .from('ordens_servico')
          .select()
          .order('id', ascending: false)
          .timeout(const Duration(seconds: 10));
      todasOS = List<Map<String, dynamic>>.from(resOS);
      listaOS = todasOS.where((s) {
        final st = (s['status'] ?? '').toString().trim().toLowerCase();
        return st == 'aguardando orçamento' || st == 'aguardando orcamento';
      }).toList();
    } catch (_) {}

    try {
      final resSrv = await supabase
          .from('servicos')
          .select('id, cliente, status, valor_unitario, quantidade, descricao')
          .order('id', ascending: false)
          .timeout(const Duration(seconds: 10));
      todosServicos = List<Map<String, dynamic>>.from(resSrv);
    } catch (_) {}

    bool alterouLocal = false;
    for (final orc in orcs) {
      final osVinc = _buscarOSVinculada(orc, todasOS);
      final stOSBanco = (osVinc?['status'] ?? '').toString().trim().toLowerCase();
      final stLocal = (orc['status'] ?? 'Pendente').toString().toLowerCase();

      if (osVinc != null && orc['id_os_origem'] == null) {
        orc['id_os_origem'] = osVinc['id'];
        alterouLocal = true;
      }

      if (_estaFaturadoNoBanco(orc, todasOS, todosServicos)) {
        if (!stLocal.contains('faturad') && !stLocal.contains('concluíd') && !stLocal.contains('concluid')) {
          orc['status'] = 'Concluído / Faturado';
          alterouLocal = true;
        }
      } else if (stOSBanco == 'aguardando orçamento' || stOSBanco == 'aguardando orcamento') {
        if (stLocal.startsWith('aprovad')) {
          orc['status'] = 'Aguardando Correção';
          alterouLocal = true;
        }
      }
    }
    if (alterouLocal) {
      await ServicoOrcamentosSalvos.salvarLista(orcs);
    }

    if (mounted) {
      setState(() {
        _lista = orcs;
        _todasOSDoBanco = todasOS;
        _todosServicosDoBanco = todosServicos;
        _osAguardandoOrcamento = listaOS;
        _carregando = false;
      });
    }
  }

  Map<String, dynamic>? _buscarOSVinculada(Map<String, dynamic> orc, List<Map<String, dynamic>> todasOS) {
    final idOrig = (orc['id_os_origem'] ?? '').toString().trim();
    final numOrig = (orc['numero_os_origem'] ?? '').toString().trim().toLowerCase();
    for (final os in todasOS) {
      final osId = (os['id'] ?? '').toString().trim();
      final osNum = (os['numero_os'] ?? '').toString().trim().toLowerCase();
      if (idOrig.isNotEmpty && osId == idOrig) return os;
      if (numOrig.isNotEmpty && osNum.isNotEmpty && (osNum == numOrig || osNum.contains(numOrig))) return os;
    }
    return null;
  }

  bool _estaFaturadoNoBanco(
    Map<String, dynamic> orc,
    List<Map<String, dynamic>> todasOS,
    List<Map<String, dynamic>> todosServicos,
  ) {
    final os = _buscarOSVinculada(orc, todasOS);
    if (os != null) {
      final stOS = (os['status'] ?? '').toString().trim().toLowerCase();
      if (stOS == 'faturada' || stOS == 'faturado' || stOS.contains('faturad') || stOS.contains('concluíd') || stOS.contains('concluid')) {
        return true;
      }
    }

    final numOrig = (orc['numero_os_origem'] ?? '').toString().trim().toLowerCase();
    final cliOrc = (orc['cliente_nome'] ?? '').toString().trim().toLowerCase();
    final double valOrc = (orc['valor_total'] is num) ? (orc['valor_total'] as num).toDouble() : 0.0;

    for (final s in todosServicos) {
      final stSrv = (s['status'] ?? '').toString().trim().toLowerCase();
      final bool srvFaturado = stSrv == 'faturado' || stSrv == 'quitado' || stSrv.startsWith('faturado');
      if (!srvFaturado) continue;

      final descSrv = (s['descricao'] ?? '').toString().toLowerCase();
      if (numOrig.isNotEmpty && descSrv.contains(numOrig)) {
        return true;
      }

      if (cliOrc.isNotEmpty && valOrc > 0) {
        final cliSrv = (s['cliente'] ?? '').toString().trim().toLowerCase();
        final num q = s['quantidade'] is num ? s['quantidade'] : 1;
        final num v = s['valor_unitario'] is num ? s['valor_unitario'] : 0;
        final double totalSrv = (q * v).toDouble();
        if (cliSrv == cliOrc && (totalSrv - valOrc).abs() < 0.50) {
          return true;
        }
      }
    }
    return false;
  }

  bool _ehCanceladoNoBanco(Map<String, dynamic> orc) {
    final os = _buscarOSVinculada(orc, _todasOSDoBanco);
    if (os == null) return false;
    final st = (os['status'] ?? '').toString().trim().toLowerCase();
    return st == 'cancelada' || st.contains('exclu');
  }

  bool _ehFaturado(Map<String, dynamic> o) {
    final st = (o['status'] ?? '').toString().toLowerCase();
    if (st.contains('faturad') || st.contains('quitad') || st.contains('concluíd') || st.contains('concluid') || st.contains('finalizad')) {
      return true;
    }
    return _estaFaturadoNoBanco(o, _todasOSDoBanco, _todosServicosDoBanco);
  }

  void _abrirEdicaoOrcamento(Map<String, dynamic> orc) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TelaEmissaoDoc(
          tipoDoc: 'ORÇAMENTO',
          orcamentoParaEditar: orc,
        ),
      ),
    ).then((_) => _iniciar());
  }

  void _modalDetalhesCompletosOrcamento(Map<String, dynamic> orc, [NumberFormat? moeda]) {
    final fmtMoeda = moeda ?? NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final double total = (orc['valor_total'] is num) ? (orc['valor_total'] as num).toDouble() : 0.0;
    final status = (orc['status'] ?? 'Pendente').toString();
    final bool isConcluido = _ehFaturado(orc);
    final bool isAprovado = !isConcluido && status.toLowerCase().startsWith('aprovad');
    final osVinc = _buscarOSVinculada(orc, _todasOSDoBanco);
    final stOSVinc = (osVinc?['status'] ?? '').toString().trim().toLowerCase();
    final bool liberadoParaCorrecao = stOSVinc == 'aguardando orçamento' || stOSVinc == 'aguardando orcamento' || status.toLowerCase().contains('correção');

    showModalBottomSheet(
      context: context,
      backgroundColor: corCardFundo,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: corCianoEletrico, width: 1.2),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      orc['numero_os_origem'] != null && orc['numero_os_origem'].toString().isNotEmpty
                          ? "O.S. #${orc['numero_os_origem']}"
                          : "ORÇAMENTO",
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.orangeAccent),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: corCianoEletrico.withOpacity(0.2), borderRadius: BorderRadius.circular(6)),
                      child: Text(status.toUpperCase(), style: const TextStyle(color: corCianoEletrico, fontSize: 10, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(orc['cliente_nome'] ?? 'Cliente sem nome', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: corTextoClaro)),
                if (orc['cliente_telefone'] != null && orc['cliente_telefone'].toString().isNotEmpty)
                  Text("📞 ${orc['cliente_telefone']}", style: const TextStyle(fontSize: 12, color: corCianoSuave)),
                if (orc['cliente_endereco'] != null && orc['cliente_endereco'].toString().isNotEmpty)
                  Text("📍 ${orc['cliente_endereco']}", style: const TextStyle(fontSize: 12, color: Colors.grey)),
                const Divider(color: Colors.white24, height: 20),
                const Text("Peças e Serviços Discriminados:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: corCianoEletrico)),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(8)),
                  child: Text(
                    orc['descricao_itens'] != null && orc['descricao_itens'].toString().isNotEmpty
                        ? orc['descricao_itens'].toString().replaceAll(" | ", "\n• ")
                        : 'Nenhum item listado.',
                    style: const TextStyle(fontSize: 12.5, color: corTextoClaro),
                  ),
                ),
                if (orc['laudo_descritivo'] != null && orc['laudo_descritivo'].toString().trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text("Parecer Técnico / Diagnóstico:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: corVerdeWhats)),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: const Color(0x2625D366), borderRadius: BorderRadius.circular(8)),
                    child: Text(CicloOSHelper.limparObservacaoTecnico(orc['laudo_descritivo'].toString()), style: const TextStyle(fontSize: 12, color: corVerdeWhats)),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('VALOR TOTAL:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.white)),
                    Text(fmtMoeda.format(total), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: corCianoEletrico)),
                  ],
                ),
                const SizedBox(height: 16),
                if (!isConcluido && (!isAprovado || liberadoParaCorrecao))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black),
                        icon: const Icon(Icons.edit_note, size: 18),
                        label: const Text('Editar Orçamento', style: TextStyle(fontWeight: FontWeight.bold)),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _abrirEdicaoOrcamento(orc);
                        },
                      ),
                    ),
                  ),
                if (!isConcluido)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(side: const BorderSide(color: corVerdeWhats), foregroundColor: corVerdeWhats),
                        icon: const Icon(Icons.flag_rounded, size: 16),
                        label: const Text('Mover para Concluídos (Já Faturado)'),
                        onPressed: () async {
                          orc['status'] = 'Concluído / Faturado';
                          await ServicoOrcamentosSalvos.salvarOuAtualizar(orc);
                          if (ctx.mounted) Navigator.pop(ctx);
                          _iniciar();
                        },
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: const Color(0x1FFF5252),
                        foregroundColor: Colors.redAccent,
                        side: const BorderSide(color: Colors.redAccent, width: 1.2),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 17),
                      label: const Text('Excluir Orçamento', style: TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _confirmarExcluir(orc);
                      },
                    ),
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.grey)),
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Fechar Detalhes', style: TextStyle(color: Colors.white70)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _modalEnviarOSAguardandoParaCiclo(Map<String, dynamic> os) {
    final motivoCtrl = TextEditingController();
    bool enviando = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Colors.orangeAccent)),
          title: Row(
            children: [
              const Icon(Icons.alt_route_rounded, color: Colors.orangeAccent, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Enviar O.S. #${os['numero_os'] ?? ''} para Gerir Ciclo',
                  style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: Colors.white),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("Cliente: ${os['cliente'] ?? ''}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corCianoSuave)),
                const SizedBox(height: 8),
                const Text(
                  'A O.S. voltará para a Torre de Controle (Gerir Ciclo de O.S.) para que o gestor defina o próximo destino.',
                  style: TextStyle(color: Colors.grey, fontSize: 11),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: motivoCtrl,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Motivo / Observação *',
                    hintText: 'Ex: Falta informação técnica, cliente aguardando retorno...',
                    alignLabelWithHint: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.orangeAccent, foregroundColor: Colors.black),
              onPressed: enviando
                  ? null
                  : () async {
                      final m = motivoCtrl.text.trim();
                      if (m.isEmpty) {
                        ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('Preencha o motivo!')));
                        return;
                      }
                      setD(() => enviando = true);
                      try {
                        final numOS = (os['numero_os'] ?? '').toString();
                        await ServicoOS.atualizarCicloOS(
                          id: os['id'],
                          numeroOS: numOS,
                          novoStatus: CicloOSStatus.aguardandoEscritorio,
                          observacaoTecnico: "[DEVOLVIDO DO ORÇAMENTO]: $m",
                          visualizadoPeloTecnico: false,
                        );
                        await _iniciar();
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(backgroundColor: Colors.green, content: Text('✅ O.S. #$numOS enviada para Gerir Ciclo de O.S.!')),
                          );
                        }
                      } catch (e) {
                        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro: $e')));
                      } finally {
                        if (ctx.mounted) setD(() => enviando = false);
                      }
                    },
              child: const Text('Enviar para Gerir Ciclo de O.S.', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _aprovarEEnviarAoCiclo(Map<String, dynamic> orc) async {
    final confAprov = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: corVerdeWhats)),
        title: const Row(
          children: [
            Icon(Icons.check_circle_outline, color: corVerdeWhats, size: 22),
            SizedBox(width: 8),
            Expanded(child: Text('Aprovar e Enviar p/ Gerir Ciclo?', style: TextStyle(color: corVerdeWhats, fontSize: 15, fontWeight: FontWeight.bold))),
          ],
        ),
        content: Text(
          'O orçamento de "${orc['cliente_nome'] ?? 'Cliente'}" será marcado como APROVADO e enviado direto para Gerir Ciclo de O.S. para você escolher o destino (Bancada, Rua ou Faturamento).',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Aprovar e Enviar'),
          ),
        ],
      ),
    );
    if (confAprov != true) return;

    await _sincronizarOrcamentoParaCicloOS(orc, marcarComoAprovado: true);
    if (mounted) setState(() => _abaOrcamentos = 'Aprovado');
    if (mounted) setState(() => _abaOrcamentos = 'Aprovado');
    if (mounted) setState(() => _abaOrcamentos = 'Aprovado');
  }

  Future<void> _sincronizarOrcamentoParaCicloOS(
    Map<String, dynamic> orc, {
    bool marcarComoAprovado = false,
  }) async {
    try {
      String numOS = (orc['numero_os_origem'] ?? '').toString().trim();
      if (numOS.isEmpty) {
        numOS = orc['id_os_origem'] != null
            ? "OS-${orc['id_os_origem']}"
            : "OS-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}";
      }

      final List<String> itensSemValor = [];
      final Set<String> chavesItens = {};
      if (orc['itens_lista'] != null && orc['itens_lista'] is List) {
        for (final raw in (orc['itens_lista'] as List)) {
          if (raw is Map) {
            final d = (raw['descricao'] ?? '').toString().trim();
            final q = raw['quantidade'];
            final qStr = (q is num) ? (q % 1 == 0 ? q.toInt().toString() : q.toString()) : '1';
            final chv = '${qStr}x $d'.toLowerCase();
            if (d.isNotEmpty && chavesItens.add(chv)) {
              itensSemValor.add("${qStr}x $d");
            }
          }
        }
      } else if ((orc['descricao_itens'] ?? '').toString().trim().isNotEmpty) {
        for (final p in orc['descricao_itens'].toString().split(' | ')) {
          final limpo = CicloOSHelper.ocultarValoresParaTecnico(p).trim();
          final chv = limpo.toLowerCase();
          if (limpo.isNotEmpty && chavesItens.add(chv)) {
            itensSemValor.add(limpo);
          }
        }
      }      final laudoManualCiclo = CicloOSHelper.limparObservacaoTecnico((orc['laudo_descritivo'] ?? '').toString());
      final descBaseCiclo = CicloOSHelper.montarDescricaoEstruturada(
        solicitacaoInicial: laudoManualCiclo.isNotEmpty ? laudoManualCiclo : 'Orçamento enviado (#$numOS)',
        itensPecas: itensSemValor,
      );
      final copiaOrcCiclo = Map<String, dynamic>.from(orc)..remove('sincronizado_nuvem');
      final descEstruturada = '$descBaseCiclo\n\n[ORC_CLOUD]${jsonEncode(copiaOrcCiclo)}[/ORC_CLOUD]'.trim();

      Map<String, dynamic>? osExistente = _buscarOSVinculada(orc, _todasOSDoBanco);
      if (osExistente == null && numOS.isNotEmpty) {
        try {
          final resBusca = await supabase.from('ordens_servico').select().eq('numero_os', numOS).maybeSingle();
          if (resBusca != null) osExistente = Map<String, dynamic>.from(resBusca);
        } catch (_) {}
      }
      dynamic idOSGravada = orc['id_os_origem'] ?? osExistente?['id'];

      if (idOSGravada != null && idOSGravada.toString().trim().isNotEmpty) {
        await ServicoOS.atualizarCicloOS(
          id: idOSGravada,
          numeroOS: numOS,
          novoStatus: CicloOSStatus.aguardandoEscritorio,
          descricaoProblema: descEstruturada,
          observacaoTecnico: "Orçamento enviado para Torre / Ciclo",
          visualizadoPeloTecnico: false,
        );
      } else {
        final payloadNovaOS = {
          'numero_os': numOS,
          'cliente': orc['cliente_nome'] ?? 'Cliente',
          'telefone': orc['cliente_telefone'] ?? '',
          'endereco': orc['cliente_endereco'] ?? '',
          'descricao_problema': descEstruturada,
          'tecnico_designado': 'escritorio',
          'prioridade': 'Normal',
          'status': CicloOSStatus.aguardandoEscritorio,
          'data_abertura': DateFormat('dd/MM/yyyy • HH:mm').format(DateTime.now()),
          'observacao_tecnico': 'Orçamento enviado para Torre / Ciclo',
          'visualizado_pelo_tecnico': false,
        };
        try {
          final ins = await supabase.from('ordens_servico').insert(payloadNovaOS).select('id').timeout(const Duration(seconds: 6));
          if (ins.isNotEmpty) {
            idOSGravada = ins.first['id'];
            if (orc['equipamentos'] != null && orc['equipamentos'] is List && (orc['equipamentos'] as List).isNotEmpty) {
              try {
                await supabase.from('ordens_servico').update({'equipamentos': orc['equipamentos']}).eq('id', idOSGravada).timeout(const Duration(seconds: 5));
              } catch (_) {}
            }
          }
        } catch (_) {
          await ServicoLicencaBugs.aplicarUpdateLocalEEnfileirarOS(
            numeroOS: numOS,
            dados: {
              ...payloadNovaOS,
              if (orc['equipamentos'] != null) 'equipamentos': orc['equipamentos'],
            },
            ehInsert: true,
          );
        }
      }

      if (idOSGravada != null) {
        orc['id_os_origem'] = idOSGravada;
      }
      orc['numero_os_origem'] = numOS;
      if (marcarComoAprovado) {
        orc['status'] = 'Aprovado';
      }
      await ServicoOrcamentosSalvos.salvarOuAtualizar(orc);
      await _iniciar();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: corVerdeWhats,
            content: Text('✅ $numOS enviada para Gerir Ciclo de O.S.!'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao enviar para o ciclo: $e')),
        );
      }
    }
  }

  void _confirmarExcluir(dynamic orcOuId) {
    final String id = (orcOuId is Map) ? (orcOuId['id'] ?? '').toString() : (orcOuId ?? '').toString();
    final String cliente = (orcOuId is Map) ? (orcOuId['cliente_nome'] ?? 'Cliente').toString() : '';
    final String numOS = (orcOuId is Map) ? (orcOuId['numero_os_origem'] ?? '').toString() : '';
    final dynamic idOS = (orcOuId is Map) ? orcOuId['id_os_origem'] : null;
    final double valor = (orcOuId is Map && orcOuId['valor_total'] is num) ? (orcOuId['valor_total'] as num).toDouble() : 0.0;
    final String valorFmt = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$').format(valor);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Colors.redAccent, width: 1.4)),
        title: const Row(
          children: [
            Icon(Icons.delete_forever_rounded, color: Colors.redAccent, size: 22),
            SizedBox(width: 8),
            Expanded(child: Text('Confirmar Exclusão?', style: TextStyle(color: Colors.redAccent, fontSize: 16, fontWeight: FontWeight.bold))),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Deseja realmente excluir este orçamento da Central de Orçamentos?', style: TextStyle(fontSize: 13, color: corTextoClaro)),
            if (cliente.isNotEmpty || numOS.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0x1FFF5252),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.redAccent.withOpacity(0.4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (numOS.isNotEmpty)
                      Text('O.S. Vinculada: #$numOS', style: const TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold, fontSize: 12)),
                    if (cliente.isNotEmpty)
                      Text('Cliente: $cliente', style: const TextStyle(color: corTextoClaro, fontWeight: FontWeight.bold, fontSize: 12.5)),
                    if (valor > 0)
                      Text('Valor: $valorFmt', style: const TextStyle(color: corCianoSuave, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar', style: TextStyle(color: Colors.grey, fontWeight: FontWeight.bold)),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            icon: const Icon(Icons.delete_outline_rounded, size: 16),
            label: const Text('Sim, Excluir', style: TextStyle(fontWeight: FontWeight.bold)),
            onPressed: () async {
              await ServicoOrcamentosSalvos.excluir(id, numeroOS: numOS, idOS: idOS);
              if (ctx.mounted) Navigator.pop(ctx);
              _iniciar();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(backgroundColor: Colors.redAccent, content: Text('🗑️ Orçamento excluído com sucesso!')),
                );
              }
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

    final validos = _lista.where((o) => !_ehCanceladoNoBanco(o)).toList();
    final concluidos = validos.where((o) => _ehFaturado(o)).toList();
    final ativos = validos.where((o) => !_ehFaturado(o)).toList();

    final abertos = ativos.where((o) {
      final st = (o['status'] ?? '').toString().toLowerCase();
      return !st.startsWith('aprovad');
    }).toList();

    final aprovados = ativos.where((o) {
      final st = (o['status'] ?? '').toString().toLowerCase();
      return st.startsWith('aprovad');
    }).toList();

    return Scaffold(
      body: Column(
        children: [
          BannerOSPrime(
            subtituloTela: 'Central de Orçamentos',
            exibirBotaoVoltar: true,
            acaoDireita: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: corCianoEletrico,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('+ Orçamento Direto', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
              onPressed: () {
                final numOS = 'OS-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => TelaEmissaoDoc(
                      tipoDoc: 'ORÇAMENTO',
                      orcamentoParaEditar: {
                        'numero_os_origem': numOS,
                        'titulo_destaque': 'ORÇAMENTO - $numOS',
                        'status': 'Pendente',
                      },
                    ),
                  ),
                ).then((_) {
                  if (mounted) setState(() => _abaOrcamentos = 'Aberto');
                  _iniciar();
                });
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _botaoAbaOrcamento('AguardandoOS', "📋 Aguardando (${_osAguardandoOrcamento.length})", Colors.orangeAccent),
                  const SizedBox(width: 4),
                  _botaoAbaOrcamento('Aberto', "🟡 Em Aberto (${abertos.length})", Colors.amberAccent),
                  const SizedBox(width: 4),
                  _botaoAbaOrcamento('Aprovado', "✅ Aprovados (${aprovados.length})", corVerdeWhats),
                  const SizedBox(width: 4),
                  _botaoAbaOrcamento('Concluido', "🏁 Concluídos (${concluidos.length})", corCianoEletrico),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: TextField(
              decoration: const InputDecoration(
                hintText: 'Filtrar por cliente, O.S. ou peça...',
                prefixIcon: Icon(Icons.search, color: corCianoEletrico, size: 18),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _filtro = v),
            ),
          ),
          Expanded(
            child: _carregando
                ? const Center(child: CircularProgressIndicator(color: corCianoEletrico))
                : _abaOrcamentos == 'AguardandoOS'
                    ? _construirListaOSAguardando()
                    : _construirListaOrcamentos(
                        _abaOrcamentos == 'Aberto'
                            ? abertos
                            : (_abaOrcamentos == 'Aprovado' ? aprovados : concluidos),
                        moeda,
                      ),
          ),
        ],
      ),
    );
  }

  Widget _botaoAbaOrcamento(String id, String rotulo, Color cor) {
    final sel = _abaOrcamentos == id;
    return InkWell(
      onTap: () => setState(() => _abaOrcamentos = id),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: sel ? cor.withOpacity(0.22) : corCardFundo,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: sel ? cor : Colors.white12, width: sel ? 1.4 : 1),
        ),
        child: Center(
          child: Text(
            rotulo,
            style: TextStyle(
              color: sel ? cor : Colors.grey,
              fontWeight: sel ? FontWeight.bold : FontWeight.normal,
              fontSize: 10.5,
            ),
          ),
        ),
      ),
    );
  }

  Widget _construirListaOSAguardando() {
    final filtrados = _osAguardandoOrcamento.where((s) {
      if (_filtro.isEmpty) return true;
      final c = (s['cliente'] ?? '').toString().toLowerCase();
      final n = (s['numero_os'] ?? '').toString().toLowerCase();
      final t = (s['tecnico_designado'] ?? '').toString().toLowerCase();
      final p = _filtro.toLowerCase();
      return c.contains(p) || n.contains(p) || t.contains(p);
    }).toList();

    if (filtrados.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Nenhuma O.S. aguardando orçamento no momento.\nQuando Gerir Ciclo de O.S. encaminhar uma O.S., ela aparecerá aqui!',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey, fontSize: 13),
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: filtrados.length,
      itemBuilder: (_, i) {
        final s = filtrados[i];
        final numOS = (s['numero_os'] ?? 'S/N').toString();
        final cliente = (s['cliente'] ?? 'Cliente').toString();
        final sec = CicloOSHelper.parsearDescricao((s['descricao_problema'] ?? '').toString());
        final obsLimpaAgu = CicloOSHelper.limparObservacaoTecnico(s['observacao_tecnico']?.toString());
        final solLimpaAgu = CicloOSHelper.limparObservacaoTecnico(sec.solicitacaoInicial);
        final laudo = jaTemOrcamento
            ? (obsLimpaAgu.toLowerCase().contains('enviado')
                ? 'Orçamento enviado para Torre / Ciclo'
                : 'Orçamento emitido — pronto para envio')
            : (obsLimpaAgu.isNotEmpty ? obsLimpaAgu : solLimpaAgu);

        final orcAnterior = ServicoOrcamentosSalvos.encontrarPorOS(
          _lista,
          idOS: s['id'],
          numeroOS: numOS,
        );
        final bool jaTemOrcamento = orcAnterior != null;

        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Colors.orangeAccent, width: 1.2)),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text("O.S. #$numOS", style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.orangeAccent, fontSize: 13)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: (jaTemOrcamento ? Colors.amberAccent : Colors.orangeAccent).withOpacity(0.18), borderRadius: BorderRadius.circular(4)),
                      child: Text(
                        jaTemOrcamento ? 'CORRIGIR ORÇAMENTO' : 'AGUARDANDO ORÇAMENTO',
                        style: TextStyle(color: jaTemOrcamento ? Colors.amberAccent : Colors.orangeAccent, fontSize: 9.5, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(cliente, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: corTextoClaro)),
                if (s['endereco'] != null && s['endereco'].toString().isNotEmpty)
                  Text("📍 ${s['endereco']}", style: const TextStyle(fontSize: 11, color: Colors.grey)),
                Text("👤 Técnico: ${s['tecnico_designado'] ?? 'Técnico'}", style: const TextStyle(fontSize: 11, color: corCianoSuave)),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(6)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("Parecer / Solicitação: $laudo", style: const TextStyle(fontSize: 11.5, color: corTextoClaro)),
                      if (sec.itensPecas.isNotEmpty) ...[
                        const Divider(height: 8, color: Colors.white12),
                        Text("Peças já listadas:\n${sec.itensPecas.map((e) => '• $e').join('\n')}", style: const TextStyle(fontSize: 11, color: corCianoSuave)),
                      ],
                    ],
                  ),
                ),
                const Divider(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.end,
                    children: [
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Colors.orangeAccent),
                          foregroundColor: Colors.orangeAccent,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        ),
                        icon: const Icon(Icons.alt_route_rounded, size: 14),
                        label: const Text('Enviar para Gerir Ciclo de O.S.', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10.5)),
                        onPressed: () => _modalEnviarOSAguardandoParaCiclo(s),
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: jaTemOrcamento ? corCianoEletrico : Colors.amberAccent,
                          foregroundColor: Colors.black,
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: Icon(jaTemOrcamento ? Icons.edit_document : Icons.receipt_long, size: 15),
                        label: Text(
                          jaTemOrcamento ? 'Corrigir Orçamento' : 'Criar Orçamento desta O.S.',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
                        ),
                        onPressed: () {
                          final Map<String, dynamic> dadosParaEditar = jaTemOrcamento
                              ? {
                                  ...orcAnterior,
                                  'id_os_origem': s['id'],
                                  'numero_os_origem': numOS,
                                  'laudo_descritivo': CicloOSHelper.limparObservacaoTecnico((orcAnterior['laudo_descritivo'] ?? '').toString()),
                                }
                              : {
                                  'id_os_origem': s['id'],
                                  'numero_os_origem': numOS,
                                  'titulo_destaque': 'ORÇAMENTO - $numOS',
                                  'laudo_descritivo': '',
                                  if (sec.itensPecas.isNotEmpty)
                                    'itens_lista': sec.itensPecas.map((txt) => {'descricao': txt, 'quantidade': 1, 'valor_unitario': 0.0}).toList(),
                                  if (s['equipamentos'] != null) 'equipamentos': s['equipamentos'],
                                };

                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => TelaEmissaoDoc(
                                tipoDoc: 'ORÇAMENTO',
                                clienteInicial: DadosCliente(
                                  nome: cliente,
                                  telefone: s['telefone'] ?? '',
                                  endereco: s['endereco'] ?? '',
                                  documento: (s['cpf_cnpj'] ?? s['documento'] ?? '').toString(),
                                ),
                                orcamentoParaEditar: dadosParaEditar,
                              ),
                            ),
                          ).then((_) => _iniciar());
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _construirListaOrcamentos(List<Map<String, dynamic>> lista, NumberFormat moeda) {
    final filtrados = lista.where((o) {
      if (_filtro.isEmpty) return true;
      final f = _filtro.toLowerCase();
      final c = (o['cliente_nome'] ?? '').toString().toLowerCase();
      final d = (o['descricao_itens'] ?? '').toString().toLowerCase();
      final n = (o['numero_os_origem'] ?? '').toString().toLowerCase();
      return c.contains(f) || d.contains(f) || n.contains(f);
    }).toList();

    if (filtrados.isEmpty) {
      String vazioMsg = 'Nenhum orçamento em aberto.';
      if (_abaOrcamentos == 'Aprovado') vazioMsg = 'Nenhum orçamento aprovado pendente no momento.';
      if (_abaOrcamentos == 'Concluido') vazioMsg = 'Nenhum orçamento concluído / faturado ainda.';
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(vazioMsg, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey, fontSize: 13)),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: filtrados.length,
      itemBuilder: (_, i) {
        final orc = filtrados[i];
        final double total = (orc['valor_total'] is num) ? (orc['valor_total'] as num).toDouble() : 0.0;
        final statusLocal = (orc['status'] ?? 'Pendente').toString();
        final bool isConcluido = _ehFaturado(orc);
        final bool isAprovado = !isConcluido && statusLocal.toLowerCase().startsWith('aprovad');
        final osVinc = _buscarOSVinculada(orc, _todasOSDoBanco);
        final String statusOSNoCiclo = (osVinc?['status'] ?? '').toString().trim();
        final String numOS = (orc['numero_os_origem'] ?? '').toString().trim();
        final bool podeEditarComUmClique = !isConcluido && !isAprovado;

        Color corBadge = Colors.amberAccent;
        String textoBadge = '🟡 AGUARDANDO CLIENTE';
        if (isConcluido) {
          corBadge = corCianoEletrico;
          textoBadge = '🏁 CONCLUÍDO / FATURADO';
        } else if (isAprovado) {
          corBadge = corVerdeWhats;
          textoBadge = statusOSNoCiclo.isNotEmpty
              ? "🟢 APROVADO • CICLO: ${statusOSNoCiclo.toUpperCase()}"
              : '🟢 APROVADO • NO CICLO DE O.S.';
        } else if (statusLocal.toLowerCase().contains('correção')) {
          corBadge = Colors.orangeAccent;
          textoBadge = '✏️ AGUARDANDO CORREÇÃO';
        }

        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: corBadge.withAlpha(90)),
          ),
          child: InkWell(
            // 1 clique em Em Aberto já carrega para edição; Aprovado/Concluído abre detalhes (travado contra edição sem Gerir Ciclo)
            onTap: () => _abrirEdicaoOrcamento(orc),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(color: corBadge.withOpacity(0.15), borderRadius: BorderRadius.circular(6)),
                          child: Text(
                            textoBadge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: corBadge, fontSize: 10, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(orc['data'] ?? '', style: const TextStyle(fontSize: 10.5, color: Colors.grey)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (numOS.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: Colors.orangeAccent.withOpacity(0.18), borderRadius: BorderRadius.circular(4)),
                          child: Text("#$numOS", style: const TextStyle(color: Colors.orangeAccent, fontSize: 10.5, fontWeight: FontWeight.bold)),
                        ),
                      Expanded(
                        child: Text(
                          orc['cliente_nome'] ?? 'Cliente sem nome',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5, color: corTextoClaro),
                        ),
                      ),
                    ],
                  ),
                  if (orc['cliente_telefone'] != null && orc['cliente_telefone'].toString().isNotEmpty)
                    Text("📞 ${orc['cliente_telefone']}", style: const TextStyle(fontSize: 11, color: Colors.grey)),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(6)),
                    child: Text(
                      (orc['descricao_itens'] ?? '').toString().replaceAll(' | ', '\n• '),
                      style: const TextStyle(fontSize: 12, color: corTextoClaro),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('TOTAL:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: corTextoClaro)),
                      Text(moeda.format(total), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                    ],
                  ),
                  const Divider(height: 14),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (podeEditarComUmClique)
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: corCianoEletrico),
                            foregroundColor: corCianoEletrico,
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          ),
                          icon: const Icon(Icons.edit_note, size: 14),
                          label: const Text('Editar Orçamento', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                          onPressed: () => _abrirEdicaoOrcamento(orc),
                        ),
                      if (!isAprovado && !isConcluido)
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: corVerdeWhats,
                            foregroundColor: Colors.white,
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          ),
                          icon: const Icon(Icons.check_circle_outline, size: 15),
                          label: const Text('Aprovar', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          onPressed: () => _aprovarEEnviarAoCiclo(orc),
                        ),
                      if (isAprovado && !isConcluido)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: corVerdeWhats.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: corVerdeWhats.withOpacity(0.4)),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.check_circle_outline, size: 12, color: corVerdeWhats),
                              SizedBox(width: 4),
                              Text('Em andamento no Gerir Ciclo de O.S.', style: TextStyle(fontSize: 10, color: corVerdeWhats, fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                      if (isConcluido)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: corCianoEletrico.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: corCianoEletrico.withOpacity(0.5)),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.lock_rounded, size: 12, color: corCianoEletrico),
                              SizedBox(width: 4),
                              Text('FATURADO / CONCLUÍDO', style: TextStyle(fontSize: 10, color: corCianoEletrico, fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          backgroundColor: const Color(0x1FFF5252),
                          foregroundColor: Colors.redAccent,
                          side: const BorderSide(color: Colors.redAccent, width: 1.1),
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: const Icon(Icons.delete_outline_rounded, size: 15),
                        label: const Text('Excluir', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                        onPressed: () => _confirmarExcluir(orc),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
class TelaEmissaoDoc extends StatefulWidget {
  final String tipoDoc;
  final DadosCliente? clienteInicial;
  final Map<String, dynamic>? orcamentoParaEditar;

  const TelaEmissaoDoc({
    super.key,
    required this.tipoDoc,
    this.clienteInicial,
    this.orcamentoParaEditar,
  });

  @override
  State<TelaEmissaoDoc> createState() => _TelaEmissaoDocState();
}

class _TelaEmissaoDocState extends State<TelaEmissaoDoc> {
  DadosCliente? _clienteAtual;
  final _destaqueCtrl = TextEditingController();
  final _obsCtrl = TextEditingController();
  final _laudoCampoCtrl = TextEditingController();
  late final TextEditingController _dataDocCtrl;

  final List<ItemServico> _itens = [];
  final List<EquipamentoRelatorio> _equipamentos = [];
  final List<FotoRelatorio> _fotos = [];
  final ImagePicker _picker = ImagePicker();
  bool _gerandoPdf = false;
  dynamic _idServicoFaturamentoOrigem;
  dynamic _idOSOrigem;
  String? _numeroOSOrigem;
  String? _idOrcamentoEditando;

  double get _totalGeral => _itens.fold(0.0, (acc, item) => acc + item.subtotal);

  @override
  void initState() {
    super.initState();
    _clienteAtual = widget.clienteInicial;
    _dataDocCtrl = TextEditingController(text: DateFormat('dd/MM/yyyy').format(DateTime.now()));

    if (widget.orcamentoParaEditar != null) {
      final orc = widget.orcamentoParaEditar!;
      _idOrcamentoEditando = orc['id']?.toString();
      _idOSOrigem = orc['id_os_origem'];
      _numeroOSOrigem = orc['numero_os_origem']?.toString();

      if ((orc['cliente_nome'] ?? '').toString().trim().isNotEmpty) {
        _clienteAtual = DadosCliente(
          nome: orc['cliente_nome'] ?? '',
          telefone: orc['cliente_telefone'] ?? '',
          documento: orc['cliente_documento'] ?? '',
          endereco: orc['cliente_endereco'] ?? '',
        );
      }

      _destaqueCtrl.text = (orc['titulo_destaque'] ?? '').toString().isNotEmpty
          ? orc['titulo_destaque'].toString()
          : (_numeroOSOrigem != null && _numeroOSOrigem!.isNotEmpty ? 'ORÇAMENTO - $_numeroOSOrigem' : '');
      _obsCtrl.text = orc['obs'] ?? '';
      _laudoCampoCtrl.text = CicloOSHelper.limparObservacaoTecnico(orc['laudo_descritivo']?.toString());
      if (orc['data'] != null && orc['data'].toString().isNotEmpty) {
        _dataDocCtrl.text = orc['data'];
      }

      if (orc['itens_lista'] != null && orc['itens_lista'] is List) {
        for (final e in (orc['itens_lista'] as List)) {
          if (e is Map) {
            _itens.add(ItemServico.fromMap(Map<String, dynamic>.from(e)));
          }
        }
      }
      if (_itens.isEmpty) {
        final double val = (orc['valor_total'] is num) ? (orc['valor_total'] as num).toDouble() : 0.0;
        _itens.addAll(_converterDescricaoEmItens(orc['descricao_itens'] ?? '', val));
      }

      if (orc['equipamentos'] != null && orc['equipamentos'] is List) {
        for (var e in (orc['equipamentos'] as List)) {
          if (e is Map) {
            _equipamentos.add(EquipamentoRelatorio.fromMap(Map<String, dynamic>.from(e)));
          }
        }
      }
      if (_itens.isEmpty && _equipamentos.any((eq) => eq.itens.isNotEmpty)) {
        for (final eq in _equipamentos) {
          for (final it in eq.itens) {
            _itens.add(ItemServico(
              descricao: it.descricao,
              quantidade: it.quantidade,
              valorUnitario: it.valorUnitario,
              equipamentoId: eq.id,
              equipamentoNome: eq.tituloResumo,
            ));
          }
        }
      }
    }
  }

  @override
  void dispose() {
    _destaqueCtrl.dispose();
    _obsCtrl.dispose();
    _laudoCampoCtrl.dispose();
    _dataDocCtrl.dispose();
    super.dispose();
  }

  Future<void> _selecionarData() async {
    final fmt = DateFormat('dd/MM/yyyy');
    DateTime inicial = DateTime.now();
    try {
      if (_dataDocCtrl.text.isNotEmpty) inicial = fmt.parse(_dataDocCtrl.text);
    } catch (_) {}

    final DateTime? selecionada = await showDatePicker(
      context: context,
      initialDate: inicial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      builder: (ctx, child) => Theme(
        data: ThemeData.dark().copyWith(
          colorScheme: const ColorScheme.dark(
            primary: corCianoEletrico,
            onPrimary: Colors.black,
            surface: corCardFundo,
            onSurface: corTextoClaro,
          ),
        ),
        child: child!,
      ),
    );

    if (selecionada != null) {
      setState(() {
        _dataDocCtrl.text = fmt.format(selecionada);
      });
    }
  }

  void _modalEquipamentoDialog([int? indexEdit]) {
    final bool isEd = indexEdit != null;
    final tipoC = TextEditingController(text: isEd ? _equipamentos[indexEdit].tipo : '');
    final marcaC = TextEditingController(text: isEd ? _equipamentos[indexEdit].marca : '');
    final modeloC = TextEditingController(text: isEd ? _equipamentos[indexEdit].modelo : '');
    final potenciaC = TextEditingController(text: isEd ? _equipamentos[indexEdit].potencia : '');
    final tensaoC = TextEditingController(text: isEd ? _equipamentos[indexEdit].tensao : '');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
        title: Text(isEd ? '✏️ Editar Equipamento' : '⚙️ Equipamento do Orçamento', style: const TextStyle(color: corCianoEletrico, fontSize: 15)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: tipoC,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Tipo de Equipamento', hintText: 'Ex: Bomba de Recalque 1, Motor...', isDense: true),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: TextField(controller: marcaC, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Marca', isDense: true))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: modeloC, decoration: const InputDecoration(labelText: 'Modelo', isDense: true))),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: TextField(controller: potenciaC, decoration: const InputDecoration(labelText: 'Potência', isDense: true))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: tensaoC, decoration: const InputDecoration(labelText: 'Tensão', isDense: true))),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6)),
            child: const Text('Salvar'),
            onPressed: () {
              if (tipoC.text.trim().isEmpty) return;
              setState(() {
                final eq = EquipamentoRelatorio(
                  tipo: tipoC.text.trim(),
                  marca: marcaC.text.trim().isNotEmpty ? marcaC.text.trim() : '-',
                  modelo: modeloC.text.trim().isNotEmpty ? modeloC.text.trim() : '-',
                  potencia: potenciaC.text.trim().isNotEmpty ? potenciaC.text.trim() : '-',
                  tensao: tensaoC.text.trim().isNotEmpty ? tensaoC.text.trim() : '-',
                );
                if (isEd) {
                  _equipamentos[indexEdit] = eq;
                } else {
                  _equipamentos.add(eq);
                }
              });
              Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _marcarServicoComoFaturadoSeAplicavel() async {
    if (widget.tipoDoc == 'RECIBO' && _idServicoFaturamentoOrigem != null) {
      try {
        await supabase.from('servicos').update({
          'status': 'Faturado',
          'data': _dataDocCtrl.text.trim(),
        }).eq('id', _idServicoFaturamentoOrigem);

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(backgroundColor: corVerdeWhats, content: Text('✅ Serviço vinculado foi marcado como FATURADO na nuvem!')),
          );
        }
      } catch (_) {}
    }
  }

  List<ItemServico> _converterDescricaoEmItens(String descricao, num valorTotal) {
    if (descricao.trim().isEmpty) return [];
    final partes = descricao.split(' | ');
    final List<ItemServico> resultado = [];

    for (var p in partes) {
      final itemStr = p.trim();
      final regexCompleto = RegExp(r'^(\d+(?:\.\d+)?)\s*x\s*(.*?)\s*\(\s*R\$\s*(\d+(?:[\.,]\d+)?)\s*\)$');
      final matchCompleto = regexCompleto.firstMatch(itemStr);

      if (matchCompleto != null) {
        final q = double.tryParse(matchCompleto.group(1)!) ?? 1;
        final d = matchCompleto.group(2) ?? '';
        final v = double.tryParse(matchCompleto.group(3)!.replaceAll(',', '.')) ?? 0;
        resultado.add(ItemServico(descricao: d, quantidade: q, valorUnitario: v));
        continue;
      }

      final regexSimples = RegExp(r'^(\d+(?:\.\d+)?)\s*x\s*(.*)$');
      final matchSimples = regexSimples.firstMatch(itemStr);
      if (matchSimples != null) {
        final q = double.tryParse(matchSimples.group(1)!) ?? 1;
        final d = matchSimples.group(2) ?? '';
        resultado.add(ItemServico(descricao: d, quantidade: q, valorUnitario: 0.0));
        continue;
      }

      resultado.add(ItemServico(descricao: itemStr, quantidade: 1, valorUnitario: 0.0));
    }

    if (resultado.length == 1 && resultado.first.valorUnitario == 0 && valorTotal > 0) {
      resultado.first.valorUnitario = valorTotal.toDouble() / resultado.first.quantidade;
    }

    return resultado;
  }

  Future<void> _salvarOrcamentoNaLista({bool mostrarFeedback = true, bool devolverParaCicloSeVinculado = false}) async {
    if (_clienteAtual == null || _itens.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Selecione o cliente e adicione itens!')));
      return;
    }

    if (_numeroOSOrigem == null || _numeroOSOrigem!.trim().isEmpty) {
      _numeroOSOrigem = "OS-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}";
    }
    final numOSOficial = _numeroOSOrigem!.trim();

    for (final eq in _equipamentos) {
      eq.itens = _itens
          .where((it) =>
              (it.equipamentoId.trim().isNotEmpty && it.equipamentoId.trim() == eq.id.trim()) ||
              (it.equipamentoId.trim().isEmpty &&
                  it.equipamentoNome.trim().isNotEmpty &&
                  it.equipamentoNome.trim().toLowerCase() == eq.tituloResumo.trim().toLowerCase()))
          .map((it) => ItemServico(
                descricao: it.descricao,
                quantidade: it.quantidade,
                valorUnitario: it.valorUnitario,
                equipamentoId: eq.id,
                equipamentoNome: eq.tituloResumo,
              ))
          .toList();
    }

    final descricaoItens = _itens.map((e) {
      final qStr = (e.quantidade % 1 == 0) ? e.quantidade.toInt().toString() : e.quantidade.toString();
      final prefEq = e.equipamentoNome.trim().isNotEmpty ? "[${e.equipamentoNome.trim()}] " : "";
      return "$prefEq${qStr}x ${e.descricao} (R\$ ${e.valorUnitario.toStringAsFixed(2)})";
    }).join(' | ');

    final statusAnterior = (widget.orcamentoParaEditar?['status'] ?? 'Pendente').toString();
    String novoStatusOrc = statusAnterior.trim().isEmpty ? 'Pendente' : statusAnterior;
    if (novoStatusOrc.toLowerCase().contains('correção') || novoStatusOrc.toLowerCase().contains('correcao')) {
      novoStatusOrc = 'Pendente';
    }

    final tituloDestaqueFinal = _destaqueCtrl.text.trim().isNotEmpty
        ? (_destaqueCtrl.text.contains(numOSOficial) ? _destaqueCtrl.text.trim() : "${_destaqueCtrl.text.trim()} - $numOSOficial")
        : "ORÇAMENTO - $numOSOficial";

    final orc = {
      'id': _idOrcamentoEditando ?? DateTime.now().millisecondsSinceEpoch.toString(),
      'cliente_nome': _clienteAtual!.nome,
      'cliente_telefone': _clienteAtual!.telefone,
      'cliente_documento': _clienteAtual!.documento,
      'cliente_endereco': _clienteAtual!.enderecoCompleto,
      'titulo_destaque': tituloDestaqueFinal,
      'descricao_itens': descricaoItens,
      'itens_lista': _itens.map((e) => e.toMap()).toList(),
      'laudo_descritivo': _laudoCampoCtrl.text.trim(),
      'obs': _obsCtrl.text.trim(),
      'valor_total': _totalGeral,
      'data': _dataDocCtrl.text.trim(),
      'status': novoStatusOrc,
      'equipamentos': _equipamentos.map((e) => e.toMap()).toList(),
      if (_idOSOrigem != null) 'id_os_origem': _idOSOrigem,
      'numero_os_origem': numOSOficial,
    };

        await ServicoOrcamentosSalvos.salvarOuAtualizar(orc);
    _idOrcamentoEditando = orc['id']?.toString();
    _idOSOrigem = orc['id_os_origem'];

    if (mostrarFeedback && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(backgroundColor: Colors.green, content: Text('💾 Orçamento #$numOSOficial salvo (Online + Offline)!')),
      );
    }
  }

  Future<void> _dispararImpressaoOuCompartilhamento(bool diretoParaImpressao) async {
    if (_clienteAtual == null || _itens.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Selecione o cliente e adicione itens!')));
      return;
    }

    if (_numeroOSOrigem == null || _numeroOSOrigem!.trim().isEmpty) {
      _numeroOSOrigem = "OS-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}";
    }
    final numOSOficial = _numeroOSOrigem!;

    final tituloDestaqueFinal = _destaqueCtrl.text.trim().isNotEmpty
        ? (_destaqueCtrl.text.contains(numOSOficial) ? _destaqueCtrl.text.trim() : "${_destaqueCtrl.text.trim()} - $numOSOficial")
        : "${widget.tipoDoc} - $numOSOficial";

    setState(() => _gerandoPdf = true);
    try {
      final cliSanitizado = _clienteAtual!.nome.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final osSanitizado = numOSOficial.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final nomeArquivoOficial = 'Orcamento_${osSanitizado}_$cliSanitizado.pdf';

      final Uint8List bytesPdf = await PdfEngine.gerarBytesPdf(
        tipoDoc: widget.tipoDoc,
        cliente: _clienteAtual!,
        destaque: tituloDestaqueFinal,
        itens: _itens,
        obs: '${_obsCtrl.text.trim()} | Ref. O.S. Nº $numOSOficial | Data de Emissão: ${_dataDocCtrl.text.trim()}'.trim(),
        laudoDescritivo: _laudoCampoCtrl.text.trim(),
        equipamentos: _equipamentos,
        fotos: _fotos,
      );

      await _salvarOrcamentoNaLista(mostrarFeedback: false, devolverParaCicloSeVinculado: true);
      await _marcarServicoComoFaturadoSeAplicavel();

      final totalFmt = NumberFormat.currency(locale: 'pt_BR', symbol: r'R$').format(_totalGeral);
      final textoCompartilhamento = diretoParaImpressao
          ? "Imprimir ${widget.tipoDoc} #$numOSOficial - ${_clienteAtual!.nome}"
          : "Olá ${_clienteAtual!.nome}! Segue ${widget.tipoDoc} (#$numOSOficial) no valor de $totalFmt (${_dataDocCtrl.text.trim()}). Qualquer dúvida estamos à disposição!";

      await ServicoArquivoUniversal.compartilharOuBaixarPdf(
        bytesPdf,
        nomeArquivoOficial,
        textoCompartilhamento,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: corVerdeWhats,
            content: Text(
              kIsWeb
                  ? (diretoParaImpressao ? '🖨️ PDF $nomeArquivoOficial salvo e pronto para impressão!' : '📄 PDF $nomeArquivoOficial baixado com sucesso!')
                  : '📄 PDF gerado e pronto para compartilhamento!',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro: $e')));
    } finally {
      if (mounted) setState(() => _gerandoPdf = false);
    }
  }

    void _modalPuxarDoFaturamento() async {
    List<Map<String, dynamic>> pendentes = [];
    try {
      final res = await supabase.from('servicos').select().order('id', ascending: false).timeout(const Duration(seconds: 15));
      pendentes = res.where((s) => s['status'] != 'Faturado').toList();
    } catch (_) {}

    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: corCardFundo,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20)), side: BorderSide(color: corCianoEletrico)),
      builder: (ctx) {
        String f = '';
        return StatefulBuilder(
          builder: (ctx, setS) {
            final filtrados = pendentes.where((s) {
              final c = (s['cliente'] ?? '').toString().toLowerCase();
              final d = (s['descricao'] ?? '').toString().toLowerCase();
              return c.contains(f) || d.contains(f);
            }).toList();

            return Container(
              padding: const EdgeInsets.all(14),
              height: MediaQuery.of(context).size.height * 0.75,
              child: Column(
                children: [
                  const Text('📥 Puxar Trabalho do Faturamento', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: corCianoEletrico)),
                  const SizedBox(height: 8),
                  TextField(
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search, color: corCianoEletrico, size: 18), hintText: 'Pesquisar cliente ou serviço...', isDense: true),
                    onChanged: (v) => setS(() => f = v.toLowerCase()),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: filtrados.isEmpty
                        ? const Center(child: Text('Nenhum serviço a faturar encontrado.', style: TextStyle(color: Colors.grey, fontSize: 12)))
                        : ListView.builder(
                            itemCount: filtrados.length,
                            itemBuilder: (_, i) {
                              final s = filtrados[i];
                              final num val = s['valor_unitario'] is num ? s['valor_unitario'] : 0;
                              return Card(
                                margin: const EdgeInsets.only(bottom: 6),
                                child: ListTile(
                                  dense: true,
                                  title: Text(s['cliente'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro)),
                                  subtitle: Text("${s['descricao']}\nValor: R\$ ${val.toStringAsFixed(2)}", style: const TextStyle(color: corCianoSuave, fontSize: 11)),
                                  onTap: () {
                                    setState(() {
                                      _idServicoFaturamentoOrigem = s['id'];
                                      _clienteAtual = DadosCliente(
                                        nome: s['cliente'] ?? '',
                                        telefone: s['telefone'] ?? '',
                                        documento: s['cpf_cnpj'] ?? '',
                                        endereco: s['endereco'] ?? '',
                                      );
                                      _destaqueCtrl.text = 'RECIBO DE PAGAMENTO QUITADO';
                                      _itens.clear();
                                      _itens.addAll(_converterDescricaoEmItens(s['descricao'] ?? '', val));
                                      _obsCtrl.text = "Atendimento técnico: ${s['tecnico'] ?? 'Equipe ELÉTRO HEINZEN'}";
                                    });
                                    Navigator.pop(ctx);
                                  },
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _modalPuxarDaOS() async {
    List<Map<String, dynamic>> pendentes = [];
    try {
      final res = await supabase
          .from('ordens_servico')
          .select()
          .order('id', ascending: false)
          .timeout(const Duration(seconds: 15));
      pendentes = List<Map<String, dynamic>>.from(res).where((s) {
        final st = (s['status'] ?? '').toString().trim().toLowerCase();
        return st != 'faturada' && st != 'cancelada' && !st.contains('exclu');
      }).toList();
    } catch (_) {}

    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: corCardFundo,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: Colors.amber),
      ),
      builder: (ctx) {
        String f = '';
        return StatefulBuilder(
          builder: (ctx, setS) {
            final filtrados = pendentes.where((s) {
              final c = (s['cliente'] ?? '').toString().toLowerCase();
              final n = (s['numero_os'] ?? '').toString().toLowerCase();
              final t = (s['tecnico_designado'] ?? '').toString().toLowerCase();
              final p = (s['descricao_problema'] ?? '').toString().toLowerCase();
              return c.contains(f) || n.contains(f) || t.contains(f) || p.contains(f);
            }).toList();

            return Container(
              padding: const EdgeInsets.all(14),
              height: MediaQuery.of(context).size.height * 0.75,
              child: Column(
                children: [
                  const Text('📥 Puxar O.S. Existente', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.amber)),
                  const SizedBox(height: 8),
                  TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search, color: Colors.amber, size: 18),
                      hintText: 'Pesquisar cliente, Nº da O.S. ou técnico...',
                      isDense: true,
                    ),
                    onChanged: (v) => setS(() => f = v.toLowerCase()),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: filtrados.isEmpty
                        ? const Center(
                            child: Text('Nenhuma O.S. disponível encontrada.', style: TextStyle(color: Colors.grey, fontSize: 12)),
                          )
                        : ListView.builder(
                            itemCount: filtrados.length,
                            itemBuilder: (_, i) {
                              final s = filtrados[i];
                              final numOS = s['numero_os'] ?? 'S/N';
                              final cliente = s['cliente'] ?? 'Sem Nome';
                              final sec = CicloOSHelper.parsearDescricao((s['descricao_problema'] ?? '').toString());
                              final laudo = (s['observacao_tecnico'] != null && s['observacao_tecnico'].toString().trim().isNotEmpty)
                                  ? s['observacao_tecnico'].toString().trim()
                                  : sec.solicitacaoInicial;

                              return Card(
                                margin: const EdgeInsets.only(bottom: 6),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  side: BorderSide(color: Colors.amber.withOpacity(0.35)),
                                ),
                                child: ListTile(
                                  dense: true,
                                  title: Text(
                                    "O.S. #$numOS • $cliente",
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro),
                                  ),
                                  subtitle: Text(
                                    "Status: ${s['status'] ?? ''} • Técnico: ${s['tecnico_designado'] ?? ''}\nLaudo: $laudo",
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.grey, fontSize: 11),
                                  ),
                                  trailing: const Icon(Icons.touch_app, color: Colors.amber, size: 18),
                                  onTap: () async {
                                    String doc = (s['cpf_cnpj'] ?? s['documento'] ?? '').toString();
                                    if (doc.isEmpty && cliente.isNotEmpty) {
                                      try {
                                        final cli = await supabase
                                            .from('clientes')
                                            .select('cpf, cnpj, documento')
                                            .eq('nome', cliente)
                                            .maybeSingle();
                                        if (cli != null) {
                                          doc = (cli['documento'] ?? cli['cpf'] ?? cli['cnpj'] ?? '').toString();
                                        }
                                      } catch (_) {}
                                    }

                                    final List<EquipamentoRelatorio> novosEquips = [];
                                    if (s['equipamentos'] != null) {
                                      var raw = s['equipamentos'];
                                      if (raw is String) {
                                        try {
                                          raw = jsonDecode(raw);
                                        } catch (_) {
                                          raw = [];
                                        }
                                      }
                                      if (raw is List) {
                                        for (var itemEq in raw) {
                                          if (itemEq is Map) {
                                            novosEquips.add(EquipamentoRelatorio.fromMap(Map<String, dynamic>.from(itemEq)));
                                          }
                                        }
                                      }
                                    }

                                    final List<ItemServico> itensCarregadosOS = [];
                                    final Set<String> chavesDuplicidade = {};
                                    for (final eq in novosEquips) {
                                      for (final it in eq.itens) {
                                        final descLimpa = it.descricao.trim();
                                        if (descLimpa.isEmpty) continue;
                                        final chave = '${eq.id.trim().toLowerCase()}|${descLimpa.toLowerCase()}|${it.quantidade}';
                                        if (chavesDuplicidade.add(chave)) {
                                          itensCarregadosOS.add(ItemServico(
                                            descricao: descLimpa,
                                            quantidade: it.quantidade > 0 ? it.quantidade : 1.0,
                                            valorUnitario: it.valorUnitario,
                                            equipamentoId: eq.id,
                                            equipamentoNome: eq.tituloResumo,
                                          ));
                                        }
                                      }
                                    }
                                    if (sec.itensPecas.isNotEmpty) {
                                      for (final pTxt in sec.itensPecas) {
                                        for (final itLeg in _converterDescricaoEmItens(pTxt, 0)) {
                                          final dLow = itLeg.descricao.trim().toLowerCase();
                                          if (dLow.isNotEmpty && !itensCarregadosOS.any((x) => x.descricao.trim().toLowerCase() == dLow)) {
                                            itensCarregadosOS.add(itLeg);
                                          }
                                        }
                                      }
                                    }
                                    setState(() {
                                      _idOSOrigem = s['id'];
                                      _numeroOSOrigem = numOS;
                                      _clienteAtual = DadosCliente(
                                        nome: cliente,
                                        telefone: s['telefone'] ?? '',
                                        documento: doc,
                                        endereco: s['endereco'] ?? '',
                                      );
                                      _destaqueCtrl.text = "ORÇAMENTO REF. O.S. Nº $numOS";
                                      _laudoCampoCtrl.clear();
                                      _equipamentos.clear();
                                      _equipamentos.addAll(novosEquips);
                                      if (itensCarregadosOS.isNotEmpty) {
                                        _itens.clear();
                                        _itens.addAll(itensCarregadosOS);
                                      }
                                    });

                                                                        if (ctx.mounted) Navigator.pop(ctx);
                                    if (mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          backgroundColor: Colors.green,
                                          content: Text('✅ Dados da O.S. #$numOS carregados!'),
                                        ),
                                      );
                                    }
                                  },
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _modalNovoClienteRapido() {
    final n = TextEditingController(), r = TextEditingController(), f = TextEditingController();
    final d = TextEditingController(), m = TextEditingController(), e = TextEditingController();
    final b = TextEditingController(), c = TextEditingController(), comp = TextEditingController();
    bool salvandoCliente = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
          title: Text('Cadastrar e Usar no ${widget.tipoDoc}', style: const TextStyle(color: corCianoEletrico, fontSize: 15, fontWeight: FontWeight.bold)),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: n, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Nome do Cliente / Condomínio *', isDense: true)),
                  const SizedBox(height: 6),
                  TextField(controller: r, decoration: const InputDecoration(labelText: 'Responsável / Contato', isDense: true)),
                  const SizedBox(height: 6),
                  Row(children: [
                    Expanded(child: TextField(controller: f, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Telefone / WhatsApp', isDense: true))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: d, decoration: const InputDecoration(labelText: 'CPF ou CNPJ', isDense: true))),
                  ]),
                  const SizedBox(height: 6),
                  TextField(controller: m, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'E-mail', isDense: true)),
                  const SizedBox(height: 6),
                  TextField(controller: e, decoration: const InputDecoration(labelText: 'Rua e Número', isDense: true)),
                  const SizedBox(height: 6),
                  Row(children: [
                    Expanded(child: TextField(controller: b, decoration: const InputDecoration(labelText: 'Bairro', isDense: true))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: c, decoration: const InputDecoration(labelText: 'Cidade', isDense: true))),
                  ]),
                  const SizedBox(height: 6),
                  TextField(controller: comp, decoration: const InputDecoration(labelText: 'Complemento / Referência', isDense: true)),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8)),
              onPressed: salvandoCliente
                  ? null
                  : () async {
                      if (n.text.trim().isEmpty) return;
                      setM(() => salvandoCliente = true);

                      final novoCliente = DadosCliente(
                        nome: n.text.trim(),
                        responsavel: r.text.trim(),
                        telefone: f.text.trim(),
                        documento: d.text.trim(),
                        email: m.text.trim(),
                        endereco: e.text.trim(),
                        bairro: b.text.trim(),
                        cidade: c.text.trim(),
                        complemento: comp.text.trim(),
                      );

                      final locais = await CacheOffline.carregarClientesLocal();
                      locais.removeWhere((item) => item.nome.toLowerCase() == novoCliente.nome.toLowerCase() || (item.id != null && item.id == novoCliente.id));
                      locais.insert(0, novoCliente);
                      await CacheOffline.salvarClientesLocal(locais);

                      try {
                        final res = await supabase.from('clientes').insert(novoCliente.toMap()).select().single().timeout(const Duration(seconds: 15));
                        novoCliente.id = res['id']?.toString();
                      } catch (_) {}

                      setState(() => _clienteAtual = novoCliente);
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
              child: salvandoCliente
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                  : const Text('Salvar e Puxar'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _adicionarFoto(ImageSource source) async {
    try {
      if (source == ImageSource.camera) {
        final XFile? foto = await _picker.pickImage(source: ImageSource.camera, imageQuality: 70);
        if (foto != null) {
          setState(() {
            _fotos.add(FotoRelatorio(caminhoArquivo: foto.path, legenda: 'Registro de Campo ${_fotos.length + 1} - '));
          });
        }
      } else {
        final List<XFile> fotos = await _picker.pickMultiImage(imageQuality: 70);
        if (fotos.isNotEmpty) {
          setState(() {
            for (var f in fotos) {
              _fotos.add(FotoRelatorio(caminhoArquivo: f.path, legenda: 'Registro de Campo ${_fotos.length + 1} - '));
            }
          });
        }
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro fotos: $e')));
    }
  }

  void _modalEditarLegendaEAvariaFoto(int index) {
    final legCtrl = TextEditingController(text: _fotos[index].legenda);
    final descCtrl = TextEditingController(text: _fotos[index].descricao);
    final avariaCtrl = TextEditingController(text: _fotos[index].avaria);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
        title: Text('📸 Detalhes da Foto #${index + 1}', style: const TextStyle(color: corCianoEletrico, fontSize: 15, fontWeight: FontWeight.bold)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Foto travada em 4x4 cm no laudo PDF sem cortes.', style: TextStyle(color: Colors.grey, fontSize: 11)),
              const SizedBox(height: 10),
              TextField(
                controller: legCtrl,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Legenda da Foto *', hintText: 'Ex: Vista do Motor', isDense: true),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: descCtrl,
                textCapitalization: TextCapitalization.sentences,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Descrição da Foto', hintText: 'Detalhes complementares...', alignLabelWithHint: true),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: avariaCtrl,
                textCapitalization: TextCapitalization.sentences,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Identificação de Avaria / Defeito', hintText: 'Ex: Oxidação, folga no eixo...', alignLabelWithHint: true),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black),
            child: const Text('Salvar'),
            onPressed: () {
              setState(() {
                _fotos[index].legenda = legCtrl.text.trim();
                _fotos[index].descricao = descCtrl.text.trim();
                _fotos[index].avaria = avariaCtrl.text.trim();
              });
              Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  void _modalEscolherOrigemFoto() {
    showModalBottomSheet(
      context: context,
      backgroundColor: corCardFundo,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20)), side: BorderSide(color: corCianoEletrico)),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text("📸 Anexar Fotos", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: corCianoEletrico)),
              const SizedBox(height: 12),
              ListTile(
                dense: true,
                leading: const CircleAvatar(backgroundColor: Color(0xFF0F354A), child: Icon(Icons.photo_library, color: corCianoEletrico, size: 20)),
                title: const Text("Escolher da Galeria (Múltiplas)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro)),
                subtitle: const Text("Segure o dedo e selecione todas de uma vez", style: TextStyle(fontSize: 11, color: Colors.grey)),
                onTap: () {
                  Navigator.pop(ctx);
                  _adicionarFoto(ImageSource.gallery);
                },
              ),
              ListTile(
                dense: true,
                leading: const CircleAvatar(backgroundColor: Color(0xFF0F354A), child: Icon(Icons.camera_alt, color: corCianoSuave, size: 20)),
                title: const Text("Tirar Foto com a Câmera", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro)),
                onTap: () {
                  Navigator.pop(ctx);
                  _adicionarFoto(ImageSource.camera);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _abrirPopupItem([int? indexEdit, String? equipamentoIdInicial]) {
    final bool isEd = indexEdit != null;
    final dCtrl = TextEditingController(text: isEd ? _itens[indexEdit].descricao : '');
    final qCtrl = TextEditingController(text: isEd ? (_itens[indexEdit].quantidade % 1 == 0 ? _itens[indexEdit].quantidade.toInt().toString() : _itens[indexEdit].quantidade.toString()) : '1');
    final vCtrl = TextEditingController(text: isEd && _itens[indexEdit].valorUnitario > 0 ? _itens[indexEdit].valorUnitario.toStringAsFixed(2) : '');
    String eqIdSel = isEd ? _itens[indexEdit].equipamentoId.trim() : (equipamentoIdInicial ?? '').trim();
    if (eqIdSel.isNotEmpty && !_equipamentos.any((e) => e.id.trim() == eqIdSel)) eqIdSel = '';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
          title: Text(isEd ? '✏️ Editar Item' : '➕ Adicionar Item / Peça', style: const TextStyle(color: corCianoEletrico, fontSize: 15)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_equipamentos.isNotEmpty) ...[
                  DropdownButtonFormField<String>(
                    value: eqIdSel,
                    dropdownColor: corCardFundo,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Vincular ao Equipamento', isDense: true),
                    items: [
                      const DropdownMenuItem<String>(value: '', child: Text('Geral / Sem equipamento específico', style: TextStyle(fontSize: 12, color: Colors.grey))),
                      ..._equipamentos.asMap().entries.map((entry) => DropdownMenuItem<String>(
                            value: entry.value.id.trim(),
                            child: Text('${entry.key + 1}. ${entry.value.tituloResumo}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: corTextoClaro)),
                          )),
                    ],
                    onChanged: (v) => setD(() => eqIdSel = (v ?? '').trim()),
                  ),
                  const SizedBox(height: 8),
                ],
                TextField(
                  controller: dCtrl,
                  minLines: 3,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: 'Descrição Completa / Peça / Serviço', alignLabelWithHint: true),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: TextField(controller: qCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Qtd', isDense: true))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: vCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Valor Unit.', isDense: true))),
                ]),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6)),
              child: const Text('Salvar'),
              onPressed: () {
                if (dCtrl.text.trim().isEmpty) return;
                final q = double.tryParse(qCtrl.text.replaceAll(',', '.')) ?? 1;
                final v = double.tryParse(vCtrl.text.replaceAll(',', '.')) ?? 0;
                final eqMatches = eqIdSel.isNotEmpty ? _equipamentos.where((e) => e.id.trim() == eqIdSel).toList() : <EquipamentoRelatorio>[];
                final EquipamentoRelatorio? eqMatch = eqMatches.isNotEmpty ? eqMatches.first : null;
                final eqNomeFinal = eqMatch?.tituloResumo ?? '';
                setState(() {
                  if (isEd) {
                    _itens[indexEdit].descricao = dCtrl.text.trim();
                    _itens[indexEdit].quantidade = q > 0 ? q : 1;
                    _itens[indexEdit].valorUnitario = v;
                    _itens[indexEdit].equipamentoId = eqMatch?.id ?? '';
                    _itens[indexEdit].equipamentoNome = eqNomeFinal;
                  } else {
                    _itens.add(ItemServico(
                      descricao: dCtrl.text.trim(),
                      quantidade: q > 0 ? q : 1,
                      valorUnitario: v,
                      equipamentoId: eqMatch?.id ?? '',
                      equipamentoNome: eqNomeFinal,
                    ));
                  }
                });
                Navigator.pop(ctx);
              },
            ),
          ],
        ),
      ),
    );
  }

    void _buscarClientes() async {
    final lista = await ServicoClientes.carregarClientes();
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: corCardFundo,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20)), side: BorderSide(color: corCianoEletrico)),
      builder: (ctx) {
        String filtro = '';
        return StatefulBuilder(builder: (ctx, setM) {
          final filtrados = lista.where((c) => c.nome.toLowerCase().contains(filtro) || c.telefone.contains(filtro)).toList();
          return Container(
            padding: const EdgeInsets.all(14),
            height: MediaQuery.of(context).size.height * 0.75,
            child: Column(children: [
              const Text('🔍 Selecionar Cliente', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: corCianoEletrico)),
              const SizedBox(height: 8),
              TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search, color: corCianoEletrico, size: 18), hintText: 'Pesquisar cliente...', isDense: true), onChanged: (v) => setM(() => filtro = v.toLowerCase())),
              const SizedBox(height: 8),
              Expanded(
                child: filtrados.isEmpty
                    ? const Center(child: Text('Nenhum cliente cadastrado.', style: TextStyle(color: Colors.grey, fontSize: 12)))
                    : ListView.builder(
                        itemCount: filtrados.length,
                        itemBuilder: (_, i) => ListTile(
                          dense: true,
                          leading: const CircleAvatar(radius: 16, backgroundColor: Color(0xFF0F354A), child: Icon(Icons.person, color: corCianoEletrico, size: 16)),
                          title: Text(filtrados[i].nome, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro)),
                          subtitle: Text(filtrados[i].telefone, style: const TextStyle(color: Colors.grey, fontSize: 11)),
                          onTap: () {
                            setState(() => _clienteAtual = filtrados[i]);
                            Navigator.pop(ctx);
                          },
                        ),
                      ),
              ),
            ]),
          );
        });
      },
    );
  }

  void _limparCampos() {
    setState(() {
      _clienteAtual = null;
      _destaqueCtrl.clear();
      _obsCtrl.clear();
      _laudoCampoCtrl.clear();
      _dataDocCtrl.text = DateFormat('dd/MM/yyyy').format(DateTime.now());
      _itens.clear();
      _equipamentos.clear();
      _fotos.clear();
      _idServicoFaturamentoOrigem = null;
      _idOSOrigem = null;
      _numeroOSOrigem = null;
      _idOrcamentoEditando = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        backgroundColor: corCianoEletrico,
        content: Text(
          '✨ Todos os campos foram limpos para um novo documento!',
          style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
        ),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final bool isRecibo = widget.tipoDoc == 'RECIBO';
    final bool isOrcamento = widget.tipoDoc == 'ORÇAMENTO';

    return Scaffold(
      body: Column(
        children: [
          BannerOSPrime(
            subtituloTela: isRecibo ? 'Emissão de Recibo' : 'Emissão de Orçamento',
            exibirBotaoVoltar: true,
            acaoDireita: InkWell(
              onTap: _limparCampos,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.amber.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.amber.withOpacity(0.7), width: 1),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.cleaning_services_rounded, color: Colors.amber, size: 13),
                    SizedBox(width: 4),
                    Text('Limpar', style: TextStyle(color: Colors.amber, fontSize: 11, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_numeroOSOrigem != null && _numeroOSOrigem!.isNotEmpty)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.orangeAccent.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.orangeAccent.withOpacity(0.5)),
                      ),
                      child: Text(
                        "🔗 Vinculado à O.S. #$_numeroOSOrigem",
                        style: const TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold, fontSize: 11.5),
                      ),
                    ),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: corCardFundo, borderRadius: BorderRadius.circular(12), border: Border.all(color: _clienteAtual == null ? const Color(0x80FFC107) : const Color(0x6600D4FF))),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_clienteAtual == null || _clienteAtual!.nome.trim().isEmpty)
                          const Text('Nenhum cliente selecionado', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.amberAccent))
                        else ...[
                          Text(_clienteAtual!.nome, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: corTextoClaro)),
                          Text("📞 ${_clienteAtual!.telefone} | Doc: ${_clienteAtual!.documento}", style: const TextStyle(fontSize: 11, color: corCianoSuave)),
                          Text("📍 ${_clienteAtual!.enderecoCompleto}", style: const TextStyle(fontSize: 11, color: Colors.grey)),
                        ],
                        const Divider(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (isRecibo) ...[
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  side: const BorderSide(color: corVerdeWhats, width: 1),
                                  foregroundColor: corVerdeWhats,
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                ),
                                icon: const Icon(Icons.cloud_download_rounded, size: 13),
                                label: const Text('Faturamento', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                onPressed: _modalPuxarDoFaturamento,
                              ),
                              const SizedBox(width: 4),
                            ],
                            if (isOrcamento) ...[
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  side: const BorderSide(color: Colors.amberAccent, width: 1),
                                  foregroundColor: Colors.amberAccent,
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                ),
                                icon: const Icon(Icons.download_rounded, size: 13),
                                label: const Text('Puxar O.S.', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                onPressed: _modalPuxarDaOS,
                              ),
                              const SizedBox(width: 4),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  side: const BorderSide(color: corCianoSuave, width: 1),
                                  foregroundColor: corCianoSuave,
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                ),
                                icon: const Icon(Icons.history_rounded, size: 13),
                                label: const Text('Central', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                onPressed: () => Navigator.pop(context),
                              ),
                              const SizedBox(width: 4),
                            ],
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: corCianoEletrico, width: 1),
                                foregroundColor: corCianoEletrico,
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                              ),
                              icon: const Icon(Icons.person_add_alt_1, size: 13),
                              label: const Text('+ Novo', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                              onPressed: _modalNovoClienteRapido,
                            ),
                            const SizedBox(width: 4),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: Colors.white24, width: 1),
                                foregroundColor: corTextoClaro,
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                              ),
                              icon: const Icon(Icons.search, size: 13),
                              label: Text(_clienteAtual == null ? 'Buscar' : 'Trocar', style: const TextStyle(fontSize: 10)),
                              onPressed: _buscarClientes,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _destaqueCtrl,
                          decoration: const InputDecoration(labelText: 'Título / Faixa Destaque no PDF', isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: _selecionarData,
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                          decoration: BoxDecoration(
                            color: corCardFundo,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: corCianoEletrico.withAlpha(90)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.calendar_month, color: corCianoEletrico, size: 16),
                              const SizedBox(width: 6),
                              Text(
                                _dataDocCtrl.text,
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: corTextoClaro),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (isOrcamento) ...[
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Equipamentos Avaliados:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corCianoEletrico)),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black, visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4)),
                          icon: const Icon(Icons.add, size: 14),
                          label: const Text('+ Equipamento', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                          onPressed: () async {
                            final novo = await abrirModalEquipamentoOS(context);
                            if (novo != null) setState(() => _equipamentos.add(novo));
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (_equipamentos.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: corCardFundo, borderRadius: BorderRadius.circular(8)),
                        child: const Center(child: Text('Nenhum equipamento vinculado (opcional).', style: TextStyle(color: Colors.grey, fontSize: 11))),
                      )
                    else
                      ..._equipamentos.asMap().entries.map((entry) {
                        final i = entry.key;
                        final eq = entry.value;
                        final itensDoEq = _itens.where((it) =>
                            (it.equipamentoId.trim().isNotEmpty && it.equipamentoId.trim() == eq.id.trim()) ||
                            (it.equipamentoId.trim().isEmpty && it.equipamentoNome.trim().isNotEmpty && it.equipamentoNome.trim().toLowerCase() == eq.tituloResumo.trim().toLowerCase())).toList();
                        final subEq = itensDoEq.fold(0.0, (acc, x) => acc + x.subtotal);
                        return Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          color: const Color(0xFF142030),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.settings, color: corCianoEletrico, size: 18),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text('${i + 1}. ${eq.tituloResumo}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: corTextoClaro)),
                                          if (eq.fichaTecnicaResumo.isNotEmpty)
                                            Text(eq.fichaTecnicaResumo, style: const TextStyle(color: corCianoSuave, fontSize: 10.5)),
                                        ],
                                      ),
                                    ),
                                    InkWell(
                                      onTap: () => _abrirPopupItem(null, eq.id),
                                      borderRadius: BorderRadius.circular(6),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                        decoration: BoxDecoration(color: Colors.amberAccent.withOpacity(0.18), borderRadius: BorderRadius.circular(6), border: Border.all(color: Colors.amberAccent, width: 0.8)),
                                        child: const Text('+ Item', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.amberAccent)),
                                      ),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(Icons.edit, size: 15, color: corCianoSuave),
                                      onPressed: () async {
                                        final ed = await abrirModalEquipamentoOS(context, equipamentoEdit: eq);
                                        if (ed != null) {
                                          setState(() {
                                            _equipamentos[i] = ed;
                                            for (final it in _itens) {
                                              if (it.equipamentoId.trim() == ed.id.trim()) it.equipamentoNome = ed.tituloResumo;
                                            }
                                          });
                                        }
                                      },
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(Icons.delete, size: 15, color: Colors.redAccent),
                                      onPressed: () => setState(() {
                                        final idRem = eq.id.trim();
                                        _equipamentos.removeAt(i);
                                        for (final it in _itens) {
                                          if (it.equipamentoId.trim() == idRem) {
                                            it.equipamentoId = '';
                                            it.equipamentoNome = '';
                                          }
                                        }
                                      }),
                                    ),
                                  ],
                                ),
                                if (itensDoEq.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4, left: 26),
                                    child: Text('${itensDoEq.length} item(ns) vinculado(s)${subEq > 0 ? " • Subtotal: ${moeda.format(subEq)}" : ""}', style: const TextStyle(color: Colors.amberAccent, fontSize: 10.5, fontWeight: FontWeight.bold)),
                                  ),
                              ],
                            ),
                          ),
                        );
                      }),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _laudoCampoCtrl,
                      minLines: 2,
                      maxLines: 4,
                      decoration: const InputDecoration(labelText: 'Parecer Técnico / Laudo Descritivo', hintText: 'Descreva a análise técnica e o diagnóstico...', alignLabelWithHint: true),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Peças & Serviços:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: corCianoEletrico)),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black, visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4)),
                        icon: const Icon(Icons.add, size: 14),
                        label: const Text('Adicionar Item', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        onPressed: () => _abrirPopupItem(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (_itens.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: corCardFundo, borderRadius: BorderRadius.circular(8)),
                      child: const Center(child: Text('Nenhum item adicionado ainda.\nToque em "+ Adicionar Item" para lançar peças ou mão de obra.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 11))),
                    )
                  else
                    ..._itens.asMap().entries.map((entry) {
                      final i = entry.key;
                      final it = entry.value;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          dense: true,
                          title: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (it.equipamentoNome.trim().isNotEmpty)
                                Container(
                                  margin: const EdgeInsets.only(bottom: 3),
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                  decoration: BoxDecoration(color: corCianoEletrico.withOpacity(0.15), borderRadius: BorderRadius.circular(4), border: Border.all(color: corCianoEletrico.withOpacity(0.45), width: 0.7)),
                                  child: Text('⚙️ ${it.equipamentoNome}', style: const TextStyle(fontSize: 9.8, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                                ),
                              Text(it.descricao, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: corTextoClaro)),
                            ],
                          ),
                          subtitle: Text("${it.quantidade % 1 == 0 ? it.quantidade.toInt() : it.quantidade}x • Unit: R\$ ${it.valorUnitario.toStringAsFixed(2)} • Subtotal: R\$ ${it.subtotal.toStringAsFixed(2)}", style: const TextStyle(color: corCianoSuave, fontSize: 11)),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.edit, size: 16, color: corCianoSuave), onPressed: () => _abrirPopupItem(i)),
                              IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.delete, size: 16, color: Colors.redAccent), onPressed: () => setState(() => _itens.removeAt(i))),
                            ],
                          ),
                        ),
                      );
                    }),
                                    const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF142030),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: corCianoEletrico.withOpacity(0.5)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('TOTAL GERAL:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.white)),
                        Text(
                          moeda.format(_totalGeral),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: corCianoEletrico),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text("Fotos Anexadas (${_fotos.length}):", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corCianoEletrico)),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: corCianoEletrico),
                          foregroundColor: corCianoEletrico,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        ),
                        icon: const Icon(Icons.camera_alt, size: 14),
                        label: const Text('+ Anexar Fotos', style: TextStyle(fontSize: 11)),
                        onPressed: _modalEscolherOrigemFoto,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (_fotos.isNotEmpty)
                    SizedBox(
                      height: 85,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        itemCount: _fotos.length,
                        itemBuilder: (ctx, i) {
                          return Stack(
                            children: [
                              InkWell(
                                onTap: () => _modalEditarLegendaEAvariaFoto(i),
                                child: Container(
                                  margin: const EdgeInsets.only(right: 8),
                                  width: 85,
                                  height: 85,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: _fotos[i].avaria.isNotEmpty ? Colors.orangeAccent : corCianoEletrico, width: 1.5),
                                    image: DecorationImage(image: obterImagemProvider(_fotos[i].caminhoArquivo), fit: BoxFit.cover),
                                  ),
                                ),
                              ),
                              Positioned(
                                bottom: 2,
                                left: 2,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                  decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(4)),
                                  child: const Text('✏️ 4x4', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold)),
                                ),
                              ),
                              Positioned(
                                top: 2,
                                right: 10,
                                child: InkWell(
                                  onTap: () => setState(() => _fotos.removeAt(i)),
                                  child: Container(
                                    padding: const EdgeInsets.all(2),
                                    decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                                    child: const Icon(Icons.close, size: 14, color: Colors.white),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _obsCtrl,
                    minLines: 2,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Observações Gerais / Condições / Garantia',
                      alignLabelWithHint: true,
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (isOrcamento) ...[
                    SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: corCianoEletrico,
                          foregroundColor: Colors.black,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: const Icon(Icons.save_rounded, size: 18),
                        label: const Text('Salvar Orçamento', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        onPressed: _gerandoPdf
                            ? null
                            : () async {
                                if (_clienteAtual == null || _clienteAtual!.nome.trim().isEmpty) {
                                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('Preencha os dados do cliente!')));
                                  return;
                                }
                                if (_itens.isEmpty) {
                                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('Adicione pelo menos 1 item/serviço!')));
                                  return;
                                }
                                await _salvarOrcamentoNaLista();
                                if (mounted) Navigator.pop(context);
                              },
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 44,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF1F242C),
                              foregroundColor: Colors.amberAccent,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              side: const BorderSide(color: Colors.amberAccent),
                            ),
                            icon: _gerandoPdf
                                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.amberAccent))
                                : const Icon(Icons.print, size: 16),
                            label: const Text('Imprimir PDF', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                            onPressed: _gerandoPdf ? null : () => _dispararImpressaoOuCompartilhamento(true),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SizedBox(
                          height: 44,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: corVerdeWhats,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            icon: _gerandoPdf
                                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                : const Icon(Icons.share, size: 16),
                            label: const Text('WhatsApp', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                            onPressed: _gerandoPdf ? null : () => _dispararImpressaoOuCompartilhamento(false),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 25),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
