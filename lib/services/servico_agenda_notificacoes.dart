import 'package:flutter/foundation.dart';
import '../app_base.dart';
import '../models/agenda_os_model.dart';
import '../models/os_model.dart';
import '../servico_push.dart';

class ServicoAgendaNotificacoes {
  static final ValueNotifier<List<NotificacaoCentralItem>> centralNotificacoes =
      ValueNotifier<List<NotificacaoCentralItem>>(<NotificacaoCentralItem>[]);
  static final Set<String> _eventosDisparadosSessao = <String>{};

  static int get totalNaoLidas => centralNotificacoes.value.where((n) => !n.lida).length;

  static void marcarTodasComoLidas() {
    final atual = List<NotificacaoCentralItem>.from(centralNotificacoes.value);
    for (final n in atual) {
      n.lida = true;
    }
    centralNotificacoes.value = atual;
  }

  /// Cancela todos os pushes futuros agendados no OneSignal para uma OS (reagendamento/cancelamento/conclusao)
  static Future<void> cancelarAlertasDaOS(DadosAgendamentoOS? ag) async {
    if (ag == null || ag.pushIds.isEmpty) return;
    for (final idPush in ag.pushIds.values) {
      final limpo = idPush.trim();
      if (limpo.isNotEmpty) {
        await ServicoNotificacaoOneSignal.cancelarNotificacaoAgendada(limpo);
      }
    }
    ag.pushIds.clear();
  }

  /// Reprograma todos os alertas no OneSignal (Android + Web Push) sem duplicidade
  static Future<DadosAgendamentoOS> sincronizarAlertasDaOS({
    required OrdemServico os,
    required DadosAgendamentoOS ag,
    DadosAgendamentoOS? agAnterior,
    List<String> loginsGestores = const [],
  }) async {
    // 1. Sempre cancela agendamentos antigos antes de criar novos (evita alerta na data antiga)
    await cancelarAlertasDaOS(agAnterior ?? ag);

    final sit = ag.calcularSituacaoAtual(os.status);
    if (sit == SituacaoAgendaOS.concluida || sit == SituacaoAgendaOS.cancelada) {
      ag.situacaoAgenda = sit;
      ag.pushIds.clear();
      return ag;
    }

    final dtLocal = ag.dataHoraLocal;
    if (dtLocal == null) return ag;

    final config = await ConfigNotificacoesAgenda.carregar();
    if (!config.alertasVisuais && !config.alertasSonoros) {
      return ag;
    }

    final Set<String> destinatarios = <String>{};
    if (os.tecnicoDesignado.trim().isNotEmpty) {
      destinatarios.add(os.tecnicoDesignado.trim().toLowerCase().replaceAll('@', ''));
    }
    for (final g in loginsGestores) {
      final l = g.trim().toLowerCase().replaceAll('@', '');
      if (l.isNotEmpty) destinatarios.add(l);
    }
    try {
      final sessao = await CacheOffline.obterSessaoAtiva();
      if (sessao != null) {
        destinatarios.add(sessao.usuario.trim().toLowerCase().replaceAll('@', ''));
      }
    } catch (_) {}
    if (destinatarios.isEmpty) destinatarios.add('todos');

    final agora = DateTime.now();
    final limiteOneSignal = agora.add(const Duration(days: 29));
    final Map<String, String> novosIds = {};

    final avisosUnicos = ag.avisosMinutos.toSet().toList()..sort();
    for (final min in avisosUnicos) {
      final chaveEvento = '${ag.dataHoraIsoUtc}|$min';
      if (ag.avisosDisparados.contains(chaveEvento)) continue;

      final dtDisparo = dtLocal.subtract(Duration(minutes: min));
      // Ignora avisos que ficaram mais de 2 minutos no passado
      if (dtDisparo.isBefore(agora.subtract(const Duration(minutes: 2)))) continue;
      // Acima de 29 dias fica salvo no banco para promocao automatica via cron/abertura
      if (dtDisparo.isAfter(limiteOneSignal)) continue;

      final rotulo = AgendaOSHelper.rotuloAviso(min);
      final serv = ag.servicoProgramado.trim().isNotEmpty
          ? ag.servicoProgramado.trim()
          : CicloOSHelper.parsearDescricao(os.descricaoProblema).solicitacaoInicial;
      final titulo = min <= 0
          ? '🚨 AGORA: OS #${os.numeroOS} • ${os.cliente}'
          : '📅 Lembrete ($rotulo): OS #${os.numeroOS} • ${os.cliente}';
      final mensagem =
          '${serv.isNotEmpty ? serv : "Atendimento agendado"}\n'
          '📆 ${ag.dataFormatada} às ${ag.horaFormatada} • Tipo: OS Agendada';

      final String? utcStr = dtDisparo.isAfter(agora.add(const Duration(seconds: 15)))
          ? dtDisparo.toUtc().toIso8601String()
          : null;

      final pushId = await ServicoNotificacaoOneSignal.agendarNotificacaoOS(
        logins: destinatarios.toList(),
        titulo: titulo,
        mensagem: mensagem,
        numeroOS: os.numeroOS,
        osId: os.id,
        sendAfterUtc: utcStr,
        comSom: config.alertasSonoros,
      );

      if (pushId != null && pushId.trim().isNotEmpty) {
        novosIds['$min'] = pushId.trim();
      }
    }

    ag.pushIds = novosIds;
    ag.atualizadoEmUtc = DateTime.now().toUtc().toIso8601String();
    return ag;
  }

