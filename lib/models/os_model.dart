import '../servico_licenca_bugs.dart';
import '../app_base.dart';
import 'dart:convert';
import '../universal_io.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CicloOSStatus {
  static const String aguardandoEscritorio = 'Aguardando Escritório';
  static const String pendenteRua = 'Pendente';
  static const String emAndamentoRua = 'Em Andamento';
  static const String emBancada = 'Em Reparo de Bancada';
  static const String emExecucaoParalela = 'Bancada + Rua';
  static const String executadoParcial = 'Executado Parcial';
  static const String aguardandoOrcamento = 'Aguardando Orçamento';
  static const String aguardandoFaturamento = 'Aguardando Faturamento';
  static const String faturada = 'Faturada';
  static const String cancelada = 'Cancelada';
}

class ItemEscopoExecucao {
  String descricao;
  bool concluido;
  String dataConclusao;
  String tecnicoConclusao;

  ItemEscopoExecucao({
    required this.descricao,
    this.concluido = false,
    this.dataConclusao = '',
    this.tecnicoConclusao = '',
  });

  String formatarParaTexto() {
    final dLimpa = descricao.trim();
    if (concluido) {
      final info = [
        if (dataConclusao.isNotEmpty) dataConclusao,
        if (tecnicoConclusao.isNotEmpty) tecnicoConclusao,
      ].join(' - ');
      return '[x] $dLimpa${info.isNotEmpty ? " (Executado: $info)" : ""}';
    }
    return '[ ] $dLimpa';
  }

  factory ItemEscopoExecucao.deTexto(String linha) {
    var txt = linha.trim();
    if (txt.startsWith('•')) txt = txt.substring(1).trim();
    if (txt.startsWith('-')) txt = txt.substring(1).trim();

    bool conc = false;
    String dt = '';
    String tec = '';

    if (txt.startsWith('[x]') || txt.startsWith('[X]')) {
      conc = true;
      txt = txt.substring(3).trim();
    } else if (txt.startsWith('[ ]')) {
      conc = false;
      txt = txt.substring(3).trim();
    }

    final regInfo = RegExp(r'\(Executado:\s*([^)]*)\)', caseSensitive: false);
    final m = regInfo.firstMatch(txt);
    if (m != null) {
      final partes = (m.group(1) ?? '').split('-');
      if (partes.isNotEmpty) dt = partes[0].trim();
      if (partes.length > 1) tec = partes[1].trim();
      txt = txt.replaceAll(regInfo, '').trim();
    }

    return ItemEscopoExecucao(
      descricao: txt,
      concluido: conc,
      dataConclusao: dt,
      tecnicoConclusao: tec,
    );
  }
}

class SecoesDescricaoOS {
  final String solicitacaoInicial;
  final List<String> itensPecas;
  final List<ItemEscopoExecucao> itensEstruturados;
  final String etapaTitulo;
  final String etapaCorpo;

  const SecoesDescricaoOS({
    required this.solicitacaoInicial,
    this.itensPecas = const [],
    this.itensEstruturados = const [],
    required this.etapaTitulo,
    required this.etapaCorpo,
  });

  int get totalItens => itensEstruturados.length;
  int get totalConcluidos => itensEstruturados.where((i) => i.concluido).length;
  int get totalPendentes => totalItens - totalConcluidos;
  bool get todosConcluidos => totalItens > 0 && totalPendentes == 0;
}

class FrentesParalelasOS {
  final bool temFrenteBancada;
  final String statusBancada; // ATIVA | CONCLUIDA | PARCIAL
  final String tecBancada;
  final String escopoBancada;
  final List<ItemEscopoExecucao> itensBancada;

  final bool temFrenteRua;
  final String statusRua; // PENDENTE | ANDAMENTO | CONCLUIDA | PARCIAL
  final String tecRua;
  final String prioridadeRua;
  final String escopoRua;
  final List<ItemEscopoExecucao> itensRua;

  const FrentesParalelasOS({
    this.temFrenteBancada = false,
    this.statusBancada = '',
    this.tecBancada = '',
    this.escopoBancada = '',
    this.itensBancada = const [],
    this.temFrenteRua = false,
    this.statusRua = '',
    this.tecRua = '',
    this.prioridadeRua = 'Normal',
    this.escopoRua = '',
    this.itensRua = const [],
  });

  bool get temFrentesParalelas => temFrenteBancada || temFrenteRua;
  bool get bancadaAtiva => temFrenteBancada && statusBancada != 'CONCLUIDA';
  bool get bancadaConcluida => temFrenteBancada && statusBancada == 'CONCLUIDA';
  bool get ruaAtiva => temFrenteRua && statusRua != 'CONCLUIDA';
  bool get ruaPendente => temFrenteRua && statusRua == 'PENDENTE';
  bool get ruaAndamento => temFrenteRua && statusRua == 'ANDAMENTO';
  bool get ruaConcluida => temFrenteRua && statusRua == 'CONCLUIDA';

