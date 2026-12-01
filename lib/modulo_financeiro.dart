// ============================================================================
// ARQUIVO: FATURAMENTO, À VISTA (7D), BOLETO PARCELADO (30D) E ALERTA D+1
// lib/modulo_financeiro.dart
// ============================================================================

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'app_base.dart';
import 'models/os_model.dart';
import 'modulo_documentos.dart';
import 'servico_licenca_bugs.dart';

export 'modulo_documentos.dart';
export 'modulo_cadastros.dart';

class ParcelaCobranca {
  int numero;
  double valor;
  String vencimento; // dd/MM/yyyy
  bool paga;
  String dataBaixa;
  String obsBaixa;

  ParcelaCobranca({
    required this.numero,
    required this.valor,
    required this.vencimento,
    this.paga = false,
    this.dataBaixa = '',
    this.obsBaixa = '',
  });

  Map<String, dynamic> toMap() => {
        'numero': numero,
        'valor': valor,
        'vencimento': vencimento,
        'paga': paga,
        'data_baixa': dataBaixa,
        'obs_baixa': obsBaixa,
      };

  factory ParcelaCobranca.fromMap(Map<String, dynamic> m) => ParcelaCobranca(
        numero: (m['numero'] is num) ? (m['numero'] as num).toInt() : 1,
        valor: (m['valor'] is num) ? (m['valor'] as num).toDouble() : 0.0,
        vencimento: (m['vencimento'] ?? '').toString(),
        paga: m['paga'] == true,
        dataBaixa: (m['data_baixa'] ?? '').toString(),
        obsBaixa: (m['obs_baixa'] ?? '').toString(),
      );
}

class PlanoCobranca {
  String tipoDoc; // Recibo | Nota Fiscal
  String numeroNota;
  String formaPagamento; // À Vista | Boleto Parcelado
  double valorTotal;
  double valorEntrada;
  String cpfCnpj;
  List<ParcelaCobranca> parcelas;

  PlanoCobranca({
    required this.tipoDoc,
    this.numeroNota = '',
    required this.formaPagamento,
    required this.valorTotal,
    this.valorEntrada = 0.0,
    this.cpfCnpj = '',
    required this.parcelas,
  });

  int get totalParcelas => parcelas.length;
  int get pagasCount => parcelas.where((p) => p.paga).length;
  bool get todasPagas => parcelas.isNotEmpty && parcelas.every((p) => p.paga);
  double get saldoRestante => parcelas.where((p) => !p.paga).fold(0.0, (acc, p) => acc + p.valor);

  Map<String, dynamic> toMap() => {
        'tipo_doc': tipoDoc,
        'numero_nota': numeroNota,
        'forma_pagamento': formaPagamento,
        'valor_total': valorTotal,
        'valor_entrada': valorEntrada,
        'cpf_cnpj': cpfCnpj,
        'parcelas': parcelas.map((p) => p.toMap()).toList(),
      };

  factory PlanoCobranca.fromMap(Map<String, dynamic> m) => PlanoCobranca(
        tipoDoc: (m['tipo_doc'] ?? 'Recibo').toString(),
        numeroNota: (m['numero_nota'] ?? '').toString(),
        formaPagamento: (m['forma_pagamento'] ?? 'À Vista').toString(),
        valorTotal: (m['valor_total'] is num) ? (m['valor_total'] as num).toDouble() : 0.0,
        valorEntrada: (m['valor_entrada'] is num) ? (m['valor_entrada'] as num).toDouble() : 0.0,
        cpfCnpj: (m['cpf_cnpj'] ?? '').toString(),
        parcelas: (m['parcelas'] is List)
            ? (m['parcelas'] as List).map((e) => ParcelaCobranca.fromMap(Map<String, dynamic>.from(e))).toList()
            : [],
      );
}

class CobrancaHelper {
  static final RegExp _regFin = RegExp(r'\[FIN_JSON\](.*?)\[/FIN_JSON\]', dotAll: true);

  static String descricaoLimpa(String descricao) {
    return descricao.replaceAll(_regFin, '').trim();
  }

  static PlanoCobranca? extrairPlano(String descricao) {
    final m = _regFin.firstMatch(descricao);
    if (m == null) return null;
    try {
      final raw = jsonDecode(m.group(1)!.trim());
      if (raw is Map) {
        return PlanoCobranca.fromMap(Map<String, dynamic>.from(raw));
      }
    } catch (_) {}
    return null;
  }

  static String injetarPlano(String descricaoAtual, PlanoCobranca plano) {
    final limpa = descricaoLimpa(descricaoAtual);
    final jsonStr = jsonEncode(plano.toMap());
    return "$limpa\n[FIN_JSON]$jsonStr[/FIN_JSON]".trim();
  }

  static int diasAtraso(ParcelaCobranca p) {
    if (p.paga) return 0;
    try {
      final dt = DateFormat('dd/MM/yyyy').parseStrict(p.vencimento.trim());
      final agora = DateTime.now();
      final hoje = DateTime(agora.year, agora.month, agora.day);
      final venc = DateTime(dt.year, dt.month, dt.day);
      return hoje.difference(venc).inDays;
    } catch (_) {
      return 0;
    }
  }

  static bool isVencidaD1(ParcelaCobranca p) => !p.paga && diasAtraso(p) >= 1;

  static List<ParcelaCobranca> gerarParcelas({
    required double valorAParcelar,
    required int qtdParcelas,
    required DateTime primeiroVencimento,
    required int intervaloDias,
  }) {
    final int qtd = qtdParcelas < 1 ? 1 : qtdParcelas;
    final int intervalo = intervaloDias < 1 ? 1 : (intervaloDias > 30 ? 30 : intervaloDias);
    final fmt = DateFormat('dd/MM/yyyy');

    final double baseCentavos = ((valorAParcelar * 100) / qtd).floorToDouble() / 100.0;
    final List<ParcelaCobranca> lista = [];
    double acumulado = 0.0;

    for (int i = 1; i <= qtd; i++) {
      double valorParcela;
      if (i == qtd) {
        valorParcela = double.parse((valorAParcelar - acumulado).toStringAsFixed(2));
      } else {
        valorParcela = baseCentavos;
        acumulado += baseCentavos;
      }
      final venc = primeiroVencimento.add(Duration(days: intervalo * (i - 1)));
      lista.add(ParcelaCobranca(
        numero: i,
        valor: valorParcela,
        vencimento: fmt.format(venc),
      ));
    }
    return lista;
  }
}

class TelaFaturamento extends StatefulWidget {
  const TelaFaturamento({super.key});
  @override
  State<TelaFaturamento> createState() => _TelaFaturamentoState();
}

class _TelaFaturamentoState extends State<TelaFaturamento> {
  late final Stream<List<Map<String, dynamic>>> _streamServicos;
  late final Stream<List<Map<String, dynamic>>> _streamOS;
  List<Map<String, dynamic>> _offline = [];
  List<Map<String, dynamic>> _orcamentosLocais = [];
  String _aba = 'Pendente'; // Pendente | Receber | Faturado
  String _filtroPesquisa = '';
  bool _somenteVencidasD1 = false;
  bool _alertaD1JaMostrado = false;
  final Set<dynamic> _processadosLimpeza = {};
  bool _gerandoRelatorio = false;

  @override
  void initState() {
    super.initState();
    _streamServicos = ServicoLicencaBugs.streamTabelaSegura('servicos', orderBy: 'id', ascending: false);
    _streamOS = ServicoLicencaBugs.streamTabelaSegura('ordens_servico', orderBy: 'id', ascending: false);
    _carregarOfflineEOrcamentos();
  }

  Future<void> _carregarOfflineEOrcamentos() async {
    final f = await CacheOffline.obterFilaServicosOffline();
    final orcs = await ServicoOrcamentosSalvos.carregar();
    if (mounted) {
      setState(() {
        _offline = f;
        _orcamentosLocais = orcs;
      });
    }
  }

  String _extrairNumeroOS(Map<String, dynamic> s) {
    final direto = (s['numero_os'] ?? '').toString().trim();
    if (direto.isNotEmpty) return direto;
    final desc = CobrancaHelper.descricaoLimpa((s['descricao'] ?? '').toString());
    final regex = RegExp(r'\[(?:OS\s*#?|O\.S\.?\s*#?)?(OS-[^\]]+|\d+[^\]]*)\]', caseSensitive: false);
    final match = regex.firstMatch(desc);
    if (match != null) return match.group(1)!.trim();
    return '';
  }

  void _limparAntigos(List<Map<String, dynamic>> lista) {
    final hoje = DateTime.now();
    final fmt = DateFormat('dd/MM/yyyy');
    for (var s in lista) {
      final id = s['id'];
      final st = (s['status'] ?? '').toString();
      // Nunca expurga registros que ainda estao em A Receber
      if (st.startsWith('A Receber')) continue;
      if (id != null &&
          !id.toString().startsWith('os_') &&
          !_processadosLimpeza.contains(id) &&
          (st == 'Faturado' || st == 'Quitado' || st.startsWith('Faturado')) &&
          s['data'] != null) {
        _processadosLimpeza.add(id);
        try {
          if (hoje.difference(fmt.parse(s['data'].toString())).inDays >= 20) {
            supabase.from('servicos').delete().eq('id', id).then((_) {});
          }
        } catch (_) {}
      }
    }
  }