  /// Monitoramento em primeiro plano: registra na Central, toca alerta sonoro sem duplicar e promove agendamentos > 30 dias
  static Future<void> verificarAlertasAtivos(List<OrdemServico> ordens) async {
    final config = await ConfigNotificacoesAgenda.carregar();
    final agora = DateTime.now();
    bool tocouSomNesteCiclo = false;

    for (final os in ordens) {
      final ag = AgendaOSHelper.extrair(os.descricaoProblema);
      if (ag == null || !ag.ehAgendada) continue;
      final sit = ag.calcularSituacaoAtual(os.status);
      if (sit == SituacaoAgendaOS.concluida || sit == SituacaoAgendaOS.cancelada) continue;

      final dtLocal = ag.dataHoraLocal;
      if (dtLocal == null) continue;

      // Promove para o OneSignal caso tenha sido criado com > 30 dias e agora entrou na janela de 25 dias
      final precisaPromover = ag.avisosMinutos.any((min) {
        final key = '$min';
        if (ag.pushIds.containsKey(key)) return false;
        final dtDisp = dtLocal.subtract(Duration(minutes: min));
        return dtDisp.isAfter(agora.add(const Duration(minutes: 2))) &&
            dtDisp.isBefore(agora.add(const Duration(days: 25)));
      });
      if (precisaPromover) {
        final agAtualizado = await sincronizarAlertasDaOS(os: os, ag: ag);
        final novaDesc = AgendaOSHelper.embutir(os.descricaoProblema, agAtualizado);
        await ServicoOS.atualizarCicloOS(
          id: os.id,
          numeroOS: os.numeroOS,
          novoStatus: os.status,
          descricaoProblema: novaDesc,
        );
      }

      for (final min in ag.avisosMinutos) {
        final chaveEvento = '${os.numeroOS}|${ag.dataHoraIsoUtc}|$min';
        if (_eventosDisparadosSessao.contains(chaveEvento) || ag.avisosDisparados.contains('${ag.dataHoraIsoUtc}|$min')) {
          continue;
        }
        final dtDisp = dtLocal.subtract(Duration(minutes: min));
        final diffSeg = agora.difference(dtDisp).inSeconds;
        // Janela de disparo em primeiro plano: -15s a +10min
        if (diffSeg >= -15 && diffSeg <= 600) {
          _eventosDisparadosSessao.add(chaveEvento);
          final rotulo = AgendaOSHelper.rotuloAviso(min);
          final serv = ag.servicoProgramado.trim().isNotEmpty
              ? ag.servicoProgramado.trim()
              : CicloOSHelper.parsearDescricao(os.descricaoProblema).solicitacaoInicial;

          final item = NotificacaoCentralItem(
            idUnico: chaveEvento,
            numeroOS: os.numeroOS,
            osId: os.id,
            cliente: os.cliente,
            servico: serv.isNotEmpty ? serv : 'Atendimento agendado',
            dataTexto: ag.dataFormatada,
            horaTexto: ag.horaFormatada,
            tipoAtendimento: 'OS Agendada',
            rotuloAviso: rotulo,
            criadaEm: agora,
          );

          final lista = List<NotificacaoCentralItem>.from(centralNotificacoes.value);
          if (!lista.any((x) => x.idUnico == item.idUnico)) {
            lista.insert(0, item);
            centralNotificacoes.value = lista;
          }

          if (config.alertasVisuais && kIsWeb) {
            ServicoPushApp.exibirNotificacaoLocalWeb(
              '📅 OS #${os.numeroOS} • ${os.cliente} ($rotulo)',
              '${item.servico} • ${ag.dataFormatada} às ${ag.horaFormatada}',
              numeroOS: os.numeroOS,
            );
          }
          if (config.alertasSonoros && !tocouSomNesteCiclo) {
            tocouSomNesteCiclo = true;
            ServicoPushApp.tocarSomAlerta();
          }

          // Marca no banco para evitar duplicidade futura
          ag.avisosDisparados.add('${ag.dataHoraIsoUtc}|$min');
          if (ag.situacaoAgenda == SituacaoAgendaOS.agendada || ag.situacaoAgenda == SituacaoAgendaOS.proxima) {
            ag.situacaoAgenda = SituacaoAgendaOS.notificada;
          }
          final novaDesc = AgendaOSHelper.embutir(os.descricaoProblema, ag);
          await ServicoOS.atualizarCicloOS(
            id: os.id,
            numeroOS: os.numeroOS,
            novoStatus: os.status,
            descricaoProblema: novaDesc,
          );
        }
      }
    }
  }
}