  int get totalItensGeral => itensBancada.length + itensRua.length;
  int get totalConcluidosGeral =>
      itensBancada.where((i) => i.concluido).length +
      itensRua.where((i) => i.concluido).length;
  int get totalPendentesGeral => totalItensGeral - totalConcluidosGeral;
  bool get todosItensGeralConcluidos => totalItensGeral > 0 && totalPendentesGeral == 0;
}

class CicloOSHelper {
  /// Limpeza RÍGIDA universal de qualquer tag técnica JSON e mensagens automáticas
  static String limparObservacaoTecnico(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    String s = raw
        .replaceAll(RegExp(r'\[ORC_CLOUD\][\s\S]*?\[/ORC_CLOUD\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[FIN_JSON\][\s\S]*?\[/FIN_JSON\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[CAD_EXTRA\][\s\S]*?\[/CAD_EXTRA\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[SEG_MASTER\][\s\S]*?\[/SEG_MASTER\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[CFG_FISCAL\][\s\S]*?\[/CFG_FISCAL\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[PERM\][\s\S]*?\[/PERM\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[HIST_LOCAL\][\s\S]*?\[/HIST_LOCAL\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[AG_JSON\][\s\S]*?\[/AG_JSON\]', caseSensitive: false), '');

    // Remove qualquer JSON vazado sem tag de fechamento (ex: {"id":..., "cliente_nome":...})
    s = s.replaceAll(RegExp(r'\{"[a-zA-Z0-9_-]+"\s*:[\s\S]*', caseSensitive: false), '');

    // Remove mensagens automáticas de sistema de despacho / torre / orçamento
    s = s
        .replaceAll(RegExp(r'\[(?:ORÇAMENTO APROVADO|ORCAMENTO APROVADO|ORÇAMENTO SALVO|ORCAMENTO SALVO|ORÇAMENTO DIRETO APROVADO)[^\]]*\][:\s-]*(?:Pronto para despacho na Torre de Controle\.?)?', caseSensitive: false), '')
        .replaceAll(RegExp(r'Pronto para despacho na Torre de Controle\.?', caseSensitive: false), '')
        .replaceAll(RegExp(r'Aguardando aprovação\.?', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[(?:Obs\.?\s*Torre|TORRE|ADMIN|DEVOLVIDO|MOTIVO|RETORNO|PENDÊNCIA|AGUARDANDO|MSG|MENSAGEM)[^\]]*\][:\s-]*', caseSensitive: false), '')
        .replaceAll(RegExp(r'^\s*[-:•]\s*'), '')
        .trim();

    return s;
  }

  /// Remove qualquer referência monetária (R$) para visão de técnicos
  static String ocultarValoresParaTecnico(String texto) {
    if (texto.trim().isEmpty) return '';
    var limpo = limparObservacaoTecnico(texto);
    limpo = limpo.replaceAll(RegExp(r'\(\s*R\$\s*[\d\.,]+\s*\)', caseSensitive: false), '');
    limpo = limpo.replaceAll(
      RegExp(r'•?\s*(?:Unit(?:ário)?|Subtotal|Total(?:\s+Geral)?|Valor(?:\s+Unit\.?)?)\s*:\s*R?\$?\s*[\d\.,]+', caseSensitive: false),
      '',
    );
    limpo = limpo.replaceAll(RegExp(r'R\$\s*[\d\.,]+', caseSensitive: false), '');
    limpo = limpo.replaceAll(RegExp(r'[ \t]{2,}'), ' ');
    limpo = limpo.replaceAll(RegExp(r'\s+\|\s+'), ' | ');
    limpo = limpo.replaceAll(RegExp(r'\s+•\s*(\r?\n|$)'), '\n');
    return limpo.trim();
  }

  /// Preserva tags tecnicas ocultas ([ORC_CLOUD], [AG_JSON]) ao reconstruir descricao_problema
  static String preservarTagsOcultas(String descricaoOriginal, String novaDescricao) {
    final buf = StringBuffer(novaDescricao.trim());
    for (final reg in [
      RegExp(r'\[ORC_CLOUD\][\s\S]*?\[/ORC_CLOUD\]', caseSensitive: false),
      RegExp(r'\[AG_JSON\][\s\S]*?\[/AG_JSON\]', caseSensitive: false),
    ]) {
      final m = reg.firstMatch(descricaoOriginal);
      if (m != null) {
        final tag = m.group(0)!.trim();
        if (!novaDescricao.contains(tag)) {
          if (buf.isNotEmpty) buf.writeln('\n');
          buf.write(tag);
        }
      }
    }
    return buf.toString().trim();
  }

    static String _removerBlocosParalelos(String txt) {
    var limpo = txt;
    limpo = limpo.replaceAll(RegExp(r'=== FRENTE BANCADA [\s\S]*?=== FIM FRENTE BANCADA ===', caseSensitive: false), '');
    limpo = limpo.replaceAll(RegExp(r'=== FRENTE RUA [\s\S]*?=== FIM FRENTE RUA ===', caseSensitive: false), '');
    return limpo.trim();
  }

  /// Lê os blocos de Bancada e Rua com seus respectivos itens e status de execução
  static FrentesParalelasOS parsearFrentesParalelas(String descricaoCompleta, {bool ocultarValores = false}) {
    var txt = descricaoCompleta;
    if (ocultarValores) {
      txt = ocultarValoresParaTecnico(txt);
    } else {
      txt = limparObservacaoTecnico(txt);
    }

    bool temB = false;
    String stB = '';
    String tecB = '';
    String escB = '';
    final List<ItemEscopoExecucao> itensB = [];

    final regB = RegExp(r'=== FRENTE BANCADA \[([A-Z]+)\](?:\s*\|\s*TEC:([^=\n]*))?===\r?\n?([\s\S]*?)\r?\n?=== FIM FRENTE BANCADA ===', caseSensitive: false);
    final mB = regB.firstMatch(txt);
    if (mB != null) {
      temB = true;
      stB = (mB.group(1) ?? 'ATIVA').trim().toUpperCase();
      tecB = (mB.group(2) ?? '').trim().toLowerCase();
      escB = (mB.group(3) ?? '').trim();
      for (final linha in escB.split('\n')) {
        final l = linha.trim();
        if (l.startsWith('•') || l.startsWith('-') || l.startsWith('[x]') || l.startsWith('[ ]')) {
          itensB.add(ItemEscopoExecucao.deTexto(l));
        }
      }
    }

    bool temR = false;
    String stR = '';
    String tecR = '';
    String prioR = 'Normal';
    String escR = '';
    final List<ItemEscopoExecucao> itensR = [];

    final regR = RegExp(r'=== FRENTE RUA \[([A-Z]+)\](?:\s*\|\s*TEC:([^|\n=]*))?(?:\s*\|\s*PRIO:([^=\n]*))?===\r?\n?([\s\S]*?)\r?\n?=== FIM FRENTE RUA ===', caseSensitive: false);
    final mR = regR.firstMatch(txt);
    if (mR != null) {
      temR = true;
      stR = (mR.group(1) ?? 'PENDENTE').trim().toUpperCase();
      tecR = (mR.group(2) ?? '').trim().toLowerCase();
      prioR = (mR.group(3) ?? 'Normal').trim();
      if (prioR.isEmpty) prioR = 'Normal';
      escR = (mR.group(4) ?? '').trim();
      for (final linha in escR.split('\n')) {
        final l = linha.trim();
        if (l.startsWith('•') || l.startsWith('-') || l.startsWith('[x]') || l.startsWith('[ ]')) {
          itensR.add(ItemEscopoExecucao.deTexto(l));
        }
      }
    }

    return FrentesParalelasOS(
      temFrenteBancada: temB,
      statusBancada: stB,
      tecBancada: tecB,
      escopoBancada: escB,
      itensBancada: itensB,
      temFrenteRua: temR,
      statusRua: stR,
      tecRua: tecR,
      prioridadeRua: prioR,
      escopoRua: escR,
      itensRua: itensR,
    );
  }

  /// Extrai Solicitação, Peças/Serviços (DEDUPLICADOS) e Etapa Atual
  static SecoesDescricaoOS parsearDescricao(String descricaoCompleta, {bool ocultarValores = false}) {
    var txt = _removerBlocosParalelos(descricaoCompleta).replaceAll(RegExp(r'\[AG_JSON\][\s\S]*?\[/AG_JSON\]', caseSensitive: false), '').trim();
    if (ocultarValores) {
      txt = ocultarValoresParaTecnico(txt);
    } else {
      txt = limparObservacaoTecnico(txt);
    }

    const marcadorEtapa = '=== ETAPA ATUAL:';
    const marcadorInicial = '[SOLICITAÇÃO INICIAL]';
    const marcadorPecas = '[PEÇAS / SERVIÇOS]';

    String partePrincipal = txt;
    String tituloEtapa = '';
    String corpoEtapa = '';

    if (txt.contains(marcadorEtapa)) {
      final idx = txt.indexOf(marcadorEtapa);
      partePrincipal = txt.substring(0, idx).trim();
      final resto = txt.substring(idx + marcadorEtapa.length);
      final fimLinha = resto.indexOf('===');
      if (fimLinha != -1) {
        tituloEtapa = resto.substring(0, fimLinha).trim();
        corpoEtapa = resto.substring(fimLinha + 3).trim();
      } else {
        final linhas = resto.split('\n');
        tituloEtapa = linhas.first.replaceAll('=', '').trim();
        corpoEtapa = linhas.skip(1).join('\n').trim();
      }
    }

    final List<String> pecas = [];
    final List<ItemEscopoExecucao> itensEst = [];
    final Set<String> chavesVistas = {};

    if (partePrincipal.contains(marcadorPecas)) {
      final idxP = partePrincipal.indexOf(marcadorPecas);
      final blocoPecas = partePrincipal.substring(idxP + marcadorPecas.length).trim();
      partePrincipal = partePrincipal.substring(0, idxP).trim();

      for (final linha in blocoPecas.split('\n')) {
        var item = linha.trim();
        if (item.isEmpty) continue;
        if (item.startsWith('•') || item.startsWith('-')) item = item.substring(1).trim();
        final chv = item.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
        // DEDUPLICAÇÃO INTELIGENTE
        if (chavesVistas.add(chv)) {
          pecas.add(item);
          itensEst.add(ItemEscopoExecucao.deTexto(item));
        }
      }
    }

    if (partePrincipal.startsWith(marcadorInicial)) {
      partePrincipal = partePrincipal.substring(marcadorInicial.length).trim();
    }

    return SecoesDescricaoOS(
      solicitacaoInicial: partePrincipal,
      itensPecas: pecas,
      itensEstruturados: itensEst,
      etapaTitulo: tituloEtapa,
      etapaCorpo: corpoEtapa,
    );
  }

  /// Monta descrição estruturada completa com deduplicação de itens
  static String montarDescricaoEstruturada({
    required String solicitacaoInicial,
    List<String> itensPecas = const [],
    String? etapaTitulo,
    String? etapaCorpo,
  }) {
    final buf = StringBuffer();
    final solLimpa = solicitacaoInicial.trim();
    if (solLimpa.isNotEmpty) {
      buf.writeln('[SOLICITAÇÃO INICIAL]');
      buf.writeln(solLimpa);
    }

    final Set<String> chaves = {};
    final List<String> unicos = [];
    for (final p in itensPecas) {
      final limpo = ocultarValoresParaTecnico(p).trim();
      if (limpo.isEmpty) continue;
      final chv = limpo.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      if (chaves.add(chv)) {
        unicos.add(limpo);
      }
    }

    if (unicos.isNotEmpty) {
      if (buf.isNotEmpty) buf.writeln();
      buf.writeln('[PEÇAS / SERVIÇOS]');
      for (final p in unicos) {
        buf.writeln('• $p');
      }
    }

    if (etapaTitulo != null && etapaTitulo.trim().isNotEmpty && etapaCorpo != null && etapaCorpo.trim().isNotEmpty) {
      if (buf.isNotEmpty) buf.writeln();
      buf.writeln('=== ETAPA ATUAL: ${etapaTitulo.trim().toUpperCase()} ===');
      buf.writeln(ocultarValoresParaTecnico(etapaCorpo).trim());
    }

    return buf.toString().trim();
  }

  /// Monta descrição para despacho simultâneo (Bancada + Rua) preservando status dos itens
  static String montarDescricaoDespacho({
    required String descricaoAtual,
    required String etapaTitulo,
    required String instrucoes,
    List<String> itensEscopoSemValor = const [],
  }) {
    final sec = parsearDescricao(descricaoAtual);
    var baseOriginal = sec.solicitacaoInicial.trim();

    final idxLegado = baseOriginal.indexOf('\n\n⚠️ [ESCRITÓRIO ->');
    if (idxLegado > 0) {
      baseOriginal = baseOriginal.substring(0, idxLegado).trim();
    }
    final idxLegadoOrc = baseOriginal.indexOf('\n\n⚠️ [CORREÇÃO DE ORÇAMENTO]');
    if (idxLegadoOrc > 0) {
      baseOriginal = baseOriginal.substring(0, idxLegadoOrc).trim();
    }

    final etapaBuf = StringBuffer();
    if (itensEscopoSemValor.isNotEmpty) {
      etapaBuf.writeln('Escopo desta etapa:');
      for (final item in itensEscopoSemValor) {
        final itemLimpo = ocultarValoresParaTecnico(item).trim();
        if (itemLimpo.isNotEmpty) {
          etapaBuf.writeln('• $itemLimpo');
        }
      }
    }
    if (instrucoes.trim().isNotEmpty) {
      etapaBuf.writeln('Instruções: ${ocultarValoresParaTecnico(instrucoes).trim()}');
    }

    return montarDescricaoEstruturada(
      solicitacaoInicial: baseOriginal,
      itensPecas: sec.itensPecas,
      etapaTitulo: etapaTitulo,
      etapaCorpo: etapaBuf.toString().trim(),
    );
  }
  static String montarDescricaoParalela({
    required String descricaoAtual,
    required String tecBancada,
    required List<String> itensBancada,
    required String instrucoesBancada,
    required String tecRua,
    required String prioridadeRua,
    required List<String> itensRua,
    required String instrucoesRua,
    String statusBancada = 'ATIVA',
    String statusRua = 'PENDENTE',
  }) {
    final sec = parsearDescricao(descricaoAtual);
    final baseOriginal = sec.solicitacaoInicial.trim();

    final escB = StringBuffer();
    if (itensBancada.isNotEmpty) {
      escB.writeln('Escopo Bancada:');
      for (final item in itensBancada) {
        final l = ocultarValoresParaTecnico(item).trim();
        if (l.isNotEmpty) escB.writeln('• $l');
      }
    }
    if (instrucoesBancada.trim().isNotEmpty) {
      escB.writeln('Instruções: ${ocultarValoresParaTecnico(instrucoesBancada).trim()}');
    }

    final escR = StringBuffer();
    if (itensRua.isNotEmpty) {
      escR.writeln('Escopo Rua:');
      for (final item in itensRua) {
        final l = ocultarValoresParaTecnico(item).trim();
        if (l.isNotEmpty) escR.writeln('• $l');
      }
    }
    if (instrucoesRua.trim().isNotEmpty) {
      escR.writeln('Instruções: ${ocultarValoresParaTecnico(instrucoesRua).trim()}');
    }

    final base = montarDescricaoEstruturada(
      solicitacaoInicial: baseOriginal,
      itensPecas: sec.itensPecas,
    );

    final buf = StringBuffer(base);
    if (buf.isNotEmpty) buf.writeln('\n');
    buf.writeln('=== FRENTE BANCADA [${statusBancada.trim().toUpperCase()}] | TEC:${tecBancada.trim().toLowerCase()} ===');
    buf.writeln(escB.toString().trim());
    buf.writeln('=== FIM FRENTE BANCADA ===');
    buf.writeln();
    buf.writeln('=== FRENTE RUA [${statusRua.trim().toUpperCase()}] | TEC:${tecRua.trim().toLowerCase()} | PRIO:${prioridadeRua.trim()} ===');
    buf.writeln(escR.toString().trim());
    buf.write('=== FIM FRENTE RUA ===');
    return buf.toString().trim();
  }
}class OrdemServico {
  String? id;
  String numeroOS;
  String cliente;
  String telefone;
  String endereco;
  String descricaoProblema;
  String tecnicoDesignado;
  String status;
  String prioridade;
  String dataAbertura;
  String? dataConclusao;
  String? observacaoTecnico;
  bool visualizadoPeloTecnico;
  List<EquipamentoRelatorio> equipamentos;

  OrdemServico({
    this.id,
    required this.numeroOS,
    required this.cliente,
    required this.telefone,
    required this.endereco,
    required this.descricaoProblema,
    required this.tecnicoDesignado,
    this.status = 'Pendente',
    this.prioridade = 'Normal',
    required this.dataAbertura,
    this.dataConclusao,
    this.observacaoTecnico,
    this.visualizadoPeloTecnico = false,
    List<EquipamentoRelatorio>? equipamentos,
  }) : equipamentos = equipamentos ?? [];

  Map<String, dynamic> toMap({bool incluirEquipamentos = true}) => {
        if (id != null) 'id': id,
        'numero_os': numeroOS,
        'cliente': cliente,
        'telefone': telefone,
        'endereco': endereco,
        'descricao_problema': descricaoProblema,
        'tecnico_designado': tecnicoDesignado.trim().toLowerCase(),
        'status': status,
        'prioridade': prioridade,
        'data_abertura': dataAbertura,
        'observacao_tecnico': observacaoTecnico ?? '',
        'visualizado_pelo_tecnico': visualizadoPeloTecnico,
        if (incluirEquipamentos) 'equipamentos': equipamentos.map((e) => e.toMap()).toList(),
      };

  factory OrdemServico.fromMap(Map<String, dynamic> m) {
    List<EquipamentoRelatorio> eqs = [];
    if (m['equipamentos'] != null) {
      try {
        final raw = m['equipamentos'];
        final List list = raw is String ? jsonDecode(raw) : raw;
        eqs = list
            .whereType<Map>()
            .map((e) => EquipamentoRelatorio.fromMap(Map<String, dynamic>.from(e)))
            .toList();
      } catch (_) {}
    }

    return OrdemServico(
      id: m['id']?.toString(),
      numeroOS: (m['numero_os'] ?? '').toString(),
      cliente: m['cliente'] ?? '',
      telefone: m['telefone'] ?? '',
      endereco: m['endereco'] ?? '',
      descricaoProblema: m['descricao_problema'] ?? '',
      tecnicoDesignado: (m['tecnico_designado'] ?? '').toString().trim().toLowerCase(),
      status: m['status'] ?? 'Pendente',
      prioridade: m['prioridade'] ?? 'Normal',
      dataAbertura: m['data_abertura'] ?? DateFormat('dd/MM/yyyy • HH:mm').format(DateTime.now()),
      dataConclusao: m['data_conclusao']?.toString(),
      observacaoTecnico: m['observacao_tecnico']?.toString(),
      visualizadoPeloTecnico: m['visualizado_pelo_tecnico'] == true,
      equipamentos: eqs,
    );
  }
}

class ServicoOS {
  static SupabaseClient get _supabase => Supabase.instance.client;
  static const String _kFilaOSUpdates = 'cache_fila_os_updates_v1';

