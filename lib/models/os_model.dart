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
    var txt = _removerBlocosParalelos(descricaoCompleta).trim();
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

  Map<String, dynamic> toMap() => {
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
      };

  factory OrdemServico.fromMap(Map<String, dynamic> m) {
    List<EquipamentoRelatorio> eqs = [];
    if (m['equipamentos'] != null) {
      try {
        final raw = m['equipamentos'];
        final List list = raw is String ? jsonDecode(raw) : raw;
        eqs = list
            .map((e) => EquipamentoRelatorio(
                  tipo: (e['tipo'] ?? '').toString(),
                  marca: (e['marca'] ?? '').toString(),
                  modelo: (e['modelo'] ?? '').toString(),
                  potencia: (e['potencia'] ?? '').toString(),
                  tensao: (e['tensao'] ?? '').toString(),
                ))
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

  static Future<bool> criarOS(OrdemServico os) async {
    try {
      await _supabase.from('ordens_servico').insert(os.toMap()).timeout(const Duration(seconds: 6));
      return true;
    } catch (_) {
      final locais = await carregarLocal();
      locais.insert(0, os);
      await salvarLocal(locais);
      await ServicoLicencaBugs.aplicarUpdateLocalEEnfileirarOS(
        numeroOS: os.numeroOS,
        dados: os.toMap(),
        ehInsert: true,
      );
      return true;
    }
  }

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

    bool atualizou = false;
    if (id != null && id.toString().trim().isNotEmpty) {
      try {
        final idNum = int.tryParse(id.toString()) ?? id;
        final up = await _supabase
            .from('ordens_servico')
            .update(dados)
            .eq('id', idNum)
            .select('id')
            .timeout(const Duration(seconds: 10));
        atualizou = up.isNotEmpty;
      } catch (_) {}
    }

    if (!atualizou && numeroOS != null && numeroOS.trim().isNotEmpty) {
      try {
        await _supabase
            .from('ordens_servico')
            .update(dados)
            .eq('numero_os', numeroOS.trim())
            .timeout(const Duration(seconds: 10));
      } catch (_) {}
    }

    if (equipamentos != null) {
      try {
        final eqMap = equipamentos.map((e) => e.toMap()).toList();
        if (id != null && id.toString().trim().isNotEmpty) {
          final idNum = int.tryParse(id.toString()) ?? id;
          await _supabase.from('ordens_servico').update({'equipamentos': eqMap}).eq('id', idNum);
        }
      } catch (_) {}
    }

    if (novoStatus == CicloOSStatus.faturada || novoStatus == CicloOSStatus.aguardandoEscritorio) {
      try {
        if (id != null && id.toString().trim().isNotEmpty) {
          final idNum = int.tryParse(id.toString()) ?? id;
          await _supabase.from('ordens_servico').update({
            'data_conclusao': DateFormat('dd/MM/yyyy • HH:mm').format(DateTime.now()),
          }).eq('id', idNum);
        }
      } catch (_) {}
    }
  }

  /// Marca início da frente de Rua em O.S. paralela sem afetar a frente de Bancada
  static Future<void> iniciarRuaParalela({
    required dynamic id,
    String? numeroOS,
  }) async {
    try {
      final idNum = int.tryParse(id.toString()) ?? id;
      final atual = await _supabase.from('ordens_servico').select('descricao_problema').eq('id', idNum).maybeSingle();
      if (atual != null) {
        var desc = (atual['descricao_problema'] ?? '').toString();
        desc = desc.replaceFirst('=== FRENTE RUA [PENDENTE]', '=== FRENTE RUA [ANDAMENTO]');
        await _supabase.from('ordens_servico').update({
          'descricao_problema': desc,
          'visualizado_pelo_tecnico': true,
        }).eq('id', idNum);
      }
    } catch (_) {}
  }

  /// Conclui uma frente ('BANCADA' ou 'RUA') com leitura fresca no banco;
  /// retorna true se ambas concluíram (foi para Aguardando Escritório) ou false se ficou Executado Parcial
  static Future<bool> concluirFrenteParalela({
    required dynamic id,
    String? numeroOS,
    required String frente, // 'BANCADA' | 'RUA'
    required String laudoFrente,
    List<EquipamentoRelatorio>? equipamentos,
  }) async {
    final idNum = int.tryParse(id.toString()) ?? id;
    Map<String, dynamic>? atual;
    try {
      atual = await _supabase.from('ordens_servico').select().eq('id', idNum).maybeSingle();
    } catch (_) {}

    var desc = (atual?['descricao_problema'] ?? '').toString();
    var obsAtual = (atual?['observacao_tecnico'] ?? '').toString().trim();

    if (frente == 'BANCADA') {
      desc = desc.replaceFirst(RegExp(r'=== FRENTE BANCADA \[[A-Z]+\]'), '=== FRENTE BANCADA [CONCLUIDA]');
    } else {
      desc = desc.replaceFirst(RegExp(r'=== FRENTE RUA \[[A-Z]+\]'), '=== FRENTE RUA [CONCLUIDA]');
    }

    final frentes = CicloOSHelper.parsearFrentesParalelas(desc);
    final bool ambasConcluidas = !frentes.bancadaAtiva && !frentes.ruaAtiva;

    // Soma laudos sem apagar o laudo da outra frente
    final marcadorFrente = frente == 'BANCADA' ? '[BANCADA' : '[RUA';
    final linhasObs = obsAtual.isEmpty
        ? <String>[]
        : obsAtual.split('\n').where((l) => !l.trim().startsWith(marcadorFrente)).toList();
    linhasObs.add(laudoFrente.trim());
    final novaObs = linhasObs.where((l) => l.trim().isNotEmpty).join('\n');

    final String novoStatus = ambasConcluidas
        ? CicloOSStatus.aguardandoEscritorio
        : CicloOSStatus.executadoParcial;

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

  static Future<void> atualizarStatus({
    required dynamic id,
    required String novoStatus,
    String? relatorioTecnico,
    List<EquipamentoRelatorio>? equipamentos,
  }) async {
    String relatorioFinal = relatorioTecnico?.trim() ?? '';
    if (equipamentos != null && equipamentos.isNotEmpty) {
      final eqTexto = equipamentos.map((e) => "${e.tipo} ${e.marca} ${e.modelo} ${e.potencia}".trim()).join(', ');
      if (relatorioFinal.isNotEmpty && !relatorioFinal.contains(eqTexto)) {
        relatorioFinal = "$relatorioFinal [Equip: $eqTexto]";
      } else if (relatorioFinal.isEmpty) {
        relatorioFinal = "[Equip: $eqTexto]";
      }
    }

    final dadosUpdate = <String, dynamic>{
      'status': novoStatus,
      'visualizado_pelo_tecnico': novoStatus != CicloOSStatus.aguardandoEscritorio,
    };

    if (relatorioFinal.isNotEmpty) {
      dadosUpdate['observacao_tecnico'] = relatorioFinal;
    }

    try {
      final idNum = int.tryParse(id.toString()) ?? id;
      await _supabase.from('ordens_servico').update(dadosUpdate).eq('id', idNum).timeout(const Duration(seconds: 6));
    } catch (_) {
      try {
        await _supabase.from('ordens_servico').update(dadosUpdate).eq('id', id.toString()).timeout(const Duration(seconds: 6));
      } catch (_) {}
    }

    if (equipamentos != null) {
      try {
        final idNum = int.tryParse(id.toString()) ?? id;
        await _supabase.from('ordens_servico').update({'equipamentos': equipamentos.map((e) => e.toMap()).toList()}).eq('id', idNum);
      } catch (_) {}
    }

    if (novoStatus == 'Concluída' || novoStatus == CicloOSStatus.aguardandoOrcamento || novoStatus == CicloOSStatus.aguardandoEscritorio) {
      try {
        final idNum = int.tryParse(id.toString()) ?? id;
        await _supabase.from('ordens_servico').update({
          'data_conclusao': DateFormat('dd/MM/yyyy • HH:mm').format(DateTime.now()),
        }).eq('id', idNum);
      } catch (_) {}
    }
  }

  static Future<void> marcarVisualizado(dynamic id) async {
    try {
      final idNum = int.tryParse(id.toString()) ?? id;
      await _supabase.from('ordens_servico').update({'visualizado_pelo_tecnico': true}).eq('id', idNum);
    } catch (_) {}
  }
}