  Future<void> _abrirWhatsAppCobranca({
    required String telefone,
    required String cliente,
    required String numeroNota,
    required String tipoDoc,
    required ParcelaCobranca parcela,
    required int totalParcelas,
  }) async {
    final limpo = telefone.replaceAll(RegExp(r'[^\d]'), '');
    if (limpo.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Cliente sem telefone cadastrado!')),
      );
      return;
    }
    final numZap = limpo.startsWith('55') ? limpo : '55$limpo';
    final docInfo = numeroNota.isNotEmpty ? "$tipoDoc Nº $numeroNota" : tipoDoc;
    final atraso = CobrancaHelper.diasAtraso(parcela);
    final statusTxt = atraso >= 1 ? "vencida em ${parcela.vencimento}" : "com vencimento em ${parcela.vencimento}";
    final msg = "Olá $cliente! Passando para lembrar da parcela ${parcela.numero}/$totalParcelas ($docInfo) no valor de R\$ ${parcela.valor.toStringAsFixed(2)}, $statusTxt. Qualquer dúvida estou à disposição!";
    final url = Uri.parse("https://wa.me/$numZap?text=${Uri.encodeComponent(msg)}");
    try {
      if (await canLaunchUrl(url)) {
        await launchUrl(url, mode: LaunchMode.externalApplication);
      } else {
        await launchUrl(url);
      }
    } catch (_) {}
  }

  void _modalDetalhesServicoCompleto(Map<String, dynamic> s) {
    final num qtd = s['quantidade'] is num ? s['quantidade'] : 1;
    final num unit = s['valor_unitario'] is num ? s['valor_unitario'] : 0;
    final total = qtd * unit;
    final fmtMoeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final numOS = _extrairNumeroOS(s);
    final String stAtual = (s['status'] ?? 'Pendente').toString().trim();
    final bool fat = stAtual == 'Faturado' || stAtual == 'Quitado' || stAtual.startsWith('Faturado');
    final bool emReceber = stAtual.startsWith('A Receber');
    final descLimpa = CobrancaHelper.descricaoLimpa((s['descricao'] ?? '').toString());
    final plano = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());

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
                    Text(numOS.isNotEmpty ? "O.S. #$numOS" : "SERVIÇO", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.orangeAccent)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: corVerdeWhats.withOpacity(0.2), borderRadius: BorderRadius.circular(6)),
                      child: Text(stAtual.toUpperCase(), style: const TextStyle(color: corVerdeWhats, fontSize: 10, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(s['cliente'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5, color: corTextoClaro)),
                if (plano != null && plano.cpfCnpj.isNotEmpty)
                  Text("📄 CPF/CNPJ: ${plano.cpfCnpj}", style: const TextStyle(fontSize: 12, color: Colors.grey)),
                if (plano != null && plano.numeroNota.isNotEmpty)
                  Text("🧾 ${plano.tipoDoc} Nº ${plano.numeroNota} • ${plano.formaPagamento}", style: const TextStyle(fontSize: 12, color: Colors.amberAccent, fontWeight: FontWeight.bold)),
                if (s['telefone'] != null && s['telefone'].toString().isNotEmpty)
                  Text("📞 ${s['telefone']}", style: const TextStyle(fontSize: 12, color: corCianoSuave)),
                if (s['endereco'] != null && s['endereco'].toString().isNotEmpty)
                  Text("📍 ${s['endereco']}", style: const TextStyle(fontSize: 12, color: Colors.grey)),
                Text("👤 Técnico: ${s['tecnico'] ?? 'Técnico'}", style: const TextStyle(fontSize: 11.5, color: corTextoClaro)),
                const Divider(color: Colors.white24, height: 20),
                const Text("Discriminação dos Serviços / Peças:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: corCianoEletrico)),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(8)),
                  child: Text(descLimpa.replaceAll(" | ", "\n• "), style: const TextStyle(fontSize: 12.5, color: corTextoClaro)),
                ),
                if (plano != null && plano.parcelas.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text("Parcelamento (${plano.pagasCount}/${plano.totalParcelas} pagas):", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.amberAccent)),
                  const SizedBox(height: 6),
                  ...plano.parcelas.map((p) {
                    final vencida = CobrancaHelper.isVencidaD1(p);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: p.paga ? corVerdeWhats.withOpacity(0.12) : (vencida ? Colors.redAccent.withOpacity(0.15) : const Color(0xFF142030)),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: p.paga ? corVerdeWhats.withOpacity(0.4) : (vencida ? Colors.redAccent : Colors.white12)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              "Parcela ${p.numero}/${plano.totalParcelas} • Venc: ${p.vencimento}${p.paga ? ' • Paga em ${p.dataBaixa}' : (vencida ? ' • VENCIDA D+${CobrancaHelper.diasAtraso(p)}' : '')}",
                              style: TextStyle(fontSize: 11.5, color: p.paga ? corVerdeWhats : (vencida ? Colors.redAccent : corTextoClaro), fontWeight: FontWeight.bold),
                            ),
                          ),
                          Text(fmtMoeda.format(p.valor), style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: p.paga ? corVerdeWhats : corCianoEletrico)),
                        ],
                      ),
                    );
                  }),
                ],
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('VALOR DO FATURAMENTO:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.white)),
                    Text(fmtMoeda.format(total), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: corVerdeWhats)),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (!fat && !emReceber) ...[
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.amberAccent, foregroundColor: Colors.black),
                        icon: const Icon(Icons.attach_money, size: 16),
                        label: const Text('Editar / Precificar', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _modalGerenciarItensDoServico(s);
                        },
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.orangeAccent, foregroundColor: Colors.black),
                        icon: const Icon(Icons.alt_route_rounded, size: 16),
                        label: const Text('Enviar para Gerir Ciclo de O.S.', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _modalEnviarParaGerirCiclo(s);
                        },
                      ),
                    ],
                    if (!emReceber)
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: fat ? Colors.amberAccent : corVerdeWhats, foregroundColor: fat ? Colors.black : Colors.white),
                        icon: Icon(fat ? Icons.undo : Icons.check_circle, size: 16),
                        label: Text(fat ? 'Reverter para A Faturar' : 'Faturar Agora', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _alternarStatusFaturado(s);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 10),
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

  List<ItemServico> _converterDescricaoEmItens(String descricao, num valorTotal) {
    final descLimpa = CobrancaHelper.descricaoLimpa(descricao);
    if (descLimpa.trim().isEmpty) return [];
    final partes = descLimpa.split(' | ');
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

  String _formatarItensEmDescricao(List<ItemServico> itens) {
    return itens.map((e) {
      final qStr = (e.quantidade % 1 == 0) ? e.quantidade.toInt().toString() : e.quantidade.toString();
      return "${qStr}x ${e.descricao} (R\$ ${e.valorUnitario.toStringAsFixed(2)})";
    }).join(' | ');
  }

  void _modalItemDialog({
    required BuildContext parentCtx,
    ItemServico? itemEdit,
    required void Function(ItemServico itemSalvo) onSalvar,
  }) {
    final dC = TextEditingController(text: itemEdit?.descricao ?? '');
    final qC = TextEditingController(text: itemEdit != null ? (itemEdit.quantidade % 1 == 0 ? itemEdit.quantidade.toInt().toString() : itemEdit.quantidade.toString()) : '1');
    final vC = TextEditingController(text: itemEdit != null ? itemEdit.valorUnitario.toStringAsFixed(2) : '');

    showDialog(
      context: parentCtx,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
        title: Text(itemEdit != null ? '✏️ Editar Item e Preço' : '➕ Adicionar Item e Preço', style: const TextStyle(color: corCianoEletrico, fontSize: 16)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: dC,
                minLines: 3,
                maxLines: 5,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Descrição / Peça / Serviço', alignLabelWithHint: true),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: TextField(controller: qC, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Qtd', isDense: true))),
                const SizedBox(width: 8),
                Expanded(child: TextField(controller: vC, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Valor Unit. (R\$)', isDense: true))),
              ]),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6)),
            child: const Text('Salvar'),
            onPressed: () {
              if (dC.text.trim().isEmpty) return;
              final q = double.tryParse(qC.text.replaceAll(',', '.')) ?? 1;
              final v = double.tryParse(vC.text.replaceAll(',', '.')) ?? 0;
              onSalvar(ItemServico(descricao: dC.text.trim(), quantidade: q, valorUnitario: v));
              Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  void _modalEnviarParaGerirCiclo(Map<String, dynamic> servico) {
    final numOS = _extrairNumeroOS(servico);
    final motivoC = TextEditingController();
    bool enviando = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Colors.orangeAccent),
          ),
          title: const Row(
            children: [
              Icon(Icons.alt_route_rounded, color: Colors.orangeAccent, size: 22),
              SizedBox(width: 8),
              Expanded(child: Text('Enviar para Gerir Ciclo de O.S.', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: corTextoClaro))),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("Cliente: ${servico['cliente'] ?? ''}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: corCianoSuave)),
                if (numOS.isNotEmpty) Text("Ref. O.S.: #$numOS", style: const TextStyle(fontSize: 11, color: Colors.amberAccent, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                const Text(
                  'Este item será removido do Faturamento (sem duplicar) e enviado para Gerir Ciclo de O.S. para decisão da próxima etapa.',
                  style: TextStyle(fontSize: 11, color: Colors.grey),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: motivoC,
                  minLines: 3,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    labelText: 'Motivo da Devolução *',
                    hintText: 'Ex: Ajustar orçamento, retorno/garantia, enviar para bancada...',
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
                      final motivo = motivoC.text.trim();
                      if (motivo.isEmpty) {
                        ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Informe o motivo da devolução!')));
                        return;
                      }
                      setD(() => enviando = true);
                      try {
                        final descLimpa = CobrancaHelper.descricaoLimpa((servico['descricao'] ?? '').toString());
                        final dynamic idOSOrigem = servico['id_os_origem'];
                        if (idOSOrigem != null || numOS.isNotEmpty) {
                          final numLimpo = numOS.replaceAll(RegExp(r'[^\d]'), '');
                          dynamic idAlvo = idOSOrigem;
                          if (idAlvo == null && numLimpo.isNotEmpty) {
                            final busca = await supabase.from('ordens_servico').select('id').ilike('numero_os', '%$numLimpo%').limit(1);
                            if (busca.isNotEmpty) idAlvo = busca.first['id'];
                          }

                          if (idAlvo != null) {
                            await ServicoOS.atualizarCicloOS(
                              id: idAlvo,
                              numeroOS: numOS,
                              novoStatus: CicloOSStatus.aguardandoEscritorio,
                              observacaoTecnico: "[DEVOLVIDO DO FATURAMENTO]: $motivo",
                              visualizadoPeloTecnico: false,
                            );
                          } else {
                            await supabase.from('ordens_servico').insert({
                              'numero_os': numOS.isNotEmpty ? numOS : "OS-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}",
                              'cliente': servico['cliente'] ?? '',
                              'telefone': servico['telefone'] ?? '',
                              'endereco': servico['endereco'] ?? '',
                              'descricao_problema': descLimpa,
                              'tecnico_designado': servico['tecnico'] ?? 'escritorio',
                              'prioridade': 'Normal',
                              'status': CicloOSStatus.aguardandoEscritorio,
                              'data_abertura': DateFormat('dd/MM/yyyy • HH:mm').format(DateTime.now()),
                              'observacao_tecnico': "[DEVOLVIDO DO FATURAMENTO]: $motivo",
                              'visualizado_pelo_tecnico': false,
                            });
                          }
                        } else {
                          final novoNum = "OS-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}";
                          await supabase.from('ordens_servico').insert({
                            'numero_os': novoNum,
                            'cliente': servico['cliente'] ?? '',
                            'telefone': servico['telefone'] ?? '',
                            'endereco': servico['endereco'] ?? '',
                            'descricao_problema': descLimpa,
                            'tecnico_designado': servico['tecnico'] ?? 'escritorio',
                            'prioridade': 'Normal',
                            'status': CicloOSStatus.aguardandoEscritorio,
                            'data_abertura': DateFormat('dd/MM/yyyy • HH:mm').format(DateTime.now()),
                            'observacao_tecnico': "[DEVOLVIDO DO FATURAMENTO]: $motivo",
                            'visualizado_pelo_tecnico': false,
                          });
                        }

                        if (servico['id'] != null && !servico['id'].toString().startsWith('os_')) {
                          await supabase.from('servicos').delete().eq('id', servico['id']);
                        }
                        if (numOS.isNotEmpty) {
                          try {
                            final relacionados = await supabase.from('servicos').select('id, status').ilike('descricao', '%$numOS%');
                            for (final r in relacionados) {
                              final stR = (r['status'] ?? '').toString().toLowerCase();
                              if (!stR.contains('faturad') && !stR.contains('quitad')) {
                                await supabase.from('servicos').delete().eq('id', r['id']);
                              }
                            }
                          } catch (_) {}
                        }

                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(backgroundColor: Colors.orange.shade800, content: const Text('↩️ Item removido do Faturamento e enviado para Gerir Ciclo de O.S.!')),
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

  Future<void> _salvarOuAtualizarServicoDeOS({
    required Map<String, dynamic> servico,
    required String novaDescricao,
    required double totalAtualizado,
    required String novoStatusServico,
    required String novoStatusOS,
    String? telefoneNovo,
  }) async {
    final numOS = _extrairNumeroOS(servico);
    final isOS = servico['id'].toString().startsWith('os_');

    if (isOS) {
      dynamic idExistente;
      if (numOS.isNotEmpty) {
        final busca = await supabase.from('servicos').select('id, status').ilike('descricao', '%$numOS%').limit(1);
        if (busca.isNotEmpty) idExistente = busca.first['id'];
      }

      if (idExistente != null) {
        await supabase.from('servicos').update({
          'cliente': servico['cliente'],
          'telefone': telefoneNovo ?? (servico['telefone'] ?? ''),
          'endereco': servico['endereco'] ?? '',
          'descricao': novaDescricao.isNotEmpty ? novaDescricao : servico['descricao'],
          'quantidade': 1,
          'valor_unitario': totalAtualizado,
          'status': novoStatusServico,
          'data': DateFormat('dd/MM/yyyy').format(DateTime.now()),
        }).eq('id', idExistente);
      } else {
        await supabase.from('servicos').insert({
          'cliente': servico['cliente'],
          'telefone': telefoneNovo ?? (servico['telefone'] ?? ''),
          'endereco': servico['endereco'] ?? '',
          'descricao': novaDescricao.isNotEmpty ? novaDescricao : servico['descricao'],
          'quantidade': 1,
          'valor_unitario': totalAtualizado,
          'status': novoStatusServico,
          'tecnico': servico['tecnico'] ?? 'Equipe Técnica',
          'data': DateFormat('dd/MM/yyyy').format(DateTime.now()),
        });
      }

      await ServicoOS.atualizarCicloOS(
        id: servico['id_os_origem'] ?? servico['id'].toString().replaceFirst('os_', ''),
        numeroOS: numOS,
        novoStatus: novoStatusOS,
        visualizadoPeloTecnico: true,
      );
    } else {
      await supabase.from('servicos').update({
        'telefone': telefoneNovo ?? (servico['telefone'] ?? ''),
        'descricao': novaDescricao,
        'quantidade': 1,
        'valor_unitario': totalAtualizado,
        'status': novoStatusServico,
        'data': DateFormat('dd/MM/yyyy').format(DateTime.now()),
      }).eq('id', servico['id']).timeout(const Duration(seconds: 15));

      if (numOS.isNotEmpty) {
        final numLimpo = numOS.replaceAll(RegExp(r'[^\d]'), '');
        if (numLimpo.isNotEmpty) {
          try {
            await supabase.from('ordens_servico').update({
              'status': novoStatusOS,
              'visualizado_pelo_tecnico': true,
            }).ilike('numero_os', '%$numLimpo%');
          } catch (_) {}
        }
      }
    }
  }
  void _modalGerenciarItensDoServico(Map<String, dynamic> servico) {
    final descBruta = servico['descricao']?.toString() ?? '';
    final planoExistente = CobrancaHelper.extrairPlano(descBruta);
    final num valorTotalOriginal = servico['valor_unitario'] is num ? servico['valor_unitario'] : 0;
    final List<ItemServico> itens = _converterDescricaoEmItens(descBruta, valorTotalOriginal);
    String situacaoFaturamento = (servico['status'] ?? 'Emitir NF').toString().trim();
    if (situacaoFaturamento != 'Emitir NF' &&
        situacaoFaturamento != 'Emitir Recibo' &&
        situacaoFaturamento != 'Aguardando Parcela' &&
        !situacaoFaturamento.startsWith('Faturado')) {
      situacaoFaturamento = 'Emitir NF';
    }
    bool salvando = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) {
          final double totalAtualizado = itens.fold(0.0, (acc, it) => acc + it.subtotal);

          return Dialog.fullscreen(
            child: Scaffold(
              backgroundColor: corFundoApp,
              appBar: AppBar(
                backgroundColor: corCardFundo,
                elevation: 2,
                leading: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white70),
                  tooltip: 'Cancelar e Voltar',
                  onPressed: () => Navigator.pop(ctx),
                ),
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Editar Faturamento', style: TextStyle(color: corCianoEletrico, fontSize: 16, fontWeight: FontWeight.bold)),
                    Text('Cliente: ${servico['cliente'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.grey, fontSize: 11)),
                  ],
                ),
                actions: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: corVerdeWhats,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: salvando
                          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : const Icon(Icons.check_rounded, size: 18),
                      label: const Text('Salvar', style: TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: salvando
                          ? null
                          : () async {
                              setM(() => salvando = true);
                              var novaDescricao = _formatarItensEmDescricao(itens);
                              if (planoExistente != null) {
                                novaDescricao = CobrancaHelper.injetarPlano(novaDescricao, planoExistente);
                              }
                              final bool ehFaturado = situacaoFaturamento.startsWith('Faturado');
                              try {
                                await _salvarOuAtualizarServicoDeOS(
                                  servico: servico,
                                  novaDescricao: novaDescricao,
                                  totalAtualizado: totalAtualizado,
                                  novoStatusServico: situacaoFaturamento,
                                  novoStatusOS: ehFaturado ? CicloOSStatus.faturada : CicloOSStatus.aguardandoFaturamento,
                                );

                                if (ctx.mounted) Navigator.pop(ctx);
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(backgroundColor: Colors.green, content: Text('✅ Faturamento salvo com sucesso!')),
                                  );
                                }
                              } catch (e) {
                                if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao salvar: $e')));
                              } finally {
                                if (ctx.mounted) setM(() => salvando = false);
                              }
                            },
                    ),
                  ),
                ],
              ),
              body: SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: corCardFundo,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: corCianoEletrico.withOpacity(0.5)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('SITUAÇÃO / AÇÃO DO FATURAMENTO:', style: TextStyle(color: corCianoEletrico, fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 0.8)),
                            const SizedBox(height: 10),
                            DropdownButtonFormField<String>(
                              value: situacaoFaturamento,
                              dropdownColor: const Color(0xFF142030),
                              decoration: const InputDecoration(
                                labelText: 'Selecione a ação desejada',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: const [
                                DropdownMenuItem(value: 'Emitir NF', child: Text('📄 Emitir NF (Nota Fiscal)', style: TextStyle(color: Colors.amberAccent, fontSize: 13, fontWeight: FontWeight.bold))),
                                DropdownMenuItem(value: 'Emitir Recibo', child: Text('🧾 Emitir Recibo de Pagamento', style: TextStyle(color: corCianoEletrico, fontSize: 13, fontWeight: FontWeight.bold))),
                                DropdownMenuItem(value: 'Aguardando Parcela', child: Text('⏳ Aguardando Parcela / Pagamento', style: TextStyle(color: Colors.orangeAccent, fontSize: 13, fontWeight: FontWeight.bold))),
                                DropdownMenuItem(value: 'Faturado', child: Text('✅ Quitado / Faturado', style: TextStyle(color: corVerdeWhats, fontSize: 13, fontWeight: FontWeight.bold))),
                              ],
                              onChanged: (v) => setM(() => situacaoFaturamento = v ?? 'Emitir NF'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Peças e Serviços Executados:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: corTextoClaro)),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: corCianoEletrico,
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                            icon: const Icon(Icons.add, size: 16),
                            label: const Text('Adicionar Item', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                            onPressed: () => _modalItemDialog(parentCtx: ctx, onSalvar: (novo) => setM(() => itens.add(novo))),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (itens.isEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(color: corCardFundo, borderRadius: BorderRadius.circular(10)),
                          child: const Center(
                            child: Text('Nenhuma peça ou serviço listado.\nToque em "+ Adicionar Item" acima.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 13)),
                          ),
                        )
                      else
                        ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: itens.length,
                          itemBuilder: (_, idx) {
                            final it = itens[idx];
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              color: corCardFundo,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Colors.white12)),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(it.descricao, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: corTextoClaro)),
                                          const SizedBox(height: 4),
                                          Text(
                                            "${it.quantidade % 1 == 0 ? it.quantidade.toInt() : it.quantidade} un x R\$ ${it.valorUnitario.toStringAsFixed(2)} = R\$ ${it.subtotal.toStringAsFixed(2)}",
                                            style: const TextStyle(color: corCianoSuave, fontSize: 12),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.edit, color: corCianoSuave, size: 20),
                                      tooltip: 'Editar Item',
                                      onPressed: () => _modalItemDialog(parentCtx: ctx, itemEdit: it, onSalvar: (ed) => setM(() => itens[idx] = ed)),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                                      tooltip: 'Remover',
                                      onPressed: () => setM(() => itens.removeAt(idx)),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      const SizedBox(height: 20),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF142030),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: corCianoEletrico.withOpacity(0.6), width: 1.5),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('VALOR TOTAL DO FATURAMENTO:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: Colors.white)),
                            Text('R\$ ${totalAtualizado.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: corCianoEletrico)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 30),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _modalFaturarComCobranca(Map<String, dynamic> servico) async {
    final num qtdChk = servico['quantidade'] is num ? servico['quantidade'] : 1;
    final num valChk = servico['valor_unitario'] is num ? servico['valor_unitario'] : 0;
    final double totalOriginal = (qtdChk * valChk).toDouble();

    if (totalOriginal <= 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.redAccent,
            content: Text('⚠️ O.S. sem valor (R\$ 0,00) não pode ser faturada! Edite e adicione os valores primeiro.'),
            duration: Duration(seconds: 3),
          ),
        );
      }
      return;
    }

    String cpfInicial = (servico['cpf_cnpj'] ?? '').toString().trim();
    if (cpfInicial.isEmpty) {
      try {
        final cliNome = (servico['cliente'] ?? '').toString().trim();
        if (cliNome.isNotEmpty) {
          final locais = await CacheOffline.carregarClientesLocal();
          final localHit = locais.where((c) => c.nome.trim().toLowerCase() == cliNome.toLowerCase()).firstOrNull;
          if (localHit != null && localHit.documento.trim().isNotEmpty) {
            cpfInicial = localHit.documento.trim();
          } else {
            final res = await supabase.from('clientes').select('cpf_cnpj').ilike('nome', cliNome).maybeSingle();
            if (res != null) cpfInicial = (res['cpf_cnpj'] ?? '').toString().trim();
          }
        }
      } catch (_) {}
    }

    if (!mounted) return;

    final fmtData = DateFormat('dd/MM/yyyy');
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final agora = DateTime.now();
    final hoje = DateTime(agora.year, agora.month, agora.day);

    String tipoDoc = 'Nota Fiscal'; // Nota Fiscal | Recibo
    String formaPagamento = 'À Vista'; // À Vista | Boleto Parcelado
    bool recebidoNaHora = false;
    DateTime vencAVista = hoje.add(const Duration(days: 7));
    DateTime primeiroVencBoleto = hoje.add(const Duration(days: 30));

    final notaCtrl = TextEditingController();
    final cpfCtrl = TextEditingController(text: cpfInicial);
    final foneCtrl = TextEditingController(text: (servico['telefone'] ?? '').toString());
    final valorTotalCtrl = TextEditingController(text: totalOriginal.toStringAsFixed(2));
    final entradaCtrl = TextEditingController(text: '0.00');
    final qtdParcelasCtrl = TextEditingController(text: '2');
    final intervaloDiasCtrl = TextEditingController(text: '30');
    bool salvando = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) {
          final double vTotal = double.tryParse(valorTotalCtrl.text.replaceAll(',', '.')) ?? totalOriginal;
          final double vEntrada = double.tryParse(entradaCtrl.text.replaceAll(',', '.')) ?? 0.0;
          final double vAParcelar = (vTotal - vEntrada) > 0 ? (vTotal - vEntrada) : 0.0;
          final int qtdP = int.tryParse(qtdParcelasCtrl.text.trim()) ?? 2;
          final int intervaloP = int.tryParse(intervaloDiasCtrl.text.trim()) ?? 30;
          final bool intervaloValido = intervaloP >= 1 && intervaloP <= 30;

          final List<ParcelaCobranca> previewParcelas = (formaPagamento == 'Boleto Parcelado' && vAParcelar > 0 && qtdP >= 1 && intervaloValido)
              ? CobrancaHelper.gerarParcelas(
                  valorAParcelar: vAParcelar,
                  qtdParcelas: qtdP,
                  primeiroVencimento: primeiroVencBoleto,
                  intervaloDias: intervaloP,
                )
              : [];

          return AlertDialog(
            backgroundColor: corCardFundo,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corVerdeWhats, width: 1.5)),
            title: const Row(
              children: [
                Icon(Icons.receipt_long_rounded, color: corVerdeWhats, size: 22),
                SizedBox(width: 8),
                Expanded(child: Text('Emitir Faturamento & Cobrança', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold))),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text("Cliente: ${servico['cliente'] ?? ''}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: corCianoSuave)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: cpfCtrl, decoration: const InputDecoration(labelText: 'CPF / CNPJ', isDense: true))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: foneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Telefone / WhatsApp', isDense: true))),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text('1. DOCUMENTO E NÚMERO:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('📄 Nota Fiscal', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: tipoDoc == 'Nota Fiscal',
                          selectedColor: Colors.amberAccent,
                          onSelected: (_) => setM(() => tipoDoc = 'Nota Fiscal'),
                        ),
                        ChoiceChip(
                          label: const Text('🧾 Recibo', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: tipoDoc == 'Recibo',
                          selectedColor: corCianoEletrico,
                          onSelected: (_) => setM(() => tipoDoc = 'Recibo'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: notaCtrl,
                      decoration: InputDecoration(
                        labelText: tipoDoc == 'Nota Fiscal' ? 'Nº da Nota Fiscal *' : 'Nº do Recibo (opcional)',
                        hintText: 'Ex: 001452',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text('2. FORMA DE PAGAMENTO:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('💵 À Vista (até 7d)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: formaPagamento == 'À Vista',
                          selectedColor: corVerdeWhats,
                          onSelected: (_) => setM(() => formaPagamento = 'À Vista'),
                        ),
                        ChoiceChip(
                          label: const Text('🏦 Boleto Parcelado', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: formaPagamento == 'Boleto Parcelado',
                          selectedColor: Colors.orangeAccent,
                          onSelected: (_) => setM(() => formaPagamento = 'Boleto Parcelado'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (formaPagamento == 'À Vista') ...[
                      Wrap(
                        spacing: 6,
                        children: [
                          ChoiceChip(
                            label: const Text('✅ Recebido Hoje (Quitar)', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                            selected: recebidoNaHora,
                            selectedColor: corVerdeWhats,
                            onSelected: (_) => setM(() => recebidoNaHora = true),
                          ),
                          ChoiceChip(
                            label: const Text('📆 Prazo À Vista (1 a 7 dias)', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                            selected: !recebidoNaHora,
                            selectedColor: Colors.amberAccent,
                            onSelected: (_) => setM(() => recebidoNaHora = false),
                          ),
                        ],
                      ),
                      if (!recebidoNaHora) ...[
                        const SizedBox(height: 8),
                        const Text('Vencimento À Vista (máximo 7 dias):', style: TextStyle(fontSize: 11, color: Colors.amberAccent, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          children: [1, 3, 5, 7].map((d) {
                            final dt = hoje.add(Duration(days: d));
                            final sel = vencAVista.difference(hoje).inDays == d;
                            return ChoiceChip(
                              label: Text('+$d d', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                              selected: sel,
                              selectedColor: corCianoEletrico,
                              onSelected: (_) => setM(() => vencAVista = dt),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 6),
                        InkWell(
                          onTap: () async {
                            final esc = await showDatePicker(
                              context: context,
                              initialDate: vencAVista,
                              firstDate: hoje,
                              lastDate: hoje.add(const Duration(days: 7)),
                              builder: (c, w) => Theme(data: ThemeData.dark().copyWith(colorScheme: const ColorScheme.dark(primary: corCianoEletrico, onPrimary: Colors.black, surface: corCardFundo)), child: w!),
                            );
                            if (esc != null) setM(() => vencAVista = esc);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(color: const Color(0xFF142030), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.amberAccent.withOpacity(0.5))),
                            child: Row(
                              children: [
                                const Icon(Icons.calendar_month, color: Colors.amberAccent, size: 16),
                                const SizedBox(width: 8),
                                Expanded(child: Text("Vence em: ${fmtData.format(vencAVista)}", style: const TextStyle(color: Colors.amberAccent, fontSize: 12, fontWeight: FontWeight.bold))),
                                const Text('Alterar (máx 7d)', style: TextStyle(color: corCianoSuave, fontSize: 10)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ] else ...[
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: valorTotalCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(labelText: 'Valor Total (R\$)', isDense: true),
                              onChanged: (_) => setM(() {}),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: entradaCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(labelText: 'Entrada Hoje (R\$)', isDense: true),
                              onChanged: (_) => setM(() {}),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: qtdParcelasCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(labelText: 'Qtd. Parcelas *', isDense: true),
                              onChanged: (_) => setM(() {}),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: intervaloDiasCtrl,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: 'Dias entre parcelas (máx 30)',
                                isDense: true,
                                errorText: !intervaloValido ? 'Máx 30 dias!' : null,
                              ),
                              onChanged: (_) => setM(() {}),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 5,
                        children: [7, 15, 21, 28, 30].map((d) => ChoiceChip(
                          label: Text('${d}d', style: const TextStyle(fontSize: 10)),
                          selected: intervaloP == d,
                          selectedColor: Colors.orangeAccent,
                          onSelected: (_) => setM(() => intervaloDiasCtrl.text = d.toString()),
                        )).toList(),
                      ),
                      const SizedBox(height: 8),
                      InkWell(
                        onTap: () async {
                          final esc = await showDatePicker(
                            context: context,
                            initialDate: primeiroVencBoleto,
                            firstDate: hoje,
                            lastDate: DateTime(2035),
                            builder: (c, w) => Theme(data: ThemeData.dark().copyWith(colorScheme: const ColorScheme.dark(primary: corCianoEletrico, onPrimary: Colors.black, surface: corCardFundo)), child: w!),
                          );
                          if (esc != null) setM(() => primeiroVencBoleto = esc);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(color: const Color(0xFF142030), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.orangeAccent.withOpacity(0.5))),
                          child: Row(
                            children: [
                              const Icon(Icons.event, color: Colors.orangeAccent, size: 16),
                              const SizedBox(width: 8),
                              Expanded(child: Text("1º Vencimento: ${fmtData.format(primeiroVencBoleto)}", style: const TextStyle(color: Colors.orangeAccent, fontSize: 12, fontWeight: FontWeight.bold))),
                              const Text('Alterar', style: TextStyle(color: corCianoSuave, fontSize: 10)),
                            ],
                          ),
                        ),
                      ),
                      if (previewParcelas.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        const Text('Prévia dos Boletos:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                        const SizedBox(height: 4),
                        Container(
                          constraints: const BoxConstraints(maxHeight: 130),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(color: const Color(0xFF142030), borderRadius: BorderRadius.circular(8)),
                          child: ListView.builder(
                            shrinkWrap: true,
                            itemCount: previewParcelas.length,
                            itemBuilder: (_, idx) {
                              final p = previewParcelas[idx];
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text("Parcela ${p.numero}/${previewParcelas.length} • ${p.vencimento}", style: const TextStyle(fontSize: 11, color: corTextoClaro)),
                                    Text(moeda.format(p.valor), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.amberAccent)),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white),
                icon: salvando
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : const Icon(Icons.check_circle, size: 16),
                label: const Text('Confirmar Emissão', style: TextStyle(fontWeight: FontWeight.bold)),
                onPressed: salvando
                    ? null
                    : () async {
                        final numNota = notaCtrl.text.trim();
                        if (tipoDoc == 'Nota Fiscal' && numNota.isEmpty) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Informe o Nº da Nota Fiscal!')),
                          );
                          return;
                        }
                        if (formaPagamento == 'Boleto Parcelado') {
                          if (!intervaloValido || qtdP < 1 || vAParcelar <= 0) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(backgroundColor: Colors.redAccent, content: Text('⚠️ Confira valor, quantidade de parcelas e intervalo (máx 30 dias)!')),
                            );
                            return;
                          }
                        }

                        setM(() => salvando = true);
                        try {
                          late PlanoCobranca plano;
                          late String novoStatusSrv;

                          if (formaPagamento == 'À Vista') {
                            if (recebidoNaHora) {
                              plano = PlanoCobranca(
                                tipoDoc: tipoDoc,
                                numeroNota: numNota,
                                formaPagamento: 'À Vista',
                                valorTotal: vTotal,
                                valorEntrada: vTotal,
                                cpfCnpj: cpfCtrl.text.trim(),
                                parcelas: [
                                  ParcelaCobranca(
                                    numero: 1,
                                    valor: vTotal,
                                    vencimento: fmtData.format(hoje),
                                    paga: true,
                                    dataBaixa: fmtData.format(hoje),
                                    obsBaixa: 'Recebido na emissão',
                                  ),
                                ],
                              );
                              novoStatusSrv = tipoDoc == 'Nota Fiscal' ? 'Faturado (NF)' : 'Faturado (Recibo)';
                            } else {
                              plano = PlanoCobranca(
                                tipoDoc: tipoDoc,
                                numeroNota: numNota,
                                formaPagamento: 'À Vista',
                                valorTotal: vTotal,
                                valorEntrada: 0.0,
                                cpfCnpj: cpfCtrl.text.trim(),
                                parcelas: [
                                  ParcelaCobranca(
                                    numero: 1,
                                    valor: vTotal,
                                    vencimento: fmtData.format(vencAVista),
                                  ),
                                ],
                              );
                              novoStatusSrv = 'A Receber (À Vista)';
                            }
                          } else {
                            plano = PlanoCobranca(
                              tipoDoc: tipoDoc,
                              numeroNota: numNota,
                              formaPagamento: 'Boleto Parcelado',
                              valorTotal: vTotal,
                              valorEntrada: vEntrada,
                              cpfCnpj: cpfCtrl.text.trim(),
                              parcelas: previewParcelas,
                            );
                            novoStatusSrv = 'A Receber (0/${previewParcelas.length})';
                          }

                          final novaDesc = CobrancaHelper.injetarPlano((servico['descricao'] ?? '').toString(), plano);

                          await _salvarOuAtualizarServicoDeOS(
                            servico: servico,
                            novaDescricao: novaDesc,
                            totalAtualizado: vTotal,
                            novoStatusServico: novoStatusSrv,
                            novoStatusOS: CicloOSStatus.faturada,
                            telefoneNovo: foneCtrl.text.trim(),
                          );

                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                backgroundColor: corVerdeWhats,
                                content: Text(
                                  novoStatusSrv.startsWith('Faturado')
                                      ? '✅ Quitado e movido para Faturados!'
                                      : '📆 Emitido! Parcela(s) em Contas a Receber com alerta D+1 ativo.',
                                ),
                              ),
                            );
                            if (tipoDoc == 'Recibo' && novoStatusSrv.startsWith('Faturado')) {
                              _gerarDocDiretoDoServico({...servico, 'descricao': novaDesc, 'valor_unitario': vTotal}, 'RECIBO');
                            }
                          }
                        } catch (e) {
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao emitir: $e')));
                        } finally {
                          if (ctx.mounted) setM(() => salvando = false);
                        }
                      },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _modalBaixarParcela(Map<String, dynamic> servico, PlanoCobranca plano, int idxParcela) async {
    final p = plano.parcelas[idxParcela];
    final fmtData = DateFormat('dd/MM/yyyy');
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    DateTime dataBaixa = DateTime.now();
    final obsC = TextEditingController();
    bool baixando = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: corVerdeWhats)),
          title: const Row(
            children: [
              Icon(Icons.account_balance_rounded, color: corVerdeWhats, size: 22),
              SizedBox(width: 8),
              Expanded(child: Text('Confirmar Baixa Bancária', style: TextStyle(color: corVerdeWhats, fontSize: 15, fontWeight: FontWeight.bold))),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("Cliente: ${servico['cliente'] ?? ''}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: corTextoClaro)),
              if (plano.numeroNota.isNotEmpty) Text("${plano.tipoDoc} Nº ${plano.numeroNota}", style: const TextStyle(fontSize: 11.5, color: Colors.amberAccent)),
              const SizedBox(height: 8),
              Text("Parcela ${p.numero}/${plano.totalParcelas} • Valor: ${moeda.format(p.valor)}", style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: corCianoEletrico)),
              Text("Vencimento: ${p.vencimento}", style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
              const SizedBox(height: 10),
              InkWell(
                onTap: () async {
                  final esc = await showDatePicker(
                    context: context,
                    initialDate: dataBaixa,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2035),
                    builder: (c, w) => Theme(data: ThemeData.dark().copyWith(colorScheme: const ColorScheme.dark(primary: corCianoEletrico, onPrimary: Colors.black, surface: corCardFundo)), child: w!),
                  );
                  if (esc != null) setD(() => dataBaixa = esc);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(color: const Color(0xFF142030), borderRadius: BorderRadius.circular(8), border: Border.all(color: corVerdeWhats.withOpacity(0.5))),
                  child: Row(
                    children: [
                      const Icon(Icons.calendar_today, color: corVerdeWhats, size: 15),
                      const SizedBox(width: 8),
                      Expanded(child: Text("Pago em: ${fmtData.format(dataBaixa)}", style: const TextStyle(color: corVerdeWhats, fontSize: 12, fontWeight: FontWeight.bold))),
                      const Text('Alterar', style: TextStyle(color: corCianoSuave, fontSize: 10)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: obsC,
                decoration: const InputDecoration(labelText: 'Observação bancária (opcional)', hintText: 'Ex: Caiu Banco do Brasil / Pix', isDense: true),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white),
              icon: baixando
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : const Icon(Icons.check_circle, size: 16),
              label: const Text('Baixar Parcela', style: TextStyle(fontWeight: FontWeight.bold)),
              onPressed: baixando
                  ? null
                  : () async {
                      setD(() => baixando = true);
                      try {
                        p.paga = true;
                        p.dataBaixa = fmtData.format(dataBaixa);
                        p.obsBaixa = obsC.text.trim();

                        final String novoStatus = plano.todasPagas
                            ? (plano.tipoDoc == 'Nota Fiscal' ? 'Faturado (NF)' : 'Faturado (Recibo)')
                            : (plano.formaPagamento == 'À Vista'
                                ? 'A Receber (À Vista)'
                                : 'A Receber (${plano.pagasCount}/${plano.totalParcelas})');

                        final novaDesc = CobrancaHelper.injetarPlano((servico['descricao'] ?? '').toString(), plano);
                        await supabase.from('servicos').update({
                          'descricao': novaDesc,
                          'status': novoStatus,
                          'data': fmtData.format(dataBaixa),
                        }).eq('id', servico['id']);

                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              backgroundColor: corVerdeWhats,
                              content: Text(plano.todasPagas
                                  ? '✅ Última parcela baixada! Serviço 100% Faturado.'
                                  : '✅ Parcela ${p.numero}/${plano.totalParcelas} baixada com sucesso!'),
                            ),
                          );
                        }
                      } catch (e) {
                        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro: $e')));
                      } finally {
                        if (ctx.mounted) setD(() => baixando = false);
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _estornarParcela(Map<String, dynamic> servico, PlanoCobranca plano, int idxParcela) async {
    final p = plano.parcelas[idxParcela];
    final conf = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Colors.amberAccent)),
        title: const Text('Estornar Parcela?', style: TextStyle(color: Colors.amberAccent, fontSize: 15, fontWeight: FontWeight.bold)),
        content: Text('Deseja reabrir a parcela ${p.numero}/${plano.totalParcelas} de "${servico['cliente']}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.amberAccent, foregroundColor: Colors.black),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sim, Estornar'),
          ),
        ],
      ),
    );
    if (conf != true) return;

    p.paga = false;
    p.dataBaixa = '';
    p.obsBaixa = '';
    final String novoStatus = plano.formaPagamento == 'À Vista'
        ? 'A Receber (À Vista)'
        : 'A Receber (${plano.pagasCount}/${plano.totalParcelas})';
    final novaDesc = CobrancaHelper.injetarPlano((servico['descricao'] ?? '').toString(), plano);
    await supabase.from('servicos').update({'descricao': novaDesc, 'status': novoStatus}).eq('id', servico['id']);
  }

  void _verificarEAlertarVencidasD1(List<Map<String, dynamic>> listaReceber) {
    if (_alertaD1JaMostrado || !mounted) return;
    final List<Map<String, dynamic>> vencidas = [];
    for (final s in listaReceber) {
      final plano = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
      if (plano == null) continue;
      for (int i = 0; i < plano.parcelas.length; i++) {
        final p = plano.parcelas[i];
        if (CobrancaHelper.isVencidaD1(p)) {
          vencidas.add({'servico': s, 'plano': plano, 'parcela': p, 'idx': i});
        }
      }
    }
    if (vencidas.isEmpty) return;

    _alertaD1JaMostrado = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      SystemSound.play(SystemSoundType.alert);
      _modalAlertaVencidasD1(vencidas);
    });
  }

  void _modalAlertaVencidasD1(List<Map<String, dynamic>> vencidas) {
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Colors.redAccent, width: 2)),
        title: const Row(
          children: [
            Icon(Icons.notifications_active_rounded, color: Colors.redAccent, size: 26),
            SizedBox(width: 8),
            Expanded(child: Text('🏦 Conferir no Banco (D+1)', style: TextStyle(color: Colors.redAccent, fontSize: 15.5, fontWeight: FontWeight.bold))),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Você tem ${vencidas.length} parcela(s) com vencimento atingido há 1+ dia. Verifique no extrato bancário e dê baixa:',
                  style: const TextStyle(color: corTextoClaro, fontSize: 12),
                ),
                const SizedBox(height: 10),
                ...vencidas.map((item) {
                  final s = item['servico'] as Map<String, dynamic>;
                  final plano = item['plano'] as PlanoCobranca;
                  final p = item['parcela'] as ParcelaCobranca;
                  final idx = item['idx'] as int;
                  final atraso = CobrancaHelper.diasAtraso(p);
                  return Card(
                    color: Colors.redAccent.withOpacity(0.12),
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s['cliente'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.white)),
                          if (plano.numeroNota.isNotEmpty)
                            Text("${plano.tipoDoc} Nº ${plano.numeroNota}", style: const TextStyle(fontSize: 11, color: Colors.amberAccent)),
                          Text(
                            "Parcela ${p.numero}/${plano.totalParcelas} • ${moeda.format(p.valor)} • Venc: ${p.vencimento} (D+$atraso)",
                            style: const TextStyle(fontSize: 11.5, color: Colors.redAccent, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(side: const BorderSide(color: corVerdeWhats), foregroundColor: corVerdeWhats, visualDensity: VisualDensity.compact),
                                icon: const Icon(Icons.chat, size: 13),
                                label: const Text('Cobrar', style: TextStyle(fontSize: 10.5)),
                                onPressed: () => _abrirWhatsAppCobranca(
                                  telefone: (s['telefone'] ?? '').toString(),
                                  cliente: (s['cliente'] ?? '').toString(),
                                  numeroNota: plano.numeroNota,
                                  tipoDoc: plano.tipoDoc,
                                  parcela: p,
                                  totalParcelas: plano.totalParcelas,
                                ),
                              ),
                              const SizedBox(width: 6),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white, visualDensity: VisualDensity.compact),
                                icon: const Icon(Icons.check, size: 13),
                                label: const Text('Baixar', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _modalBaixarParcela(s, plano, idx);
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black),
            onPressed: () {
              Navigator.pop(ctx);
              setState(() {
                _aba = 'Receber';
                _somenteVencidasD1 = true;
              });
            },
            child: const Text('Ir para Vencidas D+1', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar', style: TextStyle(color: Colors.grey))),
        ],
      ),
    );
  }

  Future<void> _alternarStatusFaturado(Map<String, dynamic> servico) async {
    final st = (servico['status'] ?? '').toString().trim();
    final bool estaFaturado = st == 'Faturado' || st == 'Quitado' || st.startsWith('Faturado');
    final numOS = _extrairNumeroOS(servico);

    if (estaFaturado) {
      final confirmar = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Colors.amberAccent)),
          title: const Text('Reverter para Pendente?', style: TextStyle(color: Colors.amberAccent, fontSize: 16, fontWeight: FontWeight.bold)),
          content: Text('Deseja retornar este serviço de "${servico['cliente']}" para a lista A Faturar?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.amberAccent, foregroundColor: Colors.black),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirmar Reversão'),
            ),
          ],
        ),
      );

      if (confirmar != true) return;

      try {
        final bool isOS = servico['id'].toString().startsWith('os_');
        if (isOS) {
          await ServicoOS.atualizarCicloOS(
            id: servico['id_os_origem'] ?? servico['id'].toString().replaceFirst('os_', ''),
            numeroOS: numOS,
            novoStatus: CicloOSStatus.aguardandoFaturamento,
            visualizadoPeloTecnico: false,
          );
        } else {
          final dynamic idReal = int.tryParse(servico['id'].toString()) ?? servico['id'];
          final descLimpa = CobrancaHelper.descricaoLimpa((servico['descricao'] ?? '').toString());
          await supabase.from('servicos').update({
            'status': 'Pendente',
            'descricao': descLimpa,
            'data': DateFormat('dd/MM/yyyy').format(DateTime.now()),
          }).eq('id', idReal).timeout(const Duration(seconds: 15));

          if (numOS.isNotEmpty) {
            final numLimpo = numOS.replaceAll(RegExp(r'[^\d]'), '');
            if (numLimpo.isNotEmpty) {
              try {
                await supabase.from('ordens_servico').update({
                  'status': CicloOSStatus.aguardandoFaturamento,
                }).ilike('numero_os', '%$numLimpo%');
              } catch (_) {}
            }
          }
        }

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            backgroundColor: Colors.amber,
            content: Text('↩️ Serviço revertido para A Faturar (Pendente).'),
            duration: Duration(seconds: 2),
          ));
        }
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao reverter: $e')));
      }
      return;
    }

    await _modalFaturarComCobranca(servico);
  }

  void _modalRelatorioConsolidadoDetalhado(List<Map<String, dynamic>> todosServicos) {
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    double totalPendente = 0.0;
    int qtdPendentes = 0;
    double totalAReceber = 0.0;
    int qtdAReceber = 0;
    double totalFaturado = 0.0;
    int qtdFaturados = 0;

    for (var s in todosServicos) {
      final num q = s['quantidade'] is num ? s['quantidade'] : 1;
      final num v = s['valor_unitario'] is num ? s['valor_unitario'] : 0;
      final total = q * v;
      final st = (s['status'] ?? '').toString().trim();

      if (st == 'Faturado' || st == 'Quitado' || st.startsWith('Faturado')) {
        totalFaturado += total;
        qtdFaturados++;
      } else if (st.startsWith('A Receber')) {
        final plano = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
        totalAReceber += plano != null ? plano.saldoRestante : total;
        qtdAReceber++;
      } else {
        totalPendente += total;
        qtdPendentes++;
      }
    }

    final double totalGeral = totalPendente + totalAReceber + totalFaturado;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
        title: const Row(
          children: [
            Icon(Icons.analytics_rounded, color: corCianoEletrico, size: 24),
            SizedBox(width: 8),
            Text('Relatório Geral Completo', style: TextStyle(color: corCianoEletrico, fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0x26FFC107), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.amberAccent.withAlpha(90))),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text("🟡 A FATURAR", style: TextStyle(color: Colors.amberAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                      Text("$qtdPendentes serviço(s)", style: const TextStyle(color: Colors.grey, fontSize: 10.5)),
                    ]),
                    Text(moeda.format(totalPendente), style: const TextStyle(color: Colors.amberAccent, fontSize: 14, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Colors.orangeAccent.withOpacity(0.14), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.orangeAccent.withAlpha(90))),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text("📆 A RECEBER (PARCELAS)", style: TextStyle(color: Colors.orangeAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                      Text("$qtdAReceber cobrança(s)", style: const TextStyle(color: Colors.grey, fontSize: 10.5)),
                    ]),
                    Text(moeda.format(totalAReceber), style: const TextStyle(color: Colors.orangeAccent, fontSize: 14, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0x2625D366), borderRadius: BorderRadius.circular(10), border: Border.all(color: corVerdeWhats.withAlpha(90))),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text("✅ QUITADOS / FATURADOS", style: TextStyle(color: corVerdeWhats, fontSize: 11, fontWeight: FontWeight.bold)),
                      Text("$qtdFaturados serviço(s)", style: const TextStyle(color: Colors.grey, fontSize: 10.5)),
                    ]),
                    Text(moeda.format(totalFaturado), style: const TextStyle(color: corVerdeWhats, fontSize: 14, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0x2600D4FF), borderRadius: BorderRadius.circular(10), border: Border.all(color: corCianoEletrico, width: 1.5)),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text("🔵 MONTANTE GERAL", style: TextStyle(color: corCianoEletrico, fontSize: 11.5, fontWeight: FontWeight.bold)),
                    Text(moeda.format(totalGeral), style: const TextStyle(color: corCianoEletrico, fontSize: 16, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar', style: TextStyle(color: Colors.grey))),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black),
            icon: const Icon(Icons.picture_as_pdf, size: 16),
            label: const Text('Gerar Relatório PDF'),
            onPressed: () {
              Navigator.pop(ctx);
              _gerarRelatorioPdf('Consolidado Geral', todosServicos);
            },
          ),
        ],
      ),
    );
  }

  void _escolherEGerarRelatorio(List<Map<String, dynamic>> todosServicos) {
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
              const Text("📄 Emitir Relatório Financeiro", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: corCianoEletrico)),
              const SizedBox(height: 12),
              ListTile(
                dense: true,
                leading: const CircleAvatar(backgroundColor: Color(0x33FFC107), child: Icon(Icons.pending_actions, color: Colors.amberAccent, size: 20)),
                title: const Text("Relatório de Pendentes (A Faturar)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro)),
                onTap: () {
                  Navigator.pop(ctx);
                  _gerarRelatorioPdf('A Faturar (Pendentes)', todosServicos.where((s) {
                    final st = (s['status'] ?? '').toString();
                    return !st.startsWith('Faturado') && st != 'Quitado' && !st.startsWith('A Receber');
                  }).toList());
                },
              ),
              ListTile(
                dense: true,
                leading: const CircleAvatar(backgroundColor: Color(0x33FF9800), child: Icon(Icons.calendar_month, color: Colors.orangeAccent, size: 20)),
                title: const Text("Relatório de Contas a Receber (À Vista / Boletos)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro)),
                onTap: () {
                  Navigator.pop(ctx);
                  _gerarRelatorioPdf('Contas a Receber', todosServicos.where((s) => (s['status'] ?? '').toString().startsWith('A Receber')).toList());
                },
              ),
              ListTile(
                dense: true,
                leading: const CircleAvatar(backgroundColor: Color(0x3325D366), child: Icon(Icons.check_circle, color: corVerdeWhats, size: 20)),
                title: const Text("Relatório de Faturados (Quitados)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro)),
                onTap: () {
                  Navigator.pop(ctx);
                  _gerarRelatorioPdf('Faturados', todosServicos.where((s) {
                    final st = (s['status'] ?? '').toString();
                    return st == 'Faturado' || st == 'Quitado' || st.startsWith('Faturado');
                  }).toList());
                },
              ),
              ListTile(
                dense: true,
                leading: const CircleAvatar(backgroundColor: Color(0x3300D4FF), child: Icon(Icons.analytics_rounded, color: corCianoEletrico, size: 20)),
                title: const Text("Relatório Completo (Consolidado)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro)),
                onTap: () {
                  Navigator.pop(ctx);
                  _modalRelatorioConsolidadoDetalhado(todosServicos);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _gerarRelatorioPdf(String tipo, List<Map<String, dynamic>> lista) async {
    if (lista.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Não há serviços para gerar este relatório.')));
      return;
    }
    setState(() => _gerandoRelatorio = true);
    try {
      final listaLimpa = lista.map((s) {
        final copia = Map<String, dynamic>.from(s);
        copia['descricao'] = CobrancaHelper.descricaoLimpa((s['descricao'] ?? '').toString());
        return copia;
      }).toList();
      final f = await PdfEngine.gerarRelatorioFaturamentoPdf(tipoRelatorio: tipo, servicos: listaLimpa);
      await Share.shareXFiles([XFile(f.path)], text: 'Relatório Financeiro - $tipo');
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao gerar relatório: $e')));
    } finally {
      if (mounted) setState(() => _gerandoRelatorio = false);
    }
  }

  void _gerarDocDiretoDoServico(Map<String, dynamic> servico, String tipoDoc) {
    final num valorTotalOriginal = servico['valor_unitario'] is num ? servico['valor_unitario'] : 0;
    final List<ItemServico> itens = _converterDescricaoEmItens(servico['descricao']?.toString() ?? '', valorTotalOriginal);

    final clienteObj = DadosCliente(
      nome: servico['cliente'] ?? '',
      telefone: servico['telefone'] ?? '',
      documento: servico['cpf_cnpj'] ?? '',
      endereco: servico['endereco'] ?? '',
    );

    PdfEngine.gerarECompartilhar(
      tipoDoc: 'RECIBO',
      cliente: clienteObj,
      destaque: 'RECIBO DE PAGAMENTO QUITADO',
      itens: itens,
      obs: 'Atendimento técnico: ${servico['tecnico'] ?? 'Equipe Técnica'}',
    );
  }

  void _confirmarExclusaoServico(dynamic id, [Map<String, dynamic>? item]) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Colors.redAccent)),
        title: const Text('Excluir Registro?', style: TextStyle(color: Colors.redAccent, fontSize: 16, fontWeight: FontWeight.bold)),
        content: const Text('Tem certeza que deseja apagar este registro do faturamento?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            child: const Text('Sim, Excluir'),
            onPressed: () async {
              try {
                final String idStr = id.toString();
                final bool isOS = idStr.startsWith('os_');

                if (isOS) {
                  final dynamic idOS = item?['id_os_origem'] ?? int.tryParse(idStr.replaceFirst('os_', ''));
                  if (idOS != null) {
                    await supabase.from('ordens_servico').update({'status': 'Cancelada'}).eq('id', idOS);
                  }
                } else {
                  final dynamic idReal = int.tryParse(idStr) ?? id;
                  await supabase.from('servicos').delete().eq('id', idReal);
                }

                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(backgroundColor: Colors.green, content: Text('🗑️ Registro excluído com sucesso!')),
                  );
                  setState(() {});
                }
              } catch (e) {
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao excluir: $e')),
                  );
                }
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
    return Scaffold(
      body: Column(
        children: [
          const BannerOSPrime(subtituloTela: 'Faturamento & Contas a Receber', exibirBotaoVoltar: true),
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _streamServicos,
              builder: (context, snapServicos) {
                return StreamBuilder<List<Map<String, dynamic>>>(
                  stream: _streamOS,
                  builder: (context, snapOS) {
                    final listaServicos = snapServicos.data ?? [];
                    final listaOS = snapOS.data ?? [];

                    final osNoFaturamento = listaOS.where((o) {
                      final st = (o['status'] ?? '').toString().trim().toLowerCase();
                      if (st.contains('cancel') || st.contains('exclu')) return false;
                      return st == 'aguardando faturamento' || st == 'faturada' || st == 'faturado';
                    }).toList();

                    final List<Map<String, dynamic>> todos = List.from(listaServicos);

                    for (var o in osNoFaturamento) {
                      final numOS = (o['numero_os'] ?? '').toString().trim();
                      if (numOS.isNotEmpty) {
                        final bool jaExiste = todos.any((s) => CobrancaHelper.descricaoLimpa((s['descricao'] ?? '').toString()).contains(numOS));
                        if (jaExiste) continue;
                      }
                      final st = (o['status'] ?? '').toString().trim().toLowerCase();
                      final bool ehFaturadaReal = st == 'faturada' || st == 'faturado';

                      final orcVinc = ServicoOrcamentosSalvos.encontrarPorOS(
                        _orcamentosLocais,
                        idOS: o['id'],
                        numeroOS: numOS,
                      );
                      final double valOrc = (orcVinc?['valor_total'] is num) ? (orcVinc!['valor_total'] as num).toDouble() : 0.0;
                      final String itensOrc = (orcVinc?['descricao_itens'] ?? '').toString().trim();
                      final sec = CicloOSHelper.parsearDescricao((o['descricao_problema'] ?? '').toString());
                      final descMontada = itensOrc.isNotEmpty
                          ? "[OS #$numOS] $itensOrc"
                          : "[OS #$numOS] ${sec.solicitacaoInicial}${sec.itensPecas.isNotEmpty ? ' | ${sec.itensPecas.join(' | ')}' : ''}${(o['observacao_tecnico'] != null && o['observacao_tecnico'].toString().isNotEmpty) ? ' | Laudo: ${o['observacao_tecnico']}' : ''}".trim();

                      todos.add({
                        'id': 'os_${o['id']}',
                        'id_os_origem': o['id'],
                        'numero_os': numOS,
                        'cliente': o['cliente'] ?? 'Cliente sem nome',
                        'telefone': o['telefone'] ?? '',
                        'endereco': o['endereco'] ?? '',
                        'descricao': descMontada,
                        'tecnico': o['tecnico_designado'] ?? 'Técnico',
                        'quantidade': 1,
                        'valor_unitario': valOrc,
                        'status': ehFaturadaReal ? 'Faturado' : 'Pendente',
                        'data': o['data_abertura'] ?? DateFormat('dd/MM/yyyy').format(DateTime.now()),
                      });
                    }

                    if (todos.isNotEmpty) _limparAntigos(todos);

                    double totalPendente = 0.0;
                    double totalAReceber = 0.0;
                    double totalFaturado = 0.0;
                    int qtdVencidasD1 = 0;
                    final List<Map<String, dynamic>> listaReceberGeral = [];

                    for (var s in todos) {
                      final num qtd = s['quantidade'] is num ? s['quantidade'] : 1;
                      final num val = s['valor_unitario'] is num ? s['valor_unitario'] : 0;
                      final t = (qtd * val).toDouble();
                      final st = (s['status'] ?? '').toString().trim();
                      if (st == 'Faturado' || st == 'Quitado' || st.startsWith('Faturado')) {
                        totalFaturado += t;
                      } else if (st.startsWith('A Receber')) {
                        listaReceberGeral.add(s);
                        final plano = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
                        totalAReceber += plano != null ? plano.saldoRestante : t;
                        if (plano != null) {
                          qtdVencidasD1 += plano.parcelas.where(CobrancaHelper.isVencidaD1).length;
                        }
                      } else {
                        totalPendente += t;
                      }
                    }

                    _verificarEAlertarVencidasD1(listaReceberGeral);

                    final listaFiltrada = todos.where((s) {
                      final st = (s['status'] ?? 'Pendente').toString().trim();
                      final bool isQuitado = st == 'Faturado' || st == 'Quitado' || st.startsWith('Faturado');
                      final bool isReceber = st.startsWith('A Receber');

                      if (_aba == 'Pendente') {
                        if (isQuitado || isReceber) return false;
                      } else if (_aba == 'Receber') {
                        if (!isReceber) return false;
                        if (_somenteVencidasD1) {
                          final plano = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
                          if (plano == null || !plano.parcelas.any(CobrancaHelper.isVencidaD1)) return false;
                        }
                      } else {
                        if (!isQuitado) return false;
                      }

                      if (_filtroPesquisa.isEmpty) return true;
                      final c = (s['cliente'] ?? '').toString().toLowerCase();
                      final d = (s['descricao'] ?? '').toString().toLowerCase();
                      final t = (s['tecnico'] ?? '').toString().toLowerCase();
                      return c.contains(_filtroPesquisa) || d.contains(_filtroPesquisa) || t.contains(_filtroPesquisa);
                    }).toList();

                    final bool selPendente = _aba == 'Pendente';
                    final bool selReceber = _aba == 'Receber';
                    final bool selFaturado = _aba == 'Faturado';

                    return Column(
                      children: [
                        if (qtdVencidasD1 > 0)
                          InkWell(
                            onTap: () => setState(() {
                              _aba = 'Receber';
                              _somenteVencidasD1 = true;
                            }),
                            child: Container(
                              width: double.infinity,
                              margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: Colors.redAccent.withOpacity(0.22),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.redAccent, width: 1.5),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.notifications_active, color: Colors.redAccent, size: 18),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      "⚠️ $qtdVencidasD1 PARCELA(S) VENCIDA(S) (D+1) — CONFERIR NO BANCO!",
                                      style: const TextStyle(color: Colors.redAccent, fontSize: 11, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  const Text('VER', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  onTap: () => setState(() => _aba = 'Pendente'),
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: selPendente ? const Color(0x3DFFC107) : const Color(0x14FFC107),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: selPendente ? Colors.amberAccent : Colors.amberAccent.withOpacity(0.3), width: selPendente ? 2 : 1),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text("A FATURAR", style: TextStyle(color: Colors.amberAccent, fontSize: 9, fontWeight: FontWeight.bold)),
                                        Text(moeda.format(totalPendente), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.amberAccent, fontSize: 12, fontWeight: FontWeight.bold)),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: InkWell(
                                  onTap: () => setState(() => _aba = 'Receber'),
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: selReceber ? Colors.orangeAccent.withOpacity(0.24) : Colors.orangeAccent.withOpacity(0.08),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: selReceber ? Colors.orangeAccent : Colors.orangeAccent.withOpacity(0.3), width: selReceber ? 2 : 1),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            const Text("A RECEBER", style: TextStyle(color: Colors.orangeAccent, fontSize: 9, fontWeight: FontWeight.bold)),
                                            if (qtdVencidasD1 > 0)
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                                decoration: BoxDecoration(color: Colors.redAccent, borderRadius: BorderRadius.circular(6)),
                                                child: Text('$qtdVencidasD1', style: const TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.bold)),
                                              ),
                                          ],
                                        ),
                                        Text(moeda.format(totalAReceber), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.orangeAccent, fontSize: 12, fontWeight: FontWeight.bold)),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: InkWell(
                                  onTap: () => setState(() => _aba = 'Faturado'),
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: selFaturado ? const Color(0x3D25D366) : const Color(0x1425D366),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: selFaturado ? corVerdeWhats : corVerdeWhats.withOpacity(0.3), width: selFaturado ? 2 : 1),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text("FATURADO", style: TextStyle(color: corVerdeWhats, fontSize: 9, fontWeight: FontWeight.bold)),
                                        Text(moeda.format(totalFaturado), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: corVerdeWhats, fontSize: 12, fontWeight: FontWeight.bold)),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                              IconButton(
                                tooltip: 'Relatórios PDF',
                                icon: _gerandoRelatorio
                                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: corCianoEletrico, strokeWidth: 2))
                                    : const Icon(Icons.print, color: corCianoEletrico, size: 22),
                                onPressed: _gerandoRelatorio ? null : () => _escolherEGerarRelatorio(todos),
                              ),
                            ],
                          ),
                        ),
                        if (selReceber && qtdVencidasD1 > 0)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                            child: Row(
                              children: [
                                FilterChip(
                                  label: Text('⚠️ Só Vencidas D+1 ($qtdVencidasD1)', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                  selected: _somenteVencidasD1,
                                  selectedColor: Colors.redAccent.withOpacity(0.35),
                                  onSelected: (v) => setState(() => _somenteVencidasD1 = v),
                                ),
                              ],
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                          child: TextField(
                            decoration: const InputDecoration(
                              hintText: 'Filtrar por cliente, técnico, NF ou O.S...',
                              prefixIcon: Icon(Icons.search, color: corCianoEletrico, size: 18),
                              isDense: true,
                            ),
                            onChanged: (v) => setState(() => _filtroPesquisa = v.toLowerCase()),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Expanded(
                          child: RefreshIndicator(
                            onRefresh: () async {
                              await CacheOffline.sincronizarFilaComNuvem();
                              await _carregarOfflineEOrcamentos();
                            },
                            child: ListView(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                              children: [
                                if (_aba == 'Pendente' && _offline.isNotEmpty) ...[
                                  ..._offline.map((s) => Card(
                                        child: ListTile(
                                          dense: true,
                                          title: Text(s['cliente'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                          subtitle: Text("${s['descricao']}\n🟡 Salvo no Celular (Offline)", style: const TextStyle(color: Colors.amberAccent, fontSize: 11)),
                                        ),
                                      )),
                                  const Divider(color: corCianoEletrico),
                                ],
                                if (listaFiltrada.isEmpty)
                                  const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Nenhum registro nesta aba no momento.', style: TextStyle(color: Colors.grey, fontSize: 13))))
                                else
                                  ...listaFiltrada.map((s) {
                                    final num qtd = s['quantidade'] is num ? s['quantidade'] : 1;
                                    final num unit = s['valor_unitario'] is num ? s['valor_unitario'] : 0;
                                    final num totalValor = qtd * unit;
                                    final bool semPreco = totalValor <= 0;
                                    final String stAtual = (s['status'] ?? 'Pendente').toString().trim();
                                    final bool fat = stAtual == 'Faturado' || stAtual == 'Quitado' || stAtual.startsWith('Faturado');
                                    final bool emReceber = stAtual.startsWith('A Receber');
                                    final String tecnico = s['tecnico']?.toString() ?? 'Escritório';
                                    final String numOS = _extrairNumeroOS(s);
                                    final descLimpa = CobrancaHelper.descricaoLimpa((s['descricao'] ?? '').toString());
                                    final plano = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
                                    final bool temVencidaD1 = plano != null && plano.parcelas.any(CobrancaHelper.isVencidaD1);

                                    Color corBadge = Colors.amberAccent;
                                    if (stAtual == 'Emitir Recibo') corBadge = corCianoEletrico;
                                    if (emReceber) corBadge = temVencidaD1 ? Colors.redAccent : Colors.orangeAccent;
                                    if (fat) corBadge = corVerdeWhats;

                                    return Card(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                        side: BorderSide(color: temVencidaD1 ? Colors.redAccent : Colors.white12, width: temVencidaD1 ? 1.5 : 1),
                                      ),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(10),
                                        onTap: () => _modalDetalhesServicoCompleto(s),
                                        child: Padding(
                                          padding: const EdgeInsets.all(10),
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                                                Expanded(
                                                  child: Row(
                                                    children: [
                                                      if (numOS.isNotEmpty)
                                                        Container(
                                                          margin: const EdgeInsets.only(right: 6),
                                                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                                          decoration: BoxDecoration(color: Colors.orangeAccent.withOpacity(0.2), borderRadius: BorderRadius.circular(4)),
                                                          child: Text("#$numOS", style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.orangeAccent, fontSize: 11)),
                                                        ),
                                                      Expanded(
                                                        child: Text(s['cliente'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, color: corTextoClaro, fontSize: 14.5)),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                Column(
                                                  crossAxisAlignment: CrossAxisAlignment.end,
                                                  children: [
                                                    Text(
                                                      semPreco ? 'Aguardando Valor' : moeda.format(emReceber && plano != null ? plano.saldoRestante : totalValor),
                                                      style: TextStyle(fontWeight: FontWeight.bold, color: semPreco ? Colors.amberAccent : (fat ? corVerdeWhats : (emReceber ? Colors.orangeAccent : corCianoEletrico)), fontSize: 14),
                                                    ),
                                                    Container(
                                                      margin: const EdgeInsets.only(top: 2),
                                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                                      decoration: BoxDecoration(
                                                        color: corBadge.withOpacity(0.18),
                                                        borderRadius: BorderRadius.circular(4),
                                                        border: Border.all(color: corBadge.withOpacity(0.5)),
                                                      ),
                                                      child: Text(
                                                        temVencidaD1 ? '⚠️ VENCIDA D+1' : stAtual.toUpperCase(),
                                                        style: TextStyle(color: corBadge, fontSize: 9, fontWeight: FontWeight.bold),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ]),
                                              if (plano != null && (plano.numeroNota.isNotEmpty || plano.cpfCnpj.isNotEmpty))
                                                Padding(
                                                  padding: const EdgeInsets.only(top: 3),
                                                  child: Text(
                                                    "${plano.tipoDoc}${plano.numeroNota.isNotEmpty ? ' Nº ${plano.numeroNota}' : ''} • ${plano.formaPagamento}${plano.cpfCnpj.isNotEmpty ? ' • Doc: ${plano.cpfCnpj}' : ''}",
                                                    style: const TextStyle(fontSize: 11, color: Colors.amberAccent, fontWeight: FontWeight.bold),
                                                  ),
                                                ),
                                              if (s['endereco'] != null && s['endereco'].toString().isNotEmpty)
                                                Padding(padding: const EdgeInsets.only(top: 2), child: Text("📍 ${s['endereco']}", style: const TextStyle(fontSize: 11, color: corCianoSuave))),
                                              const SizedBox(height: 4),
                                              Row(children: [
                                                const Icon(Icons.person_pin, size: 13, color: corCianoSuave),
                                                const SizedBox(width: 4),
                                                Text("Técnico: $tecnico", style: const TextStyle(color: corCianoSuave, fontSize: 11, fontWeight: FontWeight.bold)),
                                                const Spacer(),
                                                Text("Data: ${s['data'] ?? ''}", style: const TextStyle(fontSize: 10, color: Colors.grey)),
                                              ]),
                                              const SizedBox(height: 6),
                                              Container(
                                                width: double.infinity,
                                                padding: const EdgeInsets.all(8),
                                                decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(6)),
                                                child: Text(
                                                  descLimpa.replaceAll(' | ', '\n• '),
                                                  style: const TextStyle(fontSize: 12, color: corTextoClaro),
                                                ),
                                              ),
                                              if (emReceber && plano != null && plano.parcelas.isNotEmpty) ...[
                                                const SizedBox(height: 8),
                                                Text("Parcelas (${plano.pagasCount}/${plano.totalParcelas} pagas):", style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                                                const SizedBox(height: 4),
                                                ...plano.parcelas.asMap().entries.map((entry) {
                                                  final idxP = entry.key;
                                                  final p = entry.value;
                                                  final vencD1 = CobrancaHelper.isVencidaD1(p);
                                                  return Container(
                                                    margin: const EdgeInsets.only(bottom: 4),
                                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                                    decoration: BoxDecoration(
                                                      color: p.paga ? corVerdeWhats.withOpacity(0.1) : (vencD1 ? Colors.redAccent.withOpacity(0.15) : const Color(0xFF142030)),
                                                      borderRadius: BorderRadius.circular(6),
                                                      border: Border.all(color: p.paga ? corVerdeWhats.withOpacity(0.4) : (vencD1 ? Colors.redAccent : Colors.white12)),
                                                    ),
                                                    child: Row(
                                                      children: [
                                                        Expanded(
                                                          child: Column(
                                                            crossAxisAlignment: CrossAxisAlignment.start,
                                                            children: [
                                                              Text(
                                                                "Parc. ${p.numero}/${plano.totalParcelas} • ${moeda.format(p.valor)}",
                                                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: p.paga ? corVerdeWhats : (vencD1 ? Colors.redAccent : corTextoClaro)),
                                                              ),
                                                              Text(
                                                                p.paga
                                                                    ? "✅ Baixada em ${p.dataBaixa}${p.obsBaixa.isNotEmpty ? ' (${p.obsBaixa})' : ''}"
                                                                    : (vencD1 ? "🚨 Venceu ${p.vencimento} (D+${CobrancaHelper.diasAtraso(p)})" : "Vence em ${p.vencimento}"),
                                                                style: TextStyle(fontSize: 10.5, color: p.paga ? corVerdeWhats : (vencD1 ? Colors.redAccent : Colors.grey)),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                        if (!p.paga) ...[
                                                          IconButton(
                                                            visualDensity: VisualDensity.compact,
                                                            tooltip: 'Cobrar no WhatsApp',
                                                            icon: const Icon(Icons.chat, color: corVerdeWhats, size: 17),
                                                            onPressed: () => _abrirWhatsAppCobranca(
                                                              telefone: (s['telefone'] ?? '').toString(),
                                                              cliente: (s['cliente'] ?? '').toString(),
                                                              numeroNota: plano.numeroNota,
                                                              tipoDoc: plano.tipoDoc,
                                                              parcela: p,
                                                              totalParcelas: plano.totalParcelas,
                                                            ),
                                                          ),
                                                          ElevatedButton(
                                                            style: ElevatedButton.styleFrom(
                                                              backgroundColor: vencD1 ? Colors.redAccent : corVerdeWhats,
                                                              foregroundColor: Colors.white,
                                                              visualDensity: VisualDensity.compact,
                                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                                            ),
                                                            onPressed: () => _modalBaixarParcela(s, plano, idxP),
                                                            child: const Text('Baixar', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                                          ),
                                                        ] else
                                                          TextButton(
                                                            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                                                            onPressed: () => _estornarParcela(s, plano, idxP),
                                                            child: const Text('Estornar', style: TextStyle(fontSize: 10, color: Colors.amberAccent)),
                                                          ),
                                                      ],
                                                    ),
                                                  );
                                                }),
                                              ],
                                              const Divider(height: 12),
                                              SingleChildScrollView(
                                                scrollDirection: Axis.horizontal,
                                                child: Row(
                                                  children: [
                                                    if (!fat && !emReceber) ...[
                                                      OutlinedButton.icon(
                                                        style: OutlinedButton.styleFrom(
                                                          side: const BorderSide(color: Colors.amberAccent, width: 1),
                                                          foregroundColor: Colors.amberAccent,
                                                          visualDensity: VisualDensity.compact,
                                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                        ),
                                                        icon: const Icon(Icons.attach_money, size: 15),
                                                        label: const Text('Editar / Precificar', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                                        onPressed: () => _modalGerenciarItensDoServico(s),
                                                      ),
                                                      const SizedBox(width: 4),
                                                      OutlinedButton.icon(
                                                        style: OutlinedButton.styleFrom(
                                                          side: const BorderSide(color: Colors.orangeAccent, width: 1),
                                                          foregroundColor: Colors.orangeAccent,
                                                          visualDensity: VisualDensity.compact,
                                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                        ),
                                                        icon: const Icon(Icons.alt_route_rounded, size: 13),
                                                        label: const Text('Enviar para Gerir Ciclo de O.S.', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                                        onPressed: () => _modalEnviarParaGerirCiclo(s),
                                                      ),
                                                      const SizedBox(width: 4),
                                                    ],
                                                    OutlinedButton.icon(
                                                      style: OutlinedButton.styleFrom(
                                                        side: BorderSide(color: corCianoEletrico.withOpacity(0.6), width: 1),
                                                        foregroundColor: corCianoEletrico,
                                                        visualDensity: VisualDensity.compact,
                                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                      ),
                                                      icon: const Icon(Icons.receipt_long, size: 14),
                                                      label: const Text('Recibo PDF', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                                      onPressed: () => _gerarDocDiretoDoServico(s, 'RECIBO'),
                                                    ),
                                                    const SizedBox(width: 4),
                                                    if (!emReceber)
                                                      OutlinedButton.icon(
                                                        style: OutlinedButton.styleFrom(
                                                          side: BorderSide(color: fat ? Colors.amberAccent : corVerdeWhats, width: 1),
                                                          foregroundColor: fat ? Colors.amberAccent : corVerdeWhats,
                                                          visualDensity: VisualDensity.compact,
                                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                        ),
                                                        icon: Icon(fat ? Icons.undo : Icons.check_circle, size: 13),
                                                        label: Text(fat ? 'Reverter' : 'Faturar', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 10)),
                                                        onPressed: () => _alternarStatusFaturado(s),
                                                      ),
                                                    const SizedBox(width: 6),
                                                    Container(
                                                      height: 26,
                                                      width: 26,
                                                      decoration: BoxDecoration(
                                                        borderRadius: BorderRadius.circular(6),
                                                        border: Border.all(color: Colors.redAccent.withOpacity(0.5), width: 1),
                                                      ),
                                                      child: IconButton(
                                                        padding: EdgeInsets.zero,
                                                        icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 15),
                                                        tooltip: 'Excluir',
                                                        onPressed: () => _confirmarExclusaoServico(s['id'], s),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  }),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}  void _modalGerenciarItensDoServico(Map<String, dynamic> servico) {
    final descBruta = servico['descricao']?.toString() ?? '';
    final planoExistente = CobrancaHelper.extrairPlano(descBruta);
    final num valorTotalOriginal = servico['valor_unitario'] is num ? servico['valor_unitario'] : 0;
    final List<ItemServico> itens = _converterDescricaoEmItens(descBruta, valorTotalOriginal);
    String situacaoFaturamento = (servico['status'] ?? 'Emitir NF').toString().trim();
    if (situacaoFaturamento != 'Emitir NF' &&
        situacaoFaturamento != 'Emitir Recibo' &&
        situacaoFaturamento != 'Aguardando Parcela' &&
        !situacaoFaturamento.startsWith('Faturado')) {
      situacaoFaturamento = 'Emitir NF';
    }
    bool salvando = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) {
          final double totalAtualizado = itens.fold(0.0, (acc, it) => acc + it.subtotal);

          return Dialog.fullscreen(
            child: Scaffold(
              backgroundColor: corFundoApp,
              appBar: AppBar(
                backgroundColor: corCardFundo,
                elevation: 2,
                leading: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white70),
                  tooltip: 'Cancelar e Voltar',
                  onPressed: () => Navigator.pop(ctx),
                ),
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Editar Faturamento', style: TextStyle(color: corCianoEletrico, fontSize: 16, fontWeight: FontWeight.bold)),
                    Text('Cliente: ${servico['cliente'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.grey, fontSize: 11)),
                  ],
                ),
                actions: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: corVerdeWhats,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: salvando
                          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : const Icon(Icons.check_rounded, size: 18),
                      label: const Text('Salvar', style: TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: salvando
                          ? null
                          : () async {
                              setM(() => salvando = true);
                              var novaDescricao = _formatarItensEmDescricao(itens);
                              if (planoExistente != null) {
                                novaDescricao = CobrancaHelper.injetarPlano(novaDescricao, planoExistente);
                              }
                              final bool ehFaturado = situacaoFaturamento.startsWith('Faturado');
                              try {
                                await _salvarOuAtualizarServicoDeOS(
                                  servico: servico,
                                  novaDescricao: novaDescricao,
                                  totalAtualizado: totalAtualizado,
                                  novoStatusServico: situacaoFaturamento,
                                  novoStatusOS: ehFaturado ? CicloOSStatus.faturada : CicloOSStatus.aguardandoFaturamento,
                                );

                                if (ctx.mounted) Navigator.pop(ctx);
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(backgroundColor: Colors.green, content: Text('✅ Faturamento salvo com sucesso!')),
                                  );
                                }
                              } catch (e) {
                                if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao salvar: $e')));
                              } finally {
                                if (ctx.mounted) setM(() => salvando = false);
                              }
                            },
                    ),
                  ),
                ],
              ),
              body: SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: corCardFundo,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: corCianoEletrico.withOpacity(0.5)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('SITUAÇÃO / AÇÃO DO FATURAMENTO:', style: TextStyle(color: corCianoEletrico, fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 0.8)),
                            const SizedBox(height: 10),
                            DropdownButtonFormField<String>(
                              value: situacaoFaturamento,
                              dropdownColor: const Color(0xFF142030),
                              decoration: const InputDecoration(
                                labelText: 'Selecione a ação desejada',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: const [
                                DropdownMenuItem(value: 'Emitir NF', child: Text('📄 Emitir NF (Nota Fiscal)', style: TextStyle(color: Colors.amberAccent, fontSize: 13, fontWeight: FontWeight.bold))),
                                DropdownMenuItem(value: 'Emitir Recibo', child: Text('🧾 Emitir Recibo de Pagamento', style: TextStyle(color: corCianoEletrico, fontSize: 13, fontWeight: FontWeight.bold))),
                                DropdownMenuItem(value: 'Aguardando Parcela', child: Text('⏳ Aguardando Parcela / Pagamento', style: TextStyle(color: Colors.orangeAccent, fontSize: 13, fontWeight: FontWeight.bold))),
                                DropdownMenuItem(value: 'Faturado', child: Text('✅ Quitado / Faturado', style: TextStyle(color: corVerdeWhats, fontSize: 13, fontWeight: FontWeight.bold))),
                              ],
                              onChanged: (v) => setM(() => situacaoFaturamento = v ?? 'Emitir NF'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Peças e Serviços Executados:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: corTextoClaro)),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: corCianoEletrico,
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                            icon: const Icon(Icons.add, size: 16),
                            label: const Text('Adicionar Item', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                            onPressed: () => _modalItemDialog(parentCtx: ctx, onSalvar: (novo) => setM(() => itens.add(novo))),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (itens.isEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(color: corCardFundo, borderRadius: BorderRadius.circular(10)),
                          child: const Center(
                            child: Text('Nenhuma peça ou serviço listado.\nToque em "+ Adicionar Item" acima.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 13)),
                          ),
                        )
                      else
                        ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: itens.length,
                          itemBuilder: (_, idx) {
                            final it = itens[idx];
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              color: corCardFundo,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Colors.white12)),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(it.descricao, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: corTextoClaro)),
                                          const SizedBox(height: 4),
                                          Text(
                                            "${it.quantidade % 1 == 0 ? it.quantidade.toInt() : it.quantidade} un x R\$ ${it.valorUnitario.toStringAsFixed(2)} = R\$ ${it.subtotal.toStringAsFixed(2)}",
                                            style: const TextStyle(color: corCianoSuave, fontSize: 12),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.edit, color: corCianoSuave, size: 20),
                                      tooltip: 'Editar Item',
                                      onPressed: () => _modalItemDialog(parentCtx: ctx, itemEdit: it, onSalvar: (ed) => setM(() => itens[idx] = ed)),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                                      tooltip: 'Remover',
                                      onPressed: () => setM(() => itens.removeAt(idx)),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      const SizedBox(height: 20),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF142030),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: corCianoEletrico.withOpacity(0.6), width: 1.5),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('VALOR TOTAL DO FATURAMENTO:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: Colors.white)),
                            Text('R\$ ${totalAtualizado.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: corCianoEletrico)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 30),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
  Future<void> _modalFaturarComCobranca(Map<String, dynamic> servico) async {
    final num qtdChk = servico['quantidade'] is num ? servico['quantidade'] : 1;
    final num valChk = servico['valor_unitario'] is num ? servico['valor_unitario'] : 0;
    final double totalOriginal = (qtdChk * valChk).toDouble();

    if (totalOriginal <= 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.redAccent,
            content: Text('⚠️ O.S. sem valor (R\$ 0,00) não pode ser faturada! Edite e adicione os valores primeiro.'),
            duration: Duration(seconds: 3),
          ),
        );
      }
      return;
    }

    String cpfInicial = (servico['cpf_cnpj'] ?? '').toString().trim();
    if (cpfInicial.isEmpty) {
      try {
        final cliNome = (servico['cliente'] ?? '').toString().trim();
        if (cliNome.isNotEmpty) {
          final locais = await CacheOffline.carregarClientesLocal();
          final localHit = locais.where((c) => c.nome.trim().toLowerCase() == cliNome.toLowerCase()).firstOrNull;
          if (localHit != null && localHit.documento.trim().isNotEmpty) {
            cpfInicial = localHit.documento.trim();
          } else {
            final res = await supabase.from('clientes').select('cpf_cnpj').ilike('nome', cliNome).maybeSingle();
            if (res != null) cpfInicial = (res['cpf_cnpj'] ?? '').toString().trim();
          }
        }
      } catch (_) {}
    }

    if (!mounted) return;

    final fmtData = DateFormat('dd/MM/yyyy');
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final agora = DateTime.now();
    final hoje = DateTime(agora.year, agora.month, agora.day);

    String tipoDoc = 'Nota Fiscal';
    String formaPagamento = 'À Vista';
    bool recebidoNaHora = false;
    DateTime vencAVista = hoje.add(const Duration(days: 7));
    DateTime primeiroVencBoleto = hoje.add(const Duration(days: 30));

    final notaCtrl = TextEditingController();
    final cpfCtrl = TextEditingController(text: cpfInicial);
    final foneCtrl = TextEditingController(text: (servico['telefone'] ?? '').toString());
    final valorTotalCtrl = TextEditingController(text: totalOriginal.toStringAsFixed(2));
    final entradaCtrl = TextEditingController(text: '0.00');
    final qtdParcelasCtrl = TextEditingController(text: '2');
    final intervaloDiasCtrl = TextEditingController(text: '30');
    bool salvando = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) {
          final double vTotal = double.tryParse(valorTotalCtrl.text.replaceAll(',', '.')) ?? totalOriginal;
          final double vEntrada = double.tryParse(entradaCtrl.text.replaceAll(',', '.')) ?? 0.0;
          final double vAParcelar = (vTotal - vEntrada) > 0 ? (vTotal - vEntrada) : 0.0;
          final int qtdP = int.tryParse(qtdParcelasCtrl.text.trim()) ?? 2;
          final int intervaloP = int.tryParse(intervaloDiasCtrl.text.trim()) ?? 30;
          final bool intervaloValido = intervaloP >= 1 && intervaloP <= 30;

          final List<ParcelaCobranca> previewParcelas = (formaPagamento == 'Boleto Parcelado' && vAParcelar > 0 && qtdP >= 1 && intervaloValido)
              ? CobrancaHelper.gerarParcelas(
                  valorAParcelar: vAParcelar,
                  qtdParcelas: qtdP,
                  primeiroVencimento: primeiroVencBoleto,
                  intervaloDias: intervaloP,
                )
              : [];

          return AlertDialog(
            backgroundColor: corCardFundo,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corVerdeWhats, width: 1.5)),
            title: const Row(
              children: [
                Icon(Icons.receipt_long_rounded, color: corVerdeWhats, size: 22),
                SizedBox(width: 8),
                Expanded(child: Text('Emitir Faturamento & Cobrança', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold))),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text("Cliente: ${servico['cliente'] ?? ''}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: corCianoSuave)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: cpfCtrl, decoration: const InputDecoration(labelText: 'CPF / CNPJ', isDense: true))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: foneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Telefone / WhatsApp', isDense: true))),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text('1. DOCUMENTO E NÚMERO:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('📄 Nota Fiscal', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: tipoDoc == 'Nota Fiscal',
                          selectedColor: Colors.amberAccent,
                          onSelected: (_) => setM(() => tipoDoc = 'Nota Fiscal'),
                        ),
                        ChoiceChip(
                          label: const Text('🧾 Recibo', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: tipoDoc == 'Recibo',
                          selectedColor: corCianoEletrico,
                          onSelected: (_) => setM(() => tipoDoc = 'Recibo'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: notaCtrl,
                      decoration: InputDecoration(
                        labelText: tipoDoc == 'Nota Fiscal' ? 'Nº da Nota Fiscal *' : 'Nº do Recibo (opcional)',
                        hintText: 'Ex: 001452',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text('2. FORMA DE PAGAMENTO:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('💵 À Vista (até 7d)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: formaPagamento == 'À Vista',
                          selectedColor: corVerdeWhats,
                          onSelected: (_) => setM(() => formaPagamento = 'À Vista'),
                        ),
                        ChoiceChip(
                          label: const Text('🏦 Boleto Parcelado', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: formaPagamento == 'Boleto Parcelado',
                          selectedColor: Colors.orangeAccent,
                          onSelected: (_) => setM(() => formaPagamento = 'Boleto Parcelado'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (formaPagamento == 'À Vista') ...[
                      Wrap(
                        spacing: 6,
                        children: [
                          ChoiceChip(
                            label: const Text('✅ Recebido Hoje (Quitar)', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                            selected: recebidoNaHora,
                            selectedColor: corVerdeWhats,
                            onSelected: (_) => setM(() => recebidoNaHora = true),
                          ),
                          ChoiceChip(
                            label: const Text('📆 Prazo À Vista (1 a 7 dias)', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                            selected: !recebidoNaHora,
                            selectedColor: Colors.amberAccent,
                            onSelected: (_) => setM(() => recebidoNaHora = false),
                          ),
                        ],
                      ),
                      if (!recebidoNaHora) ...[
                        const SizedBox(height: 8),
                        const Text('Vencimento À Vista (máximo 7 dias):', style: TextStyle(fontSize: 11, color: Colors.amberAccent, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          children: [1, 3, 5, 7].map((d) {
                            final dt = hoje.add(Duration(days: d));
                            final sel = vencAVista.difference(hoje).inDays == d;
                            return ChoiceChip(
                              label: Text('+$d d', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                              selected: sel,
                              selectedColor: corCianoEletrico,
                              onSelected: (_) => setM(() => vencAVista = dt),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 6),
                        InkWell(
                          onTap: () async {
                            final esc = await showDatePicker(
                              context: context,
                              initialDate: vencAVista,
                              firstDate: hoje,
                              lastDate: hoje.add(const Duration(days: 7)),
                              builder: (c, w) => Theme(data: ThemeData.dark().copyWith(colorScheme: const ColorScheme.dark(primary: corCianoEletrico, onPrimary: Colors.black, surface: corCardFundo)), child: w!),
                            );
                            if (esc != null) setM(() => vencAVista = esc);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(color: const Color(0xFF142030), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.amberAccent.withOpacity(0.5))),
                            child: Row(
                              children: [
                                const Icon(Icons.calendar_month, color: Colors.amberAccent, size: 16),
                                const SizedBox(width: 8),
                                Expanded(child: Text("Vence em: ${fmtData.format(vencAVista)}", style: const TextStyle(color: Colors.amberAccent, fontSize: 12, fontWeight: FontWeight.bold))),
                                const Text('Alterar (máx 7d)', style: TextStyle(color: corCianoSuave, fontSize: 10)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ] else ...[
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: valorTotalCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(labelText: 'Valor Total (R\$)', isDense: true),
                              onChanged: (_) => setM(() {}),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: entradaCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(labelText: 'Entrada Hoje (R\$)', isDense: true),
                              onChanged: (_) => setM(() {}),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: qtdParcelasCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(labelText: 'Qtd. Parcelas *', isDense: true),
                              onChanged: (_) => setM(() {}),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: intervaloDiasCtrl,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: 'Dias entre parcelas (máx 30)',
                                isDense: true,
                                errorText: !intervaloValido ? 'Máx 30 dias!' : null,
                              ),
                              onChanged: (_) => setM(() {}),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 5,
                        children: [7, 15, 21, 28, 30].map((d) => ChoiceChip(
                          label: Text('${d}d', style: const TextStyle(fontSize: 10)),
                          selected: intervaloP == d,
                          selectedColor: Colors.orangeAccent,
                          onSelected: (_) => setM(() => intervaloDiasCtrl.text = d.toString()),
                        )).toList(),
                      ),
                      const SizedBox(height: 8),
                      InkWell(
                        onTap: () async {
                          final esc = await showDatePicker(
                            context: context,
                            initialDate: primeiroVencBoleto,
                            firstDate: hoje,
                            lastDate: DateTime(2035),
                            builder: (c, w) => Theme(data: ThemeData.dark().copyWith(colorScheme: const ColorScheme.dark(primary: corCianoEletrico, onPrimary: Colors.black, surface: corCardFundo)), child: w!),
                          );
                          if (esc != null) setM(() => primeiroVencBoleto = esc);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(color: const Color(0xFF142030), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.orangeAccent.withOpacity(0.5))),
                          child: Row(
                            children: [
                              const Icon(Icons.event, color: Colors.orangeAccent, size: 16),
                              const SizedBox(width: 8),
                              Expanded(child: Text("1º Vencimento: ${fmtData.format(primeiroVencBoleto)}", style: const TextStyle(color: Colors.orangeAccent, fontSize: 12, fontWeight: FontWeight.bold))),
                              const Text('Alterar', style: TextStyle(color: corCianoSuave, fontSize: 10)),
                            ],
                          ),
                        ),
                      ),
                      if (previewParcelas.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        const Text('Prévia dos Boletos:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                        const SizedBox(height: 4),
                        Container(
                          constraints: const BoxConstraints(maxHeight: 130),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(color: const Color(0xFF142030), borderRadius: BorderRadius.circular(8)),
                          child: ListView.builder(
                            shrinkWrap: true,
                            itemCount: previewParcelas.length,
                            itemBuilder: (_, idx) {
                              final p = previewParcelas[idx];
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text("Parcela ${p.numero}/${previewParcelas.length} • ${p.vencimento}", style: const TextStyle(fontSize: 11, color: corTextoClaro)),
                                    Text(moeda.format(p.valor), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.amberAccent)),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white),
                icon: salvando
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : const Icon(Icons.check_circle, size: 16),
                label: const Text('Confirmar Emissão', style: TextStyle(fontWeight: FontWeight.bold)),
                onPressed: salvando
                    ? null
                    : () async {
                        final numNota = notaCtrl.text.trim();
                        if (tipoDoc == 'Nota Fiscal' && numNota.isEmpty) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Informe o Nº da Nota Fiscal!')),
                          );
                          return;
                        }
                        if (formaPagamento == 'Boleto Parcelado') {
                          if (!intervaloValido || qtdP < 1 || vAParcelar <= 0) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(backgroundColor: Colors.redAccent, content: Text('⚠️ Confira valor, quantidade de parcelas e intervalo (máx 30 dias)!')),
                            );
                            return;
                          }
                        }

                        setM(() => salvando = true);
                        try {
                          late PlanoCobranca plano;
                          late String novoStatusSrv;

                          if (formaPagamento == 'À Vista') {
                            if (recebidoNaHora) {
                              plano = PlanoCobranca(
                                tipoDoc: tipoDoc,
                                numeroNota: numNota,
                                formaPagamento: 'À Vista',
                                valorTotal: vTotal,
                                valorEntrada: vTotal,
                                cpfCnpj: cpfCtrl.text.trim(),
                                parcelas: [
                                  ParcelaCobranca(
                                    numero: 1,
                                    valor: vTotal,
                                    vencimento: fmtData.format(hoje),
                                    paga: true,
                                    dataBaixa: fmtData.format(hoje),
                                    obsBaixa: 'Recebido na emissão',
                                  ),
                                ],
                              );
                              novoStatusSrv = tipoDoc == 'Nota Fiscal' ? 'Faturado (NF)' : 'Faturado (Recibo)';
                            } else {
                              plano = PlanoCobranca(
                                tipoDoc: tipoDoc,
                                numeroNota: numNota,
                                formaPagamento: 'À Vista',
                                valorTotal: vTotal,
                                valorEntrada: 0.0,
                                cpfCnpj: cpfCtrl.text.trim(),
                                parcelas: [
                                  ParcelaCobranca(
                                    numero: 1,
                                    valor: vTotal,
                                    vencimento: fmtData.format(vencAVista),
                                  ),
                                ],
                              );
                              novoStatusSrv = 'A Receber (À Vista)';
                            }
                          } else {
                            plano = PlanoCobranca(
                              tipoDoc: tipoDoc,
                              numeroNota: numNota,
                              formaPagamento: 'Boleto Parcelado',
                              valorTotal: vTotal,
                              valorEntrada: vEntrada,
                              cpfCnpj: cpfCtrl.text.trim(),
                              parcelas: previewParcelas,
                            );
                            novoStatusSrv = 'A Receber (0/${previewParcelas.length})';
                          }

                          final novaDesc = CobrancaHelper.injetarPlano((servico['descricao'] ?? '').toString(), plano);

                          await _salvarOuAtualizarServicoDeOS(
                            servico: servico,
                            novaDescricao: novaDesc,
                            totalAtualizado: vTotal,
                            novoStatusServico: novoStatusSrv,
                            novoStatusOS: CicloOSStatus.faturada,
                            telefoneNovo: foneCtrl.text.trim(),
                          );

                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                backgroundColor: corVerdeWhats,
                                content: Text(
                                  novoStatusSrv.startsWith('Faturado')
                                      ? '✅ Quitado e movido para Faturados!'
                                      : '📆 Emitido! Parcela(s) em Contas a Receber com alerta D+1 ativo.',
                                ),
                              ),
                            );
                            if (tipoDoc == 'Recibo' && novoStatusSrv.startsWith('Faturado')) {
                              _gerarDocDiretoDoServico({...servico, 'descricao': novaDesc, 'valor_unitario': vTotal}, 'RECIBO');
                            }
                          }
                        } catch (e) {
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao emitir: $e')));
                        } finally {
                          if (ctx.mounted) setM(() => salvando = false);
                        }
                      },
              ),
            ],
          );
        },
      ),
    );
  }
  Future<void> _modalFaturarComCobranca(Map<String, dynamic> servico) async {
    final num qtdChk = servico['quantidade'] is num ? servico['quantidade'] : 1;
    final num valChk = servico['valor_unitario'] is num ? servico['valor_unitario'] : 0;
    final double totalOriginal = (qtdChk * valChk).toDouble();

    if (totalOriginal <= 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.redAccent,
            content: Text('⚠️ O.S. sem valor (R\$ 0,00) não pode ser faturada! Edite e adicione os valores primeiro.'),
            duration: Duration(seconds: 3),
          ),
        );
      }
      return;
    }

    String cpfInicial = (servico['cpf_cnpj'] ?? '').toString().trim();
    if (cpfInicial.isEmpty) {
      try {
        final cliNome = (servico['cliente'] ?? '').toString().trim();
        if (cliNome.isNotEmpty) {
          final locais = await CacheOffline.carregarClientesLocal();
          final localHit = locais.where((c) => c.nome.trim().toLowerCase() == cliNome.toLowerCase()).firstOrNull;
          if (localHit != null && localHit.documento.trim().isNotEmpty) {
            cpfInicial = localHit.documento.trim();
          } else {
            final res = await supabase.from('clientes').select('cpf_cnpj').ilike('nome', cliNome).maybeSingle();
            if (res != null) cpfInicial = (res['cpf_cnpj'] ?? '').toString().trim();
          }
        }
      } catch (_) {}
    }

    if (!mounted) return;

    final fmtData = DateFormat('dd/MM/yyyy');
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final agora = DateTime.now();
    final hoje = DateTime(agora.year, agora.month, agora.day);

    String tipoDoc = 'Nota Fiscal';
    String formaPagamento = 'À Vista';
    bool recebidoNaHora = false;
    DateTime vencAVista = hoje.add(const Duration(days: 7));
    DateTime primeiroVencBoleto = hoje.add(const Duration(days: 30));

    final notaCtrl = TextEditingController();
    final cpfCtrl = TextEditingController(text: cpfInicial);
    final foneCtrl = TextEditingController(text: (servico['telefone'] ?? '').toString());
    final valorTotalCtrl = TextEditingController(text: totalOriginal.toStringAsFixed(2));
    final entradaCtrl = TextEditingController(text: '0.00');
    final qtdParcelasCtrl = TextEditingController(text: '2');
    final intervaloDiasCtrl = TextEditingController(text: '30');
    bool salvando = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) {
          final double vTotal = double.tryParse(valorTotalCtrl.text.replaceAll(',', '.')) ?? totalOriginal;
          final double vEntrada = double.tryParse(entradaCtrl.text.replaceAll(',', '.')) ?? 0.0;
          final double vAParcelar = (vTotal - vEntrada) > 0 ? (vTotal - vEntrada) : 0.0;
          final int qtdP = int.tryParse(qtdParcelasCtrl.text.trim()) ?? 2;
          final int intervaloP = int.tryParse(intervaloDiasCtrl.text.trim()) ?? 30;
          final bool intervaloValido = intervaloP >= 1 && intervaloP <= 30;

          final List<ParcelaCobranca> previewParcelas = (formaPagamento == 'Boleto Parcelado' && vAParcelar > 0 && qtdP >= 1 && intervaloValido)
              ? CobrancaHelper.gerarParcelas(
                  valorAParcelar: vAParcelar,
                  qtdParcelas: qtdP,
                  primeiroVencimento: primeiroVencBoleto,
                  intervaloDias: intervaloP,
                )
              : [];

          return AlertDialog(
            backgroundColor: corCardFundo,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corVerdeWhats, width: 1.5)),
            title: const Row(
              children: [
                Icon(Icons.receipt_long_rounded, color: corVerdeWhats, size: 22),
                SizedBox(width: 8),
                Expanded(child: Text('Emitir Faturamento & Cobrança', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold))),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text("Cliente: ${servico['cliente'] ?? ''}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: corCianoSuave)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: cpfCtrl, decoration: const InputDecoration(labelText: 'CPF / CNPJ', isDense: true))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: foneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Telefone / WhatsApp', isDense: true))),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text('1. DOCUMENTO E NÚMERO:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('📄 Nota Fiscal', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: tipoDoc == 'Nota Fiscal',
                          selectedColor: Colors.amberAccent,
                          onSelected: (_) => setM(() => tipoDoc = 'Nota Fiscal'),
                        ),
                        ChoiceChip(
                          label: const Text('🧾 Recibo', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: tipoDoc == 'Recibo',
                          selectedColor: corCianoEletrico,
                          onSelected: (_) => setM(() => tipoDoc = 'Recibo'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: notaCtrl,
                      decoration: InputDecoration(
                        labelText: tipoDoc == 'Nota Fiscal' ? 'Nº da Nota Fiscal *' : 'Nº do Recibo (opcional)',
                        hintText: 'Ex: 001452',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text('2. FORMA DE PAGAMENTO:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('💵 À Vista (até 7d)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: formaPagamento == 'À Vista',
                          selectedColor: corVerdeWhats,
                          onSelected: (_) => setM(() => formaPagamento = 'À Vista'),
                        ),
                        ChoiceChip(
                          label: const Text('🏦 Boleto Parcelado', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: formaPagamento == 'Boleto Parcelado',
                          selectedColor: Colors.orangeAccent,
                          onSelected: (_) => setM(() => formaPagamento = 'Boleto Parcelado'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (formaPagamento == 'À Vista') ...[
                      Wrap(
                        spacing: 6,
                        children: [
                          ChoiceChip(
                            label: const Text('✅ Recebido Hoje (Quitar)', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                            selected: recebidoNaHora,
                            selectedColor: corVerdeWhats,
                            onSelected: (_) => setM(() => recebidoNaHora = true),
                          ),
                          ChoiceChip(
                            label: const Text('📆 Prazo À Vista (1 a 7 dias)', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                            selected: !recebidoNaHora,
                            selectedColor: Colors.amberAccent,
                            onSelected: (_) => setM(() => recebidoNaHora = false),
                          ),
                        ],
                      ),
                      if (!recebidoNaHora) ...[
                        const SizedBox(height: 8),
                        const Text('Vencimento À Vista (máximo 7 dias):', style: TextStyle(fontSize: 11, color: Colors.amberAccent, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          children: [1, 3, 5, 7].map((d) {
                            final dt = hoje.add(Duration(days: d));
                            final sel = vencAVista.difference(hoje).inDays == d;
                            return ChoiceChip(
                              label: Text('+$d d', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                              selected: sel,
                              selectedColor: corCianoEletrico,
                              onSelected: (_) => setM(() => vencAVista = dt),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 6),
                        InkWell(
                          onTap: () async {
                            final esc = await showDatePicker(
                              context: context,
                              initialDate: vencAVista,
                              firstDate: hoje,
                              lastDate: hoje.add(const Duration(days: 7)),
                              builder: (c, w) => Theme(data: ThemeData.dark().copyWith(colorScheme: const ColorScheme.dark(primary: corCianoEletrico, onPrimary: Colors.black, surface: corCardFundo)), child: w!),
                            );
                            if (esc != null) setM(() => vencAVista = esc);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(color: const Color(0xFF142030), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.amberAccent.withOpacity(0.5))),
                            child: Row(
                              children: [
                                const Icon(Icons.calendar_month, color: Colors.amberAccent, size: 16),
                                const SizedBox(width: 8),
                                Expanded(child: Text("Vence em: ${fmtData.format(vencAVista)}", style: const TextStyle(color: Colors.amberAccent, fontSize: 12, fontWeight: FontWeight.bold))),
                                const Text('Alterar (máx 7d)', style: TextStyle(color: corCianoSuave, fontSize: 10)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ] else ...[
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: valorTotalCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(labelText: 'Valor Total (R\$)', isDense: true),
                              onChanged: (_) => setM(() {}),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: entradaCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(labelText: 'Entrada Hoje (R\$)', isDense: true),
                              onChanged: (_) => setM(() {}),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: qtdParcelasCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(labelText: 'Qtd. Parcelas *', isDense: true),
                              onChanged: (_) => setM(() {}),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: intervaloDiasCtrl,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: 'Dias entre parcelas (máx 30)',
                                isDense: true,
                                errorText: !intervaloValido ? 'Máx 30 dias!' : null,
                              ),
                              onChanged: (_) => setM(() {}),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 5,
                        children: [7, 15, 21, 28, 30].map((d) => ChoiceChip(
                          label: Text('${d}d', style: const TextStyle(fontSize: 10)),
                          selected: intervaloP == d,
                          selectedColor: Colors.orangeAccent,
                          onSelected: (_) => setM(() => intervaloDiasCtrl.text = d.toString()),
                        )).toList(),
                      ),
                      const SizedBox(height: 8),
                      InkWell(
                        onTap: () async {
                          final esc = await showDatePicker(
                            context: context,
                            initialDate: primeiroVencBoleto,
                            firstDate: hoje,
                            lastDate: DateTime(2035),
                            builder: (c, w) => Theme(data: ThemeData.dark().copyWith(colorScheme: const ColorScheme.dark(primary: corCianoEletrico, onPrimary: Colors.black, surface: corCardFundo)), child: w!),
                          );
                          if (esc != null) setM(() => primeiroVencBoleto = esc);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(color: const Color(0xFF142030), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.orangeAccent.withOpacity(0.5))),
                          child: Row(
                            children: [
                              const Icon(Icons.event, color: Colors.orangeAccent, size: 16),
                              const SizedBox(width: 8),
                              Expanded(child: Text("1º Vencimento: ${fmtData.format(primeiroVencBoleto)}", style: const TextStyle(color: Colors.orangeAccent, fontSize: 12, fontWeight: FontWeight.bold))),
                              const Text('Alterar', style: TextStyle(color: corCianoSuave, fontSize: 10)),
                            ],
                          ),
                        ),
                      ),
                      if (previewParcelas.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        const Text('Prévia dos Boletos:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                        const SizedBox(height: 4),
                        Container(
                          constraints: const BoxConstraints(maxHeight: 130),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(color: const Color(0xFF142030), borderRadius: BorderRadius.circular(8)),
                          child: ListView.builder(
                            shrinkWrap: true,
                            itemCount: previewParcelas.length,
                            itemBuilder: (_, idx) {
                              final p = previewParcelas[idx];
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text("Parcela ${p.numero}/${previewParcelas.length} • ${p.vencimento}", style: const TextStyle(fontSize: 11, color: corTextoClaro)),
                                    Text(moeda.format(p.valor), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.amberAccent)),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white),
                icon: salvando
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : const Icon(Icons.check_circle, size: 16),
                label: const Text('Confirmar Emissão', style: TextStyle(fontWeight: FontWeight.bold)),
                onPressed: salvando
                    ? null
                    : () async {
                        final numNota = notaCtrl.text.trim();
                        if (tipoDoc == 'Nota Fiscal' && numNota.isEmpty) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Informe o Nº da Nota Fiscal!')),
                          );
                          return;
                        }
                        if (formaPagamento == 'Boleto Parcelado') {
                          if (!intervaloValido || qtdP < 1 || vAParcelar <= 0) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(backgroundColor: Colors.redAccent, content: Text('⚠️ Confira valor, quantidade de parcelas e intervalo (máx 30 dias)!')),
                            );
                            return;
                          }
                        }

                        setM(() => salvando = true);
                        try {
                          late PlanoCobranca plano;
                          late String novoStatusSrv;

                          if (formaPagamento == 'À Vista') {
                            if (recebidoNaHora) {
                              plano = PlanoCobranca(
                                tipoDoc: tipoDoc,
                                numeroNota: numNota,
                                formaPagamento: 'À Vista',
                                valorTotal: vTotal,
                                valorEntrada: vTotal,
                                cpfCnpj: cpfCtrl.text.trim(),
                                parcelas: [
                                  ParcelaCobranca(
                                    numero: 1,
                                    valor: vTotal,
                                    vencimento: fmtData.format(hoje),
                                    paga: true,
                                    dataBaixa: fmtData.format(hoje),
                                    obsBaixa: 'Recebido na emissão',
                                  ),
                                ],
                              );
                              novoStatusSrv = tipoDoc == 'Nota Fiscal' ? 'Faturado (NF)' : 'Faturado (Recibo)';
                            } else {
                              plano = PlanoCobranca(
                                tipoDoc: tipoDoc,
                                numeroNota: numNota,
                                formaPagamento: 'À Vista',
                                valorTotal: vTotal,
                                valorEntrada: 0.0,
                                cpfCnpj: cpfCtrl.text.trim(),
                                parcelas: [
                                  ParcelaCobranca(
                                    numero: 1,
                                    valor: vTotal,
                                    vencimento: fmtData.format(vencAVista),
                                  ),
                                ],
                              );
                              novoStatusSrv = 'A Receber (À Vista)';
                            }
                          } else {
                            plano = PlanoCobranca(
                              tipoDoc: tipoDoc,
                              numeroNota: numNota,
                              formaPagamento: 'Boleto Parcelado',
                              valorTotal: vTotal,
                              valorEntrada: vEntrada,
                              cpfCnpj: cpfCtrl.text.trim(),
                              parcelas: previewParcelas,
                            );
                            novoStatusSrv = 'A Receber (0/${previewParcelas.length})';
                          }

                          final novaDesc = CobrancaHelper.injetarPlano((servico['descricao'] ?? '').toString(), plano);

                          await _salvarOuAtualizarServicoDeOS(
                            servico: servico,
                            novaDescricao: novaDesc,
                            totalAtualizado: vTotal,
                            novoStatusServico: novoStatusSrv,
                            novoStatusOS: CicloOSStatus.faturada,
                            telefoneNovo: foneCtrl.text.trim(),
                          );

                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                backgroundColor: corVerdeWhats,
                                content: Text(
                                  novoStatusSrv.startsWith('Faturado')
                                      ? '✅ Quitado e movido para Faturados!'
                                      : '📆 Emitido! Parcela(s) em Contas a Receber com alerta D+1 ativo.',
                                ),
                              ),
                            );
                            if (tipoDoc == 'Recibo' && novoStatusSrv.startsWith('Faturado')) {
                              _gerarDocDiretoDoServico({...servico, 'descricao': novaDesc, 'valor_unitario': vTotal}, 'RECIBO');
                            }
                          }
                        } catch (e) {
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao emitir: $e')));
                        } finally {
                          if (ctx.mounted) setM(() => salvando = false);
                        }
                      },
              ),
            ],
          );
        },
      ),
    );
  }
  Future<void> _modalBaixarParcela(Map<String, dynamic> servico, PlanoCobranca plano, int idxParcela) async {
    final p = plano.parcelas[idxParcela];
    final fmtData = DateFormat('dd/MM/yyyy');
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    DateTime dataBaixa = DateTime.now();
    final obsC = TextEditingController();
    bool baixando = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: corVerdeWhats)),
          title: const Row(
            children: [
              Icon(Icons.account_balance_rounded, color: corVerdeWhats, size: 22),
              SizedBox(width: 8),
              Expanded(child: Text('Confirmar Baixa Bancária', style: TextStyle(color: corVerdeWhats, fontSize: 15, fontWeight: FontWeight.bold))),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("Cliente: ${servico['cliente'] ?? ''}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: corTextoClaro)),
              if (plano.numeroNota.isNotEmpty) Text("${plano.tipoDoc} Nº ${plano.numeroNota}", style: const TextStyle(fontSize: 11.5, color: Colors.amberAccent)),
              const SizedBox(height: 8),
              Text("Parcela ${p.numero}/${plano.totalParcelas} • Valor: ${moeda.format(p.valor)}", style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: corCianoEletrico)),
              Text("Vencimento: ${p.vencimento}", style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
              const SizedBox(height: 10),
              InkWell(
                onTap: () async {
                  final esc = await showDatePicker(
                    context: context,
                    initialDate: dataBaixa,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2035),
                    builder: (c, w) => Theme(data: ThemeData.dark().copyWith(colorScheme: const ColorScheme.dark(primary: corCianoEletrico, onPrimary: Colors.black, surface: corCardFundo)), child: w!),
                  );
                  if (esc != null) setD(() => dataBaixa = esc);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(color: const Color(0xFF142030), borderRadius: BorderRadius.circular(8), border: Border.all(color: corVerdeWhats.withOpacity(0.5))),
                  child: Row(
                    children: [
                      const Icon(Icons.calendar_today, color: corVerdeWhats, size: 15),
                      const SizedBox(width: 8),
                      Expanded(child: Text("Pago em: ${fmtData.format(dataBaixa)}", style: const TextStyle(color: corVerdeWhats, fontSize: 12, fontWeight: FontWeight.bold))),
                      const Text('Alterar', style: TextStyle(color: corCianoSuave, fontSize: 10)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: obsC,
                decoration: const InputDecoration(labelText: 'Observação bancária (opcional)', hintText: 'Ex: Caiu Banco do Brasil / Pix', isDense: true),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white),
              icon: baixando
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : const Icon(Icons.check_circle, size: 16),
              label: const Text('Baixar Parcela', style: TextStyle(fontWeight: FontWeight.bold)),
              onPressed: baixando
                  ? null
                  : () async {
                      setD(() => baixando = true);
                      try {
                        p.paga = true;
                        p.dataBaixa = fmtData.format(dataBaixa);
                        p.obsBaixa = obsC.text.trim();

                        final String novoStatus = plano.todasPagas
                            ? (plano.tipoDoc == 'Nota Fiscal' ? 'Faturado (NF)' : 'Faturado (Recibo)')
                            : (plano.formaPagamento == 'À Vista'
                                ? 'A Receber (À Vista)'
                                : 'A Receber (${plano.pagasCount}/${plano.totalParcelas})');

                        final novaDesc = CobrancaHelper.injetarPlano((servico['descricao'] ?? '').toString(), plano);
                        await supabase.from('servicos').update({
                          'descricao': novaDesc,
                          'status': novoStatus,
                          'data': fmtData.format(dataBaixa),
                        }).eq('id', servico['id']);

                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              backgroundColor: corVerdeWhats,
                              content: Text(plano.todasPagas
                                  ? '✅ Última parcela baixada! Serviço 100% Faturado.'
                                  : '✅ Parcela ${p.numero}/${plano.totalParcelas} baixada com sucesso!'),
                            ),
                          );
                        }
                      } catch (e) {
                        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro: $e')));
                      } finally {
                        if (ctx.mounted) setD(() => baixando = false);
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _estornarParcela(Map<String, dynamic> servico, PlanoCobranca plano, int idxParcela) async {
    final p = plano.parcelas[idxParcela];
    final conf = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Colors.amberAccent)),
        title: const Text('Estornar Parcela?', style: TextStyle(color: Colors.amberAccent, fontSize: 15, fontWeight: FontWeight.bold)),
        content: Text('Deseja reabrir a parcela ${p.numero}/${plano.totalParcelas} de "${servico['cliente']}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.amberAccent, foregroundColor: Colors.black),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sim, Estornar'),
          ),
        ],
      ),
    );
    if (conf != true) return;

    p.paga = false;
    p.dataBaixa = '';
    p.obsBaixa = '';
    final String novoStatus = plano.formaPagamento == 'À Vista'
        ? 'A Receber (À Vista)'
        : 'A Receber (${plano.pagasCount}/${plano.totalParcelas})';
    final novaDesc = CobrancaHelper.injetarPlano((servico['descricao'] ?? '').toString(), plano);
    await supabase.from('servicos').update({'descricao': novaDesc, 'status': novoStatus}).eq('id', servico['id']);
  }

  void _verificarEAlertarVencidasD1(List<Map<String, dynamic>> listaReceber) {
    if (_alertaD1JaMostrado || !mounted) return;
    final List<Map<String, dynamic>> vencidas = [];
    for (final s in listaReceber) {
      final plano = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
      if (plano == null) continue;
      for (int i = 0; i < plano.parcelas.length; i++) {
        final p = plano.parcelas[i];
        if (CobrancaHelper.isVencidaD1(p)) {
          vencidas.add({'servico': s, 'plano': plano, 'parcela': p, 'idx': i});
        }
      }
    }
    if (vencidas.isEmpty) return;

    _alertaD1JaMostrado = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      SystemSound.play(SystemSoundType.alert);
      _modalAlertaVencidasD1(vencidas);
    });
  }

  void _modalAlertaVencidasD1(List<Map<String, dynamic>> vencidas) {
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Colors.redAccent, width: 2)),
        title: const Row(
          children: [
            Icon(Icons.notifications_active_rounded, color: Colors.redAccent, size: 26),
            SizedBox(width: 8),
            Expanded(child: Text('🏦 Conferir no Banco (D+1)', style: TextStyle(color: Colors.redAccent, fontSize: 15.5, fontWeight: FontWeight.bold))),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Você tem ${vencidas.length} parcela(s) com vencimento atingido há 1+ dia. Verifique no extrato bancário e dê baixa:',
                  style: const TextStyle(color: corTextoClaro, fontSize: 12),
                ),
                const SizedBox(height: 10),
                ...vencidas.map((item) {
                  final s = item['servico'] as Map<String, dynamic>;
                  final plano = item['plano'] as PlanoCobranca;
                  final p = item['parcela'] as ParcelaCobranca;
                  final idx = item['idx'] as int;
                  final atraso = CobrancaHelper.diasAtraso(p);
                  return Card(
                    color: Colors.redAccent.withOpacity(0.12),
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s['cliente'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.white)),
                          if (plano.numeroNota.isNotEmpty)
                            Text("${plano.tipoDoc} Nº ${plano.numeroNota}", style: const TextStyle(fontSize: 11, color: Colors.amberAccent)),
                          Text(
                            "Parcela ${p.numero}/${plano.totalParcelas} • ${moeda.format(p.valor)} • Venc: ${p.vencimento} (D+$atraso)",
                            style: const TextStyle(fontSize: 11.5, color: Colors.redAccent, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(side: const BorderSide(color: corVerdeWhats), foregroundColor: corVerdeWhats, visualDensity: VisualDensity.compact),
                                icon: const Icon(Icons.chat, size: 13),
                                label: const Text('Cobrar', style: TextStyle(fontSize: 10.5)),
                                onPressed: () => _abrirWhatsAppCobranca(
                                  telefone: (s['telefone'] ?? '').toString(),
                                  cliente: (s['cliente'] ?? '').toString(),
                                  numeroNota: plano.numeroNota,
                                  tipoDoc: plano.tipoDoc,
                                  parcela: p,
                                  totalParcelas: plano.totalParcelas,
                                ),
                              ),
                              const SizedBox(width: 6),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white, visualDensity: VisualDensity.compact),
                                icon: const Icon(Icons.check, size: 13),
                                label: const Text('Baixar', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _modalBaixarParcela(s, plano, idx);
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black),
            onPressed: () {
              Navigator.pop(ctx);
              setState(() {
                _aba = 'Receber';
                _somenteVencidasD1 = true;
              });
            },
            child: const Text('Ir para Vencidas D+1', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar', style: TextStyle(color: Colors.grey))),
        ],
      ),
    );
  }

  Future<void> _alternarStatusFaturado(Map<String, dynamic> servico) async {
    final st = (servico['status'] ?? '').toString().trim();
    final bool estaFaturado = st == 'Faturado' || st == 'Quitado' || st.startsWith('Faturado');
    final numOS = _extrairNumeroOS(servico);

    if (estaFaturado) {
      final confirmar = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Colors.amberAccent)),
          title: const Text('Reverter para Pendente?', style: TextStyle(color: Colors.amberAccent, fontSize: 16, fontWeight: FontWeight.bold)),
          content: Text('Deseja retornar este serviço de "${servico['cliente']}" para a lista A Faturar?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.amberAccent, foregroundColor: Colors.black),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirmar Reversão'),
            ),
          ],
        ),
      );

      if (confirmar != true) return;

      try {
        final bool isOS = servico['id'].toString().startsWith('os_');
        if (isOS) {
          await ServicoOS.atualizarCicloOS(
            id: servico['id_os_origem'] ?? servico['id'].toString().replaceFirst('os_', ''),
            numeroOS: numOS,
            novoStatus: CicloOSStatus.aguardandoFaturamento,
            visualizadoPeloTecnico: false,
          );
        } else {
          final dynamic idReal = int.tryParse(servico['id'].toString()) ?? servico['id'];
          final descLimpa = CobrancaHelper.descricaoLimpa((servico['descricao'] ?? '').toString());
          await supabase.from('servicos').update({
            'status': 'Pendente',
            'descricao': descLimpa,
            'data': DateFormat('dd/MM/yyyy').format(DateTime.now()),
          }).eq('id', idReal).timeout(const Duration(seconds: 15));

          if (numOS.isNotEmpty) {
            final numLimpo = numOS.replaceAll(RegExp(r'[^\d]'), '');
            if (numLimpo.isNotEmpty) {
              try {
                await supabase.from('ordens_servico').update({
                  'status': CicloOSStatus.aguardandoFaturamento,
                }).ilike('numero_os', '%$numLimpo%');
              } catch (_) {}
            }
          }
        }

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            backgroundColor: Colors.amber,
            content: Text('↩️ Serviço revertido para A Faturar (Pendente).'),
            duration: Duration(seconds: 2),
          ));
        }
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao reverter: $e')));
      }
      return;
    }

    await _modalFaturarComCobranca(servico);
  }

  void _modalRelatorioConsolidadoDetalhado(List<Map<String, dynamic>> todosServicos) {
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    double totalPendente = 0.0;
    int qtdPendentes = 0;
    double totalAReceber = 0.0;
    int qtdAReceber = 0;
    double totalFaturado = 0.0;
    int qtdFaturados = 0;

    for (var s in todosServicos) {
      final num q = s['quantidade'] is num ? s['quantidade'] : 1;
      final num v = s['valor_unitario'] is num ? s['valor_unitario'] : 0;
      final total = q * v;
      final st = (s['status'] ?? '').toString().trim();

      if (st == 'Faturado' || st == 'Quitado' || st.startsWith('Faturado')) {
        totalFaturado += total;
        qtdFaturados++;
      } else if (st.startsWith('A Receber')) {
        final plano = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
        totalAReceber += plano != null ? plano.saldoRestante : total;
        qtdAReceber++;
      } else {
        totalPendente += total;
        qtdPendentes++;
      }
    }

    final double totalGeral = totalPendente + totalAReceber + totalFaturado;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
        title: const Row(
          children: [
            Icon(Icons.analytics_rounded, color: corCianoEletrico, size: 24),
            SizedBox(width: 8),
            Text('Relatório Geral Completo', style: TextStyle(color: corCianoEletrico, fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0x26FFC107), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.amberAccent.withAlpha(90))),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text("🟡 A FATURAR", style: TextStyle(color: Colors.amberAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                      Text("$qtdPendentes serviço(s)", style: const TextStyle(color: Colors.grey, fontSize: 10.5)),
                    ]),
                    Text(moeda.format(totalPendente), style: const TextStyle(color: Colors.amberAccent, fontSize: 14, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Colors.orangeAccent.withOpacity(0.14), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.orangeAccent.withAlpha(90))),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text("📆 A RECEBER (PARCELAS)", style: TextStyle(color: Colors.orangeAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                      Text("$qtdAReceber cobrança(s)", style: const TextStyle(color: Colors.grey, fontSize: 10.5)),
                    ]),
                    Text(moeda.format(totalAReceber), style: const TextStyle(color: Colors.orangeAccent, fontSize: 14, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0x2625D366), borderRadius: BorderRadius.circular(10), border: Border.all(color: corVerdeWhats.withAlpha(90))),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text("✅ QUITADOS / FATURADOS", style: TextStyle(color: corVerdeWhats, fontSize: 11, fontWeight: FontWeight.bold)),
                      Text("$qtdFaturados serviço(s)", style: const TextStyle(color: Colors.grey, fontSize: 10.5)),
                    ]),
                    Text(moeda.format(totalFaturado), style: const TextStyle(color: corVerdeWhats, fontSize: 14, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0x2600D4FF), borderRadius: BorderRadius.circular(10), border: Border.all(color: corCianoEletrico, width: 1.5)),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text("🔵 MONTANTE GERAL", style: TextStyle(color: corCianoEletrico, fontSize: 11.5, fontWeight: FontWeight.bold)),
                    Text(moeda.format(totalGeral), style: const TextStyle(color: corCianoEletrico, fontSize: 16, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar', style: TextStyle(color: Colors.grey))),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black),
            icon: const Icon(Icons.picture_as_pdf, size: 16),
            label: const Text('Gerar Relatório PDF'),
            onPressed: () {
              Navigator.pop(ctx);
              _gerarRelatorioPdf('Consolidado Geral', todosServicos);
            },
          ),
        ],
      ),
    );
  }

  void _escolherEGerarRelatorio(List<Map<String, dynamic>> todosServicos) {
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
              const Text("📄 Emitir Relatório Financeiro", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: corCianoEletrico)),
              const SizedBox(height: 12),
              ListTile(
                dense: true,
                leading: const CircleAvatar(backgroundColor: Color(0x33FFC107), child: Icon(Icons.pending_actions, color: Colors.amberAccent, size: 20)),
                title: const Text("Relatório de Pendentes (A Faturar)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro)),
                onTap: () {
                  Navigator.pop(ctx);
                  _gerarRelatorioPdf('A Faturar (Pendentes)', todosServicos.where((s) {
                    final st = (s['status'] ?? '').toString();
                    return !st.startsWith('Faturado') && st != 'Quitado' && !st.startsWith('A Receber');
                  }).toList());
                },
              ),
              ListTile(
                dense: true,
                leading: const CircleAvatar(backgroundColor: Color(0x33FF9800), child: Icon(Icons.calendar_month, color: Colors.orangeAccent, size: 20)),
                title: const Text("Relatório de Contas a Receber (À Vista / Boletos)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro)),
                onTap: () {
                  Navigator.pop(ctx);
                  _gerarRelatorioPdf('Contas a Receber', todosServicos.where((s) => (s['status'] ?? '').toString().startsWith('A Receber')).toList());
                },
              ),
              ListTile(
                dense: true,
                leading: const CircleAvatar(backgroundColor: Color(0x3325D366), child: Icon(Icons.check_circle, color: corVerdeWhats, size: 20)),
                title: const Text("Relatório de Faturados (Quitados)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro)),
                onTap: () {
                  Navigator.pop(ctx);
                  _gerarRelatorioPdf('Faturados', todosServicos.where((s) {
                    final st = (s['status'] ?? '').toString();
                    return st == 'Faturado' || st == 'Quitado' || st.startsWith('Faturado');
                  }).toList());
                },
              ),
              ListTile(
                dense: true,
                leading: const CircleAvatar(backgroundColor: Color(0x3300D4FF), child: Icon(Icons.analytics_rounded, color: corCianoEletrico, size: 20)),
                title: const Text("Relatório Completo (Consolidado)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro)),
                onTap: () {
                  Navigator.pop(ctx);
                  _modalRelatorioConsolidadoDetalhado(todosServicos);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _gerarRelatorioPdf(String tipo, List<Map<String, dynamic>> lista) async {
    if (lista.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Não há serviços para gerar este relatório.')));
      return;
    }
    setState(() => _gerandoRelatorio = true);
    try {
      final listaLimpa = lista.map((s) {
        final copia = Map<String, dynamic>.from(s);
        copia['descricao'] = CobrancaHelper.descricaoLimpa((s['descricao'] ?? '').toString());
        return copia;
      }).toList();
      final f = await PdfEngine.gerarRelatorioFaturamentoPdf(tipoRelatorio: tipo, servicos: listaLimpa);
      await Share.shareXFiles([XFile(f.path)], text: 'Relatório Financeiro - $tipo');
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao gerar relatório: $e')));
    } finally {
      if (mounted) setState(() => _gerandoRelatorio = false);
    }
  }

  void _gerarDocDiretoDoServico(Map<String, dynamic> servico, String tipoDoc) {
    final num valorTotalOriginal = servico['valor_unitario'] is num ? servico['valor_unitario'] : 0;
    final List<ItemServico> itens = _converterDescricaoEmItens(servico['descricao']?.toString() ?? '', valorTotalOriginal);

    final clienteObj = DadosCliente(
      nome: servico['cliente'] ?? '',
      telefone: servico['telefone'] ?? '',
      documento: servico['cpf_cnpj'] ?? '',
      endereco: servico['endereco'] ?? '',
    );

    PdfEngine.gerarECompartilhar(
      tipoDoc: 'RECIBO',
      cliente: clienteObj,
      destaque: 'RECIBO DE PAGAMENTO QUITADO',
      itens: itens,
      obs: 'Atendimento técnico: ${servico['tecnico'] ?? 'Equipe Técnica'}',
    );
  }

  void _confirmarExclusaoServico(dynamic id, [Map<String, dynamic>? item]) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Colors.redAccent)),
        title: const Text('Excluir Registro?', style: TextStyle(color: Colors.redAccent, fontSize: 16, fontWeight: FontWeight.bold)),
        content: const Text('Tem certeza que deseja apagar este registro do faturamento?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            child: const Text('Sim, Excluir'),
            onPressed: () async {
              try {
                final String idStr = id.toString();
                final bool isOS = idStr.startsWith('os_');

                if (isOS) {
                  final dynamic idOS = item?['id_os_origem'] ?? int.tryParse(idStr.replaceFirst('os_', ''));
                  if (idOS != null) {
                    await supabase.from('ordens_servico').update({'status': 'Cancelada'}).eq('id', idOS);
                  }
                } else {
                  final dynamic idReal = int.tryParse(idStr) ?? id;
                  await supabase.from('servicos').delete().eq('id', idReal);
                }

                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(backgroundColor: Colors.green, content: Text('🗑️ Registro excluído com sucesso!')),
                  );
                  setState(() {});
                }
              } catch (e) {
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao excluir: $e')),
                  );
                }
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
    return Scaffold(
      body: Column(
        children: [
          const BannerOSPrime(subtituloTela: 'Faturamento & Contas a Receber', exibirBotaoVoltar: true),
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _streamServicos,
              builder: (context, snapServicos) {
                return StreamBuilder<List<Map<String, dynamic>>>(
                  stream: _streamOS,
                  builder: (context, snapOS) {
                    final listaServicos = snapServicos.data ?? [];
                    final listaOS = snapOS.data ?? [];

                    final osNoFaturamento = listaOS.where((o) {
                      final st = (o['status'] ?? '').toString().trim().toLowerCase();
                      if (st.contains('cancel') || st.contains('exclu')) return false;
                      return st == 'aguardando faturamento' || st == 'faturada' || st == 'faturado';
                    }).toList();

                    final List<Map<String, dynamic>> todos = List.from(listaServicos);

                    for (var o in osNoFaturamento) {
                      final numOS = (o['numero_os'] ?? '').toString().trim();
                      if (numOS.isNotEmpty) {
                        final bool jaExiste = todos.any((s) => CobrancaHelper.descricaoLimpa((s['descricao'] ?? '').toString()).contains(numOS));
                        if (jaExiste) continue;
                      }
                      final st = (o['status'] ?? '').toString().trim().toLowerCase();
                      final bool ehFaturadaReal = st == 'faturada' || st == 'faturado';

                      final orcVinc = ServicoOrcamentosSalvos.encontrarPorOS(
                        _orcamentosLocais,
                        idOS: o['id'],
                        numeroOS: numOS,
                      );
                      final double valOrc = (orcVinc?['valor_total'] is num) ? (orcVinc!['valor_total'] as num).toDouble() : 0.0;
                      final String itensOrc = (orcVinc?['descricao_itens'] ?? '').toString().trim();
                      final sec = CicloOSHelper.parsearDescricao((o['descricao_problema'] ?? '').toString());
                      final descMontada = itensOrc.isNotEmpty
                          ? "[OS #$numOS] $itensOrc"
                          : "[OS #$numOS] ${sec.solicitacaoInicial}${sec.itensPecas.isNotEmpty ? ' | ${sec.itensPecas.join(' | ')}' : ''}${(o['observacao_tecnico'] != null && o['observacao_tecnico'].toString().isNotEmpty) ? ' | Laudo: ${o['observacao_tecnico']}' : ''}".trim();

                      todos.add({
                        'id': 'os_${o['id']}',
                        'id_os_origem': o['id'],
                        'numero_os': numOS,
                        'cliente': o['cliente'] ?? 'Cliente sem nome',
                        'telefone': o['telefone'] ?? '',
                        'endereco': o['endereco'] ?? '',
                        'descricao': descMontada,
                        'tecnico': o['tecnico_designado'] ?? 'Técnico',
                        'quantidade': 1,
                        'valor_unitario': valOrc,
                        'status': ehFaturadaReal ? 'Faturado' : 'Pendente',
                        'data': o['data_abertura'] ?? DateFormat('dd/MM/yyyy').format(DateTime.now()),
                      });
                    }

                    if (todos.isNotEmpty) _limparAntigos(todos);

                    double totalPendente = 0.0;
                    double totalAReceber = 0.0;
                    double totalFaturado = 0.0;
                    int qtdVencidasD1 = 0;
                    final List<Map<String, dynamic>> listaReceberGeral = [];

                    for (var s in todos) {
                      final num qtd = s['quantidade'] is num ? s['quantidade'] : 1;
                      final num val = s['valor_unitario'] is num ? s['valor_unitario'] : 0;
                      final t = (qtd * val).toDouble();
                      final st = (s['status'] ?? '').toString().trim();
                      if (st == 'Faturado' || st == 'Quitado' || st.startsWith('Faturado')) {
                        totalFaturado += t;
                      } else if (st.startsWith('A Receber')) {
                        listaReceberGeral.add(s);
                        final plano = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
                        totalAReceber += plano != null ? plano.saldoRestante : t;
                        if (plano != null) {
                          qtdVencidasD1 += plano.parcelas.where(CobrancaHelper.isVencidaD1).length;
                        }
                      } else {
                        totalPendente += t;
                      }
                    }

                    _verificarEAlertarVencidasD1(listaReceberGeral);

                    final listaFiltrada = todos.where((s) {
                      final st = (s['status'] ?? 'Pendente').toString().trim();
                      final bool isQuitado = st == 'Faturado' || st == 'Quitado' || st.startsWith('Faturado');
                      final bool isReceber = st.startsWith('A Receber');

                      if (_aba == 'Pendente') {
                        if (isQuitado || isReceber) return false;
                      } else if (_aba == 'Receber') {
                        if (!isReceber) return false;
                        if (_somenteVencidasD1) {
                          final plano = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
                          if (plano == null || !plano.parcelas.any(CobrancaHelper.isVencidaD1)) return false;
                        }
                      } else {
                        if (!isQuitado) return false;
                      }

                      if (_filtroPesquisa.isEmpty) return true;
                      final c = (s['cliente'] ?? '').toString().toLowerCase();
                      final d = (s['descricao'] ?? '').toString().toLowerCase();
                      final t = (s['tecnico'] ?? '').toString().toLowerCase();
                      return c.contains(_filtroPesquisa) || d.contains(_filtroPesquisa) || t.contains(_filtroPesquisa);
                    }).toList();

                    final bool selPendente = _aba == 'Pendente';
                    final bool selReceber = _aba == 'Receber';
                    final bool selFaturado = _aba == 'Faturado';

                    return Column(
                      children: [
                        if (qtdVencidasD1 > 0)
                          InkWell(
                            onTap: () => setState(() {
                              _aba = 'Receber';
                              _somenteVencidasD1 = true;
                            }),
                            child: Container(
                              width: double.infinity,
                              margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: Colors.redAccent.withOpacity(0.22),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.redAccent, width: 1.5),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.notifications_active, color: Colors.redAccent, size: 18),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      "⚠️ $qtdVencidasD1 PARCELA(S) VENCIDA(S) (D+1) — CONFERIR NO BANCO!",
                                      style: const TextStyle(color: Colors.redAccent, fontSize: 11, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  const Text('VER', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  onTap: () => setState(() => _aba = 'Pendente'),
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: selPendente ? const Color(0x3DFFC107) : const Color(0x14FFC107),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: selPendente ? Colors.amberAccent : Colors.amberAccent.withOpacity(0.3), width: selPendente ? 2 : 1),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text("A FATURAR", style: TextStyle(color: Colors.amberAccent, fontSize: 9, fontWeight: FontWeight.bold)),
                                        Text(moeda.format(totalPendente), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.amberAccent, fontSize: 12, fontWeight: FontWeight.bold)),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: InkWell(
                                  onTap: () => setState(() => _aba = 'Receber'),
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: selReceber ? Colors.orangeAccent.withOpacity(0.24) : Colors.orangeAccent.withOpacity(0.08),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: selReceber ? Colors.orangeAccent : Colors.orangeAccent.withOpacity(0.3), width: selReceber ? 2 : 1),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            const Text("A RECEBER", style: TextStyle(color: Colors.orangeAccent, fontSize: 9, fontWeight: FontWeight.bold)),
                                            if (qtdVencidasD1 > 0)
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                                decoration: BoxDecoration(color: Colors.redAccent, borderRadius: BorderRadius.circular(6)),
                                                child: Text('$qtdVencidasD1', style: const TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.bold)),
                                              ),
                                          ],
                                        ),
                                        Text(moeda.format(totalAReceber), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.orangeAccent, fontSize: 12, fontWeight: FontWeight.bold)),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: InkWell(
                                  onTap: () => setState(() => _aba = 'Faturado'),
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: selFaturado ? const Color(0x3D25D366) : const Color(0x1425D366),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: selFaturado ? corVerdeWhats : corVerdeWhats.withOpacity(0.3), width: selFaturado ? 2 : 1),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text("FATURADO", style: TextStyle(color: corVerdeWhats, fontSize: 9, fontWeight: FontWeight.bold)),
                                        Text(moeda.format(totalFaturado), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: corVerdeWhats, fontSize: 12, fontWeight: FontWeight.bold)),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                              IconButton(
                                tooltip: 'Relatórios PDF',
                                icon: _gerandoRelatorio
                                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: corCianoEletrico, strokeWidth: 2))
                                    : const Icon(Icons.print, color: corCianoEletrico, size: 22),
                                onPressed: _gerandoRelatorio ? null : () => _escolherEGerarRelatorio(todos),
                              ),
                            ],
                          ),
                        ),
                        if (selReceber && qtdVencidasD1 > 0)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                            child: Row(
                              children: [
                                FilterChip(
                                  label: Text('⚠️ Só Vencidas D+1 ($qtdVencidasD1)', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                  selected: _somenteVencidasD1,
                                  selectedColor: Colors.redAccent.withOpacity(0.35),
                                  onSelected: (v) => setState(() => _somenteVencidasD1 = v),
                                ),
                              ],
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                          child: TextField(
                            decoration: const InputDecoration(
                              hintText: 'Filtrar por cliente, técnico, NF ou O.S...',
                              prefixIcon: Icon(Icons.search, color: corCianoEletrico, size: 18),
                              isDense: true,
                            ),
                            onChanged: (v) => setState(() => _filtroPesquisa = v.toLowerCase()),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Expanded(
                          child: RefreshIndicator(
                            onRefresh: () async {
                              await CacheOffline.sincronizarFilaComNuvem();
                              await _carregarOfflineEOrcamentos();
                            },
                            child: ListView(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                              children: [
                                if (_aba == 'Pendente' && _offline.isNotEmpty) ...[
                                  ..._offline.map((s) => Card(
                                        child: ListTile(
                                          dense: true,
                                          title: Text(s['cliente'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                          subtitle: Text("${s['descricao']}\n🟡 Salvo no Celular (Offline)", style: const TextStyle(color: Colors.amberAccent, fontSize: 11)),
                                        ),
                                      )),
                                  const Divider(color: corCianoEletrico),
                                ],
                                if (listaFiltrada.isEmpty)
                                  const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Nenhum registro nesta aba no momento.', style: TextStyle(color: Colors.grey, fontSize: 13))))
                                else
                                  ...listaFiltrada.map((s) {
                                    final num qtd = s['quantidade'] is num ? s['quantidade'] : 1;
                                    final num unit = s['valor_unitario'] is num ? s['valor_unitario'] : 0;
                                    final num totalValor = qtd * unit;
                                    final bool semPreco = totalValor <= 0;
                                    final String stAtual = (s['status'] ?? 'Pendente').toString().trim();
                                    final bool fat = stAtual == 'Faturado' || stAtual == 'Quitado' || stAtual.startsWith('Faturado');
                                    final bool emReceber = stAtual.startsWith('A Receber');
                                    final String tecnico = s['tecnico']?.toString() ?? 'Escritório';
                                    final String numOS = _extrairNumeroOS(s);
                                    final descLimpa = CobrancaHelper.descricaoLimpa((s['descricao'] ?? '').toString());
                                    final plano = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
                                    final bool temVencidaD1 = plano != null && plano.parcelas.any(CobrancaHelper.isVencidaD1);

                                    Color corBadge = Colors.amberAccent;
                                    if (stAtual == 'Emitir Recibo') corBadge = corCianoEletrico;
                                    if (emReceber) corBadge = temVencidaD1 ? Colors.redAccent : Colors.orangeAccent;
                                    if (fat) corBadge = corVerdeWhats;

                                    return Card(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                        side: BorderSide(color: temVencidaD1 ? Colors.redAccent : Colors.white12, width: temVencidaD1 ? 1.5 : 1),
                                      ),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(10),
                                        onTap: () => _modalDetalhesServicoCompleto(s),
                                        child: Padding(
                                          padding: const EdgeInsets.all(10),
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                                                Expanded(
                                                  child: Row(
                                                    children: [
                                                      if (numOS.isNotEmpty)
                                                        Container(
                                                          margin: const EdgeInsets.only(right: 6),
                                                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                                          decoration: BoxDecoration(color: Colors.orangeAccent.withOpacity(0.2), borderRadius: BorderRadius.circular(4)),
                                                          child: Text("#$numOS", style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.orangeAccent, fontSize: 11)),
                                                        ),
                                                      Expanded(
                                                        child: Text(s['cliente'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, color: corTextoClaro, fontSize: 14.5)),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                Column(
                                                  crossAxisAlignment: CrossAxisAlignment.end,
                                                  children: [
                                                    Text(
                                                      semPreco ? 'Aguardando Valor' : moeda.format(emReceber && plano != null ? plano.saldoRestante : totalValor),
                                                      style: TextStyle(fontWeight: FontWeight.bold, color: semPreco ? Colors.amberAccent : (fat ? corVerdeWhats : (emReceber ? Colors.orangeAccent : corCianoEletrico)), fontSize: 14),
                                                    ),
                                                    Container(
                                                      margin: const EdgeInsets.only(top: 2),
                                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                                      decoration: BoxDecoration(
                                                        color: corBadge.withOpacity(0.18),
                                                        borderRadius: BorderRadius.circular(4),
                                                        border: Border.all(color: corBadge.withOpacity(0.5)),
                                                      ),
                                                      child: Text(
                                                        temVencidaD1 ? '⚠️ VENCIDA D+1' : stAtual.toUpperCase(),
                                                        style: TextStyle(color: corBadge, fontSize: 9, fontWeight: FontWeight.bold),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ]),
                                              if (plano != null && (plano.numeroNota.isNotEmpty || plano.cpfCnpj.isNotEmpty))
                                                Padding(
                                                  padding: const EdgeInsets.only(top: 3),
                                                  child: Text(
                                                    "${plano.tipoDoc}${plano.numeroNota.isNotEmpty ? ' Nº ${plano.numeroNota}' : ''} • ${plano.formaPagamento}${plano.cpfCnpj.isNotEmpty ? ' • Doc: ${plano.cpfCnpj}' : ''}",
                                                    style: const TextStyle(fontSize: 11, color: Colors.amberAccent, fontWeight: FontWeight.bold),
                                                  ),
                                                ),
                                              if (s['endereco'] != null && s['endereco'].toString().isNotEmpty)
                                                Padding(padding: const EdgeInsets.only(top: 2), child: Text("📍 ${s['endereco']}", style: const TextStyle(fontSize: 11, color: corCianoSuave))),
                                              const SizedBox(height: 4),
                                              Row(children: [
                                                const Icon(Icons.person_pin, size: 13, color: corCianoSuave),
                                                const SizedBox(width: 4),
                                                Text("Técnico: $tecnico", style: const TextStyle(color: corCianoSuave, fontSize: 11, fontWeight: FontWeight.bold)),
                                                const Spacer(),
                                                Text("Data: ${s['data'] ?? ''}", style: const TextStyle(fontSize: 10, color: Colors.grey)),
                                              ]),
                                              const SizedBox(height: 6),
                                              Container(
                                                width: double.infinity,
                                                padding: const EdgeInsets.all(8),
                                                decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(6)),
                                                child: Text(
                                                  descLimpa.replaceAll(' | ', '\n• '),
                                                  style: const TextStyle(fontSize: 12, color: corTextoClaro),
                                                ),
                                              ),
                                              if (emReceber && plano != null && plano.parcelas.isNotEmpty) ...[
                                                const SizedBox(height: 8),
                                                Text("Parcelas (${plano.pagasCount}/${plano.totalParcelas} pagas):", style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                                                const SizedBox(height: 4),
                                                ...plano.parcelas.asMap().entries.map((entry) {
                                                  final idxP = entry.key;
                                                  final p = entry.value;
                                                  final vencD1 = CobrancaHelper.isVencidaD1(p);
                                                  return Container(
                                                    margin: const EdgeInsets.only(bottom: 4),
                                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                                    decoration: BoxDecoration(
                                                      color: p.paga ? corVerdeWhats.withOpacity(0.1) : (vencD1 ? Colors.redAccent.withOpacity(0.15) : const Color(0xFF142030)),
                                                      borderRadius: BorderRadius.circular(6),
                                                      border: Border.all(color: p.paga ? corVerdeWhats.withOpacity(0.4) : (vencD1 ? Colors.redAccent : Colors.white12)),
                                                    ),
                                                    child: Row(
                                                      children: [
                                                        Expanded(
                                                          child: Column(
                                                            crossAxisAlignment: CrossAxisAlignment.start,
                                                            children: [
                                                              Text(
                                                                "Parc. ${p.numero}/${plano.totalParcelas} • ${moeda.format(p.valor)}",
                                                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: p.paga ? corVerdeWhats : (vencD1 ? Colors.redAccent : corTextoClaro)),
                                                              ),
                                                              Text(
                                                                p.paga
                                                                    ? "✅ Baixada em ${p.dataBaixa}${p.obsBaixa.isNotEmpty ? ' (${p.obsBaixa})' : ''}"
                                                                    : (vencD1 ? "🚨 Venceu ${p.vencimento} (D+${CobrancaHelper.diasAtraso(p)})" : "Vence em ${p.vencimento}"),
                                                                style: TextStyle(fontSize: 10.5, color: p.paga ? corVerdeWhats : (vencD1 ? Colors.redAccent : Colors.grey)),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                        if (!p.paga) ...[
                                                          IconButton(
                                                            visualDensity: VisualDensity.compact,
                                                            tooltip: 'Cobrar no WhatsApp',
                                                            icon: const Icon(Icons.chat, color: corVerdeWhats, size: 17),
                                                            onPressed: () => _abrirWhatsAppCobranca(
                                                              telefone: (s['telefone'] ?? '').toString(),
                                                              cliente: (s['cliente'] ?? '').toString(),
                                                              numeroNota: plano.numeroNota,
                                                              tipoDoc: plano.tipoDoc,
                                                              parcela: p,
                                                              totalParcelas: plano.totalParcelas,
                                                            ),
                                                          ),
                                                          ElevatedButton(
                                                            style: ElevatedButton.styleFrom(
                                                              backgroundColor: vencD1 ? Colors.redAccent : corVerdeWhats,
                                                              foregroundColor: Colors.white,
                                                              visualDensity: VisualDensity.compact,
                                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                                            ),
                                                            onPressed: () => _modalBaixarParcela(s, plano, idxP),
                                                            child: const Text('Baixar', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                                          ),
                                                        ] else
                                                          TextButton(
                                                            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                                                            onPressed: () => _estornarParcela(s, plano, idxP),
                                                            child: const Text('Estornar', style: TextStyle(fontSize: 10, color: Colors.amberAccent)),
                                                          ),
                                                      ],
                                                    ),
                                                  );
                                                }),
                                              ],
                                              const Divider(height: 12),
                                              SingleChildScrollView(
                                                scrollDirection: Axis.horizontal,
                                                child: Row(
                                                  children: [
                                                    if (!fat && !emReceber) ...[
                                                      OutlinedButton.icon(
                                                        style: OutlinedButton.styleFrom(
                                                          side: const BorderSide(color: Colors.amberAccent, width: 1),
                                                          foregroundColor: Colors.amberAccent,
                                                          visualDensity: VisualDensity.compact,
                                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                        ),
                                                        icon: const Icon(Icons.attach_money, size: 15),
                                                        label: const Text('Editar / Precificar', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                                        onPressed: () => _modalGerenciarItensDoServico(s),
                                                      ),
                                                      const SizedBox(width: 4),
                                                      OutlinedButton.icon(
                                                        style: OutlinedButton.styleFrom(
                                                          side: const BorderSide(color: Colors.orangeAccent, width: 1),
                                                          foregroundColor: Colors.orangeAccent,
                                                          visualDensity: VisualDensity.compact,
                                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                        ),
                                                        icon: const Icon(Icons.alt_route_rounded, size: 13),
                                                        label: const Text('Enviar para Gerir Ciclo de O.S.', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                                        onPressed: () => _modalEnviarParaGerirCiclo(s),
                                                      ),
                                                      const SizedBox(width: 4),
                                                    ],
                                                    OutlinedButton.icon(
                                                      style: OutlinedButton.styleFrom(
                                                        side: BorderSide(color: corCianoEletrico.withOpacity(0.6), width: 1),
                                                        foregroundColor: corCianoEletrico,
                                                        visualDensity: VisualDensity.compact,
                                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                      ),
                                                      icon: const Icon(Icons.receipt_long, size: 14),
                                                      label: const Text('Recibo PDF', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                                      onPressed: () => _gerarDocDiretoDoServico(s, 'RECIBO'),
                                                    ),
                                                    const SizedBox(width: 4),
                                                    if (!emReceber)
                                                      OutlinedButton.icon(
                                                        style: OutlinedButton.styleFrom(
                                                          side: BorderSide(color: fat ? Colors.amberAccent : corVerdeWhats, width: 1),
                                                          foregroundColor: fat ? Colors.amberAccent : corVerdeWhats,
                                                          visualDensity: VisualDensity.compact,
                                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                        ),
                                                        icon: Icon(fat ? Icons.undo : Icons.check_circle, size: 13),
                                                        label: Text(fat ? 'Reverter' : 'Faturar', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 10)),
                                                        onPressed: () => _alternarStatusFaturado(s),
                                                      ),
                                                    const SizedBox(width: 6),
                                                    Container(
                                                      height: 26,
                                                      width: 26,
                                                      decoration: BoxDecoration(
                                                        borderRadius: BorderRadius.circular(6),
                                                        border: Border.all(color: Colors.redAccent.withOpacity(0.5), width: 1),
                                                      ),
                                                      child: IconButton(
                                                        padding: EdgeInsets.zero,
                                                        icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 15),
                                                        tooltip: 'Excluir',
                                                        onPressed: () => _confirmarExclusaoServico(s['id'], s),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  }),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}