  static Future<File> _getFileLocal() async {
    final d = await getApplicationDocumentsDirectory();
    return File('${d.path}/cache_ordens_servico.json');
  }

  static Future<void> salvarLocal(List<OrdemServico> lista) async {
    try {
      final f = await _getFileLocal();
      await f.writeAsString(jsonEncode(lista.map((x) => x.toMap()).toList()));
    } catch (_) {}
  }

  static Future<List<OrdemServico>> carregarLocal() async {
    try {
      final f = await _getFileLocal();
      if (await f.exists()) {
        final List l = jsonDecode(await f.readAsString());
        return l.map((m) => OrdemServico.fromMap(m)).toList();
      }
    } catch (_) {}
    return [];
  }

  /// Atualiza uma O.S. diretamente no arquivo local do celular para funcionar 100% offline
  static Future<void> _atualizarNoArquivoLocal({
    required dynamic id,
    String? numeroOS,
    required Map<String, dynamic> dadosNovos,
    List<EquipamentoRelatorio>? equipamentos,
  }) async {
    try {
      final locais = await carregarLocal();
      final idStr = (id ?? '').toString().trim();
      final numStr = (numeroOS ?? '').toString().trim().toLowerCase();

      bool achou = false;
      for (var os in locais) {
        final matchId = idStr.isNotEmpty && os.id != null && os.id.toString().trim() == idStr;
        final matchNum = numStr.isNotEmpty && os.numeroOS.trim().toLowerCase() == numStr;
        if (matchId || matchNum) {
          if (dadosNovos.containsKey('status')) os.status = dadosNovos['status'].toString();
          if (dadosNovos.containsKey('prioridade')) os.prioridade = dadosNovos['prioridade'].toString();
          if (dadosNovos.containsKey('tecnico_designado')) os.tecnicoDesignado = dadosNovos['tecnico_designado'].toString();
          if (dadosNovos.containsKey('descricao_problema')) os.descricaoProblema = dadosNovos['descricao_problema'].toString();
          if (dadosNovos.containsKey('observacao_tecnico')) os.observacaoTecnico = dadosNovos['observacao_tecnico'].toString();
          if (dadosNovos.containsKey('visualizado_pelo_tecnico')) os.visualizadoPeloTecnico = dadosNovos['visualizado_pelo_tecnico'] == true;
          if (dadosNovos.containsKey('cliente')) os.cliente = dadosNovos['cliente'].toString();
          if (dadosNovos.containsKey('telefone')) os.telefone = dadosNovos['telefone'].toString();
          if (dadosNovos.containsKey('endereco')) os.endereco = dadosNovos['endereco'].toString();
          if (equipamentos != null) os.equipamentos = equipamentos;
          achou = true;
          break;
        }
      }

      if (achou) {
        await salvarLocal(locais);
      }
    } catch (_) {}
  }

