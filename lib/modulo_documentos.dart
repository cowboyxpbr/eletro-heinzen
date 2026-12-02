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
import 'models/os_model.dart';

// ============================================================================
// 1. GERENCIADOR LOCAL DE ORÇAMENTOS SALVOS (AUTO-EXPURGO 90 DIAS)
// ============================================================================
class ServicoOrcamentosSalvos {
  static Future<File> _obterArquivo() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/orcamentos_salvos_app.json');
  }

  static Future<List<Map<String, dynamic>>> carregar() async {
    try {
      final f = await _obterArquivo();
      if (await f.exists()) {
        final txt = await f.readAsString();
        final List dec = jsonDecode(txt);
        return dec.map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } catch (_) {}
    return [];
  }

  static Future<void> salvarLista(List<Map<String, dynamic>> lista) async {
    try {
      final f = await _obterArquivo();
      await f.writeAsString(jsonEncode(lista));
    } catch (_) {}
  }

  static Future<void> salvarOuAtualizar(Map<String, dynamic> orcamento) async {
    final lista = await carregar();
    final id = orcamento['id'] ?? DateTime.now().millisecondsSinceEpoch.toString();
    orcamento['id'] = id;
    lista.removeWhere((item) => item['id'] == id);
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

  static Future<void> excluir(String id) async {
    final lista = await carregar();
    lista.removeWhere((item) => item['id'] == id);
    await salvarLista(lista);
  }

  static Future<void> limparAntigos90Dias() async {
    try {
      final lista = await carregar();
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
      if (_estaFaturadoNoBanco(orc, todasOS, todosServicos)) {
        final stLocal = (orc['status'] ?? '').toString().toLowerCase();
        if (!stLocal.contains('faturad') && !stLocal.contains('concluíd') && !stLocal.contains('concluid')) {
          orc['status'] = 'Concluído / Faturado';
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
      if (stOS == 'faturada' || stOS == 'faturado' || (stOS.contains('faturad') && !stOS.contains('aguard'))) {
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
                    child: Text(orc['laudo_descritivo'].toString(), style: const TextStyle(fontSize: 12, color: corVerdeWhats)),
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
      if (orc['itens_lista'] != null && orc['itens_lista'] is List) {
        for (final raw in (orc['itens_lista'] as List)) {
          if (raw is Map) {
            final d = (raw['descricao'] ?? '').toString().trim();
            final q = raw['quantidade'];
            final qStr = (q is num) ? (q % 1 == 0 ? q.toInt().toString() : q.toString()) : '1';
            if (d.isNotEmpty) itensSemValor.add("${qStr}x $d");
          }
        }
      } else if ((orc['descricao_itens'] ?? '').toString().trim().isNotEmpty) {
        for (final p in orc['descricao_itens'].toString().split(' | ')) {
          final limpo = CicloOSHelper.ocultarValoresParaTecnico(p).trim();
          if (limpo.isNotEmpty) itensSemValor.add(limpo);
        }
      }

      final descEstruturada = CicloOSHelper.montarDescricaoEstruturada(
        solicitacaoInicial: (orc['laudo_descritivo'] ?? '').toString().trim().isNotEmpty
            ? orc['laudo_descritivo'].toString().trim()
            : 'Orçamento aprovado (#$numOS)',
        itensPecas: itensSemValor,
      );

      final osExistente = _buscarOSVinculada(orc, _todasOSDoBanco);
      dynamic idOSGravada = orc['id_os_origem'] ?? osExistente?['id'];

      if (idOSGravada != null && idOSGravada.toString().trim().isNotEmpty) {
        await ServicoOS.atualizarCicloOS(
          id: idOSGravada,
          numeroOS: numOS,
          novoStatus: CicloOSStatus.aguardandoEscritorio,
          descricaoProblema: descEstruturada,
          observacaoTecnico: "[ORÇAMENTO APROVADO]: Pronto para despacho na Torre de Controle.",
          visualizadoPeloTecnico: false,
        );
      } else {
        final ins = await supabase.from('ordens_servico').insert({
          'numero_os': numOS,
          'cliente': orc['cliente_nome'] ?? 'Cliente',
          'telefone': orc['cliente_telefone'] ?? '',
          'endereco': orc['cliente_endereco'] ?? '',
          'descricao_problema': descEstruturada,
          'tecnico_designado': 'escritorio',
          'prioridade': 'Normal',
          'status': CicloOSStatus.aguardandoEscritorio,
          'data_abertura': DateFormat('dd/MM/yyyy • HH:mm').format(DateTime.now()),
          'observacao_tecnico': '[ORÇAMENTO DIRETO APROVADO]',
          'visualizado_pelo_tecnico': false,
        }).select('id');
        if (ins.isNotEmpty) {
          idOSGravada = ins.first['id'];
          if (orc['equipamentos'] != null && orc['equipamentos'] is List && (orc['equipamentos'] as List).isNotEmpty) {
            try {
              await supabase.from('ordens_servico').update({'equipamentos': orc['equipamentos']}).eq('id', idOSGravada);
            } catch (_) {}
          }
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

  void _confirmarExcluir(String id) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Colors.redAccent)),
        title: const Text('Excluir Orçamento?', style: TextStyle(color: Colors.redAccent, fontSize: 16)),
        content: const Text('Deseja realmente apagar este orçamento da sua lista?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            child: const Text('Sim, Excluir'),
            onPressed: () async {
              await ServicoOrcamentosSalvos.excluir(id);
              if (ctx.mounted) Navigator.pop(ctx);
              _iniciar();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(backgroundColor: Colors.green, content: Text('🗑️ Orçamento excluído da lista!')),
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
                ).then((_) => _iniciar());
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
        final laudo = (s['observacao_tecnico'] != null && s['observacao_tecnico'].toString().isNotEmpty)
            ? s['observacao_tecnico'].toString()
            : sec.solicitacaoInicial;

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
                                  if ((orcAnterior['laudo_descritivo'] ?? '').toString().trim().isEmpty) 'laudo_descritivo': laudo,
                                }
                              : {
                                  'id_os_origem': s['id'],
                                  'numero_os_origem': numOS,
                                  'titulo_destaque': 'ORÇAMENTO - $numOS',
                                  'laudo_descritivo': laudo,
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
            onTap: () => podeEditarComUmClique ? _abrirEdicaoOrcamento(orc) : _modalDetalhesCompletosOrcamento(orc, moeda),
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
                      if (isAprovado && !isConcluido) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.white10,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.lock_outline, size: 12, color: Colors.grey),
                              SizedBox(width: 4),
                              Text('Correção só via Gerir Ciclo', style: TextStyle(fontSize: 9.5, color: Colors.grey)),
                            ],
                          ),
                        ),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.orangeAccent,
                            foregroundColor: Colors.black,
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          ),
                          icon: const Icon(Icons.alt_route_rounded, size: 14),
                          label: const Text('Enviar para Gerir Ciclo de O.S.', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                          onPressed: () => _sincronizarOrcamentoParaCicloOS(orc, marcarComoAprovado: true),
                        ),
                      ],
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
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.delete, color: Colors.redAccent, size: 18),
                        tooltip: 'Excluir Orçamento',
                        onPressed: () => _confirmarExcluir(orc['id']),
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
      _laudoCampoCtrl.text = orc['laudo_descritivo'] ?? '';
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

  Future<void> _salvarOrcamentoNaLista({bool mostrarFeedback = true, bool devolverParaCicloSeVinculado = true}) async {
    if (_clienteAtual == null || _itens.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Selecione o cliente e adicione itens!')));
      return;
    }

    // Garante que todo orçamento tenha seu número de O.S. oficial
    if (_numeroOSOrigem == null || _numeroOSOrigem!.trim().isEmpty) {
      _numeroOSOrigem = "OS-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}";
    }
    final numOSOficial = _numeroOSOrigem!;

    final descricaoItens = _itens
        .map((e) => "${e.quantidade % 1 == 0 ? e.quantidade.toInt() : e.quantidade}x ${e.descricao} (R\$ ${e.valorUnitario.toStringAsFixed(2)})")
        .join(' | ');

    final statusAnterior = (widget.orcamentoParaEditar?['status'] ?? 'Pendente').toString();
    String novoStatusOrc = statusAnterior;
    if (statusAnterior.toLowerCase().contains('correção')) {
      novoStatusOrc = 'Aprovado';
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
      'itens_lista': _itens.map((e) => {'descricao': e.descricao, 'quantidade': e.quantidade, 'valor_unitario': e.valorUnitario}).toList(),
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

    // Sincroniza a O.S. oficial no Supabase para aparecer vinculada em Gerir Ciclo de O.S.
    if (devolverParaCicloSeVinculado) {
      try {
        final itensSemValor = _itens.map((e) {
          final qStr = (e.quantidade % 1 == 0) ? e.quantidade.toInt().toString() : e.quantidade.toString();
          return "${qStr}x ${e.descricao}";
        }).toList();
        final descEstruturada = CicloOSHelper.montarDescricaoEstruturada(
          solicitacaoInicial: _laudoCampoCtrl.text.trim().isNotEmpty
              ? _laudoCampoCtrl.text.trim()
              : "Orçamento emitido (#$numOSOficial)",
          itensPecas: itensSemValor,
        );

        if (_idOSOrigem != null) {
          await ServicoOS.atualizarCicloOS(
            id: _idOSOrigem,
            numeroOS: numOSOficial,
            novoStatus: CicloOSStatus.aguardandoEscritorio,
            descricaoProblema: descEstruturada,
            observacaoTecnico: "[ORÇAMENTO REF. $numOSOficial]: Valor R\$ ${_totalGeral.toStringAsFixed(2)} • ${_laudoCampoCtrl.text.trim()}".trim(),
            visualizadoPeloTecnico: false,
            equipamentos: _equipamentos,
          );
        } else {
          // Se for + Orçamento Direto, cria/atualiza a O.S. correspondente para nunca ficar sem número de O.S.
          final buscaExistente = await supabase
              .from('ordens_servico')
              .select('id')
              .eq('numero_os', numOSOficial)
              .maybeSingle();

          if (buscaExistente != null && buscaExistente['id'] != null) {
            _idOSOrigem = buscaExistente['id'];
            await ServicoOS.atualizarCicloOS(
              id: _idOSOrigem,
              numeroOS: numOSOficial,
              novoStatus: CicloOSStatus.aguardandoEscritorio,
              descricaoProblema: descEstruturada,
              observacaoTecnico: "[ORÇAMENTO DIRETO $numOSOficial]: R\$ ${_totalGeral.toStringAsFixed(2)}",
              visualizadoPeloTecnico: false,
              equipamentos: _equipamentos,
            );
          } else {
            final ins = await supabase.from('ordens_servico').insert({
              'numero_os': numOSOficial,
              'cliente': _clienteAtual!.nome,
              'telefone': _clienteAtual!.telefone,
              'endereco': _clienteAtual!.enderecoCompleto,
              'descricao_problema': descEstruturada,
              'tecnico_designado': 'escritorio',
              'prioridade': 'Normal',
              'status': CicloOSStatus.aguardandoEscritorio,
              'data_abertura': DateFormat('dd/MM/yyyy • HH:mm').format(DateTime.now()),
              'observacao_tecnico': "[ORÇAMENTO DIRETO $numOSOficial]: R\$ ${_totalGeral.toStringAsFixed(2)}",
              'visualizado_pelo_tecnico': false,
            }).select('id').maybeSingle();

            if (ins != null && ins['id'] != null) {
              _idOSOrigem = ins['id'];
              orc['id_os_origem'] = _idOSOrigem;
              await ServicoOrcamentosSalvos.salvarOuAtualizar(orc);
              if (_equipamentos.isNotEmpty) {
                try {
                  await supabase.from('ordens_servico').update({
                    'equipamentos': _equipamentos.map((e) => e.toMap()).toList(),
                  }).eq('id', _idOSOrigem);
                } catch (_) {}
              }
            }
          }
        }
      } catch (_) {}
    }

    if (mostrarFeedback && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.green,
          content: Text('💾 Orçamento #$numOSOficial salvo com sucesso!'),
        ),
      );
    }
  }

  Future<void> _dispararImpressaoOuCompartilhamento(bool diretoParaImpressao) async {
    if (_clienteAtual == null || _itens.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Selecione o cliente e adicione itens!')));
      return;
    }

    // Garante que tenha número de O.S. oficial antes de gerar PDF ou enviar
    if (_numeroOSOrigem == null || _numeroOSOrigem!.trim().isEmpty) {
      _numeroOSOrigem = "OS-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}";
    }
    final numOSOficial = _numeroOSOrigem!;

    final tituloDestaqueFinal = _destaqueCtrl.text.trim().isNotEmpty
        ? (_destaqueCtrl.text.contains(numOSOficial) ? _destaqueCtrl.text.trim() : "${_destaqueCtrl.text.trim()} - $numOSOficial")
        : "${widget.tipoDoc} - $numOSOficial";

    setState(() => _gerandoPdf = true);
    try {
      final f = await PdfEngine.apenasGerarPdf(
        tipoDoc: widget.tipoDoc,
        cliente: _clienteAtual!,
        destaque: tituloDestaqueFinal,
        itens: _itens,
        obs: '${_obsCtrl.text.trim()}\nRef. O.S. Nº $numOSOficial\nData de Emissão: ${_dataDocCtrl.text.trim()}'.trim(),
        laudoDescritivo: _laudoCampoCtrl.text.trim(),
        equipamentos: _equipamentos,
        fotos: _fotos,
      );

      // Salva o orçamento garantindo que fique vinculado e registrado
      await _salvarOrcamentoNaLista(mostrarFeedback: false, devolverParaCicloSeVinculado: true);
      await _marcarServicoComoFaturadoSeAplicavel();

      final totalFmt = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\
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
                                      _laudoCampoCtrl.text = laudo;
                                      _equipamentos.clear();
                                      _equipamentos.addAll(novosEquips);
                                      if (_itens.isEmpty && sec.itensPecas.isNotEmpty) {
                                        for (final pTxt in sec.itensPecas) {
                                          _itens.addAll(_converterDescricaoEmItens(pTxt, 0));
                                        }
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

  void _abrirPopupItem([int? indexEdit]) {
    final bool isEd = indexEdit != null;
    final dCtrl = TextEditingController(text: isEd ? _itens[indexEdit].descricao : '');
    final qCtrl = TextEditingController(text: isEd ? (_itens[indexEdit].quantidade % 1 == 0 ? _itens[indexEdit].quantidade.toInt().toString() : _itens[indexEdit].quantidade.toString()) : '1');
    final vCtrl = TextEditingController(text: isEd ? _itens[indexEdit].valorUnitario.toStringAsFixed(2) : '');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
        title: Text(isEd ? '✏️ Editar Item' : '➕ Adicionar Item / Peça', style: const TextStyle(color: corCianoEletrico, fontSize: 15)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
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
              setState(() {
                if (isEd) {
                  _itens[indexEdit].descricao = dCtrl.text.trim();
                  _itens[indexEdit].quantidade = q;
                  _itens[indexEdit].valorUnitario = v;
                } else {
                  _itens.add(ItemServico(descricao: dCtrl.text.trim(), quantidade: q, valorUnitario: v));
                }
              });
              Navigator.pop(ctx);
            },
          ),
        ],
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
                          style: ElevatedButton.styleFrom(
                            backgroundColor: corCianoEletrico,
                            foregroundColor: Colors.black,
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          ),
                          icon: const Icon(Icons.add, size: 14),
                          label: const Text('+ Equipamento', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                          onPressed: () => _modalEquipamentoDialog(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (_equipamentos.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: corCardFundo, borderRadius: BorderRadius.circular(8)),
                        child: const Center(
                          child: Text('Nenhum equipamento vinculado (opcional).', style: TextStyle(color: Colors.grey, fontSize: 11)),
                        ),
                      )
                    else
                      ..._equipamentos.asMap().entries.map((entry) {
                        final i = entry.key;
                        final eq = entry.value;
                        return Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          color: const Color(0xFF142030),
                          child: ListTile(
                            dense: true,
                            leading: const Icon(Icons.settings, color: corCianoEletrico, size: 18),
                            title: Text(eq.tipo, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: corTextoClaro)),
                            subtitle: Text("${eq.marca} • ${eq.modelo} • ${eq.potencia} • ${eq.tensao}", style: const TextStyle(color: corCianoSuave, fontSize: 10.5)),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.edit, size: 15, color: corCianoSuave), onPressed: () => _modalEquipamentoDialog(i)),
                                IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.delete, size: 15, color: Colors.redAccent), onPressed: () => setState(() => _equipamentos.removeAt(i))),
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
                      decoration: const InputDecoration(
                        labelText: 'Parecer Técnico / Laudo Descritivo',
                        hintText: 'Descreva a análise técnica e o diagnóstico...',
                        alignLabelWithHint: true,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Peças & Serviços:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: corCianoEletrico)),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: corCianoEletrico,
                          foregroundColor: Colors.black,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        ),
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
                      child: const Center(
                        child: Text('Nenhum item adicionado ainda.\nToque em "+ Adicionar Item" para lançar peças ou mão de obra.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 11)),
                      ),
                    )
                  else
                    ..._itens.asMap().entries.map((entry) {
                      final i = entry.key;
                      final it = entry.value;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          dense: true,
                          title: Text(it.descricao, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: corTextoClaro)),
                          subtitle: Text(
                            "${it.quantidade % 1 == 0 ? it.quantidade.toInt() : it.quantidade}x • Unit: R\$ ${it.valorUnitario.toStringAsFixed(2)} • Subtotal: R\$ ${it.subtotal.toStringAsFixed(2)}",
                            style: const TextStyle(color: corCianoSuave, fontSize: 11),
                          ),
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
}).format(_totalGeral);
      final textoCompartilhamento = diretoParaImpressao
          ? 'Imprimir ${widget.tipoDoc} #$numOSOficial - ${_clienteAtual!.nome}'
          : 'Olá ${_clienteAtual!.nome}! Segue ${widget.tipoDoc} (#$numOSOficial) no valor de $totalFmt (${_dataDocCtrl.text.trim()}). Qualquer dúvida estamos à disposição!';

      await Share.shareXFiles(
        [XFile(f.path)],
        text: textoCompartilhamento,
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro: $e')));
    } finally {
      if (mounted) setState(() => _gerandoPdf = false);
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
                                      _laudoCampoCtrl.text = laudo;
                                      _equipamentos.clear();
                                      _equipamentos.addAll(novosEquips);
                                      if (_itens.isEmpty && sec.itensPecas.isNotEmpty) {
                                        for (final pTxt in sec.itensPecas) {
                                          _itens.addAll(_converterDescricaoEmItens(pTxt, 0));
                                        }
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

  void _abrirPopupItem([int? indexEdit]) {
    final bool isEd = indexEdit != null;
    final dCtrl = TextEditingController(text: isEd ? _itens[indexEdit].descricao : '');
    final qCtrl = TextEditingController(text: isEd ? (_itens[indexEdit].quantidade % 1 == 0 ? _itens[indexEdit].quantidade.toInt().toString() : _itens[indexEdit].quantidade.toString()) : '1');
    final vCtrl = TextEditingController(text: isEd ? _itens[indexEdit].valorUnitario.toStringAsFixed(2) : '');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
        title: Text(isEd ? '✏️ Editar Item' : '➕ Adicionar Item / Peça', style: const TextStyle(color: corCianoEletrico, fontSize: 15)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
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
              setState(() {
                if (isEd) {
                  _itens[indexEdit].descricao = dCtrl.text.trim();
                  _itens[indexEdit].quantidade = q;
                  _itens[indexEdit].valorUnitario = v;
                } else {
                  _itens.add(ItemServico(descricao: dCtrl.text.trim(), quantidade: q, valorUnitario: v));
                }
              });
              Navigator.pop(ctx);
            },
          ),
        ],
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
                          style: ElevatedButton.styleFrom(
                            backgroundColor: corCianoEletrico,
                            foregroundColor: Colors.black,
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          ),
                          icon: const Icon(Icons.add, size: 14),
                          label: const Text('+ Equipamento', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                          onPressed: () => _modalEquipamentoDialog(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (_equipamentos.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: corCardFundo, borderRadius: BorderRadius.circular(8)),
                        child: const Center(
                          child: Text('Nenhum equipamento vinculado (opcional).', style: TextStyle(color: Colors.grey, fontSize: 11)),
                        ),
                      )
                    else
                      ..._equipamentos.asMap().entries.map((entry) {
                        final i = entry.key;
                        final eq = entry.value;
                        return Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          color: const Color(0xFF142030),
                          child: ListTile(
                            dense: true,
                            leading: const Icon(Icons.settings, color: corCianoEletrico, size: 18),
                            title: Text(eq.tipo, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: corTextoClaro)),
                            subtitle: Text("${eq.marca} • ${eq.modelo} • ${eq.potencia} • ${eq.tensao}", style: const TextStyle(color: corCianoSuave, fontSize: 10.5)),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.edit, size: 15, color: corCianoSuave), onPressed: () => _modalEquipamentoDialog(i)),
                                IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.delete, size: 15, color: Colors.redAccent), onPressed: () => setState(() => _equipamentos.removeAt(i))),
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
                      decoration: const InputDecoration(
                        labelText: 'Parecer Técnico / Laudo Descritivo',
                        hintText: 'Descreva a análise técnica e o diagnóstico...',
                        alignLabelWithHint: true,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Peças & Serviços:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: corCianoEletrico)),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: corCianoEletrico,
                          foregroundColor: Colors.black,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        ),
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
                      child: const Center(
                        child: Text('Nenhum item adicionado ainda.\nToque em "+ Adicionar Item" para lançar peças ou mão de obra.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 11)),
                      ),
                    )
                  else
                    ..._itens.asMap().entries.map((entry) {
                      final i = entry.key;
                      final it = entry.value;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          dense: true,
                          title: Text(it.descricao, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: corTextoClaro)),
                          subtitle: Text(
                            "${it.quantidade % 1 == 0 ? it.quantidade.toInt() : it.quantidade}x • Unit: R\$ ${it.valorUnitario.toStringAsFixed(2)} • Subtotal: R\$ ${it.subtotal.toStringAsFixed(2)}",
                            style: const TextStyle(color: corCianoSuave, fontSize: 11),
                          ),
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