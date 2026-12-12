import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../app_base.dart';
import '../models/agenda_os_model.dart';
import '../models/os_model.dart';
import '../services/servico_agenda_notificacoes.dart';
import '../servico_licenca_bugs.dart';
import '../servico_push.dart';
import '../widgets/equipamentos_os_widget.dart';

// ============================================================================
// CENTRAL DE ORDENS DE SERVICO, AGENDA INTELIGENTE E NOTIFICACOES
// lib/screens/central_agenda_os_page.dart
// ============================================================================

class TelaCentralAgendaOS extends StatefulWidget {
  final UsuarioApp usuarioLogado;
  final String? numeroOSInicial;

  const TelaCentralAgendaOS({
    super.key,
    required this.usuarioLogado,
    this.numeroOSInicial,
  });

  @override
  State<TelaCentralAgendaOS> createState() => _TelaCentralAgendaOSState();
}

class _TelaCentralAgendaOSState extends State<TelaCentralAgendaOS> {
  static const List<String> _mesesPt = [
    'Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho',
    'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro',
  ];
  static const List<String> _diasSemPt = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];

  late final Stream<List<Map<String, dynamic>>> _streamOS;
  List<OrdemServico> _cacheOffline = [];
  List<UsuarioApp> _tecnicos = [];
  List<DadosCliente> _clientes = [];
  ConfigNotificacoesAgenda _configAlertas = ConfigNotificacoesAgenda();

  String _modoVisualizacao = 'Mensal'; // Mensal | Semanal | Diaria | Lista
  DateTime _dataFoco = DateTime.now();
  String _filtroBusca = '';
  String _filtroTipo = 'Todas'; // Todas | Agendada | Padrao
  String _filtroResponsavel = 'Todos';
  String _filtroSituacao = 'Todas';

  Timer? _timerAlertas;
  bool _deepLinkAberto = false;
  List<OrdemServico> _ultimasOrdens = [];

  @override
  void initState() {
    super.initState();
    _streamOS = ServicoLicencaBugs.streamTabelaSegura('ordens_servico', orderBy: 'id', ascending: false);
    _carregarDadosAuxiliares();
    _timerAlertas = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_ultimasOrdens.isNotEmpty) {
        ServicoAgendaNotificacoes.verificarAlertasAtivos(_ultimasOrdens);
      }
    });
  }

  @override
  void dispose() {
    _timerAlertas?.cancel();
    super.dispose();
  }

  Future<void> _carregarDadosAuxiliares() async {
    try {
      final locais = await ServicoOS.carregarLocal();
      final cfg = await ConfigNotificacoesAgenda.carregar();
      if (mounted) {
        setState(() {
          _cacheOffline = locais;
          _configAlertas = cfg;
        });
      }
    } catch (_) {}

    try {
      final resTec = await Supabase.instance.client.from('usuarios').select().order('nome');
      if (mounted) {
        setState(() => _tecnicos = (resTec as List).map((m) => UsuarioApp.fromMap(Map<String, dynamic>.from(m))).toList());
      }
    } catch (_) {
      final tLoc = await CacheOffline.carregarUsuariosLocais();
      if (mounted) setState(() => _tecnicos = tLoc);
    }

    try {
      final resCli = await Supabase.instance.client.from('clientes').select().order('nome');
      if (mounted) {
        setState(() => _clientes = (resCli as List).map((m) => DadosCliente.fromMap(Map<String, dynamic>.from(m))).toList());
      }
    } catch (_) {}
  }

  DateTime _obterDataReferenciaOS(OrdemServico os) {
    final ag = AgendaOSHelper.extrair(os.descricaoProblema);
    if (ag != null && ag.dataHoraLocal != null) return ag.dataHoraLocal!;
    return AgendaOSHelper.parsearDataAberturaPadrao(os.dataAbertura) ?? DateTime.now();
  }

  bool _ehOSAgendada(OrdemServico os) {
    final ag = AgendaOSHelper.extrair(os.descricaoProblema);
    return ag != null && ag.ehAgendada;
  }

  String _obterSituacaoUnificada(OrdemServico os) {
    final ag = AgendaOSHelper.extrair(os.descricaoProblema);
    if (ag != null && ag.ehAgendada) {
      return ag.calcularSituacaoAtual(os.status);
    }
    final st = os.status.trim().toLowerCase();
    if (st.contains('cancel')) return SituacaoAgendaOS.cancelada;
    if (st.contains('faturad') || st.contains('conclu')) return SituacaoAgendaOS.concluida;
    if (st.contains('andamento') || st.contains('bancada') || st.contains('parcial')) return SituacaoAgendaOS.emAndamento;
    return SituacaoAgendaOS.agendada;
  }

  Color _corSituacao(String sit) {
    switch (sit) {
      case SituacaoAgendaOS.atrasada:
        return Colors.redAccent;
      case SituacaoAgendaOS.proxima:
        return Colors.amberAccent;
      case SituacaoAgendaOS.notificada:
        return Colors.purpleAccent;
      case SituacaoAgendaOS.emAndamento:
        return Colors.orangeAccent;
      case SituacaoAgendaOS.concluida:
        return corVerdeWhats;
      case SituacaoAgendaOS.cancelada:
        return Colors.grey;
      default:
        return corCianoEletrico;
    }
  }

  bool _mesmoDia(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  List<String> _obterLoginsGestores() {
    return _tecnicos
        .where((t) => t.isMaster || t.isSenior)
        .map((t) => t.usuario.trim().toLowerCase().replaceAll('@', ''))
        .where((u) => u.isNotEmpty)
        .toList();
  }

  // ============================================================================
  // MODAL: NOVA / EDITAR OS (PADRAO OU AGENDADA) SEM DUPLICAR CLIENTES/EQUIP.
  // ============================================================================
  Future<void> _abrirModalFormularioOS({
    required bool ehAgendada,
    OrdemServico? osEditar,
  }) async {
    final bool isEd = osEditar != null;
    final DadosAgendamentoOS? agOrig = isEd ? AgendaOSHelper.extrair(osEditar.descricaoProblema) : null;
    final bool modoAgendada = isEd ? (agOrig != null && agOrig.ehAgendada) : ehAgendada;

    final secOrig = isEd ? CicloOSHelper.parsearDescricao(osEditar.descricaoProblema) : null;
    final cliNomeC = TextEditingController(text: isEd ? osEditar.cliente : '');
    final cliFoneC = TextEditingController(text: isEd ? osEditar.telefone : '');
    final cliEndC = TextEditingController(text: isEd ? osEditar.endereco : '');
    final servicoC = TextEditingController(
      text: isEd
          ? (agOrig?.servicoProgramado.isNotEmpty == true ? agOrig!.servicoProgramado : (secOrig?.solicitacaoInicial ?? ''))
          : '',
    );
    final problemaC = TextEditingController(text: isEd ? (secOrig?.solicitacaoInicial ?? '') : '');
    final obsC = TextEditingController(
      text: isEd
          ? (agOrig?.observacoesAgenda.isNotEmpty == true ? agOrig!.observacoesAgenda : (osEditar.observacaoTecnico ?? ''))
          : '',
    );

    DateTime dataSel = agOrig?.dataHoraLocal ?? DateTime(_dataFoco.year, _dataFoco.month, _dataFoco.day, 9, 0);
    TimeOfDay horaSel = TimeOfDay(hour: dataSel.hour, minute: dataSel.minute);
    String prioridadeSel = isEd ? osEditar.prioridade : (modoAgendada ? 'Programada' : 'Normal');
    String tecnicoSel = isEd && osEditar.tecnicoDesignado.isNotEmpty
        ? osEditar.tecnicoDesignado.trim().toLowerCase()
        : (_tecnicos.isNotEmpty
            ? _tecnicos.first.usuario.trim().toLowerCase()
            : widget.usuarioLogado.usuario.trim().toLowerCase());

    final Set<int> avisosSel = Set<int>.from(
      agOrig != null && agOrig.avisosMinutos.isNotEmpty ? agOrig.avisosMinutos : _configAlertas.avisosPadraoMinutos,
    );
    List<EquipamentoRelatorio> equipamentosSel = isEd
        ? osEditar.equipamentos.map((e) => EquipamentoRelatorio.fromMap(e.toMap())).toList()
        : <EquipamentoRelatorio>[];

    bool salvando = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: modoAgendada ? corCianoEletrico : Colors.orangeAccent, width: 1.4),
          ),
          title: Row(
            children: [
              Icon(
                modoAgendada ? Icons.event_available_rounded : Icons.assignment_add,
                color: modoAgendada ? corCianoEletrico : Colors.orangeAccent,
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isEd
                      ? 'Editar ${modoAgendada ? "OS Agendada" : "OS Padrão"} #${osEditar.numeroOS}'
                      : (modoAgendada ? 'Nova Ordem de Serviço Agendada' : 'Nova Ordem de Serviço Padrão'),
                  style: TextStyle(
                    color: modoAgendada ? corCianoEletrico : Colors.orangeAccent,
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, color: Colors.grey, size: 18),
                onPressed: salvando ? null : () => Navigator.pop(ctx),
              ),
            ],
          ),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Seletor de cliente do cadastro existente (evita duplicacao)
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: cliNomeC,
                          decoration: const InputDecoration(labelText: 'Cliente *', isDense: true),
                        ),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: corCianoEletrico),
                          foregroundColor: corCianoEletrico,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                        ),
                        icon: const Icon(Icons.search, size: 15),
                        label: const Text('Cadastro', style: TextStyle(fontSize: 11)),
                        onPressed: () async {
                          final cli = await _selecionarClienteExistente(ctx);
                          if (cli != null) {
                            setD(() {
                              cliNomeC.text = cli.nome;
                              cliFoneC.text = cli.telefone;
                              cliEndC.text = cli.enderecoCompleto;
                            });
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: cliFoneC, decoration: const InputDecoration(labelText: 'Telefone / WhatsApp', isDense: true))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: cliEndC, decoration: const InputDecoration(labelText: 'Endereço', isDense: true))),
                    ],
                  ),
                  const SizedBox(height: 10),

                  if (modoAgendada) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF102030),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: corCianoEletrico.withOpacity(0.5)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('📆 DATA, HORÁRIO E AVISOS AUTOMÁTICOS:', style: TextStyle(color: corCianoEletrico, fontSize: 11, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(side: const BorderSide(color: corCianoSuave), foregroundColor: Colors.white),
                                  icon: const Icon(Icons.calendar_today, size: 15, color: corCianoEletrico),
                                  label: Text(DateFormat('dd/MM/yyyy').format(dataSel), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                  onPressed: () async {
                                    final pick = await showDatePicker(
                                      context: ctx,
                                      initialDate: dataSel,
                                      firstDate: DateTime(2024),
                                      lastDate: DateTime(2035),
                                    );
                                    if (pick != null) {
                                      setD(() => dataSel = DateTime(pick.year, pick.month, pick.day, horaSel.hour, horaSel.minute));
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(side: const BorderSide(color: corCianoSuave), foregroundColor: Colors.white),
                                  icon: const Icon(Icons.access_time_rounded, size: 15, color: corCianoEletrico),
                                  label: Text(
                                    '${horaSel.hour.toString().padLeft(2, '0')}:${horaSel.minute.toString().padLeft(2, '0')}',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                                  ),
                                  onPressed: () async {
                                    final pick = await showTimePicker(context: ctx, initialTime: horaSel);
                                    if (pick != null) {
                                      setD(() {
                                        horaSel = pick;
                                        dataSel = DateTime(dataSel.year, dataSel.month, dataSel.day, pick.hour, pick.minute);
                                      });
                                    }
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          const Text('Avisos (selecione um ou mais):', style: TextStyle(color: Colors.white70, fontSize: 10.5)),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: AgendaOSHelper.opcoesAvisosPadrao.map((min) {
                              final marcado = avisosSel.contains(min);
                              return FilterChip(
                                label: Text(AgendaOSHelper.rotuloAviso(min), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: marcado ? Colors.black : Colors.white70)),
                                selected: marcado,
                                selectedColor: corCianoEletrico,
                                backgroundColor: corCardFundo,
                                visualDensity: VisualDensity.compact,
                                onSelected: (v) => setD(() {
                                  if (v) {
                                    avisosSel.add(min);
                                  } else {
                                    avisosSel.remove(min);
                                  }
                                }),
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: servicoC,
                      decoration: const InputDecoration(
                        labelText: 'Serviço Programado *',
                        hintText: 'Ex: Manutenção preventiva motobomba, revisão quadro elétrico...',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],

                  TextField(
                    controller: problemaC,
                    minLines: 2,
                    maxLines: 4,
                    decoration: InputDecoration(
                      labelText: modoAgendada ? 'Problema / Atividade Programada' : 'Descrição do Problema / Serviço *',
                      alignLabelWithHint: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _tecnicos.any((t) => t.usuario.trim().toLowerCase() == tecnicoSel)
                              ? tecnicoSel
                              : (_tecnicos.isNotEmpty ? _tecnicos.first.usuario.trim().toLowerCase() : null),
                          dropdownColor: corCardFundo,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Responsável', isDense: true),
                          items: _tecnicos
                              .map((t) => DropdownMenuItem<String>(
                                    value: t.usuario.trim().toLowerCase(),
                                    child: Text(t.nome, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                                  ))
                              .toList(),
                          onChanged: (v) => setD(() => tecnicoSel = (v ?? tecnicoSel).trim().toLowerCase()),
                        ),
                      ),
                      if (!modoAgendada) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: ['Normal', 'Urgente', 'Emergência', 'Plantão', 'Oficina', 'GARANTIA'].contains(prioridadeSel) ? prioridadeSel : 'Normal',
                            dropdownColor: corCardFundo,
                            decoration: const InputDecoration(labelText: 'Prioridade', isDense: true),
                            items: const ['Normal', 'Urgente', 'Emergência', 'Plantão', 'Oficina', 'GARANTIA']
                                .map((p) => DropdownMenuItem(value: p, child: Text(p, style: const TextStyle(fontSize: 12))))
                                .toList(),
                            onChanged: (v) => setD(() => prioridadeSel = v ?? 'Normal'),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: obsC,
                    minLines: 2,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Observações', isDense: true),
                  ),
                  const SizedBox(height: 10),
                  SecaoEquipamentosOS(
                    equipamentos: equipamentosSel,
                    podeEditar: true,
                    exibirValores: false,
                    onAlterar: (lista) async {
                      setD(() => equipamentosSel = lista);
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: salvando ? null : () => Navigator.pop(ctx),
              child: const Text('Cancelar', style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: modoAgendada ? corCianoEletrico : Colors.orangeAccent,
                foregroundColor: Colors.black,
              ),
              icon: salvando
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                  : const Icon(Icons.save_rounded, size: 16),
              label: Text(isEd ? 'Salvar Alterações' : 'Criar OS', style: const TextStyle(fontWeight: FontWeight.bold)),
              onPressed: salvando
                  ? null
                  : () async {
                      final nomeCli = cliNomeC.text.trim();
                      final servTxt = servicoC.text.trim();
                      final probTxt = problemaC.text.trim();
                      if (nomeCli.isEmpty || (modoAgendada ? (servTxt.isEmpty && probTxt.isEmpty) : probTxt.isEmpty)) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Preencha cliente e descrição do serviço!')),
                        );
                        return;
                      }
                      setD(() => salvando = true);
                      try {
                        final numOS = isEd
                            ? osEditar.numeroOS
                            : '${modoAgendada ? "OSA" : "OS"}-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
                        final dtFinalLocal = DateTime(dataSel.year, dataSel.month, dataSel.day, horaSel.hour, horaSel.minute);
                        final baseDesc = CicloOSHelper.montarDescricaoEstruturada(
                          solicitacaoInicial: probTxt.isNotEmpty ? probTxt : servTxt,
                          etapaTitulo: modoAgendada ? 'OS AGENDADA (${DateFormat("dd/MM/yyyy HH:mm").format(dtFinalLocal)})' : 'RUA / CAMPO',
                          etapaCorpo: modoAgendada ? 'Serviço programado: ${servTxt.isNotEmpty ? servTxt : probTxt}' : 'Atendimento inicial',
                        );

                        String descFinal = baseDesc;
                        final osTemp = OrdemServico(
                          id: isEd ? osEditar.id : null,
                          numeroOS: numOS,
                          cliente: nomeCli,
                          telefone: cliFoneC.text.trim(),
                          endereco: cliEndC.text.trim(),
                          descricaoProblema: baseDesc,
                          tecnicoDesignado: tecnicoSel,
                          status: isEd ? osEditar.status : CicloOSStatus.pendenteRua,
                          prioridade: modoAgendada ? 'Programada' : prioridadeSel,
                          dataAbertura: modoAgendada
                              ? DateFormat('dd/MM/yyyy • HH:mm').format(dtFinalLocal)
                              : (isEd ? osEditar.dataAbertura : DateFormat('dd/MM/yyyy • HH:mm').format(DateTime.now())),
                          observacaoTecnico: obsC.text.trim(),
                          equipamentos: equipamentosSel,
                        );

                        if (modoAgendada) {
                          final bool dataMudou = agOrig != null && agOrig.dataHoraIsoUtc != dtFinalLocal.toUtc().toIso8601String();
                          final novoAg = DadosAgendamentoOS(
                            ehAgendada: true,
                            dataHoraIsoUtc: dtFinalLocal.toUtc().toIso8601String(),
                            avisosMinutos: avisosSel.isEmpty ? [0] : (avisosSel.toList()..sort()),
                            situacaoAgenda: dataMudou ? SituacaoAgendaOS.agendada : (agOrig?.situacaoAgenda ?? SituacaoAgendaOS.agendada),
                            servicoProgramado: servTxt.isNotEmpty ? servTxt : probTxt,
                            observacoesAgenda: obsC.text.trim(),
                            pushIds: agOrig?.pushIds,
                            avisosDisparados: dataMudou ? <String>[] : (agOrig?.avisosDisparados ?? <String>[]),
                          );
                          final agComPushes = await ServicoAgendaNotificacoes.sincronizarAlertasDaOS(
                            os: osTemp,
                            ag: novoAg,
                            agAnterior: agOrig,
                            loginsGestores: _obterLoginsGestores(),
                          );
                          descFinal = AgendaOSHelper.embutir(baseDesc, agComPushes);
                          osTemp.descricaoProblema = descFinal;
                        }

                        if (isEd) {
                          await ServicoOS.atualizarCicloOS(
                            id: osEditar.id,
                            numeroOS: osEditar.numeroOS,
                            novoStatus: osEditar.status,
                            cliente: osTemp.cliente,
                            telefone: osTemp.telefone,
                            endereco: osTemp.endereco,
                            prioridade: osTemp.prioridade,
                            tecnicoDesignado: osTemp.tecnicoDesignado,
                            descricaoProblema: osTemp.descricaoProblema,
                            observacaoTecnico: osTemp.observacaoTecnico,
                            equipamentos: osTemp.equipamentos,
                          );
                        } else {
                          await ServicoOS.criarOS(osTemp);
                          if (!modoAgendada) {
                            await ServicoNotificacaoOneSignal.enviarNotificacaoOS(
                              tecnicoLogin: osTemp.tecnicoDesignado,
                              numeroOS: osTemp.numeroOS,
                              cliente: osTemp.cliente,
                              categoria: osTemp.prioridade,
                            );
                          }
                        }

                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              backgroundColor: Colors.green,
                              content: Text(
                                isEd
                                    ? '✅ OS #$numOS atualizada${modoAgendada ? " e alertas reprogramados" : ""}!'
                                    : '✅ ${modoAgendada ? "OS Agendada" : "OS Padrão"} #$numOS criada com sucesso!',
                              ),
                            ),
                          );
                        }
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro: $e')));
                        }
                      } finally {
                        if (ctx.mounted) setD(() => salvando = false);
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }

  Future<DadosCliente?> _selecionarClienteExistente(BuildContext parentCtx) async {
    String busca = '';
    return showDialog<DadosCliente>(
      context: parentCtx,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final list = _clientes.where((c) {
            final q = busca.toLowerCase();
            return c.nome.toLowerCase().contains(q) || c.documento.toLowerCase().contains(q) || c.telefone.toLowerCase().contains(q);
          }).toList();
          return AlertDialog(
            backgroundColor: corCardFundo,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: corCianoEletrico)),
            title: const Text('Selecionar Cliente Cadastrado', style: TextStyle(color: corCianoEletrico, fontSize: 14, fontWeight: FontWeight.bold)),
            content: SizedBox(
              width: 420,
              height: 360,
              child: Column(
                children: [
                  TextField(
                    decoration: const InputDecoration(hintText: 'Buscar por nome, CPF/CNPJ ou telefone...', prefixIcon: Icon(Icons.search, size: 16), isDense: true),
                    onChanged: (v) => setS(() => busca = v),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: list.isEmpty
                        ? const Center(child: Text('Nenhum cliente encontrado.', style: TextStyle(color: Colors.grey, fontSize: 12)))
                        : ListView.builder(
                            itemCount: list.length,
                            itemBuilder: (_, i) {
                              final c = list[i];
                              return ListTile(
                                dense: true,
                                title: Text(c.nome, style: const TextStyle(color: corTextoClaro, fontSize: 12.5, fontWeight: FontWeight.bold)),
                                subtitle: Text('${c.telefone} • ${c.enderecoCompleto}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.grey, fontSize: 10.5)),
                                onTap: () => Navigator.pop(ctx, c),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // ============================================================================
  // MODAL DE DETALHES / ACOES RAPIDAS DA OS (EDITAR, INICIAR, CONCLUIR, CANCELAR)
  // ============================================================================
  void _abrirDetalhesCompromisso(OrdemServico os) {
    final ag = AgendaOSHelper.extrair(os.descricaoProblema);
    final ehAg = ag != null && ag.ehAgendada;
    final sit = _obterSituacaoUnificada(os);
    final corSit = _corSituacao(sit);
    final sec = CicloOSHelper.parsearDescricao(os.descricaoProblema);

    showModalBottomSheet(
      context: context,
      backgroundColor: corCardFundo,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: ehAg ? corCianoEletrico : Colors.orangeAccent, width: 1.4),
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
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: (ehAg ? corCianoEletrico : Colors.orangeAccent).withOpacity(0.2),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        ehAg ? '📅 OS AGENDADA #${os.numeroOS}' : '📋 OS PADRÃO #${os.numeroOS}',
                        style: TextStyle(color: ehAg ? corCianoEletrico : Colors.orangeAccent, fontSize: 11.5, fontWeight: FontWeight.bold),
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: corSit.withOpacity(0.2), borderRadius: BorderRadius.circular(6)),
                      child: Text(sit.toUpperCase(), style: TextStyle(color: corSit, fontSize: 10, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(os.cliente, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: corTextoClaro)),
                if (ehAg) ...[
                  const SizedBox(height: 4),
                  Text('📆 ${ag.dataFormatada} às ${ag.horaFormatada}', style: const TextStyle(color: corCianoEletrico, fontWeight: FontWeight.bold, fontSize: 13)),
                  if (ag.avisosMinutos.isNotEmpty)
                    Text(
                      '🔔 Avisos: ${ag.avisosMinutos.map(AgendaOSHelper.rotuloAviso).join(" • ")}',
                      style: const TextStyle(color: Colors.amberAccent, fontSize: 11),
                    ),
                ] else
                  Text('🕒 Abertura: ${os.dataAbertura}', style: const TextStyle(color: Colors.grey, fontSize: 11.5)),
                if (os.telefone.isNotEmpty) Text('📞 ${os.telefone}', style: const TextStyle(color: corCianoSuave, fontSize: 12)),
                if (os.endereco.isNotEmpty) Text('📍 ${os.endereco}', style: const TextStyle(color: Colors.grey, fontSize: 12)),
                Text('👤 Responsável: ${os.tecnicoDesignado.isNotEmpty ? os.tecnicoDesignado : "Não definido"}', style: const TextStyle(color: corVerdeWhats, fontSize: 12, fontWeight: FontWeight.bold)),
                const Divider(color: Colors.white24, height: 18),
                if (ehAg && ag.servicoProgramado.isNotEmpty) ...[
                  const Text('Serviço Programado:', style: TextStyle(color: corCianoEletrico, fontSize: 11.5, fontWeight: FontWeight.bold)),
                  Text(ag.servicoProgramado, style: const TextStyle(color: corTextoClaro, fontSize: 13)),
                  const SizedBox(height: 8),
                ],
                const Text('Descrição / Atividade:', style: TextStyle(color: corCianoEletrico, fontSize: 11.5, fontWeight: FontWeight.bold)),
                Text(sec.solicitacaoInicial.isNotEmpty ? sec.solicitacaoInicial : '-', style: const TextStyle(color: corTextoClaro, fontSize: 12.5)),
                if ((os.observacaoTecnico ?? '').trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text('Observações:', style: TextStyle(color: corCianoEletrico, fontSize: 11.5, fontWeight: FontWeight.bold)),
                  Text(CicloOSHelper.limparObservacaoTecnico(os.observacaoTecnico), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                ],
                if (os.equipamentos.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  SecaoEquipamentosOS(
                    equipamentos: os.equipamentos,
                    podeEditar: false,
                    onAlterar: (_) async {},
                  ),
                ],
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (sit != SituacaoAgendaOS.concluida && sit != SituacaoAgendaOS.cancelada)
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black),
                        icon: const Icon(Icons.edit_calendar_rounded, size: 16),
                        label: Text(ehAg ? 'Editar / Reagendar' : 'Editar OS', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _abrirModalFormularioOS(ehAgendada: ehAg, osEditar: os);
                        },
                      ),
                    if (sit != SituacaoAgendaOS.emAndamento && sit != SituacaoAgendaOS.concluida && sit != SituacaoAgendaOS.cancelada)
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.orangeAccent, foregroundColor: Colors.black),
                        icon: const Icon(Icons.play_arrow_rounded, size: 16),
                        label: const Text('Em Andamento', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                        onPressed: () async {
                          Navigator.pop(ctx);
                          String novaDesc = os.descricaoProblema;
                          if (ag != null) {
                            ag.situacaoAgenda = SituacaoAgendaOS.emAndamento;
                            novaDesc = AgendaOSHelper.embutir(os.descricaoProblema, ag);
                          }
                          await ServicoOS.atualizarCicloOS(
                            id: os.id,
                            numeroOS: os.numeroOS,
                            novoStatus: CicloOSStatus.emAndamentoRua,
                            descricaoProblema: novaDesc,
                          );
                        },
                      ),
                    if (sit != SituacaoAgendaOS.concluida && sit != SituacaoAgendaOS.cancelada)
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white),
                        icon: const Icon(Icons.check_circle_rounded, size: 16),
                        label: const Text('Concluir', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                        onPressed: () async {
                          Navigator.pop(ctx);
                          String novaDesc = os.descricaoProblema;
                          if (ag != null) {
                            await ServicoAgendaNotificacoes.cancelarAlertasDaOS(ag);
                            ag.situacaoAgenda = SituacaoAgendaOS.concluida;
                            novaDesc = AgendaOSHelper.embutir(os.descricaoProblema, ag);
                          }
                          await ServicoOS.atualizarCicloOS(
                            id: os.id,
                            numeroOS: os.numeroOS,
                            novoStatus: CicloOSStatus.aguardandoEscritorio,
                            descricaoProblema: novaDesc,
                          );
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(backgroundColor: Colors.green, content: Text('✅ OS #${os.numeroOS} concluída e alertas futuros encerrados.')),
                            );
                          }
                        },
                      ),
                    if (sit != SituacaoAgendaOS.cancelada && sit != SituacaoAgendaOS.concluida)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.redAccent), foregroundColor: Colors.redAccent),
                        icon: const Icon(Icons.cancel_rounded, size: 16),
                        label: const Text('Cancelar', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                        onPressed: () async {
                          Navigator.pop(ctx);
                          String novaDesc = os.descricaoProblema;
                          if (ag != null) {
                            await ServicoAgendaNotificacoes.cancelarAlertasDaOS(ag);
                            ag.situacaoAgenda = SituacaoAgendaOS.cancelada;
                            novaDesc = AgendaOSHelper.embutir(os.descricaoProblema, ag);
                          }
                          await ServicoOS.atualizarCicloOS(
                            id: os.id,
                            numeroOS: os.numeroOS,
                            novoStatus: CicloOSStatus.cancelada,
                            descricaoProblema: novaDesc,
                          );
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(backgroundColor: Colors.orange, content: Text('🚫 OS #${os.numeroOS} cancelada e notificações futuras canceladas.')),
                            );
                          }
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ============================================================================
  // CENTRAL DE NOTIFICACOES + CONFIGURACOES DE ALERTAS VISUAIS E SONOROS
  // ============================================================================
  void _abrirCentralNotificacoes() {
    ServicoAgendaNotificacoes.marcarTodasComoLidas();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
        title: const Row(
          children: [
            Icon(Icons.notifications_active_rounded, color: corCianoEletrico, size: 22),
            SizedBox(width: 8),
            Expanded(child: Text('Central de Notificações', style: TextStyle(color: corCianoEletrico, fontSize: 15, fontWeight: FontWeight.bold))),
          ],
        ),
        content: SizedBox(
          width: 460,
          height: 360,
          child: ValueListenableBuilder<List<NotificacaoCentralItem>>(
            valueListenable: ServicoAgendaNotificacoes.centralNotificacoes,
            builder: (_, lista, __) {
              if (lista.isEmpty) {
                return const Center(
                  child: Text('Nenhum alerta disparado nesta sessão ainda.\nOs alertas agendados também chegam por Push mesmo com o app fechado.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 12)),
                );
              }
              return ListView.builder(
                itemCount: lista.length,
                itemBuilder: (_, i) {
                  final n = lista[i];
                  return Card(
                    color: const Color(0xFF142030),
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      dense: true,
                      leading: const Icon(Icons.alarm_on_rounded, color: Colors.amberAccent, size: 20),
                      title: Text('OS #${n.numeroOS} • ${n.cliente}', style: const TextStyle(color: corTextoClaro, fontWeight: FontWeight.bold, fontSize: 12.5)),
                      subtitle: Text('${n.servico}\n📆 ${n.dataTexto} às ${n.horaTexto} • ${n.tipoAtendimento} (${n.rotuloAviso})', style: const TextStyle(color: corCianoSuave, fontSize: 11)),
                      trailing: const Icon(Icons.open_in_new, size: 16, color: corCianoEletrico),
                      onTap: () {
                        Navigator.pop(ctx);
                        final match = _ultimasOrdens.where((o) => o.numeroOS == n.numeroOS).toList();
                        if (match.isNotEmpty) _abrirDetalhesCompromisso(match.first);
                      },
                    ),
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar', style: TextStyle(color: Colors.grey))),
        ],
      ),
    );
  }

  void _abrirConfiguracoesAlertas() {
    bool visual = _configAlertas.alertasVisuais;
    bool som = _configAlertas.alertasSonoros;
    final Set<int> avisos = Set<int>.from(_configAlertas.avisosPadraoMinutos);
    bool permOk = ServicoPushApp.temPermissao();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
          title: const Row(
            children: [
              Icon(Icons.tune_rounded, color: corCianoEletrico, size: 22),
              SizedBox(width: 8),
              Expanded(child: Text('Configurações de Alertas', style: TextStyle(color: corCianoEletrico, fontSize: 15, fontWeight: FontWeight.bold))),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: (permOk ? corVerdeWhats : Colors.amber).withOpacity(0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: permOk ? corVerdeWhats : Colors.amber),
                  ),
                  child: Row(
                    children: [
                      Icon(permOk ? Icons.verified_rounded : Icons.notifications_off_rounded, color: permOk ? corVerdeWhats : Colors.amber, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          permOk
                              ? 'Notificações Push nativas ATIVAS (recebe mesmo com app fechado).'
                              : 'Permissão de notificação pendente. Ative para receber com app fechado.',
                          style: const TextStyle(color: corTextoClaro, fontSize: 11),
                        ),
                      ),
                      if (!permOk)
                        TextButton(
                          onPressed: () async {
                            final ok = await ServicoPushApp.pedirPermissao();
                            setD(() => permOk = ok);
                          },
                          child: const Text('Ativar', style: TextStyle(color: Colors.amberAccent, fontWeight: FontWeight.bold)),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  activeColor: corCianoEletrico,
                  title: const Text('Alertas Visuais', style: TextStyle(color: corTextoClaro, fontSize: 12.5, fontWeight: FontWeight.bold)),
                  subtitle: const Text('Notificações na tela e bandeja do sistema', style: TextStyle(color: Colors.grey, fontSize: 10.5)),
                  value: visual,
                  onChanged: (v) => setD(() => visual = v),
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  activeColor: corVerdeWhats,
                  title: const Text('Alertas Sonoros', style: TextStyle(color: corTextoClaro, fontSize: 12.5, fontWeight: FontWeight.bold)),
                  subtitle: const Text('Som nativo no Push + toque de alerta em primeiro plano', style: TextStyle(color: Colors.grey, fontSize: 10.5)),
                  value: som,
                  onChanged: (v) => setD(() => som = v),
                ),
                const SizedBox(height: 6),
                const Text('Avisos antecipados padrão para novas OS Agendadas:', style: TextStyle(color: corCianoSuave, fontSize: 11, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: AgendaOSHelper.opcoesAvisosPadrao.map((min) {
                    final sel = avisos.contains(min);
                    return FilterChip(
                      label: Text(AgendaOSHelper.rotuloAviso(min), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: sel ? Colors.black : Colors.white70)),
                      selected: sel,
                      selectedColor: corCianoEletrico,
                      backgroundColor: const Color(0xFF142030),
                      visualDensity: VisualDensity.compact,
                      onSelected: (v) => setD(() {
                        if (v) {
                          avisos.add(min);
                        } else {
                          avisos.remove(min);
                        }
                      }),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.amberAccent), foregroundColor: Colors.amberAccent),
                    icon: const Icon(Icons.volume_up_rounded, size: 16),
                    label: const Text('Testar Alerta Visual + Sonoro Agora', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                    onPressed: () {
                      if (som) ServicoPushApp.tocarSomAlerta();
                      if (visual) {
                        ServicoPushApp.exibirNotificacaoLocalWeb(
                          '🔔 Teste de Alerta • Eletro Heinzen',
                          'Alerta visual e sonoro funcionando corretamente!',
                        );
                      }
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(backgroundColor: corVerdeWhats, content: Text('🔔 Alerta de teste disparado!')),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black),
              onPressed: () async {
                final novaCfg = ConfigNotificacoesAgenda(
                  alertasVisuais: visual,
                  alertasSonoros: som,
                  avisosPadraoMinutos: avisos.isEmpty ? [0] : (avisos.toList()..sort()),
                );
                await novaCfg.salvar();
                if (mounted) setState(() => _configAlertas = novaCfg);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Salvar', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }
  // ============================================================================
  // BUILD PRINCIPAL + 4 VISUALIZACOES (MENSAL, SEMANAL, DIARIA, CRONOLOGICA)
  // ============================================================================
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          BannerOSPrime(
            subtituloTela: 'Central de O.S. & Agenda Inteligente',
            exibirBotaoVoltar: true,
            acaoDireita: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ValueListenableBuilder<List<NotificacaoCentralItem>>(
                  valueListenable: ServicoAgendaNotificacoes.centralNotificacoes,
                  builder: (_, lista, __) {
                    final naoLidas = lista.where((n) => !n.lida).length;
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        IconButton(
                          tooltip: 'Central de Notificações',
                          icon: const Icon(Icons.notifications_rounded, color: corCianoEletrico, size: 22),
                          onPressed: _abrirCentralNotificacoes,
                        ),
                        if (naoLidas > 0)
                          Positioned(
                            right: 4,
                            top: 4,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(color: Colors.redAccent, borderRadius: BorderRadius.circular(10)),
                              child: Text('$naoLidas', style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.bold)),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                IconButton(
                  tooltip: 'Configurações de Alertas',
                  icon: const Icon(Icons.tune_rounded, color: Colors.amberAccent, size: 21),
                  onPressed: _abrirConfiguracoesAlertas,
                ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _streamOS,
              builder: (context, snap) {
                List<OrdemServico> todas;
                if (snap.hasData && snap.data!.isNotEmpty) {
                  todas = snap.data!.map((m) => OrdemServico.fromMap(m)).toList();
                  ServicoOS.salvarLocal(todas);
                } else {
                  todas = _cacheOffline;
                }
                _ultimasOrdens = todas;

                // Dispara verificacao de alertas em primeiro plano e deep link se aplicavel
                if (widget.numeroOSInicial != null && !_deepLinkAberto && todas.isNotEmpty) {
                  _deepLinkAberto = true;
                  final alvo = todas.where((o) => o.numeroOS == widget.numeroOSInicial || o.id == widget.numeroOSInicial).toList();
                  if (alvo.isNotEmpty) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _abrirDetalhesCompromisso(alvo.first);
                    });
                  }
                }

                final agora = DateTime.now();
                final hoje = DateTime(agora.year, agora.month, agora.day);
                int qtdHoje = 0, qtdProximos = 0, qtdAtrasados = 0, qtdConcluidos = 0;

                for (final os in todas) {
                  final sit = _obterSituacaoUnificada(os);
                  final dt = _obterDataReferenciaOS(os);
                  if (sit == SituacaoAgendaOS.concluida) {
                    qtdConcluidos++;
                  } else if (sit == SituacaoAgendaOS.cancelada) {
                    continue;
                  } else if (sit == SituacaoAgendaOS.atrasada) {
                    qtdAtrasados++;
                  } else if (_mesmoDia(dt, hoje)) {
                    qtdHoje++;
                  } else if (dt.isAfter(hoje)) {
                    qtdProximos++;
                  }
                }

                // Filtragem sem duplicacao
                final filtradas = todas.where((os) {
                  final ehAg = _ehOSAgendada(os);
                  if (_filtroTipo == 'Agendada' && !ehAg) return false;
                  if (_filtroTipo == 'Padrao' && ehAg) return false;

                  final sit = _obterSituacaoUnificada(os);
                  if (_filtroSituacao != 'Todas' && sit != _filtroSituacao) return false;

                  if (_filtroResponsavel != 'Todos') {
                    final r = os.tecnicoDesignado.trim().toLowerCase().replaceAll('@', '');
                    if (r != _filtroResponsavel.toLowerCase()) return false;
                  }

                  if (_filtroBusca.trim().isNotEmpty) {
                    final q = _filtroBusca.trim().toLowerCase();
                    final ag = AgendaOSHelper.extrair(os.descricaoProblema);
                    final match = os.cliente.toLowerCase().contains(q) ||
                        os.numeroOS.toLowerCase().contains(q) ||
                        os.descricaoProblema.toLowerCase().contains(q) ||
                        (ag?.servicoProgramado.toLowerCase().contains(q) ?? false);
                    if (!match) return false;
                  }
                  return true;
                }).toList()
                  ..sort((a, b) => _obterDataReferenciaOS(a).compareTo(_obterDataReferenciaOS(b)));

                return Column(
                  children: [
                    // Barra de acoes: Nova OS Padrao + Nova OS Agendada + Resumo rapido
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black, visualDensity: VisualDensity.compact),
                            icon: const Icon(Icons.event_available_rounded, size: 16),
                            label: const Text('+ Nova OS Agendada', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                            onPressed: () => _abrirModalFormularioOS(ehAgendada: true),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.orangeAccent), foregroundColor: Colors.orangeAccent, visualDensity: VisualDensity.compact),
                            icon: const Icon(Icons.assignment_add, size: 16),
                            label: const Text('+ Nova OS Padrão', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                            onPressed: () => _abrirModalFormularioOS(ehAgendada: false),
                          ),
                        ],
                      ),
                    ),
                    // Indicadores: Hoje | Proximos | Atrasados | Concluidos
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      child: Row(
                        children: [
                          _cardResumo('Hoje', qtdHoje, corCianoEletrico, () => setState(() { _dataFoco = DateTime.now(); _modoVisualizacao = 'Diaria'; _filtroSituacao = 'Todas'; })),
                          const SizedBox(width: 6),
                          _cardResumo('Próximos', qtdProximos, Colors.amberAccent, () => setState(() { _modoVisualizacao = 'Lista'; _filtroSituacao = SituacaoAgendaOS.agendada; })),
                          const SizedBox(width: 6),
                          _cardResumo('Atrasadas', qtdAtrasados, Colors.redAccent, () => setState(() { _modoVisualizacao = 'Lista'; _filtroSituacao = SituacaoAgendaOS.atrasada; })),
                          const SizedBox(width: 6),
                          _cardResumo('Concluídas', qtdConcluidos, corVerdeWhats, () => setState(() { _modoVisualizacao = 'Lista'; _filtroSituacao = SituacaoAgendaOS.concluida; })),
                        ],
                      ),
                    ),
                    // Seletor das 4 visualizacoes + filtros compactos
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _chipModo('Mensal', '📅 Mensal'),
                            const SizedBox(width: 6),
                            _chipModo('Semanal', '🗓️ Semanal'),
                            const SizedBox(width: 6),
                            _chipModo('Diaria', '🕒 Diária'),
                            const SizedBox(width: 6),
                            _chipModo('Lista', '📋 Cronológica'),
                            const SizedBox(width: 10),
                            _chipTipo('Todas', 'Todas'),
                            const SizedBox(width: 4),
                            _chipTipo('Agendada', '📅 Agendadas'),
                            const SizedBox(width: 4),
                            _chipTipo('Padrao', '📋 Padrão'),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 5,
                            child: TextField(
                              decoration: const InputDecoration(
                                hintText: 'Cliente, Nº OS ou serviço...',
                                prefixIcon: Icon(Icons.search, size: 16, color: corCianoEletrico),
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                              ),
                              onChanged: (v) => setState(() => _filtroBusca = v),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            flex: 3,
                            child: DropdownButtonFormField<String>(
                              value: _filtroSituacao,
                              dropdownColor: corCardFundo,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'Situação', isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 6)),
                              items: ['Todas', ...SituacaoAgendaOS.todas]
                                  .map((s) => DropdownMenuItem(value: s, child: Text(s, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5))))
                                  .toList(),
                              onChanged: (v) => setState(() => _filtroSituacao = v ?? 'Todas'),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            flex: 3,
                            child: DropdownButtonFormField<String>(
                              value: _filtroResponsavel,
                              dropdownColor: corCardFundo,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'Resp.', isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 6)),
                              items: [
                                const DropdownMenuItem(value: 'Todos', child: Text('Todos', style: TextStyle(fontSize: 10.5))),
                                ..._tecnicos.map((t) => DropdownMenuItem(
                                      value: t.usuario.trim().toLowerCase(),
                                      child: Text(t.nome, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5)),
                                    )),
                              ],
                              onChanged: (v) => setState(() => _filtroResponsavel = v ?? 'Todos'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Corpo da visualizacao selecionada
                    Expanded(
                      child: _modoVisualizacao == 'Mensal'
                          ? _construirVisaoMensal(filtradas)
                          : _modoVisualizacao == 'Semanal'
                              ? _construirVisaoSemanal(filtradas)
                              : _modoVisualizacao == 'Diaria'
                                  ? _construirVisaoDiaria(filtradas)
                                  : _construirVisaoLista(filtradas),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _cardResumo(String titulo, int valor, Color cor, VoidCallback onTap) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
          decoration: BoxDecoration(
            color: cor.withOpacity(0.12),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: cor.withOpacity(0.5)),
          ),
          child: Column(
            children: [
              Text('$valor', style: TextStyle(color: cor, fontSize: 15, fontWeight: FontWeight.bold)),
              Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: corTextoClaro, fontSize: 9.5, fontWeight: FontWeight.bold)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chipModo(String id, String rotulo) {
    final sel = _modoVisualizacao == id;
    return ChoiceChip(
      label: Text(rotulo, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: sel ? Colors.black : Colors.white70)),
      selected: sel,
      selectedColor: corCianoEletrico,
      backgroundColor: corCardFundo,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => setState(() => _modoVisualizacao = id),
    );
  }

  Widget _chipTipo(String id, String rotulo) {
    final sel = _filtroTipo == id;
    return ChoiceChip(
      label: Text(rotulo, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: sel ? Colors.black : Colors.white70)),
      selected: sel,
      selectedColor: Colors.amberAccent,
      backgroundColor: corCardFundo,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => setState(() => _filtroTipo = id),
    );
  }

  Widget _construirVisaoMensal(List<OrdemServico> ordens) {
    final primeiroDia = DateTime(_dataFoco.year, _dataFoco.month, 1);
    final diasNoMes = DateTime(_dataFoco.year, _dataFoco.month + 1, 0).day;
    final offsetInicio = primeiroDia.weekday - 1; // Seg=0..Dom=6
    final ordensDoDia = ordens.where((o) => _mesmoDia(_obterDataReferenciaOS(o), _dataFoco)).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left, color: corCianoEletrico),
                onPressed: () => setState(() => _dataFoco = DateTime(_dataFoco.year, _dataFoco.month - 1, 1)),
              ),
              Text('${_mesesPt[_dataFoco.month - 1]} ${_dataFoco.year}', style: const TextStyle(color: corTextoClaro, fontWeight: FontWeight.bold, fontSize: 14)),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: () => setState(() => _dataFoco = DateTime.now()),
                    child: const Text('Hoje', style: TextStyle(color: corCianoEletrico, fontSize: 11)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right, color: corCianoEletrico),
                    onPressed: () => setState(() => _dataFoco = DateTime(_dataFoco.year, _dataFoco.month + 1, 1)),
                  ),
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: _diasSemPt
                .map((d) => Expanded(child: Center(child: Text(d, style: const TextStyle(color: Colors.grey, fontSize: 10.5, fontWeight: FontWeight.bold)))))
                .toList(),
          ),
        ),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7, childAspectRatio: 1.25, mainAxisSpacing: 4, crossAxisSpacing: 4),
            itemCount: offsetInicio + diasNoMes,
            itemBuilder: (_, idx) {
              if (idx < offsetInicio) return const SizedBox.shrink();
              final dia = idx - offsetInicio + 1;
              final dt = DateTime(_dataFoco.year, _dataFoco.month, dia);
              final sel = _mesmoDia(dt, _dataFoco);
              final ehHoje = _mesmoDia(dt, DateTime.now());
              final doDia = ordens.where((o) => _mesmoDia(_obterDataReferenciaOS(o), dt)).toList();
              final temAg = doDia.any(_ehOSAgendada);
              final temPad = doDia.any((o) => !_ehOSAgendada(o));
              final temAtr = doDia.any((o) => _obterSituacaoUnificada(o) == SituacaoAgendaOS.atrasada);

              return InkWell(
                onTap: () => setState(() => _dataFoco = dt),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  decoration: BoxDecoration(
                    color: sel ? corCianoEletrico.withOpacity(0.25) : corCardFundo,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: sel ? corCianoEletrico : (ehHoje ? Colors.amberAccent : Colors.white12),
                      width: sel || ehHoje ? 1.3 : 0.7,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('$dia', style: TextStyle(color: sel ? corCianoEletrico : corTextoClaro, fontSize: 11.5, fontWeight: FontWeight.bold)),
                      if (doDia.isNotEmpty)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (temAtr) _ponto(Colors.redAccent),
                            if (temAg) _ponto(corCianoEletrico),
                            if (temPad) _ponto(Colors.orangeAccent),
                          ],
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Text('Compromissos em ${DateFormat("dd/MM/yyyy").format(_dataFoco)} (${ordensDoDia.length}):', style: const TextStyle(color: corCianoSuave, fontSize: 11.5, fontWeight: FontWeight.bold)),
            ],
          ),
        ),
        Expanded(child: _construirListaCartoes(ordensDoDia, 'Nenhum atendimento nesta data.')),
      ],
    );
  }

  Widget _ponto(Color cor) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 1.5, vertical: 2),
        width: 5.5,
        height: 5.5,
        decoration: BoxDecoration(color: cor, shape: BoxShape.circle),
      );

  Widget _construirVisaoSemanal(List<OrdemServico> ordens) {
    final inicioSemana = _dataFoco.subtract(Duration(days: _dataFoco.weekday - 1));
    final dias = List.generate(7, (i) => DateTime(inicioSemana.year, inicioSemana.month, inicioSemana.day + i));
    final ordensDoDia = ordens.where((o) => _mesmoDia(_obterDataReferenciaOS(o), _dataFoco)).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left, color: corCianoEletrico),
                onPressed: () => setState(() => _dataFoco = _dataFoco.subtract(const Duration(days: 7))),
              ),
              Text(
                '${DateFormat("dd/MM").format(dias.first)} a ${DateFormat("dd/MM/yyyy").format(dias.last)}',
                style: const TextStyle(color: corTextoClaro, fontWeight: FontWeight.bold, fontSize: 13),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right, color: corCianoEletrico),
                onPressed: () => setState(() => _dataFoco = _dataFoco.add(const Duration(days: 7))),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: dias.map((d) {
              final sel = _mesmoDia(d, _dataFoco);
              final qtd = ordens.where((o) => _mesmoDia(_obterDataReferenciaOS(o), d)).length;
              return Expanded(
                child: InkWell(
                  onTap: () => setState(() => _dataFoco = d),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: sel ? corCianoEletrico.withOpacity(0.25) : corCardFundo,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: sel ? corCianoEletrico : Colors.white12),
                    ),
                    child: Column(
                      children: [
                        Text(_diasSemPt[d.weekday - 1], style: const TextStyle(fontSize: 10, color: Colors.grey)),
                        Text('${d.day}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: sel ? corCianoEletrico : corTextoClaro)),
                        Text('$qtd OS', style: TextStyle(fontSize: 9.5, color: qtd > 0 ? Colors.amberAccent : Colors.white24, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 6),
        Expanded(child: _construirListaCartoes(ordensDoDia, 'Nenhum compromisso neste dia da semana.')),
      ],
    );
  }

  Widget _construirVisaoDiaria(List<OrdemServico> ordens) {
    final ordensDoDia = ordens.where((o) => _mesmoDia(_obterDataReferenciaOS(o), _dataFoco)).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left, color: corCianoEletrico),
                onPressed: () => setState(() => _dataFoco = _dataFoco.subtract(const Duration(days: 1))),
              ),
              Text(
                'Agenda de ${DateFormat("dd/MM/yyyy").format(_dataFoco)} (${ordensDoDia.length})',
                style: const TextStyle(color: corTextoClaro, fontWeight: FontWeight.bold, fontSize: 13.5),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(onPressed: () => setState(() => _dataFoco = DateTime.now()), child: const Text('Hoje', style: TextStyle(color: corCianoEletrico, fontSize: 11))),
                  IconButton(
                    icon: const Icon(Icons.chevron_right, color: corCianoEletrico),
                    onPressed: () => setState(() => _dataFoco = _dataFoco.add(const Duration(days: 1))),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(child: _construirListaCartoes(ordensDoDia, 'Nenhum atendimento programado para este dia.')),
      ],
    );
  }

  Widget _construirVisaoLista(List<OrdemServico> ordens) {
    return _construirListaCartoes(ordens, 'Nenhuma Ordem de Serviço encontrada para os filtros aplicados.');
  }

  Widget _construirListaCartoes(List<OrdemServico> lista, String msgVazio) {
    if (lista.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(msgVazio, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey, fontSize: 12.5)),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 16),
      itemCount: lista.length,
      itemBuilder: (_, i) {
        final os = lista[i];
        final ag = AgendaOSHelper.extrair(os.descricaoProblema);
        final ehAg = ag != null && ag.ehAgendada;
        final sit = _obterSituacaoUnificada(os);
        final corSit = _corSituacao(sit);
        final sec = CicloOSHelper.parsearDescricao(os.descricaoProblema);
        final dt = _obterDataReferenciaOS(os);

        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: (ehAg ? corCianoEletrico : Colors.orangeAccent).withOpacity(0.55)),
          ),
          child: InkWell(
            onTap: () => _abrirDetalhesCompromisso(os),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: (ehAg ? corCianoEletrico : Colors.orangeAccent).withOpacity(0.18),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          ehAg ? '📅 AGENDADA • #${os.numeroOS}' : '📋 PADRÃO • #${os.numeroOS}',
                          style: TextStyle(color: ehAg ? corCianoEletrico : Colors.orangeAccent, fontSize: 10, fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        DateFormat('dd/MM HH:mm').format(dt),
                        style: const TextStyle(color: Colors.amberAccent, fontSize: 10.5, fontWeight: FontWeight.bold),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: corSit.withOpacity(0.2), borderRadius: BorderRadius.circular(5)),
                        child: Text(sit.toUpperCase(), style: TextStyle(color: corSit, fontSize: 9.5, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(os.cliente, style: const TextStyle(color: corTextoClaro, fontSize: 14, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 2),
                  Text(
                    ehAg && ag.servicoProgramado.isNotEmpty ? ag.servicoProgramado : sec.solicitacaoInicial,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(Icons.person_outline, size: 13, color: corCianoSuave),
                      const SizedBox(width: 3),
                      Expanded(
                        child: Text(
                          os.tecnicoDesignado.isNotEmpty ? os.tecnicoDesignado : 'Sem responsável',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: corCianoSuave, fontSize: 10.5, fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (os.equipamentos.isNotEmpty)
                        Text('⚙️ ${os.equipamentos.length} equip.', style: const TextStyle(color: Colors.grey, fontSize: 10)),
                      if (ehAg && ag.avisosMinutos.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        const Icon(Icons.notifications_active_outlined, size: 13, color: Colors.amberAccent),
                        const SizedBox(width: 2),
                        Text('${ag.avisosMinutos.length} aviso(s)', style: const TextStyle(color: Colors.amberAccent, fontSize: 10)),
                      ],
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