  /// Enfileira alteração para sincronizar com Supabase quando voltar a internet
  static Future<void> _enfileirarUpdateOffline(Map<String, dynamic> itemUpdate) async {
    try {
      final d = await getApplicationDocumentsDirectory();
      final f = File('${d.path}/$_kFilaOSUpdates.json');
      List fila = [];
      if (await f.exists()) {
        try { fila = jsonDecode(await f.readAsString()); } catch (_) {}
      }
      fila.add(itemUpdate);
      await f.writeAsString(jsonEncode(fila));
    } catch (_) {}
  }

  /// Sobe todas as O.S. alteradas ou criadas no modo offline assim que a conexão retornar
  static Future<int> sincronizarFilaOSComNuvem() async {
    int enviadas = 0;
    try {
      final d = await getApplicationDocumentsDirectory();
      final f = File('${d.path}/$_kFilaOSUpdates.json');
      if (!await f.exists()) return 0;

      List fila = [];
      try { fila = jsonDecode(await f.readAsString()); } catch (_) {}
      if (fila.isEmpty) return 0;

      final List restantes = [];
      for (final raw in fila) {
        if (raw is! Map) continue;
        try {
          final id = raw['id'];
          final numOS = raw['numero_os'];
          final dados = Map<String, dynamic>.from(raw['dados'] ?? {});

          bool ok = false;
          if (id != null) {
            final idNum = int.tryParse(id.toString()) ?? id;
            final up = await _supabase.from('ordens_servico').update(dados).eq('id', idNum).select('id').timeout(const Duration(seconds: 4));
            ok = up.isNotEmpty;
          }
          if (!ok && numOS != null && numOS.toString().trim().isNotEmpty) {
            final up2 = await _supabase.from('ordens_servico').update(dados).eq('numero_os', numOS.toString().trim()).select('id').timeout(const Duration(seconds: 4));
            ok = up2.isNotEmpty;
          }
          if (ok) {
            enviadas++;
          } else {
            restantes.add(raw);
          }
        } catch (_) {
          restantes.add(raw);
        }
      }

      await f.writeAsString(jsonEncode(restantes));
    } catch (_) {}
    return enviadas;
  }

