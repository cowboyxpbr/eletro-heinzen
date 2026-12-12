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

class SecoesDescricaoOS {
  final String solicitacaoInicial;
  final List<String> itensPecas;
  final String etapaTitulo;
  final String etapaCorpo;

  const SecoesDescricaoOS({
    required this.solicitacaoInicial,
    this.itensPecas = const [],
    required this.etapaTitulo,
    required this.etapaCorpo,
  });
}

class FrentesParalelasOS {
  final bool temFrenteBancada;
  final String statusBancada; // ATIVA | CONCLUIDA
  final String tecBancada;
  final String escopoBancada;

  final bool temFrenteRua;
  final String statusRua; // PENDENTE | ANDAMENTO | CONCLUIDA
  final String tecRua;
  final String prioridadeRua;
  final String escopoRua;

  const FrentesParalelasOS({
    this.temFrenteBancada = false,
    this.statusBancada = '',
    this.tecBancada = '',
    this.escopoBancada = '',
    this.temFrenteRua = false,
    this.statusRua = '',
    this.tecRua = '',
    this.prioridadeRua = 'Normal',
    this.escopoRua = '',
  });

  bool get temFrentesParalelas => temFrenteBancada || temFrenteRua;
  bool get bancadaAtiva => temFrenteBancada && statusBancada == 'ATIVA';
  bool get bancadaConcluida => temFrenteBancada && statusBancada == 'CONCLUIDA';
  bool get ruaAtiva => temFrenteRua && (statusRua == 'PENDENTE' || statusRua == 'ANDAMENTO');
  bool get ruaPendente => temFrenteRua && statusRua == 'PENDENTE';
  bool get ruaAndamento => temFrenteRua && statusRua == 'ANDAMENTO';
  bool get ruaConcluida => temFrenteRua && statusRua == 'CONCLUIDA';
}

