import 'dart:convert';
import 'package:intl/intl.dart';
import '../servico_push.dart';

class SituacaoAgendaOS {
  static const String agendada = 'Agendada';
  static const String proxima = 'Próxima do horário';
  static const String notificada = 'Notificada';
  static const String emAndamento = 'Em andamento';
  static const String concluida = 'Concluída';
  static const String cancelada = 'Cancelada';
  static const String atrasada = 'Atrasada';

  static const List<String> todas = [
    agendada,
    proxima,
    notificada,
    emAndamento,
    atrasada,
    concluida,
    cancelada,
  ];
}

class DadosAgendamentoOS {
  bool ehAgendada;
  String dataHoraIsoUtc;
  List<int> avisosMinutos;
  String situacaoAgenda;
  String servicoProgramado;
  String observacoesAgenda;
  Map<String, String> pushIds;
  List<String> avisosDisparados;
  String atualizadoEmUtc;

  DadosAgendamentoOS({
    this.ehAgendada = true,
    required this.dataHoraIsoUtc,
    List<int>? avisosMinutos,
    this.situacaoAgenda = SituacaoAgendaOS.agendada,
    this.servicoProgramado = '',
    this.observacoesAgenda = '',
    Map<String, String>? pushIds,
    List<String>? avisosDisparados,
    String? atualizadoEmUtc,
  })  : avisosMinutos = avisosMinutos != null ? List<int>.from(avisosMinutos) : <int>[0, 30, 1440],
        pushIds = pushIds != null ? Map<String, String>.from(pushIds) : <String, String>{},
        avisosDisparados = avisosDisparados != null ? List<String>.from(avisosDisparados) : <String>[],
        atualizadoEmUtc = atualizadoEmUtc ?? DateTime.now().toUtc().toIso8601String();

  DateTime? get dataHoraLocal => DateTime.tryParse(dataHoraIsoUtc)?.toLocal();

  String get dataFormatada {
    final dt = dataHoraLocal;
    return dt != null ? DateFormat('dd/MM/yyyy').format(dt) : '--/--/----';
  }

  String get horaFormatada {
    final dt = dataHoraLocal;
    return dt != null ? DateFormat('HH:mm').format(dt) : '--:--';
  }

  /// Calcula a situacao integrada real combinando o status da OS e o horario programado
  String calcularSituacaoAtual(String statusOS) {
    final st = statusOS.trim().toLowerCase();
    if (st.contains('cancel') || situacaoAgenda == SituacaoAgendaOS.cancelada) {
      return SituacaoAgendaOS.cancelada;
    }
    if (st.contains('faturad') || st.contains('conclu') || situacaoAgenda == SituacaoAgendaOS.concluida) {
      return SituacaoAgendaOS.concluida;
    }
    if (st.contains('andamento') || st.contains('bancada') || st.contains('parcial') || situacaoAgenda == SituacaoAgendaOS.emAndamento) {
      return SituacaoAgendaOS.emAndamento;
    }
    final dt = dataHoraLocal;
    if (ehAgendada && dt != null) {
      final agora = DateTime.now();
      if (agora.isAfter(dt.add(const Duration(minutes: 15)))) {
        return SituacaoAgendaOS.atrasada;
      }
      if (situacaoAgenda == SituacaoAgendaOS.notificada || avisosDisparados.isNotEmpty) {
        return SituacaoAgendaOS.notificada;
      }
      final diffMin = dt.difference(agora).inMinutes;
      if (diffMin <= 60 && diffMin >= -15) {
        return SituacaoAgendaOS.proxima;
      }
    }
    return SituacaoAgendaOS.agendada;
  }

  Map<String, dynamic> toMap() => {
        'ehAgendada': ehAgendada,
        'dataHoraIsoUtc': dataHoraIsoUtc,
        'avisosMinutos': avisosMinutos,
        'situacaoAgenda': situacaoAgenda,
        'servicoProgramado': servicoProgramado,
        'observacoesAgenda': observacoesAgenda,
        'pushIds': pushIds,
        'avisosDisparados': avisosDisparados,
        'atualizadoEmUtc': atualizadoEmUtc,
      };

  factory DadosAgendamentoOS.fromMap(Map<String, dynamic> m) {
    final rawAvisos = m['avisosMinutos'];
    final List<int> avisos = rawAvisos is List
        ? rawAvisos.map((e) => int.tryParse(e.toString()) ?? 0).toSet().toList()
        : <int>[0, 30, 1440];
    final rawPush = m['pushIds'];
    final Map<String, String> pIds = {};
    if (rawPush is Map) {
      rawPush.forEach((k, v) {
        final sv = (v ?? '').toString().trim();
        if (sv.isNotEmpty) pIds[k.toString()] = sv;
      });
    }
    final rawDisp = m['avisosDisparados'];
    final List<String> disp = rawDisp is List ? rawDisp.map((e) => e.toString()).toList() : <String>[];

    return DadosAgendamentoOS(
      ehAgendada: m['ehAgendada'] != false,
      dataHoraIsoUtc: (m['dataHoraIsoUtc'] ?? '').toString(),
      avisosMinutos: avisos,
      situacaoAgenda: (m['situacaoAgenda'] ?? SituacaoAgendaOS.agendada).toString(),
      servicoProgramado: (m['servicoProgramado'] ?? '').toString(),
      observacoesAgenda: (m['observacoesAgenda'] ?? '').toString(),
      pushIds: pIds,
      avisosDisparados: disp,
      atualizadoEmUtc: (m['atualizadoEmUtc'] ?? '').toString(),
    );
  }
}

class AgendaOSHelper {
  static const String tagInicio = '[AG_JSON]';
  static const String tagFim = '[/AG_JSON]';