  static Future<bool> criarOS(OrdemServico os) async {
    final locais = await carregarLocal();
    locais.removeWhere((x) => x.numeroOS == os.numeroOS);
    locais.insert(0, os);
    await salvarLocal(locais);

    try {
      await _supabase.from('ordens_servico').insert(os.toMap()).timeout(const Duration(seconds: 4));
      return true;
    } catch (_) {
      try {
        await _supabase.from('ordens_servico').insert(os.toMap(incluirEquipamentos: false)).timeout(const Duration(seconds: 4));
        return true;
      } catch (_) {}
      await _enfileirarUpdateOffline({
        'numero_os': os.numeroOS,
        'dados': os.toMap(),
      });
      return false;
    }
  }

  /// Atualiza O.S. com garantia offline: SALVA PRIMEIRO NO CELULAR e depois sincroniza
  static Future<void> atualizarCicloOS({
    required dynamic id,
    String? numeroOS,
    required String novoStatus,
    String? cliente,
    String? telefone,
    String? endereco,
    String? prioridade,
    String? tecnicoDesignado,
    String? descricaoProblema,
    String? observacaoTecnico,
    bool? visualizadoPeloTecnico,
    List<EquipamentoRelatorio>? equipamentos,
  }) async {
    final dados = <String, dynamic>{
      'status': novoStatus,
      if (cliente != null) 'cliente': cliente,
      if (telefone != null) 'telefone': telefone,
      if (endereco != null) 'endereco': endereco,
      if (prioridade != null) 'prioridade': prioridade,
      if (tecnicoDesignado != null) 'tecnico_designado': tecnicoDesignado.trim().toLowerCase(),
      if (descricaoProblema != null) 'descricao_problema': descricaoProblema,
      if (observacaoTecnico != null) 'observacao_tecnico': observacaoTecnico,
      if (visualizadoPeloTecnico != null) 'visualizado_pelo_tecnico': visualizadoPeloTecnico,
    };
    final dadosComEquip = Map<String, dynamic>.from(dados);
    if (equipamentos != null) {
      dadosComEquip['equipamentos'] = equipamentos.map((e) => e.toMap()).toList();
    }

    // 1. SALVA IMEDIATAMENTE NO CACHE LOCAL (0ms de latência para o técnico!)
    await _atualizarNoArquivoLocal(
      id: id,
      numeroOS: numeroOS,
      dadosNovos: dados,
      equipamentos: equipamentos,
    );

    // 2. Dispara sincronização em segundo plano sem congelar a interface
    Future.microtask(() async {
      bool subiuNuvem = false;
      try {
        if (id != null && id.toString().trim().isNotEmpty) {
          final idNum = int.tryParse(id.toString()) ?? id;
          try {
            final up = await _supabase
                .from('ordens_servico')
                .update(dadosComEquip)
                .eq('id', idNum)
                .select('id')
                .timeout(const Duration(seconds: 4));
            subiuNuvem = up.isNotEmpty;
          } catch (_) {
            final up = await _supabase
                .from('ordens_servico')
                .update(dados)
                .eq('id', idNum)
                .select('id')
                .timeout(const Duration(seconds: 4));
            subiuNuvem = up.isNotEmpty;
          }
        }
        if (!subiuNuvem && numeroOS != null && numeroOS.trim().isNotEmpty) {
          try {
            final up2 = await _supabase
                .from('ordens_servico')
                .update(dadosComEquip)
                .eq('numero_os', numeroOS.trim())
                .select('id')
                .timeout(const Duration(seconds: 4));
            subiuNuvem = up2.isNotEmpty;
          } catch (_) {
            final up2 = await _supabase
                .from('ordens_servico')
                .update(dados)
                .eq('numero_os', numeroOS.trim())
                .select('id')
                .timeout(const Duration(seconds: 4));
            subiuNuvem = up2.isNotEmpty;
          }
        }
      } catch (_) {}

      if (!subiuNuvem) {
        await _enfileirarUpdateOffline({
          'id': id,
          'numero_os': numeroOS,
          'dados': dadosComEquip,
        });
      }
    });
  }