class CicloOSHelper {
  /// Limpa tags técnicas JSON, mensagens automáticas de sistema e avisos operacionais
  static String limparObservacaoTecnico(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    String s = raw
        .replaceAll(RegExp(r'\[ORC_CLOUD\].*?\[/ORC_CLOUD\]', dotAll: true), '')
        .replaceAll(RegExp(r'\[FIN_JSON\].*?\[/FIN_JSON\]', dotAll: true), '')
        .replaceAll(RegExp(r'\[CAD_EXTRA\].*?\[/CAD_EXTRA\]', dotAll: true), '')
        .replaceAll(RegExp(r'\[SEG_MASTER\].*?\[/SEG_MASTER\]', dotAll: true), '')
        .replaceAll(RegExp(r'\[CFG_FISCAL\].*?\[/CFG_FISCAL\]', dotAll: true), '')
        .replaceAll(RegExp(r'\[PERM\].*?\[/PERM\]', dotAll: true), '')
        .replaceAll(RegExp(r'\[HIST_LOCAL\].*?\[/HIST_LOCAL\]', dotAll: true), '')
        .replaceAll(RegExp(r'\[AG_JSON\].*?\[/AG_JSON\]', dotAll: true), '');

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
    var limpo = texto;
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

  static String _removerBlocosParalelos(String txt) {
    var limpo = txt;
    limpo = limpo.replaceAll(RegExp(r'=== FRENTE BANCADA .*?=== FIM FRENTE BANCADA ===', dotAll: true), '');
    limpo = limpo.replaceAll(RegExp(r'=== FRENTE RUA .*?=== FIM FRENTE RUA ===', dotAll: true), '');
    return limpo.trim();
  }

  /// Lê os blocos de Bancada e Rua quando a O.S. foi despachada em paralelo
  static FrentesParalelasOS parsearFrentesParalelas(String descricaoCompleta, {bool ocultarValores = false}) {
    var txt = descricaoCompleta;
    if (ocultarValores) {
      txt = ocultarValoresParaTecnico(txt);
    }

    bool temB = false;
    String stB = '';
    String tecB = '';
    String escB = '';

    final regB = RegExp(r'=== FRENTE BANCADA \[([A-Z]+)\](?:\s*\|\s*TEC:([^=\n]*))?===\r?\n?(.*?)\r?\n?=== FIM FRENTE BANCADA ===', dotAll: true);
    final mB = regB.firstMatch(txt);
    if (mB != null) {
      temB = true;
      stB = (mB.group(1) ?? 'ATIVA').trim();
      tecB = (mB.group(2) ?? '').trim().toLowerCase();
      escB = (mB.group(3) ?? '').trim();
    }

    bool temR = false;
    String stR = '';
    String tecR = '';
    String prioR = 'Normal';
    String escR = '';

    final regR = RegExp(r'=== FRENTE RUA \[([A-Z]+)\](?:\s*\|\s*TEC:([^|\n=]*))?(?:\s*\|\s*PRIO:([^=\n]*))?===\r?\n?(.*?)\r?\n?=== FIM FRENTE RUA ===', dotAll: true);
    final mR = regR.firstMatch(txt);
    if (mR != null) {
      temR = true;
      stR = (mR.group(1) ?? 'PENDENTE').trim();
      tecR = (mR.group(2) ?? '').trim().toLowerCase();
      prioR = (mR.group(3) ?? 'Normal').trim();
      if (prioR.isEmpty) prioR = 'Normal';
      escR = (mR.group(4) ?? '').trim();
    }

    return FrentesParalelasOS(
      temFrenteBancada: temB,
      statusBancada: stB,
      tecBancada: tecB,
      escopoBancada: escB,
      temFrenteRua: temR,
      statusRua: stR,
      tecRua: tecR,
      prioridadeRua: prioR,
      escopoRua: escR,
    );
  }

  /// Extrai de forma limpa Solicitação/Parecer, Peças/Serviços e Etapa Atual
  static SecoesDescricaoOS parsearDescricao(String descricaoCompleta, {bool ocultarValores = false}) {
    var txt = _removerBlocosParalelos(descricaoCompleta).replaceAll(RegExp(r'\[AG_JSON\].*?\[/AG_JSON\]', dotAll: true), '').trim();
    if (ocultarValores) {
      txt = ocultarValoresParaTecnico(txt);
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

    List<String> pecas = [];
    if (partePrincipal.contains(marcadorPecas)) {
      final idxP = partePrincipal.indexOf(marcadorPecas);
      final blocoPecas = partePrincipal.substring(idxP + marcadorPecas.length).trim();
      partePrincipal = partePrincipal.substring(0, idxP).trim();
      for (final linha in blocoPecas.split('\n')) {
        var item = linha.trim();
        if (item.startsWith('•')) item = item.substring(1).trim();
        if (item.isNotEmpty) pecas.add(item);
      }
    }

    if (partePrincipal.startsWith(marcadorInicial)) {
      partePrincipal = partePrincipal.substring(marcadorInicial.length).trim();
    }

    return SecoesDescricaoOS(
      solicitacaoInicial: partePrincipal,
      itensPecas: pecas,
      etapaTitulo: tituloEtapa,
      etapaCorpo: corpoEtapa,
    );
  }

  /// Monta descrição estruturada completa (Solicitação/Parecer + Peças/Serviços + Etapa Atual)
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

    final pecasLimpas = itensPecas.map((e) => ocultarValoresParaTecnico(e).trim()).where((e) => e.isNotEmpty).toList();
    if (pecasLimpas.isNotEmpty) {
      if (buf.isNotEmpty) buf.writeln();
      buf.writeln('[PEÇAS / SERVIÇOS]');
      for (final p in pecasLimpas) {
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

  /// Monta descrição para despacho simultâneo (Bancada + Rua na mesma O.S.)
  static String montarDescricaoParalela({
    required String descricaoAtual,
    required String tecBancada,
    required List<String> itensBancada,
    required String instrucoesBancada,
    required String tecRua,
    required String prioridadeRua,
    required List<String> itensRua,
    required String instrucoesRua,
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
    buf.writeln('=== FRENTE BANCADA [ATIVA] | TEC:${tecBancada.trim().toLowerCase()} ===');
    buf.writeln(escB.toString().trim());
    buf.writeln('=== FIM FRENTE BANCADA ===');
    buf.writeln();
    buf.writeln('=== FRENTE RUA [PENDENTE] | TEC:${tecRua.trim().toLowerCase()} | PRIO:${prioridadeRua.trim()} ===');
    buf.writeln(escR.toString().trim());
    buf.write('=== FIM FRENTE RUA ===');
    return buf.toString().trim();
  }
}

class OrdemServico {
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