  static final RegExp _regBloco = RegExp(r'\[AG_JSON\](.*?)\[/AG_JSON\]', dotAll: true);
  static final RegExp _regLegado = RegExp(r'\[PROGRAMADA:\s*(\d{2}/\d{2}/\d{4})\]', caseSensitive: false);

  static DadosAgendamentoOS? extrair(String? descricao) {
    if (descricao == null || descricao.trim().isEmpty) return null;
    final m = _regBloco.firstMatch(descricao);
    if (m != null) {
      try {
        final raw = jsonDecode(m.group(1)!.trim());
        if (raw is Map) {
          return DadosAgendamentoOS.fromMap(Map<String, dynamic>.from(raw));
        }
      } catch (_) {}
    }
    // Retrocompatibilidade com OS Programada antiga [PROGRAMADA: dd/MM/yyyy]
    final leg = _regLegado.firstMatch(descricao);
    if (leg != null) {
      try {
        final dt = DateFormat('dd/MM/yyyy').parse(leg.group(1)!);
        final dtLocal = DateTime(dt.year, dt.month, dt.day, 8, 0);
        return DadosAgendamentoOS(
          ehAgendada: true,
          dataHoraIsoUtc: dtLocal.toUtc().toIso8601String(),
          avisosMinutos: const [0, 1440],
        );
      } catch (_) {}
    }
    return null;
  }

  static String limparTag(String? texto) {
    if (texto == null) return '';
    return texto.replaceAll(_regBloco, '').trim();
  }

  static String embutir(String? textoAtual, DadosAgendamentoOS ag) {
    final limpo = limparTag(textoAtual);
    final bloco = '$tagInicio${jsonEncode(ag.toMap())}$tagFim';
    if (limpo.isEmpty) return bloco;
    return '$limpo\n\n$bloco';
  }

  static String rotuloAviso(int minutos) {
    if (minutos <= 0) return 'No horário';
    if (minutos == 15) return '15 min antes';
    if (minutos == 30) return '30 min antes';
    if (minutos == 60) return '1 hora antes';
    if (minutos == 1440) return '1 dia antes';
    if (minutos >= 60 && minutos % 60 == 0) return '${minutos ~/ 60}h antes';
    return '$minutos min antes';
  }

  static const List<int> opcoesAvisosPadrao = [0, 15, 30, 60, 1440];

  /// Converte dataAbertura textual de OS Padrao para DateTime para exibicao na agenda
  static DateTime? parsearDataAberturaPadrao(String? dataAbertura) {
    if (dataAbertura == null || dataAbertura.trim().isEmpty) return null;
    final limpa = dataAbertura.trim();
    for (final fmt in ['dd/MM/yyyy • HH:mm', 'dd/MM/yyyy HH:mm', 'dd/MM/yyyy']) {
      try {
        return DateFormat(fmt).parse(limpa);
      } catch (_) {}
    }
    final m = RegExp(r'(\d{2}/\d{2}/\d{4})').firstMatch(limpa);
    if (m != null) {
      try {
        return DateFormat('dd/MM/yyyy').parse(m.group(1)!);
      } catch (_) {}
    }
    return null;
  }
}

class ConfigNotificacoesAgenda {
  static const String _chavePref = 'config_notificacoes_agenda_v1';

  bool alertasVisuais;
  bool alertasSonoros;
  List<int> avisosPadraoMinutos;

  ConfigNotificacoesAgenda({
    this.alertasVisuais = true,
    this.alertasSonoros = true,
    List<int>? avisosPadraoMinutos,
  }) : avisosPadraoMinutos = avisosPadraoMinutos != null
            ? List<int>.from(avisosPadraoMinutos)
            : <int>[0, 30, 1440];

  Map<String, dynamic> toMap() => {
        'alertasVisuais': alertasVisuais,
        'alertasSonoros': alertasSonoros,
        'avisosPadraoMinutos': avisosPadraoMinutos,
      };

  factory ConfigNotificacoesAgenda.fromMap(Map<String, dynamic> m) {
    final raw = m['avisosPadraoMinutos'];
    return ConfigNotificacoesAgenda(
      alertasVisuais: m['alertasVisuais'] != false,
      alertasSonoros: m['alertasSonoros'] != false,
      avisosPadraoMinutos: raw is List
          ? raw.map((e) => int.tryParse(e.toString()) ?? 0).toSet().toList()
          : <int>[0, 30, 1440],
    );
  }

  static Future<ConfigNotificacoesAgenda> carregar() async {
    try {
      final raw = await ServicoPushApp.lerPreferenciaLocal(_chavePref);
      if (raw != null && raw.trim().isNotEmpty) {
        final dec = jsonDecode(raw);
        if (dec is Map) {
          return ConfigNotificacoesAgenda.fromMap(Map<String, dynamic>.from(dec));
        }
      }
    } catch (_) {}
    return ConfigNotificacoesAgenda();
  }

  Future<void> salvar() async {
    await ServicoPushApp.salvarPreferenciaLocal(_chavePref, jsonEncode(toMap()));
  }
}

class NotificacaoCentralItem {
  final String idUnico;
  final String numeroOS;
  final String? osId;
  final String cliente;
  final String servico;
  final String dataTexto;
  final String horaTexto;
  final String tipoAtendimento;
  final String rotuloAviso;
  final DateTime criadaEm;
  bool lida;

  NotificacaoCentralItem({
    required this.idUnico,
    required this.numeroOS,
    this.osId,
    required this.cliente,
    required this.servico,
    required this.dataTexto,
    required this.horaTexto,
    required this.tipoAtendimento,
    required this.rotuloAviso,
    required this.criadaEm,
    this.lida = false,
  });
}