  static Future<void> iniciarRuaParalela({
    required dynamic id,
    String? numeroOS,
  }) async {
    final locais = await carregarLocal();
    final idStr = (id ?? '').toString().trim();
    final numStr = (numeroOS ?? '').toString().trim().toLowerCase();

    for (var os in locais) {
      if ((idStr.isNotEmpty && os.id != null && os.id.toString() == idStr) ||
          (numStr.isNotEmpty && os.numeroOS.trim().toLowerCase() == numStr)) {
        os.descricaoProblema = os.descricaoProblema.replaceFirst('=== FRENTE RUA [PENDENTE]', '=== FRENTE RUA [ANDAMENTO]');
        os.visualizadoPeloTecnico = true;
        break;
      }
    }
    await salvarLocal(locais);

    try {
      final idNum = int.tryParse(id.toString()) ?? id;
      final atual = await _supabase.from('ordens_servico').select('descricao_problema').eq('id', idNum).maybeSingle().timeout(const Duration(seconds: 4));
      if (atual != null) {
        var desc = (atual['descricao_problema'] ?? '').toString();
        desc = desc.replaceFirst('=== FRENTE RUA [PENDENTE]', '=== FRENTE RUA [ANDAMENTO]');
        await _supabase.from('ordens_servico').update({'descricao_problema': desc, 'visualizado_pelo_tecnico': true}).eq('id', idNum);
      }
    } catch (_) {}
  }

