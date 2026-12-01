// ============================================================================
// ARQUIVO: FATURAMENTO NA NUVEM, INTEGRAÇÃO LIMPA COM O CICLO DE O.S.
// lib/modulo_financeiro.dart
// ============================================================================

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'app_base.dart';
import 'models/os_model.dart';
import 'modulo_documentos.dart';
import 'servico_licenca_bugs.dart';

export 'modulo_documentos.dart';
export 'modulo_cadastros.dart';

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
  String _aba = 'Pendente';
  String _filtroPesquisa = '';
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
    final desc = (s['descricao'] ?? '').toString();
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
      if (id != null &&
          !id.toString().startsWith('os_') &&
          !_processadosLimpeza.contains(id) &&
          (s['status'] == 'Faturado' || s['status'] == 'Quitado' || s['status'].toString().startsWith('Faturado')) &&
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

  void _modalDetalhesServicoCompleto(Map<String, dynamic> s) {
    final num qtd = s['quantidade'] is num ? s['quantidade'] : 1;
    final num unit = s['valor_unitario'] is num ? s['valor_unitario'] : 0;
    final total = qtd * unit;
    final fmtMoeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final numOS = _extrairNumeroOS(s);
    final String stAtual = (s['status'] ?? 'Pendente').toString().trim();
    final bool fat = stAtual == 'Faturado' || stAtual == 'Quitado' || stAtual.startsWith('Faturado');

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
                  child: Text(
                    (s['descricao'] ?? '').toString().replaceAll(" | ", "\n• "),
                    style: const TextStyle(fontSize: 12.5, color: corTextoClaro),
                  ),
                ),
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
                    if (!fat) ...[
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

  /// Botão único periférico: devolve SOMENTE para Gerir Ciclo de O.S. e remove do faturamento sem duplicar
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
                        // 1. Devolve a mesma O.S. para Gerir Ciclo de O.S. (ou cria 1 se era trabalho avulso sem O.S.)
                        final dynamic idOSOrigem = servico['id_os_origem'];
                        if (idOSOrigem != null || numOS.isNotEmpty) {
                          final numLimpo = numOS.replaceAll(RegExp(r'[^\d]'), '');
                          dynamic idAlvo = idOSOrigem;
                          if (idAlvo == null && numLimpo.isNotEmpty) {
                            final busca = await supabase
                                .from('ordens_servico')
                                .select('id')
                                .ilike('numero_os', '%$numLimpo%')
                                .limit(1);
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
                              'descricao_problema': servico['descricao'] ?? '',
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
                            'descricao_problema': servico['descricao'] ?? '',
                            'tecnico_designado': servico['tecnico'] ?? 'escritorio',
                            'prioridade': 'Normal',
                            'status': CicloOSStatus.aguardandoEscritorio,
                            'data_abertura': DateFormat('dd/MM/yyyy • HH:mm').format(DateTime.now()),
                            'observacao_tecnico': "[DEVOLVIDO DO FATURAMENTO]: $motivo",
                            'visualizado_pelo_tecnico': false,
                          });
                        }

                        // 2. Remove do Faturamento (servicos) sem duplicar
                        if (servico['id'] != null && !servico['id'].toString().startsWith('os_')) {
                          await supabase.from('servicos').delete().eq('id', servico['id']);
                        }
                        if (numOS.isNotEmpty) {
                          try {
                            final relacionados = await supabase
                                .from('servicos')
                                .select('id, status')
                                .ilike('descricao', '%$numOS%');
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
                            SnackBar(backgroundColor: Colors.orange.shade800, content: Text('↩️ Item removido do Faturamento e enviado para Gerir Ciclo de O.S.!')),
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
  }) async {
    final numOS = _extrairNumeroOS(servico);
    final isOS = servico['id'].toString().startsWith('os_');

    if (isOS) {
      dynamic idExistente;
      if (numOS.isNotEmpty) {
        final busca = await supabase
            .from('servicos')
            .select('id, status')
            .ilike('descricao', '%$numOS%')
            .limit(1);
        if (busca.isNotEmpty) idExistente = busca.first['id'];
      }

      if (idExistente != null) {
        await supabase.from('servicos').update({
          'cliente': servico['cliente'],
          'telefone': servico['telefone'] ?? '',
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
          'telefone': servico['telefone'] ?? '',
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
    final num valorTotalOriginal = servico['valor_unitario'] is num ? servico['valor_unitario'] : 0;
    final List<ItemServico> itens = _converterDescricaoEmItens(servico['descricao']?.toString() ?? '', valorTotalOriginal);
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
                              final novaDescricao = _formatarItensEmDescricao(itens);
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

  Future<void> _confirmarFaturamentoComTipo(Map<String, dynamic> servico, String tipo) async {
    final num qtdChk = servico['quantidade'] is num ? servico['quantidade'] : 1;
    final num valChk = servico['valor_unitario'] is num ? servico['valor_unitario'] : 0;
    final double totalChk = (qtdChk * valChk).toDouble();
    if (totalChk <= 0) {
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
    final novoStatus = tipo == 'Nota Fiscal' ? 'Faturado (NF)' : 'Faturado (Recibo)';

    try {
      await _salvarOuAtualizarServicoDeOS(
        servico: servico,
        novaDescricao: (servico['descricao'] ?? '').toString(),
        totalAtualizado: totalChk,
        novoStatusServico: novoStatus,
        novoStatusOS: CicloOSStatus.faturada,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          backgroundColor: corVerdeWhats,
          content: Text('✅ Serviço faturado via $tipo com sucesso! Movido para Faturados.'),
          duration: const Duration(seconds: 2),
        ));

        if (tipo == 'Recibo') {
          _gerarDocDiretoDoServico(servico, 'RECIBO');
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao faturar: $e')));
      }
    }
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
          content: Text('Deseja retornar este serviço de "${servico['cliente']}" para a lista de pendentes a faturar?'),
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
          await supabase.from('servicos').update({
            'status': 'Pendente',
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

    final num qtdChk = servico['quantidade'] is num ? servico['quantidade'] : 1;
    final num valChk = servico['valor_unitario'] is num ? servico['valor_unitario'] : 0;
    if ((qtdChk * valChk) <= 0) {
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

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corVerdeWhats, width: 1.5)),
        title: const Row(
          children: [
            Icon(Icons.check_circle_outline_rounded, color: corVerdeWhats, size: 24),
            SizedBox(width: 8),
            Expanded(child: Text('Como deseja Faturar?', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold))),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("Cliente: ${servico['cliente'] ?? ''}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: corCianoSuave)),
            const SizedBox(height: 12),
            const Text('Selecione o formato de faturamento:', style: TextStyle(color: Colors.grey, fontSize: 12)),
            const SizedBox(height: 10),
            InkWell(
              onTap: () async {
                Navigator.pop(ctx);
                await _confirmarFaturamentoComTipo(servico, 'Recibo');
              },
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                decoration: BoxDecoration(
                  color: corCianoEletrico.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: corCianoEletrico.withOpacity(0.6)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.receipt_long_rounded, color: corCianoEletrico, size: 22),
                    SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('🧾 Faturar via Recibo', style: TextStyle(color: corCianoEletrico, fontWeight: FontWeight.bold, fontSize: 13)),
                          Text('Move para Faturados e gera o recibo quitado', style: TextStyle(color: Colors.grey, fontSize: 10.5)),
                        ],
                      ),
                    ),
                    Icon(Icons.arrow_forward_ios, color: corCianoSuave, size: 13),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            InkWell(
              onTap: () async {
                Navigator.pop(ctx);
                await _confirmarFaturamentoComTipo(servico, 'Nota Fiscal');
              },
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.amberAccent.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.amberAccent.withOpacity(0.6)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.description_rounded, color: Colors.amberAccent, size: 22),
                    SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('📄 Faturar via Nota Fiscal', style: TextStyle(color: Colors.amberAccent, fontWeight: FontWeight.bold, fontSize: 13)),
                          Text('Move para Faturados até a emissão da NF', style: TextStyle(color: Colors.grey, fontSize: 10.5)),
                        ],
                      ),
                    ),
                    Icon(Icons.arrow_forward_ios, color: Colors.amberAccent, size: 13),
                  ],
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
        ],
      ),
    );
  }

  void _modalRelatorioConsolidadoDetalhado(List<Map<String, dynamic>> todosServicos) {
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    double totalPendente = 0.0;
    int qtdPendentes = 0;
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
      } else {
        totalPendente += total;
        qtdPendentes++;
      }
    }

    final double totalGeral = totalPendente + totalFaturado;
    final int qtdTotal = qtdPendentes + qtdFaturados;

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
              const Text('Resumo detalhado de todos os valores e serviços da nuvem:', style: TextStyle(fontSize: 12, color: Colors.grey)),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0x26FFC107),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.amberAccent.withAlpha(90)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text("🟡 SERVIÇOS PENDENTES", style: TextStyle(color: Colors.amberAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                      Text("$qtdPendentes serviço(s) a faturar", style: const TextStyle(color: Colors.grey, fontSize: 10.5)),
                    ]),
                    Text(moeda.format(totalPendente), style: const TextStyle(color: Colors.amberAccent, fontSize: 14, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0x2625D366),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: corVerdeWhats.withAlpha(90)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text("✅ SERVIÇOS FATURADOS", style: TextStyle(color: corVerdeWhats, fontSize: 11, fontWeight: FontWeight.bold)),
                      Text("$qtdFaturados serviço(s) quitados", style: const TextStyle(color: Colors.grey, fontSize: 10.5)),
                    ]),
                    Text(moeda.format(totalFaturado), style: const TextStyle(color: corVerdeWhats, fontSize: 14, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0x2600D4FF),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: corCianoEletrico, width: 1.5),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text("🔵 MONTANTE GERAL TOTAL", style: TextStyle(color: corCianoEletrico, fontSize: 11.5, fontWeight: FontWeight.bold)),
                      Text("Total: $qtdTotal serviço(s)", style: const TextStyle(color: corTextoClaro, fontSize: 11)),
                    ]),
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
                subtitle: const Text("Apenas serviços aguardando faturamento", style: TextStyle(fontSize: 11, color: Colors.grey)),
                onTap: () {
                  Navigator.pop(ctx);
                  _gerarRelatorioPdf('A Faturar (Pendentes)', todosServicos.where((s) => s['status'] != 'Faturado' && s['status'] != 'Quitado' && !s['status'].toString().startsWith('Faturado')).toList());
                },
              ),
              ListTile(
                dense: true,
                leading: const CircleAvatar(backgroundColor: Color(0x3325D366), child: Icon(Icons.check_circle, color: corVerdeWhats, size: 20)),
                title: const Text("Relatório de Faturados (Quitados)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro)),
                subtitle: const Text("Apenas serviços já recebidos", style: TextStyle(fontSize: 11, color: Colors.grey)),
                onTap: () {
                  Navigator.pop(ctx);
                  _gerarRelatorioPdf('Faturados', todosServicos.where((s) => s['status'] == 'Faturado' || s['status'] == 'Quitado' || s['status'].toString().startsWith('Faturado')).toList());
                },
              ),
              ListTile(
                dense: true,
                leading: const CircleAvatar(backgroundColor: Color(0x3300D4FF), child: Icon(Icons.analytics_rounded, color: corCianoEletrico, size: 20)),
                title: const Text("Relatório Completo (Valores Separados e Total)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro)),
                subtitle: const Text("Montante Pendente + Montante Faturado + Geral", style: TextStyle(fontSize: 11, color: Colors.grey)),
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
      final f = await PdfEngine.gerarRelatorioFaturamentoPdf(tipoRelatorio: tipo, servicos: lista);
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
      tipoDoc: tipoDoc,
      cliente: clienteObj,
      destaque: tipoDoc == 'ORÇAMENTO' ? 'ORÇAMENTO DE PRESTAÇÃO DE SERVIÇOS' : 'RECIBO DE PAGAMENTO QUITADO',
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
          const BannerOSPrime(subtituloTela: 'Faturamento', exibirBotaoVoltar: true),
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _streamServicos,
              builder: (context, snapServicos) {
                return StreamBuilder<List<Map<String, dynamic>>>(
                  stream: _streamOS,
                  builder: (context, snapOS) {
                    final listaServicos = snapServicos.data ?? [];
                    final listaOS = snapOS.data ?? [];

                    // Somente O.S. despachadas para Faturamento (nunca puxa Aguardando Escritório!)
                    final osNoFaturamento = listaOS.where((o) {
                      final st = (o['status'] ?? '').toString().trim().toLowerCase();
                      if (st.contains('cancel') || st.contains('exclu')) return false;
                      return st == 'aguardando faturamento' || st == 'faturada' || st == 'faturado';
                    }).toList();

                    final List<Map<String, dynamic>> todos = List.from(listaServicos);

                    for (var o in osNoFaturamento) {
                      final numOS = (o['numero_os'] ?? '').toString().trim();
                      if (numOS.isNotEmpty) {
                        final bool jaExiste = todos.any((s) => (s['descricao'] ?? '').toString().contains(numOS));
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
                          : "[OS #$numOS] ${sec.solicitacaoInicial}${(o['observacao_tecnico'] != null && o['observacao_tecnico'].toString().isNotEmpty) ? ' | Laudo: ${o['observacao_tecnico']}' : ''}".trim();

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
                    double totalFaturado = 0.0;
                    for (var s in todos) {
                      final num qtd = s['quantidade'] is num ? s['quantidade'] : 1;
                      final num val = s['valor_unitario'] is num ? s['valor_unitario'] : 0;
                      final t = qtd * val;
                      final st = (s['status'] ?? '').toString().trim();
                      if (st == 'Faturado' || st == 'Quitado' || st.startsWith('Faturado')) {
                        totalFaturado += t;
                      } else {
                        totalPendente += t;
                      }
                    }

                    final listaFiltrada = todos.where((s) {
                      final st = (s['status'] ?? 'Pendente').toString().trim();
                      final bool isQuitado = st == 'Faturado' || st == 'Quitado' || st.startsWith('Faturado');

                      if (_aba == 'Pendente') {
                        if (isQuitado) return false;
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
                    final bool selFaturado = _aba == 'Faturado';

                    return Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  onTap: () => setState(() => _aba = 'Pendente'),
                                  borderRadius: BorderRadius.circular(10),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 200),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: selPendente ? const Color(0x3DFFC107) : const Color(0x14FFC107),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: selPendente ? Colors.amberAccent : Colors.amberAccent.withOpacity(0.3),
                                        width: selPendente ? 2.0 : 1.0,
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              "A FATURAR",
                                              style: TextStyle(
                                                color: selPendente ? Colors.amberAccent : Colors.amberAccent.withOpacity(0.7),
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            if (selPendente) const Icon(Icons.check_circle, size: 12, color: Colors.amberAccent),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          moeda.format(totalPendente),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.amberAccent,
                                            fontSize: 13.5,
                                            fontWeight: selPendente ? FontWeight.bold : FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: InkWell(
                                  onTap: () => setState(() => _aba = 'Faturado'),
                                  borderRadius: BorderRadius.circular(10),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 200),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: selFaturado ? const Color(0x3D25D366) : const Color(0x1425D366),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: selFaturado ? corVerdeWhats : corVerdeWhats.withOpacity(0.3),
                                        width: selFaturado ? 2.0 : 1.0,
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              "FATURADO",
                                              style: TextStyle(
                                                color: selFaturado ? corVerdeWhats : corVerdeWhats.withOpacity(0.7),
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            if (selFaturado) const Icon(Icons.check_circle, size: 12, color: corVerdeWhats),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          moeda.format(totalFaturado),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: corVerdeWhats,
                                            fontSize: 13.5,
                                            fontWeight: selFaturado ? FontWeight.bold : FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  side: const BorderSide(color: corCianoEletrico),
                                  foregroundColor: corCianoEletrico,
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                icon: _gerandoRelatorio
                                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: corCianoEletrico, strokeWidth: 2))
                                    : const Icon(Icons.print, size: 16),
                                label: const Text('Relatório', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                onPressed: _gerandoRelatorio ? null : () => _escolherEGerarRelatorio(todos),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                          child: TextField(
                            decoration: const InputDecoration(
                              hintText: 'Filtrar por cliente, técnico ou O.S...',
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
                                    final String tecnico = s['tecnico']?.toString() ?? 'Escritório';
                                    final String numOS = _extrairNumeroOS(s);

                                    Color corBadge = Colors.amberAccent;
                                    if (stAtual == 'Emitir Recibo') corBadge = corCianoEletrico;
                                    if (stAtual == 'Aguardando Parcela') corBadge = Colors.orangeAccent;
                                    if (fat) corBadge = corVerdeWhats;

                                    return Card(
                                      margin: const EdgeInsets.only(bottom: 8),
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
                                                      semPreco ? 'Aguardando Valor' : moeda.format(totalValor),
                                                      style: TextStyle(fontWeight: FontWeight.bold, color: semPreco ? Colors.amberAccent : (fat ? corVerdeWhats : corCianoEletrico), fontSize: 14),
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
                                                        stAtual.toUpperCase(),
                                                        style: TextStyle(color: corBadge, fontSize: 9, fontWeight: FontWeight.bold),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ]),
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
                                                  (s['descricao'] ?? '').toString().replaceAll(' | ', '\n• '),
                                                  style: const TextStyle(fontSize: 12, color: corTextoClaro),
                                                ),
                                              ),
                                              const Divider(height: 12),
                                              SingleChildScrollView(
                                                scrollDirection: Axis.horizontal,
                                                child: Row(
                                                  children: [
                                                    if (!fat) ...[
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
                                                    Container(
                                                      height: 26,
                                                      decoration: BoxDecoration(
                                                        borderRadius: BorderRadius.circular(6),
                                                        border: Border.all(color: corCianoEletrico.withOpacity(0.6), width: 1),
                                                      ),
                                                      child: PopupMenuButton<String>(
                                                        tooltip: 'Gerar PDF',
                                                        padding: EdgeInsets.zero,
                                                        icon: const Icon(Icons.picture_as_pdf, color: corCianoEletrico, size: 15),
                                                        onSelected: (tipo) => _gerarDocDiretoDoServico(s, tipo),
                                                        itemBuilder: (_) => const [
                                                          PopupMenuItem(value: 'ORÇAMENTO', child: Text('Gerar Orçamento PDF')),
                                                          PopupMenuItem(value: 'RECIBO', child: Text('Gerar Recibo PDF')),
                                                        ],
                                                      ),
                                                    ),
                                                    const SizedBox(width: 4),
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