  static Future<bool> concluirFrenteParalela({
    required dynamic id,
    String? numeroOS,
    required String frente,
    required String laudoFrente,
    List<EquipamentoRelatorio>? equipamentos,
  }) async {
    final locais = await carregarLocal();
    final idStr = (id ?? '').toString().trim();
    final numStr = (numeroOS ?? '').toString().trim().toLowerCase();
    OrdemServico? osLocal;

    for (var os in locais) {
      if ((idStr.isNotEmpty && os.id != null && os.id.toString() == idStr) ||
          (numStr.isNotEmpty && os.numeroOS.trim().toLowerCase() == numStr)) {
        osLocal = os;
        break;
      }
    }

    String desc = osLocal?.descricaoProblema ?? '';
    String obsAtual = osLocal?.observacaoTecnico ?? '';

    if (frente == 'BANCADA') {
      desc = desc.replaceFirst(RegExp(r'=== FRENTE BANCADA \[[A-Z]+\]'), '=== FRENTE BANCADA [CONCLUIDA]');
    } else {
      desc = desc.replaceFirst(RegExp(r'=== FRENTE RUA \[[A-Z]+\]'), '=== FRENTE RUA [CONCLUIDA]');
    }

    final frentes = CicloOSHelper.parsearFrentesParalelas(desc);
    final bool ambasConcluidas = !frentes.bancadaAtiva && !frentes.ruaAtiva;

    final marcadorFrente = frente == 'BANCADA' ? '[BANCADA' : '[RUA';
    final linhasObs = obsAtual.isEmpty ? <String>[] : obsAtual.split('\n').where((l) => !l.trim().startsWith(marcadorFrente)).toList();
    linhasObs.add(laudoFrente.trim());
    final novaObs = linhasObs.where((l) => l.trim().isNotEmpty).join('\n');

    final String novoStatus = ambasConcluidas ? CicloOSStatus.aguardandoEscritorio : CicloOSStatus.executadoParcial;

    await atualizarCicloOS(
      id: id,
      numeroOS: numeroOS,
      novoStatus: novoStatus,
      descricaoProblema: desc,
      observacaoTecnico: novaObs,
      visualizadoPeloTecnico: false,
      equipamentos: equipamentos,
    );

    return ambasConcluidas;
  }

  static Future<void> marcarVisualizado(dynamic id) async {
    try {
      final idNum = int.tryParse(id.toString()) ?? id;
      await _supabase.from('ordens_servico').update({'visualizado_pelo_tecnico': true}).eq('id', idNum);
    } catch (_) {}
  }
}
